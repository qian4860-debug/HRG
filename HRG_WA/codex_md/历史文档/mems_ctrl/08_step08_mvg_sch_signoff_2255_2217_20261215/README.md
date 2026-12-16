> Codex 文档归档副本｜原路径：[mems_ctrl/08_step08_mvg_sch_signoff_2255_2217_20261215/README.md](<../../../../mems_ctrl/08_step08_mvg_sch_signoff_2255_2217_20261215/README.md>)
> 来源提交：`0de5780b17af`；源 SHA256：`40a63457e37cd3802dad388e226263c244a71dd335f2dc9c68c4eafe27402b6c`。历史结论须结合版本阅读。

# Step-08 · 最终 `MVG-Sch`（34/34 项严苛签核门禁）定案包（`mypipe2255_v1` & `mypipe2217_b1`）

> **定位**：承接 Round-9 对 Step-07 全量 22 组台架 / 26 次 Spectre 实测（`23/33 PASS, 10 FAIL`，较 Step-06 净增 `+9 PASS`，26/26 `rc=0 / 0 errors / 0 SOA`、`S1` 20/22 绿灯）的独立穿透取证（见 [`google_md/30`](<../../../../google_md/30_MEMS_md_Step07穿透评审与Step08签核定案包_2255_2217_20261215.md>) 与 [`mems_md_r9_forensic_audit.json`](<../../../../research/mems_md_audit_20261215_r9/mems_md_r9_forensic_audit.json>)）。  
> **核心结论**：Step-07 遗留的全部 **10/10 FAIL** 均源于**唯一根因 `R9-1`（`BANBA_V5` 核 `C_m1→GND` PSRR 泄放 + 缓冲器密勒 `5.41 MHz` 谐振引发 `2.64 MHz = fs/4` 次谐波极限环振荡与高压摆跌落）**；`STAGE1` 本身在理想参考下已达 **`12.01 b`（`63.05 µV rms`）**，严禁改动 `STAGE1` 或 OA 原理图！  
> **本包特性**：**零 OA 修改（`APPLY_OA=0 EXPORT_NL=0` 默认直复用已验真 `deck_2255v1_step07.scs` 与 `deck_2217_b1_step07.scs`）**，仅升级 [`ckt_bandgap_sub1v_180_v6.scs`](<../../../../mems_ctrl/08_step08_mvg_sch_signoff_2255_2217_20261215/ckt_bandgap_sub1v_180_v6.scs>)（`BANBA_SUB1V_REF_180_V6`）并永久合并服务端 `B22`/`B23` 修复 + 新增 **第 34 项门禁（三路缓冲器原生 Spectre `STB PM ≥ 55°`）**。**Batch A（S1）仅需约 2 分钟即可见效！**

---

## 1. 交付包文件清单（19 文件全自包含，纯 LF + UTF-8 无 BOM）

| 分类 | 文件 | 关键变更 / 作用 |
|---|---|---|
| **核心电路升级（R9-1）** | `ckt_bandgap_sub1v_180_v6.scs` | **全新 `BANBA_SUB1V_REF_180_V6`**：① 核改为 `VDD2!` 参考单级 PMOS 折叠共源共栅 + `C_vgp_dd = 12 pF (VG_P↔VDD2!)` + 无死锁独立 `V_BN1` 主镜像 + 5 路 `4 pF` 电源/地偏置去耦 + 3 路 `40 kΩ / 6 pF` 零直流 RC 滤波；② 缓冲器改为**零密勒 `VOUT`** + 轨参考超前-滞后（`24 kΩ / 6 pF`）+ **`1:8` `VDD` 跟踪 Class-AB 电流镜推挽（`L=280n`）** + 3 路内置 `IP_FB` 原生 `STB` 探针 |
| **保留已验真晶体管电路** | `ckt_clk_gen_nonov_180_v3.scs`、`ckt_sar11_full_180_v3.scs`、`step08_helpers.scs` | Step-07 已证全绿（`SAR11_V3` 33 点 `rev=0, DONE=100%`，5/5 PVT 全过） |
| **保留已验真 Verilog-A** | `va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_adc_capture_v3.va`、`va_sar11_backend_v3.va`、`va_hrg_piezo_afe_src_v3.va`、`va_xtor_bus_capture_v2.va` | 全量 `ahdlcmi` 0 error 验真通过（含 `R8-6` 连续叠加 AFE 源） |
| **永久合入 B22/B23 台架生成器** | `tb_signoff_step08.py` | 切换至 `BANBA_SUB1V_REF_180_V6`；**永久合入 `B22`**（`AMP4 C78/C79=11.5u`、`AMPLIFIER1 M749/M746 m=9, M743 m=52, M710/M700 m=12`、`CMFB M352 l=550n m=1`）；**永久合入 `B23`**（4 处 `va_cmfb_ideal_v4` 全改 `f_pole=100e6`）；预置 `r_ctat_l=36.830u, r_tap_k=0.90392`；`tb_s1_1` 新增 `stb_vcm / stb_refh / stb_refl` |
| **34 项严格签核评估器** | `tb_post_signoff_step08.py` | 保留 Step-07 全部 33 项严格门禁 + **新增第 34 项（三路缓冲器原生 Spectre `STB PM ≥ 55°`）**，输出 `SIGNOFF_REPORT_step08.md` & `signoff_report_step08.json` |
| **一键阶段门禁驱动器** | `run_step08_signoff.sh`、`step08_cdsenv.sh`、`step08_env.sh` | 默认 `APPLY_OA=0 EXPORT_NL=0` 直复用已验真 `deck_2255v1_step07.scs` / `deck_2217_b1_step07.scs`；仍支持可选 `APPLY_OA=1 EXPORT_NL=1`（含 `B21` 零 `nonlocal` 硬护栏与 `ENCODE 64/64` 断言） |
| **可选 OA/导出脚本（只读备援）** | `tb_fix_2255_step08_oa.il`、`tb_fix_2217_k2b_res_dlib.il`、`tb_export_netlists_step08.il` | Step-07 OA 已落盘且验真，Step-08 默认无需重跑；仅作自包含备援 |

