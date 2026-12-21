> Codex 文档归档副本｜原路径：[mems_ctrl/13_step13_mvg_sch_final_2255_2217_20261218/README.md](<../../../../mems_ctrl/13_step13_mvg_sch_final_2255_2217_20261218/README.md>)
> 来源提交：`c5b882ea18d6`；源 SHA256：`bbcda4f099d938dff360672ed3f64e0232463aa0cf6bf751ede83250a6630757`。历史结论须结合版本阅读。

# Step-13 Final `MVG-Sch` (34/34) Signoff & Probe Package — `mypipe2255_v1` & `mypipe2217_b1`

- **日期**：2026-12-18
- **目标**：在 Step-12 实测（`STEP12_R13_1A=0` 已锁定 `S1-1 9/9`、`S1-2b 2/2`、`S1-3b 2/2`、`S1-4 2/2`、`S5-1 FF+SS PASS`、`S2-1a 12.34→12.40 b / SFDR 88.40 dB PASS`）基础上，通过**零猜测的 13 组并行探针（`PROBE`）+ 精准收口（`FAST → S1 → S2 S3 S4 → S5`）**关闭 `S2-1b`（10.48 → ≥11.5 b）、`S2-3`（0.945 LSB14）、`S4-1 sh_vcm`（0.896 V）与 `S4-2`（<0.05°），冲刺 `34/34 MVG-Sch`。
- **对标基准**：`LTC2255.pdf`（14-bit，1 Vpp / 2 Vpp，Fig.9 外部去耦）与 `LTC2217.pdf`（16-bit，`Stage K3–K5` 独立推进，不在本包宣称完成）。
- **默认零 OA 写入**：`APPLY_OA=0 EXPORT_NL=0 DRY_RUN=1`，直接复用已验收 `deck_2255v1_step07.scs` 与 `deck_2217_b1_step07.scs`。

---

## 1. 相对 Step-12 的核心变更（R14）

| 编号 | 对象 | 改动 | 依据 |
|---|---|---|---|
| **R14-1** | `tb_signoff_step13.py` | **永久回退 `R13-1a`**（删除 `trans_s2_2` 2×、`DAC1` 32× TG 化、`STAGE1` `M732P/729P/730P + CLK_TP`） | 服务器变体 `vD` 实证：`S2-1a` `9.21 → 12.34/12.40 b`、`SFDR 88.40 dB`、`S2-3 INL 7.84 → 0.945 LSB14` |
| **R14-2** | `tb_post_signoff_step13.py` | 修复 `eval_ramp_inl_dnl` 首尾半台阶截断阈值（`0.85 × 整数中位数` → `0.92 × IQR 浮点均值`），并透明记录 `cont_on_active` 与 `step_min/max` | `S12_no1a` `idx=1` 半台阶 `24`（真实步长 `27.47`）因 `0.85×27=22.95<24` 漏裁；修正后实测 `INL = 0.945 LSB14`（连续 `0.726`），判据 `<2.0` 不变 |
| **R14-3** | `tb_signoff_step13.py` + `tb_post_signoff_step13.py` | `tb_s4_1` 新增零负载 `V_CLK_PRE + X_CAP_PRE`（严格提前 `CLK↓` **1.50 ns**，避开 `M732` `80 ps` `-69.4 mV` 关断毛刺），保留原 `X_CAP` 作诊断列；`simulatorOptions` 收紧至 `reltol=1e-4 vabstol=1e-7` | `S12_deliv` vs `S12_no1a` 实证 `-69.38 mV` 仅发生在 `CLK↓` 边沿；`reltol=1e-3` 引起 `++aps` `±25–56 µV` 台阶跳变，在 `57.37°` 短弧（`cond=51.9`）上被放大为 `-0.094°` |
| **R14-4** | `tb_signoff_step13.py` + `tb_post_signoff_step13.py` + `run_step13_signoff.sh` | 新增零负载 `X_CAP_SH`（直测 `SH_VOP-SH_VON`，分离 `INPUT_SH` 与 `STAGE1`）+ **13 组并行探针 `STAGES="PROBE"`** + 20 档 `STEP13_R14_MODE`（含 `auto` 自动读取 `probe_winner.env`；`p10_ideal_ref` 标记 `DIAG_ONLY` 禁止用于签核） | 变体 `vK`（`2× M113/M450`）证明 `R_on` 非 `S2-1b` 瓶颈且使 `H3` 恶化 `+1.43 dB`、`A1 +6.70 LSB`；一次 `PROBE` 即可零猜测锁定真正根因 |
| **R14-5** | `tb_fix_2255_step13_oa.il` | 保留原经验证 Step-07/R7-R8 SKILL 逻辑，并在文件头补充完整 **OA 反向回注台账** | `Steps 08–13` 均 `APPLY_OA=0`，磁盘 OA 仍停在 Step-07，需在 `34/34` 通过后回注再移交版图 |

