# PangoStereo 3D — PDS 批处理脚本（与 pango_stereo.pds 对应的最小流程）
# 用法：在 fpga/pds 目录下执行
#   "D:/Pango/PDS_2022.2-SP1-Lite/bin/pds_shell.exe" -file pango_stereo.tcl
# 约定：所有路径均为相对 fpga/pds 的相对路径，不要写绝对路径。
set_arch -family Logos -device PGL50H -package FBG484 -speedgrade -6

# ---- 模块一：双目采集与同步监测 ----
add_design -verilog "../rtl/m01_camera/camera_rx.v"
add_design -verilog "../rtl/m01_camera/frame_counter.v"
add_design -verilog "../rtl/m01_camera/stereo_sync_monitor.v"
add_design -verilog "../rtl/m01_camera/m01_camera_top.v"

compile -top_module m01_camera_top
synthesize -ads -frequency 100
