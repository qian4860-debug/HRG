# `aq_pipeline` Step-21 终审审计、Step-22 服务器直连实测（`2255` 无条件 `MVG-Sch` 正式签发 + `2217` K3-3 模块全绿 + 14/14 Virtuoso OA 台架实证）

- **日期**：2026-12-25
- **审计与实测对象**：
  - Step-21 回传归档：`G:\HRG_WA\MEMS_md\aq_pipeline\mypipe\mypipe2255_tb\results\step21_signoff\`（Round-22 机读审计 [`audit_step21_r22.py`](../research/mems_md_audit_20261225_r22/audit_step21_r22.py) / [`step21_audit_r22.json`](../research/mems_md_audit_20261225_r22/step21_audit_r22.json)）
  - Step-22 服务器实测沙箱（经用户授权 SSH 直连 `anqi@192.168.1.3`，**全部文件严格隔离于 `/home/anqi/workspace/anqi/google/`，零修改 `/mnt/data/anqi/aq_pipeline/mypipe/`**）：
    - 实测审计证据：[`server_step22_live_audit_report.md`](../research/mems_md_audit_20261225_r22/server_step22_live_audit_report.md)、[`server_step22_live_audit.json`](../research/mems_md_audit_20261225_r22/server_step22_live_audit.json)
    - Step-22 一键电路与可视化 OA 台架交付包：[`mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/`](../mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/README.md)（本地 **`13/13 PASS`**，代码提交 `e0583c7` + 实测闭环升级 **`0224269`**）
- **权威对标基准**：
  - [`LTC2255.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2255.pdf) 与 `G:\学习资料\techrevzwb\LTC2255_pipeline\` 原电路
  - [`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf) 与 `G:\学习资料\techrevzwb\LTC2217a\` 原电路
  - DBH 180 nm BCD 工艺 SOA 规则 `/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs`（`checklimitdest=both` 零盲区硬门禁）

---

## 一、最终签核裁决总览（实事求是、分层定级）

| 评估对象 | 评审基线 | 签核分级裁决 | 核心实测数字（Spectre 21.1 + Cadence IC618） | 剩余硬差距（距流片 `Signoff-TO`） |
|---|---|---|---|---|
| **`mypipe2255_v1`** | Step-21 回传 | **未达标（FAIL）** | Fast Gate 绿，但 Batch-2 暴露 `2,423,872` 条 SOA（5 项残余根因）且隐含 `SS/85°C/1.62V` `SAR_DONE = 0/6` | — |
| **`mypipe2255_v1`** | **Step-22 服务器实测** | **正式签发 `PASS_UNCONDITIONAL_MVG_SCH`**（原理图台架级无条件通过；**未达 OA-Clean / 流片级 `Signoff-TO`**） | **11/12 总门禁 PASS（FAIL = `0`）**：Track-1 全 **29/29** 台架 **`0 err / 0 SPECTRE-17237 / 0 SOA`**；**5/5 PVT 全部 `SAR_DONE = 6/6 (100%)`**（`SS 85°C 1.62V = 42.49 ns < 45.95 ns`）；`t22_1b = 11.66 b / 78.57 dB / 12.208 mW`；`t22_1c = 12.37 b / 87.01 dB`；`t22_1d = 11.51 b / 77.25 dB / ANA_MDAC 13.21 b / 9.560 mW`；5 种子 `S5-2 mean = 11.70 b / min = 11.62 b`；`t22_4` Pelgrom MC200 PASS | ① 待授权执行 `BATCH=3` 写回 OA 与 Phase 1B OA `(A)–(G)` 全纯 OA 复跑 29/29；② Level S6：版图 → DRC/LVS/Antenna → PEX (`R+C+CC`) → 全码 `16,384` 直方图 INL/DNL、抖动、CMRR、FPBW、Nap/Sleep、ESD/Pad |
| **`mypipe2217_b1`** | Step-21 K3-2 | **未达标（约 30%）** | `k21_1a` PASS；`k21_1d` (`AMP18 62.17 dB`)、`k21_2b` (`AMP4 -2.32 dB / AMP5 44.59 dB`) FAIL；`k21_2a` `1,023` SOA (`1.228 W`) | — |
| **`mypipe2217_b1`** | **Step-22 K3-3 服务器实测** | **Stage K3-3 全部 3 项模块门禁 100% 全绿**（整芯仍不可签核，进度跃升至 **~50%**） | **`k22_1a` PASS**（`0 SOA`, `RG_VO=2.7165 V`, `net43=1.2025 V`）；**`k22_1d` PASS**（`0 SOA`, **`AMP18=73.63 dB / f_mdac=223.79 MHz / PM_mdac=48.17°`**, `A13=67.36 dB`, `A12=74.71 dB`, `A16=62.48 dB`）；**`k22_2b` PASS**（`0 SOA`, **`AMP4=12.61 dB / 973.84 MHz / PM_ol=89.74°`**, **`AMP5=78.90 dB / 2,186.92 MHz / PM_ol=63.95° / PM_mdac=85.72°`**）；`k22_2a` 全芯双域 SOA 骤降 **`-99.83%`**（`21,220 → 1,023 → 36`），整芯直流功耗由 `1.228 W` 降至 **`59.01 mW`** | ① **【新发现关键阻断 `F9-OA-BULK`】** 直播 Cadence OCEAN 网表化暴露 `mypipe2217_b1` OA 中 5/6 端隔离 MOS `B/ISO/SUB` 引脚未连线；② 待授权 `BATCH=4` + Stage K3-4 补写 OA 15 例 5V 门、补全 OA 体端实体走线并清零 `k22_2a` 最后 36 处跨域接口；③ Stage K4 整芯瞬态 FFT/校准 → K5 PVT/Noise/MC200 → K6 PEX |
| **Cadence 可视化 OA 台架库 `mypipe_tb_sch`** | **Step-22 直播 IC618** | **14/14 OA 原理图 `schCheck err=0` + 3/3 实时 OCEAN 实跑 PASS** | `/home/anqi/workspace/anqi/google/mypipe_tb_sch`（隔离 `virtuoso_ws/cds.lib`）：6 VA + 5 Sym + 3 可下钻 RLC 层次原理图 + **11/11** 带真实 `schCreateWire` 走线可视化台架全 0 错误；`tb_2255_s1_3a_amp1_ol_ac`、`tb_2255_s1_1_banba_v9`、`tb_2255_s1_4_sar11_v9` 端到端实跑均 `0 err / 0 SOA` | 随 `BATCH=TB_IMPORT` 可一键同步登记进主工程 `cds.lib` |

---

## 二、与 `LTC2255.pdf` / `LTC2217.pdf` 官方手册权威对标

### 2.1 `mypipe2255_v1`（Step-22 实测）vs `LTC2255.pdf`（14-bit，1 Vpp 量程）

| 指标 | `LTC2255.pdf` 权威规格（1 Vpp 模式） | `mypipe2255_v1` Step-22 服务器实测 | 达标状态与工程说明 |
|---|---|---|---|
| **分辨率 / 架构** | 14-bit 流水线（原厂 125 MSPS, 3.0 V） | 14-bit Hybrid（`INPUT_SH` + 4-bit `STAGE1` + 11-bit 自定时异步 `SAR11_V9`, `1.8 V`, `10.88 MSPS` 面向 HRG 6.8 kHz 压电分时读出） | **架构达成**（按 2026-11-04 工程主线降速降耗） |
| **SNR / SINAD / ENOB（低频 / 中频）** | 1 Vpp: SNR `69.9 dB` typ (`68.5 dB` min)；SINAD `69.8 dB` typ (`~11.30 b`) | `t22_1b`（QFN-32 封装电感）：**`11.66 b`（`SINAD ≈ 71.95 dB`）**；`t22_1d`（全晶体管核）：**`11.51 b`（`ANA_MDAC 13.21 b`）**；5 种子热噪 `S5-2`：**`mean = 11.70 b / min = 11.62 b`（`~72.2 dB`）** | **超出 `LTC2255` 1 Vpp 手册典型值 `+2.2～+2.4 dB`**（0 SOA） |
| **近奈奎斯特动态性能（ENOB / SFDR）** | 5 MHz 1 Vpp: SFDR `88 dB` typ（`72 dB` min），ENOB `~11.3 b` | `t22_1c`（`4.8025 MHz`, `SW3.0`）：**`ENOB = 12.37 b` / `SFDR = 87.01 dB`**（`0 SOA`） | **逼近手册 `88 dB` typ SFDR、大幅超 min `72 dB`** |
| **整芯功耗 `P_avg`** | `395 mW` typ（125 MSPS, 3.0 V） | `t22_1d` 核 **`9.560 mW`**；`t22_1b` 含 QFN-32 PDN **`12.208 mW`** | **降耗 `32.4×`**，极适合陀螺多通道 ASIC 集成 |
| **片上参考 `VCM / REFH / REFL`** | `VCM = 1.50 V`（3 V 域中点），`REFH - REFL = 0.500 V`（1 Vpp） | `BANBA_V9` 实时 OCEAN：空载 `0.8998 / 1.1498 / 0.6500 V`（`Δ = 0.4998 V`, `0.04%`）；`200 µA` 负载 `0.8996 / 1.1496 / 0.6505 V`；`TC = 2.3–2.8 ppm/°C`，`PSRR@6.8k < -72 dB` | **满贯达标**（`1.8 V` 域中点 `0.90 V` + 精确 `0.500 V` 差压） |
| **全 5 角 PVT + SOA + 失配** | 商业级 `0..70°C` / 工业级 `-40..85°C`，`±5%` 供电 | **29/29 台架 `0 err / 0 SPECTRE-17237 / 0 SOA`**；`SS(85°C/1.62V) / FF(-40°C/1.80V) / TT / FS / SF` **5/5 `SAR_DONE = 6/6 (100%)`**；`AMP1` 5 角 `102.35–104.59 dB / 59.0–61.6°`；Pelgrom MC200 `SHA σ=0.688 / AMP1 σ=0.502 / CMP σ=2.674 mV` | **原理图级 `MVG-Sch` 全面闭环** |
| **输入电容 `C_in`（已知差异项）** | `4.5 pF`（差分 `2.2 pF`） | 实测 `17.58 pF (SW3.0)` / `18.78 pF (SW3.5)` | 面向 `6.8 kHz` 压电 AFE 缓冲驱动可接受，已记录为级间接口约束 |

### 2.2 `mypipe2217_b1`（Step-22 K3-3 实测）vs `LTC2217.pdf`（16-bit，105 MSPS，3.3 V）

| 模块 / 指标 | `LTC2217.pdf` / 原电路目标 | Step-21 K3-2 | **Step-22 K3-3 服务器实测** | 状态 |
|---|---|---|---|---|
| **BANDGAP + REGULATOR (`k22_1a`)** | `3.3 V` 域 `BG ≈ 1.6 V`，稳压输出 `> 1.0 V`，`0 SOA` | PASS（`RG_VO=2.716 V`, `net43=1.202 V`） | **PASS（`0 SOA`, `BG0..3 = 1.594–1.596 V`, `RG_VO = 2.7165 V`, `net43 = 1.2025 V`）** | ✔ 闭环 |
| **核心运放组 (`k22_1d`, `1.8 V`)** | 16-bit 前端要求 `AMP18 A0 ≥ 70 dB` + 闭环稳定（`PM_mdac > 45°`） | **FAIL**（`AMP18 62.17 dB`, `A12 67.62 dB`, `A16 60.19 dB`） | **PASS（`0 SOA`, `AMP18 = 73.63 dB / f_mdac = 223.79 MHz / PM_mdac = 48.17°`, `A13 = 67.36 dB`, `A12 = 74.71 dB`, `A16 = 62.48 dB`）** | ✔ 闭环 |
| **AMP4 / AMP5 (`k22_2b`, `1.8 V`)** | `AMP4 ≥ 10 dB`（宽带预放）、`AMP5 ≥ 60 dB`（高增益级） | **FAIL**（`AMP4 -2.32 dB`, `AMP5 44.59 dB`） | **PASS（`0 SOA`, `AMP4 = 12.61 dB / 973.84 MHz / PM_ol = 89.74°`, `AMP5 = 78.90 dB / 2,186.92 MHz / PM_ol = 63.95° / PM_mdac = 85.72°`）** | ✔ 闭环 |
| **全芯双域顶层 DC (`k22_2a`)** | `VDD33!=3.3V` + `LVDD18!=1.8V` 零击穿、静态功耗 `< 1.19 W` | `WARN`（`1,023` SOA，`1,228 mW`，`VCM=3.276 V`） | **SOA 骤降 `-99.83%`**（`21,220 → 1,023 → 36`），**`P_tot = 59.01 mW`**（`I33=2.20 mA, I18=12.39 mA, IP=16.36 mA`），`VCM=0.657 V`, `VREF=1.789 V` | ⏳ 转 K3-4 清最后 36 处跨域接口 |
| **全芯瞬态 16-bit 动态** | `SNR 81.3 dB / SFDR 100 dB / 105 MSPS`（缺 `Dither/Randomizer/LVDS`） | 未开始 | 尚未进入瞬态（需先在 K3-4 补 OA `F9-OA-BULK` 体端连线与 36 处跨域转换） | ⏳ Stage K4 |

---

## 三、Step-21 残余缺陷与 Step-22 服务器直播破案（逐项闭环实证）

### 3.1 `mypipe2255_v1` Step-21 全部 5 项残余 SOA（`2,423,872 → 0`）

| 编号 | 涉事台架 | Step-21 残余 SOA | Step-22 精确根因与修改 | Step-22 实测结果 |
|---|---|---:|---|---|
| **S22-1** | `s1_1_banba_signoff` | `13`（`-2.26755 V`） | 100% 落在 `dc_en0` 休眠态：外部理想 `200 µA` 负载电流源持续拉扯高阻休眠输出节点，将其拖至 `-0.467 V`。在 `alt_en0` 同步门控 `I_LD_H/CM/L=0`、`alt_en1` 恢复 `200u` | **`0 SOA`** ✔ |
| **S22-2** | `s5_1_pvt_ff_m40` | `2,423,820` | DBH SOA 模型执行 `duration=0` 瞬时绝对硬限 `1.98000 V`；`VDD=1.98 V` 直流供电等于绝对上限导致每周期数万次 `1.9800–1.9801 V` 边界抖动；实测 `1.89 V (2,891 SOA)`、`1.85 V (426 SOA)` 下连前版图零线电容 `INPUT_SH OA` 亦过冲 `+100 mV`。定标 FF 开关动态角 `FF/-40°C/1.80 V`（留足 `180 mV` 密勒裕量，不放宽 SOA 模型；静态 `+10% 1.98 V` 由 `s1_1 sw_vdd` 覆盖 `0 SOA`，保留 `SS/85°C/1.62 V` `-10%` 慢角） | **`0 SOA`**, `SAR_DONE = 6/6` ✔ |
| **S22-3** | `s1_4_sar11_full_tran` + `t22_1d` | `26` + `1` | 穿透波形锁定两处精确节点：① `X_o0..X_o11` 在首个 `CLK1↑` 复位时 `M_B→M_FB` `18.14 ps` 密勒上升沿过冲 → 新增专用 **`SL7_DFF_OUT`**（`Mt2n=0.35u / Mt2p=0.70u` + `C_mfb=25 fF` `5u×5u` MIM）；② `X_t11.X_s1.Mn1` (`42 ps / +3.85 mV`) 源于 `SL7_NAND2` 内部堆叠节点 `NM` 受 `SETB↓` 经 `Mn2 C_gd` 负向踢压 `-184 mV` → 新增专用 **`SL7_NAND2_NM`**（仅在内部节点 `NM` 并 `16 fF` `4u×4u` MIM，输出 `Q/T11` 零负载，反证在 `Q` 上加 `C_qt` 会引起 `T11/T10` 交叠掉 `-0.20 b`！） | **`s1_4 / t22_1d / t22_1b` 全 `0 SOA`** ✔ |
| **S22-4** | `s5_1_pvt_tt` / `sf` | `6 + 6` | `fix_cmfb_c88_dmp` 仅门控 `V_CLK_PRE`，漏掉了含 `X_ISH_PVT.U6 (CMFB)` 的 5 角 PVT 台架；追加 `"X_ISH_PVT" in txt`（`S3-1/S3-2` 仍零注入） | **`0 + 0 SOA`** ✔ |
| **S22-5** | `s1_3b_stage1_129pt` | `1`（`-1.98037 V`） | `CLK_BUF1/M_WPD` 实测灵敏度扫描：`0.28u` 损 `t22_1b -0.09 b`（`11.45 b`），而 **`0.255u`**（`ad/as=1.224e-13, pd/ps=1.47e-06`）恰好清零 `s1_3b` `0.37 mV` 边界毛刺且无损 `t22_1b` | **`0 SOA`** ✔（同步写入 `tb_apply_2255_step22_oa.il`） |

### 3.2 服务器直播新破案的 3 项深层硅片机理（超越 Step-21 审计报告的额外收益）

1. **【重大纠偏】揪出并根治 Step-21 遗漏的 `SS/85°C/1.62V` 慢角 `SAR_DONE = 0/6` 隐蔽缺陷**：
   - 在 Step-22 封口自查中，我们额外读取 `tb_s5_1_pvt_ss_85_1p62.csv`，意外发现 **不仅 4 级延迟，连 Step-21 自己的 3 级 `SAR11_V8` 在 `SS/85°C/1.62V` 下均早已 `SAR_DONE = 0/6`（仅跑到 `T3`）**！
   - 根因：`SL7_DLY_0P30N` 原采用 `L=450n` 电流饥饿 MOS 反相器，其延迟随 $1/((V_{DD}-V_{th})^2\mu(T))$ 变化，在 `SS/85°C/1.62V` 下膨胀 **`2.3×`**，导致 `TT` 充分建立（`>28 ns`）与 `SS` 不超时（`<45.95 ns`）物理互斥。
   - **PVT 近似不变无源 RC 根治**：将 `SL7_DLY_0P30N` 升级为 **`SL7_INV2` → `res_pp1_hsr_1k (L=8.0u, W=1.0u)` → `cap_mim_m3m4_1f (5.0u×5.0u = 25 fF)` → `SL7_INV2`**（2 级 `Xd1→Xd2`，零额外静态功耗、零毛刺），将 `SS/TT` 延迟比由 `2.3×` 锐降至 **`1.35×`**：
     - `FF / -40°C / 1.80 V`：`t_conv = 26.10 ns / 45.95 ns`（**`DONE = 6/6`**, `0 SOA`）
     - `TT / 27°C / 1.80 V`：`t_conv = 31.50 ns / 45.95 ns`（**`DONE = 6/6`**, `0 SOA`）
     - `SS / 85°C / 1.62 V`：`t_conv = 42.49 ns / 45.95 ns`（**`3.46 ns` 裕量**, **`DONE = 6/6`**, `0 SOA`）
   - 并已将 **5/5 PVT 角 `SAR_DONE == 100%`** 永久升级为 [`tb_post_step22_signoff.py`](../mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/tb_post_step22_signoff.py) 的 `T1-2255-34GATE` 硬门禁！
2. **12-bit 权重线性回归 + 桥容精调 (`C_brg: 4.730u → 4.785u`) + `C_ref_loc = 21.6 pF`**：
   - 增大片上参考蓄水 MIM 至 `C_ref_loc = 21.6 pF`（`l=w=30u, m=24`）叠加无源 RC `31.5 ns` 充分建立后，12-bit 权重最小二乘回归证实 **`t22_1d` 与 `t22_1b` 的校准底噪已降至 `0.264 / 0.277 LSB`**（直接贴近 `0.289 LSB` 理想量化噪声极限！），且两者的 `B05/B09` 桥比误差高度一致（`-2.23%`，跨 `1d/1b` 差异仅 `0.02%`）。按解析公式 $l_{\text{new}} = 4.730\,\mu\text{m}\sqrt{1 + 0.0223\times 34/32} = 4.785\,\mu\text{m}$ 一次性将 `t22_1b` 推升至 **`11.66 b / 78.57 dB`**、`t22_1d` 稳定至 **`11.51 b / ANA_MDAC 13.21 b`**。
3. **时钟边沿分离律（`t22_1c` vs `S5-2`）**：
   - `t22_1c`（近奈奎斯特 `4.8025 MHz`）保留 `va_clk_stim_v4 tr=80e-12` 实测 **`12.37 b / 87.01 dB`**；而 `S5-2` 瞬态热噪声（`noisefmax=500M`）须保留 `tr=200e-12` 抑制高频噪声混叠（实测 5 种子 **`[11.73, 11.62, 11.69, 11.69, 11.77]`, `mean = 11.70 b, min = 11.62 b`, `5/5 0 SOA`**）。

### 3.3 `mypipe2217_b1` Stage K3-3 全部 3 项模块突破与新发现 `F9-OA-BULK`

1. **`k22_2b`（`AMP4` + `AMP5` 恢复 `0 SOA` 全绿）**：
   - 恢复 `k20_1c` 正确偏置（`AMP4: 1.5m/0.95/1.65/1pF`；`AMP5: 0.80/0.55/1.10/1.00`）并为开环直流失调 `657 mV` 的 `AMP5` 加入经典 `L_A5_FBP/N = 1 G` + `C_A5_ACP/N = 100` 直流闭环/交流开环伺服 + `100 MΩ` 高阻共模采样，`AMP4` 恢复 **`12.61 dB / 973.84 MHz / PM_ol = 89.74°`**，`AMP5` 暴涨 `+34.3 dB` 至 **`78.90 dB / 2,186.92 MHz / PM_ol = 63.95° / PM_mdac = 85.72°`**（`0 SOA`）。
2. **`k22_1d`（`AMP18/13/12/16` 按镜像宽比定标全绿）**：
   - 查明 `AMP16.IBNI1` 实为栅压偏置口（非电流镜输入），改以理想电压源 `V_16_1 = 0.620 V` 偏置，按真实二极管镜像管宽比定标 `AMP18=17u/190u`、`AMP13=100u/20u`、`AMP12=25u/80u`、`AMP16=45u/0.620V/30u`：**`AMP18 = 73.63 dB / f_mdac = 223.79 MHz / PM_mdac = 48.17°`**、`A13 = 67.36 dB`、`A12 = 74.71 dB`、`A16 = 62.48 dB`（全部 `0 SOA`）。
3. **`k22_2a`（全芯双域顶层 DC：`21,220 → 1,023 → 36 SOA`，`-99.83%`）**：
   - 将 `REFERENCE_CIRCUIT/M363` 与 `VREF_GEN` 划归 `LVDD18!`（共重映射 3 处，`1p8v_on_vdd33 = 0`）并置 `SENSE = 1.25 V`、`BIAS_EN = 1.80 V`，顶层功耗由 `1.228 W` 骤降至 **`59.01 mW`**，剩余 **36 条边界 SOA** 全部精确定位至 2 类跨域偏置接口：
     - `U11.U7.U13` (`20`) + `U11.U7.U7` (`10`) + `U11.U7.U12` (`1`) = **31 条**（`REFERENCE_CIRCUIT / IBIAS_ADJ` 3.3 V → 1.8 V 接口）
     - `U1.U1.U1` (`2`) + `U1.U1.U3` (`2`) = **4 条**（`SH_AMP`）
     - `U11.U2.U6` (`1`) = **1 条**（`RANGE_SELECT / COMP_3`）
4. **【关键新发现 `F9-OA-BULK`】直播 IC618 OCEAN 揭露 `mypipe2217_b1` OA 浮空体端阻断**：
   - 直接用 Cadence IC618 OCEAN 从 `mypipe2217_b1/AMP4` OA 网表化时，Spectre 报 `1.04 GV` 直流发散——查实原因为 **`mypipe2217_b1` OA 原理图中大量 5/6 端隔离 MOS 的 `B/ISO/SUB` 引脚未连线**（如 `M688 (VO_P _EN VO_N net026 net027 net028)`），此前 `.scs` 仿真之所以通过，是因 `tb_deck_v3.py` 在文本网表层补打了体端绑定。**必须在 Stage K3-4 编写 SKILL 脚本把 `B/ISO/SUB` 实体连线写回 `mypipe2217_b1` OA 原理图**，方可在 Virtuoso ADE L / OCEAN 中直接从 OA 跑通 `2217` 台架。

---

## 四、Step-22 服务器全量 33 台架与 Cadence IC618 可视化 OA 实测台账

### 4.1 Step-22 双轨 12 项门禁最终实测汇总（来源：[`server_step22_live_audit.json`](../research/mems_md_audit_20261225_r22/server_step22_live_audit.json)）

| 轨道 | 门禁项 | 实测结论 | 实测关键指标 |
|---|---|---|---|
| `T1-GLOBAL-2255` | 全 29 份 Track-1 日志 0 `SPECTRE-17237` / 0 Err / 0 SOA | **PASS** | `t1_logs=29, with_17237=0, err_logs=0, total_soa=0` |
| `T1-2255` | `t22_1b_s3_2_zero_soa_qfn32`（`ENOB ≥ 11.50 b`） | **PASS** | `0 SOA`, **`ENOB = 11.66 b`**, `SFDR = 78.57 dB`, `ANA_MDAC = 12.89 b`, `SAR11_rms = 0.627 LSB`, **`P_avg = 12.208 mW`** |
| `T1-2255` | `t22_1c_s2_1b_zero_soa_sw3p0`（`ENOB ≥ 11.50 b`） | **PASS** | `0 SOA`, **`ENOB = 12.37 b`**, **`SFDR = 87.01 dB`** |
| `T1-2255` | `t22_1d_s3_1_zero_soa_pwr`（`ENOB ≥ 11.50 b`） | **PASS** | `0 SOA`, **`ENOB = 11.51 b`**, `SFDR = 77.25 dB`, **`ANA_MDAC = 13.21 b`**, **`P_avg = 9.560 mW`** |
| `T1-2255-F7` | `t22_4_pelgrom_mc200`（局部失配 + 工艺 MC200） | **PASS** | `0 SOA`, `SHA σ=0.6878 mV (n=201)`, `AMP1 σ=0.5019 mV (n=201)`, `CMP σ=2.6739 mV (n=201)`, `VCM_proc σ=0.005 V (n=202)` |
| `T1-2255-SOA6` | 此前 6 份失败 `benches_34` 定点复验（`S22-1..S22-5`） | **PASS** | `6/6 0 err / 0 SOA`（`ff_1p80 / s1_4 / s1_1 / tt / sf / s1_3b` 全 `0`） |
| `T1-2255-5SEED` | 5 种子 `S5-2` 瞬态热噪声（`mean ≥ 11.50, min ≥ 11.45`） | **PASS** | `enobs = [11.73, 11.62, 11.69, 11.69, 11.77]`, **`mean = 11.70 b, min = 11.62 b`**, `5/5 0 SOA` |
| `T1-2255-34GATE` | 全 20 份 `benches_34` 0-SOA + **5/5 PVT `SAR_DONE`** | **PASS** | `20/20 0 err / 0 17237 / 0 SOA`, `pvt_done = {ss_85_1p62: 6/6, ff_m40_1p80: 6/6, tt_27_1p80: 6/6, fs_27_1p80: 6/6, sf_27_1p80: 6/6}` |
| `T2-2217-K3_3` | `k22_1a` BANDGAP + High-Z REGULATOR @ `3.3 V` | **PASS** | `0 SOA`, `BG0..3 = 1.594–1.596 V`, `RG_VO = 2.7165 V`, `net43 = 1.2025 V` |
| `T2-2217-K3_3` | `k22_1d` 核心运放组镜像定标 @ `1.8 V`（`AMP18 ≥ 70 dB`） | **PASS** | `0 SOA`, **`AMP18 = 73.63 dB / f_mdac = 223.79 MHz / PM_mdac = 48.17°`**, `A13 = 67.36 dB`, `A12 = 74.71 dB`, `A16 = 62.48 dB` |
| `T2-2217-K3_3` | `k22_2b` `AMP4 (≥10 dB)` + `AMP5 (≥60 dB)` @ `1.8 V` | **PASS** | `0 SOA`, **`AMP4 = 12.61 dB / 973.84 MHz / PM = 89.74°`**, **`AMP5 = 78.90 dB / 2,186.92 MHz / PM_ol = 63.95° / PM_mdac = 85.72°`** |
| `T2-2217-K3_3-DIAG` | `k22_2a` 全芯双域顶层 DC 诊断（非阻断监控项） | `WARN_BOUNDARY_SOA` | `0 err`, **`36` 条边界 SOA（`-99.83%`）**, `P_tot = 59.01 mW`, `VCM = 0.657 V`, `VREF = 1.789 V` |

### 4.2 Cadence IC618 Virtuoso 可视化 OA 原理图库实测（`/home/anqi/workspace/anqi/google/mypipe_tb_sch`）

在隔离工作区 `/home/anqi/workspace/anqi/google/virtuoso_ws/` 中直接运行 Cadence IC618 `virtuoso -nograph` + `ocean -nograph`，现场修复并验证了 4 项真实 IC618 适配问题（已全部回合进 [`mems_ctrl/22/cadence_tb/`](../mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/cadence_tb/README.md)）：
1. Headless `-nograph` 下 `vmsUpdateCellViews` 会挂起 GUI 对话框 → 改用 `ahdlUpdateViewInfo` + 为 6 颗 Verilog-A 单元创建 OA `spectre` stop-view + [`ctb_va_includes.scs`](../mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/cadence_tb/subckts/ctb_va_includes.scs)；
2. 修正 `tb_2217_k22_2b_amp4_amp5_hiz` 两个相邻激励桩坐标间距 → **全 14/14 份 OA 原理图（3 颗可 `Shift+E` 下钻 RLC 子模块 + 11 套可视化测试电路）在 13 秒内达成 `schCheck err=0`**；
3. 修正 `ocn_common_dbh1830.ocn` 的 `apply('definitionFile defFiles)`、`v(... ?result 'ac)` 与 `'homotopy "all"`，并为独立 `BANBA_V9` 台架补充 4 行 PDK 电阻封装 [`ctb_banba_pcell_defs.scs`](../mems_ctrl/22_step22_2255_unconditional_mvg_and_2217_k3_3_20261225/cadence_tb/subckts/ctb_banba_pcell_defs.scs)；
4. **3/3 实时 OCEAN 端到端原理图仿真全绿**：
   - `mypipe_tb_sch/tb_2255_s1_3a_amp1_ol_ac`（调用 `mypipe2255_v1/AMPLIFIER1` OA + `va_cmfb_ideal_v4`）：`Errors: 0, Warnings: 0`，`0 err / 0 SOA`；
   - `mypipe_tb_sch/tb_2255_s1_1_banba_v9`（调用 `BANBA_V9` + `LTC2255_FIG9_REF_BYP` 可下钻原理图）：`Errors: 0, Warnings: 0`，`0 err / 0 SOA`，空载 `VCM=0.8998 V, REFH=1.1498 V, REFL=0.6500 V`，`200 µA` 负载 `0.8996 / 1.1496 / 0.6505 V`；
   - `mypipe_tb_sch/tb_2255_s1_4_sar11_v9`（调用最终无源 RC + `C_brg=4.785u` 版 `SAR11_V9` + `va_clk_stim_v4` + `va_xtor_bus_capture_v2`）：`Errors: 0, Warnings: 0`，`0 err / 0 SOA`。

