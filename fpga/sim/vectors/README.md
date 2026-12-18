# fpga/sim/vectors

仿真向量存放目录（`*.raw` / `*.yuv` / 大 `.hex` 等已被 `.gitignore` 排除）。

生成方式：`cd tools/model && python run_model.py --synthetic --out output --tb-vectors`，把需要的 `.hex` 复制到此，或直接引用 `output/`。
