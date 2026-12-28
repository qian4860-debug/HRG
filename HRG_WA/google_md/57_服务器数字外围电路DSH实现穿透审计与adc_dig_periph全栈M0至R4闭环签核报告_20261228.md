# 服务器数字外围电路（DSH 实现）穿透审计与 `HRG_WA/adc_dig_periph` 全栈 M0→R4 闭环签核报告

- **文档编号**：`google_md/57`
- **日期**：`2026-12-28`
- **对应需求**：
  1. **需求 A**：SSH 至 `anqi@192.168.1.3` 独立核查服务器中已有数字外围电路实现（DSH 侧 `/mnt/data/anqi/aq_pipeline/adc_dig_periph_build/`、`/home/anqi/workspace/anqi/dsh/adc_dig_periph/` 及本地镜像 `HRG_WA/DAC/adc_dig_periph/`，基线提交 `7120a7e`）是否正确；
  2. **需求 B**：严格按 [`google_md/55`](55_商用ADC手册外围数字块MATLAB建模与RTL编写全栈计划_LTC2217_LTC2255_20261227.md) 路线，在 **`HRG_WA/adc_dig_periph/`** 中建成并全量验真 Phase M0→M5 定点 MATLAB 模型、14 组冻结黄金向量与 Phase R0→R4 可综合 Verilog RTL，并在服务器隔离目录 `/home/anqi/workspace/anqi/google/adc_dig_periph_work/` 完成 Synopsys VCS + DC 180 nm + PrimeTime 多角 STA + Formality LEC + 180 nm 门级 VCS 仿真闭环。

---

## 一、总体裁决速览

1. **对服务器既有 DSH 数字电路实现（需求 A）的独立裁决：❌ 不能判定为“流片级正确”，存在 12 项已代码级/综合级实证的硬件与验证缺陷**（含 5 项会直接导致硅片功能失效或时序违例的 P0/P1 阻断项）：
   - 黄金模拟 OA 原库（`mypipe2255`、`mypipe2217`、`*_ALIB/DLIB`、`mypipe2255_v1`、`mypipe2217_b1`）确认 **100% 未被触碰**；
   - `B0` 温度计 Popcount、`B4` 饱和/格式、`B5` ABP+RAND、`B6` PN9/PN23 多项式、`B8` 状态机等基础功能正确；
   - **但存在 5 项严重硬件/硅片缺陷**：① DBH 180 nm `125 MHz (8.0 ns)` DC 综合 **FAIL**（`WNS = -0.39 ns / TNS = -7.22 ns / 31` 条违例），且 **`CHIP_ID=1 (LTC2217, 16b)` 从未跑过 DC 综合**；② `B7` 将组合 MUX+XOR 直接插在主时钟 `clk` 上触发 DC **`TIM-052` 非单调时钟网违例**且忽略 `CLKPHASE[0]`；③ **`B3` 后台 Sign-LMS 权重更新符号写反（`+delta_w`）**——建立在零信号玩具残差 `(w_true - w_hat)*s1` 上，接真实 ADC 信号即成正反馈发散，在 DSH 自身 `v05/v11` 向量中 `alpha` 已塌缩至 `0.0643 / 0.00195`；④ **`B2` Dither 端口在顶层全部悬空（`*_unused`）未引出至芯片模拟端**，且 `ua = lfsr31[27:24]` 与 `ub = lfsr31[30:27]` 共享 bit 27 破坏 TPDF 独立性；⑤ **`B9` Pin-Strap 上电 `REG_DITHER (0x05)` 漏置 `DITH_SUB_EN=1`**（`dith_pin=1` 时只注模拟抖动不减数字抖动，实测 SNR 暴跌 `>30 dB`）；
   - **以及 7 项结构/验证缺口**：直接照搬 3×112 B `RWRegPG2` 致 `u_b9` 暴涨至 `260.5k µm²`（占全芯 `68%`、`386,329 µm²`）却仅接出 8 字节并丢失 `0xFF` 原子提交 / 软复位 / `LUT_S1` / `W_SAR` / `clear_diag`；顶层向量 TB 12/12 全部走 `dbg_we` 后门（**0 次真实 SPI 事务**）且把粘滞 `dbg_override` 留在了生产 RTL 中；`LOW_LAT_EN`、`LUT_S1`、`D_OS` 死接为 0；`2255` 无故除以 2 致 14-bit 实整数输出白损 `-0.732 dB`；`MU_SHIFT` 仅覆 `k=4..15`；`adc_rx_prbs_chk` 无任意相自锁；缺 PrimeTime 多角 STA、缺 Formality LEC、缺门级仿真。

