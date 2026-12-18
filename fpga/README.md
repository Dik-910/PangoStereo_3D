# fpga

FPGA 工程（Pango Design Suite + Verilog HDL，盘古 50 / MES50HP，PGL50H-6IFBG484）。

| 目录 | 用途 |
| --- | --- |
| `rtl/` | 按模块划分的 RTL 源码（m01–m08 + common） |
| `constraints/` | 管脚与时序约束 |
| `sim/` | testbench 与仿真向量 |
| `ip/` | IP 清单与说明（IP 核本体按厂商工具重建，不入库） |
| `scripts/` | 综合 / 实现 / 仿真 / 下载脚本 |

当前状态：目录已建；RTL、tb、约束与脚本待补充。