---

## 2. `BANBA_SUB1V_REF_180_V6` 关键晶体管与无源定标摘要

| 模块 | 关键器件 | 实库型号 / 尺寸 | 偏置与物理指标 |
|---|---|---|---|
| **Banba 核（1 级 `VDD2!` 折叠共源共栅）** | `M_in1 (VB)` / `M_in2 (VA)` | `pch_svt_iso_1p8v` `L=1.5u W=20u m=4`（体=`V_OP_TAIL`） | 尾流 `M_p4 (29.5 µA)` 无共源共栅多留 `+0.18 V` 冷启动裕量；`VB` 在镜像侧确保严格负反馈 |
| | `M_op_fn1/2`, `M_op_nc1/2`, `M_op_pl1/2`, `M_op_pc1/2` | `29.5 µA / 14.75 µA` 全饱和 | `OP_PMIR ≈ VG_P ≈ VDD2 - 0.72 V` 镜像匹配 `<0.1 mV` 系统失调 |
| | **`C_vgp_dd`** | `cap_mim_m3m4_1f` `l=w=48.99u m=5` (`12.0 pF`) | **直连 `VG_P ↔ VDD2!`**，令 `V_sg(M_p1..3)=0 V AC`（`PM_core≈86°`，10 Hz..100 MHz 零核漏！） |
| | `M_p_bn` / `M_n_bn` | `L=2.0u W=21.3u m=2` / `L=2.0u W=10u m=2` | 独立 `14.75 µA` `V_BN1` 主镜像，无串联 `M_pc_bn` **彻底杜绝 POR 死锁** |
| | 5 路偏置去耦 + 3 路 RC 滤波 | `4.0 pF × 5` + `40 kΩ / 6.0 pF × 3` | 零直流压降、零温漂影响、`τ=0.24 µs`（POR `4 µs = 16.7τ`），高频隔离 `-20 dB` |
| **零密勒 Class-AB 缓冲器（`NFC_V6` / `PFC_V6`）** | Stage-1 折叠共源共栅 + Monticelli 浮栅网 | `Itail=29.5 µA`, `M_ab_n (4u/350n) \|\| M_ab_p (16u/350n)` | `VIN` 接 `M_i1` 镜像侧、`VFB`（经 `IP_FB`）接 `M_i2` 输出侧，匹配非反相 Stage-2 负反馈 |
| | 轨参考超前-滞后补偿 | `R_zp/R_zn = 24 kΩ (24u/1u)`, `C_zp/C_zn = 6.0 pF (44.72u m=3)` | `VSP→VDD2!`、`VSN→GND1!`，**零 `VOUT` 密勒电容**，`C_L=100 pF` 作主极点 |
| | Stage-2 `1:8` `VDD` 跟踪 Class-AB 推挽 | `M_2n (6u/350n)→M_mp1 (16u/280n)→M_op (16u/280n m=8)`；`M_2p (15u/350n)→M_mn1 (6.4u/280n)→M_on (6.4u/280n m=8)` | `Iq_pre=11.1 µA`, `Iq_out=88.8 µA`（峰值 `>8 mA` 源 / `>10 mA` 灌），**总电流 `I_tot ≈ 0.72 mA < 1.0 mA`**；7 节点 MNA 验真：**`fu=11.0–12.9 MHz`, `PM=69–73°`（全 PVT/CL）, `PSRR@6.8k≈-72 dB`, `Peak≈-36 dB`, `tran_load≈2.0–2.4 mV`** |

