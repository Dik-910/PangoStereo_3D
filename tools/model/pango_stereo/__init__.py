"""PangoStereo 3D 立体匹配参考模型（Python / bit-exact 目标）。

该包只做离线算法验证与仿真向量生成，不参与 FPGA 综合，也不依赖 Qt 上位机。
"""
from .config import StereoConfig
from .stereo import StereoModel, StereoResult

__all__ = ["StereoConfig", "StereoModel", "StereoResult"]
