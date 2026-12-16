> Codex 文档归档副本｜原路径：[mems_ctrl/05_step05_mvg_sch_closure_2255_2217_20261213/README.md](<../../../../mems_ctrl/05_step05_mvg_sch_closure_2255_2217_20261213/README.md>)
> 来源提交：`0de5780b17af`；源 SHA256：`eea1f29898d216930fada34b1f0483a0449d00a63a3873f495f4762ca4fe6e89`。历史结论须结合版本阅读。

# Step-05 · MVG-Sch 原理图签核全收口包（`mypipe2255_v1` & `mypipe2217_b1`，2026-12-13）

> **关联评审与推导报告**：[`google_md/24`](<../../../../google_md/24_MEMS_md_Step04签核仿真Round6穿透评审_七大根因破案与Step05收口方案_20261211.md>)（Round-6 七大根因破案）与 [`google_md/25`](<../../../../google_md/25_Step05_MVG_Sch收口包与全晶体管定标操作手册_2255_2217_20261214.md>)（Step-05 完整设计与逐管定标手册）。  
> **红线声明**：所有脚本强制保护黄金原库 `mypipe2255` / `LTC2255` / `mypipe2217` / `LTC2217`（严格只读，拒绝任何写操作）；`DRY_RUN=1` 默认开启；内嵌全部服务器实测经验 `B1–B17` 与七大根因闭环修复 `RC-1..RC-7`。

---

## 1. 本包修复总览（关闭 Step-04 全部 20/20 FAIL）

| 根因编号 | 对应 Step-04 失效项 | Step-05 工程根治实现 | 目标签核门禁 |
|---|---|---|---|
| **RC-1** | `S1-3b`, `S2-1a/1b/2/3`, `S3-1/2`, `S5-2`（9 项） | `va_clk_stim_v4.va` + `ckt_clk_gen_nonov_180_v2.scs` 改为**非对称 `CLK2`**（`CLK2↓ = CLK1↑ + 0.60 ns`，`CLK2↑ = CLK1↓ + 0.30 ns`，`CLK↓→CLK1↑ = 0.50 ns`），彻底根治 `M35/M46` 自调零擦除；所有顶层 `va_sar11_backend_v3` 恢复 **`vfs_diff=1.0, s1_pol=+1.0`** | `S1-3b` 16 码全齐无回跳、`S2` `ENOB ≥ 12.0 b` / `IMD3 ≤ -80 dBc` / `INL < 2 LSB`、`S5-2 ≥ 11.8 b` |
| **RC-2** | `S1-4`, `S3-1`, `S3-2`, `S5-1` SAR（3 项） | `ckt_sar11_full_180_v2.scs` 修复 **3 处数字硅片 bug**（`SL2_DFF_R` 复位反相、`SL2_DFF_S` 3 级反相+`CLK=1` 释放毛刺、`X_tdone` 替换 `AND(T0, SHIFT_CLK)` 抢跑）+ 经典 **Abo–Gray 5 V 自举开关** `SAR11_BOOT_SW_5V_180_V2`（`M_ng_lo` 源极接 `GND1!` 消阈值饿死）；`va_xtor_bus_capture_v2.va` 双沿对齐采集 | `S1-4` `DONE=100%`、17 点单调 `INL < 4 LSB11`；`S3-1/S3-2` 全晶体管 `ENOB ≥ 11.5 b` |
| **RC-3** | `S4-1`, `S4-2`（2 项） | `tb_s4_1_hrg_tdm_fullchain.scs` 将 `X_CAP` 改接 **`CLK`** 且启用 `va_adc_capture_v3.va` (`pair_rise_fall=1` 同步捕获 `CLK↑` 的 `AIN` 与 `CLK↓` 的 `SH_VOP-SH_VON`，消 0.112° 保持群延时)，检测窗扩至 **256 周期**（57.6° 载波弧）并双路考核 `SH` 与 `ADC14` I/Q | `S4-1` 首点残差 `< 1.0 mV`、`S4-2` 6.8 kHz I/Q 相位误差 `< 0.05°` |
| **RC-4/5** | `S1-2a` PM/RTI/STB、`S5-1` PVT PM（4 项） | `tb_fix_2255_step05_oa.il` 将 `SHA/M170,M178` 调至 **`L=350n, m=12`**（保持 `W/L` 不变、`AMP4 PM ~ 82°`，折叠节点电容降 2.14×）、`M171/M420` 调至 `m=32`，`IREF_SHA=12 µA`，`cl_se=5.5 pF`（对齐真实 `INPUT_SH` 负载），`va_cmfb_ideal_v4` (`a_cm=2, f_pole=5 MHz`)；`tb_post_signoff_step05.py` `parse_margin_stb()` 严格切片 `VALUE` 段 + 日志交叉校验 | `SHA PM ≥ 60°`（5 角 PVT `≥ 48°`）、`AMP3 ≥ 50° / AMP4 ≥ 60°`、`RTI < 40 µVrms` |
| **RC-6** | `S1-3a` `AMPLIFIER1`（1 项） | `tb_s1_3a_amp1_ol_stb.scs` 通过 `IP_CM_A1` 向 `X_AMP1.U2_VCMFB` 施加阻尼连续时间 `va_cmfb_ideal_v4`（`CLK=0` 时 `VCMFB1/I381` 断开，零直流冲突） | `AMPLIFIER1 A0 ≥ 80 dB, fu ≥ 100 MHz, PM ≥ 60°` |
| **RC-7** | `S1-1` Banba TC & PSRR（4 项） | `ckt_bandgap_sub1v_180_v3.scs` 统一所有电阻 `segW = 1.000u`、`R_ptat = 5.00u`（降 BJT 电流密度至 ~11 µA）、全核心与三缓冲器增加**高摆幅自偏置 PMOS Cascode**（`SS 1.62 V` 仍留 `> 175 mV` 裕量，PSRR 提升 > 25 dB）；`run_step05_closure.sh` 内置 **2-pass 自动零温漂提取与回填**（`banba_trim_opt.env`） | `TC < 35 ppm/°C`、`PSRR @ 6.8 kHz < -55 dB`、`I < 1.0 mA`、`EN=0 < 5 µA` |
| **2217 K2b** | `deck_2217_b1` 77 颗大电阻 + 4 个 10u DLIB | `tb_fix_2217_k2b_res_dlib.il` 只读查询 `LTC2217` 原库幂等重定标非 `AMP4` 三类电阻 + 修正 4 个 DLIB 单元 (`nch 2u / pch 4u / L=180n`) + `CHECK_ALL=1` | `2217_b1` 0 error / 0 SOA、无残留超大电阻与未缩容 DLIB |

