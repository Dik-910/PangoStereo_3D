# fpga/rtl

按功能模块划分的 Verilog RTL 源码根目录：

| 目录 | 模块 | 职责 |
| --- | --- | --- |
| `m01_camera/` | 模块一 | 时钟复位、双目采集、同步监测 |
| `m02_memory/` | 模块二 | DDR3 / BRAM 缓存与调度 |
| `m03_rectification/` | 模块三 | 实时极线校正 |
| `m04_stereo_match/` | 模块四 | Census 立体匹配 |
| `m05_depth/` | 模块五 | 深度图与置信度 |
| `m06_obstacle/` | 模块六 | 深度避障与分级预警 |
| `m07_target_detect/` | 模块七 | 目标 ROI 粗定位 |
| `m08_ethernet/` | 模块八 | 千兆以太网 UDP |
| `common/` | 公共 | 同步器、FIFO 封装、复位同步等 |

约定：一个模块一个目录、一个顶层文件；tb 放 `fpga/sim/tb/`，不放在 rtl 里。
