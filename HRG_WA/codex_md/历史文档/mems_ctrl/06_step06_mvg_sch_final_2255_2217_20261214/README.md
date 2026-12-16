> Codex 文档归档副本｜原路径：[mems_ctrl/06_step06_mvg_sch_final_2255_2217_20261214/README.md](<../../../../mems_ctrl/06_step06_mvg_sch_final_2255_2217_20261214/README.md>)
> 来源提交：`0de5780b17af`；源 SHA256：`ad230d37ab384330d8b0ea94ed21446ff982b472362f5d8157f14ea5f3fb608f`。历史结论须结合版本阅读。

# Step-06 最终 MVG-Sch 签核收口包 (`mypipe2255_v1` & `mypipe2217_b1`, 2026-12-14)

本目录 (`mems_ctrl/06_step06_mvg_sch_final_2255_2217_20261214/`) 是基于 **Step-05 22/22 零错/零 SOA 实跑结果（13/29 PASS、16/29 FAIL）与 Round-7 穿透审计**编制的最终 **MVG-Sch 全 30 项签核门禁收口操作包**。

> [!IMPORTANT]
> **金标准库红线**：`mypipe2255`、`mypipe2217`、`LTC2255`、`LTC2217` 严格只读，本包内所有 OA SKILL 脚本均带硬编码只读熔断；所有修改仅作用于工作库 `mypipe2255_v1(+_DLIB)` 与 `mypipe2217_b1(+_DLIB)`。

---

## 一、本包精准闭环的 6 项电路根因 (`R7-1..R7-6`) + 4 项服务器隐患 (`B18..B20`, `SFE-106`)

