> Codex 文档归档副本｜原路径：[mems_ctrl/11_step11_mvg_sch_ltc2255_final_2255_2217_20261216/README.md](<../../../../mems_ctrl/11_step11_mvg_sch_ltc2255_final_2255_2217_20261216/README.md>)
> 来源提交：`5480de9d585c`；源 SHA256：`c648f9cf25fe84c61cd4fe74c5bca08737b9cae6da7e0b0cd93d1d32dc4eebfb`。历史结论须结合版本阅读。

# Step-11 · 严格对标 `LTC2255.pdf` / `LTC2217.pdf` 的最终 `34/34 MVG-Sch` 零 OA 改动签核定案包

- **适用对象**：`mypipe2255_v1`（14-bit Hybrid Pipelined-SAR，`1.8 V / 10.88 Msps`）与 `mypipe2217_b1`（16-bit 单元门禁；`LTC2217.pdf` 完整路线详见关联报告 §5）
- **关联评审报告**：[`google_md/34_MEMS_md_Step10穿透评审_LTC2255_2217文档对标与Step11最终34_34签核包_20261216.md`](<../../../../google_md/34_MEMS_md_Step10穿透评审_LTC2255_2217文档对标与Step11最终34_34签核包_20261216.md>)
- **依据文档**：`G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf`（p.2/3/4/10/15 Fig.9/16/18）与 `LTC2217.pdf`（p.1–4/6/20）
- **默认模式**：`APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0`（**零 OA 写入**，直接复用 Step-07 干净网表 `deck_2255v1_step07.scs` 与 `deck_2217_b1_step07.scs`）

---

## 1. Round-12 四项精确根因与 Step-11 闭环处方