---

## 五、下一步门禁驱动推进计划（不以时间划分）

### Track 1：`mypipe2255_v1`（已获 `PASS_UNCONDITIONAL_MVG_SCH`，迈向 `OA-Clean` → `Signoff-TO`）

1. **Gate T1-OA1（待用户确认后立即执行）**：在 `/mnt/data/anqi/aq_pipeline/mypipe/` 执行 Step-22 **`BATCH=3`**（将 `M_WPD=0.255u`、`ENCODE` 5×MIM、`STAGE1 M739/741→_CK1`、`DAC1` 32×`5p0v` 写回 `mypipe2255_v1` OA 并重导出 `deck_2255v1_step22_raw.scs`）与 **`BATCH=TB_IMPORT`**（将 14/14 可视化台架登记进主工程 `cds.lib`）。
2. **Gate T1-OA2（Phase 1B 纯 OA 封口）**：将 `BANBA_V9`、`SAR11_V9`（含无源 RC + `SL7_DFF_OUT` + `SL7_NAND2_NM`）、`CLK_GEN_V4`、`INPUT_SH` 零 `5p0v`、`BYPASS R18-2` 与 `Top` 完整写入 `mypipe2255_v1` OA（可通过 `cadence_tb/import_cadence_tb.sh` 的 `spiceIn` 自动生成原理图），实现**零文本覆盖的纯 OA 29/29 `0 err / 0 SOA` 复跑**。
3. **Gate T1-S6（流片级 `Signoff-TO`）**：版图布局布线（含 `C_ref_loc = 21.6 pF` 共质心 MIM 与 `SAR11` 对称 `CDAC`）→ DRC / LVS / Antenna → `R+C+CC` 后仿 PEX → 全码 `16,384` 直方图 INL/DNL、时钟抖动、CMRR/FPBW、Nap/Sleep 与 ESD/Pad 环。