---

## 2. 交付文件清单（19 文件全自包含）

| 类别 | 文件名 | 核心作用 |
|---|---|---|
| 环境固化 | `step05_cdsenv.sh`、`step05_env.sh` | 固化 IC618 + SPECTRE211 + SLES12 路径并自动自愈 `/tmp/cdsenv.sh` 与 `/tmp/step03_env.sh`（B3/B5/E0） |
| 器件封装 | `step05_helpers.scs` | `res_pp1_hsr_1k_pcell_0` 封装与 `PKG_RAIL_180` 2 nH 键合线模型（B6） |
| 晶体管电路 | `ckt_bandgap_sub1v_180_v3.scs` | 统一线宽 + 高摆幅 PMOS Cascode Banba v3 基准与 3 路缓冲器（RC-7） |
| 晶体管电路 | `ckt_clk_gen_nonov_180_v2.scs` | 100% 晶体管级非对称 `CLK2` 时钟发生器（RC-1） |
| 晶体管电路 | `ckt_sar11_full_180_v2.scs` | 修复 3 处数字 bug + Abo–Gray 5 V 自举开关的全晶体管 11-bit 异步 SAR（RC-2） |
| Verilog-A | `va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_sar11_backend_v3.va`、`va_xtor_bus_capture_v2.va`、`va_adc_capture_v3.va`、`va_hrg_piezo_afe_src_v2.va` | 覆盖非对称 `CLK2`、无振荡 RC CMFB、双沿对齐总线观测器、配对 S/H 捕获与 HRG 6.8 kHz TDM 源 |
| OA SKILL | `tb_fix_2255_step05_oa.il`、`tb_fix_2217_k2b_res_dlib.il`、`tb_export_netlists_step05.il` | `2255_v1` SHA 精调、`2217_b1` K2b 清理、全库 `CHECK_ALL=1`（B13）与隔离网表导出（B14） |
| 仿真与验收 | `tb_signoff_step05.py`、`tb_post_signoff_step05.py`、`run_step05_closure.sh`、`README.md` | 22 组 S1–S5 幂等台架生成、纯 Python 签核评估（含零温漂提取）、分批总控脚本 |

---

## 3. 服务器分批执行命令（严守门禁顺序）

先将本目录同步到 Linux 服务器，例如：
```bash
export STEP05_DIR=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step05_closure
mkdir -p "${STEP05_DIR}"
# (通过 scp / rsync 同步 05_step05_mvg_sch_closure_2255_2217_20261213/ 内全部 19 个文件至 ${STEP05_DIR})
chmod +x "${STEP05_DIR}"/*.sh
```

