"""合成双目场景生成器（用于离线自测与 tb 向量，不需要真实相机）。

生成规则：
  * 一个带纹理的背景平面（视差 d_bg）+ 一个矩形前景块（视差 d_fg > d_bg）
  * 一块弱纹理（常数灰度）区域，用来验证置信度 bit1 与无效点标记
  * 右图由纹理按视差场采样得到：R[y, x] = T[y, x + d(x, y)]，左图取 T[:, :W]
    因此左图像素 (x, y) 的正确对应为右图 (x - d, y)
  * 返回的 mask 标出可用于精度统计的像素（排除边界、视差不连续带、弱纹理区）
"""
from __future__ import annotations

import numpy as np

from .config import StereoConfig


def _box3(img: np.ndarray) -> np.ndarray:
    p = np.pad(img, 1, mode="edge")
    h, w = img.shape
    acc = np.zeros((h, w), dtype=np.float32)
    for dy in range(3):
        for dx in range(3):
            acc += p[dy:dy + h, dx:dx + w]
    return acc / 9.0


def make_scene(cfg: StereoConfig, seed: int = 0):
    """返回 (left, right, disp_gt, mask)。均为 (H, W)，left/right uint8。"""
    rng = np.random.default_rng(seed)
    h, w, n = cfg.height, cfg.width, cfg.disparities
    tex_w = w + n

    # 1) 纹理：8×8 随机块 + 两次 3×3 平滑 + 细噪声
    scale = 8
    ch, cw = h // scale + 2, tex_w // scale + 2
    coarse = rng.uniform(0.0, 255.0, (ch, cw)).astype(np.float32)
    tex = np.kron(coarse, np.ones((scale, scale), np.float32))[:h, :tex_w]
    tex = _box3(_box3(tex))
    # 压缩动态范围避免 0/255 饱和形成平台，再叠加高通散斑噪声（保证 5×5 窗口内有足够对比度）
    tex = 127.5 + (tex - 127.5) * 0.55
    tex = tex + rng.normal(0.0, 20.0, (h, tex_w)).astype(np.float32)
    tex = np.clip(tex, 0.0, 255.0)

    # 2) 视差场
    d_bg = max(2, n // 8)
    d_fg = max(d_bg + 4, int(round(n * 0.45)))
    disp_gt = np.full((h, w), float(d_bg), dtype=np.float32)
    r0, r1 = h * 3 // 10, h * 7 // 10
    c0, c1 = w * 32 // 100, w * 62 // 100
    disp_gt[r0:r1, c0:c1] = float(d_fg)

    # 3) 弱纹理区块（常量 128）
    fr0, fr1 = h // 10, h // 4
    fc0, fc1 = w * 70 // 100, w * 88 // 100
    tex[fr0:fr1, fc0:fc1] = 128.0

    tex_u8 = np.rint(tex).astype(np.uint8)
    left = tex_u8[:, :w].copy()
    ys = np.arange(h)[:, None]
    xs = np.arange(w)[None, :]

    # 右图按“右视图视差场”采样：前景块在右图中左移 d_fg 列
    disp_right = np.full((h, w), float(d_bg), dtype=np.float32)
    rc0, rc1 = max(0, c0 - d_fg), max(0, c1 - d_fg)
    disp_right[r0:r1, rc0:rc1] = float(d_fg)
    idx = np.clip(xs + disp_right.astype(np.int32), 0, tex_w - 1)
    right = tex_u8[ys, idx].copy()

    # 右视图去遮挡带：这些列在右图中看到的是左图被前景挡住的背景，纹理不可知。
    # 用独立随机纹理填充，避免“与左图前景文本相同”造成的人造多解。
    u = np.arange(w)
    in_left_fg = (u + d_bg >= c0) & (u + d_bg < c1)
    in_right_fg = (u >= rc0) & (u < rc1)
    disocc_cols = in_left_fg & ~in_right_fg
    n_disocc = int(disocc_cols.sum())
    if n_disocc > 0:
        noise_bg = np.clip(127.5 + rng.normal(0.0, 20.0, (r1 - r0, n_disocc)), 0, 255)
        right[r0:r1, disocc_cols] = np.rint(noise_bg).astype(np.uint8)

    # 4) 精度统计掩膜（排除边界、遮挡带、视差不连续带、弱纹理区）
    mask = np.ones((h, w), dtype=bool)
    b = 8
    mask[:b, :] = False
    mask[-b:, :] = False
    mask[:, :b] = False
    mask[:, -b:] = False
    occ_w = d_fg - d_bg
    rr0, rr1 = max(0, r0 - 7), min(h, r1 + 7)
    mask[rr0:rr1, max(0, c0 - occ_w - 7):min(w, c0 + 7)] = False   # 遮挡带 + 前景左边界
    mask[rr0:rr1, max(0, c1 - 7):min(w, c1 + 7)] = False           # 前景右边界
    flat = np.zeros((h, w), dtype=bool)
    flat[fr0:fr1, fc0:fc1] = True
    flat0 = flat.copy()
    for dy in range(-7, 8):
        for dx in range(-7, 8):
            flat |= np.roll(flat0, (dy, dx), axis=(0, 1))
    mask &= ~flat

    return left, right, disp_gt, mask
