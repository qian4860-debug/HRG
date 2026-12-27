# LTC2255 / LTC2217 商用 ADC 外围数字块实施包

本目录是 `google_md/55` 全栈计划的可执行落地版本。按用户“MATLAB 仿真在 HRG_WA 的
DAC 文件夹中进行”的要求，工程根目录放在 `HRG_WA/DAC/adc_dig_periph/`，并在
`/home/anqi/workspace/anqi/dsh/adc_dig_periph/` 保留服务器镜像；RTL 编译、VCS 前仿与
DC 综合实际在 `/home/anqi/workspace/aq_pipeline/adc_dig_periph_build/` 进行。

## 1. 已完成的交付

| 层 | 内容 | 状态 |
|---|---|---|
| MATLAB 核心 | `core/` 下 B0–B9 定点/行为模型，31-bit LFSR、TPDF、DWA、Q16.16 守卫 Sign-LMS、RNE/OF、ABP/RAND、PN9/PN23、电源 FSM、Pin-Strap | 完成并通过 R2025a 全套脚本 |
| 真实 OA 回放 | 16 份本地 Step-23/24 CSV 已归档到 `vectors/oa_real/`；主门禁 2255 256 点、2217 64 点 | **PASS**，Q16.8 与浮点基线一致 |
| 指标评估 | `metrics/`：FFT SINAD/SFDR/THD/ENOB、直方图 INL/DNL、一阶 SSN 翻转替代模型 | 完成 |
| 黄金向量 | 12 组 `{cfg,in,exp}.hex`、manifest 与 SHA-256 | **冻结**，共 219,264 个采样点 |
| 可综合 RTL | `rtl/core/` 十大模块 + `pipe_adc_dig_top`，`rtl/rx_fpga/` 解扰与 PN 检查器 | 完成；VCS O-2018.09-SP2 无编译 Error |
| 前仿 | 12 组顶层 scoreboard、RX 回环/穷举、SPI CDC 1000 次、B8/B7 定向 | **全部 PASS** |
| DC 180 nm | DBH 1830an18ba SS 1.62 V/125 ℃，125 MHz 目标，含202610acc新版SPI栈 | **接近但未完全达标**：8 ns WNS −0.39 ns；8.5 ns周期（117.6 MHz）WNS/TNS=0，无违例 |
| Artix-7 / Vivado 2025.1 | 本机与服务器均未安装 Vivado | **未执行**，不能给出 Artix-7 签核结论 |
| Cadence AMS 整芯联调 R5 | 未修改或占用黄金 OA 库；本轮未执行 AMS 全芯仿真 | **未执行** |

## 2. 目录

```text
adc_dig_periph/
├── README.md
├── docs/                    # 寄存器、向量协议、限制与签核记录
├── matlab/
│   ├── core/                # B0–B9 与配置/SA R↔原始位规范桥
│   ├── metrics/             # IEEE-1241 风格 FFT、直方图、SSN surrogate
│   ├── run_all_matlab.m     # M0–M5 一键
│   ├── replay_spectre_oa_csv.m
│   └── run_phase_m1..m5_*.m
├── vectors/
│   ├── oa_real/             # 本地真实 Step-23/24 OA CSV 归档副本
│   └── regression/          # 12 组 cfg/in/exp .hex + manifest.json
├── rtl/
│   ├── inc/adc_dig_params.vh
│   ├── core/                # 10 模块 + 参数化顶层
│   ├── rx_fpga/             # descrambler + PN checker
│   ├── tb/                  # 五个测试平台（含上游新版SPI原测试）+ run_vcs_all.sh
│   └── syn/                 # DC Tcl / SDC
└── results/                 # M0–M5 JSON、VCS 日志、DC 报告与原始 QoR
```

## 3. 复现

本机：

```powershell
& 'G:\matlab\bin\matlab.exe' -batch "addpath('G:/HRG_WA/DAC/adc_dig_periph/matlab'); s=run_all_matlab(true);"
```

服务器（需要 VCS/DC 环境；`env.sh` 由既有 dsh 工作区提供）：

```bash
source /home/anqi/workspace/anqi/dsh/env.sh
B=/home/anqi/workspace/aq_pipeline/adc_dig_periph_build
bash $B/src/tb/run_vcs_all.sh $B/work_final
# DC 125 MHz（失败记录）与 8.5 ns（闭合记录）分别见 results/rtl/dc_2255_8p0ns、dc_2255_8p5ns
```

## 4. 关键实现口径（与计划文字的差异均在此显式记录）

1. **真实 OA CSV 只有压缩后的 `s1_k / code_s1_now / sar_w`**。原始 15 位温度计与 12/14 位 SAR
   总线未随 CSV 归档，因此 M0 用“规范逆映射”把加权和还原为合法原始位（双同权桥接位之一
   按需置位），再走 B0/B1。RTL 的 B0 接口仍是完整原始 `s1_therm[14:0]` / `sar_bits[13:0]`。
   M0 是数据级等价回放，不声称恢复了当时未保存的逐位气泡事件。
