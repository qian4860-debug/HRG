# `HRG_WA/adc_dig_periph` — LTC2255 (14b) / LTC2217 (16b) 统一参数化外围数字核（Phase M0–M5 & R0–R4 全闭环签核）

本目录依据 [`google_md/55_商用ADC手册外围数字块MATLAB建模与RTL编写全栈计划_LTC2217_LTC2255_20261227.md`](../google_md/55_商用ADC手册外围数字块MATLAB建模与RTL编写全栈计划_LTC2217_LTC2255_20261227.md) 独立构建，面向已通过 41/41 纯 Cadence OA 零 SOA 前仿签核的 `mypipe2255_v1`（14-bit，125 MSPS）与 `mypipe2217_b1`（16-bit，105 MSPS）两颗 DBH `1830an18ba` 180 nm Pipelined-SAR ADC，完整交付 **B0–B9 十大外围数字模块 + FPGA 接收端 IP + 模拟行为包装 + Phase M0–M5 MATLAB R2025a 定点黄金参考 + Phase R0–R4 可综合 Verilog RTL + 服务器 Synopsys 全流程（VCS + DC 180 nm + PrimeTime 多角 STA + Formality LEC + 180 nm 门级 VCS 仿真）**。

全部审计对比与闭环细节见 [`google_md/57_服务器数字外围电路DSH实现穿透审计与adc_dig_periph全栈M0至R4闭环签核报告_20261228.md`](../google_md/57_服务器数字外围电路DSH实现穿透审计与adc_dig_periph全栈M0至R4闭环签核报告_20261228.md)。

---

## 一、目录结构

```text
HRG_WA/adc_dig_periph/
├── README.md                          # 本文件
├── docs/
│   ├── REGISTER_MAP.md                # 0x00–0x7F 寄存器映射与 0x7F 影子原子提交协议
│   └── VECTOR_FORMAT.md               # 14 组冻结回归向量 .in/.exp/.cfg.hex 协议
├── matlab/
│   ├── core/                          # B0–B9 定点位精确核 + 模拟非理想行为模型（20 个 .m）
│   ├── metrics/                       # IEEE Std 1241 FFT、INL/DNL 直方图、SSN 翻转耦合模型
│   ├── replay_spectre_oa_csv.m        # Phase M0：16 份真实 Step-23/24 Pure-OA CSV 回放
│   ├── run_phase_m1_dither.m          # Phase M1：31b LFSR/TPDF + 1 阶 DWA 失配整形
│   ├── run_phase_m2_cal_sign_lms.m    # Phase M2：2-tap e_hp2 无偏双速 Sign-LMS + 前台 LUT
│   ├── run_phase_m3_emi_abp_rand.m    # Phase M3：ABP + RAND 地弹/杂散抑制与全码逆解扰
│   ├── run_phase_m4_interface.m       # Phase M4：OF/格式/PN9-511/PN23/Demux/FSM/64 态 Pin-Strap
│   ├── run_phase_m5_freeze_vectors.m  # Phase M5：冻结 14 组 93,384 拍全 SPI 黄金向量 + SHA-256
│   └── run_all_matlab.m               # 一键全量 MATLAB 门禁总入口
├── vectors/
│   ├── oa_real/                       # 16 份 Step-23/24 真实 Spectre Pure-OA CSV
│   └── regression/                    # 14 组 .in.hex / .exp.hex / .cfg.hex + manifest.json
├── rtl/
│   ├── inc/adc_dig_params.vh          # 全局参数、寄存器地址与默认权值常量
│   ├── core/                          # pipe_adc_dig_top + B0–B9 11 份纯可综合 Verilog-2001/2005
│   ├── rx_fpga/                       # adc_rx_descrambler.v + 任意相自锁 adc_rx_prbs_chk.v
│   ├── beh_wrappers/                  # 模拟 4 电平比较器 + CMOS/LVDS IO Pad 行为包装
│   ├── tb/                            # 5 套 SystemVerilog Scoreboard TB + 服务器一键签核脚本
│   └── syn/                           # constraints.sdc + DC/PT/FM 180nm 脚本 + Artix-7 OOC 脚本
└── results/
    ├── matlab_summary.json / m0..m4   # MATLAB R2025a 全 6 阶段实测 JSON
    └── rtl/                           # 服务器 VCS / DC / PT / FM / 门级 VCS 精简签核证据（35 文件）
```

---

## 二、Phase M0 → M5 MATLAB 定点建模实测总览（MATLAB R2025a，ALL_PASS = 1）

