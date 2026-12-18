# fpga/pds — PDS 工程目录

`pango_stereo.pds` 是本仓库**唯一的 PDS 工程入口**（纯文本，文件路径全部是相对路径 `../rtl/...`），把它连同 `fpga/rtl/` 一起提交，换机器/重装系统后直接打开即可，不需要"重新开一个工程"。

## 目录内容

| 文件 | 说明 |
| --- | --- |
| `pango_stereo.pds` | PDS 工程文件（器件、设计文件、顶层、流程配置），**入库** |
| `pango_stereo.tcl` | 从零重建工程的批处理脚本（会覆盖 `.pds`），**入库** |
| `compile/ synthesize/ device_map/ place_route/ logbackup/` | PDS 运行生成物（**不入库**，`.gitignore` 已忽略），本地可查报告 |
| `flow.log` `run.log` `pds.log` `stdout.log` `stderr.log` `impl.tcl` `multiseed_summary.csv` | 运行日志/脚本（**不入库**） |
| `pango_sim_libraries/` `pango_stereo.pds.lock` `sim/`（含 `sim/behav/`） | PDS 联合 ModelSim 仿真生成物（**不入库**，`.gitignore` 已忽略） |

## 打开方式

**GUI（日常）**：PDS → File → Open Project → 选 `fpga/pds/pango_stereo.pds`。
工程会自动列出 `../rtl/m01_camera/*.v` 四个文件，生成物都落在 `fpga/pds/` 下，不会在别处冒出新文件夹。

**命令行（批处理 / 提 PR 前自检）**：在 `fpga/pds` 目录执行（路径按本机安装位置调整）

```bash
P="D:/Pango/PDS_2022.2-SP1-Lite/bin/pds_shell.exe"
"$P" -project pango_stereo.pds -run compile       # 编译
"$P" -project pango_stereo.pds -run synthesize    # 综合
"$P" -project pango_stereo.pds -run dev_map       # 器件映射
"$P" -project pango_stereo.pds -run pnr           # 布局布线
```

`-run` 可选值：`compile` / `synthesize` / `dev_map` / `pnr` / `report_timing` / `gen_bit_stream` / `report_power` / `gen_netlist`。

**从零重建工程**（仅当 `.pds` 丢失或想按脚本重置时，会覆盖现有 `.pds`）：

```bash
"$P" -file pango_stereo.tcl -work_dir <绝对路径>/fpga/pds
```

## 加新模块的步骤

1. 把 RTL 放进 `fpga/rtl/<模块>/`，tb 放同目录（`tb_<模块>.v`）；
2. 在 GUI 里 Project → Add Files，**确认路径显示为 `../rtl/<模块>/xxx.v`**（相对路径）；或往 `pango_stereo.tcl` 里加一行 `add_design -verilog "../rtl/..."` 后重建；
3. 集成阶段把顶层从 `m01_camera_top` 改为系统顶层 `pango_stereo_top`（GUI 里设置或在 tcl 改 `compile -top_module`）；
4. **不要把 tb 加入 Design 列表**（`initial` / `#` / `task` 只用于仿真，综合器不认）；tb 用 ModelSim 单独编译仿真，或走 PDS 联合仿真时作为仿真文件添加。

## 当前状态（2026-12-18）

- 器件：Logos / PGL50H / FBG484 / -6；目标频率 100MHz（`synthesize -frequency 100`）；
- 设计文件：仅 `m01_camera` 四个 RTL，顶层 `m01_camera_top`；
- 已用批处理跑通 Compile → Synthesize → Device Map → PnR：LUT 355 (0.83%)、FF 367 (0.57%)、DRM 0、APM 0，100MHz 时序满足（clk WNS +0.302ns）；
- **尚未添加管脚/时序约束**（无 `.pcf` / `.fdc`，PDS 自动推断 I/O 与时序），等 `fpga/constraints/` 补齐后再挂进工程。

## 注意

- `.pds` 里的 `../rtl/...` 相对路径是"换机器不掉链子"的关键，**不要**通过 GUI 添加成 `D:/...` 绝对路径；批量脚本里也别写绝对路径。
- GUI 里改过工程设置后以 `.pds` 为准；`pango_stereo.tcl` 只保留"能重建出同样工程"的最小步骤，改完 `.pds` 记得同步 tcl，或干脆只用 tcl 重建。
