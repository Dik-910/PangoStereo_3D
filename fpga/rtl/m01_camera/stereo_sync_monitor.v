`timescale 1ns / 1ps
// ============================================================================
// stereo_sync_monitor — 左右 VSYNC 相位差监测（模块一子模块，clk 域）
//
// 定义：
//   sync_err_clk = t_right_rise - t_left_rise ，单位 = clk 周期数
//                  正数：右图 VSYNC 滞后于左图；负数：右图超前。
//   每收到一次右图 VSYNC 上升沿更新一次结果，并输出单拍 sync_valid。
//
// 用法：
//   * 输入为原始异步 vsync（内部 2 级同步后取上升沿）；
//   * 顶层用 SYNC_LIMIT_CLKS（1 行像素对应的 clk 数）作告警门限，
//     |sync_err_clk| > SYNC_LIMIT_CLKS 时 sync_warn 拉高（对应“帧间同步偏差 ≤ 1 行”）。
//   * FRAME_CLKS 为标称帧周期（clk 数），用于把“右图超前”造成的负向差值折算回 ±半帧内。
//
// TODO(待确认)：SYNC_LIMIT_CLKS / FRAME_CLKS 由 pclk 与分辨率实测确定；
//                默认按 640×480@30fps、clk=100MHz 估算（1 行 ≈ 69.44us → 6944 clk）。
// ============================================================================
module stereo_sync_monitor #(
    parameter integer FRAME_CLKS      = 22222222,
    parameter integer SYNC_LIMIT_CLKS = 6944
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               l_vsync,
    input  wire               r_vsync,
    output reg  signed [15:0] sync_err_clk,   // 最新一帧差值（clk 数），正=右图滞后
    output reg  signed [15:0] sync_err_max,   // 历史最大绝对差值（clk 数）
    output reg                sync_warn,      // 最新一帧 |err| > SYNC_LIMIT_CLKS
    output reg                sync_valid      // 单拍：sync_err_clk 更新
);

    localparam signed [31:0] HALF_FRAME = FRAME_CLKS / 2;

    // ---------------- 同步 + 上升沿 ----------------
    reg l0, l1, l2;
    reg r0, r1, r2;
    reg [31:0] ts;        // 自由运行时间戳（clk 计数）
    reg [31:0] t_l;       // 最近一次左 VSYNC 上升沿时间戳
    reg        t_l_valid; // 左沿是否已出现过（首帧保护）

    wire l_rise = l1 & ~l2;
    wire r_rise = r1 & ~r2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            l0 <= 1'b0; l1 <= 1'b0; l2 <= 1'b0;
            r0 <= 1'b0; r1 <= 1'b0; r2 <= 1'b0;
            ts <= 32'd0;
            t_l <= 32'd0;
            t_l_valid <= 1'b0;
        end else begin
            l0 <= l_vsync; l1 <= l0; l2 <= l1;
            r0 <= r_vsync; r1 <= r0; r2 <= r1;
            ts <= ts + 32'd1;
            if (l_rise) begin
                t_l       <= ts;
                t_l_valid <= 1'b1;
            end
        end
    end

    // ---------------- 差值计算（组合，到 clk 域寄存输出） ----------------
    // raw_diff = ts - t_l：右沿时刻 - 最近左沿时刻
    wire signed [31:0] raw_diff  = $signed({1'b0, ts}) - $signed({1'b0, t_l});
    wire signed [31:0] corr_diff = (raw_diff >  HALF_FRAME) ? (raw_diff - FRAME_CLKS) :
                                   (raw_diff < -HALF_FRAME) ? (raw_diff + FRAME_CLKS) :
                                                              raw_diff;
    wire        [15:0] abs_diff  = (corr_diff < 0) ? (-corr_diff) : corr_diff;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_err_clk <= 16'sd0;
            sync_err_max <= 16'sd0;
            sync_warn    <= 1'b0;
            sync_valid   <= 1'b0;
        end else begin
            sync_valid <= 1'b0;
            if (r_rise && t_l_valid) begin
                sync_err_clk <= corr_diff[15:0];
                sync_valid   <= 1'b1;
                if (abs_diff > sync_err_max)
                    sync_err_max <= abs_diff;
                sync_warn <= (abs_diff > SYNC_LIMIT_CLKS);
            end
        end
    end

endmodule