2. **对新建 `HRG_WA/adc_dig_periph/` 全栈交付（需求 B）的实测裁决：✅ M0→M5（MATLAB R2025a）与 R0→R4（Synopsys 全流程）100% 闭环通过**：
   - **MATLAB R2025a (`run_all_matlab.m`)**：`M0=1, M1=1, M2=1, M3=1, M4=1, M5=14 组 (93,384 拍) -> ALL_PASS=1`；
   - **Synopsys VCS RTL Scoreboard**：**4/4 全部 PASS（0 错）**，14 组黄金向量 **100% 经真实 4 线 SPI + `0x7F` 原子提交配置（零后门）**；
   - **Synopsys DC (DBH 180 nm SS 1.62 V / 125 °C)**：**3/3 目标全绿（`WNS=0.00 / TNS=0.00 / Viol=0 / Hold=0 / TIM-052=0`）**——`2255 @ 125 MHz` 面积仅 **`173,741.30 µm²`**（较 DSH **`386,329 µm²` 缩小 `2.22×`**），**`2217 @ 105 MHz` 与 `2217 @ 125 MHz` 双双零违例闭合**；
   - **Synopsys PrimeTime 多角 STA**：**6/6 全 MET**（三目标 SS Setup 全部 `0.00 MET`，FF Hold 全部 `+0.02 MET`）；
   - **Synopsys Formality RTL-vs-Gate LEC**：**3/3 全部 `Verification SUCCEEDED`**（`2255` `1,681/1,681`，`2217` `1,796/1,796`，`0` 未匹配、`0` 失败、`0` 中止）；
   - **DBH 180 nm 门级 VCS 仿真**：**3/3 网表全 PASS（`errors=0`）**。
   - **诚实未完成边界**：本机与服务器均未安装 Xilinx Vivado（已提供 [`artix7_ooc.tcl`](../adc_dig_periph/rtl/syn/artix7_ooc.tcl) 备就）；Phase R5（与 Pure-OA 模拟核 Cadence AMS 整芯混仿及版图后 PEX）留待下一阶段。

---

## 二、需求 A：服务器既有 DSH 数字电路实现穿透审计（12 项证据清单）

### 2.1 黄金模拟 OA 原库零污染核验

核查服务器 `/mnt/data/anqi/aq_pipeline/mypipe/` 下全部 8 座 Cadence OA 库最新文件修改时间，确认 DSH 与本轮操作均 **100% 零触碰**：

| OA 库名 | 最新文件时间戳 | 核验结论 |
|---|---|---|
| `mypipe2255` / `mypipe2255_ALIB` / `mypipe2255_DLIB` | `2026-12-02 04:39:36` / `05:43:25` / `03:47:59` | 未改动 ✔ |
| `mypipe2217` / `mypipe2217_ALIB` / `mypipe2217_DLIB` | `2026-12-02 04:38:00` / `05:43:25` / `08:18:57` | 未改动 ✔ |
| `mypipe2255_v1` / `mypipe2217_b1`（Step-23/24 签核库） | `2026-12-26 08:49:02` / `2026-12-26 14:03:48` | 未改动 ✔ |

### 2.2 12 项穿透审计缺陷明细（均锚定源码与报告证据）

