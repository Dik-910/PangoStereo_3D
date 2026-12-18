#!/usr/bin/env python3
"""PangoStereo 3D 立体匹配参考模型命令行入口。

用法示例：
  # 合成场景自测（并导出 tb 向量）
  python run_model.py --synthetic --out output --tb-vectors --selftest

  # 真实图像对（左右各一张 640×480 8bit 灰度 .raw）
  python run_model.py --left L.raw --right R.raw --out output

输出（写入 --out 目录）：
  disparity.raw   uint16 LE，定点视差（1/2^frac_bits px），0 = 无效
  depth.raw       uint16 LE，mm，0xFFFF = 无效
  conf.raw        uint8，3 bit 置信度
  manifest.json   参数、输入输出 sha256、无效点比例、耗时
  --tb-vectors 时额外输出 disparity.hex / depth.hex / conf.hex / left.hex / right.hex
"""
from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))

from pango_stereo import StereoConfig, StereoModel  # noqa: E402
from pango_stereo.synthetic import make_scene  # noqa: E402
from pango_stereo.vectorio import (load_gray8, save_raw, sha256_file,  # noqa: E402
                                   write_memh, write_manifest)


def evaluate(result, disp_gt: np.ndarray, mask: np.ndarray) -> dict:
    """在合成场景的真值掩膜上统计视差误差。"""
    est = result.disp_px
    valid = result.disp_q > 0
    covered = mask & valid
    err = est[covered] - disp_gt[covered]
    abs_err = np.abs(err)
    total = int(mask.sum())
    return {
        "eval_pixels": total,
        "valid_ratio_in_mask": float(covered.sum() / max(total, 1)),
        "bad_pixel_ratio_gt1px": float((abs_err > 1.0).sum() / max(covered.size, 1)),
        "mae_px": float(abs_err.mean()) if covered.any() else float("nan"),
        "rmse_px": float(np.sqrt((err ** 2).mean())) if covered.any() else float("nan"),
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="PangoStereo 3D stereo reference model")
    src = ap.add_mutually_exclusive_group(required=True)
    src.add_argument("--synthetic", action="store_true", help="使用内置合成场景")
    src.add_argument("--left", type=str, help="左图 .raw（uint8, W*H）")
    ap.add_argument("--right", type=str, help="右图 .raw（uint8, W*H）")
    ap.add_argument("--out", type=str, default="output", help="输出目录")
    ap.add_argument("--width", type=int, default=640)
    ap.add_argument("--height", type=int, default=480)
    ap.add_argument("--disparities", type=int, default=80)
    ap.add_argument("--census-win", type=int, default=5)
    ap.add_argument("--agg-win", type=int, default=3)
    ap.add_argument("--frac-bits", type=int, default=6)
    ap.add_argument("--focal-px", type=float, default=554.0)
    ap.add_argument("--baseline-mm", type=float, default=60.0)
    ap.add_argument("--seed", type=int, default=0, help="合成场景随机种子")
    ap.add_argument("--tb-vectors", action="store_true", help="额外导出 $readmemh 文本")
    ap.add_argument("--selftest", action="store_true", help="与合成真值比对并断言")
    args = ap.parse_args()

    cfg = StereoConfig(
        width=args.width, height=args.height, disparities=args.disparities,
        census_win=args.census_win, agg_win=args.agg_win, frac_bits=args.frac_bits,
        focal_px=args.focal_px, baseline_mm=args.baseline_mm,
    )
    cfg.validate()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    if args.synthetic:
        left, right, disp_gt, mask = make_scene(cfg, seed=args.seed)
        save_raw(out / "left.raw", left)
        save_raw(out / "right.raw", right)
        src_info = {"kind": "synthetic", "seed": args.seed}
    else:
        if not args.right:
            ap.error("--left 与 --right 需同时提供")
        left = load_gray8(args.left, cfg.width, cfg.height)
        right = load_gray8(args.right, cfg.width, cfg.height)
        disp_gt, mask = None, None
        src_info = {"kind": "raw", "left": str(args.left), "right": str(args.right)}

    t0 = time.perf_counter()
    result = StereoModel(cfg).run(left, right)
    dt = time.perf_counter() - t0

    save_raw(out / "disparity.raw", result.disp_q)
    save_raw(out / "depth.raw", result.depth_mm)
    save_raw(out / "conf.raw", result.conf)

    if args.tb_vectors:
        write_memh(out / "disparity.hex", result.disp_q, 4)
        write_memh(out / "depth.hex", result.depth_mm, 4)
        write_memh(out / "conf.hex", result.conf, 1)
        write_memh(out / "left.hex", left, 2)
        write_memh(out / "right.hex", right, 2)

    manifest = {
        "config": cfg.to_dict(),
        "input": src_info,
        "stats": {
            "pixels": result.total_pixels,
            "invalid_pixels": result.invalid_pixels,
            "invalid_ratio": round(result.invalid_ratio, 6),
            "elapsed_s": round(dt, 3),
        },
        "outputs": {name: sha256_file(out / name)
                    for name in ("disparity.raw", "depth.raw", "conf.raw")},
    }

    if disp_gt is not None and args.selftest:
        ev = evaluate(result, disp_gt, mask)
        manifest["selftest"] = ev
        print("=== selftest (synthetic) ===")
        for k, v in ev.items():
            print(f"{k:>24}: {v}")
        ok = (ev["valid_ratio_in_mask"] > 0.98 and ev["bad_pixel_ratio_gt1px"] < 0.01
              and ev["mae_px"] < 0.15)
        print(f"{'PASS' if ok else 'FAIL'}")
        write_manifest(out / "manifest.json", manifest)
        return 0 if ok else 1

    write_manifest(out / "manifest.json", manifest)
    print(f"done: {result.total_pixels} px, invalid {result.invalid_ratio*100:.2f}%, "
          f"{dt:.2f}s -> {out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
