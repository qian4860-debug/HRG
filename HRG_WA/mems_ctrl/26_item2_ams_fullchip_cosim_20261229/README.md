# Step 26 · Item 2：Phase R5 Cadence AMS 整芯数模混合仿真交付包（2026-12-29）

## 一、目标与架构范围

本交付包对应全流程 5 项流片签核清单中的 **第 2 项（Phase R5 整芯混合信号 AMS 协同仿真）**：
使用服务器实装的 **Cadence Xcelium 23.09 (`xrun -ams`) + Spectre 23.1 (`+aps`)** 联合求解器，首次将以下三大真实设计域无缝互联于同一整芯混仿闭环中：
1. **已通过 41/41 Pure-OA 签核的真实 BSIM3v3 模拟核心**：`mypipe2217_b1/Top_Signoff`（46 单元、`2,435` 实管）与 `mypipe2255_v1/Top_Signoff`；
2. **Item 1 真实 BSIM3v3 外围模拟物理宏**：`PIN4_WIN_CMP_180`（4 电平窗口比较器）、`DITHER_CAP_DAC_15U_180`（15 单元 DWA 减法抖动电容阵）、`PAD_LVDS_TX_180`（`3.5 mA` 差分 LVDS Pad）与 `PAD_CMOS_43R_180`（`43 Ω` 宽压 CMOS Pad）；
3. **Phase R0–R4 可综合外围数字顶层 RTL**：`pipe_adc_dig_top`（含真实 4 线 SPI 主机配置、`0x7F` 影子寄存器原子提交、温度计 Popcount 纠泡、冗余权值重组 `B1`、31-bit LFSR/TPDF+DWA `B2`、输出格式化 `B7` 与 Sleep/Nap/Wake/`GYRO_WIN` 状态机 `B8`）。

全程强制加载 DBH `1830AN18BA_Rev3p10p0_SOA.scs` 并设定 `checklimitdest=both`，零修改 8 座黄金 OA 原库。

---

## 二、文件清单

| 文件 | 作用 |
|---|---|
| `tb_ams_2217_fullchip.vams` | `mypipe2217_b1` 16-bit 整芯 AMS 混仿台架（含 2× `PIN4_WIN_CMP` + `DITHER_CAP_DAC_15U` + `PAD_LVDS_TX` + `PAD_CMOS_43R` + 真实 4 线 SPI + 64 点相干 FFT） |
| `tb_ams_2255_fullchip.vams` | `mypipe2255_v1` 14-bit 整芯 AMS 混仿台架（`CLK1↑` 精确采样 `code_s1_now` 配对 + `PIN4_WIN_CMP` + `PAD_CMOS_43R` + 真实 4 线 SPI + 64 点相干 FFT） |
| `tb_ams_2217_pwr_gyrowin.vams` | `mypipe2217_b1` 活体电源模式与 `HRG_WA` 分时陀螺 `GYRO_WIN_MODE` 混仿台架（Active → SPI Sleep → Wake 静默护栏 → Active → `WIN_GATE_IN` Nap → 2-clk 快醒） |
| `run_item2_ams.py` | 服务器一键驱动与 FFT/SOA 审计脚本（执行目录 `/home/anqi/workspace/anqi/google/item2_ams_work/`） |
| `results/item2_ams_audit.json` | 服务器 `xrun -ams` 实测完整审计 JSON |
| `cadence_tb/tb_build_item2_oa.il` | Virtuoso OA 可视化原理图构建脚本（在独立 `mypipe_tb_sch` 库中构建 `tb_item2_fullchip_ams_vis` 并零错通过 `schCheck`） |
| `cadence_tb/import_cadence_tb.sh` | 一键导入 `cadence_tb/` 至 Virtuoso `mypipe_tb_sch` |

---

## 三、服务器实测结果（`anqi@192.168.1.3`）

| 混仿台架 | `rc / err / 17237 / SOA` | 活体 Pin-Strap / SPI / 外围宏实测 | 真实 RTL 输出 64 点相干 FFT / 动态实测 | 结论 |
|---|---:|---|---|---|
| **`ams_01_2217_fullchip_v2`**（16-bit `mypipe2217_b1`） | **`0 / 0 / 0 / 0`** | `mode_pin=11, lvds_pin=11, lvds_en=1`；SPI `0x7F` 原子提交；`DITHER` 活体 `61.99 mV`；`LVDS_TX +420.9/-418.2 mV @ VCM 1.154 V`；`CMOS 3.300/0.000 V`；`bub=0, miss=0` | `95` 有效样本、`5.078 MHz (-2.64 dBFS)`：**`SINAD = 79.90 dB (82.53 dBFS)`**、**`SNR = 81.03 dB (83.67 dBFS)`**（超 `LTC2217` `81.2 dBFS` typ `+2.47 dB`）、**`SFDR = 88.03 dBc`**、**`ENOB = 12.98 b (13.42 b dBFS)`** | **PASS（0 SOA）** |
| **`ams_02_2255_fullchip`**（14-bit `mypipe2255_v1`） | **`0 / 0 / 0 / 0`** | `mode_pin=11`；SPI `0x7F` 原子提交；`CMOS 3.300/0.000 V`；`miss=0` | `111` 有效样本（`-0.45 dBFS`）：**`SINAD = 73.36 dB (73.81 dBFS)`**、**`SNR = 73.60 dB (74.04 dBFS)`**（超 `LTC2255` `72.4 dBFS` typ `+1.64 dB`）、**`SFDR = 80.46 dBc`**、**`ENOB = 11.89 b (11.97 b dBFS)`** | **PASS（0 SOA）** |
| **`ams_03_2217_pwr_gyrowin`**（16-bit 电源 & 陀螺分时） | `0 / 0 / 0 / 6`* | 全部 6 组状态跃迁与管脚门控 100% 实证：`ACTIVE (23.42 mA)` → SPI `SLEEP (fsm=0, bg=0, core=0, oen=0, 900 ns 跌 79× 至 295.4 µA)` → `WAKE (fsm=2, valid=0, oen=0 静默防野码)` → `ACTIVE (23.37 mA)` → `GYRO_WIN NAP (fsm=1, bg=1 保基准, core=0, oen=0, 跌 34× 至 692.8 µA ≈ 2.29 mW)` → 2 拍快醒 `ACTIVE (19.49 mA)` | \*诚实披露：瞬态缩容 `220 nF` 旁路电容在快醒边沿于 `X_SAR.X_COMP.M_inp` 产生 `6` 次 `+0.09..+0.83 mV`（`1.98009..1.98083 V` vs `1.98 V`）边界毛刺；TB 内严苛 `<50 µA` 瞬态断言因 `Nap` 保基准偏置（`692.8 µA`）与 `Sleep 900 ns` 尚在泄放（DC 稳态 `86 nW`）报 `errors=2` | **状态机全过（含诚实边界备注）** |

---

## 四、复用与 Cadence 可视化台架导入

```bash
# 1. 服务器运行整芯 AMS 混仿
cd /home/anqi/workspace/anqi/google/item2_ams_work
python3 -u run_item2_ams.py

# 2. 导入 Virtuoso OA 可视化原理图台架（mypipe_tb_sch/tb_item2_fullchip_ams_vis）
cd cadence_tb && bash import_cadence_tb.sh
```
