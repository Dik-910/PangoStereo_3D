"""立体匹配参考模型的全部可调参数。

约定：所有与 RTL 对齐的位宽/窗口参数都在这里，RTL 侧同名 parameter 必须引用同一份数值；
改参数后必须重跑 ``run_model.py --selftest`` 并更新对比表。
"""
from dataclasses import dataclass, asdict


@dataclass
class StereoConfig:
    # ---------------- 图像尺寸 ----------------
    width: int = 640
    height: int = 480

    # ---------------- 视差搜索 ----------------
    disparities: int = 80          # 视差级数 N：搜索 d = 0 .. N-1（下限 64）

    # ---------------- Census ----------------
    census_win: int = 5            # Census 窗口边长（奇数）；5 -> 24 bit，3 -> 8 bit

    # ---------------- 代价与聚合 ----------------
    agg_win: int = 3               # 局部聚合窗口边长（奇数）
    cost_bits: int = 6             # 单视差代价位宽（汉明距离最大 24，6 bit 足够）
    max_cost: int = 24             # 越界视差（x - d < 0）的代价 = 汉明最大距离

    # ---------------- 亚像素与深度 ----------------
    frac_bits: int = 6             # 视差小数位：1/64 px（16 bit = 10 位整数 + 6 位小数）
    focal_px: float = 554.0        # TODO(待确认)：由相机标定给出（单位 px）
    baseline_mm: float = 60.0      # TODO(待确认)：由双目结构/标定给出（单位 mm）
    depth_min_mm: int = 300        # 有效深度下限（mm）
    depth_max_mm: int = 5000       # 有效深度上限（mm）
    depth_invalid: int = 0xFFFF    # 深度无效标记值

    # ---------------- 置信度（3 bit） ----------------
    tex_thresh: int = 24           # bit1 纹理：|p-nb| 四邻域绝对值之和 >= 阈值（约均值 6 灰阶/边）
    uniq_thresh: int = 16          # bit2 唯一性：(次优代价 - 最优代价) >= 阈值（聚合代价单位）

    def validate(self) -> None:
        if self.width <= 0 or self.height <= 0:
            raise ValueError("width/height 必须为正")
        if self.disparities < 1 or self.disparities > self.width:
            raise ValueError("disparities 超出范围")
        if self.census_win % 2 != 1 or self.census_win < 3:
            raise ValueError("census_win 必须为 >=3 的奇数")
        if self.agg_win % 2 != 1 or self.agg_win < 1:
            raise ValueError("agg_win 必须为奇数")
        if self.frac_bits < 0 or self.frac_bits > 8:
            raise ValueError("frac_bits 需在 0..8 之间")
        if self.cost_bits < 5 or self.cost_bits > 8:
            raise ValueError("cost_bits 需在 5..8 之间（汉明距离最大 24）")
        if self.tex_thresh < 0:
            raise ValueError("tex_thresh 不能为负")
        if self.depth_min_mm >= self.depth_max_mm:
            raise ValueError("depth_min_mm 必须小于 depth_max_mm")

    @property
    def census_bits(self) -> int:
        return self.census_win * self.census_win - 1

    @property
    def disp_lsb_px(self) -> float:
        return 1.0 / (1 << self.frac_bits)

    def to_dict(self) -> dict:
        d = asdict(self)
        d["census_bits"] = self.census_bits
        d["disp_lsb_px"] = self.disp_lsb_px
        return d