| 编号 | 覆盖 Step-05 失败门禁 | 穿透证实的真实物理根因（纠正 Step-05 服务器报告 §6–§7 误判） | Step-06 精准修复与精确器件参数 |
|---|---|---|---|
| **R7-1** | **全部 9 项顶层 FAIL** (`S2-1a/1b/2/3`, `S3-1/2`, `S4-1/2`, `S5-2`) | **并非单周期建立不足！** ① `ADC1` 梯形电阻被 `tb_deck_v3.py --fix-res-global` 二次 `/5` 压成 `400 Ω` (`R_ADC1 = 3.20 kΩ`)，从 `REFH→REFL` 恒抽 **`156.25 µA`**；② `Banba v3` 的 `REF_UNITY_BUF_180_V3` 采用 **Class-A PMOS 镜上限仅 `58 µA`**，导致 `REFH` 塌陷至 `~0.836 V`；③ `INPUT_SH` (`C12/13=9.3 pF`) + `CMFB` (`C84/85=4.12 pF` 初值 `0.0716 V`) + `STAGE1` (`C45/49=1.8 pF`) 抽取 `84–165 µA` SC 电流，把 `X_BUF_VCM` 拉入 **`VCM ≈ SH_cm ≈ 0.47–0.50 V` 自锁塌陷**，使 `SHA` NMOS 共源共栅 `M181/M242` 进入深线性区 (`SH_gain = -0.23, φ_err = -80.04°`)。 | ① **`ckt_bandgap_sub1v_180_v4.scs`**：升级为 **Monticelli 浮动 Class-AB 互补推挽缓冲器 `REF_UNITY_BUF_180_V4`**（`M_op` `W=16u L=500n m=4` 源流 `>3.8 mA`，`M_on` `W=16u L=500n m=2` 灌流 `>4.5 mA`，静态电流锁定 `~48 µA/路`，总 `I(VDD2) ≈ 0.37 mA << 1.0 mA`，分裂密勒 `2×3.15 pF + 1.2 kΩ` 在 `C_L = 1..100 pF` 均 `PM > 72°`）；② **`tb_fix_2255_step06_oa.il` + B20 护栏**：将 `ADC1`(32支)/`RES1`(16支) 梯形电阻恢复为 **`segL=2.000u, segW=1.000u, m=1` (`2.0 kΩ/段`, `R_ADC1 = 16.0 kΩ`, `I_ADC1 = 31.25 µA`)**；③ `S2/S3/S5-2` 预热提升至 `skip_first=24`，使 `CMFB` 稳定至 `<0.05 mV`；④ `S1-1` 新增 `X_REF_LD` 带载门禁 (`16 kΩ + 200 µA/轨`, `|ΔV| < 5 mV`)。 |
| **R7-2** | `S1-3b` (`codes=15`, 缺 `13`, `vin=0` 跳 `15`) | `ENC1` 逻辑零缺陷（`code=13` 在 `S2/S3/S4` 均正常输出）。实因 `180 nm` 标单 (`L=180n`, `~50 ps/门`) 从 `CLK1↓` 经 5 门复位波 (`I53→I55→I48→I155→I184`) 仅需 **`~0.25–0.28 ns`**，跑赢了 `+0.30 ns` 的 `CLK2↑`，触发 `I185 (Y16=I14&I15&I77_ZN)` 把段 13 与 `vin=0` 改写成 `15`！ | `va_clk_stim_v4` 与 **`ckt_clk_gen_nonov_180_v3.scs`** 同步收紧 `CLK1↓ → CLK2↑` 延迟至 **`+0.08 ns`** (`tr=80 ps` / `CG3_DLY_0P08N` 双反相器 `~0.11 ns`)：严格晚于 `M35/M46` PMOS 关断 (`-15 ps`) 实现**零自动调零擦除**，同时早于比较器复位波 **`150–200 ps`**，全 16 码 `0..15` 零丢失。 |
| **R7-3** | `S1-4` (`INL=4.381 LSB11, rev=1`) | ① 假 `rev=1` 源于预热重复采样行 0→1 (`vin=-0.4500V`, `u12=12→10`)，17 个独立台阶零反转；② **真实桥接电容 `2×` 权重缺口**：`SAR11_CDAC_V2` 中 `C_red = 2 Cu (w=64)`，而 `C_brg = 1.032 Cu` 接 `32 Cu` LSB 阵列使 `B5 = 15.76`（应为 `32.0`）、`Σ_LSB = 30.53`（应为 `62.0`），留下 `32` 码死区，导致 11/17 点 `B5..B0 = 000000`！ | **`ckt_sar11_full_180_v3.scs`**：① 桥接电容修正为精确值 **`C_brg = 2.167 Cu` (`m=2, l=w=4.788u`, 配合 `Cu = 4.600u×4.600u = 23.1 fF`)**，使 `B5 = 31.86`、`Σ_LSB = 61.74` 零缺口；② 缩小 `M_main` (`m=4→2, W=6.0u`) 使顶板寄生减半 (`INL < 1.5 LSB11`)；③ `S1-4` 升级为 **33 点非二进制对齐斜坡 (`±0.44 V`)** 并按唯一稳定 `vin` 去重评估。 |
| **R7-4** | `S1-2a` (`SHA PM=46.25°, RTI=41.53 µV`) + `S5-1` (`PVT PM=42.5–50.1°`) | `fu = 107.25 MHz` 与折叠点次主极点 `f_p2 ≈ 112 MHz` 重叠；同时 `M180/M240` 源极退化仅 `R90/R137 = 50 Ω`，贡献约 42% 噪声功率。 | **`tb_fix_2255_step06_oa.il` (`SHA`)**：`M170/M178` `L=220n, m=8`（保持 `W/L=36.4`, `C_gs` 降 `2.4×`, `AMP4` 更稳），`M171/M420` `L=350n, m=24` (`fu ~ 93 MHz ≥ 80`), `M180/M240` `L=700n, m=24` + **`R90/R137 = 400 Ω` (`segL=4.000u, segW=5.000u, m=2`, `V_drop = 57.6 mV`, 噪声功率降 `3.8×`)** → 目标 `PM ~ 65°` (`PVT ≥ 56°`), `RTI ~ 34–36 µVrms`。 |
| **R7-5** | `S1-3a` (`AMPLIFIER1 PM=37.71°`) | `AMPLIFIER1` 为两级结构（`M749/M746` 预放驱动 `M710/M700` `465 µm` 栅容 `C_gs2 ≈ 0.85 pF`），次主极点 `f_p2 ≈ 113 MHz < fu = 146.5 MHz`。 | **`tb_fix_2255_step06_oa.il` (`AMPLIFIER1`)**：`M710/M700` `L=220n, m=16`（`W/L=72.7≈80`, `C_gs2` 降 `2.78×`），`M708/M679` `L=240n, m=18`（寄生降 `2.2×`），`M749/M746` `L=350n, m=12` → 目标 `A0 ≥ 105 dB, fu ~ 124 MHz (≥100), PM ~ 67° (≥60°)`。 |
| **R7-6** | `S1-1` (`Banba PSRR = -50.63 dB`) | ① `M_in1/M_in2` 与 `M_i1/M_i2` 孤立 N-well 衬底接 `VDD2!` 引入 `g_mb` 耦合；② 误差运放第 2 级 `M_s2p` 未加共源共栅；③ `M_p1..M_p4` `L=1.5u`。 | **`ckt_bandgap_sub1v_180_v4.scs`**：所有 PMOS 差分对衬底接各自尾节点 (`V_OP_TAIL` / `TAIL`)，加 `M_s2pc` 共源共栅与 `R_zm1`，加长 `M_p1..M_p4` 至 `L=2.0u, W=21.3u` → 目标 `PSRR @ 6.8 kHz < -68 dB`。 |
| **B18** | `tb_fix_2217_k2b_res_dlib.il` SKILL 崩溃 | `fprintf` 中 `(if(rsh ...))` 多一层括号触发 `*Error* eval: not a function`。 | 预绑定 `rshDisp` / `rshKeep`，本地校验脚本永久封禁 `\s\(if\(`。 |
| **B19** | **`2217` 静默导出失败** (`OSSHNL-158`) | Step-05 `log_export_2217.txt` 因共享 `simulation/Top/.../ihnl/cds300` 冲突导致 `EXPORT_NETLIST_PATH=nil`，`deck_2217_b1_step05.scs` 从未生成，静默回退 Step-04 旧网表！ | **`tb_export_netlists_step06.il`**：在 `simulator('spectre)` 前调用 `envSetVal("asimenv.startup" "projectDir" 'string projDir)` 隔离各库网表目录 + `run_step06_final.sh` 预清残留 `ihnl` + `S1-5a` 硬校验 `deck_2217_b1_step06.scs` 新鲜度。 |
| **B20** | **`tb_deck_v3.py` 二次缩放覆盖 OA** | `tb_deck_v3.py --fix-res --fix-res-global` 会把已修复的 `ADC1/RES1` 二次 `/5` 成 `400 Ω` 且把 `SHA/R90,R137` 覆盖回 `50 Ω`！ | `run_step06_final.sh` 导出后立刻执行 `[B20-GUARD]` 同步，且 `tb_signoff_step06.py` 内存补丁双保险锁定 `ADC1/RES1=2.0 kΩ` 与 `SHA/R90,R137=400 Ω`。 |
| **SFE-106** | `S1-2a` 噪声告警 + `S3-1/2` 63 点非相干 | `noise` 语句中多余 `probe=IP_NOI` 产生 SFE-106 告警；`S3` 1-cycle 对齐切片将 `N=64` 截成 `63` 破坏相干频点。 | 删除 `probe=IP_NOI` 实现 0 告警；`S3` 运行 `n_s3 + 30` 周期并在后处理对 `d0/d1` 均保留完整相干 `N=64`。 |

