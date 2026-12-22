> Codex 文档归档副本｜原路径：[mems_ctrl/18_step18_mvg_sch_final_34of34_2255_2217_20261222/README.md](<../../../../mems_ctrl/18_step18_mvg_sch_final_34of34_2255_2217_20261222/README.md>)
> 来源提交：`b5651fd9d53a`；源 SHA256：`421b10c4f2645aeb58840b40e3bcab6504c1cf6b24b7ac21944669334953953f`。历史结论须结合版本阅读。

# Step-18 最终 `34/34 MVG-Sch` 原理图签核收口与 Track-0 零告警抛光包（`mypipe2255_v1` / `mypipe2217_b1`，2026-12-22）

本包基于 `aq_pipeline2` 全盘穿透审计（见 `google_md/44_aq_pipeline2最终签核穿透审计_S3_2根因破案与Step18_34of34收口命令_20261222.md` 与 `research/mems_md_audit_20261222_r18/aq_pipeline2_audit_r18.json`）定向构建，用于：
1. **消除 `aq_pipeline2` 唯一剩余门禁 `S3-2`（`11.11 b / SFDR 71.29 dB` → 目标 `≥ 11.55 b / SFDR ≥ 76 dB`）**，在**不放宽 34 项门禁阈值、不放宽 `2.0/2.0/1.5 nH` 封装键合线应力**前提下，以**单一冻结参数集跑完完整 22 台架**，冲刺 **统一快照 `34 / 34 PASS`（`MVG-Sch`）**；
2. **消除 Track-0 `cds.lib` 中 `18× *WARNING* COMBINE attribute library not defined`**（将 `DEFINE` 置于 `ASSIGN ... COMBINE` 之前），并在 `run_step18_signoff.sh` 强制 `PYTHONDONTWRITEBYTECODE=1` 杜绝 `__pycache__/` 回流；
3. **仅在统一 `34 / 34 PASS` 确认后**，提供安全可复现的 **Stage D（`APPLY_OA=1 EXPORT_NL=1`）OA 回写与复核命令**（默认 `DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0`，绝不触碰黄金库 `mypipe2255` / `mypipe2217` / `LTC2255` / `LTC2217`）。

---

## 一、四项核心物理根治改动（`R18-1` ~ `R18-4`）

| 编号 | 针对的实测证据（`aq_pipeline2`） | 精准物理改动（100% 真 PDK 器件 / `0 SOA` / `0` 阈值放宽） |
|---|---|---|
| **`R18-1`** | Step-16 全部 8 组 `s1_3a` 扫描中 `Vds_M661` 恒被钉死在 **`0.093–0.110 V`（深线性区）**，因深 N 阱隔离管 `M188/M192`（源极 `~0.64 V`）与 1:16 复制管 `BIAS2/M454` 及 `M710/M700` 体端全接 `GND1!`，导致 `~140 mV` 体效应抬高 `V_th` 并把 `M661` 压入深线性区（`g_ds` 增大 `~15×`，封装弹跳直接调制尾电流） | 将 `AMPLIFIER1/{M188→M188_S, M192→M192_S, M710→M661_D, M700→M661_D}` 与 `BIAS2/{M454→M454_S, M451→M209_D}` 的隔离 P 阱体端（6 端 `nch_svt_iso_1p8v` 第 4 端）接回本管源极（DNW=`VDD2!`, Psub=`GND1!`, 全 5 角 PVT `0 SOA`），把 **`Vds_M661` 由 `0.098 V` 抬升至 `~0.24–0.28 V`（恰好位于 `V(M708_S)≈0.55 V` 正中，与 `M710/M700` 双深饱和！）**；默认锁定 `IREF_ST1_UA=32`（`A0=103.9 dB, fu=262 MHz, PM=62.9°`）；`S1-3a` 直接打印 `Vds_M661 / Vds_M710` |
| **`R18-2`** | 3 节点耦合 PDN 模型（`X_PKG_A=2.0 nH`, `X_PKG_D=2.0 nH`, `X_PKG_G=1.5 nH` 共地回路 `L_loop=3.5 nH`）证明：Step-16 `R17-2`（`+330 pF @ 2.5 Ω`）已将封装 H3 退化从 `8.1 dB → 6.1 dB`，但 `Zaa_pk=4.14 Ω`、`Zad_pk=3.37 Ω`（数字通过共地 `X_PKG_G` 耦合至模拟）、`Zgnd_pk=2.18 Ω` 仍过大 | 在 `BYPASS` 中升级为真 PDK 回路匹配阻尼 MIM 阵列（默认 **`STEP18_BYP_DMP_N=8, M=360 → 1.32 nF` + `R_M=64 → 1.25 Ω`** 每轨 `VDD2!/VDD1!`）：将 **`Zaa_pk: 4.14 → 1.76 Ω`（−7.4 dB）**、**`Zad_pk: 3.37 → 1.11 Ω`（−9.6 dB）**、**`Zgnd_pk: 2.18 → 0.82 Ω`（−8.5 dB）**；`0 DC`、`0 SOA`，`X_PKG_A/D/G = 2.0/2.0/1.5 nH` **100% 不动**；并支持一键环境变量扩展至 `N=12, R_M=80`（`1.98 nF @ 1.0 Ω`，`Zaa_pk=1.40 Ω`） |
| **`R18-3`** | Step-16 33/34 为 `18u/19u` 混合快照，且 `S3-2` 随 `MDAC_CU` 单调恶化（`17.5u→11.19 b, 18u→11.11 b, 19u→11.01 b`），而 `ISH_C12=100u` 显著降前端 `kT/C` 噪声并提 `S3-1 (11.59→11.71 b)` 与 `S5-2 (11.49→11.52 b)` | 统一冻结帕累托最优单一配置：**`STEP18_ISH_C12_U=100.00000u`（`10.0 pF`）+ `STEP18_MDAC_CU_U=17.50000u`（`C_s=4.90 pF / C_f=1.225 pF`, `|G1|=4.000`）+ `IREF_ST1_UA=32` + `IREF_SHA_UA=18`**，单次跑全 22 台架出唯一一致 `34/34` 快照；`tb_post_signoff_step18.py` 自动附带 `S3` 的 `Stage1_analog H2/H3`、`SAR11_rms` 与 `VDD2!-GND1! / GND1!` 实测弹跳 `mVpp` 遥测 |
| **`R18-4`** | `log_oa_verify_R1` 出现 `18× *WARNING* COMBINE attribute library not defined`（`cds.lib` 中 `ASSIGN` 写在 `DEFINE` 之前），且运行 Step-16 后再生 `2` 处 `__pycache__/` | 新增 `fix_cds_lib_combine_order.sh` 修复 `aq_pipeline/cds.lib` 与 `mypipe/cds.lib` 声明顺序（0 告警）；`run_step18_signoff.sh` 顶部置 `PYTHONDONTWRITEBYTECODE=1`；`.py ≡ .il ≡ .sh` Hard Guard 全链路单一真理源对齐 |

