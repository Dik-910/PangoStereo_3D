"""Census 变换与位计数工具。

RTL 对齐约定（m04_stereo_match / census_transform）：
  * 输入：8 bit 灰度（Y 分量）
  * 窗口：census_win × census_win（默认 5×5），中心像素排除，共 24 个邻域位
  * 位序：按 (dy, dx) 行优先遍历邻域（dy 从 -r 到 +r，dx 从 -r 到 +r，跳过 (0,0)），
          第 k 个邻域对应描述子的第 k 位（k 从 0 开始）
  * 位定义：neighbor < center -> 1，否则 0
  * 边界：图像外邻域用最近边缘像素复制（与 RTL 窗口边界填充策略保持一致）
"""
from __future__ import annotations

import numpy as np

_CACHE: dict[str, np.ndarray] = {}


def popcount_table16() -> np.ndarray:
    """16 bit 查表：table[x] = popcount(x)。RTL 侧可用 ROM 或 LUT 树实现。"""
    if "pop16" not in _CACHE:
        x = np.arange(1 << 16, dtype=np.uint32)
        t = np.zeros(1 << 16, dtype=np.uint8)
        for b in range(16):
            t += ((x >> b) & 1).astype(np.uint8)
        _CACHE["pop16"] = t
    return _CACHE["pop16"]


def popcount_bits(values: np.ndarray) -> np.ndarray:
    """对任意 <=32 bit 的无符号整数数组按元素求 popcount（uint8 结果）。"""
    t = popcount_table16()
    v = np.asarray(values, dtype=np.uint32)
    return t[v & 0xFFFF] + t[(v >> 16) & 0xFFFF]


def census_transform(img: np.ndarray, win: int = 5) -> np.ndarray:
    """Census 变换：返回 uint32 描述子数组（低位有效，共 win*win-1 位）。

    img: (H, W) uint8 灰度图
    """
    if win % 2 != 1 or win < 3:
        raise ValueError("win 必须为 >=3 的奇数")
    img = np.asarray(img, dtype=np.uint8)
    if img.ndim != 2:
        raise ValueError("img 必须为二维灰度图")
    r = win // 2
    h, w = img.shape
    pad = np.pad(img, r, mode="edge").astype(np.int16)
    center = img.astype(np.int16)
    out = np.zeros((h, w), dtype=np.uint32)
    bit = 0
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dy == 0 and dx == 0:
                continue
            nb = pad[r + dy: r + dy + h, r + dx: r + dx + w]
            out |= (nb < center).astype(np.uint32) << np.uint32(bit)
            bit += 1
    return out


def census_bitcount(census: np.ndarray) -> np.ndarray:
    """描述子置位数（仅用于统计；注意它反映的是邻域排序而非对比度，不作纹理度量）。"""
    return popcount_bits(census & 0xFFFFFFFF)


def neighbor_gradient_energy(img: np.ndarray) -> np.ndarray:
    """四邻域绝对差之和 |p-nb|，返回 uint16 (H, W)。用于置信度 bit1（纹理充足）。

    RTL 实现只需 4 个 abs-diff + 3 个加法，复用 Census 窗口的行缓存；边界按最近边缘复制。
    """
    img = np.asarray(img, dtype=np.uint8)
    c = img.astype(np.int16)
    p = np.pad(c, 1, mode="edge")
    left = np.abs(c - p[1:-1, :-2])
    right = np.abs(c - p[1:-1, 2:])
    up = np.abs(c - p[:-2, 1:-1])
    down = np.abs(c - p[2:, 1:-1])
    return (left + right + up + down).astype(np.uint16)