2. **2255 OA 实际 Stage-1 权重是 553.5、SAR 带 0.5 缩放**（1107/2），2217 是
    `3403.8126/2=1701.9063`。`adc_defaults.m` 使用实测 `r_opt`，不用计划早期名义 2048。
3. **B1 W1 用 Q16.16 内部守卫 8 位**，顶层读回/计划口径仍是 Q16.8。W1×s1 已改成 4 项移位加，
   14 项 SAR 和 LUT/offset 用平衡加法树；B2 的 `alpha×d_use` 也用符号-幅度移位加。没有 DSP
   乘法器，同时把 180 nm 关键路径从 22.26 ns 降到 8.13 ns。
4. **抖动码单位为 quarter-LSB**：`D = d_new/4` LSB；TPDF 为两路 4-bit 均匀奇数和（−30…30）。
   每有效采样推进 LFSR **8 步**，取 `state[27:24]` 与 `state[30:27]` 两个非邻近 nibble。
   因 `gcd(8,2^31−1)=1`，采样周期仍为 2^31−1 ≈20.45 s @105 MSPS。减法
   `floor(alpha_q16*d_use/1024)`；`d_use` 对齐延迟 2 拍。`DITH_AMP[1:0]` 做对称截断。
5. **Sign-LMS 权重更新符号修正**：按本工程 `raw = W*s1 + residual` 口径使用
   `W1 += μ·err·sgn(s1)`；计划正文的减号会发散。仅当 `|s1|>1`、误差在钳位门内且未冻结时
   更新；右移用向零截断而非算术下取整，消除负侧单边漂移。`MU_SHIFT` 为 4-bit，故 RTL
   实际范围 4…15（计划另写 12…22，但寄存器位宽只有 4-bit）。`cal_count` 在 0xFFFF 饱和，
   防止 65536 后重新触发 gear-fast。
6. **RNE 通过项是 Q16.8 域**。M0 门禁：2255/2217 的固定 Q16.8 与浮点基线 SINAD/SFDR 差
   ≈0、最大码差 ≤0.0008 LSB。若把结果再 RNE 成最终 14/16-bit 整数码，2255 SINAD 会从
   70.805 变 70.073 dB（−0.732 dB）、2217 从 79.936 变 80.204 dB（+0.268 dB），最大码差
   0.5/0.469 LSB。这一最终量化损失没有隐藏。
7. **B9 SPI 已改用用户指定的 202610acc `3channels_newspi` 新版本**：
   `rtl/core/spi_202610acc_new/` 原样引入2026-11-11 的 `spiRegSlave.v`（新
   `readOutByteCnt[3:0]`/112-bit MSB-aligned readout 修正）、`rwRegPG2.v` 及
   `AsyncFifo/FIFO_TPRAM/WCtrl/RCtrl`，并直接实例化，不再使用本项目旧自写 SPI 的
   `0xFF`/7-bit别名或旧 8-bit地址帧。新协议为 `burstMode=0` 的2字节帧
   `{RW,ADDR[6:0]}+数据/读回`，3×112-byte页、0x70页选、0x71–0x7F直接 RO；
   写通过 `RWRegPG2` 异步FIFO跨到 `adc_clk`，读为 `rwRegData`，**逐字节提交、不再有
   多字节原子 shadow transfer**。Pin-Strap 默认由复位后内部写口装入 page0 的
   ADC配置字节1…8；顶层 `dbg_we/addr/wdata` 是仅向量测试用的粘滞 overlay，不替代 SPI。
   详见 `docs/REGISTER_MAP.md` 与 vendored SPI 来源/SHA-256说明。
8. **B8**：复位直接进入 `ST_WAKE` 并装 `WAKE_SLEEP_CLKS`；向量 TB 用参数覆盖成 4 拍启动。
   `GYRO_WIN_MODE & win_gate_in` 与 SHDN Nap 共用 ST_NAP（保 BG），退出后 Wake 完成并产生
   一拍 `pipe_clr`；顶级有效流水在 `pipe_clr` 时清空，但保留校准系数。
9. **B7**：Full CMOS / 1:2 Demux CMOS（DA 偶、DB 奇，半速互补 clock）/ LP-LVDS / Std-LVDS
   数字控制 / DDR_EN 2:1 预驱就绪；真正的 43 Ω、3.5/1.75 mA Pad、可调 90°/270° 相位线
   属模拟宏。数字 `clkout` 仅实现 0°/180° 反相与 Demux 半频，`clkphase[0]`/`dco_dly`
   只作为模拟控制输出，不声称数字域完成正交移相。
10. **未落地的计划项**：`LOW_LAT_EN` 仅有寄存器位，无 2–3 拍低延迟旁路；B3 只自动更新
    `alpha_q16` 与 W1，LUT_S1 16 项有 B1 输入端口但顶层 tie 0，没有前台拟合/写回引擎；
    物理模拟宏、真实 Dither DAC 电容失配、PVT 后仿、版图、机台实测未做。

## 5. 核心结果

- **M0**：2255 fixed/float SINAD 70.8050/70.8050 dB，SFDR 79.6776/79.6776 dBc，最大
  Q16.8 差 0 LSB；2217 SINAD 79.9356/79.9356 dB，SFDR 87.8955/87.8955 dBc，最大差
  0.00075 LSB。两组 PASS。
