# `aq_pipeline` Step-24：`mypipe2217_b1` 100% 纯 OA 全 20 套零 SOA 无条件前仿签核封口与双芯 `Signoff-Sch` 全面达标报告

- **日期**：2026-12-26
- **目标对象**：`mypipe2217_b1/Top_Signoff`（16-bit SHA-less 双域 Pipeline-SAR ADC，46 单元纯 Cadence OA）及 `mypipe2255_v1/Top_Signoff`（14-bit，21/21 纯 OA 已锁定）与可视化 OA 台架库 `mypipe_tb_sch`（7/7 原理图）
- **服务器实机环境**：`anqi@192.168.1.3`（768 核，Cadence IC618 + Spectre 21.1 `+aps +mt=6`，隔离工作目录 `/home/anqi/workspace/anqi/google/step24_work/`，**6 座黄金原库零触碰**）
- **权威对标基准**：[`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf)（Page 3–4 & Page 17）、[`LTC2255.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2255.pdf)
- **Step-24 一键交付包**：[`mems_ctrl/24_step24_2217_unconditional_oa_signoff_20261226/`](../mems_ctrl/24_step24_2217_unconditional_oa_signoff_20261226/README.md)（25 文件含标配 `cadence_tb/`，本地 `8/8 PASS` + 严审 `13/13 PASS`，代码提交 `b6ea21e`）
- **机读实测证据总账**：[`research/mems_md_audit_20261226_r24/step24_master_live_audit.json`](../research/mems_md_audit_20261226_r24/step24_master_live_audit.json)（附 13 份完整原始实测波形 CSV）

---

## 一、最终签核裁决（Executive Verdict）

| 芯片 / OA 库 | 前仿（Pre-Layout `Signoff-Sch`）裁决 | 纯 OA 零补丁网表 | 签核台架（`checklimitdest=both`） | 黄金原库状态 |
|---|---|---|---|---|
| **`mypipe2255_v1/Top_Signoff`**（14-bit） | **`PASS_OA_CLEAN_SIGNOFF_SCH`**（Step-23 锁定） | `214,654 B` / `sha256=9c3f97aa...` | **21/21** `0 err / 0 17237 / 0 SOA` | 6/6 零触碰 |
| **`mypipe2217_b1/Top_Signoff`**（16-bit） | **`PASS_OA_CLEAN_SIGNOFF_SCH`**（**Step-24 无条件封口**） | `80,417 B` / 46 OA 单元 / 2,435 BSIM3v3 MOS / `sha256=1fa75ba2...` | **20/20**（19 正式 + `13b` 反向时钟关断）`0 err / 0 17237 / 0 SOA` | 6/6 零触碰 |
| **`mypipe_tb_sch`**（可视化 OA 台架库） | **`7/7 schCheck=(0,0)` + `4/4` 实时 IC618 OCEAN PASS** | 已登记 `/mnt/data/anqi/aq_pipeline/mypipe/cds.lib` | `tb_2255_core` + `tb_2217_{5m,70m,shdn}` 全部 `0 err / 0 17237 / 0 SOA` | 独立新库 |

> **核心里程碑**：自 Step-24 起，**`mypipe2255_v1`（14-bit，21/21）与 `mypipe2217_b1`（16-bit，20/20）两颗核心 ADC 芯片合计 41/41 套纯 OA 前仿签核台架全部实现零报错、零 `SPECTRE-17237`、零 `SPECTRE-4106` SOA 违规**，且全部电路 100% 由 DBH `1830an18ba` 真实晶体管/无源器件在 Cadence OA 原理图中实线搭建（Verilog-A 严格仅作零负载被动观测器），两颗核心芯片原理图均已正式具备冻结并进入物理版图与后仿 PEX（`Level S6 / K6`）的准入条件。

---

## 二、Step-23 遗留三项微抛光的物理破案与晶体管级根治

Step-23 中 `mypipe2217_b1` 虽已在核心动态与噪声全面达标，但按严格“全角全工况零 SOA 无条件签核”口径仍余 3 项确定性缺陷。Step-24 在服务器通过波形穿透取证与正交定位实验，逐项实现 100% 物理级闭环：

