# PangoStereo 3D

基于紫光同创 **盘古 50（MES50HP，PGL50H）** 的实时双目立体视觉与三维感知系统：FPGA 侧完成双目同步采集、极线校正、Census 立体匹配、深度图生成与本地避障；PC 侧完成标定、伪彩色显示、点云与三维尺寸测量。

> 项目状态：**骨架阶段**。目录已搭好，文档、仿真模型、RTL 与上位机代码将按模块逐步补充。

---

## 1. 特性概览（规划）

| 域 | 内容 | 状态 |
| --- | --- | --- |
| 双目采集 | 左右各 640×480@30fps，DVP 8bit，帧间同步偏差监测 | 规划中 |
| 极线校正 | remap 映射表流式读取 + 行缓存 + 双线性插值 | 规划中 |
| 立体匹配 | Census 变换 + 汉明距离 + 局部代价聚合 + WTA，视差搜索 ≥ 64 级 | 规划中 |
| 深度输出 | 16bit 深度图（mm）+ 置信度/无效点标记，伪彩色显示与映射切换 | 规划中 |
| 本地避障 | 深度分区最小距离 + 分级预警（LED / 蜂鸣器），硬件闭环 | 规划中 |
| 目标检测 | 颜色/轮廓 ROI 与中心坐标 | 规划中 |
| 通信 | 千兆以太网 UDP 上传图像/视差/深度/目标/状态；MQTT 上报状态与报警 | 规划中 |
| 上位机 | Qt 6 + C++：收包重组、显示、点选读深度、点云可视化、三维尺寸测量 | 规划中 |
| 离线仿真 | Python / MATLAB 浮点参考模型 → 定点化误差评估 → RTL golden 对照 | 规划中 |

---

## 2. 系统数据流

```text
OV5640 左/右（DVP 8bit, YUV422 → 取 Y 作灰度）
        │  PCLK / VSYNC / HREF
        ▼
[m01 采集与同步] ──► [m02 缓存调度] ──► [m03 极线校正]
                                               │
                                               ▼
[m08 以太网 UDP] ◄── [m05 深度+置信度] ◄── [m04 Census 立体匹配]
        │                    │
        │                    ├──► [m06 深度避障]（本地 LED / 蜂鸣）
        │                    └──► [m07 目标 ROI]
        ▼
   PC（Qt 6 + C++）
   重组 → 伪彩色显示 / 点选读深度 → 点云 → 三维尺寸测量 → MQTT
```

---

## 3. 仓库结构

```text
PangoStereo_3D/
├── fpga/                 # FPGA 工程（PDS）
│   ├── pds/              # PDS 工程入口 pango_stereo.pds（相对路径）+ 批处理脚本
│   ├── rtl/              # 按模块划分的 Verilog 源码（tb 与模块同目录）
│   │   ├── common/       # 公共单元（同步器、FIFO 封装、复位同步等）
│   │   ├── m01_camera/           # 模块一：时钟复位 + 双目采集 + 同步监测（含 tb_m01_camera.v）
│   │   ├── m02_memory/           # 模块二：DDR3 / BRAM 缓存与调度
│   │   ├── m03_rectification/    # 模块三：实时极线校正
│   │   ├── m04_stereo_match/     # 模块四：Census 立体匹配
│   │   ├── m05_depth/            # 模块五：深度图 + 置信度
│   │   ├── m06_obstacle/         # 模块六：深度避障与分级预警
│   │   ├── m07_target_detect/    # 模块七：目标 ROI 粗定位
│   │   └── m08_ethernet/         # 模块八：千兆以太网 UDP
│   ├── constraints/      # 管脚与时序约束
│   ├── sim/              # PDS 仿真生成目录（behav/，不入库）与测试向量（vectors/）；tb 与各模块 RTL 同目录
│   ├── ip/               # IP 清单与说明（IP 核本体不入库，按厂商工具重建）
│   └── scripts/          # 综合 / 实现 / 仿真 / 下载脚本
├── pc/                   # PC 上位机
│   ├── qt_app/           # Qt 6 应用（CMake）
│   ├── calibration/      # 标定与 remap 表生成
│   ├── pointcloud/       # 点云、三维测量
│   ├── mqtt/             # MQTT 客户端与主题
│   └── docs/             # 上位机内部设计说明
├── tools/                # 离线工具链（Python / MATLAB）
│   ├── model/            # 立体匹配参考模型（浮点 + 定点）
│   ├── calib/            # 标定脚本与映射表打包
│   ├── bench/            # 精度 / 性能基准
│   └── templates/        # 误差表、标定报告模板
├── docs/                 # 项目文档
│   ├── adr/              # 架构决策记录
│   └── assets/           # 文档图片
├── config/               # 配置模板（*.example.yaml，本地真实配置不入库）
├── scripts/              # 仓库级脚本（ci/ hooks/ setup/）
└── .github/              # Issue / PR 模板与 CI
```

