> Codex 文档归档副本｜原路径：[mems_ctrl/14_step14_mvg_sch_final_2255_2217_20261219/README.md](<../../../../mems_ctrl/14_step14_mvg_sch_final_2255_2217_20261219/README.md>)
> 来源提交：`c5b882ea18d6`；源 SHA256：`d9c7122b466cf1ec535b96be0be3654d5f79f22387bb6cb8fbe6ca3713fc1ab5`。历史结论须结合版本阅读。

# Step-14 Final `34/34 MVG-Sch` Signoff Package (`mypipe2255_v1` & `mypipe2217_b1`, 2026-12-19)

本目录为 **Round-15 实证闭环交付包**，严格以 `G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf` / `LTC2217.pdf` 为基准，在完整锁定 Step-13 已通过的 **29/34 门禁**（`S1-1` 9/9、`S1-2b` 2/2、`S1-3a/3b` 3/3、`S1-4` 2/2、`S1-5a/5b` 2/2、`S2-1a` 12.37 b / `S2-1b` 12.10 b / `S2-2` -84.02 dBc / `S2-3` INL 1.023 LSB14、`S4-1/4-2` 0.1058 mV / -0.0348°、`S5-1` 5/5 PVT `0 SOA`、`S5-3` MC200 100% 良率）的前提下，精准闭合最后 **5 项 FAIL**（`F1/F2`: `S1-2a` SHA/AMP4 PM；`F3/F4`: `S3-1/S3-2` 全晶体管 FFT；`F5`: `S5-2` 真硅 `tran-noise` FFT），冲击 **`34/34 MVG-Sch PASS`**。

---

## 1. 本包核心改动（R15-0 至 R15-4）

| 编号 | 针对问题 | 物理根因（Step-13 实证） | Step-14 精确电路修复 | 预期门禁结果 |
|---|---|---|---|---|
| **R15-0** | 永久合入服务器补丁与偏置统一 | Step-13 `tb_signoff_step13.py` 存在 `M117/M119/M137/M120` `elif` 遮蔽，且 `iref_cm` 仅在 `S1-2b` 设为 `14 µA` | 永久固化 `R14-M117fix`（`M117/119/137/120` 强制 `1p8v L=180n`）、默认 `iref_sha=18 µA`、统一全芯片 `iref_cm=13 µA`（`S1-2b` 与 `S2~S5` 一致） | `0` 个残留 `5p0v`；`S1-2b cm ≈ 0.909 V`，`S4-1 sh_vcm ≈ 0.892 V` |
| **R15-1** | `F1`: `S1-2a` SHA PM = `58.33°` (`< 60°`) | `iref_sha 12→18 µA` 使 `SHA f_u 100.4→147.8 MHz (+47%)`，折叠极点 `p2` 仅增 `+22%` | `SHA` 内 `M170/M178` 调为 `L=180n, m=10`（`g_m +24%`、`C_fold < +1%`、`C_gs +2.3%`），`M181/M242` 调为 `L=220n, m=20`（`C_gs -37%`） | `SHA PM ≈ 63~65° (≥ 60°)`，`AMP3 PM ≈ 55~57° (≥ 50°)`，`f_u ≈ 148 MHz`，`RTI ≈ 32.6 µVrms` 零退化 |
| **R15-2** | `F2`: `S1-2a` AMP4 PM = `57.32°` (`< 60°`) | `iref_sha 12→18 µA` 使 `AMP4 f_u → 128.8 MHz`，PM 降 `-3.1°` | `AMP4` 主补偿电容 `C78/C79` 由 `11.5u → 14.0u`（`+48.2%` 面积，`f_u → ~87 MHz`） | `AMP4 PM ≈ 63.5~65.5° (≥ 60°)`，零影响 `SHA` 主环与 `S2-1b` |
| **R15-3a** | `F3/F4` 根因 #1：`S3-1/S3-2` `ANALOG` 仅 `10.45/10.35 b` | Step-13 `p5_st1_2x` 铁证 `iref_st1=15 µA` 时 `AMPLIFIER1` 存在 `-2.23%` 未完全建立（`τ ≈ 12.1 ns`），`S3` 接 `SAR11` `C_DAC=1.40 pF` 后 `τ ≈ 13.3 ns` 且无法在采样相归零 `C_DAC`，产生 `+1.00%·vr_prev` 线性记忆（`R²=92.7%`） | `iref_st1` 升至 **`26 µA`**（`τ: 13.3 → ~7.5 ns`，`alpha(vr_prev) 1.00% → ~0.12%`），同时将 `AMPLIFIER1` `M710/M700` 调为 `L=180n, m=10`（`C_gs2 -31.8%`）、`M708/M679` 调为 `L=180n, m=16` 保护 `S1-3a PM ≥ 60°` | `S1-3a PM ≈ 65~67° (≥ 60°)`，`f_u ≈ 215 MHz`，`S3 ANALOG → ~12.4~12.6 b` |
| **R15-3b** | `F3/F4` 根因 #2：`SAR11_V6` 自身 SNR 上限 `11.48~11.67 b` | `S1-4 (+2.56%) / S3-1 (+1.70%) / S3-2 (+2.90%)` 三台架回归一致证明 `C_brg=4.826u` 使 LSB 权重偏重 `+2.4%` | `SAR11_FULL_180_V7`：按硅数据将 `C_brg` 精调为 **`l=w=4.766u, m=2`**（`-2.5%`），`M_main` 升 `m=2→3`、`C_boot 15.5u→16.5u`（锁死全部 `V6` `SS` 时序与 `0 SOA`） | `SAR11` 自身 SNR 上限 `11.48 → ~12.25 b`，`S1-4 INL 1.32 → ~0.75 LSB11` |
| **R15-3c** | `F3/F4` 根因 #3：`CLK_GEN_V3` 边缘偏慢且 `_CLK` 偏斜 `~100 ps` | `CG3_INV8` 驱动 `~1.8 pF` 顶层负载边沿 `~400 ps`，且反向支路多一级 `CG3_INV1` | `CLK_GEN_NONOV_180_V4`：正向支路补齐匹配 `CG4_TG`（偏斜 `< 15 ps`）+ 输出驱动加倍至 `CG4_INV16`（`W_n=48u/W_p=96u`），保持 `R7-2` 非交叠核不变 | `S3-1 → ~11.9~12.1 b`，`S3-2 → ~11.7~11.9 b`（双双 `≥ 11.5 b`） |
| **R15-4** | `F5`: `S5-2` 真硅 `tran-noise` = `11.37 b`（仅差 `-0.13 b`） | 实测白噪底仅 `91.28 µVrms`（优于商用 `LTC2255` `1 Vpp` `+5 dB`），但 `v_amp=0.44 V` 实为 `-1.29 dBFS`（非 `-1.0 dBFS`）且 `N=128` 落在 `bin 22` 瑞利噪峰 | `R15-3a`（`iref_st1=26 µA` 降 `AMP1` 噪功 `-33%` 并收回 `+0.17 dB` 建立损失）+ 严格按 `LTC2255.pdf` `-1.0 dBFS`（`v_amp=0.454 V` 对 `1.020 Vppd`）+ `N=256, M=23`（方差减半） | `S5-2 → ~11.58~11.65 b (≥ 11.5 b)`、`SFDR ~81 dB (≥ 78 dB)`，`SNR_dBFS ≈ 72.3 dBFS` |

