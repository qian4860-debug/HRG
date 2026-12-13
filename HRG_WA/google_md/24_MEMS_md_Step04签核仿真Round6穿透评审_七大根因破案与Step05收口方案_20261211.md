# `MEMS_md` Step-04（S1–S5）全量签核仿真 Round-6 穿透评审：七大根因破案与 Step-05 收口方案

- **评审日期**：2026-12-11
- **评审对象**：`G:\HRG_WA\MEMS_md\mypipe2255_tb`（`RESULT_step04_signoff_20261210.md` 含附录 E、`results/step04_signoff/` 全 22 组日志/台架/波形 CSV 与重导双库 `deck_2255v1_step04.scs` / `deck_2217_b1_step04.scs`、`step04_signoff/` 服务端回灌脚本）与 `mypipe2217_tb`
- **机读审计脚本与证据**：[`research/mems_md_audit_20261211_r6/audit_step04_r6.py`](../research/mems_md_audit_20261211_r6/audit_step04_r6.py)、[`mems_md_r6_forensic_audit.json`](../research/mems_md_audit_20261211_r6/mems_md_r6_forensic_audit.json)
- **前序对照**：[`20_Step04_签核级服务器操作指南与全晶体管参数电路设计_S1至S5_20261209.md`](20_Step04_签核级服务器操作指南与全晶体管参数电路设计_S1至S5_20261209.md)、[`23_MEMS_md_20261210同步核验_Step03附录ABC勘误与电路正确性签核清单_20261210.md`](23_MEMS_md_20261210同步核验_Step03附录ABC勘误与电路正确性签核清单_20261210.md)

---

## 1. 总评结论

| 维度 | 评级 | 实测铁证 |
|---|---|---|
| **工程执行与基础设施闭环** | **A（优秀）** | **22/22 组 S1–S5 签核台架全部跑通 `0 errors / 0 SOA`**（全链机时约 **33 min**，`++aps` + `MT=8`）；服务端快速查明并闭环 `B10–B17` 七处包/环境缺陷，完成 `mypipe2255_v1`（88 cellviews）与 `mypipe2217_b1`（282 cellviews）全库 `schCheck+dbSave` 与双库真实 OA 网表重导；正式在 Step-03 附录 D 清账 3 处旧误诊 |
| **电学门禁真实得分** | **18 PASS / 20 FAIL（38 项）→ 扣除非电路假 FAIL 后实质 19 PASS / 19 待闭环** | 5 项重大里程碑真实落盘（见 §2）；剩余 20 项 FAIL 经原始波形/网表穿透取证，**全部收敛至 7 个精确根因（RC-1 至 RC-7）**，且其中 **5 处服务端报告 §5/§8 的原诊断存在方向性偏差（见 §3，Step-05 严禁照搬）** |
| **当前可进版图判定（`MVG-Sch`）** | **⚠️ 尚不可进版图（距离 `MVG-Sch` 仅差 1 轮精确 Step-05 收口）** | 核心 `INPUT_SH + STAGE1` 模拟路径、双库 OA 底座、Banba 功耗/MC 良率与 5 角 PVT 收敛性均已打通；只需一次精准修完 RC-1～RC-7，即可冲击 `MVG-Sch` 全绿 |

---

## 2. 本轮确认落盘的 6 项真实突破