---

## 二、文件清单（20 个自包含文件，全纯 LF UTF-8 无 BOM）

- **Track-0 抛光**：`fix_cds_lib_combine_order.sh`
- **主控与评估**：`run_step18_signoff.sh`、`tb_signoff_step18.py`、`tb_post_signoff_step18.py`
- **OA 回写与网表导出（Stage D，仅 34/34 后启用）**：`tb_fix_2255_step18_oa.il`、`tb_export_netlists_step18.il`、`tb_fix_2217_k2b_res_dlib.il`
- **100% 晶体管级子电路与被动/激励 VA 模型**：`ckt_bandgap_sub1v_180_v9.scs`、`ckt_clk_gen_nonov_180_v4.scs`、`ckt_sar11_full_180_v7.scs`、`va_adc_capture_v3.va`、`va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_hrg_piezo_afe_src_v3.va`、`va_sar11_backend_v3.va`、`va_xtor_bus_capture_v2.va`
- **环境与辅助**：`step18_cdsenv.sh`、`step18_env.sh`、`step18_helpers.scs`、`README.md`

---

## 三、服务器分阶段执行命令（门禁驱动，严格先预览再落盘）

### Command 0：消除 `cds.lib` 18 条 `COMBINE` 告警 + 清 `__pycache__`（约 10 秒）

```bash
SRC=/mnt/data/anqi/mems_ctrl/18_step18_mvg_sch_final_34of34_2255_2217_20261222
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff
mkdir -p "$DST" && cp -p "$SRC"/* "$DST"/
cd "$DST"

# 0a. 语法与离线自检（必须全 PASS）
bash -n fix_cds_lib_combine_order.sh && bash -n run_step18_signoff.sh
python3 tb_post_signoff_step18.py --self-test

# 0b. 修复两份 cds.lib 的 DEFINE-before-ASSIGN 顺序（先 DRY_RUN=1，再 DRY_RUN=0）
DRY_RUN=1 bash fix_cds_lib_combine_order.sh
DRY_RUN=0 bash fix_cds_lib_combine_order.sh

# 0c. 清理旧 __pycache__（Step-18 已内置 PYTHONDONTWRITEBYTECODE=1 不会再生）
find /mnt/data/anqi/aq_pipeline/mypipe -type d -name '__pycache__' -exec rm -rf {} + 2>/dev/null || true
```

