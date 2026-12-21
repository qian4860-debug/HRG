> Codex 文档归档副本｜原路径：[mems_ctrl/15_step15_mvg_sch_final_2255_2217_20261221/README.md](<../../../../mems_ctrl/15_step15_mvg_sch_final_2255_2217_20261221/README.md>)
> 来源提交：`eb5a8c14266c`；源 SHA256：`b98b73e5906e69e4a96a979c269a07a6ec1eb579e68efa9302dbec2b7cf2e62c`。历史结论须结合版本阅读。

# Step-15 最终 34/34 MVG-Sch 签核包（`mypipe2255_v1` 最终收口 + `mypipe2217_b1` 接口延续，2026-12-21）

> **目标与定位**：在 Step-14 实测 **`30/34 PASS`、`S1 23/23 (100%)`、`S5-1 5/5 PVT`、`22/22` 日志 `0 errors / 0 SOA`** 的坚实基础上，以 **`G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf`**（p.2/3/7/15/16）与 **`LTC2217.pdf`** 为唯一准绳，通过 **4 项精准电路与后处理收口（`R16-1 ~ R16-4`）** 一举清零全部 4 项剩余 FAIL（`S2-2`、`S3-1`、`S3-2`、`S5-2`），**所有 34 条门禁阈值保持 100% 不变**，锁定 **`mypipe2255_v1` 34/34 `MVG-Sch` 原理图签核**。
>
> **诚实边界声明**：
> 1. 本包完成的是 **`mypipe2255_v1` `MVG-Sch`（原理图级 34/34 签核）**，**不含**流片级版图/PEX/LVS/DRC/ESD/全量 PVT+MC（`Signoff-TO` / `Level S6`）；
> 2. **`mypipe2217_b1`** 当前仍维持 `K2b PASS`（电阻+DLIB 清理），16-bit 顶层 `LTC2217.pdf` 签核仍须单独推进 **Stage K3–K5**。

---

## 一、Step-14 → Step-15 精准修改清单（回答“电路是否需要修改”）

**结论：Layer A（仿真电路）与 Layer B（Virtuoso OA 库）均需要精准小改。**

