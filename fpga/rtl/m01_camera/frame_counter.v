`timescale 1ns / 1ps
// ============================================================================
// frame_counter — 帧号生成（模块一子模块，左相机 pclk 域）
//
// 语义：
//   * 复位后 frame_id = 0（尚未收到任何帧）；
//   * 每个 frame_start（左图 vsync 上升沿）产生单拍 frame_pulse 并使 frame_id + 1；
//   * 首帧 frame_id = 1；
//   * 整帧内 frame_id 稳定不变，可直接被其他时钟域采样（帧级 CDC）。
// ============================================================================
module frame_counter (
    input  wire        pclk,
    input  wire        rst_n,
    input  wire        frame_start,
    output reg  [15:0] frame_id,
    output reg         frame_pulse
);

    always @(posedge pclk or negedge rst_n) begin
        if (!rst_n) begin
            frame_id    <= 16'd0;
            frame_pulse <= 1'b0;
        end else begin
            frame_pulse <= 1'b0;
            if (frame_start) begin
                frame_id    <= frame_id + 16'd1;
                frame_pulse <= 1'b1;
            end
        end
    end

endmodule