| 阶段 | 核心验证项 | 关键实测指标 | 结论 |
|---|---|---|---|
| **M0** | 16 份 Step-23/24 真实 Pure-OA CSV 回放 | `2255` 核心：`Q8` 与 **14-bit 实整数输出**均 `70.8016 dB / 79.6776 dBc`（`ΔSINAD = 0.0000 dB`，`maxDiff = 0.0000 LSB`，`sat = 0`，根除 `-0.732 dB` 截断损失）；`2217` 5M：`Q8` `79.9349 dB (Δ=2.71e-7 dB)`，16-bit 整数 `80.2030 dB / 87.9800 dBc`（`sat = 0`） | **PASS** |
| **M1** | `B2` 31-bit 不重叠抽头 LFSR + TPDF + DWA | `-25 dBFS` `TPDF+DWA` `SFDR` `73.30 → 87.26 dBc`（`100.82 → 114.78 dBFS`，**`+13.96 dB`**），噪底抬升 `+0.448 dB (< 0.5 dB)`；`-1 dBFS` 抬升 `+0.069 dB`；1.5% 失配 Dither Cap-DAC 经 1 阶 DWA 低频噪声降 **`+10.17 dB`**；`ua=[23:20], ub=[30:27]` `65,536/65,536` 唯一且 `|corr|=0.00120` | **PASS** |
| **M2** | `B3` 2-tap `e_hp2` 无偏后台 Sign-LMS + 前台 LUT | 活信号 `-2 dBFS (+1.5% W1)`：`SINAD 52.88 → 79.07 dB (+26.2 dB)`、`SFDR 66.75 → 94.71 dBc`、`W1_err -25.53 → +0.511 LSB`；`-1.5%`：`53.14 → 79.72 dB`；双音 IMD3：`36.27 → 65.74 dB`；HRG 6.8 kHz 载波+DC：`50.33 → 77.82 dB`、`SFDR 104.45 dBc`；`α` 单独收敛（`0.75/0.90/1.10 → err ≤ 1.11e-3`）；`CAL_FREEZE=1` 零漂移；前台 `LUT_S1` `SFDR 81.58 → 100.16 dBc (+18.58 dB)` | **PASS** |
| **M3** | `B5` `ABP + RAND` EMI/SSN 抑制与全码解扰 | `65,536 × 4` 全码逆解扰 `0` 错；中轨 `0x7FFF↔0x8000` 翻转净不平衡 `14 → 2`（**`7.0×`**）；`-40 dBFS` `ABP` 降 `maxCM 13→5`、`ABP+RAND` 抑杂散 **`+12.48 dB`**；`-1 dBFS` `RAND` **`+15.30 dB`** / `ABP+RAND` **`+15.06 dB`** | **PASS** |
| **M4** | `B4/B6/B7/B8/B9` 接口、BIST、FSM 与延迟 | `B4` 饱和/补码/偏移/格雷全过；`PN9` 周期严格 `511`、`PN23` 展开校验全过；`B7` Demux 奇偶拍全过；`B8` Sleep/Nap/Wake/DCS/`GYRO_WIN` 4 拍快醒全过；`B9` 64 态 Pin-Strap 全过（`DITH_PIN=1` 自动置 `DITH_SUB_EN=1`）；延迟严格 `2255=5`、`2217=7`、`LOW_LAT_EN=3` | **PASS** |
| **M5** | 黄金测试向量冻结 | 冻结 `v01..v14` 共 **14 组 / 93,384 拍**（全部带完整 4 线 SPI 配置脚本 `.cfg.hex` + SHA-256 `manifest.json`） | **PASS** |

---

## 三、Phase R0 → R4 服务器 ASIC 全流程签核实测总览

运行环境：`anqi@192.168.1.3` 隔离目录 `/home/anqi/workspace/anqi/google/adc_dig_periph_work/`（**黄金 OA 原库与 DSH 目录 100% 零触碰**）；工具链：Synopsys VCS `O-2018.09-SP2`、DC `L-2016.03-SP1`、PrimeTime `O-2018.06-SP1`、Formality `O-2018.06-SP1`、DBH 180 nm 标准单元库 `DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10`。

### 3.1 Synopsys VCS RTL Scoreboard（4/4 ALL PASS，0 错）