> 说明：Git 不跟踪空目录，上表目录在首次放入文件后才会出现在提交记录中。

---

## 4. 技术栈

| 层 | 选型 |
| --- | --- |
| FPGA 器件 | 紫光同创 PGL50H（盘古 50 / MES50HP，核心板 2×DDR3 32bit） |
| FPGA 工具 | Pango Design Suite（PDS） |
| FPGA 语言 | Verilog HDL |
| 摄像头 | OV5640 双目模组（DVP 8bit 输出，YUV422，取 Y 分量作灰度） |
| 通信 | 千兆以太网（RGMII PHY）+ UDP；MQTT（本地 Mosquitto） |
| 上位机 | Qt 6 + C++17 + OpenCV + VTK 或 PCL + Eigen + Mosquitto |
| 离线仿真 | Python 3（NumPy / OpenCV）、MATLAB |

版本号与依赖清单：`TODO(待确认)`（本地环境确认后回填到 `tools/requirements-dev.txt` 与 README 此处）。

---

## 5. 设计要点（当前约定的硬约束）

- **分辨率 / 帧率**：640×480@30fps，每像素 108.5 ns；视差级数参数化（默认 80 级，下限 64 级）。
- **视差与深度格式**：视差 16bit 定点（整数 10bit + 小数 6bit）；深度 16bit 无符号 mm，`0xFFFF` 表示无效；置信度 3bit。
- **并行度**：立体匹配按 8 路并行 @ 100MHz 设计（每像素约 10 个周期内完成 80 个候选代价计算）。
- **缓存**：remap 映射表流式读 DDR3，源图按行突发读入环形行缓存，不做随机 DDR3 读；聚合代价行缓存是 BRAM 主要开销。
- **接口契约**：UDP 包带 `Frame_ID / Packet_ID / Packet_Count / Data_Type / Timestamp / Len`，全链路帧号一致。
- **详细定量预算**（视差—深度误差、资源、带宽、功耗）见后续 `docs/` 与内部设计资料。

---

## 6. 开发环境（待补充）

```text
FPGA : Pango Design Suite（版本 TODO(待确认)）
仿真 : ModelSim / Questa 或 PDS 自带仿真（版本 TODO(待确认)）
PC   : Qt 6.x + CMake ≥ 3.21 + C++17 + OpenCV + VTK/PCL（版本 TODO(待确认)）
脚本 : Python 3.x（版本 TODO(待确认)）、MATLAB（可选）
```

构建与运行步骤将在对应模块落地后补充到本节及 `docs/`。

---

## 7. 协作约定

- **分支**：`main` 为受保护分支；功能开发使用 `feature/<模块>-<简述>`（如 `feature/m04-census-aggregation`）；修复用 `fix/<简述>`。
- **提交**：Conventional Commits，格式 `type(scope): subject`，常用 type：`feat` `fix` `docs` `test` `refactor` `chore` `ci`；scope 用模块名（`m01`…`m08`）或目录名（`pc` `docs` `tools` `ci`）。
- **PR**：至少 1 人 review，CI 通过后合并；PR 描述中写明改动模块与自测证据。
- **大文件**：比特流、原始图像/视频、大映射表走 Git LFS；禁止把构建产物与本地配置提交进库（见 `.gitignore`）。
- **配置**：只提交 `*.example.*`，真实 IP / 端口 / 密码等留在本地。

---

## 8. 文档索引（规划）

| 文档 | 内容 |
| --- | --- |
| `docs/01_project_overview.md` | 项目概述与范围 |
| `docs/02_system_architecture.md` | 系统架构与数据流 |
| `docs/03_fpga_pc_protocol.md` | FPGA–PC 接口协议（UDP / 控制命令 / MQTT 主题） |
| `docs/04_calibration_procedure.md` | 标定流程与 remap 表打包格式 |
| `docs/05_test_plan.md` | 测试计划与验收指标 |
| `docs/06_risk_register.md` | 风险登记册 |
| `docs/07_coding_standards.md` | 编码规范（Verilog / C++ / Python / YAML） |
| `docs/08_collaboration_guide.md` | 协作规范 |
| `docs/09_acceptance_checklist.md` | 验收清单 |

文档按开发进度逐步补齐，未落地的条目暂以本节为入口。
