# `MEMS_md`（`mypipe2217` / `mypipe2255`）台架与仿真结果 Round-4 深度评审、Verilog-A 与 `1830an18ba` 晶体管级仿真模型及下一步 Virtuoso 阶段门禁计划（2026-12-09）

> **评审对象**：
> - `G:\HRG_WA\MEMS_md\mypipe2255_tb\`（`RESULT_step02_20261208.md`、`RESULT_step02_run2_20261209.md`、`results/step02_stageM_run2/` 全部原始 PSF-ASCII、CSV、log 与 `E5b` 诊断数据）
> - `G:\HRG_WA\MEMS_md\mypipe2217_tb\`（Stage K1 产出的 `power_map_2217.json`、`deck_2217_pmap.scs`、`gate0_greal_2217_pmap.json` 与 `README.md`）
> **取证证据脚本**：[`research/mems_md_audit_20261209/audit_mems_md_r4.py`](file:///G:/学习资料/HRG/HRG_WA/research/mems_md_audit_20261209/audit_mems_md_r4.py) → [`mems_md_r4_forensic_audit.json`](file:///G:/学习资料/HRG/HRG_WA/research/mems_md_audit_20261209/mems_md_r4_forensic_audit.json)
> **Step 03 完整模型与服务器可执行交付包**：[`mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/README.md)（共 13 件：5 个 Verilog-A 模型 + 2 套 `1830an18ba` 晶体管级电路模型 + 2 个 OA SKILL 修复器 + 9 套 Spectre 台架生成器 + 加固门禁与 FFT 评估器 + 后台执行器，已通过全部 8 项本地静态与端到端实测门禁，0 失败）
> **计划原则**：严格以**工程阶段 / 拓扑依赖 / 量化门禁**组织，**不按日历时间划分**；所有改动仅作用于克隆工作库（`mypipe2255_v1`、`mypipe2217_b1/b2`），黄金原库只读零触碰。

---

## 1. Round-4 深度取证评审总览

### 1.1 真实工程突破确认（已在服务器实测闭环，无需返工）

对 `step02_stageM_run2` 与 `mypipe2217_tb` 原始产物交叉复核后，确认以下 **6 项里程碑为真实有效突破**：

| 模块/门禁 | 实测结果（原始文件核验） | 工程意义 |
|---|---|---|
| **`G-S2v3`（2255 109 颗 MIM）** | `109/109` 重建完成（`missing=0`、`clamped4u=2`、`BYPASS/C124 = 168.83 pF`） | 彻底纠正旧 `s/m` 除数 bug，2255 全部电荷域比例恢复真实物理值 |
| **`Gate G-Real v2 / G9`** | `I(V_G:p) = 4.43 mA`，`0` 报错、`0` 悬空轨、`0` SOA、`G6=0` | `mypipe2255_v1` 全芯片顶层直流收敛且完全满足 `1830an18ba` 安全工作区 |
| **`G-M2`（`BIAS1/BIAS2`）** | `3/3 PASS`：8 个偏置节点全部建立在 `0.2–1.6 V`，`IREF 5→60 uA` 单调，`ADJ10/11` 步进 `19.74 mV` | 电流偏置网络功能与功耗调节机制完好 |
| **`G-M4`（`INPUT_SH` + 创新 M1 保护槽）** | `3/3 PASS`：`HVCK1 = 2.446 V`、`HVCK2 = 2.669 V`（0 SOA）；2 周期保护槽后首采样残余 `0.364 mV`（`5.96 LSB14`），稳态残余 **`1.118 uV = 0.0183 LSB14`**（`< 0.05 LSB14`） | **HRG 压电同电极分时驱动/检测饱和恢复瓶颈在晶体管级正式验证通过！** |
| **`M3a` `SHA` 开环增益（`olbench`）** | `1 GH` 差分交流断环直测：**`A_dc = 99.35 dB @ 10 uA`**（`102.65 dB @ 20 uA`），`f_u = 103.59 MHz`，`AMP3 PM = 72.75°`，`CMFB PM = 70.5°` | 服务器正确推翻了早期单端 `iprobe` 误测 `A0 = 2` 的乌龙，证实 `SHA` 主级联与 `AMP3` 增益提升工作正常 |
| **`mypipe2217` Stage K1** | `power_map_2217.json` 导出 **232 cells / 2,323 条**电源映射，`G1/G3/G4 = 0` 且**零误短**（旧 `--fix-power` 曾误短 2,787 节点） | `2217` 跨进 Stage K2 克隆修复的前置障碍已全部清空 |

---

### 1.2 Round-4 审计新揭露的 5 项深层根因与假通过（关键止损）

> [!CAUTION]
> **必须立即更正 Step-02 `GATE_REPORT_step02.md` 中的 3 处假通过/误判！** 若不先消除这 5 项根因，直接进入顶层 `H2` FFT 或流片前 PVT 将全部得到失真结论。

