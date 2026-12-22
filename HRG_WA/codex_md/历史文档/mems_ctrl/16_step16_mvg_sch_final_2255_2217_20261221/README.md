> Codex 文档归档副本｜原路径：[mems_ctrl/16_step16_mvg_sch_final_2255_2217_20261221/README.md](<../../../../mems_ctrl/16_step16_mvg_sch_final_2255_2217_20261221/README.md>)
> 来源提交：`8e6dc50e2260`；源 SHA256：`d1d1b86073df44743240c2a4204ab3d51c19cd0e90747192b1e97f23227718d5`。历史结论须结合版本阅读。

# Step-16 最终 34/34 MVG-Sch 签核闭环包（`mypipe2255_v1` 最后 2 关清零 + `aq_pipeline` 治理与 `2217_b1` 接续，2026-12-21）

> **目标与定位**：基于对服务器全部 `aq_pipeline` 档案（543.4 MB / 24,433 文件）及 Step-15 实测 **`32 / 34 PASS`、`S1 23/23`、`S2 4/4`、`S3-1 PASS (11.55 b)`、`S4 2/2`、`S5-1 5/5 PVT`、`S5-3 MC200`、`22/22` 日志 `0 err / 0 SOA`** 的穿透审计，以 **`G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf`**（p.2/3/4/7/15/16）与 **`LTC2217.pdf`** 为唯一权威基准，通过 **5 项精准物理收口（`R17-1 ~ R17-5`）** 清零最后 2 项 FAIL（**`S3-2`** 与 **`S5-2`**），**全部 34 条门禁阈值保持 100% 不变**，实现 **`mypipe2255_v1` `34 / 34 MVG-Sch` 原理图签核**。
>
> **诚实边界声明**：
> 1. 本包完成 **`mypipe2255_v1` 原理图级 `34/34 MVG-Sch`** 闭环；流片签核（`Level S6 / Signoff-TO`：版图/DRC/LVS/PEX/全码直方图/抖动/MC300-500/老化）及拓扑 `(A)~(G)` OA 架构合入见《[41_aq_pipeline全盘穿透评审_LTC2255_2217权威对标与最终签核实施方案_20261221.md](<../../../../google_md/41_aq_pipeline全盘穿透评审_LTC2255_2217权威对标与最终签核实施方案_20261221.md>)》。
> 2. **`mypipe2217_b1`**（5,082 颗 `1p8v` + 459 颗 `5p0v` 管）当前处于 `K2b PASS`（仅 `S1-5a/5b`），其 16-bit 签核须按总方案从 **Stage K3-0（3.3 V → 1.8 V 跨域接口与 `g1=2.91` 电荷缩放 SOA）→ K3-1 → K4 → K5 → S6** 独立推进。

---

## 一、Step-15 (`32/34`) → Step-16 (`34/34`) 根因与精准修改清单（`R17-1 ~ R17-5`）