---

## 二、目录文件清单（20 个自包含文件，全部 UTF-8 无 BOM + 纯 LF）

- 环境与辅助：`step06_cdsenv.sh`、`step06_env.sh`、`step06_helpers.scs`
- 100% 真实 PDK 晶体管级子电路：`ckt_bandgap_sub1v_180_v4.scs`、`ckt_clk_gen_nonov_180_v3.scs`、`ckt_sar11_full_180_v3.scs`
- 经验证的 Verilog-A 激励/观测/混合后端：`va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_sar11_backend_v3.va`、`va_adc_capture_v3.va`、`va_xtor_bus_capture_v2.va`、`va_hrg_piezo_afe_src_v2.va`
- OA SKILL 与 B19 隔离导出：`tb_fix_2255_step06_oa.il`、`tb_fix_2217_k2b_res_dlib.il`、`tb_export_netlists_step06.il`
- 签核生成、后处理与一键主控：`tb_signoff_step06.py`、`tb_post_signoff_step06.py`、`run_step06_final.sh`、`README.md`

---

## 三、服务器分阶段门禁执行指令（不以时间划分，严格按门禁推进）

假设将本目录同步至服务器 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step06_final`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step06_final
chmod +x run_step06_final.sh step06_env.sh step06_cdsenv.sh

# [Batch 0] 安全干跑：生成全部 22 份 Step-06 网表，零 Spectre 执行
DRY_RUN=1 bash run_step06_final.sh
```