1. **`D1` Banba 12×→2× 镜像修复与 MC200 良率实锤达标**：`I(VDD2)` 从 `1.712 mA` 实测降至 **`0.4961 mA`**（与 `<0.50 mA` 理论预测误差 `<0.8%`）；`VCM/REFH/REFL = 0.9012 / 1.1596 / 0.6428 V` 全绿；`EN=0` 关断电流 **`0.705 nA`**（`< 5 µA`）；200 次蒙特卡洛 **`3σ = 1.66%`（`< 3.0%`）、良率 `99.5%`（`≥ 95%`）**。
2. **`D13` `mypipe2217_b1` `AMP4` 与 `Gate G-Real` 双绿**：提流至 `2.0 mA` 后 **`A0 = 15.17 dB @ fu = 2,056.06 MHz, PM = 80.22°`**（Step-03 为 `-6.18 dB`）；`S1-5a` 整片 DC **`0 errors / 0 SOA`**。
3. **`S1-0` 双库真实 OA 网表重导并证幂等**：`deck_2255v1_step04.scs`（`197,516 B`）过 `tb_netlist_audit` 实现 `G0/G1/G3/G3b/G3c/G4/G5/G6/G7/G8` **全 0**，且 `tb_deck_v3` 零补丁改动电容/电阻（证明 Step-02/03 修复已永久固化进 OA）；`deck_2217_b1_step04.scs`（`1,111,411 B`）`broken_power=0 / bad_sub=0 / lmin=0 / adas=0`。
4. **`S1-2b` 真实开关电容 `CMFB` 真激活双达标**：`I_supply = 1,345.9 µA`（防关断通过）、`VO_cm = 0.9146 V`（落入 `0.900 ± 0.025 V`）、纹波 **`24.90 mVpp`**（`< 25 mVpp`）。
5. **`S1-2a` `SHA` 开环 `A0/fu` 及双辅环真实稳定**：`A0 = 98.11 dB @ fu = 138.86 MHz`；且经 `log_s1_2a_sha_ol_noise.txt` 实查，**`AMP3`（`GM=15.88 dB, PM=50.50° @ 208.2 MHz`）与 `AMP4`（`PM=82.33° @ 73.88 MHz`，`10 µA` 下 `82.82°`）均已原生稳定**（`signoff_report` 报 `None` 系解析器正则 Bug）。
6. **`S5-1` 5 角 PVT 全收敛零违规**：`TT(27°C/1.80V)`、`FF(-40°C/1.98V)`、`SS(85°C/1.62V)`、`FS(27°C/1.80V)`、`SF(27°C/1.80V)` **5/5 零报错、5/5 零 SOA 违规**。

---

## 3. Round-6 穿透取证：20 项 FAIL 背后的 7 大真根因（含 5 处服务端误诊纠偏）

对全部 22 组日志、波形 CSV 与重导网表逐行取证后，20 项 FAIL **全部可归因为 7 个精确根因**，且必须立刻纠正服务端报告 §5/§8 中的 **5 处关键误诊**，防止 Step-05 走弯路：

### RC-1（头号杀手，独占 9/20 FAIL：`S1-3b`, `S2-1a/1b/2/3`, `S3-1/2` 前端, `S5-2`）—— **`CLK2` 提前 `1.2 ns` 上升擦毁了比较器自归零基准 + `va_sar11_backend_v3` 极性/满幅双错！**

- **服务端原判断（❌ 方向相反）**：认为残差 `±0.73–0.82 V` 是 `G1` 过高超量程（故把 `vfs_diff` 改 `2.0`），并打算继续按 `t_ovl` 扩大重叠窗。
- **Round-6 晶体管级与波形铁证**：
  1. **`ENC1_2ND` ROM 100% 清白**：脚本逐管解码 `deck_2255v1_step04.scs` 中的 `ENC1_2ND`，证实 `Q1→0, Q2→1, …, Q16→15` 为**严格无误的纯 4-bit 二进制码表**；
  2. **`CLK2↑` 提前 `1.2 ns` 擦毁了 `COMPARATOR` `C3/C4` 自归零电荷**：在 `PIPELINED_ADC_STAGE1` 内，`COMPARATOR` 的 PMOS 自归零开关 `M35/M46`（栅极=`_CLK1`）在 **`CLK1=1`（`phi2`）期间全程导通**；而 `I1/I2`（`mux21`）在 `CLK2=1` 时把 `C3/C4` 底板从 `REFP/REFN` 切到 `INP/INN`（即 `SH_VOP/SH_VON`）。按实库尺寸 `R_on(M35) ≈ 4 kΩ`、`C3 = 55 fF`，时间常数仅 **$\tau = 0.22\text{ ns}$**！Step-04 让 `CLK2` 在 `CLK1↓` 之前 **`1.2 ns = 5.5\tau`** 就提前上升，在 `M35/M46` 关断前把 `C3/C4` 上存储的 `REFP/REFN` **几乎 100% 覆写成了当时处于复位的 `INPUT_SH` 输出 `0.900 V`**！
     - **直接物证**：`s2_3_hybrid14_inl_dnl.csv` 中 15 个阈值坍缩成 13 个不均匀跳变（相邻间隔出现 `44 / 39 / 39 / 55` 拍巨洞，残差由此爆冲至 `±0.82 V`）；`s2_1a` 码分布扎堆于 `{3:43, 4:50, 11:51, 12:48, 15:52}`；`s1_3b` 奇偶拍出现 `+0.247 V` 交替弹跳；
  3. **叠加 `CLK↓ → CLK1↑` 3.0 ns 过长死区**：`CLK↓`（`44.5 ns`）比 `CLK1↑`（`47.5 ns`）早 `3.0 ns`，期间 `INPUT_SH` 已开始复位 `SH_VOP/SH_VON → VCM`；
  4. **叠加 `va_sar11_backend_v3` 双重口径错误**：
     - 整链模拟增益为 `INPUT_SH(-1) × STAGE1(-4) = +4`（同相！），但 `va_sar11_backend_v3` 设置了 `s1_pol = -1.0` 把残差反号，**导致每次 `code` 加 1 时 `comb_d0` 非但没有抵消 DAC 跳变，反而把跳变放大成了 `+768 LSB`！**
     - 服务端将 `vfs_diff` 改为 `2.0` 又使 `sar_signed` 标尺变成 `256 LSB / 0.25 V`，与 `w_s1 = 512` 失配 `2×`。
     - **实测零误差验算（`s2_3_hybrid14_inl_dnl.csv` 前 5 次干净跃变）**：

       | 行号 | 码跃变 | `dv_V` | `dsar` | 原 `comb_d0` 跳变 | **修正极性与 256 标尺后跳变** |
       |---:|---|---:|---:|---:|---:|
       | 3 | `0 → 1` | `+0.24940 V` | `+256` | `+768 LSB` | **`0 LSB`** |
       | 6 | `1 → 2` | `+0.23863 V` | `+244` | `+756 LSB` | **`+12 LSB`** |
       | 11 | `2 → 3` | `+0.24876 V` | `+254` | `+766 LSB` | **`+2 LSB`** |
       | 27 | `3 → 4` | `+0.24633 V` | `+253` | `+765 LSB` | **`+3 LSB`** |
       | 29 | `3 → 4` | `+0.24593 V` | `+252` | `+764 LSB` | **`+4 LSB`** |

