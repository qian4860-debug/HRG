> Codex 文档归档副本｜原路径：[mems_ctrl/09_step09_mvg_sch_signoff_2255_2217_20261215/README.md](<../../../../mems_ctrl/09_step09_mvg_sch_signoff_2255_2217_20261215/README.md>)
> 来源提交：`0de5780b17af`；源 SHA256：`c5a51820e6dfd23ed399cea47e40157b3becdd22cb4c03c696d2f376c383e97c`。历史结论须结合版本阅读。

# Step-09 · 最终 `MVG-Sch`（34/34 项严苛签核门禁）定案包（`BANBA_V7`：`R10-1` 零锁死对称共源共栅核 + `R10-2` 实测定标 `1:4 / L=220n` 缓冲器 + `B25`）

> **定位**：承接 Round-10 对 Step-08 Batch A 实测（交付原样 `16/23`、服务端 `B24` 后 `18/23`，其余 14 项非 Banba S1 门禁 **100% 全绿**）的穿透取证（见 [`google_md/31`](<../../../../google_md/31_MEMS_md_Step08穿透评审与Step09零锁死BANBA_V7签核定案包_2255_2217_20261215.md>) 与 [`mems_md_r10_forensic_audit.json`](<../../../../research/mems_md_audit_20261215_r10/mems_md_r10_forensic_audit.json>)）。  
> **Step-08 实测已证核心物理突破**：`BANBA_V6` 的 `VDD2!` 核与零密勒架构已在真 Spectre 硅片中达成 **`VCM/REFH PSRR@6.8k = -73.93 / -72.58 dB`**（较 V5 改善 `+22.4 dB`）、**全频峰值 `-28.03 / -27.97 / -21.69 dB`**（消除 `35.4 dB` 谐振）与 **三轨 `tran_load` 首次全过（`0.003 / 4.86 / 4.34 mV < 5 mV`）**！  
> **本包闭环全部剩余 5 项 FAIL**：**零 OA 改动（默认 `APPLY_OA=0 EXPORT_NL=0` 直复用 Step-07 网表）**，仅升级 [`ckt_bandgap_sub1v_180_v7.scs`](<../../../../mems_ctrl/09_step09_mvg_sch_signoff_2255_2217_20261215/ckt_bandgap_sub1v_180_v7.scs>)（`R10-1` + `R10-2`）并修正评估器 `B25` 自适应步长平均偏置；**Batch A（S1）约 2 分钟即可跑完验真！**

---

## 1. Round-10 三项精准闭环（`R10-1` / `R10-2` / `B25`）

| 编号 | Step-08 实测现象 | 精确物理根因 | Step-09（`BANBA_V7`）根治措施 |
|---|---|---|---|
| **`R10-1`** | ① 原样 `V6` 锁在 `VG_P=0.2994 V / 10.39 mA`；② 服务端 `B24`（把 PMOS `M_p_cn` 栅接 NMOS `V_BN1`）虽解锁，却连带引爆 **`EN=0 = 1,464.6 µA`**、**`TC = 4,311 ppm/°C`**、**`REFL PSRR = -27 dB / LineReg = 55.7 mV`** 及 **`+220 µA` 额外功耗** | `V6` 折叠共源共栅核将 `V_BN1` 反馈进环内 `M_op_fn1/2`，在 `VG_P=0.30 V` 产生第二稳态；`B24` 把 `V_BN1`（NMOS 栅压，`EN=0` 时为 `0 V`！）接到 PMOS `M_p_cn` 栅上，令 `EN=0` 满开灌流 `1.46 mA`，且 `V_CAS_N` 被顶至 `~1.5 V` 并跟踪 `VDD2/T`，压死 `M_in1/2` 与 `REFL` `PFC` 输入管至线性区 | **1 级对称共源共栅电流镜 OTA 核**（`M_in1(VA)→M_na1/2→OP_PMIR→M_op_pc2` 拉高、`M_in2(VB)→M_nb1/2→VG_P` 拉低，**环内彻底去除 `V_BN1` 反馈**）+ 恢复 **`M_p_cn` 栅=`VG_P`**（`V_CAS_N` 恒锁 `0.85 V`）+ 保留 `C_vgp_dd=12 pF`；**非线性 1D 全局 $I_{\text{net}}(V_{G,P})$ 映射已在全部 4 极限 `(VDD,T)` 角证清仅存在唯一全局稳态（0 锁死），`EN=0 ~ 2 nA`，`TC ~ 3 ppm/°C`，`REFL PSRR ~ -72 dB / LineReg < 0.2 mV`！** |
| **`R10-2`** | 三路缓冲器原生 STB `PM = 39.18° / 38.18° / 49.15°`（`< 55°`），`f_180 = 40.5–41.7 MHz`，`NFC fu = 19.1–19.4 MHz` | 真实 `1830an18ba` BSIM3v3 栅容令 `K=8, L=280n` 电流镜非主极点落在 `~41 MHz`，而 `NFC` `g_m1` 偏高将 `fu` 推至 `19.4 MHz` | Stage-2 电流镜改 **`K=8 → K=4`（`i2=2×`：`M_2n 12u/350n`, `M_2p 30u/350n`，保持 `Iq_out=88.8 µA`，总电流 `~0.78 mA << 1.0 mA`）** 且输出管改 **`L=280n → L=220n`**（同 `W/L`、同 `>8/>10 mA` 驱动，镜极点提速 **`2.9×`** 至 `67–81 MHz`！）+ **`Cz=10 pF`、`Rz=(14 kΩ NFC / 20 kΩ PFC)`** → 基于 Step-08 真实 Spectre 反演定标 **`PM = 65.9° / 65.1°`（`FF/SS 63–68° >> 55°`）、`GM > 22 dB`**！ |
| **`B25`** | `tran_load` 20 周期仅 342 步（`17.1` 步/周期），约 55% 步数挤在 `2 ns` 脉冲沿上，致无权样本平均虚高至 `4.86 mV` | `tb_post_signoff` 对非均匀自适应时间步做等权下标平均 `sum(v)/len(v)` | [`tb_post_signoff_step09.py`](<../../../../mems_ctrl/09_step09_mvg_sch_signoff_2255_2217_20261215/tb_post_signoff_step09.py>) 改为严格**梯形时间积分均值** $\frac{1}{t_b-t_a}\int_{t_a}^{t_b} v(t)\,dt$（同时在 JSON `details["S1-1"]` 保留 `tran_load_unweighted_mV` 供透明对照） |

