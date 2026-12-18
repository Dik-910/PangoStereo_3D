"""仿真向量的读写约定（与 testbench 的 $readmemh 对接）。

统一定义（详见 tools/model/README.md 第 4 节）：
  * 灰度图  : uint8  row-major 二进制 .raw，长度 W*H
  * 视差图  : uint16 little-endian .raw，定点 1/2^frac_bits px，0 = 无效
  * 深度图  : uint16 little-endian .raw，mm，0xFFFF = 无效
  * 置信度  : uint8 .raw，低 3 bit 有效
  * memh    : 纯文本，每行一个十六进制数（零填充），供 Verilog $readmemh 读取
              视差/深度 4 位十六进制，置信度 1 位
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

import numpy as np


def load_gray8(path: str | Path, width: int, height: int) -> np.ndarray:
    data = np.fromfile(str(path), dtype=np.uint8)
    if data.size != width * height:
        raise ValueError(f"{path}: 期望 {width*height} 字节，实际 {data.size}")
    return data.reshape(height, width)


def save_raw(path: str | Path, arr: np.ndarray) -> None:
    """按小端、行优先写出二进制（数值类型位宽由 dtype 决定）。"""
    a = np.ascontiguousarray(arr)
    if a.dtype.byteorder == ">":
        a = a.byteswap().astype(a.dtype.newbyteorder("<"))
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    a.tofile(str(path))


def load_raw(path: str | Path, dtype: np.dtype, width: int, height: int) -> np.ndarray:
    data = np.fromfile(str(path), dtype=np.dtype(dtype).newbyteorder("<"))
    if data.size != width * height:
        raise ValueError(f"{path}: 期望 {width*height} 个元素，实际 {data.size}")
    return data.reshape(height, width)


def write_memh(path: str | Path, arr: np.ndarray, digits: int) -> None:
    """把数组平铺后写成 $readmemh 文本：每行一个零填充十六进制数。"""
    flat = np.ascontiguousarray(arr).ravel()
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    with open(str(path), "w", encoding="ascii", newline="\n") as f:
        f.write("\n".join(f"{int(v):0{digits}X}" for v in flat))
        f.write("\n")


def sha256_file(path: str | Path) -> str:
    h = hashlib.sha256()
    with open(str(path), "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def write_manifest(path: str | Path, manifest: dict) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    with open(str(path), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
        f.write("\n")