| 测试台 | 覆盖内容 | 实测结果 | 证据 |
|---|---|---|---|
| `vectors_14` | 14 组黄金向量（**93,384 拍**），100% 经真实 4 线 SPI + `0x7F` 原子影子提交配置（**零后门**），含真实 OA CSV、活信号 65k 拍 `W1` LMS 轨迹、实时 `LUT_S1`/`W_SAR_TRIM`、`BUBBLE`/`DONE_MISS` RO 计数与 `0x00=0x40` 清零、双芯 `LOW_LAT_EN=1` 3 拍旁路 | **`vectors=14 cycles=93384 errors=0 -> ALL_14_VECTORS_PASS`** | [`results/rtl/vcs/vectors_14/sim.out`](results/rtl/vcs/vectors_14/sim.out) |
| `spi_cdc_stress` | 64 态 Pin-Strap 上电锁存 + 1,000 次跨异步域 SPI 影子写入与 `0x7F` 原子提交 + 软复位 + 读回 | **`trials=1000 pin64_err=0 tear_err=0 commit_err=0 read_err=0 rst_err=0 -> SPI_CDC_STRESS_PASS`** | [`results/rtl/vcs/spi_cdc_stress/sim.out`](results/rtl/vcs/spi_cdc_stress/sim.out) |
| `rx_loopback` | 8 模式 × 65,536 全码 `ABP+RAND` 发射/接收解扰 + **任意相自锁** PN9（偏移 0/17/137/500 + 注错重锁）+ PN23 中途失锁自锁（`off=137`, `100,014` 拍） | **`errors=0 -> RX_LOOPBACK_BIST_PASS`** | [`results/rtl/vcs/rx_loopback/sim.out`](results/rtl/vcs/rx_loopback/sim.out) |
| `b8_b7_pads` | `B8` Sleep/Nap/Wake/DCS/`GYRO_WIN` + `B7` Full/Demux/LP-LVDS/Std-LVDS/DDR + 模拟 4 电平比较器与 IO Pad 行为模型 | **`B8_B7_DIRECTED errors=0 -> B8_B7_DIRECTED_PASS`** | [`results/rtl/vcs/b8_b7_pads/sim.out`](results/rtl/vcs/b8_b7_pads/sim.out) |

### 3.2 DBH 180 nm DC 综合 + PrimeTime 多角 STA + Formality LEC + 门级 VCS（3/3 目标全绿）

| 目标配置 | DC SS Setup (`WNS/TNS/Viol`) | DC Hold / `TIM-052` | 总面积 (`µm²`) / 单元 / FF | PrimeTime SS Setup / FF Hold | Formality RTL-vs-Gate LEC | 180 nm 门级 VCS 仿真 |
|---|---|---|---|---|---|---|
| **`2255` @ `125 MHz (8.00 ns)`** (`CHIP_ID=0`) | **`0.00 / 0.00 / 0`**（关键路径 `7.59 ns`） | `0` / **`0`** | **`173,741.30`**（`9,236` / `1,479`） | **`0.00 (MET)`** / **`+0.02 (MET)`** | **`Verification SUCCEEDED`**（`1,681/1,681`，`0` 错，`17 s`） | `3` 向量 `2,841` 拍 **`errors=0`** |
| **`2217` @ `105 MHz (9.52 ns)`** (`CHIP_ID=1`) | **`0.00 / 0.00 / 0`**（关键路径 `9.13 ns`） | `0` / **`0`** | **`192,677.10`**（`9,541` / `1,594`） | **`0.00 (MET)`** / **`+0.02 (MET)`** | **`Verification SUCCEEDED`**（`1,796/1,796`，`0` 错，`17 s`） | `4` 向量 `4,968` 拍 **`errors=0`** |
| **`2217` @ `125 MHz (8.00 ns)`**（超频余量） | **`0.00 / 0.00 / 0`**（关键路径 `7.60 ns`） | `0` / **`0`** | **`191,895.60`**（`10,012` / `1,594`） | **`0.00 (MET)`** / **`+0.02 (MET)`** | **`Verification SUCCEEDED`**（`1,796/1,796`，`0` 错，`20 s`） | `4` 向量 `4,968` 拍 **`errors=0`** |

> **未完成边界诚实声明**：本机与服务器 `anqi@192.168.1.3` 均未安装 Xilinx Vivado（已备妥 Artix-7 综合脚本 [`rtl/syn/artix7_ooc.tcl`](rtl/syn/artix7_ooc.tcl)，待接入 Vivado 环境即可直接运行）；Phase R5（与 Pure-OA 模拟核 Cadence AMS 整芯混仿及版图后 PEX/APR）按计划留待下一阶段推进。

---

## 四、一键复现命令

```powershell
# 1. 本机 MATLAB R2025a 运行全套 Phase M0 -> M5（含 14 组黄金向量生成）
& "G:\matlab\bin\matlab.exe" -batch "addpath(genpath('G:\学习资料\HRG\HRG_WA\adc_dig_periph\matlab')); run_all_matlab();"
```

```bash
# 2. 服务器 anqi@192.168.1.3 一键运行 VCS RTL + 3 目标 DC/PT/FM + 3 目标门级 VCS 仿真
bash /home/anqi/workspace/anqi/google/adc_dig_periph_work/rtl/tb/run_server_signoff.sh \
     /home/anqi/workspace/anqi/google/adc_dig_periph_work
```