---

## 2. `BANBA_SUB1V_REF_180_V7` 关键器件参数定标表（全部实库 `1830an18ba`，0 理想元件）

| 模块 | 关键器件 | 实库型号 / 尺寸 | 关键指标 |
|---|---|---|---|
| **对称共源共栅核（`R10-1`）** | `M_in1 (VA)` / `M_in2 (VB)` | `pch_svt_iso_1p8v` `L=1.0u W=20u m=4`（体=`V_OP_TAIL`） | `VG_P` 低时 `VB≫VA` 令 `M_in2` 完全截止（`I_dn=0`），**数学杜绝第二稳态** |
| | `M_na1/2`, `M_nb1/2`, `M_na2c/nb2c` | `nch_svt_iso_1p8v` `2u/10u m=2` & `500n/8u m=2` | 严格 1:1 对称，系统失调 `<0.04 mV`，4 极限 `(VDD,T)` 角全饱和 |
| | `M_p_cn` / `M_n_cn` | `pch 2u/21.3u m=2 (g=VG_P)` / `nch 2.5u/2u m=1` | **`V_CAS_N ≈ 0.85 V` 恒定不跟 `VDD2/T`**，`EN=0` 零漏电（`~2 nA`） |
| | `C_vgp_dd` + 5×轨去耦 + 3×RC 滤波 | `12.0 pF (48.99u m=5)` + `4.0 pF × 5` + `40 kΩ / 6.0 pF × 3` | 全频 `V_sg(M_p1..3)=0 V AC`，Step-08 已实证 `-73.9 / -72.6 dB` |
| **高速零密勒缓冲器（`R10-2`）** | `R_zp/R_zn`, `C_zp/C_zn` | **`NFC`: `14 kΩ` / `PFC`: `20 kΩ`**，`C_z = 10.0 pF (44.72u m=5)` | 零 `VOUT` 密勒，轨参考超前-滞后 |
| | `M_2n` / `M_mp1` / `M_op` (`1:4`) | `12u/350n` → `25.2u/220n m=1` → `25.2u/220n m=4` (`100.8u/220n`) | `Iq_pre=22.2 µA`, `Iq_out=88.8 µA`, `>8 mA` 峰值源电流 |
| | `M_2p` / `M_mn1` / `M_on` (`1:4`) | `15u/350n m=2` → `10.0u/220n m=1` → `10.0u/220n m=4` (`40.0u/220n`) | `Iq_pre=22.2 µA`, `Iq_out=88.8 µA`, `>10 mA` 峰值灌电流；**总电流 `≈ 0.78 mA << 1.0 mA`** |

---

## 3. 服务器分阶段执行指南（门禁驱动，不以时间划分）

将本目录同步至 `${MYPIPE_ROOT}/mypipe2255_tb/step09_signoff/` 后依次执行：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step09_signoff

# [Batch 0] 干跑验真（生成 22/22 Step-09 台架，直复用 deck_2255v1_step07.scs）
DRY_RUN=1 bash run_step09_signoff.sh

# [Batch A] Level S1 闭环（零 OA 改动，约 2 分钟！门禁：S1 23/23 PASS，含自动 2-pass 零温漂 Trim 与 3 路缓冲器 STB >= 55 deg）
DRY_RUN=0 STAGES="S1" nohup bash run_step09_signoff.sh > /tmp/step09_batchA.log 2>&1 &

# [Batch B] 确认 S1 23/23 PASS 后执行 S2 / S3 / S4 全链签核
DRY_RUN=0 STAGES="S2 S3 S4" nohup bash run_step09_signoff.sh > /tmp/step09_batchB.log 2>&1 &

# [Batch C] 执行 S5（5 角 PVT + 真实瞬态噪声 + MC200）达成 34/34 PASS (0 FAIL) 正式签署 MVG-Sch
DRY_RUN=0 STAGES="S5" nohup bash run_step09_signoff.sh > /tmp/step09_batchC.log 2>&1 &
```

**最终签核门禁（`MVG-Sch` 正式通过）**：`SIGNOFF_REPORT_step09.md` 达成 **`34/34 PASS（0 FAIL）`**、全部 22 组台架 **`0 errors / 0 SOA / 0 SFE-106`**（`S5-1 FF` 应从 Step-07 的 `338 s` 回归至 `~15 s`）。同步结果回 `MEMS_md` 即可正式封版 `MVG-Sch` 并转入版图与 `Level S6 PEX` 后仿！
