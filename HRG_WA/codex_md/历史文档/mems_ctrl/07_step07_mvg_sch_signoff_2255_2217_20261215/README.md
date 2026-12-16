> Codex 文档归档副本｜原路径：[mems_ctrl/07_step07_mvg_sch_signoff_2255_2217_20261215/README.md](<../../../../mems_ctrl/07_step07_mvg_sch_signoff_2255_2217_20261215/README.md>)
> 来源提交：`0de5780b17af`；源 SHA256：`0e7f27556b399f0bd08f5a8c7549601c37906cab4b5ed1e0a8ef0e0882ab19d6`。历史结论须结合版本阅读。

# Step-07 Final `MVG-Sch` Signoff Package (`mypipe2255_v1` + `mypipe2217_b1`, 2026-12-15)

## 1. 背景与收口目标（针对 Step-06 14/30 PASS → 33/33 严苛签核门禁）

Step-06 在服务器侧完成全部 **22 个 bench / 23 次 Spectre 仿真**，达成 **22/22 `rc=0 / 0 errors / 0 SOA / 0 SFE-106`**，并历史性闭环了 `SHA PM=65.16°`、`SHA RTI=38.84 µVrms`、`S5-1` 5/5 PVT 全绿、`S1-4 SAR11_FULL_V3`（100% 晶体管级 `rev=0, INL=3.54`）与 `mypipe2217_b1` 2/2 单元签核。

Round-8 穿透取证（见 `research/mems_md_audit_20261215_r8/mems_md_r8_forensic_audit.json` 与报告 27）推翻了服务器报告对 `S2/S3/S5-2` 与 `code 13` 的误判，精确定位了剩余 16 个 FAIL 与 4 个测试盲区（`E1–E4`）+ `B21` 的 100% 晶体管级真因：