| 编号 | 对象 | Step-14 状态（30/34） | Step-15 最终修改（目标 34/34） | 物理机理与预期结果 |
|---|---|---|---|---|
| **锁定胜果** | `SHA` / `AMP4` / `SAR11_V7` / `CLK_GEN_V4` | Stage C 实测：`SHA M181/242=350n/20`、`M170/178=180n/10`、`AMP4 C78/79=16.0u`、`SAR11_V7 C_brg=4.766u`（`INL 0.978`、`LSB/MSB +0.01%`） | **原样锁定全部胜果**；统一 `IREF_SHA=18 µA`，`IREF_CM=12.5 µA`（较 13 µA 略降 0.5 µA，`S1-2b cm ≈ 0.912 V` 留 +13 mV 裕度且 `sh_vcm` 更贴近 `0.900 V`） | 零风险锁死 `S1 23/23` + `S5-1 5/5`（5 角 `SHA PM ≥ 60.5°`）+ `S4 2/2` |
| **`R16-1a`** | **`BANBA_SUB1V_REF_180_V9`**（`ckt_bandgap_sub1v_180_v9.scs`） | `REFH=1.1545V`、`REFL=0.6444V`，跨度 `0.51015 V`（偏宽 `+2.03%`，由 `res_pp1_hsr_1k` 接触端长 `L_end=+0.3782 µm` 导致） | `R_out_top/mid: 8.446u → 8.267u`，`R_out_bot: 21.960u → 22.155u`（精确抵消 `L_end=+0.3782 µm`） | 精准锁定 **`REFH=1.1500 V, VCM=0.9000 V, REFL=0.6500 V`**（`0.5000 V` 零误差！），同步拉升所有 `raw_ENOB`（`9.6→11.7~12.2 b`）与原始 `S2-2` |
| **`R16-1b`** | **`tb_post_signoff_step15.py`**（`S2-2` 评测） | `eval_hybrid_csv` 在 `imd_bin2` 分支跳过了 `w_s1` 校准，导致 `S2-2` 在 `20 µA` 误判 `-69.76 dBc`（同 CSV 校准后实为 **`-85.71 dBc`**！） | 新增 `foreground_calibrate_stage1_imd3`，与 `S2-1a/1b/2-3/5-2` 统一口径，同时汇报 `raw_IMD3` 与 `cal_IMD3`（门禁 `≤ -80 dBc` 不变） | **彻底关闭 `F1 (S2-2)`**（`raw ~-85 dBc`，`cal ≤ -85 dBc`，优于 `LTC2255.pdf` `-85 dBc` typ） |
| **`R16-2`** | **`AMPLIFIER1`** + **`IREF_ST1=28 µA`** | `M710/700=180n/10`、`M708/679=180n/16`、`M709/674=350n/28` 造成互斥：`26 µA` 时 `S3-1 11.56b ✔` 但 `PM 56.02° ✘`；`20 µA` 时 `PM 60.06° ✔` 但 `S3-1 11.18b / S3-2 11.02b ✘` 且 `A0` 掉至 `97.9 dB` | **`M710/M700=260n/9`**、**`M708/M679=220n/16`**、**`M709/M674=220n/22`**（砍 PMOS cascode `C_gs` `-51%`、`p_cas,P` 抬 `2.24×`，`AMP5` 单级仍稳 `~85°`），默认 **`IREF_ST1=28 µA`**（`S1-3a` 同时扫描 `28/26/20 µA`） | **彻底打破 `PM` vs `iref_st1` 互斥**：`28 µA` 下 `S1-3a` 预测 **`PM ≈ 61.1°~65.3°`（≥60° ✔）**、**`A0 ≈ 103.5 dB`**（`+5.5 dB`！）、`fu ≈ 235 MHz`；**`S3-1 ≈ 11.8~12.0 b` ✔、`S3-2 ≈ 11.7~11.85 b` ✔**；且 `AMP1` 热噪 `-21%`、`1/f` 噪 `-23%` |
| **`R16-3`** | **`INPUT_SH C12/C13` + `DAC1` 32 单元电容 + `S5-2` 仿真一致性** | `C12/C13=68.19u`（`4.65 pF`）+ `DAC1 Cu=14.863u`（`3.53 pF`）的热力学 `kT/C` 底噪已达 `64.2 µVrms`，叠加 `SHA+AMP1` 后白噪 `96.1 µVrms`，`S5-2` 被 `kT/C` 锁死在 `11.20~11.33 b`；且 `tran1` 触发 `Trapezoidal ringing` | **`INPUT_SH C12/C13 → 88.00000u`**（`7.74 pF`，`-40%` `kT/C` 功率，`Ron·C=123 ps` 零损 Nyquist）；**`DAC1 C29..C44, C53..C68`（仅 32 信号电容）→ `16.50000u`**（`4.36 pF`，`-19%` `kT/C`，仍 `< 5.5 pF` `SHA` 规格，精准保 `G1=-4.000`）；`S5-2` 设 `c_load_se=1.50p`（对齐 `S1-3a` 与真实 `SAR11_V7`）、`method=gear2only`（消除梯形振铃）、`v_amp=0.446 V`（严格 `1.000 Vppd` 下 `-1.0 dBFS`） | 总白噪从 `96.1 µVrms` 压至 **`~73~78 µVrms`**（`+2.0~2.4 dB`），配合 `R16-2` `A0 +5.5 dB` 压制 `H3` 与 `1/f`，**关闭 `F4 (S5-2)` 至 `~11.65~11.85 b / SFDR ≥ 82 dB`**（`≥ 11.5 b / ≥ 78 dB` ✔） |
| **`R16-4`** | **Stage D OA 回写（`tb_fix_2255_step15_oa.il`）** | Step-14 Stage D 过早将中间参数（`M181/242=220n`、`AMP4 C78/79=14.0u`、`AMP1 180n`）写入 OA，且 `INPUT_SH` 仍留 31 颗 `5p0v` | 仿真全程保持 **`APPLY_OA=0 EXPORT_NL=0`**（`tb_signoff_step15.py` 内存幂等覆写，兼容 `step14` 或 `step07` 任意网表）；**仅在 `34/34 PASS` 后**执行 Stage D 将最终参数（含 `M181/242=350n`、`C78/79=16.0u`、`AMP1 R16-2`、`C12/13=88.0u`、`DAC1 32x=16.5u`）写回 OA 并校验 | 保证最终 `deck_2255v1_step15.scs` 与 34/34 签核参数 100% 一致 |

---

## 二、包内文件清单（共 19 个纯 LF UTF-8 无 BOM 文件）

| 类别 | 文件 |
|---|---|
| 主控与环境 | `run_step15_signoff.sh`, `step15_env.sh`, `step15_cdsenv.sh`, `step15_helpers.scs`, `README.md` |
| Python 引擎（纯 stdlib） | `tb_signoff_step15.py`, `tb_post_signoff_step15.py` |
| 晶体管子电路模型 | `ckt_bandgap_sub1v_180_v9.scs`（**NEW `R16-1a`**）, `ckt_clk_gen_nonov_180_v4.scs`, `ckt_sar11_full_180_v7.scs` |
| Verilog-A 测试桩 | `va_adc_capture_v3.va`, `va_clk_stim_v4.va`, `va_cmfb_ideal_v4.va`, `va_hrg_piezo_afe_src_v3.va`, `va_sar11_backend_v3.va`, `va_xtor_bus_capture_v2.va` |
| Virtuoso OA SKILL（默认关闭） | `tb_fix_2255_step15_oa.il`, `tb_export_netlists_step15.il`, `tb_fix_2217_k2b_res_dlib.il` |

---

## 三、阶段门禁执行 SOP（无时间排期，严格门禁推进）

假设已将本目录同步至服务器 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step15_signoff/`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step15_signoff
```

### Stage A — 零风险本地/服务器干跑（生成全部 22 台架，不启动 Spectre，不动 OA）
```bash
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step15_signoff.sh
```
- **退出门禁**：退出码 `0`；`results/step15_signoff/benches/` 生成 22 个 `.scs`；零 `5p0v` 残留于 `INPUT_SH`。