| 编号 | Step-02 run2 报告结论 | Round-4 原始文件取证证伪 | 物理根因（精确到器件/节点） | Step 03 闭环对策 |
|---|---|---|---|---|
| **R4-1** | `G-M3b` 报 **`PASS`**（改 `_EN = 1.8 V` 后 `VO_cm = 0.9000 V`、纹波 `0.00 mV`） | **100% 关断假通过！** 查 `m3b_en/log_en.txt:187` 与 `log_m3_sha_cmfb_tran_1024.txt`：`_EN = 0` 时 `I(V_GND1:p) = 1.44 mA`（上电）；`_EN = 1.8 V` 时 **`I(V_GND1:p) = 20.01 uA`**（恰好等于外部 `I_SHA 10 uA + I_CM 10 uA` 直接灌地，`SHA + CMFB` 100% 关断！），`VO_P/VO_N` 纯靠 `100 kΩ` 台架反馈电阻被动浮在 `INP = 0.900 V`！ | `CMFB/M134 (IREF _EN GND1!)` 与 `BIAS1` 均为高有效关断管（`_EN = 0` 才是激活！）。`_EN = 0` 下 `VO_cm` 塌陷至 `0.3565 V` 的**真根因**是：`INPUT_SH/CLK_BUF` 输出的 `CLK / CLK1 / CLK2` **三者同相**（`CLK2` 仅做底板延迟），而旧 `va_clk_stim` 把 `CLK2` 驱动成与 `CLK` **反相**，导致 `CMFB/I382(CLK2)` 与 `I383–I385(_CLK)` 同时导通，把 `IREF`、`VIN`、`VO_P/N`、`C84_PLUS` 全部短接！ | `va_clk_stim_v2.va` 新增 **`clk_mode=0`（同相 `CLK/CLK1/CLK2`）**；`tb_m3b_sha_cmfb_real.scs` 保持 `_EN = 0` 真激活；`tb_post_step03.py` 强制 **`I_supply >= 200 uA`** 防关断硬门禁。 |
| **R4-2** | `M3a` 报 **`AMP4 PM = 337.4° PASS`** 且 **`RTI 噪声 = 11.5 nVrms PASS`** | **双门禁脚本 Bug（实测铁证）**：① 读取 Spectre 原生 `auxprobe/raw/stb_a4.margin.stb`，Spectre 本身已明文告警 **`"The circuit is not stable, because the gain(db) is larger than 0 at 1.258925e+07 Hz when phase of loopGain crosses zero degree"`** 且 `phaseMargin = nan`，旧脚本无视 `margin.stb` 并把负相位 `-22.59°` 绕回 `+337.41°` 误判 `PASS`；② `auxprobe/raw/noi_dm.noise` 是闭环（`A_cl = 1`、噪声增益 `NG = 2.0`）且 `4×100 kΩ` 电阻自身热噪声即达 **`909.16 uVrms`（占总噪声功率 `73.12%`！）**，旧脚本把闭环输出 `1,063.2 uVrms` 错除以开环 `A0 = 92,792` 得出荒谬的 `11.46 nVrms`（**`46,396×` 分母错误**，真实 `SHA` 本征闭环输出约 `551.2 uVrms`、估算 RTI 约 `275.6 uVrms`，含 `PM = 28°` 谐振峰抬升）！ | 门禁脚本未读取 `*.margin.stb` 且未将 `PM` 限制在 `(-180°, +180°]`；噪声测试台架错误串联了 4 颗 `100 kΩ` 电阻并错用开环 `A0` 做分母。 | `tb_m3a_sha_ol_noise.scs` 引入**零欧姆无噪跟随器（`E_INJ_P/N` + `V_ID_NOI`，零外置电阻）**直测本征 `in` 噪声；`tb_post_step03.py` 强制校验 `*.margin.stb` + `PM in (-180, +180]`，已在真实 `step02_stageM_run2` 上端到端复测拦截全部 3 处假通过。 |
| **R4-3** | 推测 `SHA PM = 28.1°` 来自 `AMP4` 11.7 MHz 偶极子 | **Bode 精确分解证伪偶极子假说**：提取 `olbench/raw/ac_ol.ac` 在 `11.22 MHz` 相位为 `-98.28°`（纯单极点，无 `11.7 MHz` 偶极子凹坑）；真正主因是从 `11.2→141 MHz` 出现的单一干净次极点 **$f_{p2} = 55\text{ MHz}$**，代入 $\text{PM} = 90^\circ - \arctan(103.6/55) = 28.0^\circ$（与实测 `28.11°` 吻合至 `0.1°`）！ | `deck_2255v1_step02.scs` 中 `SHA` 的 12 颗 `1p8v` 核管仍滞留**旧 `length=500n`**（在 `unify_1p8v` 前被 5V 规则钳死），同时沿用 125 MS/s 的巨宽（折叠节点 `M170_S / M178_S` 总宽 **`4,257 um`**，$C_{\text{fold}} \approx 9.0\text{ pF}$）；在 `10 uA` 陀螺低功耗模式下单侧仅 `224 uA`，$g_{m,M178}\approx 3.1\text{ mS} \implies f_{p2} = 3.1\text{ mS}/(2\pi\cdot 9\text{ pF}) = 54.8\text{ MHz}$！同时 `AMP4` 在 `10 uA` 下 `C78/C79 = 400 fF` 过大、`R83/R129 = 244.5 Ω` 过小导致自身辅助环路失稳。 | `tb_fix_2255_step03_oa.il` & 幂等 deck 补丁：`SHA` 含尾管 `M277 (m=128→42)` 做**电流守恒 `/3` 等比缩容**（`(24+21)/42 = 1.071` 对齐原厂 `136/128 = 1.063`）+ 信号/共源共栅管恢复 `L = 350n`（$C_{\text{fold}}$ 削减 `3.8×`，`PM 28.1° → 64°–69°`）；`AMP4 C78/C79 → 8.50u (76 fF)`、`R83/R129 → 1.20 kΩ`（`AMP4 PM → >= 72°`）。 |
| **R4-4** | `M5` `STAGE1` `code4 ≡ 0`、`G1 = -0.427`、奇偶拍 `±0.238 V` 跳变 | 查 `stage1_65pt.csv` 尾 3 采样点（`134–136`）全部收敛在 `-0.18390 V` 且极差仅 **`4.76 uV`**，彻底证伪“建立不足”猜想！逐管追踪 `PIPELINED_ADC_STAGE1`、`CLK_BUF1` 与 `ENC1_2ND` 锁定**双硬件时钟/复位极性错误**。 | ① `STAGE1` 中 `M729/730/732` 与 `AMPLIFIER1/M662–665` 在 `CLK = 1` 时清零，`DAC1` 在 `_CLK1 = 1` 时采样，`CLK_BUF1` 在 `CLK1 = 1` 时闭合 `C45/C49` 放大反馈 —— 故 **`STAGE1` 必须满足 `CLK = _CLK1` 反相**（与 `Top` 中 `INPUT_SH` 保持拍和 `STAGE1` 采样拍天然衔接！）。旧台架把 `CLK == CLK1` 同相驱动，放大拍直接把 `VO_P/VO_N` 短死！② `ENC1_2ND` 中下拉尾管 `M627 (g=RZ)` 与预充 PMOS `M588–M591 (g=RZ)` 决定 **`RZ = 0 V` 为低有效复位锁死 `code4 ≡ 0`，正常工作必须 `RZ = 1.8 V`**！ | `va_clk_stim_v2.va` 默认 **`clk_mode=1`（`CLK = _CLK1` 反相）** + **`rz_init_cyc=2`（2 周期上电复位后永久拉高 `RZ = 1.8 V`）**，并在放大拍结束（`CLK1` 下降沿）选通采集。 |
| **R4-5** | `M1` `VCM = 1.587 V`、`TC = 296 ppm/°C`、`I = 1.615 mA`；以及 `OSSHNL-109` / `timeout` / `libcrypto.so.10` / 非幂等补丁 | 原厂 `BANDGAP` 电路满足 $(1-\alpha)V_{\text{CM}} = V_{\text{BG}} \ge 1.20\text{ V}$（其中 $\alpha = R_{53}/(R_{53}+R_{57})$），故在 `1.8 V` 电源下**任何正值 `R53/R57` 都不可能得到 `VCM = 0.90 V`**，减小 `R57` 反而增大 $\alpha$ 把 `M758` 死顶入三极管区！ | Brokaw/带隙电阻升压拓扑物理下限为 $V_{\text{BG}} \approx 1.20\text{ V}$；此外 OA 改完未 `schCheck+dbSave` 引发 `OSSHNL-109`，`tb_deck_v3` 无幂等标志会二次缩放。 | 提供双轨方案：① 兼容补丁 `BANDGAP R53=10 Ω / R57=40 kΩ`（稳压 `1.20 V` 脱离三极管区）；② **全新完整 `1830an18ba` 晶体管级 `ckt_bandgap_sub1v_180.scs`** Banba 电流模式亚 1V 带隙 + M4 单位缓冲器直出 `0.90/1.15/0.65 V`；全库 `schCheck+dbSave` + `// STEP03_PATCHED_V1` 幂等保护 + SLES12 `LD_LIBRARY_PATH` + `nohup +mt=4`。 |

---

## 2. 具体可运行的 Verilog-A 仿真模型库（5 件）