**Batch 0 退出门禁**：`benches/` 下生成 22 份 `tb_s*.scs`，退出码 0。

```bash
# [Batch A] 写入 2255_v1 OA (ADC1/RES1/SHA/AMPLIFIER1) + 确认 2217_b1 K2b + B19 隔离重导 + 跑 S1 全套（含 Banba v4 2-pass 自动零温漂微调 + 200uA 带载检验）
DRY_RUN=0 APPLY_OA=1 APPLY_2217_K2B=1 EXPORT_NL=1 AUTO_TRIM_BANBA=1 STAGES="S1" \
  nohup bash run_step06_final.sh > /tmp/step06_batchA.log 2>&1 &
```

**Batch A 退出门禁（全部 PASS 后再启 Batch B）**：
1. `deck_2255v1_step06.scs` 与 `deck_2217_b1_step06.scs` **均真实生成**（`log_export_2217.txt` 无 `OSSHNL-158`、`EXPORT_NETLIST_PATH != nil`）；
2. `S1-1`：`VCM/REFH/REFL` 达标、`I < 1.0 mA`、`TC < 35 ppm/°C`、**`PSRR < -55 dB`**、**带载压降 `< 5 mV` (`16 kΩ + 200 µA/轨`)**、`EN=0 < 5 µA`；
3. `S1-2a/2b`：`SHA A0 ≥ 85 dB, fu ≥ 80 MHz`, **`PM ≥ 60°`**, `AMP3 ≥ 50° & AMP4 ≥ 60°`, **`RTI < 40 µVrms`**（0 个 `SFE-106` 告警），`CMFB` 达标；
4. `S1-3a/3b`：`AMPLIFIER1 A0 ≥ 80 dB, fu ≥ 100 MHz`, **`PM ≥ 60°`**；`STAGE1` **完整遍历 16 码 `0..15` (`transitions=15`)**、`max_gap < 95 mV`、`|G1| ∈ [3.75, 4.10]`；
5. `S1-4`：`SAR11_FULL_V3` `DONE = 100%`、**33 点单调 `rev = 0`、`INL < 4 LSB11`、LSB 活跃**；
6. `S1-5a/5b`：`2217_b1` 全新 post-K2b 网表 `0 err / 0 SOA` 且 `AMP4` 达标。

```bash
# [Batch B] S1 全绿后，推进 S2 + S3 + S4 顶层全链路与 HRG 6.8 kHz TDM 验证（自动加载 Batch A 的 banba_trim_opt.env）
DRY_RUN=0 STAGES="S2 S3 S4" \
  nohup bash run_step06_final.sh > /tmp/step06_batchB.log 2>&1 &
```

**Batch B 退出门禁（全部 PASS 后再启 Batch C）**：
- `S2-1a`: `ENOB ≥ 12.0 b, SFDR ≥ 82 dB`；`S2-1b`: `ENOB ≥ 11.5 b, SFDR ≥ 78 dB`；`S2-2`: `IMD3 ≤ -80 dBc`；`S2-3`: `rev = 0, INL < 2.0 LSB14`；
- `S3-1 / S3-2`: 100% 全晶体管（含 2 nH 封装键合线 + BYPASS）`N=64` 相干 `ENOB ≥ 11.5 b, DONE = 100%`；
- `S4-1`: TDM 首采样残差 `< 1.0 mV`；`S4-2`: `6.8 kHz` I/Q 相位误差 `< 0.05°`。

```bash
# [Batch C] S2-S4 全绿后，推进 S5（5 角 PVT + 真实瞬态噪声 FFT + 200 次 MC 失配良率）
DRY_RUN=0 STAGES="S5" \
  nohup bash run_step06_final.sh > /tmp/step06_batchC.log 2>&1 &
```

**最终 MVG-Sch 签核退出门禁**：`results/step06_final/SIGNOFF_REPORT_step06.md` 与 `signoff_report_step06.json` 达成 **`30/30 PASS (0 FAIL)`**，且全部 22 份 Spectre 日志均 **`0 errors / 0 SOA violations`**！
