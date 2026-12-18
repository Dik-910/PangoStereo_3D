`timescale 1ns / 1ps
// ============================================================================
// tb_m01_camera — 模块一自检 testbench（DVP 激励 → 顶层 → 自动比对）
// 位置：与 m01 的 RTL 同目录（fpga/rtl/m01_camera/），PDS 联合 ModelSim 时一起编译
//
// 测试内容（缩小参数以加快仿真，逻辑与 640×480 完全相同）：
//   1. 左右两路各 8 帧，各自与自己那路的期望图样 pat(cam,x,y) 逐像素比对
//      （左 seed=0x3C、右 seed=0xA5，故意不同；l/r_pix_data 不要求相等）；
//   2. 每帧像素数 = H_RES*V_RES（l/r_pixels_per_frame），且无越界（frame_bad=0）；
//   3. frame_id 每帧 +1，最终 = 8；
//   4. 相位注入：
//        - 右图帧 0..3 滞后 0.25 行（40 clk）：sync_err_clk=+40，sync_warn=0；
//        - 右图帧 4..7 滞后 2.00 行（320 clk）：sync_err_clk=+320，sync_warn=1；
//      验证 stereo_sync_monitor 的测值与告警门限。
//
// 规模换算（PCLK=25MHz，clk=100MHz，1 PCLK=4 clk，1 行=40 PCLK=160 clk）：
//   H_RES=32、V_RES=8、H_BLANK=8 → 行周期 40 PCLK=1600ns=160clk
//   帧周期 = (V_RES+4)=12 行 → 480 PCLK=19200ns=1920clk
// ============================================================================
module tb_m01_camera;

    localparam integer H_RES       = 32;
    localparam integer V_RES       = 8;
    localparam integer H_BLANK     = 8;
    localparam integer LINE_PCLK   = H_RES + H_BLANK;      // 40
    localparam integer FRAME_LINES = V_RES + 4;            // 12
    localparam integer FRAME_PCLK  = FRAME_LINES * LINE_PCLK; // 480
    localparam integer PCLK_NS     = 40;                   // 25 MHz
    localparam integer CLK_NS      = 10;                   // 100 MHz
    localparam integer T_LINE_NS   = LINE_PCLK * PCLK_NS;  // 1600
    localparam integer T_FRAME_NS  = FRAME_PCLK * PCLK_NS; // 19200
    localparam integer LINE_CLKS   = T_LINE_NS / CLK_NS;   // 160
    localparam integer FRAME_CLKS  = T_FRAME_NS / CLK_NS;  // 1920

    localparam integer N_FRAMES    = 8;
    localparam integer EXTRA_A_CLK = 40;     // 0.25 行
    localparam integer EXTRA_B_CLK = 320;    // 2.00 行
    localparam integer T0_NS       = 40;     // 激励起点（对齐 pclk 下降沿）

    // ---------------- 时钟 ----------------
    reg clk  = 1'b0;
    reg pclk = 1'b0;
    always #(CLK_NS/2)  clk  = ~clk;
    always #(PCLK_NS/2) pclk = ~pclk;

    // ---------------- 激励信号 ----------------
    reg         rst_n = 1'b0;
    reg  [1:0]  vsync_drv = 2'b00;
    reg  [1:0]  href_drv  = 2'b00;
    reg  [7:0]  data_drv0 = 8'd0;
    reg  [7:0]  data_drv1 = 8'd0;

    // ---------------- DUT 输出 ----------------
    wire               l_pix_valid, r_pix_valid;
    wire [7:0]         l_pix_data,  r_pix_data;
    wire [11:0]        l_pix_x, l_pix_y, r_pix_x, r_pix_y;
    wire               l_frame_start, l_frame_end, l_frame_bad;
    wire               r_frame_start, r_frame_end, r_frame_bad;
    wire [19:0]        l_pixels_per_frame, r_pixels_per_frame;
    wire [15:0]        frame_id;
    wire signed [15:0] sync_err_clk, sync_err_max;
    wire               sync_warn, sync_valid;

    m01_camera_top #(
        .H_RES  (H_RES),
        .V_RES  (V_RES),
        .LINE_CLKS  (LINE_CLKS),
        .FRAME_CLKS (FRAME_CLKS)
    ) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .l_pclk     (pclk),
        .l_vsync    (vsync_drv[0]),
        .l_href     (href_drv[0]),
        .l_data     (data_drv0),
        .r_pclk     (pclk),
        .r_vsync    (vsync_drv[1]),
        .r_href     (href_drv[1]),
        .r_data     (data_drv1),
        .l_pix_valid (l_pix_valid),
        .l_pix_data  (l_pix_data),
        .l_pix_x     (l_pix_x),
        .l_pix_y     (l_pix_y),
        .l_frame_start (l_frame_start),
        .l_frame_end   (l_frame_end),
        .l_frame_bad   (l_frame_bad),
        .l_pixels_per_frame (l_pixels_per_frame),
        .r_pix_valid (r_pix_valid),
        .r_pix_data  (r_pix_data),
        .r_pix_x     (r_pix_x),
        .r_pix_y     (r_pix_y),
        .r_frame_start (r_frame_start),
        .r_frame_end   (r_frame_end),
        .r_frame_bad   (r_frame_bad),
        .r_pixels_per_frame (r_pixels_per_frame),
        .frame_id      (frame_id),
        .sync_err_clk  (sync_err_clk),
        .sync_err_max  (sync_err_max),
        .sync_warn     (sync_warn),
        .sync_valid    (sync_valid)
    );

    // ---------------- 公共：像素数据图样 ----------------
    function [7:0] pat(input integer cam, input integer x, input integer y);
        reg [7:0] seed;
        begin
            seed  = cam ? 8'hA5 : 8'h3C;
            pat   = seed ^ (x * 8'd7 + y * 13);
        end
    endfunction

    // ---------------- 相机激励任务（按绝对时间排帧） ----------------
    // 帧 f（绝对帧号）的 VSYNC 上升沿时刻 = T0 + f*T_FRAME + extra_clk*CLK_NS
    // 帧内布局：VSYNC 高 2 PCLK；第 (y+2) 行起连续 V_RES 行，每行前 H_RES 个 PCLK 数据有效
    task automatic drive_cam(input integer cam, input integer f_first,
                             input integer nframes, input integer extra_clk);
        integer f, y, x;
        time    tgt;
        begin
            for (f = f_first; f < f_first + nframes; f = f + 1) begin
                tgt = T0_NS + f * T_FRAME_NS + extra_clk * CLK_NS;
                while ($time < tgt) @(negedge pclk);

                // VSYNC 高 2 个 PCLK
                if (cam == 0) vsync_drv[0] = 1'b1; else vsync_drv[1] = 1'b1;
                #(2 * PCLK_NS);
                if (cam == 0) vsync_drv[0] = 1'b0; else vsync_drv[1] = 1'b0;

                for (y = 0; y < V_RES; y = y + 1) begin
                    while ($time < tgt + (y + 2) * T_LINE_NS) @(negedge pclk);
                    for (x = 0; x < H_RES; x = x + 1) begin
                        if (cam == 0) begin
                            href_drv[0] = 1'b1;
                            data_drv0   = pat(0, x, y);
                        end else begin
                            href_drv[1] = 1'b1;
                            data_drv1   = pat(1, x, y);
                        end
                        #(PCLK_NS);
                    end
                    if (cam == 0) begin href_drv[0] = 1'b0; data_drv0 = 8'd0; end
                    else          begin href_drv[1] = 1'b0; data_drv1 = 8'd0; end
                end
            end
        end
    endtask

    // ---------------- 记分板：像素数据 + 每帧像素数 ----------------
    integer errors = 0;
    integer l_pix_seen = 0, r_pix_seen = 0;
    integer l_frames_done = 0, r_frames_done = 0;

    always @(posedge pclk) begin
        if (rst_n) begin
            if (l_pix_valid) begin
                l_pix_seen = l_pix_seen + 1;
                if (l_pix_data !== pat(0, l_pix_x, l_pix_y)) begin
                    errors = errors + 1;
                    if (errors <= 8)
                        $display("[ERR] L data @(x=%0d,y=%0d) got=%02h exp=%02h",
                                 l_pix_x, l_pix_y, l_pix_data, pat(0, l_pix_x, l_pix_y));
                end
            end
            if (r_pix_valid) begin
                r_pix_seen = r_pix_seen + 1;
                if (r_pix_data !== pat(1, r_pix_x, r_pix_y)) begin
                    errors = errors + 1;
                    if (errors <= 8)
                        $display("[ERR] R data @(x=%0d,y=%0d) got=%02h exp=%02h",
                                 r_pix_x, r_pix_y, r_pix_data, pat(1, r_pix_x, r_pix_y));
                end
            end
            if (l_frame_end) begin
                l_frames_done = l_frames_done + 1;
                if (l_pix_seen != H_RES * V_RES) begin
                    errors = errors + 1;
                    $display("[ERR] L frame pixels = %0d, exp %0d", l_pix_seen, H_RES * V_RES);
                end
                l_pix_seen = 0;
            end
            if (r_frame_end) begin
                r_frames_done = r_frames_done + 1;
                if (r_pix_seen != H_RES * V_RES) begin
                    errors = errors + 1;
                    $display("[ERR] R frame pixels = %0d, exp %0d", r_pix_seen, H_RES * V_RES);
                end
                r_pix_seen = 0;
            end
        end
    end

    // ---------------- 主流程 ----------------
    initial begin
        // 复位：低有效，40ns 后在 pclk 下降沿释放
        rst_n = 1'b0;
        #(T0_NS);
        rst_n = 1'b1;

        fork
            // 左：8 帧，无附加相位
            drive_cam(0, 0, N_FRAMES, 0);
            // 右：帧 0..3 滞后 0.25 行；帧 4..7 滞后 2 行
            drive_cam(1, 0, 4, EXTRA_A_CLK);
            drive_cam(1, 4, 4, EXTRA_B_CLK);
            begin : mid_check
                // 阶段 A 检查：右帧 1 完成、进入帧 2 期间
                wait (r_frames_done == 2);
                #2000;
                if (sync_err_clk !== 16'sd40) begin
                    errors = errors + 1;
                    $display("[ERR] phase A: sync_err_clk=%0d, exp 40", sync_err_clk);
                end
                if (sync_warn !== 1'b0) begin
                    errors = errors + 1;
                    $display("[ERR] phase A: sync_warn=%b, exp 0", sync_warn);
                end
            end
        join

        // 结束后留出余量等 clk 域更新
        #2000;

        // 阶段 B 检查
        if (sync_err_clk !== 16'sd320) begin
            errors = errors + 1;
            $display("[ERR] phase B: sync_err_clk=%0d, exp 320", sync_err_clk);
        end
        if (sync_err_max !== 16'sd320) begin
            errors = errors + 1;
            $display("[ERR] phase B: sync_err_max=%0d, exp 320", sync_err_max);
        end
        if (sync_warn !== 1'b1) begin
            errors = errors + 1;
            $display("[ERR] phase B: sync_warn=%b, exp 1", sync_warn);
        end
        if (frame_id !== 16'd8) begin
            errors = errors + 1;
            $display("[ERR] frame_id=%0d, exp 8", frame_id);
        end
        if (l_pixels_per_frame !== H_RES * V_RES) begin
            errors = errors + 1;
            $display("[ERR] l_pixels_per_frame=%0d, exp %0d", l_pixels_per_frame, H_RES * V_RES);
        end
        if (r_pixels_per_frame !== H_RES * V_RES) begin
            errors = errors + 1;
            $display("[ERR] r_pixels_per_frame=%0d, exp %0d", r_pixels_per_frame, H_RES * V_RES);
        end
        if (l_frame_bad !== 1'b0 || r_frame_bad !== 1'b0) begin
            errors = errors + 1;
            $display("[ERR] frame_bad: l=%b r=%b, exp 0/0", l_frame_bad, r_frame_bad);
        end
        if (l_frames_done != N_FRAMES || r_frames_done != N_FRAMES) begin
            errors = errors + 1;
            $display("[ERR] frames done: l=%0d r=%0d, exp %0d", l_frames_done, r_frames_done, N_FRAMES);
        end

        if (errors == 0)
            $display("PASS: m01_camera (%0d frames, sync A=+%0dclk, B=+%0dclk, frame_id=%0d)",
                     N_FRAMES, EXTRA_A_CLK, EXTRA_B_CLK, frame_id);
        else
            $display("FAIL: m01_camera errors=%0d", errors);
        $finish;
    end

    // 超时保护
    initial begin
        #(T0_NS + (N_FRAMES + 2) * T_FRAME_NS + 100000);
        $display("FAIL: timeout");
        $finish;
    end

endmodule
