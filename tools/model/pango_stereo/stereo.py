"""立体匹配端到端参考模型：输入左右 8bit 灰度图，输出视差 / 深度 / 置信度。

对应计划书模块四（Census + 汉明 + 聚合 + WTA + 亚像素）与模块五（深度 + 置信度）。
本模型所有整数步骤均按定点规则实现，目标是与 RTL 逐像素一致（bit-exact）；
亚像素公式用浮点计算后量化到 1/2^frac_bits px，RTL 侧需用等价定点除法/倒数实现。
"""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np

from .census import census_transform, neighbor_gradient_energy
from .config import StereoConfig
from .match import (box_aggregate, build_confidence, disparity_to_depth_mm,
                    hamming_cost_volume, subpixel, wta)


@dataclass
class StereoResult:
    disp_q: np.ndarray        # (H, W) uint16，定点视差，单位 1/2^frac_bits px；0 = 无效
    depth_mm: np.ndarray      # (H, W) uint16，mm；0xFFFF = 无效
    conf: np.ndarray          # (H, W) uint8，bit2 唯一性 / bit1 纹理 / bit0 范围
    d0: np.ndarray            # (H, W) uint16，整数视差
    best: np.ndarray          # (H, W) uint16，最优聚合代价
    second: np.ndarray        # (H, W) uint16，次优聚合代价
    total_pixels: int = 0
    invalid_pixels: int = 0
    frac_bits: int = 6
    extra: dict = field(default_factory=dict)

    @property
    def invalid_ratio(self) -> float:
        return self.invalid_pixels / max(self.total_pixels, 1)

    @property
    def disp_px(self) -> np.ndarray:
        return self.disp_q.astype(np.float64) / float(1 << self.frac_bits)


class StereoModel:
    """Census 立体匹配参考模型（单帧，无状态）。"""

    def __init__(self, cfg: StereoConfig | None = None):
        self.cfg = cfg or StereoConfig()
        self.cfg.validate()

    def run(self, left: np.ndarray, right: np.ndarray) -> StereoResult:
        cfg = self.cfg
        left = np.ascontiguousarray(left, dtype=np.uint8)
        right = np.ascontiguousarray(right, dtype=np.uint8)
        if left.shape != (cfg.height, cfg.width) or right.shape != (cfg.height, cfg.width):
            raise ValueError(
                f"输入尺寸应为 ({cfg.height}, {cfg.width})，实际 "
                f"L={left.shape} R={right.shape}"
            )

        # 1) Census（左右各一次）
        l_cen = census_transform(left, cfg.census_win)
        r_cen = census_transform(right, cfg.census_win)

        # 2) 汉明距离代价体 + 3) 盒式聚合
        vol = hamming_cost_volume(l_cen, r_cen, cfg.disparities, cfg.max_cost)
        agg = box_aggregate(vol, cfg.agg_win)

        # 4) WTA：最优/次优
        d0, best, second = wta(agg)

        # 5) 亚像素（1/2^frac_bits px）
        disp_q = subpixel(agg, d0, cfg.frac_bits)

        # 6) 深度 + 置信度 + 无效点
        depth_f = disparity_to_depth_mm(disp_q, cfg.focal_px, cfg.baseline_mm, cfg.frac_bits)
        tex_energy = neighbor_gradient_energy(left)
        conf = build_confidence(tex_energy, best, second, depth_f, disp_q, cfg)

        bit1 = (conf >> 1) & 1
        bit0 = conf & 1
        valid = (bit1 == 1) & (bit0 == 1) & (disp_q > 0)

        depth_mm = np.full(depth_f.shape, cfg.depth_invalid, dtype=np.uint16)
        depth_mm[valid] = np.clip(np.rint(depth_f[valid]), 0, cfg.depth_invalid - 1).astype(np.uint16)
        disp_out = np.where(valid, disp_q, 0).astype(np.uint16)

        return StereoResult(
            disp_q=disp_out,
            depth_mm=depth_mm,
            conf=conf,
            d0=d0,
            best=best,
            second=second,
            total_pixels=int(left.size),
            invalid_pixels=int((~valid).sum()),
            frac_bits=cfg.frac_bits,
        )