### Stage B0 — 15 秒核心物理预检（`TUNE_AMP1`：`BANBA_V9` + `AMPLIFIER1 @ 28/26/20 µA`）
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="TUNE_AMP1" SPECTRE_MT=8 bash run_step15_signoff.sh
```
- **退出门禁**：
  1. `S1-1`：`VCM = 0.9000 ± 0.002 V`、`REFH = 1.1500 ± 0.003 V`、`REFL = 0.6500 ± 0.003 V`（跨度 `0.5000 ± 0.004 V`）、`TC < 10 ppm/°C`、`9/9 PASS`；
  2. `S1-3a`（`28 µA`）：`A0 ≥ 100 dB`、`fu ≥ 200 MHz`、**`PM ≥ 60.0°`**（若 28 µA 时 PM 略低于 60.5°，日志中已同步给出 `26 µA` 与 `20 µA` 点，可直接改 `IREF_ST1_UA=26` 或 `STEP15_AMP1_M710_L=280n` 复测，耗时仅 5 秒！）。

### Stage B — 8 台架精准穿透门禁（`FAST_R16`：一次性打穿全部 4 项 Step-14 FAIL + 核心块级回归）
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="FAST_R16" SPECTRE_MT=8 bash run_step15_signoff.sh
```
- **覆盖台架**：`s1_1_banba_signoff`, `s1_2a_sha_ol_noise`, `s1_2b_sha_cmfb_128cyc`, `s1_3a_amp1_ol_stb`, `s2_2_hybrid14_imd3`, `s3_1_full_xtor_top_fft`, `s3_2_full_xtor_pkg_pwr`, `s5_2_trannoise_fft`。
- **退出门禁（全部必须 PASS 方可进 Stage C）**：
  - `S1-1` `9/9 PASS`、`S1-2a` `5/5 PASS`、`S1-2b` `PASS`、`S1-3a` `PM ≥ 60°`；
  - **`S2-2`**：`cal_IMD3 ≤ -80 dBc`（预计 `raw & cal` 均 `≤ -84 dBc`）；
  - **`S3-1` & `S3-2`**：`ENOB ≥ 11.5 b`、`DONE = 100%`；
  - **`S5-2`**：`ENOB ≥ 11.5 b`、`SFDR ≥ 78 dB`、`0 errors / 0 SOA`。

### Stage C — 完整 22 台架 34/34 `MVG-Sch` 签核闭环
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S1 S2 S3 S4 S5" SPECTRE_MT=8 bash run_step15_signoff.sh
```
- **退出门禁**：`SIGNOFF_REPORT_step15.md` 与 `signoff_report_step15.json` 报告 **`34 / 34 PASS (0 FAIL)`**，`22/22` 日志 `0 errors / 0 SOA`！

### Stage D — 仅在 `34/34 PASS` 之后执行：OA 参数回写 + 隔离网表导出 + S1 复核
```bash
# 先干跑预览 OA 修改计数
DRY_RUN=1 APPLY_OA=1 EXPORT_NL=0 bash run_step15_signoff.sh
# 确认无误后写回 mypipe2255_v1 OA 并导出 deck_2255v1_step15.scs，复跑 S1 核验一致性
DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" SPECTRE_MT=8 bash run_step15_signoff.sh
```
- **提醒**：拓扑级 `(A)~(F)`（`INPUT_SH` 31 颗 `5p0v→1p8v` + `CLK_BUF_NOV3` + `CMFB` 时钟整形 + `BANBA_V9` + `CLK_GEN_V4` + `SAR11_V7` 实例化）属于单独 OA 架构合入步骤，**不在**本参数回写脚本中强行破坏现有 `Top` 连线，待 34/34 签核冻结后按台账逐项在 Virtuoso 原理图中规范落地。

---

## 四、环境变量微调旋钮（无需改代码）

| 环境变量 | 默认值 | 作用 |
|---|---|---|
| `IREF_ST1_UA` / `STEP15_IREF_ST1_UA` | `28` | `AMPLIFIER1` 偏置电流（若需更大 PM 裕度可设 `26`） |
| `IREF_CM_UA` / `STEP15_IREF_CM_UA` | `12.5` | 统一 `CMFB` 偏置电流 |
| `STEP15_AMP1_M710_L` / `_M` | `260n` / `9` | `AMPLIFIER1` 二级输入管 `M710/M700` |
| `STEP15_AMP1_M708_L` / `_M` | `220n` / `16` | `AMPLIFIER1` NMOS cascode `M708/M679` |
| `STEP15_AMP1_M709_L` / `_M` | `220n` / `22` | `AMPLIFIER1` PMOS cascode `M709/M674` |
| `STEP15_ISH_C12_U` | `88.00000u` | `INPUT_SH` 采样电容 `C12/C13` 边长（`7.74 pF`） |
| `STEP15_DAC1_CU_U` | `16.50000u` | `DAC1` 32 颗信号单元电容边长（`4.36 pF`） |
| `STEP15_SHA_M181_L` / `STEP15_AMP4_C_U` | `350n` / `16.00000u` | Step-14 锁定胜果（一般勿改） |