---

## 2. 文件清单（19 个文件，UTF-8 无 BOM，纯 LF）

| 文件 | 作用 |
|---|---|
| `run_step13_signoff.sh` | 主调度脚本（`DRY_RUN` / `PROBE` / `FAST` / `S1` / `S2` / `S3` / `S4` / `S5`） |
| `step13_env.sh` / `step13_cdsenv.sh` | Spectre 21.1 + IC618 环境初始化 |
| `step13_helpers.scs` | 独立台架 `res_pp1_hsr_1k_pcell_0` 封装与 `PKG_RAIL_180` |
| `tb_signoff_step13.py` | 22 套主台架 + 13 套探针生成器（含 `R14_MODES`） |
| `tb_post_signoff_step13.py` | 纯标准库 34 项门禁评估器 + `--eval-probes` 自动排名器 |
| `ckt_bandgap_sub1v_180_v8.scs` | 锁定 `BANBA_V8`（`9/9 PASS`） |
| `ckt_sar11_full_180_v6.scs` | 锁定 `SAR11_V6`（`R13-3`，`FF+SS PASS`，`INL=1.318`） |
| `ckt_clk_gen_nonov_180_v3.scs` | 全晶体管非交叠时钟发生器（`S3/S5-1`） |
| `va_adc_capture_v3.va` | 零负载单/双边沿采样采集器（`S1-3b`/`S4-1`/`X_CAP_SH`） |
| `va_clk_stim_v4.va` | 非对称零擦除时钟与多模式激励源 |
| `va_cmfb_ideal_v4.va` | `S1-2a/S5-1/S5-3` 连续时间理想 CMFB |
| `va_hrg_piezo_afe_src_v3.va` | HRG `6.8 kHz` 压电 TDM 驱动-保护-检测源 |
| `va_sar11_backend_v3.va` | 11-bit SAR 行为后端（`S2/S4`） |
| `va_xtor_bus_capture_v2.va` | `S3` 全晶体管零负载总线观测器 |
| `tb_export_netlists_step13.il` | 隔离目录 headless OCEAN 网表导出 |
| `tb_fix_2255_step13_oa.il` | `mypipe2255_v1` OA 基础修复与回注台账 |
| `tb_fix_2217_k2b_res_dlib.il` | `mypipe2217_b1` Stage K2b 修复脚本（备用） |
| `README.md` | 本操作手册 |

---

## 3. 分阶段 / 门禁驱动执行 SOP

### Gate E0 · 同步与静态自检

```bash
SRC=/mnt/data/anqi/mems_ctrl/13_step13_mvg_sch_final_2255_2217_20261218
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step13_signoff
mkdir -p "$DST" && cp -p "$SRC"/* "$DST/"
cd "$DST"
ls -1 | wc -l
sha256sum "$SRC"/* | awk '{print $1}' | paste - <(sha256sum "$DST"/* | awk '{print $1}') | awk '$1!=$2{exit 1}' && echo "SHA256_OK"
bash -n run_step13_signoff.sh && python3 -m py_compile tb_signoff_step13.py tb_post_signoff_step13.py
python3 tb_post_signoff_step13.py --self-test
```

- **退出门禁**：19/19 SHA-256 一致、`bash -n` 与 `py_compile` 通过、`SELF-TEST PASS`（含 R14-2 `24/27.47` 半台阶回归测试）。

### Batch 0 · 干跑生成（零 OA / 零 Spectre）

```bash
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step13_signoff.sh
```

- **退出门禁**：`rc=0`，生成 **22 套 `benches/tb_*.scs`** + **13 套 `benches/probes/tb_probe_*.scs`**；`DAC1_SW_DRV` / `M732P` 计数为 `0`。

### Batch 1 · `PROBE` 并行根因定位（13 套单变量探针）

```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="PROBE" PROBE_JOBS=4 PROBE_MT=4 bash run_step13_signoff.sh
```