### Command 1：Stage A 干跑（零 Spectre，生成全部 22 台架并核验网表）

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step18_signoff.sh
```

### Command 2：`TUNE_R18` 20 秒头房间与增益核验（核验 `Vds_M661 ≥ 0.20 V`、`Vds_M710 ≥ 0.20 V`、`PM ≥ 60°`、`|G1| = 4.000`）

```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="TUNE_R18" SPECTRE_MT=8 bash run_step18_signoff.sh
```

- **门禁**：`S1-1 9/9`、`S1-2a 5/5`、`S1-3a PASS`（观察 `Vds_M661` 是否已从 `0.098 V` 跃升至 `~0.22–0.28 V` 且 `PM ≥ 60°`）、`S1-3b 2/2`（`|G1|=4.000`）。
- 若 `Vds_M661` 仍 `< 0.18 V`，可加 `STEP18_BIAS2_M626_W=6.0u` 复跑 `TUNE_R18`（20 秒）；若 `PM < 60°`，可加 `STEP18_AMP1_M188_M=28` 微调。

### Command 3：`FAST_R18` 5 台架决胜验证（约 4–6 分钟：`S1-3a + S2-1b + S3-1 + S3-2 + S5-2`）

```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="FAST_R18" SPECTRE_MT=8 bash run_step18_signoff.sh
```

- **决胜判据**：**`S3-2 ENOB ≥ 11.50 b` 且 `S3-1 ≥ 11.50 b` 且 `S5-2 ≥ 11.50 b / SFDR ≥ 78 dB` 且 `S2-1b ≥ 11.50 b / SFDR ≥ 78 dB` 且 `S1-3a PASS`（全部 0 err / 0 SOA）**。
- **单变量应急微调矩阵（仅当 `FAST_R18` 某项差 `≤ 0.15 b` 时使用，零代码改动）**：
  1. 若 `S3-2` 在 `11.35–11.49 b` 且 `PDN VDD2-GND1 > 20 mVpp`：加大阻尼 MIM 阵列 `STEP18_BYP_DMP_N=12 STEP18_BYP_R_M=80`（`1.98 nF @ 1.0 Ω`, `Zaa_pk=1.40 Ω`, `Zad_pk=0.83 Ω`）重跑 `ONLY="s3_2_full_xtor_pkg_pwr"`（~1 分钟）；
  2. 若 `S3-2` 仍受 `REFH/REFL` 瞬态尖峰拖累：叠加 `STEP18_DAC1_CREF_M=400` 复测 `s3_2_full_xtor_pkg_pwr`；
  3. 若 `S5-2` 略低于 `11.50 b`（如 `11.48 b`）：试 `STEP18_MDAC_CU_U=18.00000u` 或 `IREF_SHA_UA=20`（须确认 `S1-2a PM ≥ 60°` 与 `S5-1` 5 角全绿）。

### Command 4：Stage C **单一冻结配置** 全量 22 台架统一快照（冲刺 `34 / 34 PASS` → `MVG-Sch`！）

```bash
# 使用 Command 3 锁定并验证通过的同一组参数，一次跑完全部 22 台架（杜绝混合快照！）
rm -f /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/results/step18_signoff/.*_done
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S1 S2 S3 S4 S5" SPECTRE_MT=8 bash run_step18_signoff.sh
cat /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/results/step18_signoff/SIGNOFF_REPORT_step18.md
```

### Command 5：Stage D（**仅在 Command 4 输出 `34 PASS / 0 FAIL` 且 22/22 日志 `0 err / 0 SOA` 之后执行！**）

```bash
# 5a. 先 DRY_RUN=1 预检 OA 回写清单（零写入）
DRY_RUN=1 APPLY_OA=1 EXPORT_NL=0 STAGES="TUNE_R18" bash run_step18_signoff.sh

# 5b. 正式回写 mypipe2255_v1 OA + B19 独立导出 deck_2255v1_step18.scs + 全 S1 复核
DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" SPECTRE_MT=8 bash run_step18_signoff.sh
```

---

## 四、口径边界提醒

- 统一 `34 / 34 PASS` + Stage D 完成标志 **`mypipe2255_v1` 达成 `MVG-Sch`（原理图级最小可交付签核）**，**不等价于流片级 `Signoff-TO / Level S6`**（后续仍需 Phase 1B 拓扑 `(A)~(G)` 正式合入 OA → 版图/DRC/LVS/PEX 后仿 + 全码 14b 直方图 + 抖动/MC300–500/ESD）。
- **`mypipe2217_b1`（16-bit）** 仍处于 `Stage K2b PASS` 起点，待 `2255` 收口后单独开启 `Stage K3-0 → K6`。