- **M1（行为级，非晶体管失配）**：16-bit 理想 RNE 量化器 + 真实 B2 序列，−25 dBFS、
  65536 点、bin1001，TPDF amp3 使 SFDR 99.231→107.591 dBc（**+8.36 dB**），SNDR
  73.059→73.081 dB（噪底未抬升）。Uniform 仅 +4.56 dB；−20 dBFS TPDF +6.81 dB，
  −1 dBFS +4.92 dB。DWA 的 thermometer 数、指针递增不变量全通过；它不改变数字数据，
  因此不声称此行为模型测到了 DWA 对模拟电容失配的收益。LFSR 首 65536 状态全唯一，
  TPDF 码 FFT 最大 bin/均值 10.94，单 bin 占总非直流能量 −37.77 dB，无离散大线。
- **M2（残余误差域）**：alpha 从 0.75/0.90/1.10 均在 <1000 拍内到 1.000000；W1 ±1.5%
  漂移的稳态误差 0.00189 LSB（目标<0.05）。联合 +1.5% W1 与 −5% alpha 时，后台校准把
  残余 RMS 6.018→0.0149 LSB，残余功率降 52.12 dB；只前台/冻结不降。M2 是系数/残余
  行为模型，不是完整 OA 晶体管后台收敛仿真。
- **M3（一阶 SSN 替代模型，非封装提取）**：16-bit 全 65,536 码 ×4 模式编解码 0 误码。
  0x7FFF→0x8000 共翻 16 位，同向不平衡由 14 降到 2（7.00×）；−40 dBFS 正弦差分反馈
  频谱相对 OFF 的最大杂散抑制：ABP 23.76 dB、RAND 66.11 dB、ABP+RAND 46.09 dB；
  −1 dBFS 分别为 7.55/21.20/32.64 dB。注意 −40 dB 全正弦的峰值同向不平衡仅 13→4
  （3.25×），未达 6×；“7×”只对上述中轨最坏跳变成立。
- **M4**：RNE tie/过欠饱和/格式切换全通过；PN9 bit period 511、PN23 8,388,607；B6 全模式
  与 B7 Demux/LVDS 定向通过；B8 Wake/Nap/DCS/Gyro + pipeline clear 全通过；Pin-Strap
  16/16。B9 新 SPI 回归：1000 trials、8000字节写、1000次读回、boot/byte/transient/read/page
  错误全0；上游原版 `tb_spi_frame` N=3/2/1 的 readoutByteCnt=14/11/8 计33字节全过。
- **M5/RTL**：12/12 顶层向量 **219,264 样本 0 误码、0 额外 valid**，2255 首有效在输入后
  第 5 拍（c=4），2217 第 7 拍（c=6）。5 个 VCS 回归全 PASS，见
  `results/rtl/vcs_final/summary.txt`。长向量 `v11_2217_lms_alpha_200k` 包含 200,000 拍
  真实 B2/B3 循环，RTL 末态 alpha=0.001953、w1=1701.90625 与 MATLAB 一致。

## 6. 180 nm 综合与时序（Synopsys DC，DBH 1830an18ba SS 1.62 V/125 ℃）

| 约束 | WNS / TNS（adc_clk） | Hold | 面积（μm²） | 单元数/Latch |
|---|---|---|---|---|
| 8.0 ns（125 MHz）目标 | **−0.39 ns / −7.22 ns，31条违例路径** | 0 | 386,329 | 17603 leaf / 3711 FF / 无 Latch 报错 |
| 8.5 ns（117.65 MHz） | **0.00 ns / 0.00 ns，无违例** | 0 | 383,304 | 17360 leaf / 3711 FF |

结论：RTL 逻辑正确性门禁达成；**125 MHz 时序门禁差 0.39 ns 未达成**，不能报告
“125 MHz 正 WNS”。当前网表在 117.6 MHz 约束下无约束违例，覆盖 105 MSPS 采样率但
不是 125 MSPS。采用202610acc新版SPI栈后面积 **0.383 mm²**，明显大于旧自写SPI时的
0.228 mm²与计划初估；其中 `u_b9` 约260.5k μm²（68%），其 `RWRegPG2`三页
3×112×8位寄存器文件约243.2k μm²（63.4%），包含异步FIFO BRAM。这是原样采用新版
SPI的实测代价，不是最终优化/版图后面积。未做 Vivado Artix-7 OOC、未做布局布线/后仿、未做
2217 参数单独综合，也没有功耗签核数字（计划中的 mW/kGE 仍是早期估算）。

## 7. 结论

本轮完成的是 **MATLAB M0–M5 全套可复现实现 + RTL R0–R3 功能全量回归 + R4 的
Synopsys 180 nm 综合/时序试签核**。R4 的 125 MHz/Artix-7 目标与 R5 Cadence AMS
整芯联调未完成；M1/M2/M3 的部分定量结论来自行为/残余误差/一阶 SSN 模型，不能替代
晶体管级失配、IBIS 封装或全芯后仿证据。详见 `docs/IMPLEMENTATION_STATUS.md`。
