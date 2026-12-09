> Codex 文档归档副本｜原路径：[mems_ctrl/04_step04_signoff_s1s5_2255_2217_20261209/README.md](<../../../../mems_ctrl/04_step04_signoff_s1s5_2255_2217_20261209/README.md>)
> 来源提交：`366bcbb88348`；源 SHA256：`ef9b867a0c7682c88b7dc4079991e8868c6bb21c2eceb0aeafa3456ed9882e0c`。历史结论须结合版本阅读。

# Step 04 · 签核级服务器操作手册与全晶体管电路包（Levels S1 → S5，2026-12-09）

> **目标**：在服务器 `mems`（DBH `1830an18ba` / IC618 / Spectre 21.1）上一次性闭环 Round-5 全部 5 项根因，并逐级完成 **S1（全单元）→ S2（混合 14b 动静态）→ S3（零 Verilog-A 全晶体管顶层 + 封装键合线功耗）→ S4（HRG 6.8 kHz 压电 TDM + I/Q 相位）→ S5（5 工艺角 PVT + 真实 `tran noise` + 200 次 Monte Carlo）** 原理图级签核验证。
> **关联设计报告与全管参数推导**：[`google_md/20_Step04_签核级服务器操作指南与全晶体管参数电路设计_S1至S5_20261209.md`](<../../../../google_md/20_Step04_签核级服务器操作指南与全晶体管参数电路设计_S1至S5_20261209.md>)
> **硬红线**：默认 `DRY_RUN=1`；绝不修改金色基准库（`mypipe2255 / mypipe2217 / LTC2255 / LTC2217`）；全面内嵌 Step-03 服务器实测回传修复（`B1–B9` 零复发）。

---

## 1. 本交付包文件清单（共 16 件，100% 自包含）

| 类别 | 文件 | 核心功能 |
|---|---|---|
| **晶体管级电路** (`1830an18ba`) | `step04_helpers.scs` | PDK `res_pp1_hsr_1k_pcell_0` 包装 + 封装键合线模型 `PKG_RAIL_180`（`2 nH / 0.2 Ω / 1 pF`） |
| | `ckt_bandgap_sub1v_180_v2.scs` | 亚 1 V Banba 带隙 + 修复 `2×` 镜像（`M_op L=2.0u`, `1.712 → ~0.48 mA`）Class-AB 缓冲器 + `r_ctat_l` 零温漂扫描 + `EN=0` 关断 |
| | `ckt_clk_gen_nonov_180.scs` | **全晶体管片上非重叠时钟 + 重叠 `CLK2` 发生器**（SR-NAND `t_dead≈1.8 ns` + `t_ovl≈1.2 ns` 对称覆盖 `CLK1` 双沿，零 Verilog-A） |
| | `ckt_sar11_full_180.scs` | **全晶体管自定时异步 11-bit SAR ADC**（5 V `B=S` 自举开关 + 精确 `C_brg=1.0323 Cu` 10b+1b 冗余分裂桥接 MIM CDAC + 双尾比较器 + 竞态清零 `SHIFT_CLK=VALID_B` 异步状态机） |
| **Verilog-A v3** | `va_clk_stim_v3.va` | 修复 `CLK2` 边沿重叠（`t_ovl=1.2 ns`）+ 新增双音 `stim_mode=3`（IMD3） |
| | `va_sar11_backend_v3.va` | 同时记录 `comb_d0` 与 `comb_d1`（自动对齐 `ENC1_2ND` 流水线半拍延迟），支持 `sigma_v=0`（供 `tran noise`） |
| | `va_xtor_bus_capture.va` | **纯被动零负载数字总线观测器**（供 S3 全晶体管顶层无损采集 4b+12b 数字码与 `DONE_OUT`） |
| | `va_cmfb_ideal_v3.va` | 阻尼理想 CMFB（`a_cm=4.0, f_p=20 MHz`），根治 S1-2a `722 MHz` 台架假象 |
| | `va_hrg_piezo_afe_src_v2.va` | 带 `24` 周期共模预热的 6.8 kHz 压电 TDM 源（驱动饱和 → 2 周期保护槽 → 64 周期 `phi=0.35 rad` 检测窗） |
| | `va_adc_capture_v2.va` | S1-3b / S4-1 通用同步采样捕获器 |
| **OA 与自动化** | `tb_fix_2255_step04_oa.il` | `mypipe2255_v1/SHA` 精调（`M171/M420 m=36` 降噪声；`M170/M178 L=500n m=18` 恢复 `AMP4` 增益并提 `PM≥62°`） |
| | `tb_export_netlists_step04.il` | 无头 OCEAN 导出 `mypipe2255_v1/Top` 与 `mypipe2217_b1/Top` 最新 OA 网表 |
| | `tb_signoff_step04.py` | 17+ 组 S1–S5 签核台架一键生成器（自动读取服务器真实 PDK 工艺角/MC section 名） |
| | `tb_post_signoff_step04.py` | 纯 Python S1–S5 加固签核评估器（抗绕回 `PM`、原生 `margin.stb`、前台权重校准 FFT、IMD3、INL/DNL、HRG I/Q 相位误差、PVT/MC 统计） |
| | `run_step04_signoff.sh` | 服务器一键总控脚本（兼容 `/tmp/step03_env.sh` 与 `tb_run.sh`，支持 `STAGES` 与 `ONLY` 粒度运行） |