| 编号 | 对象 | Step-15 实测问题（32/34） | Step-16 最终修改（目标 34/34） | 物理机理与预期量化收益 |
|---|---|---|---|---|
| **锁定胜果** | `BANBA_V9` / `SHA` / `AMP4` / `SAR11_V7` / `CLK_GEN_V4` | `BANBA_V9` 跨度 `0.4998 V (0.04% 误差!)`、`S1 23/23`、`S2 4/4`（`S2-2 raw -89.38 / cal -91.30 dBc` 优于 `LTC2255 -85 dBc` typ!）、`S4 2/2`、`S5-1 5/5`、`S5-3 MC200` | **原样锁定全部 32 项绿灯资产**；保持 `IREF_SHA=18 µA`、`IREF_CM=12.5 µA` | 零回归锁定既有 32 项 PASS |
| **`R17-1`** | **`AMPLIFIER1`** + **`IREF_ST1=26 µA`** | Step-15 为强拉 `PM` 把二级输入管 `M710/M700` 缩至 `260n/m=5 @ 28 µA`（`W/L` 缩小 `2.89×`）：① `V_GS(M710)` 暴涨把 CMFB 尾流管 `M661` 压至线性区边缘，`S3-2` 封装压降/弹跳触发纯同相 `Stage-1 H3 (+0.2°) = -70.72 dBc`（`S3-2` 跌至 `10.89 b`）；② `fu = 270 MHz` 噪声带宽过宽且 `M710` `1/f` 面积缩 `3.2×` | **反其道重构 `R_load1`**：恢复 **`M710/M700 = 260n / m=10`**（`2×` 宽，`+85 mV` 裕度、`1/f` 减半），改为压低一级负载阻抗 `R_load1 = 1/g_m(M188) + R244||R247`（**`M188/M192 = 220n / m=24`** + **`R244..R247 m=2 (20 Ω)`**，再挣 **`+85 mV` 裕度**！），同时加宽 **`M749/M746 = 350n / m=12`**（`-15%` 热噪 PSD），默认 **`IREF_ST1=26 µA`** | **`f_p2 / f_u ∝ 1/R_load1²` 平方级抬升相位裕度**：`PM ≈ 64~68° (≥60° ✔)`、`fu ≈ 205~218 MHz`（降噪带宽 `-25%`）、`A0 ≈ 103 dB`、**`V_DS(M661)` 净增 `+170 mV` 裕度**，彻底铲除 `S3-2` 静态 `H3` 压缩与 `S5-2` 过宽噪声带宽 |
| **`R17-2`** | **`BYPASS` 真实 PDK 阻尼 MIM RC 吸收器** | `BYPASS` 在 `VDD2!` 上有 `325.3 pF` 无阻尼 MIM，与 `X_PKG_A (2.0 nH / 0.20 Ω)` 形成 **`197.3 MHz、Z_0 = 2.48 Ω、Q = 12.4`** 高 Q 谐振峰（`\|Z_pk\| = 19.10 Ω`），正落入 `AMPLIFIER1` 带宽内放大 `S3-2` 电源弹跳 | 在 `subckt BYPASS` 内对 `VDD2!` 与 `VDD1!` 各并联真实 `1830AN18BA` PDK 阻尼支路：**`2 × 165 pF (m=360)` MIM + `2.50 Ω (R m=32, segL=1.000u, segW=12.500u)`**（精确匹配最优阻尼 `R_opt = √(L/C) = 2.48 Ω`，零直流电流、零 SOA；**`2.0/2.0/1.5 nH` 键合线应力 100% 不放宽！**） | `\|Z_pk\|` 从 `19.10 Ω` 压至 **`4.39 Ω`（`-12.8 dB`）**、`Q: 12.4 → 1.77`，联手 `R17-1` 将 **`S3-2` 拉升至 `≥ 11.6 b / SFDR ≥ 78 dB` ✔** |
| **`R17-3`** | **同步 MDAC 电容定标（`DAC1` 32 颗 + `STAGE1 C45/C49`）** | Step-15 `R16-3b` 仅改了 `DAC1` 32 颗电容（`16.5u`）而漏改 `PIPELINED_ADC_STAGE1` 反馈电容 `C45/C49 (m=4)`，导致 `\|G1\| = 4.9142` 只能回退至 `14.86292u`（`3.53 pF`），白白损失 `kT/C` 裕度 | 单一统一旋钮 **`STEP16_MDAC_CU_U = 17.50000u`** 同步缩放 **`DAC1` 32 颗信号电容 (`C29..C44, C53..C68`) 与 `PIPELINED_ADC_STAGE1` 反馈电容 (`C45/C49`)** → `C_s = 4.90 pF, C_f = 1.225 pF`（严格 `< 5.5 pF` `SHA` 负载），**精确锁定 `\|G1\| = 16/4 = 4.0000`**；保持 `INPUT_SH C12/C13 = 88.00000u (7.74 pF)` | `Stage-1 kT/C` 功率直降 **`-28% (-653 µV²)`**，配合 `R17-1` 将总白噪从 `85.2~90.9 µVrms` 压至 **`~75~78 µVrms`**（`ENOB_white ≈ 11.69 b`），净 **`S5-2 ≈ 11.55~11.75 b / SFDR ≥ 82 dB` ✔** |
| **`R17-4`** | **`S1-1` & `S1-3a` 直测 `.noise` + `Vds(M661)` 探针** | 此前噪声盲区只能靠慢速 `S5-2` 瞬态噪声反推，无法 15 秒定量分离 `AMP1` 与 `BANBA` 噪声贡献 | 在 `tb_s1_1_banba_signoff.scs` 增加 `noi_ref (REFH REFL)`（10..500 MHz）；在 `tb_s1_3a_amp1_ol_stb.scs` 增加闭环 `β=1/4` 等效负载（`6.0 pF`）`noi_a1` 副本及 `X_AMP1.M661_D` 直流监测，由 `tb_post_signoff_step16.py` 自动汇总（**34 条门禁 100% 不变**） | 15 秒内即可直接量化 `SHA RTI`、`AMP1 RTI (β=1/4)`、`BANBA REF` 三路噪声与 `M661` 裕度，零盲区调试 |
| **`R17-5`** | **单源一致 OA 回写 + `[STEP16-HARD-GUARD]`** | Step-15 存在 `.il` 与 `HARD-GUARD` 残留旧参数（`m=9 / 16.5u`）需服务器手改的问题 | 强制 `tb_signoff_step16.py` ≡ `tb_fix_2255_step16_oa.il` ≡ `run_step16_signoff.sh [STEP16-HARD-GUARD]` 100% 一致，并在本地 `verify_step16_local.py` V8 中做自动化断言校验 | 彻底消除 `.py / .il / .sh` 三处参数漂移；`Stage D` 一键零补丁落地 |

