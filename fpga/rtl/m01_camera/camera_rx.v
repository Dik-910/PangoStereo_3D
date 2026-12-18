`timescale 1ns / 1ps
// ============================================================================
// camera_rx — OV5640 DVP 8bit 像素接收（模块一子模块）
//
// 功能：
//   * 对 vsync / href / data 做 2 级同步（对齐同一拍），消除跨时钟域/毛刺；
//   * vsync 上升沿产生单拍 frame_start（帧起始，复位 x/y 计数）；
//   * href 有效期间逐拍输出 pix_valid / pix_data / pix_x / pix_y；
//   * 一帧最后一个像素同拍产生 frame_end。
//
// 约定（与 ov5640_50k_double 参考例程一致）：
//   * DVP 数据源同步于 pclk，每 pclk 一个字节（YUV422 下取 Y 分量作灰度）；
//   * 默认 vsync 高有效、href 高有效，可用 INVERT_* 参数翻转；
//   * 像素坐标 x: 0..H_RES-1（行内），y: 0..V_RES-1（帧内）。
//   * 本模块不校验实际分辨率，只按 H_RES/V_RES 给出坐标；分辨率统计见顶层计数。
// ============================================================================
module camera_rx #(
    parameter integer H_RES        = 640,
    parameter integer V_RES        = 480,
    parameter integer INVERT_VSYNC = 0,
    parameter integer INVERT_HREF  = 0
) (
    input  wire        pclk,
    input  wire        rst_n,        // 低有效复位（异步断言）
    input  wire        vsync,
    input  wire        href,
    input  wire [7:0]  data,
    output reg         pix_valid,
    output reg  [7:0]  pix_data,
    output reg  [11:0] pix_x,
    output reg  [11:0] pix_y,
    output reg         frame_start,  // 单拍：vsync 上升沿（新帧开始）
    output reg         frame_end,    // 单拍：最后一个像素（与 pix_valid 同拍）
    output reg         frame_bad     // 单拍：行内像素数超过 H_RES 或行数超过 V_RES
);

    wire vsync_in = (INVERT_VSYNC != 0) ? ~vsync : vsync;
    wire href_in  = (INVERT_HREF  != 0) ? ~href  : href;

    // ---------------- 2 级同步 + 上一拍用于边沿检测 ----------------
    reg vs_s0, vs_s1, vs_s2;
    reg hr_s0, hr_s1, hr_s2;
    reg [7:0] d_s0, d_s1;

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            vs_s0 <= 1'b0; vs_s1 <= 1'b0; vs_s2 <= 1'b0;
            hr_s0 <= 1'b0; hr_s1 <= 1'b0; hr_s2 <= 1'b0;
            d_s0  <= 8'd0; d_s1  <= 8'd0;
        end else begin
            vs_s0 <= vsync_in; vs_s1 <= vs_s0; vs_s2 <= vs_s1;
            hr_s0 <= href_in;  hr_s1 <= hr_s0; hr_s2 <= hr_s1;
            d_s0  <= data;     d_s1  <= d_s0;
        end
    end

    wire vs_rise = vs_s1 & ~vs_s2;
    wire hr_fall = hr_s2 & ~hr_s1;

    // ---------------- 像素捕获与坐标计数 ----------------
    reg [11:0] x_cnt, y_cnt;

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            pix_valid   <= 1'b0;
            pix_data    <= 8'd0;
            pix_x       <= 12'd0;
            pix_y       <= 12'd0;
            frame_start <= 1'b0;
            frame_end   <= 1'b0;
            frame_bad   <= 1'b0;
            x_cnt       <= 12'd0;
            y_cnt       <= 12'd0;
        end else begin
            pix_valid   <= 1'b0;
            frame_start <= 1'b0;
            frame_end   <= 1'b0;
            frame_bad   <= 1'b0;

            if (vs_rise) begin
                // 新帧：复位坐标计数（vsync 期间 href 应为低）
                frame_start <= 1'b1;
                x_cnt       <= 12'd0;
                y_cnt       <= 12'd0;
            end else if (hr_s1) begin
                pix_valid <= 1'b1;
                pix_data  <= d_s1;
                pix_x     <= x_cnt;
                pix_y     <= y_cnt;
                x_cnt     <= x_cnt + 12'd1;

                // 分辨率越界诊断（不阻断数据，只报单拍脉冲，供顶层统计）
                if ((x_cnt >= H_RES) || (y_cnt >= V_RES))
                    frame_bad <= 1'b1;

                // 帧尾：最后一行的最后一个像素（与 pix_valid 同拍）
                if ((x_cnt == H_RES - 1) && (y_cnt == V_RES - 1))
                    frame_end <= 1'b1;
            end else begin
                x_cnt <= 12'd0;
                if (hr_fall)
                    y_cnt <= y_cnt + 12'd1;
            end
        end
    end

endmodule
