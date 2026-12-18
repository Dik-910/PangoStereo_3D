"""匹配代价、代价聚合、WTA、亚像素与置信度（对应 m04_stereo_match）。

与 RTL 的数值约定：
  * 汉明距离：0..24（5 bit 足够，代价寄存器 6 bit 饱和）
  * 越界视差：左图像素 x 在 d > x 时右图无对应点，代价取 max_cost = 24
  * 聚合：agg_win × agg_win 盒式求和，代价 uint16，最大 9*24 = 216（9 bit 以内）
  * WTA：代价相等时取较小视差（argmin 返回第一个最小值）
  * 亚像素：对 d* 及 d*±1 的聚合代价做抛物线拟合，偏移量限幅 [-0.5, 0.5]，
            量化到 1/2^frac_bits px，四舍五入（np.round）
  * 置信度 3 bit：
        bit2 唯一性  : second_best - best >= uniq_thresh
        bit1 纹理    : 四邻域绝对差之和 >= tex_thresh
        bit0 深度范围: d > 0 且 depth_min_mm <= Z <= depth_max_mm
"""
from __future__ import annotations

import numpy as np

from .census import popcount_bits


def hamming_cost_volume(left_census: np.ndarray, right_census: np.ndarray,
                        n_disp: int, max_cost: int = 24) -> np.ndarray:
    """计算视差代价体，返回 (N, H, W) uint8。

    cost[d, y, x] = popcount(L[y, x] ^ R[y, x - d])，x - d < 0 时取 max_cost。
    """
    if left_census.shape != right_census.shape:
        raise ValueError("左右 Census 图尺寸不一致")
    h, w = left_census.shape
    if n_disp > w:
        raise ValueError("disparities 不能大于图像宽度")
    vol = np.full((n_disp, h, w), max_cost, dtype=np.uint8)
    vol[0] = popcount_bits(left_census ^ right_census)
    for d in range(1, n_disp):
        xor = left_census[:, d:] ^ right_census[:, : w - d]
        vol[d, :, d:] = popcount_bits(xor)
    return vol


def box_aggregate(vol: np.ndarray, win: int = 3) -> np.ndarray:
    """对代价体做 win×win 盒式聚合（边界复制），返回 uint16 (N, H, W)。"""
    if win <= 1:
        return vol.astype(np.uint16)
    if win % 2 != 1:
        raise ValueError("win 必须为奇数")
    r = win // 2
    n, h, w = vol.shape
    p = np.pad(vol.astype(np.uint16), ((0, 0), (r, r), (r, r)), mode="edge")
    acc = np.zeros((n, h, w), dtype=np.uint16)
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            acc += p[:, r + dy: r + dy + h, r + dx: r + dx + w]
    return acc


def wta(agg: np.ndarray):
    """胜者全取：返回 (d0, best, second_best)。

    d0: (H, W) uint16 整数视差；best / second_best: (H, W) uint16 聚合代价。
    second_best 为除最优视差外的最小聚合代价（用于唯一性置信度）。
    """
    d0 = agg.argmin(axis=0).astype(np.uint16)
    best = np.take_along_axis(agg, d0[np.newaxis, :, :], axis=0)[0]
    masked = agg.copy()
    np.put_along_axis(masked, d0[np.newaxis, :, :], np.uint16(0xFFFF), axis=0)
    second = masked.min(axis=0)
    return d0, best, second


def subpixel(agg: np.ndarray, d0: np.ndarray, frac_bits: int = 6) -> np.ndarray:
    """抛物线亚像素拟合，返回定点视差（单位 1/2^frac_bits px）int32 (H, W)。"""
    n, h, w = agg.shape
    scale = 1 << frac_bits
    inner = (d0 > 0) & (d0 < n - 1)
    dd = np.clip(d0.astype(np.int32), 1, n - 2)
    ys, xs = np.mgrid[0:h, 0:w]
    c_l = agg[dd - 1, ys, xs].astype(np.int32)
    c_c = agg[dd, ys, xs].astype(np.int32)
    c_r = agg[dd + 1, ys, xs].astype(np.int32)
    den = c_l - 2 * c_c + c_r
    num = c_l - c_r
    off = np.zeros((h, w), dtype=np.float64)
    m = inner & (den > 0)
    off[m] = 0.5 * num[m] / den[m]
    np.clip(off, -0.5, 0.5, out=off)
    q = np.round(off * scale).astype(np.int32)
    q[~inner] = 0
    half = scale // 2
    q = np.clip(q, -half, half - 1)
    return d0.astype(np.int32) * scale + q


def disparity_to_depth_mm(disp_q: np.ndarray, focal_px: float, baseline_mm: float,
                          frac_bits: int = 6) -> np.ndarray:
    """Z = f * B / d，返回 float64 深度（mm）；d<=0 处返回 inf。"""
    d = disp_q.astype(np.float64) / float(1 << frac_bits)
    z = np.full(d.shape, np.inf, dtype=np.float64)
    ok = d > 0
    z[ok] = focal_px * baseline_mm / d[ok]
    return z


def build_confidence(texture_energy: np.ndarray, best: np.ndarray,
                     second: np.ndarray, depth_mm: np.ndarray, disp_q: np.ndarray,
                     cfg) -> np.ndarray:
    """组装 3 bit 置信度，返回 (H, W) uint8。

    texture_energy: 左图四邻域绝对差之和（neighbor_gradient_energy），uint16
    """
    bit2 = ((second.astype(np.int32) - best.astype(np.int32)) >= cfg.uniq_thresh).astype(np.uint8)
    bit1 = (texture_energy >= cfg.tex_thresh).astype(np.uint8)
    bit0 = ((disp_q > 0) & np.isfinite(depth_mm)
            & (depth_mm >= cfg.depth_min_mm) & (depth_mm <= cfg.depth_max_mm)).astype(np.uint8)
    return (bit2 << 2) | (bit1 << 1) | bit0
