# m01_camera — 双目采集与同步监测（模块一）

> 状态：**v0 可仿真**（数据通路 + 同步监测，tb 通过）。I2C 配置与时钟复位见文末「待办」。

## 1. 文件

| 文件 | 职责 |
| --- | --- |
| `m01_camera_top.v` | 模块一顶层：两路 `camera_rx` + `frame_counter` + `stereo_sync_monitor` + 每帧像素计数 |
| `camera_rx.v` | 单路 DVP 8bit 接收：2 级同步、vsync 沿检测、pix_valid/pix_x/pix_y、frame_start/frame_end、越界诊断 |
| `frame_counter.v` | 左 pclk 域帧号 `frame_id`：每个 `frame_start` 加 1（复位后为 0，首帧为 1） |
| `stereo_sync_monitor.v` | clk 域：测左右 VSYNC 上升沿相位差，输出 `sync_err_clk / sync_err_max / sync_warn / sync_valid` |

tb：`tb_m01_camera.v`，与本模块 RTL 同目录（ModelSim 已验证 PASS）。

## 2. 顶层接口表（`m01_camera_top`）

参数：

| 参数 | 默认 | 说明 |
| --- | --- | --- |
| `H_RES` / `V_RES` | 640 / 480 | 采集分辨率（tb 中缩小为 32 / 8） |
| `LINE_CLKS` | 6944 | 1 行像素对应的 `clk` 数，作 `sync_warn` 门限（100MHz、640×480@30fps 估算，**TODO(待确认)**） |
| `FRAME_CLKS` | 22222222 | 标称帧周期（clk 数），用于把负向差值折算回 ±半帧（**TODO(待确认)**） |
| `INVERT_VSYNC` / `INVERT_HREF` | 0 / 0 | 极性翻转（按实际模组/寄存器配置确认，**TODO(待确认)**） |

端口：

| 端口 | 方向 | 位宽 | 时钟域 | 说明 |
| --- | --- | --- | --- | --- |
| `clk`, `rst_n` | in | 1 | clk | 系统时钟（100MHz 目标）、低有效异步复位 |
| `l_pclk`, `l_vsync`, `l_href`, `l_data` | in | 1,1,1,8 | l_pclk | 左相机 DVP（数据源同步于 pclk） |
| `r_pclk`, `r_vsync`, `r_href`, `r_data` | in | 1,1,1,8 | r_pclk | 右相机 DVP |
| `l_pix_valid`, `l_pix_data[7:0]` | out | 1, 8 | l_pclk | 左像素流（每 pclk 一拍） |
| `l_pix_x[11:0]`, `l_pix_y[11:0]` | out | 12 | l_pclk | 像素坐标（行内 / 帧内） |
| `l_frame_start`, `l_frame_end` | out | 1 | l_pclk | 单拍：新帧（vsync 上升沿）/ 最后一个像素同拍 |
| `l_frame_bad` | out | 1 | l_pclk | 本帧出现像素数/行数越界（帧内锁存） |
| `l_pixels_per_frame[19:0]` | out | 20 | l_pclk | 帧尾锁存的像素数（应为 640×480 = 307200） |
| `r_*`（同上 6 组） | out | — | r_pclk | 右路对应信号 |
| `frame_id[15:0]` | out | 16 | l_pclk | 帧号，整帧稳定 |
| `sync_err_clk` | out | signed 16 | clk | `t_right_rise − t_left_rise`（clk 数），正 = 右图滞后，负 = 右图超前 |
| `sync_err_max` | out | signed 16 | clk | 历史最大 \|差值\|（clk 数） |
| `sync_warn` | out | 1 | clk | 最新一帧 \|差值\| > `LINE_CLKS`（即 > 1 行） |
| `sync_valid` | out | 1 | clk | 单拍：`sync_err_clk` 更新 |

## 3. 时序与语义约定

```text
vsync  __/‾‾‾‾\__________________ ...   （高有效；上升沿 → frame_start，x/y 计数清零）
href   ________________/‾‾‾‾‾‾‾\___ ...  （高有效；期间每 pclk 一个像素）
data   ----------------D0 D1 ... Dn-1
pix_valid _____________/‾‾‾‾‾‾‾\___
pix_x     0 1 2 ... H_RES-1
```

- `vsync / href / data` 各自延迟 2 拍对齐后使用（`data` 与 `href` 同拍到达，保证不串位）；
- `frame_end` 与最后一个像素的 `pix_valid` 同拍；`pixels_per_frame` 在下一拍更新；
- 行内像素数超过 `H_RES` 或行数超过 `V_RES` 时 `camera_rx.frame_bad` 打单拍，顶层锁存到 `*_frame_bad`；
- 同步量换算成行：`行数 = sync_err_clk / LINE_CLKS`；
- `sync_err_clk` 每收到一次**右图** vsync 上升沿更新一次；未见过左沿前不输出有效值。

## 4. 仿真

```bash
# ModelSim（-c 批处理；路径按实际安装位置）
cd <临时目录>
vlog  <repo>/fpga/rtl/m01_camera/*.v        # 含 tb_m01_camera.v，同目录一起编译
vsim -c -do "run -all; quit -f" tb_m01_camera
```

tb 用 `H_RES=32, V_RES=8, PCLK=25MHz, clk=100MHz` 缩小规模，覆盖：

1. 左右各 8 帧逐像素数据比对（DVP 图样 → `l/r_pix_data`）；
2. 每帧像素数 = `H_RES*V_RES`，`frame_bad = 0`；
3. `frame_id` 逐帧 +1，最终 = 8；
4. 相位注入：右帧 0–3 滞后 0.25 行（40 clk）→ `sync_err_clk=+40, sync_warn=0`；右帧 4–7 滞后 2 行（320 clk）→ `sync_err_clk=+320, sync_warn=1`。

实测输出：

```
PASS: m01_camera (8 frames, sync A=+40clk, B=+320clk, frame_id=8)
Errors: 0, Warnings: 0
```

## 5. 待办 / 待确认

- `TODO`：`ov5640_init.v`（寄存器配置 ROM）——寄存器序列需从参考例程 `ov5640_50k_double` 的配置模块提取并改为 640×480 VGA 时序，不能凭空写；
- `TODO`：`i2c_master.v`（通用字节写引擎，双路独立 scl/sda）；
- `TODO`：XCLK（OV5640 需要 25MHz 输入时钟）、PLL 与上电复位时序（`clock_reset_ctrl`，后续放 `rtl/common`）；
- `TODO(待确认)`：实际 PCLK 频率（影响 `LINE_CLKS`/`FRAME_CLKS`）、VSYNC/HREF 极性、模组是否引出 FSIN / 是否共享 XCLK（决定同步方案，Gate G1 上板实测）；
- `TODO`：上板后把 `sync_err_clk` 经串口/LED 输出，用示波器 + 逻辑分析仪交叉验证。