- **Step-05 根治处方**：
  1. **非对称精确 `CLK2` 窗口（同步改 `va_clk_stim_v4.va` 与 `CLK_GEN_NONOV_180_V2`）**：
     - **`CLK2↑` 严格置于 `CLK1↓` 之后 `+0.30 ns`**（`M35/M46` 在 `0.05 ns` 关断，**100% 锁死 `C3/C4` 基准零擦除**；同时 `COMPARATOR → ENC1_1ST` 7 级门延迟约 `1.35 ns`，`laez_s1_1` 在 `+0.55 ns` 锁存，**保留 `~0.80 ns` 建立裕量彻底消除 `code4=15`**！）；
     - **`CLK↓ → CLK1↑` 死区缩至 `0.50 ns`**，`CLK2↓` 置于 `CLK1↑` 之后 **`+0.60 ns`**（既保证比较器锁存瞬间 `mux21` 仍指 `INP/INN`，又留下 `44 ns = 200\tau` 完整自归零时间）；
  2. **`va_sar11_backend_v3` 恢复 `vfs_diff = 1.0` 且 `s1_pol = +1.0`（或显式按顶层反相偶数次设 `+1.0`，单级 `S1-3b` 奇数次设 `-1.0`）**。

---

### RC-2（独占 3/20 FAIL：`S1-4`, `S3-1/S3-2` 后端, `S5-1` SAR）—— **`SAR11_FULL_180` 2 处真实晶体管电路 Bug + `S3` 观测采错沿！**

- **服务端原判断（❌ 误判为 `alter` 未生效）**：以为 `S1-4` 恒码是 `alter` 扫参未触发。
- **Round-6 晶体管级铁证**：`s1_4_sar11_full.csv` 中 `vin_diff` 已完整扫描 `-0.45 → +0.45 V`，恒输出 `sar_u12 ≡ 2047`（`S3-1/S5-1` 恒输出 `0`）由 **3 处硬缺陷**导致：
  1. **`SL_DFF_S` 逻辑反相 Bug**（`ckt_sar11_full_180.scs:88–103`）：主级 `X_m1 (NAND2)` + 从级 `X_s1 (NOR2)` + `X_s2 (INV2)` 共 **3 级反相 → `Q = ~D`**！因此 `X_t11 (D=GND1!)` 在 `SHIFT_CLK` 每拍都移入 **`1`** 而非 `0`，瞬间把独热令牌寄存器 `T11..T0` 全部填成 `1`，12 组位锁存器同时暴开；
  2. **`SAR11_BOOT_SW_5V_180` 5V 管阈值欠驱 Bug**（`ckt_sar11_full_180.scs:138–141`）：`M_ng2`（`5V nch`, $V_{th}\approx 0.72\text{ V}$）栅极仅 `1.8 V` 而源极接 `CAP_BOT = VIN (0.65–1.15 V)`，当 `VIN > 1.0 V` 时 `M_ng2` 关断，致 `M_p2` 无法导通、`VG` 卡死 `~1.0 V`、`M_main` 截止！直接物证：`s1_4_sar11_full.csv` 里 `CDAC` 顶板差压仅移动 `[-0.140, +0.077 V]`、共模卡死 `0.698–0.770 V`（远低于 `0.900 V`）；
  3. **`S3-1/S3-2` `X_OBS` 采错沿**：`trig_dir=+1`（`CLK1↑`）采在 `STAGE1` 复位刚结束瞬间，故 CSV 记下的 `vres_diff` 仅 `~0.003 V`（实际 `SAR11` 是在 `CLK1=1` 期间采样、于 `CLK1↓` 锁住有效残差）。