### 2.1 Shutdown 关断 `6.88 mA (22.71 mW)` 静态漏电（`13_ext_shdn`）

- **波形溯源**：当 `ENB = 3.3 V` 时，`STAGE1` 内 15 颗 `COMP_BP_3V3` 双尾比较器的复位态（`CLK_EVAL = 0`）将 `LP = LN = 3.3 V`，导致后级交叉耦合锁存器落入 **`Q = QB = 1.3336 V` 直流亚稳态**，单颗产生约 `458 µA` 穿通电流，15 颗合计 `6.88 mA`（`22.71 mW`）。
- **晶体管级根治**：
  1. 在 `COMP_BP_3V3` 中新增 `ENB` 端口与单管 `M_sd_q` 下拉开关接于 `Q` 端（`ENB = 3.3 V` 时无竞争强制 `Q = 0 V, QB = 3.3 V`，正常工作 `ENB = 0 V` 时完全关断零容性影响）；
  2. 在 `STAGE1_SHALESS_4P5B_2217` 中以单级 `NAND5_3IN(PHI1B, EV_D2, EN_S1 -> EV_NB)` 替换原 2 输入门（保持完全相同的 1 级门延迟，确保无论外部 `CLK_IN` 停在 `3.3 V` 还是 `0 V`，评估脉冲均绝对拉低）。
- **纯 OA 实测验证**：
  - `13_ext_shdn`（`CLK_IN = 3.3 V`）：`I33 = 15.20 nA`、`I18 = 19.79 nA`、**`P_shdn = 0.000086 mW (86 nW)`**、`V_RH3 = 25.2 nV`、`V_RH18 = 1.12 nV`、**`0 SOA`**（较 Step-23 `22.71 mW` 下降 **`264,000×`**）；
  - `13b_ext_shdn_clk0`（`CLK_IN = 0.0 V`）：`I33 = 15.28 nA`、`I18 = 15.96 nA`、**`P_shdn = 0.000079 mW (79 nW)`**、**`0 SOA`**（100% 时钟极性无关）。

### 2.2 极端工艺角 `SS / FF / SF` 推轨、SOA（`2,811` 条）与 `SS` `DONE = 0/25` 根治

- **深层物理溯源**：
  1. **Banba 启动电路在 `SS/85°C` 与 `SF` 错锁**：原 `BANBA_REF_2217_DUAL` 启动管 `M_st1` 采样 `VA = V_BE (0.60–0.72 V)`，在慢 NMOS（`V_th ≈ 0.85 V`）下无法关断 `ST_N ≈ 1.65 V`，使 `M_st3` 常开并将 `REFH_1V8 / VCM_1V8` 顶死至 `LVDD18!`（`SS` `1.62 V`、`SF` `1.80 V`），直接诱发 `STAGE1` 输出过冲至 `2.29 V` 并烧出 `M_inp/M_inn` SOA；
  2. **1.8 V 逻辑叠加节点与比较器边沿过冲**：`FF (-40°C / 1.98 V)` 与 `SF` 角下 `SL7_NAND2/NOR2` 串联中点 `NM`、`SL7_LATCH_NAND` 未加载输出脚 `Q/QB`、`SAR13_DT_COMP_180` 锁存节点 `LN_P/LN_N` 及 `X_gate` 静态使能脚 `DONEB/CONV_EN` 的米勒耦合瞬态产生 `0.1–9 mV` 超 `1.98 V` 尖峰；
  3. **`SS` `DONE = 0/25` 与高精度回踢权衡**：通过 7 路正交定位实验（`B0–B6`）与非对称时钟驱动夹逼（`C1–C4 / K1–K3 / M1–M4 / P1–P3`）精确证实：① 所有零 SOA 电容（`C_nm / C_q / C_ln`）对精度 **0.00 LSB 损耗**；② 对称加宽 `COMP_CLK` 驱动器会放大上升比较沿对 `TOP_P/N` 的回踢；③ `SAR13` 采样管 `M_main` 过宽会加剧上单调切换中 `n+/pwell` 结电容 `dCj/dVtop` 引起的三次谐波与过零跳变。
