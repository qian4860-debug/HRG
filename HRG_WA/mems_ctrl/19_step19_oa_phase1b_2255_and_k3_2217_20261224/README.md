# Step-19 Dual-Track Server Kit: `mypipe2255_v1` Forensic Blocker Closure + `mypipe2217_b1` Stage K3-0/K3-1 Launch (2026-12-24)

## 1. 目标与背景（承接 2026-12-24 穿透审计发现 `F1`–`F10`）

本交付包面向 Linux 服务器 `/mnt/data/anqi/aq_pipeline/mypipe`，在不修改任何现有 OA 黄金库与 Step-18 证据快照的前提下（默认 `DRY_RUN=1`，零 OA 写入），分双轨完成：

- **Track 1（`mypipe2255_v1` 真实无条件 `MVG-Sch` 封口 + Phase 1B OA 差距清单）**：
  1. **清除 `F1` SOA 盲区**：全部台架强制写入 `checklimitdest=both` + `1830AN18BA_Rev3p10p0_SOA.scs`；后处理 `tb_post_step19_audit.py` 将任何 `SPECTRE-17237` 直接判 **FAIL**（杜绝“断言静音写入 `.sqldb`、日志误报 `SOA=0`”）。
  2. **清除 `F2` `DAC1` 3.685 V 栅氧击穿风险**：`T1-1a`（基线暴露真实 SOA）对比 `T1-1b/1c/1d`（将 `DAC1` 中受 `BOOTSTRAP1` `CK1/CK2` 驱动的 32 颗 `nch_svt_iso_1p8v L=350n W=7.2u` 升级为厚栅氧 `nch_svt_iso_5p0v L=500n W=10.3u`，保持等比 `W/L=20.6` 与 `12.64 b` 线性度、彻底消除 `>2.95 V` 薄栅氧击穿）。
  3. **清除 `F3` 封装可追溯性误差与功耗缺口**：按 `LTC2255.pdf` QFN-32 真实引脚构建 PDN（`VDD2`: 2× pin `1.0 nH`；`VDD1`: 1× `2.0 nH`；`GND1` 底部裸露焊盘: 4× downbond `0.375 nH`），并输出整芯平均功耗（`mW`）。
  4. **清除 `F6`/`F7` 裕量与方法学缺口**：补齐 `AMPLIFIER1` 5-corner PVT（`T1-2`）、5-seed `S5-2` 真硅瞬态噪声统计（`T1-3`）、`IN_SW_SCALE=3.5` vs `3.0` 输入电容 `C_in` 与 `S2-1b` A/B（`T1-1c`/`T1-3c/3d`），以及显式 `variations=mismatch` 本地失配诊断（`T1-4`）。
  5. **输出 `F4` Phase 1B OA `(A)~(G)` 精确差距清单**：`oa_phase1b_closure_checklist.json`（含 OA `115× 5p0v` 位置、`M113/M450 5p0v m=70` 回写缺陷）。
- **Track 2（`mypipe2217_b1` 16-bit Stage K3-0 & K3-1 启动）**：
  1. **清除 `F5` `S1-5a` 0 V 无供电假象**：`K3-0a`（`VDD!=1.80 V` 统一安全域）与 `K3-0b`（`VDD!=3.30 V` 实测 SOA 冲突审计），带全芯片真实偏置与 `checklimitdest=both`。
  2. **量化 `F8`/`F9` 架构与电阻破坏**：生成 `k2c_2217_static_audit.json`（定位 `762/906` 被 `tb_deck_v3` 覆写为 `2u/2u = 1 kΩ` 的电阻、`41` 颗 `4u` 钳位 MIM 电容及 `5,082` 颗挂在 `VDD!` 上的 `1p8v` 器件）。
  3. **启动 `K3-1` 模块级电学仿真**：`K3-1a`（`BANDGAP`+`REGULATOR`）、`K3-1b`（`SH_BIAS`+`SH_CMFB`）、`K3-1c`（`AMP4`+`AMP5` @ 1.8 V 安全域）、`K3-1d`（Stage 1–4 残差运放 `AMP18/AMP13/AMP12/AMP16` @ 1.8 V 安全域）。