> **重要工程边界**：
> 1. 默认 `DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0`，直接复用已验证的 `deck_2255v1_step07.scs` 与 `deck_2217_b1_step07.scs`，**无需在签核通过前改动 OA 库**。
> 2. **OA 原理图回注义务**：`mypipe2255_v1` 磁盘 OA 仍停留在 Step-07；在 Step-14 跑出 **`34/34 PASS`** 后，须将 `tb_fix_2255_step14_oa.il` 中的全部参数修复与头文件清单 `(A)~(F)` 回注到 `mypipe2255_v1` OA 并重新导出网表闭环，再进入版图/后仿（`Level S6`）。
> 3. **`mypipe2217_b1` 16-bit 边界**：本包 `S1-5a/5b` 仅覆盖 `mypipe2217_b1` 基础 G-Real 与 `AMP4`；16-bit 顶层 `LTC2217.pdf` 签核仍由独立 `Stage K3~K5` 承接。

---

## 2. 目录清单（19 个自包含 LF UTF-8 文件）

- 主控与脚本：`run_step14_signoff.sh`、`tb_signoff_step14.py`、`tb_post_signoff_step14.py`、`step14_env.sh`、`step14_cdsenv.sh`、`step14_helpers.scs`
- 晶体管子电路：`ckt_bandgap_sub1v_180_v8.scs`（锁死）、`ckt_clk_gen_nonov_180_v4.scs`（R15-3c）、`ckt_sar11_full_180_v7.scs`（R15-3b）
- Verilog-A 台架：`va_adc_capture_v3.va`、`va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_hrg_piezo_afe_src_v3.va`、`va_sar11_backend_v3.va`、`va_xtor_bus_capture_v2.va`
- OA / SKILL：`tb_fix_2255_step14_oa.il`、`tb_export_netlists_step14.il`、`tb_fix_2217_k2b_res_dlib.il`
- 操作手册：`README.md`

