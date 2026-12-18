# fpga

FPGA 工程（Pango Design Suite + Verilog HDL，盘古 50 / MES50HP，PGL50H-6IFBG484）。

| 目录 | 用途 |
| --- | --- |
| `pds/` | **PDS 工程入口** `pango_stereo.pds`（相对路径，直接打开即可）与批处理脚本 |
| `rtl/` | 按模块划分的 RTL 源码（m01–m08 + common），tb 与模块同目录 |
| `constraints/` | 管脚与时序约束 |
| `sim/` | testbench 与仿真向量 |
| `ip/` | IP 清单与说明（IP 核本体按厂商工具重建，不入库） |
| `scripts/` | 综合 / 实现 / 仿真 / 下载脚本 |

当前状态：目录已建；RTL、tb、约束与脚本待补充。
