# fpga/sim/tb

各模块 testbench。约定：

1. 输入用 `$readmemh` 读 `.hex` 向量（格式见 `tools/model/README.md` 第 4 节）；
2. tb 输出写到 `sim_out/*.hex`，用 Python 与 `tools/model` 的 golden 逐行比对；
3. 一个 tb 只测一个模块，行缓存类模块从预热完成后的行开始比对。

当前状态：待补充。