### Batch 0 · 本地/服务器安全干跑（零 Virtuoso 修改、零 Spectre 仿真，耗时 < 5 s）
```bash
cd "${STEP05_DIR}"
DRY_RUN=1 bash run_step05_closure.sh
```
- **检查项**：确认 `benches/` 下生成全部 **22** 个 `tb_s*.scs` 文件且无报错。

### Batch A · OA 精调 + 全库 `CHECK_ALL` + 新鲜网表导出 + S1 全单元签核（含 Banba 自动 2-pass 零温漂校准，耗时 ~4 min）
```bash
cd "${STEP05_DIR}"
DRY_RUN=0 APPLY_OA=1 APPLY_2217_K2B=1 EXPORT_NL=1 STAGES="S1" \
  nohup bash run_step05_closure.sh > /tmp/step05_batchA.log 2>&1 &
tail -f /tmp/step05_batchA.log
```
- **退出门禁（全部满足方可进 Batch B）**：
  1. `SIGNOFF_REPORT_step05.md` 中 `S1-1` 至 `S1-5b` **全部 PASS**（0 errors / 0 SOA）；
  2. `banba_trim_opt.env` 已生成，`TC < 35 ppm/°C`、`PSRR < -55 dB`、`I < 1.0 mA`；
  3. `S1-2a` `SHA PM ≥ 60°`、`AMP3 ≥ 50°`、`AMP4 ≥ 60°`、`RTI < 40 µVrms`；
  4. `S1-3a` `AMPLIFIER1 A0 ≥ 80 dB / PM ≥ 60°`；`S1-3b` `code4` 严格遍历 `0..15`（15–18 次跳变）；
  5. `S1-4` `SAR11_FULL_V2` `DONE=100%`、17 点 0 回跳、`INL < 4 LSB11`。

### Batch B · 顶层全链路动态/静态 + 零 VA 全晶体管 + HRG 6.8 kHz TDM 闭环（`S2 + S3 + S4`，耗时 ~20 min）
```bash
cd "${STEP05_DIR}"
DRY_RUN=0 STAGES="S2 S3 S4" \
  nohup bash run_step05_closure.sh > /tmp/step05_batchB.log 2>&1 &
tail -f /tmp/step05_batchB.log
```
- **退出门禁（达成 **MVG-Sch** 核心里程碑）**：
  1. `S2-1a` `ENOB ≥ 12.0 b, SFDR ≥ 82 dB`；`S2-1b` `ENOB ≥ 11.5 b`；`S2-2` `IMD3 ≤ -80 dBc`；`S2-3` `0` 非单调、`INL < 2.0 LSB14`；
  2. `S3-1` & `S3-2`（零行为级 VA 全晶体管 + 2 nH 封装）`ENOB ≥ 11.5 b`、`DONE=100%`、0 SOA；
  3. `S4-1` 首点残差 `< 1.0 mV`、`S4-2` 6.8 kHz I/Q 相位误差 `< 0.05°`。

### Batch C · 全硅鲁棒性签核（`S5`：5 角 PVT + 真实瞬态噪声 + 200 次蒙特卡洛，耗时 ~12 min）
```bash
cd "${STEP05_DIR}"
DRY_RUN=0 STAGES="S5" \
  nohup bash run_step05_closure.sh > /tmp/step05_batchC.log 2>&1 &
tail -f /tmp/step05_batchC.log
```
- **最终签核退出门禁**：
  - `S5-1` 5 角 PVT 全部 `0 err / 0 SOA`、`VCM ∈ 0.900 ± 0.040 V`、`SHA PM ≥ 48°`、`SAR DONE=100%`；
  - `S5-2` 真实瞬态噪声 `ENOB ≥ 11.8 b, SFDR ≥ 78 dB`；
  - `S5-3` 200 次 MC `VCM 3σ < 3.0%`、良率 `≥ 95%`。

---

## 4. 回传评审清单

执行完毕后，将服务器 `${TB2255_DIR}/results/step05_closure/` 中的以下文件同步回 `G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step05_closure\`：
- `SIGNOFF_REPORT_step05.md`、`signoff_report_step05.json`、`bench_rc.txt`、`banba_trim_opt.env`
- `deck_2255v1_step05.scs`、`deck_2217_b1_step05.scs` 及两份 `audit_step05_*.json`、`res_k2b_2217_b1.csv`
- `log_s*.txt` 与 `benches/*.csv`