| 根因编号 | 涉及门禁 | 实测现象 | 精确物理/电路根因 | Step-07 根治改动 |
|---|---|---|---|---|
| **R8-1** | **12 项 FAIL**（`S1-1`×3、`S2`×4、`S3`×2、`S4-2 ADC14`、`S5-2` + `tran_load`） | `REFL=0.6908V (TC=978ppm, PSRR=-6.9dB)`、`VCM PSRR=-35.7dB`、`1MHz` 谐振 `-1.22dB`、`tran_load` 下 `REFH` 塌 `-213mV`、`REFL` 抬 `+66mV`、`REFH-REFL=0.185V` 导致 `S2/S3/S5-2` 在 `±0.17V` 削顶（`ENOB≈2.19b`） | `REF_UNITY_BUF_180_V4` 未折叠 PMOS 差分对 `W/L=6u/3u`（`Vsg=0.81V`）在 `REFH=1.15V` 时 `V(TAIL)=1.96V>VDD2` 压死尾管、在 `VCM=0.90V` 时余量仅 `0.09V`、在 `REFL=0.65V` 时 `M_i2` 入深线性区；且 `fu=0.95MHz` 紧贴 `fp2=1.89MHz` 诱发 `1MHz` 欠阻尼振荡 | **`ckt_bandgap_sub1v_180_v5.scs`**：分轨 **Folded-Cascode + Hogervorst/Monticelli Class-AB**（`VCM/REFH` 用隔离体 NMOS 输入 `REF_BUF_NFC_V5`，`REFL` 用隔离体 PMOS 输入 `REF_BUF_PFC_V5`），`Iq_out≈112µA`、`M_op W=160u`、`M_on W=64u`、`Cc=12.5pF`、`Rz=3.2kΩ×2` → `1.62..1.98V` 全饱和、`PM≥72°@100pF`、`PSRR<-70dB`、总 `Iq≈0.71mA<1.0mA` |
| **R8-2** | **1 项 FAIL**（`S1-3b` 缺码 `13`） | `S1-3b` 向下扫频（`14→13`）即使 `t_ck2_rise_dly=2ps` 仍把 `sum=13` 编成 `15`，而 `s2_3` 向上扫频（`12→13`）却正常出现 `code 13`！ | **`ENCODE` 子电路 PMOS 上拉树（`M5/M6/M7/M8`）存在 2 个静态高阻（Hi-Z）态**（实现了 `(!A1&!B2)|(!B1&!A2)` 而非完整 CMOS AOI22 `(!A1|!A2)&(!B1|!B2)`）；`ENC1_1ST` 中唯一 `D=VDD1!` 的 `I199 (Y15)` 在比较器复位（`sum=15`）和 `sum=13` 均高阻，导致 `14→13` 时 `Y15` 悬空卡死在 `1` 与 `Y14=1` 同时拉低 4 根 ROM 位线输出 `1111 (15)` | **`tb_fix_2255_step07_oa.il` + 硬门禁断言**：将 `ENCODE` `M5/M6/M7/M8` 重连为严格全静态 CMOS AOI22（顶并联 `M7(A1)\|\|M5(A2)` `P!→M7_S`，底并联 `M6(B1)\|\|M8(B2)` `M7_S→M12_D`），64/64 输入组合 **`0 Hi-Z / 0 Crowbar`**，同时修复 `ENC1_1ST` 与 `ENC2_1ST` |
| **R8-3** | **1 项 FAIL**（`S1-2a AMP4 PM=57.91°`）+ **`E4`**（`stb_cm=15.82°`） | `SHA M170/M178` 缩小 `C_gs` 3.2× 后 `AMP4` 主极点前移、`PM` 降 `2.09°`；理想 CMFB `f_pole=5MHz` 与 SHA CM 极点叠加 | `AMP4` 主负载电容 `C78/C79`（`8.5µm`）偏小；理想 CMFB `f_pole` 过高 | `AMP4/C78,C79` `l=w=8.5u→11.5u`（`+1.53× C_dom` → `AMP4 PM≈66°`，`SHA PM` 保持 `~65°`）；`tb_s1_2a/s5_1` `va_cmfb_ideal_v4` `f_pole=500e3`（`stb_cm PM>75°`） |
| **R8-4** | **1 项 FAIL**（`S1-2b cm=0.9369V`） | `SHA` 加 `R90/R137=400Ω` 与 `M180/M240 L=700n` 后 `V(VCMFB)` 上升导致 `SC CMFB` 输出共模抬高 `+55mV` | `VO_cm = VCM + V(C86_PLUS) - V(IREF)`，需同步抬高 `V(IREF)` 而不改 `M348` 镜像电流 | `CMFB/M352`（独立于 `M348` 镜像的顶部二极管）`l=350n m=2 → l=550n m=1`（`+41mV` → `VO_cm≈0.898V`，零 `SHA RTI` 噪声代价） |
| **R8-5** | **1 项 FAIL**（`S1-3a AMPLIFIER1 PM=53.21°`） | `fu=164.27 MHz` 过剩 `+64%`，次极点 `fp2=220 MHz` 拖低 `PM` | 输入级与折叠支路尺寸冗余 | `AMPLIFIER1/M749,M746 m=12→9`、`M743 m=64→52`、`M710,M700 m=16→12 (L=220n)` → `fu≈128MHz (>100)`、`PM≈65° (≥60°)` |
| **R8-6** | **1 项 FAIL**（`S4-1 first_sense=11.72mV`） | `s35` 误差 `11.72mV`，而 `s36/s37` 仅 `0.72/0.67mV` | `va_hrg_piezo_afe_src_v2` 在 `t_grd_end`（`s35` `CLK↑` 前仅 `0.64ns`）垂直跳变 `+17.14mV` | **`va_hrg_piezo_afe_src_v3.va`**：从 `t_drv_end` 起在指数泄放尾下连续叠加 `6.8kHz` 谐振信号（物理忠实，零 `0ps` 人工阶跃） |
| **B21 + E1–E4** | 工程与门禁盲区 | `B21` `nonlocal` 被 `\|\| true` 吞错；`E1` `V_EN=1.8V` 致 `1.98V` 误关断；`E2/E3/E4/tran_load` 未设门禁 | 脚手架与门禁覆盖缺口 | `run_step07_signoff.sh` `def main()` 无 `\|\| true` 硬门禁；`V_EN dc=vdd_sw`；**33 项严格签核门禁**覆盖三轨 TC/PSRR/Peak/LineReg/TranLoad + `stb_cm` |

## 2. 包内文件清单（19 个自包含文件，全 UTF-8 无 BOM + 纯 LF）

| 文件 | 作用 |
|---|---|
| `run_step07_signoff.sh` | Step-07 阶段门控总控脚本（B21 彻底修复 + 无 `\|\| true` 硬门禁 + 64 态 `ENCODE` AOI22 校验） |
| `ckt_bandgap_sub1v_180_v5.scs` | **R8-1 核心**：`BANBA_SUB1V_REF_180_V5`（`REF_BUF_NFC_V5` + `REF_BUF_PFC_V5` 折叠共源共栅 + Class-AB） |
| `tb_fix_2255_step07_oa.il` | **R8-2/3/4/5 + B13**：`mypipe2255_v1` OA 级修复 + `CHECK_ALL=1`（严禁碰只读金库） |
| `tb_signoff_step07.py` | 22 个 Spectre Bench 生成器（接入 `Banba v5`、`AFE v3`、`E1 V_EN=vdd_sw`、`E4 f_pole=500e3`） |
| `tb_post_signoff_step07.py` | **33 项严格签核门禁**评估器（关闭 `E1–E4` 与 `tran_load` 盲区，输出 `SIGNOFF_REPORT_step07.md/.json`） |
| `va_hrg_piezo_afe_src_v3.va` | **R8-6**：连续叠加 `6.8kHz` 信号之 HRG TDM AFE 激励源 |
| `tb_export_netlists_step07.il` | B19 `projectDir` 隔离 OA 网表导出脚本 |
| `step07_cdsenv.sh` / `step07_env.sh` / `step07_helpers.scs` | 持久化 Cadence/Spectre 环境与无理想源测试辅助 |
| `ckt_clk_gen_nonov_180_v3.scs` / `ckt_sar11_full_180_v3.scs` | 已验证 100% 晶体管级时钟发生器与 11b SAR 后端 |
| `tb_fix_2217_k2b_res_dlib.il` | B18 已验证 `2217_b1` K2b 修复脚本（按需可选重跑） |
| `va_adc_capture_v3.va` / `va_clk_stim_v4.va` / `va_cmfb_ideal_v4.va` / `va_sar11_backend_v3.va` / `va_xtor_bus_capture_v2.va` | 已验证 Spectre 21.1 Verilog-A 激励与采样模块 |

