`timescale 1ns / 1ps
// ============================================================================
// m01_camera_top — 模块一顶层：双路 DVP 接收 + 帧号 + 同步监测
//
// 当前版本（v0）：数据通路 + 同步监测，用于仿真与上板验证 Gate G1。
// 尚未包含（下一批）：
//   * ov5640_init（寄存器配置 ROM，需从参考例程确认寄存器序列，TODO(待确认)）
//   * i2c_master（双路 I2C 配置，通用字节写引擎）
//   * XCLK / PLL 输出（时钟复位模块 clock_reset_ctrl）
//
// 时钟域：
//   * l_pclk / r_pclk：摄像头 PCLK 域（左右各自独立，本版本假设同频）
//   * clk            ：系统时钟域（stereo_sync_monitor 使用，100MHz 目标）
//
// 端口说明见 README.md 的「接口表」。
// ============================================================================
module m01_camera_top #(
    parameter integer H_RES         = 640,
    parameter integer V_RES         = 480,
    parameter integer LINE_CLKS     = 6944,        // 1 行像素对应的 clk 数（TODO(待确认)）
    parameter integer FRAME_CLKS    = 22222222,    // 标称帧周期（clk 数，TODO(待确认)）
    parameter integer INVERT_VSYNC  = 0,
    parameter integer INVERT_HREF   = 0
) (
    // ---------------- 系统域 ----------------
    input  wire               clk,
    input  wire               rst_n,              // 低有效复位（异步断言）

    // ---------------- 左相机 DVP ----------------
    input  wire               l_pclk,
    input  wire               l_vsync,
    input  wire               l_href,
    input  wire [7:0]         l_data,

    // ---------------- 右相机 DVP ----------------
    input  wire               r_pclk,
    input  wire               r_vsync,
    input  wire               r_href,
    input  wire [7:0]         r_data,

    // ---------------- 左像素流（l_pclk 域） ----------------
    output wire               l_pix_valid,
    output wire [7:0]         l_pix_data,
    output wire [11:0]        l_pix_x,
    output wire [11:0]        l_pix_y,
    output wire               l_frame_start,
    output wire               l_frame_end,
    output wire               l_frame_bad,        // 本帧发生分辨率越界（锁存到帧尾）
    output wire [19:0]        l_pixels_per_frame, // 帧尾锁存的像素数（应为 H_RES*V_RES）

    // ---------------- 右像素流（r_pclk 域） ----------------
    output wire               r_pix_valid,
    output wire [7:0]         r_pix_data,
    output wire [11:0]        r_pix_x,
    output wire [11:0]        r_pix_y,
    output wire               r_frame_start,
    output wire               r_frame_end,
    output wire               r_frame_bad,
    output wire [19:0]        r_pixels_per_frame,

    // ---------------- 帧号与同步状态 ----------------
    output wire [15:0]        frame_id,           // l_pclk 域，整帧稳定
    output wire signed [15:0] sync_err_clk,       // clk 域：右 VSYNC - 左 VSYNC（clk 数，正=右滞后）
    output wire signed [15:0] sync_err_max,       // clk 域：历史最大 |差值|
    output wire               sync_warn,          // clk 域：|差值| > LINE_CLKS
    output wire               sync_valid          // clk 域：单拍，sync_err_clk 更新
);

    wire l_bad_pulse_w;
    wire r_bad_pulse_w;

    // ---------------- 左相机接收 ----------------
    camera_rx #(
        .H_RES(H_RES), .V_RES(V_RES),
        .INVERT_VSYNC(INVERT_VSYNC), .INVERT_HREF(INVERT_HREF)
    ) u_rx_left (
        .pclk        (l_pclk),
        .rst_n       (rst_n),
        .vsync       (l_vsync),
        .href        (l_href),
        .data        (l_data),
        .pix_valid   (l_pix_valid),
        .pix_data    (l_pix_data),
        .pix_x       (l_pix_x),
        .pix_y       (l_pix_y),
        .frame_start (l_frame_start),
        .frame_end   (l_frame_end),
        .frame_bad   (l_bad_pulse_w)
    );

    // ---------------- 右相机接收 ----------------
    camera_rx #(
        .H_RES(H_RES), .V_RES(V_RES),
        .INVERT_VSYNC(INVERT_VSYNC), .INVERT_HREF(INVERT_HREF)
    ) u_rx_right (
        .pclk        (r_pclk),
        .rst_n       (rst_n),
        .vsync       (r_vsync),
        .href        (r_href),
        .data        (r_data),
        .pix_valid   (r_pix_valid),
        .pix_data    (r_pix_data),
        .pix_x       (r_pix_x),
        .pix_y       (r_pix_y),
        .frame_start (r_frame_start),
        .frame_end   (r_frame_end),
        .frame_bad   (r_bad_pulse_w)
    );

    // ---------------- 左：帧号 ----------------
    frame_counter u_frame_counter (
        .pclk        (l_pclk),
        .rst_n       (rst_n),
        .frame_start (l_frame_start),
        .frame_id    (frame_id),
        .frame_pulse ()
    );

    // ---------------- 左：每帧像素计数 + 越界锁存 ----------------
    reg        l_bad_latched;
    reg [19:0] l_pix_run;
    reg [19:0] l_pix_frame_r;

    assign l_frame_bad        = l_bad_latched;
    assign l_pixels_per_frame = l_pix_frame_r;

    always @(posedge l_pclk or negedge rst_n) begin
        if (!rst_n) begin
            l_bad_latched <= 1'b0;
            l_pix_run     <= 20'd0;
            l_pix_frame_r <= 20'd0;
        end else begin
            if (l_frame_start) begin
                l_bad_latched <= 1'b0;
                l_pix_run     <= 20'd0;
            end else begin
                if (l_bad_pulse_w) l_bad_latched <= 1'b1;
                if (l_pix_valid)   l_pix_run     <= l_pix_run + 20'd1;
                if (l_frame_end)
                    l_pix_frame_r <= l_pix_run + (l_pix_valid ? 20'd1 : 20'd0);
            end
        end
    end

    // ---------------- 右：每帧像素计数 + 越界锁存 ----------------
    reg        r_bad_latched;
    reg [19:0] r_pix_run;
    reg [19:0] r_pix_frame_r;

    assign r_frame_bad        = r_bad_latched;
    assign r_pixels_per_frame = r_pix_frame_r;

    always @(posedge r_pclk or negedge rst_n) begin
        if (!rst_n) begin
            r_bad_latched <= 1'b0;
            r_pix_run     <= 20'd0;
            r_pix_frame_r <= 20'd0;
        end else begin
            if (r_frame_start) begin
                r_bad_latched <= 1'b0;
                r_pix_run     <= 20'd0;
            end else begin
                if (r_bad_pulse_w) r_bad_latched <= 1'b1;
                if (r_pix_valid)   r_pix_run     <= r_pix_run + 20'd1;
                if (r_frame_end)
                    r_pix_frame_r <= r_pix_run + (r_pix_valid ? 20'd1 : 20'd0);
            end
        end
    end

    // ---------------- 同步监测（clk 域） ----------------
    stereo_sync_monitor #(
        .FRAME_CLKS      (FRAME_CLKS),
        .SYNC_LIMIT_CLKS (LINE_CLKS)
    ) u_sync_monitor (
        .clk           (clk),
        .rst_n         (rst_n),
        .l_vsync       (l_vsync),
        .r_vsync       (r_vsync),
        .sync_err_clk  (sync_err_clk),
        .sync_err_max  (sync_err_max),
        .sync_warn     (sync_warn),
        .sync_valid    (sync_valid)
    );

endmodule
