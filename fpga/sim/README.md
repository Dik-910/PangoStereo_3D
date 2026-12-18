# fpga/sim

PDS 仿真流程目录（**不放 tb**）。

- `behav/`：PDS 联合 ModelSim 仿真时自动生成的工作目录（编译/仿真库等），已被 `.gitignore` 忽略，不入库；
- `vectors/`：仿真向量（由 `tools/model` 生成，大文件不入库，走 LFS 或 Release 附件）。

约定：testbench 与所属模块的 RTL 放在同一目录，例如 `fpga/rtl/m01_camera/tb_m01_camera.v`。