| 编号 | 级别 | 模块 / 文件锚点 | 实证缺陷描述与物理/硅片后果 |
|---|---|---|---|
| **D1** | **P0** | `dc_2255_8p0ns/qor.rpt` & `adc_dec_weight_recomb.v` | **`125 MHz (8.0 ns)` 综合 FAIL 且漏综 `2217`**：`u_b1` 组合无寄存器（`seq_area = 0.000`），导致 `u_b0/sar_bits_out_reg → u_b1 → u_b2/sub_q_reg[31]` 串出 36 级逻辑，SS 角 `WNS = -0.39 ns / TNS = -7.22 ns / 31` 条违例；DSH 只能放宽至 `8.5 ns (117.65 MHz)`，且 **`CHIP_ID=1 (2217)` 从未综合**。 |
| **D2** | **P0** | `adc_out_if_formatter.v:78–80` | **主时钟路径组合门控违例（`TIM-052`）**：`base_clk = demux ? half_tog : clk; clkouta = base_clk ^ cfg_clkinv ^ cfg_clkphase[1]` 把组合 MUX+XOR 直接串入时钟网，DC 明确报 `TIM-052`（破坏 CTS 时钟树对称与占空比），且 `cfg_clkphase[0]`（90°/270°）被完全忽略。 |
| **D3** | **P0** | `adc_cal_lms_engine.v:69–82` & `adc_b3_cal_sign_lms.m:6–8,59` | **后台 Sign-LMS 符号写反 + 零信号玩具模型**：MATLAB 模型误写 `err = (w_true - w_hat)*s1`（缺少真实输入信号 `v_in` 且误差符号与实际 ADC `D_raw = v_in + (w_hat - w_true)*s1` 相反），进而将 RTL 权值更新写为 `+delta_w`——接入真实采样信号时形成**正反馈发散**且直接受 `v_in` 偏置；在 DSH 自身 `v05/v11` 回归向量中因未注入模拟抖动，`alpha` 分别塌缩至 `0.0643` 与 `0.00195`。 |
| **D4** | **P0** | `adc_dither_engine.v:48–49` & `pipe_adc_dig_top.v:142–144` | **Dither 模拟输出悬空 + LFSR 抽头重叠**：`d_new`、`dwa_code`、`dwa_therm` 在顶层仅接 `*_unused` 内部线，**未导出顶层端口给模拟 Dither Cap-DAC**（真实流片无法向 Stage-1 注入抖动）；且 `ua = lfsr31[27:24]` 与 `ub = lfsr31[30:27]` 共享第 27 位（`ua[3] === ub[0]`），破坏 TPDF 两路独立假设。 |
| **D5** | **P0** | `adc_cfg_spi_top.v:111` | **Pin-Strap `REG_DITHER` 致命位错**：`reset_byte(8'h05) = {6'b0, 1'b1, dpin}` 将 `[1]`（`DITH_TPDF`）置 1 但把 `[6]`（`DITH_SUB_EN`）写死为 0；引脚配置 `dith_pin=1` 时模拟端注入满幅抖动但数字端不减法抵消，芯片上电即导致 SNR 暴跌 `>30 dB`。 |
| **D6** | **P1** | `adc_cfg_spi_top.v` & `spi_202610acc_new/rwRegPG2.v` | **3× 面积膨胀 + 核心 SPI 特性丢失 + 后门残留**：整套照搬 `3×112 B` `RWRegPG2` 使 `u_b9` 膨胀至 `260.5k µm²`（占全芯 `68%`、`386,329 µm²`），却只接线 8 字节（`0x01–0x08`），反而丢掉了 `0xFF` 影子原子更新（跨异步 FIFO 逐字节写入存在多字节配置撕裂）、`0x00` 软复位、`0x10–0x4F` 权值/`LUT_S1` 编程与 `clear_diag`（`of_sticky` 永不清零）；生产 RTL 保留 `dbg_override` 粘滞后门，`tb_pipe_adc_dig_top.sv` 12 组向量 **0 次真实 SPI 写**；且 `nSck = ~spi_sclk` 衍生反相时钟与复位后 24 拍 `boot_intWEn` 存在早期 SPI 竞态。 |
| **D7** | **P1** | `pipe_adc_dig_top.v:67,133–134` | **核心功能死接为 0**：`cfg_low_lat_en` 未连接，`lut_flat(192'd0)` 与 `offset_q8(32'sd0)` 硬接常量 0，`W_SAR` 写死不可微调。 |
| **D8** | **P1** | `replay_spectre_oa_csv.m`（DSH M0） | **`2255` 实输出白损 `-0.732 dB`**：无必要地把 `2255` 码值除以 2（仅占 50% 满幅 `[-4164,+3610]`），并仅用舍入前浮点/Q8 口径判 PASS（`0.000 dB`），掩盖了真实 14-bit 输出 `-0.732 dB` 截断损失。 |
| **D9** | **P2** | `adc_cal_lms_engine.v` | **`MU_SHIFT` 范围失配**：步长仅支持 `k = 4..15`，缺少稳态精跟踪所需的 `k = 16..22`（稳态权值纹波过大）。 |
| **D10** | **P2** | `adc_rx_prbs_chk.v` | **PRBS 检查器无任意相自锁**：仅从复位固定初态比对，不能从 `data_in` 自装载种子，真实 FPGA 上板遇任意链路拍偏即永久误码。 |
| **D11** | **P2** | `results/rtl/`（DSH 侧） | **后端签核链路缺失**：无 `2217` 综合、无 PrimeTime 多角 STA（含 FF Hold）、无 Formality RTL-vs-Gate LEC、无门级网表 VCS 仿真；`check_post.rpt` 留有 `425` LINT-28 / `12` LINT-31 / `40` LINT-29。 |
| **D12** | **Info** | `B0/B4/B5/B6/B8` 基础块 | **肯定项（可取之处）**：黄金 OA 库零污染；`B0` 15b Popcount/纠泡、`B4` RNE 饱和/格式、`B5` ABP+RAND、`B6` PN9/PN23 多项式、`B8` 状态机转移与服务器 VCS/DC 工具环境搭建正确。 |

