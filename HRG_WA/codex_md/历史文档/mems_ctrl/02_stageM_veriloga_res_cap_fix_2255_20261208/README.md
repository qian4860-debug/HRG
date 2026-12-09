> Codex 文档归档副本｜原路径：[mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/README.md](<../../../../mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/README.md>)
> 来源提交：`755ddfcd124e`；源 SHA256：`5dbdaeb42cf3b6a43f8b195472066b44ec5bee96c911f9b2ee2b92dfa6e317cb`。历史结论须结合版本阅读。

# Step 02：`mypipe2255_v1` 三类电阻/电容 `m` 除数/带隙 `Q100` 根治 + Verilog-A 仿真台架（Stage M1–M5 & H2）

> 对应深度评审与逐管设计报告：[`google_md/13_MEMS_md服务器结果深度诊断_VerilogA仿真台架与逐管重定标详细计划_20261208.md`](<../../../../google_md/13_MEMS_md服务器结果深度诊断_VerilogA仿真台架与逐管重定标详细计划_20261208.md>)
> 对应取证证据：[`research/mems_md_audit_20261208/mems_md_r3_forensic_audit.json`](<../../../../research/mems_md_audit_20261208/mems_md_r3_forensic_audit.json>)

---

## 1. 本步解决的 5 项新查明根因

| 编号 | 根因（Round-3 网表与原库 `LTC2255` OA 二进制双重实证） | 本步对应修复文件 |
|---|---|---|
| **F1** | `M3 SHA` 顶死 `1.78 V` 且扫 `VCMFB` 零响应：**非缺 CMFB**，而是 `SHA/R66` 漏修（`440.2 Ω` vs `R67=50 Ω`）+ `AMP3` `R81/R125 = 17.67 kΩ`（20×）把 `M181/M242` 彻底夹断 + `AMP4/BIAS1/CMFB` 全滞留 20× | `tb_fix_analog_res_all.il`、`tb_deck_v3.py` |
| **F2** | `M1 FLEXIBLE_REFERENCE` 拉流 `19.8 mA`、`REFL=0 V`、`VCM=0.879 V`：① `FLEXIBLE_REFERENCE/{R28..R31}` 与 `DIFF_AMP/{R27,R32}` 共 6 颗 `res_pdiff` 宽长倒置（`L=1.3u, W=52.5u = 24.76 Ω` 把 `REFH` 经 `49.5 Ω` 直接短地！）；② `BANDGAP/Q100` 退化为 `m=1`（`=Q300`，$\Delta V_{BE}=0\text{ mV}$）且 `res_pdiff` 阻值暴涨 `8×` | `tb_fix_analog_res_all.il`、`tb_deck_v3.py` |
| **F3** | `tb_fix_cap_from_s.il` (v2) 对 `ALIB` 单元面积 `s` 误除以 `m`，致 **34/109 颗电容缩水 `m` 倍**：`Stage-1 C45/C49` 缩水 4×（增益从 `G=4` 暴涨至 `G=16` 必饱和），且 17 颗电容跌破 DBH `4.0 µm` DRC 红线 | `tb_fix_cap_from_s_v3.il`、`tb_deck_v3.py` |
| **F4** | 原库三类电阻（`res_poly ~50 Ω/sq`、`res_pdiff ~125 Ω/sq`、`res_nwell ~1000 Ω/sq`）被统一换为 `1000 Ω/sq`，必须按三类分别定标（`÷20` / `÷8` / `÷1`） | `tb_fix_analog_res_all.il`、`tb_deck_v3.py` |
| **F5/F6** | `tb_fix_dlib_sizing.il` 缺 6 个 `)` 且 `isN` 反转（NMOS/PMOS 宽反写）；`tb_bench.py` 缺 `iprobe` `stb` 与 Verilog-A 激励/采样 | `tb_fix_dlib_sizing_v2.il`、`tb_bench_va.py` + 5 个 `.va` + `tb_fft.py` |

---

## 2. 目录文件清单（12 文件，全纯 LF / UTF-8 无 BOM / 无 numpy 依赖）