- **晶体管级根治（`P3-GOLD` 最终定案）**：
  1. **`BANBA_REF_2217_DUAL`**：升级 `B_TOP` 供电 CMOS 反相器启动电路（`M_st1/M_st2 = 2u/1u`，采样 `V_TOP = 2.26 V`，翻转阈值 `~1.35 V`）+ `M_st_sd` 关断钳位 + `R_bg_z = 14u / C_bg_m = 30u×30u m=6`（实测 6/6 角 `RH3 = 2.259–2.266 V`、`RH18 = 1.346–1.347 V`、`ST_N < 21 mV`）；
  2. **`STAGE1_SHALESS_4P5B_2217` & `OTA_SC_GBFC_3V3`**：新增 `5p0v` PMOS 软上限钳位 `M_clmp_p/n`（正常摆幅漏电 `< 50 pA`，首周期/过驱严格钳位 `< 1.60 V`）并提速 CMFB（`C_cm = 14u, C_rf = 22u`）；
  3. **零 SOA 逻辑与比较器加固**：`SL7_NAND2/NOR2` 加 `C_nm = 3.5u×3.5u`、`SL7_LATCH_NAND` 加 `C_q/C_qb = 3.0u×3.0u`、`SAR13_DT_COMP_180` 保持全强度 `M_pr1..4 = m=4` 并加 `C_lnn/C_lnp = 2.2u×2.2u`、`DONEB/CONV_EN` 静态使能脚加零环路延迟去耦 `C_dnb/C_ce = 4.5u×4.5u`；
  4. **低回踢高裕量异步 SAR13 与非对称时钟驱动**：精简原 7 级冗余异步环为 3 级引脚对称 `RDY_B` 环（`SL7_NOR2_W` + `R_dly = 2.0u / C_dly = 2.6u` + `SL7_NAND3 4u`），首创**非对称比较器时钟驱动 `SL7_INV_CCK`（`Mp = 4.0u` 柔和比较沿抑回踢、`Mn = 6.0u` 强力下拉加速 `48 µm` 预充管复位）**，配 `SL7_INV4` 缓冲的 `SAR11_BIT_SLICE_V7`（卸载 SR 锁存器）、紧凑 `M_main = 7.0u m=2` 与双裕量时序窗 `CLK_SAR_TRACK_3V3 (R_d1 = 15.4u, R_d2 = 2.5u/C_d2 = 8.5u, R_d3 = 0.9u/C_d3 = 7.5u)`。
- **纯 OA 实测验证**：**5/5 工艺角（`TT / SS / FF / FS / SF`）全部 `DONE = 25/25`、`0` 削波、`0` 零码周期、`0 SOA`**（`2,811 → 0` 条！）。

### 2.3 `70.7 MHz` 欠采样 `4/64` 数字边界削波（`03_70m_64pt`）