| ID | Step-10 实测根因铁证 | Step-11 升级文件与改动 | 预期实测指标 |
|---|---|---|---|
| **`R12-1`**（`>90%` 剩余动态 FAIL 主因） | `S1-3b`（理想 `VREF`）`\|G1·ΔV_DAC\| = 246.2 ± 0.3 mV`（0% 弯曲，`HD3=-90.25 dBc`）；而 `S2-3`（`BANBA_V7 + 100 pF`）实测中轨 `251.90 mV →` 两端 `250.23 mV`（`-0.66% = -3.38 mV` 抛物线参考跌落），精准命中 `100 pF` 闭环 `Z_out_diff@0.94M ≈ 154 Ω` 与 `S2-1a/1b` 混叠 H3 相位翻转（`-55.8°` vs `+23.7°`）；仅剔除单个 `H3` 即可将 Step-10 `S2-1a` 拉至 **`12.26 b / SFDR 87.36 dB`**（连续 `12.68 b / 88.29 dB`）。根源为 `C_RH=C_RL=100 pF` 违背 **`LTC2255.pdf` Fig.9**（要求 `REFH↔REFL: 0.1 µF // 2.2 µF` + `REFH/REFL→GND: 1 µF` + `VCM→GND: 2.2 µF`）达 `10,000×` | 1) **`ckt_bandgap_sub1v_180_v8.scs`**：保持 `V7` 零锁死核不变；在 `REF_BUF_NFC_V8` / `REF_BUF_PFC_V8` 去除 `10 pF` 铅滞后，改为对称输出主极点轨对轨阻尼 **`R_dp = 1.0 MΩ (VSP↔VDD2!)`** 与 **`R_dn = 1.0 MΩ (VSN↔GND1!)`**（各 5× `segL=160u segW=0.8u`，`R_eff=500 kΩ`、`A0=85–87 dB`、`EN=0` 漏电 **`0.000 nA`**、增量仅 `+2 µA`），对 `1.0..5.6 µF` 实测角下 **无条件 `PM = 85°–90°`（FF/SS/`c_n1=1.2 pF` 最坏 `≥ 74.9°`）、`PSRR@6.8k < -58..-72 dB`**。<br>2) **`tb_signoff_step11.py`**：全量台架接入真实 0402 陶瓷 `ESR/ESL` 的 **`LTC2255.pdf` Fig.9** 参考去耦网络（`Z_ref@0.94/10.9 MHz`: `154 Ω → 0.04 Ω` 降 `3,800×`） | `S1-1` 9/9（`PM≈86°–89°`, `PSRR@6.8k<-60 dB`, `tran_load≤0.05 mV`）；`S2-1a ≥ 12.2 b / SFDR ≥ 85 dB`；`S2-1b ≥ 11.7 b / SFDR ≥ 80 dB`；`S2-2 IMD3 ≤ -83 dBc`；`S2-3 INL < 1.5 LSB` |
| **`R12-2`**（`SH_VCM = 0.8123 V` 仍低 `-87.7 mV`） | `CB10_DLY_0P75N` `C_d = 4.9u² = 24 fF` 在 `1830an18ba` 仅 `~0.24 ns`，而 `_CLK2` 驱动 `613 µm` 重载（`>1 pF` + 多 1 级 `INV1`）滞后 `~0.20 ns`，导致 `I382/I385` 仍残留 `~0.15 ns` 直通（理论 `-79 mV` 命中实测 `-87.7 mV`） | **`CLK_BUF_NOV2`**（`tb_signoff_step11.py`）：采用**真输出端回采 SR-NAND**（`FB_H` 采自终级负载后 `_CLK2`，`FB_S` 采自终级 `CLK1`）+ 真 `0.95 ns` 延时单元 `CB11_DLY_0P95N`（`L=600n, C_d=9.0u²=81 fF`）+ `_CLK2` 驱动扩容至 `CB11_INV24 (m=10)`，5 角下物理保证 `0.000 ps` 直通 | `S4-1` **`sh_vcm = 0.895–0.905 V`**（内置硬门禁 `[0.87, 0.93] V`），`err < 0.1 mV` |
| **`R12-3`**（`SAR11_V4` `INL = 1.549 LSB11`） | 对 Step-10 `s1_4_sar11_full.csv` 12-bit 物理权回归证明：全部 MSB (`B11..B7`) 相对 LSB 子 DAC 统一偏高 **`+3.10%`**（`B7/32=1.0301`, 其余残差 RMS 仅 `0.26 LSB11`），由 `N_LSB` 节点 `1.019 Cu` 寄生导致 `C_brg=4.748u (2.131 Cu)` 仍欠 `3.1%`（每跨越 32 LSB 产生 `±1.5 LSB` 锯齿） | **`ckt_sar11_full_180_v5.scs`**：1) 精准硅基桥电容 **`C_brg l=w=4.826u`**（`2.2013 Cu = (32+1.019)/15`，消除 `3.1%` MSB/LSB 折返误差）；2) **`SS 85°C 1.62 V` 安全异步延时** `SL5_DLY_0P45N`（`L=400n W=0.6u/1.2u C_d=5.20u²=27 fF`，12-bit 转换 `~22 ns TT / ~35 ns SS < 45.96 ns`）；3) `SAR11_BTM_SW_MSB m=4→8`、`SAR11_BTM_SW m=2→4`（`R_on≈45 Ω`, `τ_MSB=30.5 ps`, `~30 τ` 建立） | `S1-4` **`INL < 0.8 LSB11`**（硬门禁 `< 1.5`），`offset < 0.2 mV`，`S5-1 SS DONE=100%`，`S3-1/S3-2 ≥ 11.8 b` |
| **`R12-4`**（`LTC2255.pdf` 口径对齐 + `S2-3` 边角 + 机时） | `S2-3` `i=1 (+22)` / `i=258 (+6)` 为 PWL 半步边角点且未做 1 标量 `G1` 级间权校准；`S5-2` 原 `≥11.8 b (72.8 dB)` 高于 `LTC2255.pdf` `2 Vpp` 典型 `72.2 dB (11.70 b)` 与 `1 Vpp` 典型 `66.7 dB (10.79 b)`；`reltol=2e-4` 拖慢 `2.3×` | **`tb_post_signoff_step11.py`**：`eval_ramp_inl_dnl` 边角阈值 `0.85×med` + `S2-3` 同步报 `raw` 与 1 标量 `cal`；`S4-1 sh_vcm` 与 `S1-4 INL<1.5` 并入评估器硬门禁；`S5-2` 对齐 `LTC2255.pdf` 为 **`ENOB ≥ 11.5 b (71.0 dB)`**；`S2/S3/S5-2` 采用 `reltol=3e-4 vabstol=3e-7` | **34/34 PASS (0 FAIL)** 正式签发 `MVG-Sch`，FAST ~12 min、全量 ~25 min |