| 文件 | 类型 | 作用 |
|---|---|---|
| `tb_fix_cap_from_s_v3.il` | SKILL | 修正 `s` 单元面积误除 `m` 缺陷 + `4.0 µm` DRC 下限钳位 + CSV 全量审计 |
| `tb_fix_analog_res_all.il` | SKILL | 补修 `SHA/R66`、反倒置 6 颗 `52.5u/1.3u`、恢复 `BANDGAP/Q100 m=8` 与 `1.8 V VCM=0.90 V`、三类电阻全局重定标 |
| `tb_fix_dlib_sizing_v2.il` | SKILL | 修复括号缺失与 `isN` 反转（`nch 2.0u / pch 4.0u, L=180n`） |
| `va_clk_stim.va` | Verilog-A | 非交叠两相时钟（`CLK/CLK1/CLK2` 及互补）+ M1 保护槽硬清零 + 三模激励（相干正弦 / 65 点阶梯斜坡 / M1 跨窗阶跃） |
| `va_cmfb_ideal.va` | Verilog-A | `tanh` 光滑限幅理想连续时间 CMFB，供 `SHA/AMPLIFIER1` 独立 DC + 3 环路 `STB` 起步 |
| `va_ref_pulse.va` | Verilog-A | 与 `CLK2` 同步的 `1.5 pC` 开关电容脉冲电流负载，供 `M1`/创新 M4 `100 pF` vs `1 µF` 纹波对照 |
| `va_adc_capture.va` | Verilog-A | `CLK2` 下降沿锁存残差与 4-bit 数字码并直出 CSV（免解析数 GB `.raw`） |
| `va_sar11_backend.va` | Verilog-A | 创新 M6 **11-bit SAR 行为级后端**（含 `1.2 pF` 负载与可选 $kT/C$ 噪声），无缝替换 `U8` 直出 14-bit 合成码 CSV |
| `tb_deck_v3.py` | Python 3 | 升级版网表修补器（`--fix-res-global` + `--fix-cap-csv` + 修正 `SHA/R66`） |
| `tb_bench_va.py` | Python 3 | 一键生成 `M1..M5` + `H2` 共 7 套 Spectre + Verilog-A 仿真台架（原生 `iprobe` + `ahdl_include`） |
| `tb_fft.py` | Python 3 | 纯标准库（无 `numpy`）基-2 FFT，输出 SNDR/SNR/SFDR/THD/HD2/HD3/ENOB 与 JSON 门禁 |
| `run_step02_stageM.sh` | Bash | 服务器端一键执行驱动（默认 `DRY_RUN=1` 预演，`DRY_RUN=0` 落盘并全跑 M1–M5） |

---

## 3. Linux 服务器（`mems`）操作步骤

```bash
# 1. 上传本文件夹至服务器（示例路径）
STEP02=/mnt/data/anqi/aq_pipeline/mypipe/document/tb/step02_stageM

# 2. 先以 DRY_RUN=1 预演（零修改 OA 库，先在网表层跑通全部修复 + M1..M5 仿真！）
DRY_RUN=1 bash "$STEP02/run_step02_stageM.sh"

# 3. 核对 log_s2v3_cap.txt / log_res_all.txt / log_m1..m5 后，将修复正式落盘至 mypipe2255_v1
DRY_RUN=0 bash "$STEP02/run_step02_stageM.sh"

# 4. Stage M5 通过后，一键跑创新 M6 my2255-Hybrid 14-bit 相干 FFT（先 256 点快跑，再 1024/4096 点）
DRY_RUN=0 RUN_H2=1 N_FFT=256  M_BIN=11 bash "$STEP02/run_step02_stageM.sh"
DRY_RUN=0 RUN_H2=1 N_FFT=1024 M_BIN=19 bash "$STEP02/run_step02_stageM.sh"
```

> **快速高带宽对照（可选）**：如想同时测试 `80 MS/s` 高速档与 `60 µA` 大偏置档，直接传参：
> `DRY_RUN=1 FS_HZ=80e6 IREF_UA=60.0 bash "$STEP02/run_step02_stageM.sh"`

---

## 4. 本步硬性退出门禁（全部达标才进入 Step 03）

| 门禁 | 量化验收标准 | 证据文件 |
|---|---|---|
| **G-S2v3** | `cap_audit_v3_2255_v1.csv` 0 缺失、0 颗 `< 4.0 µm`、`Stage-1 C45/C49` 单颗 `223.74 fF` × `m=4` = **`895.0 fF`**（$G_1 = 16 C_u / 4 C_u = 4.00$） | `cap_audit_v3_2255_v1.csv` |
| **G-M1** | `FLEXIBLE_REFERENCE` `I(VDD2) < 1.5 mA`、`VCM = 0.90 V ± 30 mV`、`-40..85°C` 漂移 `< 50 ppm/°C`、`REFH ≈ 1.15 V`、`REFL ≈ 0.65 V`、中点 `0.90 V ± 30 mV` | `log_m1_ref_dc_tran.txt` |
| **G-M2** | `BIAS1/BIAS2` `IREF` `5→60 µA` 单调线性、4 档 `ADJ10/ADJ11` 功耗缩放生效、0 SOA | `log_m2_bias_mode.txt` |
| **G-M3** | `SHA` 理想 CMFB 下 `VO_P ≈ VO_N ≈ 0.90 V`、`U2_VO_P/N > 0.65 V`（`M181/M242` 饱和导通）、`stb_dm` & `stb_cm` `PM ≥ 55°`、`DC Gain ≥ 60 dB`；挂真实 `CMFB` 后 `tran` 32 拍内锁定 `0.90 V ± 25 mV` | `log_m3_sha_stb3loop.txt`、`log_m3_sha_cmfb_tran.txt` |
| **G-M4** | `INPUT_SH` 自举 `HVCK1/2` 正常抬压、`M119/M117` 全幅线性跟踪、M1 保护槽后首拍残余误差 `< 5 mV`（再进一步微调至 `< 0.05 LSB14`） | `m4_ish_m1_capture.csv` |
| **G-M5** | `PIPELINED_ADC_STAGE1` 65 点残差曲线呈现清晰 16 段锯齿（无饱和削顶）、实测级间斜率 `G1 = 3.85–4.10`、单调编码、0 SOA | `stage1_65pt.csv` |
| **G-H2（进阶）** | `my2255-Hybrid` 14-bit（`va_sar11_backend` 替 `U8`）`10.88 MS/s` 相干 FFT：`ENOB ≥ 11.0 b`（未校）/ `≥ 12.2 b`（校准后）、`SFDR ≥ 78 dB` | `h2_hybrid14_fft.json` |