---

## 2. 服务器上传与分阶段操作指南（严格按门禁推进）

### 阶段 0 · 上传与干跑校验（Dry-Run，不启动 Spectre）

将本目录整体同步至服务器：
```bash
TARGET_DIR="/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step04_signoff"
mkdir -p "${TARGET_DIR}"
# (从 Windows 同步本目录全部 16 个文件至 ${TARGET_DIR} 后执行)
cd "${TARGET_DIR}"
chmod +x run_step04_signoff.sh
python3 tb_post_signoff_step04.py --self-test
DRY_RUN=1 bash run_step04_signoff.sh
```
**确认点**：`SELF-TEST PASS` 且 `results/step04_signoff/benches/` 生成全部 `tb_s1_* .. tb_s5_*`（21 个 `.scs` 文件），无任何 Python/Syntax 报错。

---

### 阶段 S1 · OA 精调、重导双库网表与全单元签核（8 组台架）

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step04_signoff
DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" SPECTRE_MT=4 \
  nohup bash run_step04_signoff.sh > /tmp/step04_s1.log 2>&1 &
tail -f /tmp/step04_s1.log
```
**S1 必须全部通过的硬退出门禁**（见 `results/step04_signoff/SIGNOFF_REPORT_step04.md`）：
- `S1-1` Banba v2：`VCM=0.900±0.025 V`, `REFH=1.150±0.030 V`, `REFL=0.650±0.030 V`, **`I < 1.0 mA`**, **`TC < 35 ppm/°C`**（若标称 `29.0u` 非零温漂极值，取 `sw_rc` 扫描最优 `r_ctat_sw` 更新 `ckt_bandgap_sub1v_180_v2.scs` 1 行参数即可）, `PSRR @ 6.8 kHz < -55 dB`, `EN=0 < 5 µA`；
- `S1-2a/2b` SHA + SC CMFB：`A0 ≥ 85 dB`, `f_u ≥ 85 MHz`, **`PM ≥ 60°`**, `AMP3/AMP4` 均 `stable & PM ≥ 60°`, **`RTI < 40 µVrms`**；真 SC CMFB `I ≥ 200 µA`, 128 周期稳态 `VO_cm = 0.900±0.025 V`, 纹波 `< 25 mVpp`；
- `S1-3a/3b` `AMPLIFIER1` + `STAGE1`：`code4` **完整遍历 `0..15`（≥15 跳变）**，无中区死区（最大跳变间隔 `< 95 mV`），`|G1| ∈ [3.75, 4.10]`；
- `S1-4` 100% 晶体管 `SAR11_FULL_180`：**100% 周期 `DONE_OUT = 1`**（异步在半周期内收敛），17 点斜坡 `0` 非单调翻转，`0 SOA`；
- `S1-5a/5b` `mypipe2217_b1`：重导 OA 网表 `Gate G-Real` 0 错 / 0 SOA；`AMP4 @ 2.0 mA` `A0 ≥ 10 dB`, `f_u ≥ 150 MHz`。

---

### 阶段 S2 · 混合 14-bit 顶层动静态线性度签核（4 组台架，S1 全绿后运行）

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step04_signoff
DRY_RUN=0 STAGES="S2" SPECTRE_MT=4 SPECTRE_EXTRA="++aps" \
  nohup bash run_step04_signoff.sh > /tmp/step04_s2.log 2>&1 &
```
**S2 硬退出门禁**：
- `S2-1a` 中频 FFT（`467.5 kHz`, $N=256$）：前台校准后 **`ENOB ≥ 12.0 b, SFDR ≥ 82 dB`**；
- `S2-1b` 近奈奎斯特 FFT（`4.80 MHz`, $N=256$）：**`ENOB ≥ 11.5 b, SFDR ≥ 78 dB`**；
- `S2-2` 双音互调（`M1=11, M2=13`）：**`IMD3 ≤ -80 dBc`**；
- `S2-3` 257 点满量程斜坡：**`0` 非单调 / `0` 失码、`INL < 2.0 LSB14`**。