探针矩阵（均内嵌零负载 `X_CAP_SH`）：
- `p0_base`（`base`，分离 `SH` 与 `STAGE1`）
- `p1_tg_half`（`M113/M450` `0.5×`：`N100u/P240u`）
- `p2_tg_sym`（`M113/M450` 对称 `N100u/P100u`）
- `p3_m117_2x`（`M117/M119/M137/M120` `2×`）
- `p4_sha_2x`（`iref_sha=24 uA`）
- `p5_st1_2x`（`iref_st1=30 uA`）
- `p6_bs_5p0v`（`5p0v M113/M450 + BOOTSTRAP` + `M114/M472 B=S`）
- `p7_dly_0p70`（`CB12_DLY Cd=5.60u` + `t_dead_12=0.75 ns`）
- `p8_dly_0p25`（`CB12_DLY Cd=2.80u`）
- `p9_tight_tol`（`reltol=1e-4 vabstol=1e-7`）
- `p10_ideal_ref`（**`DIAG_ONLY`**，理想 `VCM/REFH/REFL`，检验 Fig.9 `4.80/14.4 MHz` 谐振）
- `p11_s4_base` / `p12_s4_bs`（`S4-1/S4-2` `X_CAP_PRE` + `reltol=1e-4` 同步验证）

- **退出门禁**：查看 `results/step13_signoff/PROBE_REPORT_step13.md` 与 `probe_winner.env`：
  - 若 `WINNER_PASS=1`（`cal_ENOB ≥ 11.5 b` 且 `SFDR ≥ 78 dB`），直接进 Batch 2（`STEP13_R14_MODE=auto`）。
  - 若两个单变量各自贡献一半增益，直接指定组合档位（如 `tg_half_sha_2x`、`bs_5p0v_sha_2x`、`sha_st1_2x`、`dly_0p70_sha_2x`）。
  - **HALT 规则**：若仅 `p10_ideal_ref` 通过而所有合法探针未过，或 `p0_base..p9_tight_tol` 均 `<11.0 b`，停止并回传 `PROBE_REPORT_step13.md` 与 `probe_report_step13.json`，禁止以 `ideal_ref` 签核。

### Batch 2 · `FAST` 冒烟门禁（10 台架 / 21 门禁）

```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 \
  STEP13_R14_MODE=auto STAGES="FAST" SPECTRE_MT=8 bash run_step13_signoff.sh
```

- **退出门禁**：**21/21 PASS**（10/10 `rc=0 / 0 errors / 0 SOA`）。**未达 21/21 时 HALT**，不进入 Batch 3。

### Batch 3 · 全量 `34/34 MVG-Sch` 签核

```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 \
  STEP13_R14_MODE=auto STAGES="S1 S2 S3 S4 S5" SPECTRE_MT=8 bash run_step13_signoff.sh
```

- **退出门禁**：`results/step13_signoff/SIGNOFF_REPORT_step13.md` 显示 **34/34 PASS**，全量日志 `0 errors / 0 SOA`；随后重跑 `step_status_gen.py` 与 `gen_evidence_index.py` 刷新总览。

### Batch 4 · OA 反向回注（仅在 `34/34 PASS` 后执行）

按 `tb_fix_2255_step13_oa.il` 文件头 `(A)–(F)` 清单在 Virtuoso OA 中把已验证的 `INPUT_SH` / `CLK_BUF_NOV3` / `CMFB` / `BANBA_V8` / `SAR11_V6` 与胜出 `R14` 参数落盘，**切勿**合入已回退的 `R13-1a`；重新 `EXPORT_NL=1` 导出 `deck_2255v1_step13.scs` 并复跑 `FAST` 确认 `OA ≡ 仿真网表`。

---

## 4. 边界声明

- **`mypipe2255_v1`**：`34/34 PASS` 为原理图级 `MVG-Sch`；流片级 `Signoff-TO` 仍需 `Level S6`（版图/DRC/LVS/PEX、16 384 码全码密度 INL/DNL、时钟抖动、PDN/EM-IR/ESD/老化、总功耗门禁）。
- **`mypipe2217_b1`**：本包仅含 `S1-5a/5b` 单元门禁；距 `LTC2217.pdf` 16-bit 顶层仍需独立执行 **Stage K3**（3.3 V SOA + `VCM=1.575 V + ≥2.2 µF` STB）、**Stage K4**（`S_H_AMP` + Stage-1 噪声/SFDR）、**Stage K5**（16-bit 顶层 `S2–S5`）。