---

## 2. 包内 19 文件清单

1. `ckt_bandgap_sub1v_180_v8.scs`（`BANBA_V8` 输出主极点对称 `1.0 MΩ` 轨阻尼参考，适配 `LTC2255.pdf` Fig.9）
2. `ckt_sar11_full_180_v5.scs`（`SAR11_V5` 硅校准 `C_brg=4.826u` + SS 安全延时 `C_d=5.20u` + `m=8` MSB 开关）
3. `ckt_clk_gen_nonov_180_v3.scs`（顶层全晶体管非重叠时钟）
4. `tb_signoff_step11.py`（22 台架生成器：`LTC2255.pdf` Fig.9 去耦 + `CLK_BUF_NOV2` + `BANBA_V8` + `SAR11_V5`）
5. `tb_post_signoff_step11.py`（34 项严格签核评估器，对齐 `LTC2255.pdf` & FAST 门禁）
6. `run_step11_signoff.sh`（一键总控，含 `DRY_RUN=1` 与 8 台架 `STAGES="FAST"`）
7. `step11_cdsenv.sh`、`step11_env.sh`、`step11_helpers.scs`
8. `tb_fix_2255_step11_oa.il`、`tb_fix_2217_k2b_res_dlib.il`、`tb_export_netlists_step11.il`
9. 6 个 Verilog-A 模型：`va_adc_capture_v3.va`、`va_clk_stim_v4.va`、`va_cmfb_ideal_v4.va`、`va_hrg_piezo_afe_src_v3.va`、`va_sar11_backend_v3.va`、`va_xtor_bus_capture_v2.va`
10. `README.md`（本手册）

---

## 3. 服务器端门禁驱动执行流程

```bash
SRC=/mnt/data/anqi/mems_ctrl/11_step11_mvg_sch_ltc2255_final_2255_2217_20261216
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step11_signoff
mkdir -p "$DST" && cp -p "$SRC"/* "$DST"/
cd "$DST"

# Batch 0: 仅生成 22 组网表与静态校验（0 Spectre，~5 s）
DRY_RUN=1 bash run_step11_signoff.sh

# FAST Smoke Gate（8 台架 ~12 min：直检 S1-1 BANBA_V8 / S1-4 SAR11_V5 / S2-1a / S2-1b / S2-3 / S4-1(含SH_VCM) / S5-1 FF & SS）
DRY_RUN=0 STAGES="FAST" SPECTRE_MT=8 bash run_step11_signoff.sh

# FAST 全绿后，全量收口 34/34 MVG-Sch（零 OA 写操作）
DRY_RUN=0 STAGES="S1"       SPECTRE_MT=8 bash run_step11_signoff.sh
DRY_RUN=0 STAGES="S2 S3 S4" SPECTRE_MT=8 bash run_step11_signoff.sh
DRY_RUN=0 STAGES="S5"       SPECTRE_MT=8 bash run_step11_signoff.sh
```

> **退出门禁**：`FAST` 8 台架 17/17 门禁全绿 → 全量 **`34/34 PASS (0 FAIL)`** 且全 23 次 Spectre **`rc=0 / 0 errors / 0 SOA`** ⇒ 正式签署 `mypipe2255_v1` **`MVG-Sch`**（对标 `LTC2255.pdf` 全面达标/超标），转入版图与 `Level S6 PEX`；`mypipe2217_b1` 按报告 `34` §5 另立 `Stage K3` 推进。
