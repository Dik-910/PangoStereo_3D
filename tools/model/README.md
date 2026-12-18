# tools/model — 立体匹配参考模型（Python，bit-exact 目标）

离线算法验证 + 仿真向量生成。**唯一真值源**：RTL（`fpga/rtl/m04_stereo_match`、`m05_depth`）与 testbench 的期望输出都以本模型为准；`config.py` 中的位宽/窗口参数与 RTL `parameter` 必须取同一组值。

不参与 FPGA 综合，不依赖 Qt 上位机，只用 Python 3 + NumPy。

## 1. 文件清单

| 文件 | 职责 |
| --- | --- |
| `run_model.py` | 命令行入口：合成场景自测、真实 `.raw` 推理、导出 tb 向量与 manifest |
| `pango_stereo/config.py` | 全部参数（尺寸 / 视差级数 / Census / 聚合 / 定点 / 置信度阈值 / f、B） |
| `pango_stereo/census.py` | Census 变换、popcount 查表、四邻域梯度能量（纹理度量） |
| `pango_stereo/match.py` | 汉明代价体、盒式聚合、WTA（含次优）、抛物线亚像素、深度换算、置信度组装 |
| `pango_stereo/stereo.py` | `StereoModel` 端到端流水，输出视差 / 深度 / 置信度 / 无效点统计 |
| `pango_stereo/synthetic.py` | 合成双目场景（纹理背景 + 前景块 + 弱纹理块 + 去遮挡带 + 真值掩膜） |
| `pango_stereo/vectorio.py` | `.raw`、`$readmemh` `.hex`、manifest 读写 |
| `output/` | 运行产物（已在 `.gitignore` 中忽略，不入库） |

## 2. 算法与定点约定（RTL 必须逐条对齐）

| 步骤 | 约定 |
| --- | --- |
| 输入 | 左 / 右 8 bit 灰度（Y 分量），640×480 |
| Census | 5×5 窗口，排除中心 → 24 bit；位序按邻域 (dy, dx) 行优先遍历；`bit = (neighbor < center)`；边界复制边缘 |
| 汉明代价 | `cost[d, y, x] = popcount(L[y,x] ^ R[y,x-d])`，d = 0..N-1；`x - d < 0` 时代价 = 24（`max_cost`）；代价位宽 6 bit（0..24 可容纳） |
| 代价聚合 | 3×3 盒式求和（边界复制），uint16，最大 9×24 = 216（RTL 8 bit 即可） |
| WTA | `argmin` 聚合代价；并列时取较小视差；同时输出次优代价（掩掉最优视差值后的最小值） |
| 亚像素 | 对 `d*, d*±1` 的聚合代价抛物线拟合：`δ = 0.5·(c_l − c_r)/(c_l − 2c_c + c_r)`，分母 ≤ 0 或 d* 在边界时 δ = 0；δ 限幅 [−0.5, 0.5]，量化到 `1/2^frac_bits` px（默认 1/64），四舍五入 |
| 视差输出 | uint16 = `d*·2^frac_bits + δ_q`；无效点写 0 |
| 深度 | `Z = f·B / d`（mm），`f·B` 由标定给出；`Z ∉ [300, 5000] mm` 或无效 → `0xFFFF` |
| 置信度 bit2 | 唯一性：`second_best − best ≥ (uniq_thresh=16)` |
| 置信度 bit1 | 纹理充足：左图四邻域 `|p−nb|` 之和 ≥ `tex_thresh=24` |
| 置信度 bit0 | 范围有效：`d > 0` 且 `300 ≤ Z ≤ 5000` mm |
| 无效点 | `bit1 = 0` 或 `bit0 = 0` 或 `d* = 0` → 深度写 `0xFFFF`、视差写 0 |

> 注：置信度 bit1 不用 "Census 置位数" 作度量——置位数只反映邻域排序（单调斜坡恒为 12）而不反映对比度；改用四邻域绝对差之和，RTL 只需 4 个 abs-diff + 3 个加法，复用 Census 行缓存，边界同样复制边缘。