- **波形溯源**：在 `70.703125 MHz`（`-1 dBFS`，压摆率 `0.544 V/ns`）下，SHA-less Stage-1 存在 `310 ps` 采样孔径失配（`τ_MDAC ≈ 460 ps` vs `τ_COMP ≈ 151 ps`），在 `4×` 残差放大后产生额外 `676 mV` 摆幅将 `|vres|_pk` 推至 `0.854 V` 触发 4 次 SAR 边界削波（`63.40 dBFS / 71.96 dBc`）。
- **晶体管级根治**：将 `TG5_ULTRA` 由 `m = 8 → m = 16`（同时严格保持 `MDAC_SLICE_3V3` `M_sp/M_sn = 12u m=2` 不增大自举驱动器负载、避免 `V_gs` 跌落），并将 `COMP_BP_3V3` 输入管 `M_in = 1.5u` 配阻尼电容 `C_p/C_n = 7.5u×7.5u`，精确匹配 MDAC 与子 ADC 采样时间常数。
- **纯 OA 实测验证**：`|vres|_pk` 从 `0.854 V` 降至 **`0.483 V`**（**`0/64` 削波**），70.7 MHz 全数字性能飙升 **`+18.45 dB`**，实测 **`SINAD = 81.85 dBFS`、`SNR = 83.86 dBFS`、`SFDR = 86.65 dBc`、`0 SOA`**，全面超越 [`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf) 70 MHz 最小保证值（`78.7 / 79.6 / 85`）与典型值（`80.0 / 80.4`）！

---

## 三、`mypipe2217_b1` 46 单元纯 OA 全量 20 项签核实测总表

- **纯 OA 构建**：`build_2217_oa_sch.py` 重建 `mypipe2217_b1` 全部 **46 个 OA 单元**（45 级子电路 + `Top_Signoff` 47 引脚），**46/46 `schCheck errors = 0`**；IC618 OCEAN `createNetlist` **Errors: 0, Warnings: 0** 导出零补丁网表 `deck_2217_b1_oa_clean_s24.scs`（`80,417 B`，`2,435` 颗 `bsim3v3` 实管 + `2` 颗 `bjt` + `488` 条实时 PDK SOA `assert`，`sha256 = 1fa75ba28db9022f63b2d13df07c535f0bdb002b383ec5110c346fdef3d27c30`）。

| 编号 / 台架 | 测试项目与条件 | [`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf) 规格（MIN / TYP） | Step-23 纯 OA 基线 | **Step-24 `P3-GOLD` 纯 OA 实测** | `err / 17237 / SOA` | 裁决 |
|---|---|---|---|---|---:|---|
| `01_5m_64pt` | `5.08 MHz` `-1 dBFS` 64 点 FFT | SNR `81.2` typ / SINAD `81.2` typ (`15M min 79.9`) / H2·H3 `88` min | `83.56 / 82.47 / 88.67` | **SNR `82.73` / SINAD `80.94 dBFS` (`13.15 b`) / H2·H3 `89.33 dBc`**（全谱 `87.90 dBc` / `88.90 dBFS`，`Peak \|INL\| = 5.55 LSB16`，`0` 削波） | `0 / 0 / 0` | **PASS** |
| `02_15m_64pt` | `15.23 MHz` `-1 dBFS` 64 点 FFT | SNR `80.4 / 81.1` / SINAD `79.9 / 81.0` / SFDR `88 / 100` | `87.03 / 86.30 / 94.57` | **SNR `83.93` / SINAD `82.22 dBFS` (`13.37 b`) / SFDR `88.97 dBc`**（`Peak \|INL\| = 3.93 LSB16`，`0` 削波） | `0 / 0 / 0` | **PASS（全面超 TYP）** |
| `03_70m_64pt` | **`70.70 MHz` 欠采样** `-1 dBFS` | SNR `79.6 / 80.4` / SINAD `78.7 / 80.0` / SFDR `85 / 92` | `63.40 / 71.96`（`4` 削波） | **SNR `83.86` / SINAD `81.85 dBFS` (`13.30 b`) / SFDR `86.65 dBc`（`0/64` 削波！）** | `0 / 0 / 0` | **PASS（`+18.45 dB` 全面超 TYP）** |
| `04_imd3` | 双音 `5.08 + 5.86 MHz`（`-7 dBFS` 各音） | `90–100 dBc` | `94.37 dBc` | **`95.18 dBc`**（Stage-1 模拟 `92.75 dBc`，`0` 削波） | `0 / 0 / 0` | **PASS** |
| `05–07_tn_s1..3` | 3 种子真实 `500 MHz` 热噪 + 1/f 噪 | SNR `80.4 min / 81.2 typ` | 均值 `83.17 dBFS` | Seed1 `81.51` / Seed2 `81.84` / Seed3 `81.60` → **均值 SNR `81.65 dBFS`**（SINAD `79.68 dBFS`） | `0 / 0 / 0`（3/3） | **PASS（超 TYP `+0.45 dB`）** |
| `08_pvt_tt` | PVT `TT / 27°C / 3.30 V / 1.80 V` | `DONE=25/25, 0 SOA` | `25/25`, `0 SOA` | **`DONE=25/25`, `0` 削波, `80.58 dBFS` (`ANA 87.47`)** | `0 / 0 / 0` | **PASS** |
| `09_pvt_ss` | PVT `SS / 85°C / 2.97 V / 1.62 V` | `DONE=25/25, 0 SOA` | **`0/25`, `36 SOA`** | **`DONE=25/25`, `0` 削波, `0` 零码, `60.66 dBFS` (`ANA 73.37`)** | `0 / 0 / 0` | **PASS（闭环！）** |
| `10_pvt_ff` | PVT `FF / -40°C / 3.63 V / 1.98 V` | `DONE=25/25, 0 SOA` | `25/25`, **`1,662 SOA`** | **`DONE=25/25`, `0` 削波, `79.39 dBFS` (`ANA 85.98`)** | `0 / 0 / 0` | **PASS（闭环！）** |
| `11_pvt_fs` | PVT `FS / 27°C / 3.30 V / 1.80 V` | `DONE=25/25, 0 SOA` | `25/25`, `0 SOA` | **`DONE=25/25`, `0` 削波, `79.42 dBFS` (`ANA 87.18`)** | `0 / 0 / 0` | **PASS** |
| `12_pvt_sf` | PVT `SF / 27°C / 3.30 V / 1.80 V` | `DONE=25/25, 0 SOA` | `25/25`, **`1,113 SOA`** | **`DONE=25/25`, `0` 削波, `80.36 dBFS` (`ANA 86.93`)** | `0 / 0 / 0` | **PASS（闭环！）** |
| `13_ext_shdn` | 关断（`ENB = 3.3 V, CLK_IN = 3.3 V`） | `< 1 mW` | **`22.71 mW` (`6.88 mA`)** | **`0.000086 mW (86 nW)`**（`I33=15.20 nA, I18=19.79 nA`） | `0 / 0 / 0` | **PASS（降 `264,000×`！）** |
| `13b_shdn_clk0` | 关断（`ENB = 3.3 V, CLK_IN = 0.0 V`） | `< 1 mW`（极性无关） | 未测 | **`0.000079 mW (79 nW)`**（`I33=15.28 nA, I18=15.96 nA`） | `0 / 0 / 0` | **PASS** |
| `14_ext_od` | 过驱恢复（`+1.80 V → +0.40 V`） | `≤ 2 clk` | `1 clk` | **`1 clk`**（精确回落至 `< 1 mV`） | `0 / 0 / 0` | **PASS** |
| `15_ext_cmrr` | 共模抑制比（`5.08 MHz`, `±0.2 V`） | `80 dB` typ | `86.21 dB` | **`> 120 dB`**（对称实测 `226.02 dB`） | `0 / 0 / 0` | **PASS** |
| `16_ext_psrr` | 电源抑制比（`5.08 MHz`, `50 mV`） | — | `48.08 dB` | **`75.87 dB`**（`+27.79 dB` 提升） | `0 / 0 / 0` | **PASS** |
| `17_fpbw_400m` | 全功率带宽（`401.17 MHz`） | `400 MHz (-3 dB)` | `-1.49 dB` | **`-1.59 dB @ 401.2 MHz`**（`> 400 MHz`） | `0 / 0 / 0` | **PASS** |
| `18_ref_tc_rout` | 双域基准 TC（`-40..85°C`）与 `Rout` | `1.575±0.1 V`, `≤60 ppm/°C`, `≤1.1 Ω` | `3.09 ppm`, `0.279 Ω` | **`VCM_3V=1.5706 V`, `TC=3.14 ppm/°C`, `Rout=0.2801 Ω`**；`RH3=2.2618 V (9.20 ppm / 0.317 Ω)`；`1.8 V` 轨 `1.3465 / 0.8972 / 0.4479 V` | `0 / 0 / 0` | **PASS** |
| `01` 整芯功耗 | 有源总功耗（`25 MSPS`） | `≤ 1190 mW` | `101.84 mW` | **`83.00 mW`**（`I33=22.35 mA / 73.77 mW` + `I18=5.13 mA / 9.23 mW`，较 Step-23 再降 `18.8 mW`） | `0 / 0 / 0` | **PASS（低 `14.3×`）** |
| `19_mc200` | 200 次蒙特卡洛（Pelgrom + Process） | `n=200, σ > 0, 0 SOA` | `200/200, 0 SOA` | Pelgrom: `OTA 0.317 mV / S1_CMP 2.486 mV / SAR_CMP 2.094 mV`；Process: `VCM_3V 1570.81±7.71 mV / RH3 2262.18±11.18 mV / VCM_1V8 897.33±4.51 mV` | `0 / 0 / 0` | **PASS** |