---

## 三、需求 B：`HRG_WA/adc_dig_periph` 全栈架构重塑与逐项根治

针对上述 D1–D11 全部缺陷，我们在 **`G:\学习资料\HRG\HRG_WA\adc_dig_periph\`** 独立重构交付完整工程，核心架构升级如下：

1. **真 125 MHz 流水线切分 + 层次化 4 输入 CSA 树（根治 D1 & 加速 Formality）**：
   - 将 `B1`（[`adc_dec_weight_recomb.v`](../adc_dig_periph/rtl/core/adc_dec_weight_recomb.v)）升级为 **1 拍寄存输出**，并用无乘法器 4 项移位加（`|s1| ≤ 15`）+ 5 个层次化 4 输入子块 `adc_b1_sum4` 组织 16 项求和（14 路可修调 `W_SAR + W_SAR_TRIM`、`D_OS`、16 项实时 `LUT_S1`）；
   - 将 `B3`（[`adc_cal_lms_engine.v`](../adc_dig_periph/rtl/core/adc_cal_lms_engine.v)）升级为 **2 级流水（Stage A 2-tap `e_hp2` 预滤寄存 + Stage B 移位更新）**；
   - 正常延迟精确补齐为 **`2255 = 5` 拍、`2217 = 7` 拍**，并在顶层真正接通 **`LOW_LAT_EN = 1` 3 拍低延迟直通模式**（供 `HRG_WA` 分时闭环使用，根治 D7）。
2. **100% CTS 干净输出接口（根治 D2）**：
   - [`adc_out_if_formatter.v`](../adc_dig_periph/rtl/core/adc_out_if_formatter.v) 彻底取消主时钟组合 MUX/XOR，`clkout_mode[1:0]`、`clkout_inv`、`clkout_phase[1:0]`、`dco_dly[3:0]` 与 `half_tog` 均作为纯同步控制/分频使能送出至物理时钟输出缓冲/模拟 DLL 宏（[`beh_io_pad_cmos_lvds.v`](../adc_dig_periph/rtl/beh_wrappers/beh_io_pad_cmos_lvds.v)），实现 **`TIM-052 = 0`** 且完整支持 4 相位 `0°/90°/180°/270°`。
3. **2-tap `e_hp2` 信号对消无偏双速 Sign-LMS（根治 D3 & D9）**：
   - 采用教材级二阶高通预滤波器 $e_{\text{hp2}}[n] = D_{\text{sub}}[n] - 2 D_{\text{sub}}[n-1] + D_{\text{sub}}[n-2]$ 抑制活信号主瓣对权值梯度的干扰，修正权值更新为真实负反馈：
     $$\hat{\alpha}[n+1] = \hat{\alpha}[n] + 2^{-k_\alpha} \operatorname{sgn}(e_{\text{hp2}}[n]) \cdot d[n-L], \qquad W_{\text{S1}}[n+1] = W_{\text{S1}}[n] - 2^{-k_g} \operatorname{clip}(e_{\text{hp2}}[n]) \cdot p_g[n-L]$$
   - 步长扩展至 `k = 8..23`（6-bit 双速 gear-shifting：前 16,384 拍粗收 `k-6`，稳态自动切细跟 `k`），支持 `CAL_FREEZE` 冻结零漂移与 SPI 重载 `W_S1`/`α`。
4. **独立抽头 31b LFSR + DWA + 顶层模拟 Dither 端口完整导出（根治 D4 & D5）**：
   - [`adc_dither_engine.v`](../adc_dig_periph/rtl/core/adc_dither_engine.v) 将 `ua = lfsr31[23:20]`、`ub = lfsr31[30:27]` 彻底不重叠分离（`|corr| = 0.00120`），并将 `dith_code_out[6:0]`、`dith_dwa_code[4:0]`、`dith_dwa_therm[14:0]` 与 `dith_pn_g_out[1:0]` 全部导出至 `pipe_adc_dig_top` 顶层端口；
   - [`adc_cfg_spi_top.v`](../adc_dig_periph/rtl/core/adc_cfg_spi_top.v) Pin-Strap 译码当 `dith_pin=1` 时同步置 `DITH_EN=1, DITH_TPDF=1, DITH_SUB_EN=1`。
5. **紧凑工业级 16-bit SPI + `0x7F` 原子影子 CDC 配置中心（根治 D6 & D7）**：
   - 覆盖完整 `0x00–0x7F` 寄存器空间（控制 `0x01–0x08`、`W1/D_OS/ALPHA/CAL_LOAD` `0x10–0x17`、14 路 `W_SAR_TRIM` `0x18–0x25`、16 项 `LUT_S1` `0x30–0x4F`、只读诊断 `0x50–0x5F`、`0x00[7]` 软复位与 `0x00[6]` 诊断清零、`0x7F` 原子影子提交），经 3-FF 翻转同步器一次性原子更新至 `adc_clk` 域（**零撕裂、零后门**），`u_b9` 面积由 `260.5k µm²` 骤降至 **`65.6k–68.6k µm²`（缩减 `3.9×`）**。
6. **真任意相自锁 FPGA 接收端 IP（根治 D10）**：
   - [`adc_rx_prbs_chk.v`](../adc_dig_periph/rtl/rx_fpga/adc_rx_prbs_chk.v) 直接从输入字低 9/23 位按并行步进方程自动装载种子，连续 4 拍零误码即宣告 `locked=1`，支持任意链路相位偏置与注错重锁。

---

## 四、Phase M0 → M5 MATLAB R2025a 定点验证实测结果

在本地 **MATLAB R2025a** 一键运行 `run_all_matlab.m` 全部通过（[`results/matlab_summary.json`](../adc_dig_periph/results/matlab_summary.json)）：`m0_pass=true, m1_pass=true, m2_pass=true, m3_pass=true, m4_pass=true, m5_count=14 (93,384 cycles), all_pass=true`。

### 4.1 Phase M0：16 份真实 Step-23/24 Pure-OA CSV 回放（消除 `2255` 截断损失）

- 取消 `2255` 无意义 `/2` 缩放并将 `D_OS = +554.0` 精确居中至 14-bit 满幅（`[-7775, +7774]`，`0` 饱和）：
  - **`oa23_2255_s3_1_core.csv`**（256 拍）：`Q8` 与 **14-bit 实际芯片整数输出**完全一致——`SINAD = 70.8016 dB`（`Δ = 0.0000 dB`，彻底根除 DSH `-0.732 dB` 损失！）、`SFDR = 79.6776 dBc`、`maxDiff = 0.0000 LSB`、`sat = 0`；
  - **`oa23_2255_s3_2_qfn32.csv`**（256 拍）：`SINAD = 70.9291 dB`、`SFDR = 80.9474 dBc`、`Δ = 0.0000 dB`、`sat = 0`；
  - **`oa24_2217_01_5m_64pt.csv`**（64 拍）：`Q8` `SINAD = 79.9349 dB (Δ = 2.71×10⁻⁷ dB)`、`SFDR = 87.8955 dBc`；**16-bit 整数输出** `SINAD = 80.2030 dB`、`SFDR = 87.9800 dBc`、`maxDiff = 0.4693 LSB`、`sat = 0`；
  - 全部 16/16 份 Step-23/24 真实 OA CSV 规范逆映射重组均零报错通过（完整记录见 [`results/m0_oa_replay.json`](../adc_dig_periph/results/m0_oa_replay.json)）。

### 4.2 Phase M1：减法抖动（`B2`）定量指标（65,536 点相干 FFT）

| 激励电平 | 模式 | `SINAD (dB)` | `SFDR (dBc)` | `SFDR (dBFS)` | `ΔSFDR (dB)` | 噪底抬升 `(dB)` | 门禁 |
|---|---|---:|---:|---:|---:|---:|---|
| `-25 dBFS` | `OFF` | `55.60` | `73.30` | `100.82` | `0.00` | `0.000` | 基线 |
| `-25 dBFS` | `Uniform` | `55.44` | `82.40` | `109.92` | `+9.10` | `+0.258` | PASS |
| `-25 dBFS` | `TPDF` | `55.30` | `87.70` | `115.22` | **`+14.40`** | `+0.398` | PASS |
| **`-25 dBFS`** | **`TPDF + DWA`** | `55.25` | **`87.26`** | **`114.78`** | **`+13.96`** | **`+0.448 (<0.5)`** | **PASS** |
| `-1 dBFS` | `TPDF + DWA` | `79.18` | `97.35` | `100.88` | `+1.68` | **`+0.069`** | **PASS** |

- **1 阶 DWA 独立失配整形**：对 `1.5%` 失配 Dither Cap-DAC，低频段（`DC..Fs/32`）失配噪声由 `-11.43 dB` 压至 `-21.60 dB`（**`+10.17 dB`** 抑制）；
- **31b Galois LFSR 统计独立性**：`65,536/65,536` 唯一状态，不重叠抽头 `|corr(ua, ub)| = 0.00120`（详见 [`results/m1_dither.json`](../adc_dig_periph/results/m1_dither.json)）。

### 4.3 Phase M2：2-tap `e_hp2` 后台 Sign-LMS 与前台 LUT（`B3`，200,000 拍活信号）

| 活信号工况（含 `±1.5%` 级间增益失配 `±25.53 LSB`） | 校前 `SINAD / SFDR` | 校后 `SINAD / SFDR` | `W1` 残余误差 `(LSB)` | 结论 |
|---|---|---|---:|---|
| 正弦 `-2 dBFS (+1.5%)` | `52.88 dB / 66.75 dBc` | **`79.07 dB / 94.71 dBc`**（`+26.2 / +28.0 dB`） | `+0.511` | **PASS** |
| 正弦 `-2 dBFS (-1.5%)` | `53.14 dB / 67.08 dBc` | **`79.72 dB / 94.70 dBc`**（`+26.6 / +27.6 dB`） | `+0.351` | **PASS** |
| 双音 IMD3 `(+1.5%)` | `36.27 dB` | **`65.74 dB`**（`+29.5 dB`） | `+0.930` | **PASS** |
| `HRG_WA` 6.8 kHz 载波 + DC `(+1.5%)` | `50.33 dB / 65.67 dBc` | **`77.82 dB / 104.45 dBc`**（`+27.5 / +38.8 dB`） | `+0.274` | **PASS** |
| 独立 `α` 收敛（初值 `0.75 / 0.90 / 1.10`） | 最大初差 `0.250` | **`0.99889 / 0.99930 / 0.99947`** | `err ≤ 1.11×10⁻³` | **PASS** |
| `CAL_FREEZE = 1` 冻结检查 | `W1=1701.90625, α=0.95001` | 32,768 拍零变动 | **`0.00000`** | **PASS** |
| 前台 16 项 `LUT_S1` 电容失配修调 | `73.75 dB / 81.58 dBc` | **`82.09 dB / 100.16 dBc`**（**`+18.58 dB`** SFDR） | — | **PASS** |

### 4.4 Phase M3 / M4 / M5：EMI 抑制、接口验证与 14 组黄金向量

- **M3 (`B5`)**：`65,536 × 4` 模式加解扰 **`0` 错**；中轨 `0x7FFF↔0x8000` 翻转净不平衡 **`14 → 2`（`7.0×` 压降）**；`-40 dBFS` `ABP` 降 `maxCM` `13→5`、`ABP+RAND` 抑杂散 **`+12.48 dB`**；`-1 dBFS` `RAND` **`+15.30 dB`** / `ABP+RAND` **`+15.06 dB`**（[`results/m3_emi.json`](../adc_dig_periph/results/m3_emi.json)）。
- **M4 (`B4/B6/B7/B8/B9`)**：全部真值表与时序断言 100% 通过——PN9 周期严格 `511`、PN23 正确展开、Demux 奇偶拍无错、Sleep/Nap/Wake/DCS/`GYRO_WIN` 4 拍快醒通过、64 态 Pin-Strap 全过、精确延迟 `2255=5 / 2217=7 / LOW_LAT_EN=3`（[`results/m4_interface.json`](../adc_dig_periph/results/m4_interface.json)）。
- **M5（14 组黄金向量）**：固化 `v01..v14` 共 **93,384 拍**（含 2 组真实 OA CSV、活信号 65k 拍 `W1` 联合 LMS 轨迹、动态 `LUT_S1`/`W_SAR_TRIM`、气泡/超时诊断计数、双芯 3 拍低延迟旁路），全部配真实 4 线 SPI 配置脚本 `.cfg.hex` 与 SHA-256（[`vectors/regression/manifest.json`](../adc_dig_periph/vectors/regression/manifest.json)）。

---

## 五、Phase R0 → R4 服务器 ASIC 签核全流程实测与与 DSH 横向对比

全部服务器回归运行于隔离沙箱 `/home/anqi/workspace/anqi/google/adc_dig_periph_work/`，一键脚本 [`rtl/tb/run_server_signoff.sh`](../adc_dig_periph/rtl/tb/run_server_signoff.sh) 在 **5 分 32 秒**内完成全部 5 大阶段一致化验证，零手工干预、零报错退出（`rc=0`，完整机读汇总见 [`results/rtl/server_signoff_summary.json`](../adc_dig_periph/results/rtl/server_signoff_summary.json)）。

### 5.1 本次 `HRG_WA/adc_dig_periph` vs 服务器既有 DSH 实现全面对比

| 指标 / 维度 | DSH 既有实现（`DAC/adc_dig_periph`） | **本次 `HRG_WA/adc_dig_periph`（签核版）** | 改进幅度 / 结论 |
|---|---|---|---|
| **DC 180 nm `2255 @ 125 MHz (8.0 ns)`** | **FAIL**（`WNS = -0.39 ns / TNS = -7.22 ns / 31` 违例） | **PASS（`WNS = 0.00 / TNS = 0.00 / 0` 违例，关键路径 `7.59 ns`）** | 首次闭合 125 MHz 硬门槛 |
| **DC 180 nm `2217 @ 105 MHz (9.52 ns)`** | **未综合（缺失）** | **PASS（`WNS = 0.00 / 0` 违例，关键路径 `9.13 ns`，`192,677 µm²`）** | 补齐 16-bit 主芯片签核 |
| **DC 180 nm `2217 @ 125 MHz (8.0 ns)`** | **未综合（缺失）** | **PASS（`WNS = 0.00 / 0` 违例，关键路径 `7.60 ns`，`191,896 µm²`）** | 具备 `+19%` 频率余量 |
| **`2255` 芯片总面积 (`µm²`) / `u_b9` 占比** | `386,328.86`（`u_b9 = 260.5k, 68%`） | **`173,741.30`**（`u_b9 = 65.6k, 37.8%`） | **整芯缩减 `2.22×`，`u_b9` 缩减 `3.97×`** |
| **DC 时钟树安全（`TIM-052`）** | 存在 `TIM-052`（主时钟直串 MUX+XOR） | **`0` 条 `TIM-052`（全部 3 目标）** | 100% CTS 干净 |
| **PrimeTime 多角 STA（SS Setup + FF Hold）** | **未运行** | **6/6 全 MET**（SS `0.00 MET`，FF Hold `+0.02 MET`） | 补齐跨角建立/保持签核 |
| **Formality RTL-vs-Gate 形式等价性 (LEC)** | **未运行** | **3/3 `Verification SUCCEEDED`**（`1,681/1,681`、`1,796/1,796`，`0` 错） | 数学级证明综合零逻辑偏差 |
| **DBH 180 nm 门级网表 VCS 仿真** | **未运行** | **3/3 网表全 PASS（`0` 错）**（`2255` 2,841 拍、`2217`×2 4,968 拍） | 实库 stdcell 网表功能闭环 |
| **顶层黄金向量配置通道** | 12 向量全走 `dbg_we` 后门（0 次真实 SPI） | **14 向量（93,384 拍）100% 走真实 4 线 SPI + `0x7F` 原子提交（零后门）** | 真硬件接口 0-LSB 闭环 |
| **后台 Sign-LMS 算法正确性** | 符号写反（活信号发散）、`alpha` 塌缩 | 2-tap `e_hp2` 无偏负反馈：活信号 `SINAD +26~29 dB`、`W1` 实追踪 `1701.9→1727.1` | 真实信号下稳定收敛 |
| **`B2` 模拟 Dither 接口 & Pin-Strap** | 顶层悬空 `*_unused` + `DITH_SUB_EN=0` 致命错 | 全端口导出 + 不重叠 LFSR + Pin-Strap 自动置 `DITH_SUB_EN=1` | 消除实片 30 dB 事故 |
| **`LUT_S1` / `W_SAR_TRIM` / `D_OS` / `LOW_LAT_EN`** | 全部死接为 0 / 未连接 | 全部经 SPI 可编程实时生效（`v04/v06/v09/v14` 全覆盖验证） | 完整落地报告 55 规格 |
| **FPGA 接收端 PRBS 检查器** | 仅复位固定种子，任意偏置永久误码 | **任意相自锁**（PN9 4 偏置+注错重锁 / PN23 中途 `off=137` 自锁 100k 拍 0 错） | 可直接上板回环测试 |

### 5.2 三目标综合层级面积与网表 SHA-256 追溯表

| 目标网表 | `.syn.v` SHA-256（服务器留存） | 总面积 (`µm²`) | `u_b0` | `u_b1` | `u_b2` | `u_b3` | `u_b4–b8` | `u_b9` | Formality |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| `dc_2255_8p0ns` | `1852b3cd...6a4c30c` (`741 KB`) | `173,741.3` | `2,503` | `33,020` | `27,291` | `31,185` | `13,059` | `65,632` | **SUCCEEDED** (`1,681/1,681`, `17 s`) |
| `dc_2217_9p52ns` | `9eb8e783...89af7a9` (`780 KB`) | `192,677.1` | `5,552` | `38,844` | `31,923` | `31,082` | `14,056` | `68,266` | **SUCCEEDED** (`1,796/1,796`, `17 s`) |
| `dc_2217_8p0ns` | `2ca12c98...fdb6ba` (`802 KB`) | `191,895.6` | `5,644` | `41,210` | `27,308` | `31,848` | `14,161` | `68,600` | **SUCCEEDED** (`1,796/1,796`, `20 s`) |

> **关于 Formality LEC 排错记录**：首轮 Formality 出现 `39(0)` / `7(0)` 未匹配点与 `20` 失败点，根因为 `dbh180_dc.tcl` 曾以 `-parameters` 生成 `pipe_adc_dig_top_CHIP_ID0` 再 `rename_design` 导致 SVF 顶层名不匹配且未开 `synopsys_auto_setup true`；修复后 `1,681/1,681` 全匹配但 `u_b1` 17 项平铺加法树跨 DC `L-2016` / FM `O-2018` 版本触发 2 条 `DP_OP` 指导拒收。通过在 [`adc_dec_weight_recomb.v`](../adc_dig_periph/rtl/core/adc_dec_weight_recomb.v) 中按 4 输入层次化子块 `adc_b1_sum4` 组织加法树（零逻辑改动）并启用 8 核 Formality，全部 3 目标在 **17–20 秒**内达成 100% `Verification SUCCEEDED`（`0` 未匹配、`0` 失败、`0` 中止）。

---

## 六、诚实边界与下一步 Phase R5 衔接路线

1. **FPGA Vivado 综合现状**：本机与服务器 `anqi@192.168.1.3` 均未安装 Xilinx Vivado，因此未产出 Artix-7 实际网表报告；已备妥 [`adc_dig_periph/rtl/syn/artix7_ooc.tcl`](../adc_dig_periph/rtl/syn/artix7_ooc.tcl)，部署到含 Vivado 的主机可直接运行 OOC 综合与 `xsim` 复测。
2. **Phase R5（下一阶段整芯混仿与物理后端）**：
   - 将本轮签核通过的 `pipe_adc_dig_top`（`CHIP_ID=0/1`）封装入 `mems_ctrl/25`，与已通过 41/41 零 SOA 签核的 `mypipe2255_v1/Top_Signoff`、`mypipe2217_b1/Top_Signoff` 在 Cadence AMS 中开展数模混合整芯联调（含模拟 Dither Cap-DAC 电容阵与 4 电平窗口比较器/LVDS Pad 物理宏）；
   - 将服务器已签核的 180 nm 门级网表 `pipe_adc_dig_top.syn.v` 导入数字后端 APR（布局布线、真实 CTS、寄生反标 SDF 后仿与最终版图合封）。