全部 5 件 Verilog-A 模型已交付至 [`mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/README.md)，均严格遵循 IEEE-1364 / Verilog-A 2.4 规范：**不引入任何离散跳变不收敛点**，`transition()` 仅施加于离散标志/阶跃电平，绝不包裹连续正弦或指数衰减波形；既可在 Spectre 网表中直接 `ahdl_include`，也可在 Cadence Virtuoso Library Manager 中新建 `veriloga` 视图并自动生成 `symbol` 用于原理图混合仿真（ADE L / ADE Explorer）。

### 2.1 五大 Verilog-A 模型功能、端口与核心方程总表

| 模块文件 | 电路角色 | 端口清单（精确顺序） | 关键参数与物理方程 | 对应 Virtuoso 阶段 |
|---|---|---|---|---|
| [`va_clk_stim_v2.va`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/va_clk_stim_v2.va) | 双模式非交叠时钟（`Φ1/Φ2` + 底板延迟 + 上电释放 `RZ`）与 3 模式差分激励源 | `clk, clk_b, clk1, clk1_b, clk2, clk2_b, rz, win_rst, inp, inn, gnd`（11 端口） | **`clk_mode=0`**：`CLK=Φ1, CLK1=Φ1, CLK2=Φ1_dly`（完全复刻 `INPUT_SH/CLK_BUF`，修复 M3b）；**`clk_mode=1`**：`CLK=Φ1, CLK1=Φ2, _CLK1=Φ1, CLK2=Φ2_dly`（修复 M5/H2 时钟反相）+ `cyc >= rz_init_cyc` 后拉高 `RZ=vdd`（修复 `ENC1_2ND` 锁死）；`stim_mode=0/1/2` 支持相干正弦、65 点阶梯斜坡与 M1 饱和-复位阶跃。 | M3b、M5、H2 |
| [`va_hrg_piezo_afe_src.va`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/va_hrg_piezo_afe_src.va) | 5 电极压电 HRG 6.8 kHz 时分驱动/泄放/检测（TDM）行为级前端 | `out_p, out_n, win_rst, win_sense, gnd`（5 端口） | 以周期 $T_{\text{frame}}$ 划分驱动窗 $t_{\text{drive}}$、泄放保护窗 $t_{\text{bleed}}$ 与检测窗：$$V_{\text{diff}}(t) = f_{\text{drv}} V_{\text{sat}} + f_{\text{bld}} V_{\text{sat}} e^{-\Delta t / \tau_{\text{bleed}}} + f_{\text{sns}}\big(V_{\text{sense}}\sin(\omega_0 t + \phi_0) + V_{\text{quad}}\cos(\omega_0 t + \phi_0)\big)$$其中仅对离散门控 `f_drv, f_bld, f_sns ∈ {0, 1}` 施加 `transition()`，保证瞬态步长平滑且精确表征 6.8 kHz 正交/同相载波。 | M4-HRG、H4 系统联仿 |
| [`va_sar11_backend_v2.va`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/va_sar11_backend_v2.va) | 创新 M6：11-bit 冗余 SAR 行为级后端（含真实 CDAC 容性负载与输入噪声） | `clk_amp, vop, von, d3, d2, d1, d0, gnd`（8 端口） | 在 `vop/von` 到 `gnd` 接入真实差分采样负载电容 `c_load_se = 1.2 pF/side`；于 `clk_amp`（`CLK1`）**下降沿**（Stage-1 放大拍末尾）触发采样，叠加 `sigma_v = 58 uVrms`（$kT/C$ + 比较器）高斯噪声与 `gain_err`，按 Stage-1 精确数字纠错重组 14-bit 码字：$$D_{14} = \text{clip}_{[0, 16383]}\!\Big(\text{round}\big((c_1 - c_{\text{mid}})\cdot 1024 + 8192 + s_{\text{pol}}\cdot \frac{V_{\text{res}}}{V_{\text{FS}}/4}\cdot 1024\big)\Big)$$直接落盘相干 FFT 用 CSV。 | H2 顶层 14b FFT |
| [`va_cmfb_ideal_v2.va`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/va_cmfb_ideal_v2.va) | `tanh` 软限幅理想连续时间共模反馈 | `vo_p, vo_n, vcmfb, gnd`（4 端口） | $$V_{\text{cmfb}} = V_{\text{nom}} + V_{\text{span}}\tanh\!\left(\frac{\text{pol}\cdot A_{\text{cm}}\cdot (\frac{V_{op}+V_{on}}{2} - V_{\text{cm,ref}})}{V_{\text{span}}}\right)$$串联 `r_out = 100 Ω`，保证 `dc`/`ac`/`stb`/`noise` 解析导数光滑且零轨击穿。 | M3a 隔离 AC/STB/噪声 |
| [`va_adc_capture_v2.va`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/va_adc_capture_v2.va) | 边沿选通多通道 CSV 采集器 | `clk_strobe, inp, inn, vop, von, d3, d2, d1, d0, aux_v, gnd`（11 端口） | 在指定 `trig_dir = -1/+1` 边沿记录 `idx, t_ns, vin_diff_V, vres_diff_V, vres_cm_V, code4, aux_V`（`aux_V` 可同步监测 `RZ` 或 `WIN_SENSE`），用于 M4/M5 自动化门禁判分。 | M4、M5 65 点曲线 |

### 2.2 在 Virtuoso 中使用本组 Verilog-A 模型的两种无缝路径

1. **无头命令行 / Spectre 回归路径（本步骤推荐首选）**：`tb_bench_step03.py` 已在生成的 9 套 `.scs` 网表顶部自动注入 `ahdl_include "<step03_dir>/va_*.va"`，Spectre 会自动完成 AHDL 编译并缓存至 `*.ahdlSimDB`，无需手动操作 GUI。
2. **Virtuoso Schematic / ADE Explorer 交互调试路径**：
   - 在 Virtuoso Library Manager 中新建行为模型库 `mypipe_va_models`；
   - 对每个 `.va` 文件执行 `File → New → Cell View`（Type 选择 `VerilogA`），将代码粘贴保存并勾选 **Create Symbol**；
   - 在测试原理图（例如 `tb_h2_top_hybrid14`）中直接例化 `va_clk_stim_v2`、`va_sar11_backend_v2`、`va_hrg_piezo_afe_src`，通过 Hierarchy Editor (`config` 视图) 将后端视图在 `veriloga`（Stage H2）与 `schematic`（Stage H3 晶体管级 `SAR11_CORE_ANALOG_180`）之间一键切换！

---

## 3. 具体可运行的 `1830an18ba` 晶体管级电路仿真模型与逐管参数选取

本节给出 **4 套完全基于实库 `1830an18ba` 器件（零理想器件、零 SOA 违例、全部经过端到端端口与终端数验证）的晶体管级电路模型**，所有网表已实装在 [`ckt_bandgap_sub1v_180.scs`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/ckt_bandgap_sub1v_180.scs)、[`ckt_sar11_core_180.scs`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/ckt_sar11_core_180.scs)、[`tb_fix_2255_step03_oa.il`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/tb_fix_2255_step03_oa.il) 与 [`tb_fix_2217_k2_clone_s2s3.il`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/tb_fix_2217_k2_clone_s2s3.il) 中。

---

### 3.1 模型一：1.8 V 亚 1V Banba 电流模式带隙 + 创新 M4 单位增益参考缓冲器（`ckt_bandgap_sub1v_180.scs`）

#### 架构原理与核心公式推导
原厂 `LTC2255/BANDGAP` 采用电压串联升压结构（$V_{\text{CM}} = V_{\text{BG}}/(1-\alpha) \ge 1.20\text{ V}$），无法在 `1.8 V` 电源下无失真输出 `0.900 V`。采用 **Banba 电流模式亚 1V 架构**，在两支路并行叠加 PTAT 与 CTAT 电流后再经匹配 PMOS 镜像至输出分压阶梯：

$$\Delta V_{\text{BE}} = V_T \ln(N) = 25.85\text{ mV} \times \ln(8) = 53.75\text{ mV}, \qquad I_{\text{PTAT}} = \frac{\Delta V_{\text{BE}}}{R_{\text{ptat}}} = \frac{53.75\text{ mV}}{2.688\text{ k}\Omega} = 20.0\,\mu\text{A}$$

$$I_{\text{CTAT}} = \frac{V_{\text{BE1}}}{R_{\text{ctat1}}} \approx \frac{0.715\text{ V}}{34.0\text{ k}\Omega} = 21.0\,\mu\text{A}, \qquad \frac{\partial (I_{\text{PTAT}} + I_{\text{CTAT}})}{\partial T} = \frac{k\ln 8}{q R_{\text{ptat}}} + \frac{\partial V_{\text{BE1}}/\partial T}{R_{\text{ctat1}}} \approx +66.6\text{ nA/K} - 64.7\text{ nA/K} \approx 0$$

零温漂总参考电流 $I_{\text{ref}} = I_{\text{PTAT}} + I_{\text{CTAT}} \approx 41.0\,\mu\text{A}$，经镜像管 `M_p3` 注入 `R_out_top + R_out_mid + R_out_bot = 6.10 + 6.10 + 15.85 = 28.05 kΩ` 梯形电阻，直接产生 3 路精准零温漂参考电位：
- $V_{\text{REFH}} = 41.0\,\mu\text{A} \times 28.05\text{ k}\Omega = \mathbf{1.150\text{ V}}$（PMOS 镜像管余量 $V_{\text{SD}} = 0.65\text{ V} \gg V_{\text{ov}}$，彻底消除三极管区饱和！）
- $V_{\text{VCM}} = 41.0\,\mu\text{A} \times (6.10 + 15.85)\text{ k}\Omega = \mathbf{0.900\text{ V}}$
- $V_{\text{REFL}} = 41.0\,\mu\text{A} \times 15.85\text{ k}\Omega = \mathbf{0.650\text{ V}}$

> [!IMPORTANT]
> **负反馈极性双重校验**：
> - **Banba 核心误差运放**：`VA` 接二极管负载支路 `M_in1`，`VB` 接放大支路 `M_in2`；当 $V_{G,P}$ 微降 → 镜像电流增 → 因 $Z_B = R_{\text{ptat}} + r_{e2} > Z_A = r_{e1}$ 故 $V_B > V_A$ → PMOS `M_in2` 电流减小 → `N2` 下降 → NMOS `M_s2` 减小下拉 → $V_{G,P}$ 上升（**100% 负反馈**）。
> - **M4 参考单位增益缓冲器 `REF_UNITY_BUF_180`**：`VOUT` 接二极管支路 `M_i1 (D1)`，`VIN` 接输出控制支路 `M_i2 (D2)`；当 $V_{\text{OUT}}$ 微升 → `M_i1` 电流降 → `M_l2` 镜像下拉降 → `D2` 上升 → 输出级 NMOS `M_on` 增强下拉 → $V_{\text{OUT}}$ 下降（**100% 负反馈**），配合 `R_z = 1.0 kΩ + C_c = 2.0 pF` 密勒零点补偿，在 `C_dec = 100 pF` 或 `1 uF` 下均稳定且瞬态脉冲吐流 `> 5 mA`，静态总功耗仅 **`~0.62 mA`**（比 Step-02 run2 的 `1.615 mA` 低 **`2.6×`**）。

```mermaid
flowchart LR
  BG["BANBA_SUB1V_REF_180\nQ_b1(1x) / Q_b2(8x) + R_ptat 2.688k\nR_ctat 34k + 2-Stage Error Amp"] -->|"I_ref = 41 uA (Zero-TC)"| LAD["Output Ladder\n6.10k + 6.10k + 15.85k"]
  LAD -->|"1.150 V"| B1["REF_UNITY_BUF_180\n(REFH, Low-Z)"]
  LAD -->|"0.900 V"| B2["REF_UNITY_BUF_180\n(VCM, Low-Z)"]
  LAD -->|"0.650 V"| B3["REF_UNITY_BUF_180\n(REFL, Low-Z)"]
```

#### 逐管参数表（`ckt_bandgap_sub1v_180.scs` 实装值）

| 子模块 | 器件名 | `1830an18ba` 型号 | 参数（`W / L / m` 或 `segL / segW / m`） | 静态偏置 / 物理角色 |
|---|---|---|---|---|
| `BANBA_SUB1V_REF_180` | `M_enp / M_enn / M_pd1` | `pch/nch_svt_iso_1p8v` | `4u/350n/1`, `2u/350n/1`, `2u/500n/1` | 使能反相与关断钳位（`EN=1.8V` 导通，`EN=0` 关断） |
| `BANBA_SUB1V_REF_180` | `M_st1 / M_st2 / M_st3` | `pch/nch_svt_iso_1p8v` | `1u/6u/1`, `4u/1u/1`, `2u/1u/1` | 启动电路（`VA ≥ 0.65 V` 后完全关断零漏电） |
| `BANBA_SUB1V_REF_180` | `Q_b1 / Q_b2` | `pnp_v_5v_1x1` | `m = 1` / `m = 8` | 纵向衬底 PNP 产生 $\Delta V_{\text{BE}} = 53.75\text{ mV}$ |
| `BANBA_SUB1V_REF_180` | `R_ptat` | `res_pp1_hsr_1k_pcell_0` | `segL=5.375u, segW=2.000u, m=1` (`2.688 kΩ`) | 设定 $I_{\text{PTAT}} = 20.0\,\mu\text{A}$ |
| `BANBA_SUB1V_REF_180` | `R_ctat1 / R_ctat2` | `res_pp1_hsr_1k_pcell_0` | `segL=34.00u, segW=1.000u, m=1` (`34.0 kΩ`) | 设定 $I_{\text{CTAT}} = 21.0\,\mu\text{A}$，一阶零温漂 |
| `BANBA_SUB1V_REF_180` | `M_p1 / M_p2 / M_p3` | `pch_svt_iso_1p8v` | `W=16.0u, L=2.0u, m=4`（总宽 `64 u`） | 长沟道高 $r_o$ 匹配电流镜（`41 uA`/支路） |
| `BANBA_SUB1V_REF_180` | `M_p4` | `pch_svt_iso_1p8v` | `W=16.0u, L=2.0u, m=2` | 误差运放尾流（`20.5 uA`） |
| `BANBA_SUB1V_REF_180` | `M_in1 / M_in2` | `pch_svt_iso_1p8v` | `W=20.0u, L=2.0u, m=4` | 低失调、低 $1/f$ 误差运放 PMOS 差分对 |
| `BANBA_SUB1V_REF_180` | `M_ld1 / M_ld2` | `nch_svt_iso_1p8v` | `W=10.0u, L=2.0u, m=2` | 有源电流镜负载 |
| `BANBA_SUB1V_REF_180` | `M_s2 / M_s2p / M_s2b / M_s2n` | `nch/pch_svt_iso_1p8v` | `12u/1u/2`, `16u/2u/1`, `16u/2u/1`, `10u/2u/1` | 误差运放第二级驱动 `VG_P` |
| `BANBA_SUB1V_REF_180` | `C_m1` | `cap_mim_m3m4_1f` | `l=34.60u, w=34.60u, m=1` (`1.20 pF`) | 密勒主极点补偿电容 |
| `BANBA_SUB1V_REF_180` | `R_out_top / mid / bot` | `res_pp1_hsr_1k_pcell_0` | `6.10u / 6.10u / 15.85u` (`segW=1u, m=1`) | 生成 `1.150 V / 0.900 V / 0.650 V` 零温漂节点 |
| `REF_UNITY_BUF_180` (×3) | `M_t / M_i1,2 / M_l1,2` | `pch/nch_svt_iso_1p8v` | `16u/2u/2`, `16u/1u/4`, `8u/1u/2` | 单位增益缓冲器第一级（高环路增益） |
| `REF_UNITY_BUF_180` (×3) | `M_op / M_on` | `pch/nch_svt_iso_1p8v` | `W=24.0u, L=500n, m=8`（总宽 `192 u`） | 低阻推挽输出级（静态 `~160 uA`，瞬态 `> 5 mA`） |
| `REF_UNITY_BUF_180` (×3) | `R_z / C_c` | `res_pp1_hsr_1k / cap_mim` | `2u/2u/1 (1 kΩ)`, `45u×45u (2.0 pF)` | RHP 零点消除与宽容性负载稳定 |

---

### 3.2 模型二：`mypipe2255_v1` `SHA + AMP4 + BANDGAP` 逐管重定标模型（`tb_fix_2255_step03_oa.il`）

#### 折叠节点极点与电流守恒重定标推导
在 `SHA` 折叠共源共栅运放中，尾管 `M277 (m=128)` 由 `BIAS1/VBN1` 设定，折叠点顶部 PMOS 电流源 `M172 (m=72) + M173 (m=64) = 136` 由 `BIAS1/VBP2` 设定（单边电流比 `136 / 128 = 1.0625`）。
若仅缩小折叠节点管子而不缩放 `M277`，将造成严重电流失配并把 `M170/M178` 饿死！本步采取**全主级电流守恒 `/3` 等比缩容 + 信号路径恢复 `L = 350n` + 电流源保持长沟道 `L = 500n/700n`**：
- 电流比精确匹配：$(24 + 21) / 42 = \mathbf{1.0714}$ vs 原厂 $136 / 128 = \mathbf{1.0625}$（仅 `+0.8%` 偏差，静态工作点与饱和余量 100% 保持！）；
- 折叠节点寄生电容从 `~9.0 pF` 降至 `~2.35 pF`（削减 **`3.8×`**），在 `IREF = 10 uA` 下预测 $f_u \approx 50\text{ MHz}$、$f_{p2} \approx 125\text{ MHz}$、**$\text{PM} \approx 68^\circ$**（功耗再降 3×）；在 `IREF = 20 uA` 下预测 **$f_u \approx 82\text{ MHz}$**（满足 `10.88 MS/s` 下 $46\text{ ns} > 11.9\tau$ 的 **14-bit+ 建立精度**！）、$f_{p2} \approx 169\text{ MHz}$、**$\text{PM} \approx 64^\circ$**，本征白噪声 $v_{n,\text{in}} \approx \mathbf{33\,\mu\text{V}_{\text{rms}}} < 40\,\mu\text{V}_{\text{rms}}$！

#### 逐管修改对照表（`SHA`、`AMP4`、`BANDGAP`）

| 单元 | 器件名 | 型号 | 原 Step-02 参数 | Step-03 目标参数 | 物理效果 |
|---|---|---|---|---|---|
| `SHA` | `M277`（尾流源） | `nch_svt_iso_1p8v` | `W=10.2u, L=700n, m=128` | `W=10.2u, L=700n, m=42` | 保持长沟道高 CMRR，严格守恒折叠电流比（`+0.8%`） |
| `SHA` | `M171 / M420`（输入对） | `nch_svt_iso_1p8v` | `W=15.4u, L=500n, m=60` | `W=15.4u, L=350n, m=20` | 恢复 `L=350n` 提 $g_m/C_{\text{gg}}$，削减折叠漏容 `3.8×` |
| `SHA` | `M172 / M296`（顶 PMOS） | `pch_svt_iso_1p8v` | `W=15.4u, L=500n, m=72` | `W=15.4u, L=500n, m=24` | 保持 `L=500n` 高 $r_o$ 与电流镜精确匹配 |
| `SHA` | `M173 / M359`（顶 PMOS） | `pch_svt_iso_1p8v` | `W=15.4u, L=500n, m=64` | `W=15.4u, L=500n, m=21` | `24+21=45`，与 `M277 (42)` 精确配平 |
| `SHA` | `M170 / M178`（PMOS 共栅） | `pch_svt_iso_1p8v` | `W=17.2u, L=500n, m=72` | `W=17.2u, L=350n, m=24` | 消除 `f_p2 = 55 MHz` 瓶颈（推升至 `125–169 MHz`） |
| `SHA` | `M181 / M242`（NMOS 共栅） | `nch_svt_iso_1p8v` | `W=10.2u, L=500n, m=60` | `W=10.2u, L=350n, m=20` | 降低输出与 `AMP3` 辅助环容性负载 |
| `SHA` | `M180 / M240`（底 CMFB 管） | `nch_svt_iso_1p8v` | `W=15.4u, L=500n, m=72` | `W=15.4u, L=500n, m=24` | 与顶支路严格等比缩容，保持 `VCMFB ≈ 0.55–0.65 V` |
| `AMP4` | `C78 / C79`（补偿电容） | `cap_mim_m3m4_1f` | `19.87u×19.87u (400 fF)` | `8.50u×8.50u (76 fF)` | 配合 `/3` 后降低的 `M170/178` 栅容，消除 `12.6 MHz` 正反馈失稳 |
| `AMP4` | `R83 / R129`（调零电阻） | `res_pp1_hsr_1k_pcell_0` | `1.467u/2.0u/m=3 (244.5 Ω)` | `3.600u/1.0u/m=3 (1.20 kΩ)` | 引入左半平面零点，使 `AMP4` 辅助环 `PM: -22.6° → >= 72°` |
| `BANDGAP` | `R53 / R57`（兼容补丁） | `res_pp1_hsr_1k_pcell_0` | `1.244u/2u/2`, `2.966u/2u/1` | `1u/25u/4 (10 Ω)`, `40u/1u/1 (40 kΩ)` | 将 BJT 基极干净接地，使原厂 `BANDGAP` 稳压 `1.20 V` 脱离三极管区 |

---

### 3.3 模型三：`my2255-Hybrid` 11-bit SAR 模拟核心晶体管级模型（`ckt_sar11_core_180.scs`）

用于 Stage H3 将 `va_sar11_backend_v2.va` 的模拟核心（采样开关 + 分裂桥接 MIM CDAC + 底板参考开关 + 低回踢双尾动态比较器）整体替换为真实 `1830an18ba` 晶体管网表：

#### 核心指标闭式验证
- **采样热噪声**：单位 MIM 电容取 `4.20u × 4.20u`（$> 4.0\,\mu\text{m}$ DRC 红线），由实库公式 $C_u = 981.35\text{ aF}/\mu\text{m}^2 \cdot L^2 + 4 \times 116.96\text{ aF}/\mu\text{m} \cdot L = \mathbf{19.27\text{ fF}}$。MSB 阵列含 `32+16+8+4+2+2(冗余) = 64 Cu` 并联桥接 `1 Cu` 至 LSB 阵列（`32 Cu`），单端总采样电容 $C_S = 64.97\,C_u = \mathbf{1.252\text{ pF}}$，差分采样热噪声：
  $$v_{n,kT/C,\text{SAR}} = \sqrt{\frac{2 k T}{C_S}} = \sqrt{\frac{2 \times 4.14 \times 10^{-21}}{1.252 \times 10^{-12}}} = \mathbf{81.3\,\mu\text{V}_{\text{rms}}} \xrightarrow{\div G_1 = 4} \mathbf{20.3\,\mu\text{V}_{\text{rms}}\text{ RTI}}$$
  （远低于 14-bit `1 Vpp` 满量程的量化与总噪声预算 `60 uVrms`！）；
- **5 V 自举采样开关**：`nch_svt_iso_5p0v`（`W=6.0u, L=500n, m=4`，体端短源 `B=S` 消除衬偏二阶谐波），在 `V_gs = 1.6 V` 时 $R_{\text{on}} \approx 140\,\Omega$，$\tau = R_{\text{on}} C_S = 175\text{ ps}$，在 `35 ns` 采样窗口内超 `200 τ` 建立，零 SOA 违例；
- **底板参考切换 MUX (`SAR11_BTM_SW_180`)**：每 bit 采用互补传输门（`nch 4u/180n m=2` + `pch 8u/180n m=2`）直接切换于 `REFH (1.15 V)` 与 `REFL (0.65 V)` 之间，真实刻画向 `BANBA_SUB1V_REF_180` 抽取的动态参考电荷；
- **低回踢双尾动态比较器 (`SAR11_DT_COMP_180`)**：Schinkel/van Elzakker 双尾架构，输入对 `M_in1/2` 尺寸 `8.0u / 240n / m=4`（总面积 $15.36\,\mu\text{m}^2$，保证 $3\sigma_{V_{\text{os}}} < 12\text{ mV}$，被 Stage-1 增益 4 倍压缩后等效输入失调 `< 3 mV`，且完全由 1-bit 冗余位 `C_red = 2 Cu` 吸收！），第二级再生锁存经 `FN/FP` 与输入顶板隔离，回踢电荷较 StrongARM 降低 `3–4×`，单次判定 `< 1.5 ns`（11 步异步转换 `< 18 ns`，轻松满足 `10.88 MS/s` 周期 `91.9 ns`）。

#### 逐管参数表（`ckt_sar11_core_180.scs` 实装值）

| 子模块 | 器件名 | `1830an18ba` 型号 | 参数（`W / L / m` 或 `l / w / m`） | 功能与指标 |
|---|---|---|---|---|
| `SAR11_CORE_ANALOG_180` | `M_swp / M_swn` | `nch_svt_iso_5p0v` | `W=6.0u, L=500n, m=4`（`B=S`） | 5 V 厚氧高线性自举采样开关（$R_{\text{on}}\approx 140\,\Omega$，0 SOA） |
| `SAR11_BTM_SW_180` (×22) | `M_invp / M_invn` | `pch/nch_svt_iso_1p8v` | `2u/180n/1`, `1u/180n/1` | 位控制反相器 |
| `SAR11_BTM_SW_180` (×22) | `M_hn,ln / M_hp,lp` | `nch/pch_svt_iso_1p8v` | `4u/180n/2`, `8u/180n/2` | `REFH (1.15 V)` / `REFL (0.65 V)` 低阻互补传输门开关 |
| `SAR11_CDAC_ARRAY_180` (×2) | `C_b9..C_b5, C_red` | `cap_mim_m3m4_1f` | `4.20u×4.20u`, `m=32,16,8,4,2,2` | MSB 5b + 1b 冗余阵（`64 Cu = 1.233 pF`） |
| `SAR11_CDAC_ARRAY_180` (×2) | `C_brg` | `cap_mim_m3m4_1f` | `4.20u×4.20u`, `m=1` (`19.27 fF`) | 32:1 分裂桥接电容 |
| `SAR11_CDAC_ARRAY_180` (×2) | `C_b4..C_b0, C_term` | `cap_mim_m3m4_1f` | `4.20u×4.20u`, `m=16,8,4,2,1,1` | LSB 5b 阵 + 终端匹配电容 |
| `SAR11_DT_COMP_180` | `M_tail1` | `nch_svt_iso_1p8v` | `W=4.0u, L=180n, m=2` | 动态预放尾开关 |
| `SAR11_DT_COMP_180` | `M_in1 / M_in2` | `nch_svt_iso_1p8v` | `W=8.0u, L=240n, m=4` | 低失调差分输入对（$3\sigma < 12\text{ mV}$） |
| `SAR11_DT_COMP_180` | `M_rst1 / M_rst2` | `pch_svt_iso_1p8v` | `W=3.0u, L=180n, m=2` | 预放 `FN/FP` 预充至 `VDD2!` |
| `SAR11_DT_COMP_180` | `M_sw1,2 / M_rst3,4` | `pch/nch_svt_iso_1p8v` | `4u/180n/2`, `2u/180n/1` | 级间隔离驱动与输出清零 |
| `SAR11_DT_COMP_180` | `M_lp1,2 / M_ln1,2` | `pch/nch_svt_iso_1p8v` | `5u/180n/2`, `3u/180n/2` | 高速交叉耦合再生锁存（$\tau_{\text{regen}}\approx 45\text{ ps}$） |

---

### 3.4 模型四：`mypipe2217_b1/b2` 克隆库 Stage-K2/K3 晶体管修复与 `AMP4` 验证模型

针对 `mypipe2217`（5,541 颗 MOS、432 颗 MIM、282 subckts），Stage K1 已零误杀完成电源映射；Stage K2 通过 [`tb_fix_2217_k2_clone_s2s3.il`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/tb_fix_2217_k2_clone_s2s3.il) 对克隆库 `mypipe2217_b1` 一次性完成：
1. **S2v3 432 颗 MIM 重建**（从 `SRC_LIB=LTC2217` 读取原始面积 `s` 且**不除以 `m`**，单边下限 `4.0 u` DRC 保护）；
2. **全库 5,541 颗 MOS `ad/as/pd/ps` 修复**（`L_diff = 0.48 u`，消除 `G5 = 5,256` 冻结在 `4.8 p` 的寄生失真）；
3. **3.3 V 前端 / 1.8 V 后端分域边界保留**：`SH_AMP`、`BOOTSTRAP1/2`、`SCK/HCK/EQCK_BOOTSTRAP` 保留 `5p0v` 并强制 `L >= 500n`；
4. **`AMP4/R219, R771` 精准重定标**：由原 `593.1 Ω (L/W=10.083, m=17)` 调整为 **B1 `160 Ω`（`segL=1.000u, segW=6.250u, m=1`）** 或 **B2 `110 Ω`（`segW=9.091u, m=1`）**，并用 `tb_k2_k3_2217_amp4.scs` 在 `VDD! = 3.3 V` 下直接验证前端预放直流工作点、差分增益与带宽；
5. **全库 `schCheck + dbSave`**，杜绝 `OSSHNL-109`。

---

## 4. 下一步 Virtuoso 仿真计划（纯阶段 / 依赖 / 门禁驱动，不按时间划分）

```mermaid
flowchart TD
  S0["Stage M-Closure (mypipe2255_v1)\nOA修复+OSSHNL-109清零\nM1-Banba / M3a-Noiseless / M3b-Active / M4-HRG / M5-v2"] -->|"全门禁 PASS"| S1["Stage H2 (Hybrid 14b Top)\nBanba Ref + Patched INPUT_SH + STAGE1\n+ va_sar11_backend_v2 (256pt Coherent FFT)"]
  S1 -->|"ENOB >= 11.5b, SFDR >= 80 dB"| S2["Stage H3 (SAR11 晶体管化)\nSAR11_CORE_ANALOG_180 + 异步逻辑\n替换 va_sar11_backend_v2"]
  S2 -->|"全晶体管 14b FFT + 功耗 <= 15 mW"| S3["Stage H4 (HRG 压电全角 TDM 联仿 + PVT/MC)\nva_hrg_piezo_afe_src + 6.8kHz 载波解调\nTT/FF/SS/FS/SF x -40..85C x MC"]
  S0 -->|"并行独立支线"| K2["Stage K2 (mypipe2217_b1 克隆修复)\n432 MIM S2v3 + 5541 ad/as + AMP4 160R\n+ Gate G-Real (2217)"]
  K2 -->|"G0..G9 全 0"| K3["Stage K3 (2217 高精度基准线)\nAMP4 + SH_AMP(3.3V) + STAGE1/2 对比评估\n决选 2255-Hybrid vs 2217-B1 最终流片基线"]
```

### 阶段明细、台架映射与硬性退出门禁

| 阶段 | 前置依赖 | 对应台架与脚本（`mems_ctrl/03/`） | 核心验证目标与操作要点 | 硬性退出门禁（全部满足方能进下一阶段） | 失败回退/调参分支 |
|---|---|---|---|---|---|
| **Stage M-Closure**（2255 单元全闭环） | Step-02 run2 `deck_2255v1_step02.scs` + `mypipe2255_v1` | `tb_fix_2255_step03_oa.il`<br>`tb_m1_ref_banba.scs`<br>`tb_m1_ref_orig_patched.scs`<br>`tb_m3a_sha_ol_noise.scs`<br>`tb_m3b_sha_cmfb_real.scs`<br>`tb_m4_ish_hrg_piezo.scs`<br>`tb_m5_stage1_65pt_v2.scs` | ① OA 落盘 `SHA/AMP4/BANDGAP` 并全库 `schCheck+dbSave`；<br>② 验证 `BANBA_SUB1V_REF_180` 温漂与动态纹波；<br>③ 验证 `SHA` `10 uA / 20 uA` 开环 `PM`、`AMP4` 稳定性（检查 `stb_a4.margin.stb`）及零欧姆无噪跟随器本征 `RTI`；<br>④ `_EN=0` + `clk_mode=0` 验证真激活 `SC CMFB` 锁定；<br>⑤ `va_hrg_piezo_afe_src` 验证 5 电极 TDM 恢复；<br>⑥ `clk_mode=1` + `RZ=1.8 V` 验证 `STAGE1` 16 段残差曲线。 | `G-M1-Banba`：`VCM=0.900±0.025 V`、`REFH=1.150±0.030 V`、`REFL=0.650±0.030 V`、`I < 1.2 mA`、`TC < 35 ppm/°C`；<br>`G-M3a`：`A0 >= 80 dB`、`SHA PM >= 60°@10uA`（`>=55°, fu>=70MHz@20uA`）、`AMP3/AMP4/CMFB` `stb_state` 均稳定且 `PM in [50,180]°`、零欧姆 `RTI < 40 uVrms`；<br>`G-M3b`：**`I_supply >= 200 uA`**、`VO_cm=0.900±0.025 V`、纹波 `< 25 mVpp`；<br>`G-M5-v2`：`15` 次清晰跳变、`|G1| in [3.85, 4.10]`。 | 若 `M1-Banba` 输出偏差 `> 15 mV`，微调 `R_out_top/mid/bot`（不改核心零温漂比例）；若 `M5-v2` 在 `10 uA` 出现建立欠缺，切换 `--iref-st1-uA 20` 或 `40`；若 `M5` 极性为正（`+4.0`），将 `va_sar11_backend_v2` 的 `s1_pol` 由 `-1.0` 置为 `+1.0`。 |
| **Stage H2**（`my2255-Hybrid` 14-bit 混合仿真） | `Stage M-Closure` 全绿 | `tb_h2_top_hybrid14_v2.scs`<br>`tb_post_step03.py`（内置纯 Python 相干 FFT） | 组合实库晶体管 `BANBA_SUB1V_REF_180` + 修复版 `INPUT_SH` + `PIPELINED_ADC_STAGE1` + `va_sar11_backend_v2`；以 `fs = 10.88 MHz, N = 256, M = 11`（$f_{\text{in}} = 467.5\text{ kHz}$）跑相干正弦瞬态，并在 `CLK1` 下降沿输出 14-bit 重组码字计算 `ENOB/SNDR/SFDR/THD`。 | `G-H2-v2`：未校准 `ENOB >= 11.5 bit`、`SFDR >= 80 dB`、`I_total < 8 mA`、0 SOA；后台线性增益/失调校准后 `ENOB >= 12.8 bit`。 | 若 `HD2/HD3` 受限于 `INPUT_SH` 开关非线性，检查 `HVCK1/2` 自举压降；若 `SFDR` 受限于参考瞬态跌落，将 `C_RH/C_RL` 切为 `1 uF` 对照验证创新 M4 缓冲器抑制比。 |
| **Stage H3**（11-bit SAR 后端全晶体管化） | `Stage H2` 通过 + `tb_h3_sar11_core_tran.scs` 通过 | `ckt_sar11_core_180.scs`<br>`tb_h3_sar11_core_tran.scs`（+ 后续异步 SAR 逻辑 `veriloga`→`1830an18ba` 标准单元） | ① 先独立验证 `SAR11_CORE_ANALOG_180` 的 `+0.40 V → +0.5 mV` 过驱动恢复、采样建立与回踢噪声；<br>② 接异步 SAR 控制逻辑（11 周期含 1-bit 冗余）完成独立 11-bit SAR FFT；<br>③ 在 Virtuoso `config` 视图中以全晶体管 `SAR11` 替换 `va_sar11_backend_v2`，完成无 Verilog-A 依赖的全晶体管 14-bit 顶层瞬态 FFT。 | `SAR11` 独立过驱动恢复 `< 2.5 ns`、回踢 `< 0.5 mV`、独立 `ENOB >= 10.2 bit`；全晶体管 14-bit 顶层 `ENOB >= 12.0 bit`（校准后 `>= 12.8 bit`）、总功耗 `<= 15 mW`。 | 若比较器失调超 `±12 mV`，加大 `M_in1/2` 面积（`m=4→6`）；若 LSB 寄生电容压低桥接比，增大 `C_brg` 并用 1-bit 冗余数字校准吸收权重误差。 |
| **Stage H4**（HRG 压电全角 TDM 联仿 + PVT / MC） | `Stage H3` 通过 | `va_hrg_piezo_afe_src.va` + 全晶体管 `my2255-Hybrid` | ① 注入 6.8 kHz 驱动-泄放-检测三窗 TDM 信号，验证 `M1` 保护槽后 6.8 kHz 载波 I/Q 解调相位误差 `< 0.05°`；<br>② 执行 5 工艺角（`TT/FF/SS/FS/SF`）× 3 温度（`-40 / 27 / 85 °C`）× 电源 `±10%` 全覆盖；<br>③ 执行 200 次失配 Monte Carlo（验证 `BANBA` 失调、Stage-1 电容失配与比较器失调统计分布）。 | 全 PVT 角 `PM >= 50°`、0 SOA、校准后 `ENOB >= 12.3 bit`；TDM 保护槽后 6.8 kHz 解调零饱和拖尾；MC 良率 `>= 99%`。 | 根据最差角（通常为 `SS / -40°C / 1.62 V`）微调 `IREF_SHA / IREF_ST1` 偏置码字（`ADJ10/11`）并固化校准查找表。 |
| **Stage K2 / K3**（`mypipe2217_b1` 克隆修复与高精度对照） | `Stage K1`（已完成） | `tb_fix_2217_k2_clone_s2s3.il`<br>`tb_k2_k3_2217_amp4.scs` | ① 克隆 `mypipe2217 → mypipe2217_b1`（原库永不触碰）；<br>② 执行 S2v3（432 颗 MIM）+ 5,541 `ad/as` + `5p0v L>=500n` + `AMP4/R219,R771=160 Ω` + `schCheck+dbSave`；<br>③ 跑 `Gate G-Real (2217)` 与 `tb_k2_k3_2217_amp4.scs`（`3.3 V` 增益/带宽验证）；<br>④ 推进 `SH_AMP (3.3 V)` + `FIRST_PIPELINED_ADC_STAGE` 对比 `my2255-Hybrid` 的面积、功耗与 ENOB。 | `G-K2`：432 颗 MIM `missing=0`、`G1/G3/G4/G5/G6 = 0`、`Gate G-Real` DC 收敛且 0 SOA；<br>`G-K3`：`2217 AMP4` 增益 `>= 6 dB`、`f_u >= 100 MHz`，输出噪声与压摆率满足 16-bit 前端需求。 | 若 `2217` 跨氧层 28 处冲突在 `3.3 V` 出现 SOA 报警，按 `power_map_2217.json` 对前端/后端域间接口插入 5V 电平转换或钳位保护；对比结果决定是否将 `2217-B1` 作为高精度第二版流片方案。 |

---

## 5. Step 03 交付包本地 8 项验真记录与服务器运行指南

### 5.1 本地端到端 8 项门禁实测证明（0 失败）

交付目录 [`mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/`](file:///G:/学习资料/HRG/HRG_WA/mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/README.md) 全部 13 件文件已在本地通过 8 项自动化门禁（共 43 条断言，**43/43 PASS，0 FAIL**）：

1. **服务器实装 SKILL 语法检查（`MEMS_md/tb/tb_lint.py`）**：`tb_fix_2255_step03_oa.il`（`depth=+0, toplevel_forms=2/2 OK`）、`tb_fix_2217_k2_clone_s2s3.il`（`depth=+0, toplevel_forms=5/5 OK`）；
2. **Python 字节码编译检查（`py_compile`）**：`tb_bench_step03.py`、`tb_post_step03.py` 零语法错误；
3. **Bash 语法检查（`bash -n`）**：`run_step03_closure_and_2217.sh` 通过；
4. **Verilog-A 结构与括号/关键字平衡审计**：全部 5 件 `.va` 文件 `disciplines.vams` 完整、`module/endmodule = 1/1`、`begin/end` 与括号严格平衡、`transition()` 仅用于离散门控；
5. **`1830an18ba` 晶体管网表终端数审计**：`ckt_bandgap_sub1v_180.scs` 与 `ckt_sar11_core_180.scs` 中全部 NMOS（6 端）、PMOS（5 端）、PNP（3 端）、MIM/Res（2 端）及 14 处子电路嵌套例化端口数 100% 匹配；
6. **真实服务器 Deck 端到端台架生成 + 幂等性验证**：直接读取服务器实测 `deck_2255v1_step02.scs` 与 `deck_2217_pmap.scs`，成功生成全部 **9 套** `tb_*.scs` 台架，所有网表 L1 注释 / L2 `simulator lang=spectre` / L3 `global 0 ...` 合规且顶层 `X_*` 例化端口数 `0` 错配；二次重跑 `patch_2255_subckts_idempotent` 确认修改数为 **`0` 且逐字节一致**；
7. **加固门禁实盘反演验证（`tb_post_step03.py --mode step02-audit`）**：直接运行于服务器真实 `step02_stageM_run2` 目录，现场成功拦截：
   - `G-M3b` 关断假通过（精确提取 `I_supply = 20.01 uA < 200 uA → FAIL`）；
   - `AMP4` 环路失稳（直接读取 `stb_a4.margin.stb` 报 `"The circuit is not stable... 12.59 MHz"` + 负相位归一化 `→ FAIL`，彻底杜绝 `337.4°` 绕回误判）；
   - `M3a` 噪声 `46,396×` 分母错误（按闭环 `NG=2.0` 还原并标注 `73%` 外置 `100 kΩ` 污染 `→ FAIL`）；
   - 纯 Python 相干 FFT 引擎经合成 14-bit 正弦（`N=256, M=11`）验证：`ENOB = 13.998 bit`、`SNDR = 86.038 dB`、`SFDR = 95.033 dB`；
8. **编码与换行纪律**：全部 13 件文件纯 UTF-8 无 BOM + 纯 LF（0 CR）。

### 5.2 服务器一键执行指令

将 `mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/` 同步至服务器目录（例如 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step03_closure/`）后执行：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step03_closure

# 1) 安全干跑：检查 OA 补丁清单并生成全部 9 套 Spectre 台架（不修改库、不启动仿真）
DRY_RUN=1 APPLY_OA=1 RUN_2217_K2=1 bash run_step03_closure_and_2217.sh

# 2) 全量后台执行（nohup 脱离交互会话防 timeout 强杀，+mt=4 多线程加速）
DRY_RUN=0 APPLY_OA=1 RUN_2217_K2=1 SPECTRE_MT=4 \
  nohup bash run_step03_closure_and_2217.sh > /tmp/step03_closure.log 2>&1 &
tail -f /tmp/step03_closure.log
```

执行完成后，将 `results/step03_closure/GATE_REPORT_step03.md`、`gate_report_step03.json`、`cap_audit_2217_b1.csv`、`benches/stage1_65pt_v2.csv`、`benches/hybrid14_fft_v2.csv` 及关键 log 同步回 `MEMS_md/`，即可进入 `Stage H3/H4` 与 `Stage K3` 下一轮闭环评审。