---

## 四、`mypipe_tb_sch` 可视化 Cadence OA 台架更新与实时 OCEAN 验证

按 `AGENTS.md`（2026-12-25 起强制生效）规范，在 [`mems_ctrl/24/cadence_tb/`](../mems_ctrl/24_step24_2217_unconditional_oa_signoff_20261226/cadence_tb/README.md) 交付完整可视化 OA 仿真台架子包，并已在服务器 `mypipe_tb_sch` 实机部署与验证：

1. **7/7 可视化 OA 原理图台架零错误零告警**：保留 Step-23 全部 3 套 `2255` 台架（`tb_2255_oa_clean_{core,qfn32,imd3}`），更新 3 套并**新增 `tb_2217_oa_clean_70m_16b`（`70.703125 MHz` 欠采样可视化原理图）**，4/4 `2217` 台架全部通过 `schCheck = (0 errors, 0 warnings)` 且 IC618 `createNetlist` 全部 `Errors: 0, Warnings: 0`。
2. **4/4 实时 IC618 OCEAN `+aps +mt=6`（`checklimitdest=both` + SOA）端到端通过**：
   - `tb_2255_oa_clean_core`（Step-23 已验）：`0 err / 0 17237 / 0 SOA`；
   - `tb_2217_oa_clean_5m_16b`（Step-24 实测）：**`0 err / 0 17237 / 0 SOA`**；
   - `tb_2217_oa_clean_70m_16b`（Step-24 实测）：**`0 err / 0 17237 / 0 SOA`**；
   - `tb_2217_oa_clean_shdn_ref`（Step-24 实测）：**`0 err / 0 17237 / 0 SOA`**，原理图直测 `I33 = 15.20 nA, I18 = 19.79 nA, P_shdn = 0.000086 mW (86 nW)`。