## 3. 服务器端分阶段门控执行手册（零时间切分，严格按门禁推进）

假设将本目录同步至服务器 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step07_signoff`：

### Batch 0 — 零风险本地/干跑预检（不写 OA、不跑 Spectre）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step07_signoff
DRY_RUN=1 bash run_step07_signoff.sh
```
- **退出门禁**：22 个 `tb_*.scs` 全部生成、`rc=0`，无报错。

### Batch A — OA 修复 + 硬门禁网表导出 + S1 全单元签核（`S1-1..S1-5b`，含 Banba v5 二遍自动 Trim）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step07_signoff
DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" \
  nohup bash run_step07_signoff.sh > /tmp/step07_batchA.log 2>&1 &
```
- **退出门禁（全部绿灯才进入 Batch B）**：
  1. `[R8-2-GUARD]` 确认 `ENCODE` `0 Hi-Z, 0 Crowbar (64/64)`，`[STEP07-HARD-GUARD]` 正常退出；
  2. `S1-1` **全部 8 项子门禁 PASS**（含三轨精度、三轨 `TC < 35 ppm/°C`、三轨 `PSRR@6.8k < -55 dB & Peak < -10 dB`、`DC Load < 5 mV`、`Tran-Load < 5 mV`、`Line Reg < 5 mV`、`I < 1.0 mA`、`EN=0 < 5 µA`）；
  3. `S1-2a`（`SHA PM ≥ 60°`、`AMP4 PM ≥ 60°`、`stb_cm PM ≥ 45°`、`RTI < 40 µVrms`）、`S1-2b`（`cm ∈ 0.900±0.025 V`）、`S1-3a`（`AMPLIFIER1 PM ≥ 60°, fu ≥ 100 MHz`）、`S1-3b`（**全部 16/16 码 `0..15`，0 缺码**）、`S1-4`、`S1-5a/5b` **100% PASS**。

### Batch B — 全链路混合 14b / 全晶体管 14b / HRG TDM 闭环（`S2 + S3 + S4`）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step07_signoff
DRY_RUN=0 STAGES="S2 S3 S4" \
  nohup bash run_step07_signoff.sh > /tmp/step07_batchB.log 2>&1 &
```
- **退出门禁（全部绿灯才进入 Batch C）**：`S2-1a/1b/2/3`（`ENOB ≥ 12.0 b, SFDR ≥ 82 dB, IMD3 ≤ -80 dBc, INL < 2.0 LSB14`）、`S3-1/2`（全晶体管 `ENOB ≥ 11.5 b, DONE = 100%`）、`S4-1/2`（`first_sense < 1.0 mV`, `SH & ADC14 phase_err < 0.05°`）**100% PASS**。

### Batch C — 5-Corner PVT + TranNoise + MC200 鲁棒性签核（`S5`）
```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step07_signoff
DRY_RUN=0 STAGES="S5" \
  nohup bash run_step07_signoff.sh > /tmp/step07_batchC.log 2>&1 &
```
- **最终 `MVG-Sch` 签核退出门禁**：
  - `SIGNOFF_REPORT_step07.md` 达成 **`33/33 PASS (0 FAIL)`**，22/22 bench **`rc=0 / 0 errors / 0 SOA / 0 SFE-106`**；
  - 将 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/results/step07_signoff/` 与 `step07_signoff/` 回传至 `G:\HRG_WA\MEMS_md\mypipe2255_tb\` 复核签发最终 `MVG-Sch` 签核书。

## 4. 安全与边界声明
- 严禁修改只读金库 `mypipe2255`、`LTC2255`、`mypipe2217`、`LTC2217`（脚本内置硬拒保护）；
- 本包闭环 **`mypipe2255_v1` 完整 `MVG-Sch` 签核 + `mypipe2217_b1` 单元级签核（S1-5a/5b）**；`mypipe2217_b1` 若后续需要全芯片 `S2–S5` 级签核，将在 `2255_v1` 达成 `33/33 PASS` 后单开 Step-08 包推进。