---

## 3. 分阶段门禁执行 SOP（无时间排期，严格门禁驱动）

将本目录整体同步至服务器（如 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step14_signoff/`）后，按以下阶段推进：

### Stage A — 安全干跑与静态网表自检（0 Spectre）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step14_signoff
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step14_signoff.sh
```
- **退出门禁**：成功生成全部 `22` 个 `benches/tb_*.scs`；确认 `tb_s1_2a` 含 `M170/M178 180n m=10`、`M181/M242 220n m=20`、`C78/C79 14.00000u`，`tb_s3_1` 含 `CLK_GEN_NONOV_180_V4`、`SAR11_FULL_180_V7`、`iref_st1=26.000u`、`I_IREF=13.000u`，`tb_s5_2` 含 `N=256 M=23 v_amp=0.454`。

### Stage B — `FAST_R15` 6 台架精准穿透冒烟（验证全部 5 个原 FAIL + 3 个关键回归点）
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="FAST_R15" SPECTRE_MT=8 bash run_step14_signoff.sh
```
运行 `s1_2a + s1_2b + s1_3a + s1_4 + s3_1 + s5_2`（6 台架，全绿后再跑全套）：
- **退出门禁**：
  1. `S1-2a`：`SHA PM ≥ 60°`（预期 `~64°`），`AMP3 PM ≥ 50°`（预期 `~56°`），`AMP4 PM ≥ 60°`（预期 `~64°`），`RTI < 40 µVrms`；
  2. `S1-2b`：`VO_cm ∈ [0.875, 0.925] V`（预期 `~0.909 V`），`ripple < 25 mVpp`；
  3. `S1-3a`：`AMPLIFIER1 A0 ≥ 80 dB`、`f_u ≥ 100 MHz`、`PM ≥ 60°`（预期 `~66°`）；
  4. `S1-4`：`SAR11_V7 DONE = 100%`，`INL < 1.5 LSB11`（预期 `~0.75 LSB11`）；
  5. `S3-1`：`ENOB ≥ 11.5 b`（预期 `~11.9~12.1 b`）、`DONE = 100%`；
  6. `S5-2`：`cal_ENOB ≥ 11.5 b`（预期 `~11.58~11.65 b`）、`SFDR ≥ 78.0 dB`；
  7. 全部 6 份日志 `0 errors / 0 SOA`。

> **单参数微调应急口（无需改代码）**：若 `FAST_R15` 某单一指标临门一脚，可直接用环境变量覆写复测：
> `STEP14_SHA_M170_M=12` / `STEP14_AMP4_C_U=15.00000u` / `IREF_ST1_UA=28` / `IREF_CM_UA=13` / `IREF_SHA_UA=18`。

### Stage C — 全量 22 台架 `34/34 MVG-Sch` 正式签核
`Stage B` 全绿后执行剩余阶段（或一次性跑全套）：
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S1" SPECTRE_MT=8 bash run_step14_signoff.sh
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S2 S3 S4" SPECTRE_MT=8 bash run_step14_signoff.sh
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S5" SPECTRE_MT=8 bash run_step14_signoff.sh
```
- **最终退出门禁（`MVG-Sch` 签核成立条件）**：
  - `SIGNOFF_REPORT_step14.md` 报告 **`34 / 34 PASS (0 FAIL)`**；
  - 全部 **`22 / 22`** Spectre 日志严格 `0 errors / 0 SOA violations`；
  - `S5-1` 五角（`TT/FF/SS/FS/SF`）全部 `SAR_DONE=True`、`SHA PM ≥ 48°`、`0 SOA`。

### Stage D — `34/34 PASS` 后的 OA 回注与网表闭环（仅在 Stage C 全绿后开启）
1. 在确认 `Stage C = 34/34 PASS` 后，对 `mypipe2255_v1` 备份副本执行 `APPLY_OA=1 DRY_RUN=0` 运行 `tb_fix_2255_step14_oa.il`，并按其文件头清单 `(A)~(F)` 完成 `INPUT_SH` / `CLK_BUF_NOV3` / `CMFB` / `BANBA_V8` / `SAR11_V7` / `CLK_GEN_V4` 的原理图拓扑回注与偏置固化（`iref_sha=18u, iref_st1=26u, iref_cm=13u`）。
2. 执行 `EXPORT_NL=1 DRY_RUN=0 STAGES="S1 S2 S3 S4 S5"` 以纯 OA 导出网表复跑一遍 `34/34`，完成 **`MVG-Sch` 原理图-网表 100% 一致签核**，随后转入版图与 PEX 后仿（`Level S6` / `Signoff-TO`）。