## 2. 文件清单

| 文件 | 作用 |
|---|---|
| `tb_2255_step19_hardening.py` | 生成 Track 1 全部 17 个加固台架（`T1-1a..1d`, `T1-2`×5, `T1-3`×5, `T1-3c/3d`, `T1-4`）+ `oa_phase1b_closure_checklist.json` |
| `tb_2217_k3_bench_gen.py` | 生成 Track 2 全部 6 个 `mypipe2217_b1` 台架（`K3-0a/0b`, `K3-1a..1d`）+ `k2c_2217_static_audit.json` |
| `tb_post_step19_audit.py` | 严苛双轨后处理与门禁评估器（零 `SPECTRE-17237` 盲区）→ `STEP19_DUAL_AUDIT_REPORT.md` + `step19_dual_audit.json` |
| `run_step19_dual_track.sh` | 分阶段一键执行入口（默认 `DRY_RUN=1`） |

## 3. 分阶段服务器执行命令（按门禁推进，不以时间划分）

假设已将本目录同步至 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step19_hardening`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step19_hardening

# [Batch 0 · 安全干跑门禁] 生成全部 23 个台架与 2 份静态审计 JSON（零 Spectre，零 OA 改动）
DRY_RUN=1 bash run_step19_dual_track.sh

# [Batch 1 · 决定性快门禁] Track 1 (AMPLIFIER1 5-corner PVT + Cin AC + SOA基线/DAC1-5v QFN32 A/B) + Track 2 (2217 K3-0 & K3-1)
DRY_RUN=0 TRACKS="T1_FAST K3" SPECTRE_MT=8 bash run_step19_dual_track.sh

# [Batch 2 · 全量鲁棒性封口门禁]（Batch 1 确认 DAC1 5p0v 零 SOA 且 AMP1 PVT 过关后执行）
# 跑 5-seed S5-2 Tran-Noise + S2-1b SW=3.0 + S3-1 Power + MC200 显式本地失配诊断
DRY_RUN=0 TRACKS="T1_FULL" SPECTRE_MT=8 bash run_step19_dual_track.sh
```

## 4. 退出门禁（Exit Gates）

1. **全局 SOA 审计门禁**：`with_SPECTRE_17237 == 0`（全部台架必须通过 `checklimitdest=both` 明文验证 SOA）。
2. **Track 1 `mypipe2255_v1` 无条件 `MVG-Sch` 出口**：
   - `T1-1b`（`DAC1` 32× `5p0v` + QFN-32 PDN）与 `T1-1d`（`S3-1`）：`0 errors / Verified 0 SOA / ENOB >= 11.50 b`，并记录整芯平均功耗（`mW`）；
   - `T1-2`（`AMPLIFIER1` 5-corner PVT）：5/5 角 `0 errors / Verified 0 SOA / A0 >= 80 dB / PM >= 55°`；
   - `T1-3`（5-seed `S5-2`）：5/5 种子 `Verified 0 SOA / mean(ENOB) >= 11.50 b / min(ENOB) >= 11.45 b`；
   - `T1-4`（MC200 显式本地失配）：确认 `SHA`/`AMPLIFIER1` 实测 `Vos_rms` 符合工艺 Pelgrom 量级（或定位 PDK `mc_svt018` 缺本地失配参数）。
3. **Track 2 `mypipe2217_b1` Stage K3-0/K3-1 出口**：
   - `K3-0a`（1.8 V）与 `K3-0b`（3.3 V）给出精确的供电电流、功耗与 SOA 差异，完成 **1.8 V 统一域 vs 3.3 V/1.8 V 双域** 架构裁决；
   - `K3-1a..1d` 全部收敛并给出 `BANDGAP`/`REGULATOR`/`SH_BIAS`/`AMP4`/`AMP5`/`AMP18`/`AMP13`/`AMP12`/`AMP16` 的实测基线，进入 **Stage K2c（修复 762 颗 `2u/2u` 电阻与 41 颗 `4u` MIM）→ Stage K3-2**。