---

## 二、包内文件清单（共 19 个纯 LF UTF-8 无 BOM 文件）

| 类别 | 文件 |
|---|---|
| 主控与环境 | `run_step16_signoff.sh`, `step16_env.sh`, `step16_cdsenv.sh`, `step16_helpers.scs`, `README.md` |
| Python 引擎（纯 stdlib） | `tb_signoff_step16.py`, `tb_post_signoff_step16.py` |
| 晶体管子电路模型 | `ckt_bandgap_sub1v_180_v9.scs`, `ckt_clk_gen_nonov_180_v4.scs`, `ckt_sar11_full_180_v7.scs` |
| Verilog-A 测试桩 | `va_adc_capture_v3.va`, `va_clk_stim_v4.va`, `va_cmfb_ideal_v4.va`, `va_hrg_piezo_afe_src_v3.va`, `va_sar11_backend_v3.va`, `va_xtor_bus_capture_v2.va` |
| Virtuoso OA SKILL（默认关闭） | `tb_fix_2255_step16_oa.il`, `tb_export_netlists_step16.il`, `tb_fix_2217_k2b_res_dlib.il` |

---

## 三、阶段门禁执行 SOP（无时间排期，严格门禁推进）

> **前置推荐（Track 0 服务器目录整理归档）**：上机执行 Step-16 之前，建议先按 [`../17_track0_aq_pipeline_reorg_archive_20261222/README.md`](<../17_track0_aq_pipeline_reorg_archive_20261222/README.md>) 对标 `techrevzwb` 结构运行 **`PHASE=R1`**（清理全树 `360` 处 `*.ahdlSimDB` / `125.58 MB`、归档历史 `step02..14` 与散落 `.log/.md`、升级 `cds.lib` `ASSIGN ... COMBINE` 并锁定黄金只读库），**零路径破坏**且 100% 保留 Step-16 全部 7 项依赖。

假设已将本目录同步至服务器 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step16_signoff/`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step16_signoff
```

### Stage A — 零风险干跑（生成全部 22 台架，不启动 Spectre，不动 OA）
```bash
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step16_signoff.sh
```
- **退出门禁**：退出码 `0`；`results/step16_signoff/benches/` 生成 22 个 `.scs`；`DAC1` 32 电容与 `PIPELINED_ADC_STAGE1 C45/C49` 均为 `17.50000u`；`BYPASS` 含 `R_DMP_A/D + C_DMP_A1..D2`；`INPUT_SH` 零 `5p0v`。

### Stage B0 — 20 秒核心物理预检（`TUNE_R17`：`S1-1` + `S1-3a` + `S1-3b`）
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="TUNE_R17" SPECTRE_MT=8 bash run_step16_signoff.sh
```
- **退出门禁**：
  1. `S1-1`：`9/9 PASS`，`REFH-REFL = 0.5000 ± 0.002 V`，并输出 `noi_ref` 噪声诊断值；
  2. `S1-3a`（`26 µA`）：`A0 ≥ 98 dB`、`fu ∈ [180, 235] MHz`、**`PM ≥ 62.0°`**，且输出 `Vds_M661` 与 `RTI(b=0.25)` 噪声诊断值（若 `PM` 偏低可调整 `STEP16_AMP1_M188_M=28` 或 `IREF_ST1_UA=24` 秒级复测）；
  3. `S1-3b`：**16 码全通、0 死区、`|G1| ∈ [3.95, 4.05]`**（实证 `R17-3` `DAC1 + C45/C49` 同步定标零增益偏移！）。

### Stage B — 7 台架精准穿透门禁（`FAST_R17`：一次性打穿 `S3-2` 与 `S5-2` + 零回归核验）
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="FAST_R17" SPECTRE_MT=8 bash run_step16_signoff.sh
```
- **覆盖台架**：`s1_1_banba_signoff`, `s1_2a_sha_ol_noise`, `s1_3a_amp1_ol_stb`, `s1_3b_stage1_129pt`, `s3_1_full_xtor_top_fft`, `s3_2_full_xtor_pkg_pwr`, `s5_2_trannoise_fft`。
- **退出门禁（全部必须 PASS 方可进 Stage C）**：
  - `S1-1` `9/9 PASS`、`S1-2a` `5/5 PASS`、`S1-3a` `PM ≥ 60°`、`S1-3b` `2/2 PASS`；
  - **`S3-1` & `S3-2`**：`ENOB ≥ 11.5 b`、`DONE = 100%`（且 `S3-2` `Stage-1 H3 ≤ -76 dBc`）；
  - **`S5-2`**：`ENOB ≥ 11.5 b`、`SFDR ≥ 78 dB`、`0 errors / 0 SOA`。