---

## 3. 服务器分阶段执行指南（门禁驱动，不以时间划分）

> 将本目录上传/同步至服务器 `${MYPIPE_ROOT}/mypipe2255_tb/step08_signoff/` 后依次执行：

### Batch 0 · 干跑验真（生成全部 22 组 Step-08 台架，零 Spectre 消耗）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step08_signoff
DRY_RUN=1 bash run_step08_signoff.sh
```
**退出门禁 0**：确认打印 `DECK2255=.../step07_signoff/deck_2255v1_step07.scs`、`tb_signoff_step08: generated 22 signoff benches`，0 报错。

### Batch A · Level S1 单元与 `BANBA_V6` 签核（复用 Step-07 OA 网表，约 2 分钟！）
```bash
DRY_RUN=0 STAGES="S1" \
  nohup bash run_step08_signoff.sh > /tmp/step08_batchA.log 2>&1 &
tail -f /tmp/step08_batchA.log
```
**退出门禁 A（进 Batch B 硬前提）**：`SIGNOFF_REPORT_step08.md` 中 **`S1` 全部 `23/23 PASS`（0 FAIL）**，特别核对：
- `Banba v6 All-3-Rail PSRR@6.8k < -55 dB & Peak < -10 dB`（目标 `-70 dB / -35 dB`）
- `Banba v6 All-3-Buffer native STB PM >= 55 deg`（目标 `~68–73°`）
- `Banba v6 Tran-Load Droop < 5 mV`（目标 `~2.0–2.5 mV`）
- `Banba v6 I(VDD2) < 1.0 mA`（目标 `~0.72 mA`）、`TC < 35 ppm/°C`、`Line/DC Load < 5 mV`、`EN=0 < 5 µA`
- `SHA / CMFB / AMPLIFIER1 / STAGE1 / SAR11_V3 / 2217_b1` 全部维持 Step-07 绿灯！

### Batch B · Level S2 / S3 / S4 全链与 HRG TDM 签核
```bash
DRY_RUN=0 STAGES="S2 S3 S4" \
  nohup bash run_step08_signoff.sh > /tmp/step08_batchB.log 2>&1 &
```
**退出门禁 B**：`S2-1a`（`ENOB ≥ 12.0 b, SFDR ≥ 82 dB`）、`S2-1b`（`≥ 11.5 b, ≥ 78 dB`）、`S2-2`（`IMD3 ≤ -80 dBc`）、`S2-3`（`rev=0, INL < 2.0 LSB14`）、`S3-1/S3-2`（零 VA 全晶体管 `ENOB ≥ 11.5 b, DONE=100%`）、`S4-1`（首采残差 `< 1.0 mV`）与 `S4-2`（`I/Q < 0.05°`）全绿。

### Batch C · Level S5 最终 `MVG-Sch` 34/34 签核（5 角 PVT + 真实瞬态噪声 + 200 次蒙特卡洛）
```bash
DRY_RUN=0 STAGES="S5" \
  nohup bash run_step08_signoff.sh > /tmp/step08_batchC.log 2>&1 &
```
**最终签核门禁（`MVG-Sch` 正式通过）**：
- `SIGNOFF_REPORT_step08.md` 达到 **`34/34 PASS（0 FAIL）`**
- 全部 22 组台架 **`0 errors / 0 SOA / 0 SFE-106`**（`s5_1_pvt_ff_m40_1p98` 应从 338 s 回归至 ~15 s！）
- 达成后将 `${TB2255_DIR}/results/step08_signoff/` 同步回本地 `G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step08_signoff\` 即可正式封版 `MVG-Sch` 并进入版图/后仿（`Level S6 PEX`）！

---

## 4. 安全红线

1. **严禁修改黄金只读库** `mypipe2255`、`mypipe2217`、`LTC2255`、`LTC2217`；本步默认 `APPLY_OA=0 EXPORT_NL=0`，亦不对 `mypipe2255_v1` / `mypipe2217_b1` OA 执行任何写入。
2. 如需单独复测某一子台架，使用 `DRY_RUN=0 STAGES="S1" ONLY="s1_1_banba_signoff" bash run_step08_signoff.sh`。
