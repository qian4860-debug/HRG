# M5 冻结向量格式

`vectors/regression/manifest.json` 给出 12 组的 chip_id、样本数、latency、cfg 快照
与 SHA-256。每组三个文本 hex 文件：

## `*.cfg.hex`

8 行 16-bit，每行 `{addr[15:8], data[7:0]}`，地址 0x01…0x08。TB 在复位后按序
通过 `dbg_we/addr/wdata` 写入。RTL 与 MATLAB 共用此 8 字节映射。

## `*.in.hex`

每行 32-bit，每条为一次接受采样：

| 位 | 含义 |
|---|---|
| [0] | in_valid（向量中恒 1） |
| [1] | sar_done |
| [16:2] | s1_code：2255 低 4 位为二补码；2217 为 T1..T15（bit0=T1） |
| [30:17] | sar_bits[13:0]；2255 用低 12 位，bit11 对应最大权 1024 |
| [31] | win_gate_in（向量恒 0） |

## `*.exp.hex`

每行 60-bit（15 hex digits），对应每个 valid 输出：

| 位 | 含义 |
|---|---|
| [15:0] | out_data（14-bit 参数时高 2 位为 0） |
| [16] | out_of |
| [32:17] | DA data |
| [33] | DA OF |
| [49:34] | DB data |
| [50] | DB OF |
| [51] | da_oen |
| [52] | db_oen |
| [53] | lvds_mode_en |
| [56:54] | lvds_curr_sel |
| [57] | lvds_term_on |
| [58] | ddr_lvds_mode |
| [59] | valid=1 |

## 12 组覆盖

| # | 名称 | chip | n | 重点 |
|---|---|---|---|---|
| 1 | v01_2255_oa_real_core | 2255 | 256 | Step-23 真实 OA 码流，默认 Full CM/Offset |
| 2 | v02_2255_pn9_demux | 2255 | 512 | PN9+BIST、2's Comp、1:2 Demux |
| 3 | v03_2255_abp_rand | 2255 | 1024 | ABP+RAND、全速率 CMOS |
| 4 | v04_2255_tpdf_dwa | 2255 | 2048 | TPDF amp3、DWA、延迟对齐减法 |
| 5 | v05_2255_lms_alpha | 2255 | 8192 | 后台 Sign-LMS 实时循环 |
| 6 | v06_2255_pn23_lvds_gray | 2255 | 1024 | PN23、Gray、二补、Std LVDS、终端 |
| 7 | v07_2217_oa_real_core | 2217 | 64 | Step-24 真实 OA 码流 |
| 8 | v08_2217_pn23_lvds | 2217 | 1024 | PN23、Std LVDS、ILVDS=3 |
| 9 | v09_2217_uniform_dwa_abp_rand | 2217 | 4096 | Uniform、DWA、ABP+RAND |
| 10 | v10_2217_ramp_ddr_lvds | 2217 | 512 | Ramp、DDR LVDS 2:1 预驱、终端 |
| 11 | v11_2217_lms_alpha_200k | 2217 | 200000 | 200,000 拍后台 LMS |
| 12 | v12_2217_custom_gray | 2217 | 512 | 自定义 BIST 码、Gray、二补 |

合计 **219,264** 样本。RTL 顶层 latency：2255=5、2217=7 拍；TB 同时验证首个有效
周期与逐拍连续 valid，无额外 valid 混入。

M0 回放用的真实 CSV 及规范逆映射算法在 `matlab/core/adc_canonical_sar_bits.m`；
该逆映射有一个自由度（两个相同桥接权），选有符号和范围内可表示的一组，再用
B1 重组得到与原 `sar_w` 完全相同的整数和。