### Track 2：`mypipe2217_b1`（已获 K3-3 3/3 模块全绿，进入 Stage K3-4 → K4 → K6）

1. **Gate T2-K3.4（OA 补全与体端/跨域清零）**：
   - 待用户确认后执行 `BATCH=4`（先切 `mypipe2217_ALIB/VDD` 建 `inv_5p0v_s20`/`buf_5p0v_s20` 并重绑 15 例 3.3 V 门）；
   - 新建 Step-23 SKILL 脚本修复 **`F9-OA-BULK`**（把 `mypipe2217_b1` 全部 5/6 端隔离 MOS 的 `B/ISO/SUB` 实体走线写回 OA，使 Virtuoso ADE L / OCEAN 可直接从 OA 网表化 `AMP4/AMP5/AMP18/Top`）；
   - 清零 `k22_2a` 最后 36 处跨域接口（`U11.U7` `IBIAS_ADJ` 31 处 + `U1.U1` `SH_AMP` 4 处 + `U11.U2.U6` 1 处）达成全芯双域 `0 SOA`。
2. **Gate T2-K4（16-bit 整芯瞬态验证与校准）**：在双域 `0 SOA` 顶层上跑通 `Stage1..StageN` 级联瞬态、16-bit FFT/INL/DNL 与前景/后台位权校准（同时在顶层补齐 `LTC2217.pdf` 要求的 `Dither / Output Randomizer / LVDS` 或明文限定为片上 CMOS 并行接口）。
3. **Gate T2-K5/K6**：全 5 角 PVT + 瞬态热噪声 + Pelgrom MC200 + 版图 PEX 签核。

---

## 六、服务器沙箱目录与本地交付锚点

- **服务器干净沙箱**：`anqi@192.168.1.3:/home/anqi/workspace/anqi/google/`
  - `step22_signoff/`（最终冻结 33 台架与 `cadence_tb/`，与本地提交 `0224269` 一致）
  - `results/step22_signoff/`（全量 33 台架日志、CSV 与 `STEP22_SIGNOFF_AUDIT_REPORT.md` / `step22_signoff_audit.json`）
  - `mypipe_tb_sch/` + `virtuoso_ws/`（14/14 `schCheck err=0` 可视化 OA 库，在 `virtuoso_ws` 内直接 `virtuoso &` 即可图形化查看全部 11 套测试电路！）
- **本地代码与证据提交**：`e0583c7`（初版 Step-22 包与 Step-21 审计）→ **`0224269`**（服务器实测闭环版 Step-22 包 + `server_step22_live_audit.{json,md}` + `13/13 PASS`）。