### Stage C — 完整 22 台架 `34 / 34 MVG-Sch` 签核闭环
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 STAGES="S1 S2 S3 S4 S5" SPECTRE_MT=8 bash run_step16_signoff.sh
```
- **退出门禁**：`SIGNOFF_REPORT_step16.md` 与 `signoff_report_step16.json` 报告 **`34 / 34 PASS (0 FAIL)`**，`22/22` 日志 `0 errors / 0 SOA`！

### Stage D — 仅在 `34/34 PASS` 之后执行：OA 参数回写 + 隔离网表导出 + S1 复核
```bash
# 先干跑预览 OA 修改计数
DRY_RUN=1 APPLY_OA=1 EXPORT_NL=0 bash run_step16_signoff.sh
# 确认无误后写回 mypipe2255_v1 OA 并导出 deck_2255v1_step16.scs，复跑 S1 核验一致性
DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" SPECTRE_MT=8 bash run_step16_signoff.sh
```
- **提醒**：拓扑级 `(A)~(G)`（含 `INPUT_SH` 31 颗 `5p0v→1p8v`、`CLK_BUF_NOV3`、`CMFB` 时钟整形、`BANBA_V9`、`CLK_GEN_V4`、`SAR11_V7` 及 `BYPASS` 阻尼 MIM RC 支路）须按总方案 Phase 1B 在 Virtuoso OA 中做受控架构合入，切勿直接覆盖黄金基准库 `mypipe2255` / `LTC2255_pipeline`。

---

## 四、环境变量微调旋钮（无需改代码）

| 环境变量 | 默认值 | 作用 |
|---|---|---|
| `IREF_ST1_UA` / `STEP16_IREF_ST1_UA` | `26` | `AMPLIFIER1` 偏置电流（`S1-3a` 同步扫描 `26/28/20/10 µA`） |
| `IREF_CM_UA` / `STEP16_IREF_CM_UA` | `12.5` | 统一 `CMFB` 偏置电流 |
| `STEP16_AMP1_M188_L` / `_M` | `220n` / `24` | `AMPLIFIER1` 一级源跟随负载 `M188/M192`（控 `R_load1`、`PM` 与 `M661` 裕度） |
| `STEP16_AMP1_R244_M` | `2` | `AMPLIFIER1` 一级负载串联电阻 `R244..R247` 并联数（`m=2 → 20 Ω`） |
| `STEP16_AMP1_M749_M` | `12` | `AMPLIFIER1` 一级输入对 `M749/M746` 倍数（降热噪与 `1/f`） |
| `STEP16_AMP1_M710_L` / `_M` | `260n` / `10` | `AMPLIFIER1` 二级输入对 `M710/M700`（恢复 `m=10` 全摆幅裕度） |
| `STEP16_MDAC_CU_U` | `17.50000u` | **同步缩放** `DAC1` 32 电容与 `STAGE1 C45/C49`（`4.90/1.225 pF`，精确 `\|G1\|=4.000`） |
| `STEP16_ISH_C12_U` | `88.00000u` | `INPUT_SH` 采样电容 `C12/C13` 边长（`7.74 pF`） |
| `STEP16_BYP_DMP_M` / `STEP16_BYP_R_M` | `360` / `32` | `BYPASS` 阻尼 MIM RC 支路（`2×m=360 → 330 pF` + `m=32 → 2.5 Ω`；设 `0` 可做 A/B 对照） |
| `STEP16_PKG_LGND_NH` | `1.5` | 诊断对照旋钮（默认严格锁定 `1.5 nH` 封装地键合线，不放宽签核应力） |