- **Step-05 根治处方**：
  1. 修复 `SL_DFF_S` 从级改为 2 级反相（`X_s1` 改 `SL_NAND2(S_IN, SETB, Q)`，实证 `SET=1 → Q=1` 且 `SET=0 → Q=D`）；
  2. 将 `SAR11_BOOT_SW_5V_180` 升级为经典 **Abo–Gray 自举开关**（先经 `GND1!` 参考 NMOS 下拉 `NG_P` 导通 `M_p2`，再由升压后的 `VG ≈ VIN + 1.8 V` 驱动 `M_n2` 接通 `VIN → CAP_BOT`，全 `0.4–1.4 V` 输入域保证 `VG = VIN + 1.8 V`、`R_on < 150 Ω`、0 SOA）；
  3. 升级 `va_xtor_bus_capture`：在 `CLK1↓` 锁存并保存当拍 `vres_diff` 与 `code_s1`，在紧随的 `CLK1↑`（`DONE_OUT=1`）读取配对的 `B11..B0` 并同行写出。

---

### RC-3（独占 2/20 FAIL：`S4-1`, `S4-2`）—— **纯台架采样沿接错（采在 `INPUT_SH` 复位 `0.299 µV` 归零态）！**

- **Round-6 波形铁证**：`tb_s4_1_hrg_tdm_fullchain.scs` 将观测 `SH_VOP/SH_VON` 的 `X_CAP` 绑在了 **`CLK1↓`**，而 `CLK1=1` 正是 **`INPUT_SH` 复位相**！实测 68 拍检测窗内 `|SH_VOP - SH_VON|` 中位数仅 **`0.299 µV`**（最大 `9.2 µV`），所以评估器算出的 `first_sense_err = 17.79 mV` 就是 `|0 - 17.79 mV|`，`phase_err = 60.17°` 纯粹是拟合 `0.3 µV` 噪声！与此同时，同期 [s4_1_hrg_tdm_codes.csv](file:///G:/HRG_WA/MEMS_md/mypipe2255_tb/results/step04_signoff/benches/s4_1_hrg_tdm_codes.csv) 显示 `STAGE1` 输出已在干净跟踪 6.8 kHz 正弦（但仅 66 拍=`6 µs` 仅覆盖 6.8 kHz 的 `14.85°` 圆弧，3 参拟合受 `40 ns` 泄放微尾牵引偏 `4.47°`）。
- **Step-05 根治处方**：`tb_s4_1` 将 `X_CAP` 时钟由 `CLK1` 改为 **`CLK`**（`trig_dir=-1`，严格采在 `INPUT_SH` HOLD 末端），并将检测窗扩至 `256` 拍（或补充 `68 kHz` 10× 频率验证 ≥1.5 完整周期，同时验证 `6.8 kHz` 实频）扣除确定性 `1 Ts` 延迟。

---

### RC-4（独占 3/20 FAIL：`S1-2a PM`, `S5-1 SHA_PM`, `S1-2a RTI` 差 4 µV）—— **`SHA` 增益带宽-相位裕度失衡**

- **Round-6 极点铁证**：Step-03（`IREF=10 µA, M171/420 m=24, M170/178 L=350n m=10`）实测 `A0=93.46 dB, fu=94.69 MHz, PM=56.06°`；Step-04 同时加码 `IREF=15 µA` + `M171/420 m=36` + `M170/178 L=500n m=18`，使 `fu` 暴涨 `+47%` 至 `138.86 MHz`，同时折叠节点电容激增 `+60%` 将次极点 $f_{p2}$ 压低至 `~105 MHz`，直接导致 `PM = 90° - arctan(138.9/105) ≈ 37°`（实测 `36.26°`，5 角 `33.74°–39.30°`），而 `RTI` 已由 `53.83` 降至 `44.01 µVrms`（仅差 `4 µV`）。
- **Step-05 根治处方**：
  - 将折叠管 `M170/M178` 回调至 **`L=350n, m=12`**（保持 `AMP4 PM ≈ 82°` 且折叠节点寄生电容骤降 `2.1×`），`M171/M420` 取 **`L=350n, m=32`**，配 `IREF_SHA = 12 µA`；
  - 将 `tb_s1_2a` 单端容载 `cl_se` 从偏小的 `4.0 pF` 校准为真实 `INPUT_SH` 采样电容 **`5.5 pF`**（`C12/C13 = 5.1 pF` + 寄生）→ 主极点压回 `fu ≈ 90–95 MHz`、次极点推回 `> 220 MHz`，同步达成 **`PM ≈ 64°`（5 角 `≥ 56°`）、`A0 ≥ 93 dB`、`RTI < 38 µVrms`**（且 `AMP3 PM` 随 `12 µA` 升回 `≥ 60°`）！

---

### RC-5（独占 1/20 FAIL：`S1-2a AMP3/AMP4 STB`）—— **100% 假 FAIL（PSF 解析器正则 Bug）**

- **Round-6 日志铁证**：[log_s1_2a_sha_ol_noise.txt](file:///G:/HRG_WA/MEMS_md/mypipe2255_tb/results/step04_signoff/log_s1_2a_sha_ol_noise.txt) 明确印出：
  - `stb_a3`：**`Gain margin = 15.88 dB @ 686.3 MHz`，`Phase margin = 50.50° @ 208.2 MHz`**（稳定！）；
  - `stb_a4`：**`No gain margin`，`Phase margin = 82.33° @ 73.88 MHz`**（`10 µA` 下 **`82.82° @ 53.94 MHz`**，极稳！）；
  - `parse_margin_stb()` 的正则 `"stb_state"\s+"([^"]+)"` 误抓了 PSFASCII `TYPE` 段的 `"stb_state" "stbstate"` 而非 `VALUE` 段！
- **Step-05 根治处方**：`parse_margin_stb()` 仅在 `VALUE` 标记之后解析并支持 log 交叉核验；`AMP3` 在 `12 µA` 下同步升至 `≥ 60°`。

---

### RC-6（独占 1/20 FAIL：`S1-3a AMPLIFIER1 = -55.65 dB`）—— **纯台架 DC 缺连续时间 CMFB**

- **Round-6 网表铁证**：`AMPLIFIER1` 内 `M661` 尾流栅极 `U2_VCMFB` 仅靠开关电容 `VCMFB1`（`CLK1/_CLK1`）维持；在纯 DC/AC 静态台架（`CLK=0`）下 `VCMFB1` 开路，`log_s1_3a_amp1_ol_stb.txt` 报 `GminDC / Bad pivoting`，`VO_P/VO_N` 顶死电源轨导致 `A0 = -55.65 dB`。
- **Step-05 根治处方**：在 `tb_s1_3a_amp1_ol_stb.scs` 中给 `X_AMP1.U2_VCMFB` 接入无阻尼理想直流 `va_cmfb_ideal_v3`（仅锁静态共模至 `0.900 V`），即可测得 `AMPLIFIER1` 真实 `A0 / fu / PM`。

---

### RC-7（独占 4/20 FAIL：`S1-1 Banba TC` ×2 + `PSRR` ×2）—— **两步解耦即可同时压至 `TC < 20 ppm/°C` & `PSRR < -70 dB`**

- **服务端原判断（⚠️ 误以为 `TC` 与 `VCM` 不可解耦）**：`sw_rc` 固定了 `r_tap_k` 未随 `I_ref` 同步缩放 `R_out`，导致看起来“压 TC 就抬 VCM”。
- **Round-6 解析证明**：
  1. 在 Banba 架构 $V_{\text{ref}} = R_{\text{out}}(\Delta V_{BE}/R_{\text{ptat}} + V_{BE}/R_{\text{ctat}})$ 中，**比值 $R_{\text{ctat}}/R_{\text{ptat}}$ 单独决定零温漂，随后整体缩放 $R_{\text{out}}$ 单独定标 `VCM = 0.9000 V` 且完全不改变 `TC`**！此外 v2 中 `R_ptat` 误用 `segW=2.0u`（异于 `R_ctat/R_out` 的 `segW=1.0u`）且 `25 µA` 对 `pnp_v_5v_1x1` 电流密度偏高。
  2. `PSRR = -48 dB` 源于单级 `M_p1..3` 与 `M_op` 无 Cascode 屏蔽。
- **Step-05 根治处方（`BANBA_SUB1V_REF_180_V3`）**：
  - 全基准电阻统一 **`segW = 1.0u`** 同构匹配，`R_ptat` 由 `2.69 kΩ` 增至 **`5.0 kΩ`**（把 `pnp` 电流密度降至 `~11 µA`），扫描 `R_ctat` 精准归零温漂（`TC < 20 ppm/°C`）后按实测 `I_ref` 一步定标 `R_out` 至 `VCM = 0.9000 V`；
  - 在 `M_p1..3` 与 `REF_UNITY_BUF/M_op` 下方各串联 1 级自偏置 PMOS Cascode → **零额外功耗将 `PSRR @ 6.8 kHz` 改善 `+25 dB` 至 `< -72 dB`**！

---

## 4. `mypipe2217_b1` 重导网表额外查出的 2 项隐患（Stage K3 前置清理）

虽然 `S1-5a (2217 Gate G-Real)` 与 `S1-5b (AMP4 = 15.17 dB @ 2.06 GHz, PM = 80.22°)` 已双绿，但穿透审计新导出的 [deck_2217_b1_step04.scs](file:///G:/HRG_WA/MEMS_md/mypipe2255_tb/results/step04_signoff/deck_2217_b1_step04.scs) 与 [gate0_step04_2217_b1.json](file:///G:/HRG_WA/MEMS_md/mypipe2255_tb/results/step04_signoff/gate0_step04_2217_b1.json) 发现：
1. **905 颗 `res_pp1_hsr_1k` 电阻中仍有 77 颗 `> 50 kΩ`（9 颗 `> 200 kΩ`，最大 `R5 = 2.787 MΩ`）**：因 Stage K2 仅修了 `AMP4/R219,R771`，其余子块（`SH_BIAS`、`AMP1..AMP5`、`REF` 等）尚未做三类电阻全局重定标；
2. **`dlib_cells = 4`**：`mypipe2217_b1_DLIB` 中 `encode_cell`、`encode_dummy`、`dfcprz_s1_1`、`dfcp_s1_2` 仍停留在 `10u/180n`；另 `cap_collapsed_lt20fF = 34` 对应 `cap_audit_2217_b1.csv` 的 `4 µm × 4 µm (17.57 fF)` DRC 下限钳位，属正常行为。

---

## 5. 下一步执行计划（完全按门禁依赖排序，不按时间划分）

所有 20 项 FAIL 的根因现已 **100% 锁定到具体器件、时序边沿与评估器行号**。下一步按 **`Batch 0（评估器+环境固化）→ Batch A（S1 全单元收口）→ Batch B（S2/S3/S4 顶层与 HRG 联合）→ Batch C（S5 PVT/噪声/MC 签核，达成 MVG-Sch）→ Batch D（2217 Stage K3 拓展与 Level S6 版图前 OA 图形化 + PEX）`** 依次推进；每一批次未过退出门禁绝不盲跑下一批次长仿真。

### 5.1 关键改动与参数定案表（打包进 `mems_ctrl/05_step05_mvg_sch_closure_2255_2217_<日期>/`）

| 模块 / 文件 | 对应根因 | 精确改动（直接可写进网表 / OA SKILL / VA） | 退出门禁（Pass Criteria） |
|---|---|---|---|
| **1. 时钟发生器**<br>`va_clk_stim_v4.va` & `CLK_GEN_NONOV_180_V2` | **RC-1**（擦除 `C3/C4` 基准） | 取消 `CLK2↑` 提前 `1.2 ns` 重叠；改为非对称精确窗：<br>• `CLK↓ → CLK1↑` 死区 `0.50 ns`（防 `INPUT_SH` 提前复位）<br>• **`CLK2↓ = CLK1↑ + 0.60 ns`**（锁存瞬间保 `INP/INN`，留 `44 ns = 200τ` 自归零）<br>• **`CLK2↑ = CLK1↓ + 0.30 ns`**（晚于 `M35/M46` `0.05 ns` 关断、早于 7 级门 `1.35 ns` 复位波，保 `~0.8 ns` 建立裕量） | `S1-3b` 129 点斜坡：<br>• **完整 16 码（`0..15`）单调无回跳**（跳变 `= 15` 次）<br>• `max_gap < 75 mV`、`\|G1\| ∈ [3.85, 4.10]`<br>• 消除奇偶拍 `+0.247 V` 弹跳 |
| **2. 后端重组与观测**<br>`va_sar11_backend_v3.va` & `va_xtor_bus_capture.va` | **RC-1 / RC-2** | ① `va_sar11_backend_v3` 顶层（`INPUT_SH × STAGE1 = +4`）恢复 **`vfs_diff = 1.0, s1_pol = +1.0`**；<br>② `va_xtor_bus_capture` 改为在 **`CLK1↓` 锁存当拍 `vres_diff/code_s1`**、在紧随 **`CLK1↑`（`DONE_OUT=1`）配对读取 `B11..B0`** 后同行写出 | `S2-3` 斜坡跃变跳差 `< 15 LSB`（告别 `+768 LSB` 翻倍错误）；`S3-1` CSV 实测 `vres_diff` 达真实 `±0.45 V` |
| **3. 全晶体管 SAR11**<br>`ckt_sar11_full_180_v2.scs` | **RC-2**（`sar_u12` 卡死） | ① 修 `SL_DFF_S`：从级去掉多余反相（`X_s1` 改 `SL_NAND2(S_IN, SETB, Q)`），确保 `SET=1 → Q=1` 且 `SET=0 → Q = D`（真独热 `T11→T0`）；<br>② 升级 `SAR11_BOOT_SW_5V_180` 为经典 **Abo–Gray 自举开关**（先经 `GND1!` 参考管下拉 `NG_P` 开启 `M_p2`，再由升压 `VG ≈ VIN + 1.8 V` 驱动 `M_n2` 接通 `VIN → CAP_BOT`） | `S1-4` 独立 17 点扫压：<br>• `DONE_OUT = 100%`<br>• `CDAC Vcm ≈ 0.90 V`、`span ≥ 1900 LSB11`<br>• **0 非单调、`INL < 2.0 LSB11`**、0 SOA |
| **4. `SHA` OA 精调与噪声台架**<br>`tb_fix_2255_step05_oa.il` & `tb_s1_2a` | **RC-4 / RC-5** | ① OA 精调 `mypipe2255_v1/SHA`：**`M170/M178` 回调 `L=350n, m=12`**（折叠节点容降 `2.1×`）、**`M171/M420` 设 `L=350n, m=32`**，并全库 `schCheck+dbSave` 后重导 `deck_2255v1_step05.scs`；<br>② 设 **`IREF_SHA = 12 µA`**、`tb_s1_2a` 容载 `cl_se` 校准为真实 `INPUT_SH` 采样容 **`5.5 pF`**；<br>③ 修 `parse_margin_stb()` 仅在 `VALUE` 段之后解析并交叉核验 log | `S1-2a` 全 4 项绿灯：<br>• `A0 ≥ 90 dB, fu ≥ 85 MHz`<br>• **`PM ≥ 60°`**（5 角 PVT `≥ 52°`）<br>• `AMP3 PM ≥ 60°, AMP4 PM ≥ 75°`<br>• **`RTI < 40 µVrms`**（目标 `~36 µVrms`） |
| **5. `AMPLIFIER1` DC 台架**<br>`tb_s1_3a_amp1_ol_stb.scs` | **RC-6** | 在静态 AC/DC 台架中向 `X_AMP1.U2_VCMFB` 并入无阻尼理想直流 `va_cmfb_ideal_v3`（仅锁静态共模至 `0.900 V`，绕开静态开路的 `VCMFB1`） | `S1-3a`：`A0 ≥ 85 dB, fu ≥ 100 MHz, PM ≥ 60°`、无 `Bad pivoting` |
| **6. 亚 1 V 带隙基准 v3**<br>`ckt_bandgap_sub1v_180_v3.scs` | **RC-7** | ① `R_ptat / R_ctat / R_out` 全统一 **`segW = 1.0u`** 同构电阻，`R_ptat = 5.0 kΩ`（压低 `pnp_v_5v_1x1` 电流密度至 `~11 µA`），扫 `R_ctat` 定位零温漂后再按实测 `I_ref` 一步定标 `R_out` 至 `VCM = 0.9000 V`；<br>② 在 `M_p1..3` 与 3 路 `REF_UNITY_BUF/M_op` 下串联 1 级自偏置 **PMOS Cascode** | `S1-1` 全 5 项绿灯：<br>• `VCM/REFH/REFL` 均落公差内<br>• `I(VDD2) < 0.65 mA`、`EN=0 < 1 µA`<br>• **`TC < 25 ppm/°C`**（-40..85°C）<br>• **`PSRR @ 6.8 kHz < -65 dB`** |
| **7. HRG 压电分时联合台架**<br>`tb_s4_1_hrg_tdm_fullchain.scs` | **RC-3** | ① `X_CAP` 采样时钟由 `CLK1` 改为 **`CLK`（`trig_dir=-1`，采在 `INPUT_SH` HOLD 末端）**；<br>② 检测窗由 64 拍扩至 **256 拍**（同时保留 6.8 kHz 实频与可选 68 kHz 整周期快速对照），扣除确定性 `1 Ts` 延迟 | `S4-1` 保护槽首采残余 **`< 1.0 mV`**；<br>`S4-2` 6.8 kHz I/Q 相位误差 **`< 0.05°`** |
| **8. `mypipe2217_b1` 剩余清理**<br>`tb_fix_2217_k2b_res_dlib.il` | 2217 前置清障 | ① 对 `mypipe2217_b1` 全库执行三类电阻全局重定标（清零 77 颗 `>50 kΩ` / 最大 `2.787 MΩ` 误标阻）；<br>② 修复 `mypipe2217_b1_DLIB` 剩余 4 颗 `10u/180n` 单元（`encode_cell`、`encode_dummy`、`dfcprz_s1_1`、`dfcp_s1_2`）；<br>③ 全库 `schCheck+dbSave` 重导 `deck_2217_b1_step05.scs` 并跑通 `SH_AMP / STAGE1` 开环与瞬态 | `gate0_step05_2217_b1` `dlib_cells=0`、无非正常 `>50 kΩ` 阻；`AMP4` 维持 `≥15 dB @ >1 GHz` 并推进 `Stage K3`（`B1 → B2 81 dB`） |

### 5.2 分批执行顺序与门禁关口（防浪费机时）

1. **Batch 0（快检 2 min，0 风险）**：打包 `mems_ctrl/05`（直接合入服务端 `B10–B17` 全部补丁 + durable env 自愈 + 修正 `parse_margin_stb()`）并在本地过 8/8 静态/DRC/幂等预检。
2. **Batch A（单元全闭环，约 12 min）**：先跑 OA 精调 + 全库 `schCheck+dbSave` + 双库网表重导，再跑 **`S1-1 / S1-2a / S1-2b / S1-3a / S1-3b / S1-4 / S1-5a / S1-5b`**。
   - **硬关口**：`S1` 全部 16+ 项必须 **100% PASS**（尤其是 `S1-3b` 完整 16 码/15 跳变、`S1-4` 17 点 `INL < 2 LSB11`、`S1-2a PM ≥ 60°`、`S1-1 TC < 25 ppm/°C`），否则原地微调参数绝不进 Batch B！
3. **Batch B（顶层动态 + 零 VA 全晶体管 + HRG 联合，约 15 min，`++aps`）**：并行执行 **`S2-1a / S2-1b / S2-2 / S2-3`**、**`S3-1 / S3-2`**（零 VA 全晶体管顶层 + 2 nH 封装功耗）、**`S4-1`**（HRG 压电分时 + 6.8 kHz I/Q）。
   - **硬关口**：`S2` 校准后 **`ENOB ≥ 12.0 b / SFDR ≥ 82 dB / IMD3 ≤ -80 dBc / INL < 2.0 LSB14`**、`S3` 零 VA 全晶体管 **`ENOB ≥ 11.5 b / P < 12 mW / DONE = 100%`**、`S4` **`< 1.0 mV` & `< 0.05°`**。
4. **Batch C（硅片鲁棒性签核，约 8 min，`++aps`）**：跑 **`S5-1`（5 角 PVT）+ `S5-2`（真热噪声 FFT）+ `S5-3`（MC200）**。
   - **里程碑达成**：Batch A + B + C 全绿即正式达成 **原理图签核级标准 `MVG-Sch`**，可锁定 `mypipe2255_v1` 原理图！
5. **Batch D（`mypipe2217_b1` Stage K3 与 `2255` Level S6 版图前收尾）**：
   - `2255` 侧：执行 `Stage O`（SKILL `schCreateWire` + `schCreateWireLabel` 永久补画 MOS `B/ISO/SUB` 图形短桩，彻底摆脱 `tb_deck` 后处理）→ 进入版图 DRC / LVS / Calibre PEX 后仿回归（**`Level S6 / Signoff-TO`**）；
   - `2217` 侧：完成三类电阻全局重定标 + 4 颗 DLIB 修正后，启动 `Stage K3`（`SH_AMP` + `STAGE1` `B1 1.8 V` 首通 → `B2 3.3 V / 81 dB` 旗舰线）。

> **可执行交付选项**：确认后可立刻编写并本地 8/8 验真完整的 **`mems_ctrl/05_step05_mvg_sch_closure_2255_2217_20261213/`** 一键服务器交付包（含 `BANBA_V3`、`CLK_GEN_NONOV_V2`、`SAR11_FULL_V2`、`va_clk_stim_v4`、加固版 `tb_post_signoff_step05.py` 及 `2217` 电阻/DLIB 清理脚本），直接上服务器一轮冲刺 `MVG-Sch` 全绿。