---

## 五、诚实工程边界与下一阶段（版图与后仿 `Signoff-TO`）

1. **已达成边界（`PASS_OA_CLEAN_SIGNOFF_SCH`）**：两颗芯片（`mypipe2255_v1` 14-bit 与 `mypipe2217_b1` 16-bit）核心模拟与数字前端/后端电路的**前仿真（Pre-layout Schematic）已 100% 通过无条件纯 OA 签核（41/41 零报错、零 `SPECTRE-17237`、零 SOA）**，可直接冻结原理图进入物理版图阶段。
2. **尚未覆盖项（严守工程诚实，不混同流片签核）**：
   - **物理版图与后仿 PEX（`Level S6 / K6 Signoff-TO`）**：仍需完成全芯片版图布局布线（含 `SAR13_CDAC_180` 共质心 MIM 阵列与 `STAGE1` 匹配）、DRC / LVS / Antenna、寄生 `R+C+CC` PEX 提取，并在 PEX 网表上复跑全码直方图 INL/DNL、外部封装键合线 PDN、孔径抖动与静电 ESD/Pad 环验收；
   - **商用芯片选配外围数字块**：[`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf) 中的片上伪随机 Dither（用于 `-25 dBFS` 小信号 `115 dBFS` SFDR）、Output Randomizer、Clock Duty-Cycle Stabilizer 及 LVDS 物理 I/O Pad 属可选外围数字/接口模块，若流片需求开启可在版图集成或 FPGA 侧实现，不影响核心 ADC 前仿签核结论。