### 当前默认参数（`config.py`）

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `width` / `height` | 640 / 480 | 与 PDS 采集时序一致 |
| `disparities` | 80 | 下限 64；0.5m 需 66.5px（f=554、B=60） |
| `census_win` / `agg_win` | 5 / 3 | 资源紧张时降级顺序：`census_win=3` → 聚合降档 |
| `cost_bits` / `max_cost` | 6 / 24 | 单视差代价位宽 |
| `frac_bits` | 6 | 视差 1/64 px（16 bit = 10 位整数 + 6 位小数） |
| `focal_px` / `baseline_mm` | 554.0 / 60.0 | **TODO(待确认)**：以标定结果回填 |
| `depth_min_mm` / `depth_max_mm` | 300 / 5000 | 超出范围判无效 |
| `tex_thresh` / `uniq_thresh` | 24 / 16 | **TODO(待确认)**：用实拍数据扫描 ROC 后回填 |

## 3. 用法

```bash
# 依赖：Python 3.11+、numpy（版本 TODO(待确认)）
python run_model.py --synthetic --out output --tb-vectors --selftest
python run_model.py --left L.raw --right R.raw --out output
python run_model.py --synthetic --disparities 64 --agg-win 3 --selftest   # 做降级对比
```

`--synthetic` 生成 640×480 纹理背景（视差 10）/ 矩形前景块（视差 36）/ 弱纹理常量块，并按视差场渲染右图（含去遮挡带独立纹理，避免人造多解）。

当前基线（seed=0，默认参数）：

| 指标 | 数值 |
| --- | --- |
| 有效像素占比（真值掩膜内） | 98.7% |
| 视差误差 > 1 px 比例 | 0.16% |
| MAE | 0.043 px |
| 全图无效点比例 | 5.2%（弱纹理块 100% 判无效） |
| 单帧耗时（CPU，Python/NumPy） | 0.44 s |

## 4. 仿真向量格式（与 testbench 对接）

`--tb-vectors` 在 `output/` 下输出：

| 文件 | 格式 | 说明 |
| --- | --- | --- |
| `left.raw` / `right.raw` | uint8，W×H，行优先 | 输入灰度 |
| `disparity.raw` | uint16 LE，W×H | 定点视差（1/64 px），0 = 无效 |
| `depth.raw` | uint16 LE，W×H | 深度 mm，0xFFFF = 无效 |
| `conf.raw` | uint8，W×H | bit2 唯一性 / bit1 纹理 / bit0 范围 |
| `disparity.hex` / `depth.hex` | 每行 4 位十六进制（307200 行） | `$readmemh` 用 |
| `conf.hex` | 每行 1 位十六进制 | `$readmemh` 用 |
| `left.hex` / `right.hex` | 每行 2 位十六进制 | `$readmemh` 用 |
| `manifest.json` | JSON | 参数、时间戳、输入输出 sha256、无效点统计、自测结果 |

tb 侧约定（建议）：

1. `$readmemh("left.hex", l_mem)` → 按行/列喂入 `census_transform` / 整链；
2. 输出写到 `sim_out/disparity_out.hex`，由 `scripts/` 下的 Python 比对脚本与 `output/disparity.hex` 逐行 diff（先用打印前 N 个不一致位置的方式定位）；
3. 行缓存/窗口需要"若干行预热"，比对时从有效行（如 `y ≥ 2`）开始；
4. `.hex` 体积约 1.5 MB/文件，属可入库规模；真实相机录制的帧序列（`.raw` 大文件）已由 `.gitignore` 排除，走 LFS 或 Release 附件。

## 5. 待确认 / 后续

- `TODO(待确认)`：实际镜头 f、基线 B；模型当前用 554 px / 60 mm 估算，回填后需重算 80 级视差余量。
- `TODO(待确认)`：`tex_thresh`、`uniq_thresh` 需用真实场景扫描（无效点比例 ↔ 尺寸误差）后定。
- `TODO`：亚像素的 RTL 定点实现（除法/倒数 LUT）需在下一版模型里补一份纯整数版并复核与浮点版差异。
- `TODO`：MATLAB 版模型（可选，用于与 Python 交叉校验）；如落地放 `tools/model/matlab/`。
- `TODO`：与 OpenCV `StereoBM/StereoSGBM` 的精度对比脚本（`tools/bench/`）。