---

### 阶段 S3 + S4 · 全晶体管顶层（零 Verilog-A！）与 HRG 压电 TDM 闭环（3 组台架）

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step04_signoff
# 先用 S3_N=64 快速打通全晶体管链路，确认 DONE=100% & ENOB>=11.5b 后，再跑 S3_N=256 签核！
DRY_RUN=0 STAGES="S3 S4" S3_N=64 SPECTRE_MT=8 SPECTRE_EXTRA="++aps" \
  nohup bash run_step04_signoff.sh > /tmp/step04_s34.log 2>&1 &
```
**S3 + S4 硬退出门禁**：
- `S3-1` / `S3-2`（零行为时钟、零行为 SAR，含 `BYPASS` + `2 nH` 键合线）：`DONE_OUT = 100%`、校准后 **`ENOB ≥ 11.5 b`**、整芯平均功耗 **`≤ 15 mW`**、`0 SOA`；
- `S4-1` / `S4-2`（HRG 6.8 kHz 压电分窗）：驱动饱和 → 2 周期保护槽 → 首采残差 **`< 1.0 mV`**（折算全链路 `< 1 LSB14`），6.8 kHz I/Q 解调相位误差 **`< 0.05°`**。

---

### 阶段 S5 · 工艺角 PVT、真实瞬态噪声与 200 次 Monte Carlo（7 组台架）

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step04_signoff
DRY_RUN=0 STAGES="S5" MC_RUNS=200 SPECTRE_MT=8 SPECTRE_EXTRA="++aps" \
  nohup bash run_step04_signoff.sh > /tmp/step04_s5.log 2>&1 &
```
**S5 硬退出门禁**：
- `S5-1` 5 角 PVT（`TT/27/1.80`, `FF/-40/1.98`, `SS/85/1.62`, `FS`, `SF`）：全角 **`0 errors / 0 SOA`**、`Banba VCM ±40 mV`、`SHA PM ≥ 48°`、`SAR11 DONE_OUT = 100%`；
- `S5-2` Spectre 真实硅片瞬态噪声 FFT（`noisefmax=500M`, VA `sigma_v=0`）：**`ENOB ≥ 11.8 b, SFDR ≥ 78 dB`**；
- `S5-3` 200 次 Local+Global Monte Carlo：`Banba VCM 3σ < 3.0%`、良率 **`≥ 95%`**。

---

## 3. 结果回传清单

每跑完一个 Stage，将以下目录同步回本地 `G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step04_signoff\` 即可开展下一轮验收（无需回传 `/tmp/gate_s04` 大体积 `.tran` 波形）：
- `SIGNOFF_REPORT_step04.md`、`signoff_report_step04.json`、`bench_rc.txt`
- `log_*.txt`、`benches/*.csv`、`deck_2255v1_step04.scs`、`deck_2217_b1_step04.scs`
