# 03 · Pipeline / Pipelined-SAR ADC 路线研判、前沿创新、全管公式推导与 Virtuoso 仿真计划

**日期**：2026-12-03  
**审查与设计基准**：活跃主仓 `G:/学习资料/HRG/HRG_WA`（截至提交 `0e5be3e`）、并行工作区 `G:/HRG_WA/mypipe`（`mypipe2217` / `mypipe2255` 774 视图）及 `G:/学习资料` 全量电路与文献资产（`techrevzwb` 五套晶体管级 ADC 工程、SMIC 0.18 µm `ms018_enhanced_v1p11` BSIM4 实提工艺模型、35+ 篇 Pipeline/Pipelined-SAR 文献、`ISSCC2026` 摘要及 Razavi/Sansen/ADI 经典电路库）。  
**数值自洽验证脚本**：[`research/pipeline_sizing_20261203/verify_pipeline_adc_sizing.m`](../research/pipeline_sizing_20261203/verify_pipeline_adc_sizing.m)（MATLAB R2025a 运行通过，完整结果归档于 [`sizing_audit.json`](../research/pipeline_sizing_20261203/sizing_audit.json)）。

---

## 一、全量资产盘点与当前路线深度研判

### 1.1 `G:\学习资料` 与 `HRG_WA` 五套晶体管级 ADC 工程全景审计

在 `G:\学习资料\techrevzwb`、`G:\HRG_WA\mypipe` 与 `G:\学习资料\HRG\HRG_WA` 中，目前已汇集 **5 套完整晶体管级 ADC 工程 + 1 套 SMIC 180 nm 实测 Spectre PDK + 1 套 MATLAB 前景数字校准引擎（`M1+M2`）**。只有把五套资产放在同一把工程尺子下审视，才能做出不走弯路的决策：

| 工程 / 资产路径 | 工艺 / 供电 | 架构与规格 | 当前真实状态 | 战略角色判定 |
|---|---|---|---|---|
| **`mypipe2217`**（源自 `techrevzwb/LTC2217a`） | `1830an18ba` 180 nm（5V/1.8V 混压） | 16-bit、105 MS/s、2.75 Vpp、5 级、1.19 W（230 sch / 7,996 元件） | Phase 0 结构 0 Error；Top DC 20 分钟超时、Tran Jacobian 零对角；`2.75 Vpp`（`0.8875–2.2625 V/端`）与 `1.8 V` 薄栅管存在待测 SOA 冲突（`DSH_md/44`） | **降级为高级架构参考库**（借鉴其 Dither、Trim 与双压接口教训，**不作为博士主攻流片核**） |
| **`mypipe2255`**（源自 `techrevzwb/LTC2255_pipeline`） | `1830an18ba` 180 nm（5V 输入 + 1.8V 核） | 14-bit、125 MS/s、1–2 Vpp、395 mW（48 sch / 1,497 元件） | Phase 0 结构 0 Error；`1 Vpp` 档（`0.65–1.15 V/端`）电压域安全；本地顶层仅显式可见 `U3(STAGE1) → U6(STAGE2)` 两级聚类，需上机追清有效位宽（`codex_md/63, 64`） | **Track I（近期验证主平台）**：W1–W4 最快跑通 Phase 1 电学曲线、实测跨窗记忆并喂入 `mypipe_residue_cal.m` |
| **`techrevzwb/pipeline/Pipelined_ADC`** | **SMIC 0.18 µm `ms018_enhanced_v1p11`**（1.8 V，本机带完整 BSIM4 Spectre 模型！） | 10-bit、80–100 MS/s、1 Vpp、SHA + 1.5b/级 + 2b Flash（37 sch + 15 组 ADE 状态） | 全白盒教科书级电路，自带 `Testbench_OTA_loopgain`（含 `diffstbprobe`）、`Testbench_OTA_SC`、`Testbench_SHA_SC`、`Testbench_stage1to6` | **黄金白盒参考模板 + 工艺建模基线**：提供真实 SMIC BSIM4/MIM2/Pelgrom 参数及直接可复用的子模块拓扑 |
| **`techrevzwb/pipesar/Pipe_SAR`** + `SAR50M` | TSMC 65 nm (`CRN65LP`) | 两级 Pipelined-SAR（含 `amp_gainboost`、`Bootstrap`、`DYSAR6b_200M`、`DAC_7bit`）+ 50 MS/s 10b SAR | 完整 65 nm 晶体管级与教学 PPT，展示“粗 SAR + 残差放大 + 细 SAR”现代混合范式 | **架构迁移范本**：将其两级 Pipelined-SAR 架构正向映射到 180 nm `HRG-PipeSAR-14` |
| **`research/mypipe_calibration_20261130/`** | MATLAB R2025a（浮点 + 定点） | `M1` 逐级 LUT + `M2` 首级分粗码残差斜率校准（`mypipe_residue_cal.m`） | 已完成 4 模型 16 工况回归，揭示高频动态与跨窗首拍 **`23.89 LSB16`** 历史记忆误差，待接入真实 Spectre 残差 CSV | **数字校准底座**：直接承接 Track I 与 Track II 的 Spectre 残差数据并扩充静默槽标定逻辑 |

### 1.2 本轮穿透审计发现的三项关键纠偏

在直接打开 `.tmp_pipe2/*.png` 原图与 `ms018_enhanced_v1p11_spe.mdl/.lib` 实测工艺文件后，本轮核查纠正了既有文档中的 **3 处重要隐患**：

1. **纠正 `DSH_md/37` 对 `Pipelined_ADC/OTA_high_gain` 拓扑的误读**：
   - 旧文档依据小图误判 `OTA_high_gain` 为“NMOS 输入 + 两级 Class-AB 推挽运放（偏置 1.2 mA）”。直接查验 [`ota.png`](../.tmp_pipe2/ota.png) 确认：该电路实际是 **PMOS 差分输入（`PM32/PM33`，`p18, l=180n, nf=20, m=4`）+ 分裂尾电流 CMFB（`PM1` 固定 `vp1` 与 `PM27` 控 `vcmc` 并联，经 `PM31` 级联）+ 双辅助运放增益提升（`aux_amp_n` 驱动 PMOS 共源共栅 `PM7/PM10`，`aux_amp_p` 驱动 NMOS 共源共栅 `NM9/NM11`）的全差分折叠共源共栅 OTA**，底部两折叠支路各 `1.2 mA`，主核总静态电流实际为 **`2.4 mA`**（未计辅助运放与偏置）。同时查验 [`sccmfb.png`](../.tmp_pipe2/sccmfb.png) 确认为 **1:3 电容比（`47.48 fF` vs `142.44 fF`）** 无源电荷共享 SC-CMFB。
2. **揭示 1.8 V 薄栅自举开关的隐藏 `VGB` 过压陷阱**：
   - 传统 Abo-Gray 自举开关（如 [`boot.png`](../.tmp_pipe2/boot.png)）将 `C0` 预充至 `VDD = 1.8 V`，跟踪时主开关栅压抬升至 $V_G = V_{in} + \alpha V_{DD}$。在 `VCM = 0.9 V`、`1.0 Vpp` 输入上边界 $V_{in} = 1.15\text{ V}$ 且 $\alpha = 0.858$ 时，**虽然 $V_{GS} = V_{GD} = 1.545\text{ V} \le 1.8\text{ V}$，但若主开关体端固定接 `VSS`，其栅—体压差高达 $V_{GB} = 2.695\text{ V}$**，直接触发 `1830an18ba` 1.8 V 薄栅管栅氧可靠性（SOA）违例！
   - **彻底解法**（二选一）：① 在 SMIC 180 nm 中主开关改用深 N 阱管 `n18_dnw_ckt` 并将局部 P 阱在跟踪相切换至 $V_{in}$（使 $V_{GB} \equiv V_{GS} = 1.545\text{ V}$ 且彻底消除衬偏效应 $V_{TH}$ 调制）；② 在 `1830an18ba`（5V/1.8V）中主开关采用 **5 V 厚氧管**，同时**严格把 `C_boot` 预充电压限制在 `1.8 V`**（$V_{G,\max} = 2.695\text{ V} \ll 5\text{ V}$），兼得零击穿与低导通电阻。
3. **实提 SMIC 0.18 µm (`ms018_enhanced_v1p11`) 真实工艺与失配常数**：
   - 从本机真实 Spectre 模型卡提取的物理常数汇总于下表（供第三、四章所有公式推导直接代入；同时发现 `n18_ckt`/`p18_ckt` 中 `w` 表示**总宽**而非单指宽，单指宽为 `w/nf`，总并联等效宽为 `w*mr`，迁移至 `1830an18ba` 前务必在 G0 复核 CDF 语义）：

| 器件模型 | $V_{TH0}$ (V) | $t_{oxe}$ (nm) | $C_{ox}$ ($\text{fF}/\mu\text{m}^2$) | $\mu_0 C_{ox}$ / 有效 $K'$ ($\mu\text{A}/\text{V}^2$) | $C_{gdo}, C_{gso}$ ($\text{fF}/\mu\text{m}$) | Pelgrom $A_{VTH}$ ($\text{mV}\cdot\mu\text{m}$, 单管) | $A_{u0}/u_0$ ($\%\cdot\mu\text{m}$) |
|---|---:|---:|---:|---:|---:|---:|---:|
| **`n18_ckt`** (1.8 V NMOS) | `0.4185` | `4.19` | `8.241` | `230.9` / **`195`** | `0.18` | **`3.6`**（差分对 `5.09`） | `0.428%` |
| **`p18_ckt`** (1.8 V PMOS) | `-0.4240` | `4.27` | `8.087` | `76.8` / **`62`** | `0.21` | **`3.0`**（差分对 `4.24`） | `0.400%` |
| **`n33_ckt`** (3.3 V 厚氧参考) | `0.7562` | `6.65` | `5.193` | `178.6` / **`150`** | `0.10` | `8.0` | — |
| **`mim_ckt`** (1 fF MIM) | — | — | `0.969` | `tc1=-22 ppm/°C` | `cvc1=22.7 ppm/V` | $\sigma_C/C = 3.26\times 10^{-13}/A$（$100\ \mu\text{m}^2 \to 0.326\%$） | — |
| **`mim2_ckt`** (2 fF MIM) | — | — | `1.990` | `tc1=+28.7 ppm/°C` | `cvc1=7.68 ppm/V` | $\frac{2.63\times 10^{-16}/A + 2.8\times 10^{-12}/\sqrt{A}}{1.99\times 10^{-3}}$（$100\ \mu\text{m}^2 \to \mathbf{0.146\%}$） | — |

### 1.3 当前路线的核心研判：为什么必须确立“双轨并进（Track I + Track II）”？

结合全角陀螺 `HRG_WA` 的硬系统边界（载波 `6.8 kHz`、帧率 `1700 Hz`、单检测窗 `147.06 µs`、双轴同步 `5.44 MS/s` 800 点或 `10.88 MS/s` 1600 点、`#49/#56/#66` 证实 `10-bit` 短窗低速会反转、`12-bit` 成对增益难过门限、`14–16 bit` 方能保低速精读与弱轴动态范围），我们对三条候选路线给出清晰裁决：

1. **纯复刻商业高速 Pipeline（`mypipe2217 / 2255` 原貌）——适合做工程验证，不足以撑起顶刊电路创新**：
   - `LTC2255`（`395 mW @ 125 MS/s`）与 `LTC2217`（`1.19 W @ 105 MS/s`）是为通信中频设计的超高速重功耗架构，在 `5.44–10.88 MS/s` 陀螺读出中功耗比 180 nm 现代前沿（Wang VLSI 2025：`1.15 mW @ 6 MS/s, 88.8 dB SNDR`）高出 **两个数量级**，在 IEEE TCAS-I/JSSC 审稿中毫无能效优势。
2. **纯单级 14-bit SAR（`DSH_md/31` 的下边界）——在 `14-bit @ 5.44–10.88 MS/s` 明确撞墙**：
   - 既有 [`adc_budget.json`](../research/pipeline_adc_route_20261115/adc_budget.json) 已精确证明：180 nm 单级 14-bit SAR（15 次比较 × 8 ns + 55 ns 跟踪 + 24 ns 开销 = `199 ns`）在 `5.44 MS/s`（周期 `183.8 ns`）已出现 **`-15.2 ns` 负时序余量**；若提至 `10.88 MS/s`（`91.9 ns`）则完全不可实现，且单级 14-bit CDAC 的参考建立与比较器热噪声预算极为苛刻。
3. **最优裁决：双轨并进架构（Track I 借壳收口 + Track II 自主正向原创）**：
   - **Track I（W1–W4 近期实验验证轨）**：锁定 **`mypipe2255`**（停损 `mypipe2217` 7,996 管 Top DC 排查），按 `Phase 1 (G0→G3)` 快速跑出真实 180 nm Spectre 基准、OTA、SHA 与 `U3→U6` 两级残差曲线，实测原生跨窗记忆并用 [`mypipe_residue_cal.m`](../research/mypipe_calibration_20261130/mypipe_residue_cal.m) 完成 `M1+M2` 校准闭环与保护槽清零对比。
   - **Track II（博士原创芯片主线，冲刺 IEEE TCAS-I / TCAS-II / TIM / 博士核心章）**：在 180 nm 1.8 V 工艺下**自主正向设计 `HRG-PipeSAR-14`** —— **面向全角陀螺分时读出的 14-bit、`5.44 / 10.88 MS/s`、无 SHA 底板采样、`5-bit Coarse SAR + G=16 MDAC + 10-bit Fine SAR`（1-bit 级间冗余 + 1-bit 细级冗余）两级 Pipelined-SAR ADC**！
     - 为兼顾“绝对稳健可流片”与“顶刊能效突破”，本设计为 **Stage-1 残差放大器（RA）并行给出两套可插拔晶体管级实现**：
       - **方案 A（稳健工程基线 `ota_gbfc_180`）**：PMOS 输入增益提升折叠共源共栅 OTA + `aux_amp_n/p` + 无源 SC-CMFB（继承并全面升级 `Pipelined_ADC/OTA_high_gain`）；开环增益 `108.2 dB`、`GBW = 810 MHz`、单通道核心功耗 `6.11 mW @ 10.88 MS/s`（`3.1 mW @ 5.44 MS/s`），PVT 极度鲁棒。
       - **方案 B（前沿低功耗创新 `ra_cfia_cls_180`）**：**180 nm 闭环共源共栅浮动反相器（Cascoded FIA）+ 分布式平均相关电平移位（Averaging-CLS）+ 保护槽储能自刷新**；零静态电流、无需独立有源 CMFB、等效增益 **`100.0 dB`**、输入折算噪声更低（`17.4 µVrms`）、单通道核心功耗暴降至 **`0.902 mW @ 10.88 MS/s`（`0.451 mW @ 5.44 MS/s`）**，`1.6 Vpp` 高动态范围档可达 **`SNR = 80.8 dB, ENOB = 13.13, FoMw = 9.2 fJ/step, FoMs = 178.6 dB`**！

```mermaid
flowchart LR
    subgraph T1["Track I：既有库快速电学闭环 (W1-W4)"]
        M2255["mypipe2255 (1 Vpp)<br/>Phase 1 G0→G3"] --> RES["实测 U3→U6 残差 CSV<br/>+ 原生跨窗记忆基线"]
        RES --> CAL["mypipe_residue_cal.m<br/>(M1+M2 定点校准闭环)"]
    end

    subgraph T2["Track II：自主原创 HRG-PipeSAR-14 (180nm, 14b, 5.44/10.88 MS/s)"]
        SW["boot_sw_180<br/>DNW/厚氧自举+底板采样<br/>+ 保护槽清零开关"] --> S1["Stage-1: 5b Coarse SAR<br/>Cs=6.4pF (32×200fF MIM2)<br/>+ 静默槽双极性 C_cal 注入"]
        S1 --> RA{"残差放大器 G=16 (Cf=400fF)<br/>可插拔双方案背靠背对比"}
        RA -->|"方案 A (稳健基准)"| GBFC["ota_gbfc_180<br/>A0=108dB, 5.49mW"]
        RA -->|"方案 B (前沿创新)"| CFIA["ra_cfia_cls_180<br/>C-FIA+CLS, Aeff=100dB<br/>0.28mW @ 10.88M"]
        GBFC --> S2["Stage-2: 10b Fine SAR<br/>Cs2=1.2pF, Double-Tail Comp<br/>1b 内部冗余 (11拍)"]
        CFIA --> S2
        S2 --> DIG["M1+M2 静默槽标定 + 1b 重叠合成<br/>+ 源时间戳/有效窗标记"]
    end

    CAL -.->|"共享校准核与 TDM 评测口径"| DIG
    DIG -.->|"PEX 非线性/噪声回注"| GYRO["HRG_WA 五电极全角闭环记分板"]
```

---

## 二、2023–2026 前沿文献谱系与芯片—系统协同新创新点

### 2.1 近三年顶会顶刊（ISSCC / VLSI / JSSC / TCAS）技术演进对标

综合本机 `G:/学习资料/资料/全角陀螺/pipeline/` 35+ 篇原文、`ISSCC2026-DigestHiRes.pdf` 及 2023–2026 年最新 IEEE 文献检索，全球 Pipeline / Pipelined-SAR ADC 的前沿技术集中在五大方向：

| 文献（年份 / 期刊会议） | 工艺 | 规格（位 / 速率 / SNDR / 功耗） | 核心电路 / 算法技术 | 对本课题 180 nm 陀螺 ADC 的启示 |
|---|---|---|---|---|
| **Wang et al.**, *VLSI 2025*（PKU/Tsinghua，本机有原文） | **180 nm** | **14b / 6 MS/s / 88.8 dB / 1.15 mW** (`FoMw≈11.7 fJ`) | 两级闭环动态残差放大器（前级浮动跨导 + 后级电荷泵浮动反相器）实现高线性满摆幅 | **同工艺同速率最强标杆！** 证明 180 nm 绝非只能做高功耗静态运放；但该文面向通用连续采样，**未涉及 TDM 跨窗突变记忆与静默槽零开销标定** |
| **Tang et al.**, *IEEE JSSC 2023* | 40 nm | Pipelined-SAR 带宽自适应 | **三级共源共栅浮动反相器（Cascoded FIA）** 闭环工作，全动态、速率自适应功耗缩放 | 闭环 C-FIA 零静态电流、天然自偏置输出共模（省去有源 CMFB），可直接降维移植至 180 nm 配合 CLS 达成 `>100 dB` 等效增益 |
| **Park et al.**, *IEEE JSSC 2024* | 65 nm | 高分辨 Pipelined-SAR | **循环充放电 FIA（CC-FIA）** 复用多储能电容使器件稳定工作于亚/中阈值高 $g_m/I_D$ 区 | 在 180 nm 下用合理 $C_{\text{RES}}$ 控制压降 $\Delta V_{\text{RES}} \approx 0.45\text{ V}$，可令 `n18/p18` 稳定锁定在 $g_m/I_D \approx 20\text{ V}^{-1}$ 黄金能效区 |
| **Jiang et al.**, *IEEE JSSC 2023* | 28 nm | 14b / 500 MS/s 单通道 | 自适应偏置 FIA + **混合参考纹波抑制（H-RRM / RRC）** | 参考动态跌落是高速/双通道 SAR-MDAC 失真主因；本设计采用片上 Class-AB FVF 缓冲 + 局部去耦解决双轴同拍串扰 |
| **Tsinghua**, *ISSCC 2025* & **SRingAmp**, *ISSCC 2026* | 28 nm / 先进节点 | 14b / 1 GS/s & 13b / 500 MS/s | **动态死区环形放大器（Dynamic-Deadzone Ringamp）**、**Sturdy Ringamp** 与 **Floating Charge Transferrer (FCT)** | Ringamp 在 180 nm 长沟道下对死区 PVT 极为敏感且速度过剩；相比之下，**C-FIA + Averaging-CLS** 在 180 nm 10 MS/s 下稳定性与可预测性远胜 Ringamp |
| **Hershberg et al.** / **DACLS & WACLS**, *JSSC / TCAS 2023–2025* | 180 nm – 28 nm | 14–15b 高分辨 | **分布式/加权平均相关电平移位（Averaging-CLS / DACLS）** 将放大器等效增益从 $A_0$ 提升至 $\sim A_0^2$ | 极度契合 180 nm 单级动态放大器！仅需增加 `2 pF` 级联移位电容与两相子时钟，即可将单级 `64.5 dB` 放大器等效提升至 **`100 dB`** |
| **Basak et al.**, *IEEE TCAS-II 2025* | 行为/电路 | 共享 RA 流水线 ADC | **共享残差放大器记忆效应解析建模与免复位数字补偿** | 直接对标 `HRG_WA` 分时跨窗首拍 `23.89 LSB16` 记忆问题！但与连续高吞吐场景不同，全角陀螺自带周期性保护槽，可用**物理硬清零 + 数字复核**双杀 |
| **Huang et al.**, *IEEE JSSC 2025*（本机有原文） | **180 nm** | 16b / 5 MS/s / 93.7 dB | 采样电容（20 pF/边）与 1 pF CDAC 解耦 + $kT/C$ 噪声抵消 + 统计残差测量 | 揭示 180 nm 单级 SAR 为压低热噪声付出的前端驱动代价；在 `HRG_WA` 中 800 点相干解调天然提供 `26 dB` 处理增益，无需 20 pF 巨电容拖垮前端 AAF |

### 2.2 面向 `HRG_WA` 全角陀螺的五大原创电路—系统协同创新点

绝不拼凑无源之水的“Trick”，全部创新点均严格遵守 **A×B 交叉范式（由全角陀螺分时物理场景唯一导出，关掉则系统指标量化崩塌）**：

1. **创新点 P1 · 保护槽同步双节点硬清零与储能电容自刷新（Guard-Slot Dual-Node Hard Reset & $C_{\text{RES}}$ Self-Refresh）**
   - **痛点**：`codex_md/64` 与 `mypipe_residue_benchmark.json` 证实，无论静态 LUT (`M1`) 还是分段斜率 (`M2`) 都无法消除上一驱动/通道残余导致的 **`23.89 LSB16` 跨窗首拍记忆误差**。
   - **创新机制**：利用五电极陀螺每帧 `[1800, 2000)` 保护槽前导脉冲 `win_pre_sense`，在有效检测窗开启前 `4–8` 拍内同步闭合：① 首级求和节点 $V_{x+}, V_{x-}$ 差分短接至 $V_{CM}$；② 反馈电容 $C_F$ 与 CLS 电容 $C_{\text{CLS}}$ 极板强制放电归零；③ 方案 B 中 C-FIA 储能电容 $C_{\text{RES}}$ 强制满充至 $V_{DD}$。以 **< 0.3% 面积代价**从物理源头将跨窗首拍记忆由 `23.89 LSB` 压至 **`< 0.05 LSB14`**，无需牺牲宝贵的检测窗首段采样点。
2. **创新点 P2 · 180 nm 闭环共源共栅浮动反相器（C-FIA）融合平均相关电平移位（Averaging-CLS）的零静流高线性残差级**
   - **痛点**：传统 180 nm 高增益折叠共源共栅运放（如 `OTA_high_gain`、`AMPLIFIER1`）为兼顾 14-bit 增益与建立，需耗电 `5–15 mW`/级且必须配置高复杂度 SC-CMFB 与双辅助运放。
   - **创新机制**：在 180 nm 成熟节点采用互补电流复用 **共源共栅 FIA（`MN_in/MP_in + MN_c/MP_c`）**，由浮动储能电容 $C_{\text{RES}} = 32\text{ pF}$ 供电，强制 $I_{Dp} \equiv I_{Dn}$ 实现**原生免有源 CMFB 输出共模自稳定**；并嵌入二相 **Averaging-CLS（`C_CLS = 2.0 pF`）**，将单级 `64.5 dB` 动态增益在保持满幅线性下平方倍增至 **`100.0 dB`**！在 `10.88 MS/s` 下 RA 功耗仅 **`0.282 mW`**（`5.44 MS/s` 仅 **`0.141 mW`**），相比方案 A 静态 GBFC-OTA **功耗降低 19.5 倍、输入折算热噪声反而再降 40%（`29.2 → 17.4 µVrms`）**！
3. **创新点 P3 · 利用陀螺天然 75% 非检测静默窗的双极性确定性前景/准后台自校准（Idle-Slot Deterministic Bipolar Calibration）**
   - **痛点**：常规后台校准需持续注入随机 Dither（损失动态范围且需数百万拍才收敛），且全角陀螺 `6.8 kHz` 窄带信号激励严重不足（极易导致校准矩阵秩亏）。
   - **创新机制**：全角分时陀螺每帧 `[0, 800)` 驱动窗期间 ADC 处于闲置态！通过片上极简双极性标定注入网络（`±V_cal` 经 `C_cal` 注入或切入已知参考梯），每帧静默窗执行 `16–32` 拍确定性码字遍历，无需停机、不占检测动态范围，即可在 `< 0.1 s` 内在线跟踪更新 `M1+M2` 逐码电容失配（消除 SMIC MIM2 `1.49 LSB14` 未校准 INL）及 C-FIA / GBFC 温漂级间增益，且在帧边界原子切换冻结系数。
4. **创新点 P4 · 无 SHA 底板采样 5b+10b 架构与双通道对称 FVF 局部隔离参考缓冲**
   - **创新机制**：相比 `LTC2255 / Pipelined_ADC` 独立前置 SHA，两级 Pipelined-SAR 让 5-bit 粗 SAR 与 MDAC 共享同一组 `6.4 pF` 底板采样 CDAC，**天然零孔径失配、直接砍半前置 $kT/C$ 噪声并节省 ~40% 系统功耗**；同时为 X/Y 双轴同步读出配备对称低阻 Class-AB 翻转电压跟随器（FVF，$R_{\text{out,cl}} = 10\ \Omega, \tau_{\text{rec}} = 2.0\text{ ns}$）+ `200 pF` 局部去耦，将双轴同拍最大码跳参考串扰压至 `< 0.05 LSB14`。
5. **创新点 P5 · 面向“起振复驱 / 稳态全角导航”的采样率自适应功耗缩放与位宽门控**
   - **创新机制**：C-FIA 与双尾比较器均为全动态零静态功耗电路，核心功耗严格满足 $P_{\text{core}} \propto f_s$。在起振或大角速率粗跟踪态切至 `5.44 MS/s`（核心 `0.45 mW`/轴），在超低速零偏精测态切至 `10.88 MS/s`（1600 点/载波周期，核心 `0.90 mW`/轴，处理增益再提 `3 dB`），同一套芯片无需更改偏置即可全动态自适应。

---

## 三、完整解析公式推导体系

本章所有推导均以 **`HRG-PipeSAR-14`（180 nm, $V_{DD}=1.8\text{ V}, V_{CM}=0.9\text{ V}, V_{FS,pp}=1.0\text{ V}$ 基准 / $1.6\text{ V}$ 高动态档, $f_s = 10.88\text{ MS/s}$ 标称 / $5.44\text{ MS/s}$ 陀螺基线）** 为主轴，全部数值已在 [`verify_pipeline_adc_sizing.m`](../research/pipeline_sizing_20261203/verify_pipeline_adc_sizing.m) 中完成闭式核验。

### 3.1 系统噪声预算、MIM2 失配界与全角陀螺角度噪声传播

1. **量化单位与有效分辨率**：
   $$V_{\text{LSB}} = \frac{V_{FS,pp}}{2^N} = \frac{1.0\text{ V}}{2^{14}} = 61.035\ \mu\text{V}, \qquad \sigma_q = \frac{V_{\text{LSB}}}{\sqrt{12}} = 17.62\ \mu\text{V}_{\text{rms}}$$
2. **无 SHA 全差分底板采样 $kT/C$ 热噪声**：
   每侧总采样电容为 $C_{S1} = 32 C_u = 32 \times 200\text{ fF} = 6.4\text{ pF}$（采用 SMIC `mim2_ckt` $1.99\text{ fF}/\mu\text{m}^2$，单位单元尺寸 $10.025\ \mu\text{m} \times 10.025\ \mu\text{m}$）。差分双端采样噪声互不相关，故输入折算热噪声有效值为：
   $$\sigma_{kT/C,1} = \sqrt{\frac{2 k_B T}{C_{S1}}} = \sqrt{\frac{2 \times 1.38065\times 10^{-23} \times 300.15}{6.4\times 10^{-12}}} = 35.99\ \mu\text{V}_{\text{rms}}$$
   后级 Stage-2（10-bit 细 SAR，$C_{S2} = 1.2\text{ pF}$/边）的采样噪声与比较器噪声（$\sigma_{\text{comp2}} = 54.7\ \mu\text{V}_{\text{rms}}$）经首级增益 $G_1 = 16$ 折返至总输入端后被大幅压制：
   $$\sigma_{kT/C,2,\text{in}} = \frac{1}{G_1}\sqrt{\frac{2 k_B T}{C_{S2}}} = \frac{83.11\ \mu\text{V}}{16} = 5.19\ \mu\text{V}_{\text{rms}}, \qquad \sigma_{\text{comp2,in}} = \frac{54.7\ \mu\text{V}}{16} = 3.42\ \mu\text{V}_{\text{rms}}$$
3. **总输入折算噪声、SNR 与全角陀螺 800 点解调角噪声**：
   $$\sigma_{\text{tot}} = \sqrt{\sigma_q^2 + \sigma_{kT/C,1}^2 + \sigma_{\text{RA,in}}^2 + \sigma_{kT/C,2,\text{in}}^2 + \sigma_{\text{comp2,in}}^2 + \sigma_{\text{ref,in}}^2}$$
   代入 $\sigma_{\text{ref,in}} = 15.0\ \mu\text{V}_{\text{rms}}$ 及两套残差放大器实算噪声（方案 A GBFC：$\sigma_{\text{RA,in}} = 29.24\ \mu\text{V}_{\text{rms}}$；方案 B C-FIA：$\sigma_{\text{RA,in}} = 17.43\ \mu\text{V}_{\text{rms}}$）：
   - **方案 A（GBFC, 1.0 Vpp）**：$\sigma_{\text{tot}} = 52.19\ \mu\text{V}_{\text{rms}}$，$\text{SNR} = 20\log_{10}\!\left(\frac{0.5/\sqrt{2}}{52.19\times 10^{-6}}\right) = \mathbf{76.62\text{ dB}}$（$\text{ENOB} = \mathbf{12.43}$）；
   - **方案 B（C-FIA, 1.0 Vpp）**：$\sigma_{\text{tot}} = 46.62\ \mu\text{V}_{\text{rms}}$，$\text{SNR} = \mathbf{77.60\text{ dB}}$（$\text{ENOB} = \mathbf{12.60}$）；
   - **方案 B（C-FIA, 1.6 Vpp 高动态档）**：$\text{SNR} = \mathbf{80.81\text{ dB}}$（$\text{ENOB} = \mathbf{13.13}$）。
   - **向全角陀螺驻波角传播**：单窗 $N_w = 800$ 拍（`5.44 MS/s`）正交解调 $I/Q$ 分量白噪声标准差为 $\sigma_{IQ} = \sigma_{\text{tot}}\sqrt{2/N_w} = 46.62 \times 0.05 = \mathbf{2.33\ \mu\text{V}_{\text{rms}}}$，经全角雅可比 $\delta\theta \approx \sigma_{IQ}/(2 A_{\text{sig}})$（满幅 $A_{\text{sig}} = 0.5\text{ V}$）折算仅 **`0.0023 mrad`**（比系统 `1 mrad` 预算低 **430 倍**），即使在弱轴缩幅 `20×` 时仍保持 `< 0.05 mrad`！
4. **SMIC `mim2_ckt` 单位电容失配与未校准 INL 界（证明数字校准必要性）**：
   依据提取的 SMIC `mim2_ckt` 失配公式，面积 $A = 100\ \mu\text{m}^2$（$200\text{ fF}$）单电容相对标准差为：
   $$\frac{\sigma(C_u)}{C_u} = \frac{1}{C_0}\left(\frac{a_{c0}}{A} + \frac{b_{c0}}{\sqrt{A}}\right) = \frac{2.63\times 10^{-6} + 2.80\times 10^{-7}}{1.99\times 10^{-3}} = \mathbf{0.146\%}$$
   全差分 5-bit CDAC（$N_u = 32$）在 MSB 中点翻转时的未校准 $1\sigma$ INL 为：
   $$\sigma_{\text{INL,MSB}} = \frac{1}{2\sqrt{2 N_u}} \cdot \frac{\sigma(C_u)}{C_u} \cdot 2^{14} = \frac{0.00146}{16} \times 16384 = \mathbf{1.49\text{ LSB}_{14}}$$
   $3\sigma$ 达 **`4.48 LSB14`**，说明在 180 nm 下不经校准无法单靠 MIM 匹配达到 14-bit 线性度——这从物理上严谨论证了 **创新点 P3（静默槽 `M1+M2` 校准）** 的必要性！

### 3.2 Stage-1 电荷转移型 MDAC 电荷守恒与 1-bit 冗余包络推导

采用 **5-bit 粗 SAR（$32 C_u$ 阵列）+ 独立复位反馈电容 $C_F = 2 C_u$** 的非翻转电荷转移结构（单端对 $V_{CM}$ 书写，全差分完全对称）：

1. **采样相 $\Phi_s$**：所有 $32 C_u$ 底板接 $V_{in}$，顶板（求和节点 $V_x$）经底板提前关断开关接 $V_{CM}$；同时 $C_F$ 两端均短接至 $V_{CM}$ 清零（$Q_{C_F} = 0$）。求和节点总存储电荷：
   $$Q_{\text{tot}}(\Phi_s) = C_{S1}(V_{CM} - V_{in})$$
2. **粗量化相 $\Phi_{\text{SAR1}}$**：顶板悬空，底板逐位切换 $V_{REFP}/V_{REFN}$ 完成 5 次二进制比较（含 32 个状态，$V_{DAC1} \in [-V_{FS}/2, +V_{FS}/2]$），理想量化残差满足 $|V_{in} - V_{DAC1}| \le V_{FS}/64$。
3. **残差放大相 $\Phi_{\text{amp}}$**：将 $C_F$ 跨接于 $V_x$ 与放大器输出 $V_{\text{out}}$ 之间。设放大器开环直流增益为 $A_0$（虚地残压 $v_x = V_x - V_{CM} = -v_{\text{out}}/A_0$），求和节点寄生电容为 $C_{p,\text{in}}$（含输入管栅电容与走线寄生）。由电荷守恒 $Q_{\text{tot}}(\Phi_{\text{amp}}) = Q_{\text{tot}}(\Phi_s)$：
   $$C_{S1}\!\left(v_x - v_{DAC1}\right) + C_F\!\left(v_x - v_{\text{out}}\right) + C_{p,\text{in}} v_x = -C_{S1} v_{in}$$
   代入 $v_x = -v_{\text{out}}/A_0$ 整理得精确闭环残差传递函数：
   $$v_{\text{out}} = \frac{\dfrac{C_{S1}}{C_F}\left(v_{in} - v_{DAC1}\right)}{1 + \dfrac{1}{A_0 \beta}} = \frac{16\left(v_{in} - v_{DAC1}\right)}{1 + \dfrac{1}{A_0 \beta}}, \qquad \beta \triangleq \frac{C_F}{C_{S1} + C_F + C_{p,\text{in}}}$$
4. **总位宽与 1-bit 级间冗余容限**：
   - 总分辨率严格满足 $N_{\text{total}} = \log_2(G_1) + N_2 = \log_2(16) + 10 = \mathbf{14\text{ bit}}$。
   - 理想残差仅占后级满量程的一半：$|v_{\text{out,ideal}}| \le 16 \times \frac{V_{FS}}{64} = \frac{V_{FS}}{4}$（即 $\pm 0.25\text{ V}$ 差分）；留出的另外半量程允许首级 5-bit 粗比较器失调、粗 CDAC 未完全建立等合成误差高达：
     $$|\Delta V_{\text{coarse,max}}| = \frac{V_{FS}}{64} = \mathbf{\pm 15.625\text{ mV}}$$
     而不会导致残差冲出 Stage-2 满量程 $\pm 0.5\text{ V}$（本设计粗比较器 $3\sigma$ 失调仅 `~9 mV`，留足近 `2×` 冗余保护）！
5. **有限增益误差与非线性约束**：
   一阶静态相对增益误差为 $\epsilon_G = -\frac{1}{A_0 \beta}$。尽管静态线性增益偏差可由 `M1+M2` 数字标定 100% 吸收，但跨摆幅的三次非线性失真（Gain Compression）无法由一阶线性系数完全消除，其近似谐波抑制满足 $\text{HD}_3 \approx \frac{1}{4}\frac{\Delta A_0/A_0}{A_0 \beta}$。要求未校准动态误差与三阶失真均低于 `14-bit`（`<-95 dB`），导出开环直流增益硬门槛：
   $$A_0 \ge \frac{1}{\beta \cdot 2\times 10^{-4}} \approx 9.2\times 10^4 \approx \mathbf{99.3\text{ dB}}$$
   （方案 A GBFC 做到 **`108.2 dB`**，方案 B C-FIA+CLS 做到 **`100.0 dB`**，双双过线！）

### 3.3 自举采样开关（`boot_sw_180`）物理方程与 SOA 验证

1. **跟踪时间与导通电阻上限**：
   在 `10.88 MS/s` 下分配采样跟踪窗 $t_{\text{track}} = 24\text{ ns}$，要求满幅阶跃建立至 `0.05 LSB14`（`3.05 µV`）：
   $$n_\tau = \ln\!\left(\frac{1.0\text{ V}}{0.05 \times 61.035\ \mu\text{V}}\right) = 12.70 \implies \tau_{\max} = \frac{24\text{ ns}}{12.70} = 1.890\text{ ns}, \qquad R_{\text{tot},\max} = \frac{\tau_{\max}}{C_{S1}} = 295.3\ \Omega$$
   扣除前端源阻与走线（$\le 60\ \Omega$/边），并保留 `>9×` 带宽余量抑制采样非线性，锁定主开关导通电阻 $R_{\text{on}} \le 25\ \Omega$。
2. **自举电荷共享与恒定过驱动方程**：
   预充相 $C_{\text{boot}}$ 充至 $V_{DD}$；跟踪相与主开关栅电容 $C_{g,\text{sw}} = W L C_{ox} + 2 W C_{gdo}$ 及寄生 $C_{\text{par}}$ 共享电荷：
   $$V_{GS,\text{boot}} = \frac{C_{\text{boot}}}{C_{\text{boot}} + C_{g,\text{sw}} + C_{\text{par}}} V_{DD} = \alpha_{\text{boot}} V_{DD}$$
   取 $W/L = 64\ \mu\text{m}/0.18\ \mu\text{m}$（$C_{g,\text{sw}} = 118\text{ fF}$）、$C_{\text{boot}} = 1.2\text{ pF}$、$C_{\text{par}} \approx 80\text{ fF}$，得 $\alpha_{\text{boot}} = 0.8584$，$V_{GS,\text{boot}} = \mathbf{1.545\text{ V}}$。
   - **DNW 衬底跟随型（`n18_dnw_ckt`）**：体端在跟踪相接 $V_{in}$，衬偏系数 $\gamma_b \to 0$，$V_{TH} \equiv 0.4185\text{ V}$ 严格恒定：
     $$R_{\text{on,DNW}} = \frac{1}{K'_n (W/L)(V_{GS,\text{boot}} - V_{TH0})} = \frac{1}{195\times 10^{-6} \times 355.6 \times 1.1265} = \mathbf{12.80\ \Omega}$$
     全量程 $V_{in} \in [0.65, 1.15]\text{ V}$ 内各端间压差满足 $|V_{GS}| = |V_{GD}| = |V_{GB}| = 1.545\text{ V} \le 1.8\text{ V}$，**0 SOA 违例**且 $R_{\text{on}}$ 调制趋零（三阶谐波 $\text{HD}_3 < -110\text{ dB}$）。
   - **无 DNW 对照与 `1830an18ba` 5 V 厚氧映射**：若无 DNW（体接 `VSS`），$V_{GB,\max} = 1.15 + 1.545 = \mathbf{2.695\text{ V}}$ 触发 1.8 V 违例；在 `1830an18ba` 中换用 5 V/3.3 V 厚氧主开关（$W/L = 160\ \mu\text{m}/0.50\ \mu\text{m}$，$C_{\text{boot}}$ 仍预充 **1.8 V**），得 $R_{\text{on,IO}} = \mathbf{26.25\ \Omega}$ 且全部端压低于额定值 55%。
   - **底板采样零信号相关注入**：顶板复位开关提前 `~1 ns`（$\Phi_{sa}$）关断，此时顶板恒定在 $V_{CM} = 0.9\text{ V}$，注入电荷 $Q_{\text{inj}} = \frac{1}{2} W L C_{ox}(V_{DD} - V_{CM} - V_{TH})$ 仅产生恒定共模偏移，经全差分结构抵消。

### 3.4 方案 A：PMOS 输入增益提升折叠共源共栅 OTA（`ota_gbfc_180`）解析推导

1. **为什么选 PMOS 输入折叠共源共栅（而非 NMOS 输入）？**
   - ① **次极点优势**：折叠支路共源共栅管 `MN3/MN4` 为高迁移率 NMOS（$\mu_n/\mu_p \approx 3.1$），在更小寄生电容下产生极大 $g_{m3}$，将折叠节点非主极点 $\omega_{p2} = g_{m3}/C_{\text{fold}}$ 推高至 **`2.54 GHz`**（相位裕度达 **`79°`**）；
   - ② **1/f 闪烁噪声优势**：全角陀螺载波仅 `6.8 kHz`，PMOS 输入对（$W L = 80\ \mu\text{m}^2$）本征 $1/f$ 拐点频率远低于 NMOS，且具备 `0.47 mV` 超低 $1\sigma$ 失调；
   - ③ **输入共模裕度**：$V_{CM} = 0.9\text{ V}$ 时，输入对 $V_{SG1} = 0.424 + 0.123 = 0.547\text{ V}$，尾节点位于 $1.447\text{ V}$，留给长沟道尾电流源 `MP0`（$V_{ov0} = 0.183\text{ V}$）高达 **`170 mV`** 饱和裕量。
2. **闭环建立时间、GBW 与有效负载推导**：
   放大相等效输出负载电容为：
   $$C_{L,\text{eff}} = C_{S2} + C_{\text{cmfb}} + C_{\text{par,out}} + C_F(1 - \beta) = 1.20 + 0.16 + 0.18 + 0.40(1 - 0.0543) = \mathbf{1.918\text{ pF}}$$
   分配 `10.88 MS/s` 放大窗 $t_{\text{amp}} = 42\text{ ns}$，扣除压摆时间 $t_{\text{slew}} \approx 0.74\text{ ns}$ 与裕量得线性建立窗 $t_{\text{lin}} = 36\text{ ns}$。为使 `0.5 V` 最坏输出阶跃残余低于 `0.10 LSB14`（输出端 $97.66\ \mu\text{V}$）：
   $$n_\tau = \ln\!\left(\frac{0.50}{97.66\times 10^{-6}}\right) = 8.54 \implies f_{cl,\min} = \frac{8.54}{2\pi \times 36\text{ ns}} = 37.8\text{ MHz}$$
   取设计余量令 $g_{m1} = 9.76\text{ mS}$（$I_{D1} = 600\ \mu\text{A}$/边，$g_m/I_D = 16.3\text{ V}^{-1}$）：
   $$\text{GBW} = \frac{g_{m1}}{2\pi C_{L,\text{eff}}} = \mathbf{809.7\text{ MHz}}, \qquad f_{cl} = \beta \cdot \text{GBW} = \mathbf{43.97\text{ MHz}} \implies \tau_{cl} = 3.62\text{ ns}$$
   实得线性建立数 $36 / 3.62 = \mathbf{9.95\tau}$（建立误差仅 `0.047 LSB14`！）。
3. **折叠支路防截止与噪声优化双定律（MATLAB 迭代验证的精髓）**：
   - **防压摆截止定律**：令折叠支路电流 $I_{D,\text{out}} = 650\ \mu\text{A}$，底部电流沉 `MN1/MN2` 电流 $I_{D,n1} = I_{D1} + I_{D,\text{out}} = 1.25\text{ mA} > I_{\text{tail}} = 1.20\text{ mA}$，即使全差分大阶跃瞬间全尾流偏转至单侧，`MN3/MN4` 仍保持 `≥50 µA` 导通，**彻底杜绝关断恢复毛刺**！差模压摆率 $\text{SR}_{\text{diff}} = 2 I_{D,\text{out}}/C_{L,\text{eff}} = \mathbf{678\text{ V}/\mu\text{s}}$。
   - **热噪声最小化定律**：折叠共源共栅全差分闭环积分输出噪声折算回 ADC 输入为：
     $$\sigma_{\text{OTA,in}} = \frac{1}{G_1}\sqrt{\frac{2 k_B T \gamma_p \cdot \text{NF}}{\beta C_{L,\text{eff}}}}, \qquad \text{NF} = 1 + \frac{\gamma_n}{\gamma_p}\frac{g_{m,n1}}{g_{m1}} + \frac{g_{m,p5}}{g_{m1}}$$
     关键在于：**故意选用长沟道（$L = 0.72\ \mu\text{m}$）、高过驱动（$V_{ov,n1} = 0.240\text{ V}, V_{ov,p5} = 0.251\text{ V}$，即低 $g_m/I_D \approx 8\text{ V}^{-1}$）制作底部/顶部电流源 `MN1/MP5`**，将 $\text{NF}$ 从普通设计的 `3.21` 压降至 **`2.50`**，输入折算热噪声严格控制在 **`29.24 µVrms`**（$< 30\ \mu\text{V}$ 预算），同时保留每端 $0.369\text{–}1.409\text{ V}$（差分 **`2.08 Vpp`**）宽线性摆幅！
4. **增益提升辅助运放（Bult-Geelen Doublet 稳定性约束）**：
   开环输出阻抗经辅助运放 $A_{\text{aux},n}, A_{\text{aux},p} \approx 52\text{ dB}\ (400\text{ V/V})$ 提升后：
   $$A_{0,\text{boost}} = g_{m1}\left[\left(A_{\text{aux},n} g_{m3} r_{o3} (r_{o1}\parallel r_{o,n1})\right) \parallel \left(A_{\text{aux},p} g_{m7} r_{o7} r_{o5}\right)\right] = \mathbf{108.2\text{ dB}}$$
   为防止局部增强环引入慢建立零极点偶极子（Doublet），辅助运放单位增益带宽必须严格落在主闭环带宽与主次极点之间：
   $$f_{cl}\ (44\text{ MHz}) \ll f_{u,\text{aux},n}\ (\mathbf{305\text{ MHz}}),\ f_{u,\text{aux},p}\ (\mathbf{211\text{ MHz}}) \ll f_{p2,\text{main}}\ (\mathbf{2.54\text{ GHz}})$$
5. **无源 SC-CMFB 离散收敛极点**：
   复用 `Pipelined_ADC` 验证过的 1:3 电容比架构（连续感测电容 $C_1 = 60\text{ fF}$，开关刷新电容 $C_2 = 180\text{ fF}$），每拍共模误差按离散极点 $z_p = \frac{C_1}{C_1 + C_2} = 0.25$ 指数衰减（3 拍衰减至 `1.5%`），且采用底部 `MN1` **25% 支路（`W=40u`）分流控共模**，消除全电流源共模过冲。

### 3.5 方案 B：180 nm 闭环共源共栅浮动反相器 + 平均相关电平移位（`ra_cfia_cls_180`）解析推导

1. **工作原理与自稳定输出共模**：
   采样与粗 SAR 期间，储能电容 $C_{\text{RES}}$ 两端分别由预充开关接至 $V_{DD} = 1.8\text{ V}$ 与 `VSS = 0 V`；进入放大相 $\Phi_{\text{amp}}$ 后断开电源，由浮空的 $C_{\text{RES}}$ 单独给全差分共源共栅 CMOS 反相器核（`MN_in/MP_in + MN_c/MP_c`）供电。由于浮空电容满足 $i_{V_{DD,\text{flt}}}(t) \equiv i_{V_{SS,\text{flt}}}(t)$，根据电荷守恒：
   $$I_{Dp+} + I_{Dp-} \equiv I_{Dn+} + I_{Dn-} \implies \frac{d}{dt}\!\left(\frac{V_{\text{out}+} + V_{\text{out}-}}{2}\right) \equiv 0$$
   **完全不需要任何独立有源 CMFB 运放即可天然锁死输出共模在 $V_{CM} = 0.9\text{ V}$**！
2. **动态电流复用跨导、储能电容 $C_{\text{RES}}$ 与功耗律**：
   设放大相 $t_{\text{amp}} = 40\text{ ns}$ 内单侧平均动态电流 $I_{D,\text{avg}} = 180\ \mu\text{A}$。因 $V_{\text{RES}}(t)$ 从 $1.8\text{ V}$ 缓降至 $1.35\text{ V}$（压降 $\Delta V_{\text{RES}} = 0.45\text{ V}$），互补管自然工作于高能效弱/中反型区（$g_m/I_D \approx 20\text{ V}^{-1}$），且 NMOS 与 PMOS 跨导直接叠加实现 **2 倍电流复用**：
   $$g_{m,\text{eff,avg}} = g_{mn,\text{avg}} + g_{mp,\text{avg}} = 2 \cdot (g_m/I_D) \cdot I_{D,\text{avg}} = \mathbf{7.20\text{ mS}}$$
   由此唯一确定储能电容尺寸与严格正比于采样率的动态功耗：
   $$C_{\text{RES}} = \frac{2 I_{D,\text{avg}} t_{\text{amp}}}{\Delta V_{\text{RES}}} = \frac{2 \times 180\ \mu\text{A} \times 40\text{ ns}}{0.45\text{ V}} = \mathbf{32.0\text{ pF}}$$
   $$E_{\text{conv}} = C_{\text{RES}} V_{DD} \Delta V_{\text{RES}} = \mathbf{25.92\text{ pJ/次}}, \qquad P_{\text{RA}} = E_{\text{conv}} f_s = \begin{cases}\mathbf{0.282\text{ mW}} & (f_s = 10.88\text{ MS/s}) \\ \mathbf{0.141\text{ mW}} & (f_s = 5.44\text{ MS/s})\end{cases}$$
3. **单级增益与 Averaging-CLS 平方倍增方程**：
   取 $L = 0.30\ \mu\text{m}$ 共源共栅反相器，单级动态开环增益 $A_{0,1} = g_{m,\text{eff}}(g_{mc,n} r_{o,n}^2 \parallel g_{mc,p} r_{o,p}^2) \approx \mathbf{64.5\text{ dB}}$（$1680\text{ V/V}$）。
   引入 **二相相关电平移位（CLS，$C_{\text{CLS}} = 2.0\text{ pF}$/边）**：
   - **估计相 $\Phi_{\text{est}}$（`16 ns`）**：$C_{\text{CLS}}$ 并接至输出端，粗建立残差电压 $v_{\text{est}} \approx \frac{G_1}{1 + 1/(A_{0,1}\beta)} v_{\text{res,in}}$ 并存储于 $C_{\text{CLS}}$；
   - **移位相 $\Phi_{\text{cls}}$（`24 ns`）**：将 $C_{\text{CLS}}$ 串联插入放大器输出与 $C_F/C_{S2}$ 之间，此时放大器真实输出摆幅几乎归零（回到最线性、增益最高的中点 `0.9 V`！），等效开环增益平方级暴增：
     $$A_{\text{eff,CLS}} = A_{0,1}\!\left(1 + A_{0,1}\beta \cdot \frac{C_{\text{CLS}}}{C_{\text{CLS}} + C_{S2}}\right) = 1680 \times \left(1 + 1680 \times 0.0555 \times \frac{2.0}{3.2}\right) \approx 9.95\times 10^4 = \mathbf{100.0\text{ dB}}$$
4. **电流复用超低热噪声优势**：
   无折叠电流沉附加噪声（噪声系数较 GBFC 暴降 ~2.8 倍），输入折算等效热噪声仅：
   $$\sigma_{\text{CFIA,in}} = \frac{1}{G_1}\sqrt{\frac{2 k_B T \gamma_{\text{eff}}}{\beta C_{L,\text{eff}}}} = \mathbf{17.43\ \mu\text{V}_{\text{rms}}}$$

### 3.6 双尾动态比较器（`comp_dt_180`）噪声、失调与再生时间推导

针对 Stage-2 10-bit 细 SAR（1 LSB = `0.977 mV`，要求 $\sigma_{n,\text{comp}} < 60\ \mu\text{V}_{\text{rms}}$，回踢最小化），采用两级分离 **Double-Tail Dynamic Comparator**：

1. **前级动态积分增益与输入折算热噪声（van Elzakker 精确公式）**：
   前级尾电流 $I_{\text{pre}} = 300\ \mu\text{A}$，积分节点 $f_n/f_p$ 总电容 $C_{fn} = 220\text{ fF}$（含显式 `175 fF` MIM2 降噪电容），共模下降 $\Delta V_{CM} = 0.70\text{ V}$ 触发后级锁存：
   $$t_{\text{int}} = \frac{C_{fn}\Delta V_{CM}}{I_{\text{pre}}/2} = \mathbf{1.03\text{ ns}}, \qquad A_{\text{pre}} = \left(\frac{g_m}{I_D}\right)_{\text{in}} \Delta V_{CM} = 18 \times 0.70 = \mathbf{12.6\text{ V/V}\ (22.0\text{ dB})}$$
   $$\sigma_{n,\text{comp}} = \sqrt{\frac{2 k_B T \gamma_n}{C_{fn} \cdot (g_m/I_D)_{\text{in}} \cdot \Delta V_{CM}}} = \mathbf{54.7\ \mu\text{V}_{\text{rms}}}$$
2. **SMIC 真实 Pelgrom 失调方差**：
   取输入对 `MN_in1/2` 尺寸 $W/L = 24\ \mu\text{m}/0.24\ \mu\text{m}$（$A = 5.76\ \mu\text{m}^2$），代入实提 $A_{VTH,n18} = 3.6\text{ mV}\cdot\mu\text{m}$：
   $$\sigma(V_{os}) = \frac{\sqrt{2}\,A_{VTH,n18}}{\sqrt{W_{\text{in}} L_{\text{in}}}} = \frac{5.091\text{ mV}\cdot\mu\text{m}}{2.40\ \mu\text{m}} = \mathbf{2.12\text{ mV}}$$
   （由于细级失调仅表现为整机固定直流偏置，不影响线性度；Stage-1 粗比较器按 0.5× 面积缩放得 $\sigma(V_{os}) \approx 3.0\text{ mV}$，$3\sigma = 9\text{ mV} < 15.6\text{ mV}$ 冗余界！）
3. **锁存再生时间与亚稳态裕度**：
   锁存级节点电容 $C_{\text{lat}} = 30\text{ fF}$，交叉耦合等效跨导 $g_{m,\text{lat}} = 2.0\text{ mS} \implies \tau_{\text{reg}} = 15\text{ ps}$。对最坏 `0.1 LSB_fine`（$100\ \mu\text{V}$）输入：
   $$t_{\text{reg}} = \tau_{\text{reg}}\ln\!\left(\frac{V_{DD}/2}{A_{\text{pre}} \cdot 100\ \mu\text{V}}\right) = 15\text{ ps}\times 6.57 = \mathbf{0.10\text{ ns}}, \qquad t_{\text{dec,tot}} = t_{\text{int}} + t_{\text{reg}} \approx \mathbf{1.13\text{ ns}} \ll 5.5\text{ ns}$$

### 3.7 Class-AB 翻转电压跟随器（FVF）参考缓冲（`ref_buf_180`）推导

设 `REFH = 1.40 V`、`REFL = 0.40 V`（$V_{REF,\text{diff}} = 1.00\text{ V}$）。Stage-1 MSB 翻转最坏抽电荷 $Q_{\max} = C_{S1} \cdot 0.5\text{ V} = 3.2\text{ pC}$。片上局部去耦取 $C_{\text{dec}} = 200\text{ pF}$：
1. **瞬时初始跌落**：$\Delta V_{\text{droop},0} = \frac{Q_{\max}}{C_{\text{dec}}} = \mathbf{16.0\text{ mV}}$；
2. **下一孔径恢复（`0.10 LSB14 = 6.10 µV`，可用恢复窗 `40 ns`）**：
   $$n_\tau = \ln\!\left(\frac{16.0\text{ mV}}{6.10\ \mu\text{V}}\right) = 7.87 \implies \tau_{\text{rec},\max} = 5.08\text{ ns} \implies R_{\text{out,cl}} \le \frac{\tau_{\text{rec},\max}}{C_{\text{dec}}} = 25.4\ \Omega$$
3. **双极性 FVF 闭环输出阻抗设计**：
   对 `REFH = 1.40 V` 采用 PMOS 调整管 `MP_buf`（$V_{SD} = 0.40\text{ V}$ 饱和裕度充足！避免 NMOS 源随器 $V_{GS}$ 裕量不足），对 `REFL = 0.40 V` 采用对称 NMOS 调整管 `MN_buf`（$V_{DS} = 0.40\text{ V}$）。每轨静态电流 $I_{Dq} = 400\ \mu\text{A}$、$V_{ov} = 0.16\text{ V} \implies g_{m,\text{pass}} = 5.0\text{ mS}$；经局部 FVF 误差环路增益 $A_{\text{FVF}} \approx 20\text{ V/V}$ 反馈后：
   $$R_{\text{out,cl}} \approx \frac{1}{A_{\text{FVF}} \cdot g_{m,\text{pass}}} = \mathbf{10.0\ \Omega} \implies \tau_{\text{rec}} = R_{\text{out,cl}} C_{\text{dec}} = \mathbf{2.00\text{ ns}}$$
   在 `40 ns` 内经历 **`20τ`**，残余参考误差 `< 0.001 µV`，双通道共用时总静态功耗仅 **`1.80 mW`**！

---

## 四、仿真电路全晶体管与无源器件精确参数选取表

> **重要工艺语义说明**：下表所有 $W$ 均按 SMIC `ms018_enhanced_v1p11` (`n18_ckt` / `p18_ckt`) 标准给出 **单实例总沟道宽 $W_{\text{tot}}$（即 `w`，单指宽 $W_f = W / nf$，并联倍数为 `m`）**。若在 `1830an18ba` PDK 中建图，请先执行第 4.9 节的 15 分钟 $g_m/I_D$ 快速复核映射。

### 4.1 Block 1 · 自举采样开关（`boot_sw_180`）与保护槽清零开关（`sw_tdm_rst`）

| 实例名 | 功能说明 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | 关键电学目标 / SOA 核查 |
|---|---|---|---:|---:|---:|---:|---|
| **`MN_sw`** | 主采样开关（DNW 体跟随 $V_{in}$） | `n18_dnw_ckt` | **64** | 0.18 | 32 | 1 | $R_{\text{on}} = 12.8\ \Omega$；$V_{GS}=V_{GB}=1.545\text{ V} \le 1.8\text{ V}$（**`1830an18ba` 5V 厚氧替换：`n50, W=160u, L=0.50u, nf=32`, $R_{\text{on}}=26.3\ \Omega$**） |
| **`MN_dum`** | 主开关半尺寸电荷注入抵消 Dummy（可选） | `n18_dnw_ckt` | **32** | 0.18 | 16 | 1 | 源漏短接至采样端，驱动反相延迟时钟 |
| **`MN_b_trk`** | 跟踪相局部 P 阱切至 $V_{in}$ 开关 | `n18_dnw_ckt` | **4** | 0.18 | 2 | 1 | 消除衬偏效应与 $V_{GB}$ 过压 |
| **`MN_b_hld`** | 保持相局部 P 阱拉回 `VSS` 开关 | `n18_ckt` | **4** | 0.18 | 2 | 1 | 防止保持相阱浮空 |
| **`MN_in_con`** | 将 $C_{\text{boot}}$ 底板接至 $V_{in}$（Abo `NM3`） | `n18_dnw_ckt` | **12** | 0.18 | 6 | 1 | 栅接自举高压节点 $V_G$，快速抬升 $C_{\text{boot}}$ 底板 |
| **`MN_bot_dis`** | 预充相将 $C_{\text{boot}}$ 底板拉至 `VSS`（`NM1`） | `n18_ckt` | **16** | 0.18 | 8 | 1 | 栅接 `CLKSB`，与 `MP_pre` 协同 2 ns 内充饱 $C_{\text{boot}}$ |
| **`MP_pre`** | 预充相将 $C_{\text{boot}}$ 顶板充至 `VDD`（`PM1`） | `p18_ckt` | **20** | 0.18 | 10 | 1 | 衬底接 $C_{\text{boot}}$ 顶板防 N 阱正偏！栅接内部自举反相节点 |
| **`MP_pass`** | 跟踪相导通，将 $C_{\text{boot}}$ 顶板传至主栅（`PM3`） | `p18_ckt` | **8** | 0.18 | 4 | 1 | 衬底接 $C_{\text{boot}}$ 顶板，跟踪相栅被 `MN_trk` 拉至 $V_{in}$ |
| **`MN_trk`** | 跟踪相保持 `MP_pass` 栅为 $V_{in}$（`NM2`） | `n18_ckt` | **6** | 0.18 | 3 | 1 | 栅接 `VDD` 保护或经 `CLKS` 控制，防 `MP_pass` 栅氧过压 |
| **`MN_cas`** | 关断支路耐压共源共栅保护管（`NM5`） | `n18_ckt` | **12** | 0.18 | 6 | 1 | 栅恒接 `VDD = 1.8 V`，将 `MN_dis` 漏压钳在 $\le 1.38\text{ V}$ |
| **`MN_dis`** | 保持相拉低主开关栅至 `VSS`（`NM6`） | `n18_ckt` | **12** | 0.18 | 6 | 1 | 栅接 `CLKSB`，陡峭关断沿确保孔径抖动 $< 1\text{ ps}$ |
| **`MP_i1 / MN_i1`** | 内部驱动反相器（`PM0/NM0`） | `p18 / n18` | **8 / 3** | 0.18 | 4 / 2 | 1 | 驱动 `MP_pass` 关断电平 |
| **`MP_c / MN_c`** | 本地 `CLKS → CLKSB` 缓冲反相器 | `p18 / n18` | **24 / 12** | 0.18 | 12 / 6 | 1 | 提供 `< 120 ps` 内部时钟边沿 |
| **`C_boot`** | 自举升压电容 | `mim2_ckt` | **10.025** | **10.025** | — | **6** | 总容 **`1.20 pF`**（6 × 200 fF 共质心并联），$\alpha_{\text{boot}} = 0.858$ |
| **`MN_rst_x1/2, MP_rst_x1/2`** | **创新点 P1 保护槽求和节点清零 TG**（`sw_tdm_rst`） | `n18 / p18` | **8 / 24** | 0.18 | 4 / 12 | 1 | $R_{\text{on}} = 154\ \Omega$，$\tau_{\text{rst}} = 0.14\text{ ns}$，`win_pre_sense` 有效时短接 $V_{x\pm}$ 至 $V_{CM}$ |
| **`MN_rst_cf1/2, MP_rst_cf1/2`** | **创新点 P1 $C_F$ 与输出短接复位 TG** | `n18 / p18` | **8 / 24** | 0.18 | 4 / 12 | 1 | 每拍采样相及保护槽彻底归零 $C_F$ 历史电荷 |

### 4.2 Block 2A · 方案 A 主残差运放：PMOS 输入增益提升折叠共源共栅 OTA（`ota_gbfc_180`）

| 实例名 | 支路功能 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | $I_D$ ($\mu\text{A}$) | $V_{ov}$ (mV) | $g_m/I_D$ ($\text{V}^{-1}$) | $g_m$ (mS) | $r_o$ ($\text{k}\Omega$) | 工作区与设计要点 |
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| **`MP0`** | 主尾电流源（接 `vbp1`） | `p18_ckt` | **576** | 0.50 | 72 | 1 | 1200 | 183 | 10.9 | 13.1 | 2.92 | 饱和（$V_{SD}=353\text{ mV}$，余量 170 mV） |
| **`MP1, MP2`** | PMOS 差分输入对 | `p18_ckt` | **320** | 0.25 | 64 | 1 | 600 | 123 | **16.3** | **9.77** | 2.92 | 饱和；低 $1/f$ 噪声、$C_{\text{in}}=566\text{ fF}$、$\sigma_{V_{os}}=0.47\text{ mV}$ |
| **`MN1a, MN2a`** | 底部固定电流沉（75%，接 `vbn1`） | `n18_ckt` | **120** | **0.72** | 24 | 1 | 938 | **240** | **8.3** | 7.81 | 6.53 | 饱和；**高 $V_{ov}$ + 长 $L$ 压低噪声系数至 `2.50`** |
| **`MN1b, MN2b`** | 底部 CMFB 受控沉（25%，接 `vcmfb`） | `n18_ckt` | **40** | **0.72** | 8 | 1 | 312 | **240** | **8.3** | 2.60 | 19.6 | 饱和；与 `MN1a` 并联总沉 `1.25 mA > Itail`，绝不截止 |
| **`MN3, MN4`** | NMOS 折叠共源共栅（`aux_amp_n` 驱动） | `n18_ckt` | **144** | 0.36 | 36 | 1 | 650 | 129 | 15.5 | **10.07** | 4.71 | 饱和；$g_m r_o = 47.4$，推高 $f_{p2} = 2.54\text{ GHz}$ |
| **`MP5, MP6`** | 顶部 PMOS 电流源（接 `vbp1`） | `p18_ckt` | **240** | **0.72** | 48 | 1 | 650 | **251** | **8.0** | 5.18 | 7.75 | 饱和；高 $V_{ov}$ 抑制顶部热噪声，高 $r_o$ 助益增益 |
| **`MP7, MP8`** | 顶部 PMOS 共源共栅（`aux_amp_p` 驱动） | `p18_ckt` | **384** | 0.36 | 48 | 1 | 650 | 140 | 14.3 | **9.27** | 3.88 | 饱和；$g_m r_o = 35.9$；输出上摆幅至 `1.409 V` |

### 4.3 Block 2B · 增益提升辅助运放（`aux_amp_n` & `aux_amp_p`）

> 极性铁律：`aux_amp_n` 感测 `MN3/MN4` 源极（电位 `~0.28 V`，贴近 `VSS`），**必须采用 PMOS 输入折叠共源共栅**；`aux_amp_p` 感测 `MP7/MP8` 源极（电位 `~1.48 V`，贴近 `VDD`），**必须采用 NMOS 输入折叠共源共栅**。两只辅助运放均采用单端折叠共源共栅（或全差分带简易连续 CMFB，此处给出全差分双路复用版，面积最小且共模天然匹配）：

| 单元 / 实例名 | 支路功能 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | $I_D$ ($\mu\text{A}$) | $V_{ov}$ (mV) | 指标校验 |
|---|---|---|---:|---:|---:|---:|---:|---:|---|
| **`aux_amp_n` · `MPan0`** | PMOS 尾电流源 | `p18_ckt` | 40 | 0.50 | 8 | 1 | 80 | 180 | 总耗电 `160 µA` (`0.29 mW`) |
| **`aux_amp_n` · `MPan1/2`** | PMOS 差分输入（感测 `MN3/4` 源极 `0.28V`） | `p18_ckt` | **24** | 0.25 | 6 | 1 | 40 | 116 | $g_m = 0.69\text{ mS} \implies f_{u,\text{aux},n} = \mathbf{305\text{ MHz}}$ |
| **`aux_amp_n` · `MNan1/2`** | 底部 NMOS 电流沉（含简单二极管共模自稳） | `n18_ckt` | 12 | 0.50 | 4 | 1 | 80 | 185 | 输出点静态约 `0.78 V`（恰驱动 `MN3/4` 栅极！） |
| **`aux_amp_n` · `MNan3/4`** | NMOS 折叠共源共栅 | `n18_ckt` | 10 | 0.36 | 2 | 1 | 40 | 122 | 提供 $A_{0,\text{aux},n} \approx 52\text{ dB}$ |
| **`aux_amp_n` · `MPan5/6, 7/8`** | 顶部 PMOS 电流源 / 共源共栅 | `p18_ckt` | 20 / 24 | 0.50 / 0.36 | 4 / 6 | 1 | 40 | 180 / 138 | 满足 $44\text{ MHz} \ll 305\text{ MHz} \ll 2.54\text{ GHz}$ |
| **`aux_amp_p` · `MNap0`** | NMOS 尾电流源 | `n18_ckt` | 18 | 0.50 | 6 | 1 | 120 | 185 | 总耗电 `240 µA` (`0.43 mW`) |
| **`aux_amp_p` · `MNap1/2`** | NMOS 差分输入（感测 `MP7/8` 源极 `1.48V`） | `n18_ckt` | **16** | 0.25 | 4 | 1 | 60 | 98 | $g_m = 1.22\text{ mS} \implies f_{u,\text{aux},p} = \mathbf{211\text{ MHz}}$ |
| **`aux_amp_p` · `MPap1/2`** | 顶部 PMOS 折叠电流源 | `p18_ckt` | 60 | 0.50 | 12 | 1 | 120 | 180 | 输出点静态约 `0.95 V`（恰驱动 `MP7/8` 栅极！） |
| **`aux_amp_p` · `MPap3/4`** | PMOS 折叠共源共栅 | `p18_ckt` | 36 | 0.36 | 9 | 1 | 60 | 139 | 提供 $A_{0,\text{aux},p} \approx 52\text{ dB}$ |
| **`aux_amp_p` · `MNap5/6, 7/8`** | 底部 NMOS 电流沉 / 共源共栅 | `n18_ckt` | 10 / 14 | 0.50 / 0.36 | 4 / 4 | 1 | 60 | 175 / 125 | 满足 $44\text{ MHz} \ll 211\text{ MHz} \ll 2.54\text{ GHz}$ |

### 4.4 Block 2C · 宽摆幅偏置网络（`bias_ws_180`）与开关电容共模反馈（`sc_cmfb_180`）

| 单元 / 实例名 | 功能说明 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | $I_D$ ($\mu\text{A}$) | 关键节点电位 / 容值 |
|---|---|---|---:|---:|---:|---:|---:|---|
| **`bias_ws` · `MNb1, MNb2`** | 基准输入镜像（参考电流 $I_{\text{ref}} = 50\ \mu\text{A}$） | `n18_ckt` | 8 | 0.72 | 2 | 1 | 50 | 产生 `vbn1 ≈ 0.66 V`（与 `MN1` 同 $L=0.72\ \mu\text{m}$ 严格 1:25 镜像！） |
| **`bias_ws` · `MNb3`** | 宽摆幅 `vbn2` 二极管产生管（$1/4$ 宽比法则） | `n18_ckt` | 2.5 | 0.72 | 1 | 1 | 50 | 产生 `vbn2 ≈ 0.85 V`（确保 `MN1` 漏压 $\ge 0.28\text{ V}$ 饱和） |
| **`bias_ws` · `MPb1, MPb2`** | PMOS 主偏置镜（1:13 镜像至 `MP5/MP6`） | `p18_ckt` | 18.5 | 0.72 | 4 | 1 | 50 | 产生 `vbp1 ≈ 1.12 V`（与 `MP5` 同 $L=0.72\ \mu\text{m}$ 严格匹配） |
| **`bias_ws` · `MPb3`** | 宽摆幅 `vbp2` 二极管产生管 | `p18_ckt` | 6 | 0.72 | 2 | 1 | 50 | 产生 `vbp2 ≈ 0.92 V`；总偏置静态电流 `150 µA` |
| **`sc_cmfb` · `C_cm1p, C_cm1n`** | 连续输出共模感测电容 | `mim2_ckt` | **5.5** | **5.5** | — | **1** | — | 每只 **`60.2 fF`**（跨接 `VOP/VON → VCMFB`） |
| **`sc_cmfb` · `C_cm2p, C_cm2n`** | 开关刷新共模基准电容（1:3 比例） | `mim2_ckt` | **5.5** | **5.5** | — | **3** | — | 每只 **`180.6 fF`**，离散收敛极点 $z_p = 0.25$ |
| **`sc_cmfb` · `TG_cm1..6`** | 6 只全对称最小尺寸传输门（`n18 + p18`） | `n18 / p18` | **2 / 6** | 0.18 | 1 / 3 | 1 | — | 开关导通阻 `~600 Ω`，$\tau \approx 0.1\text{ ns}$，最小电荷注入 |

### 4.5 Block 3 · 方案 B 前沿低功耗残差放大器：`ra_cfia_cls_180`（180 nm 闭环 C-FIA + Averaging-CLS）

| 实例名 | 支路功能 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | 关键参数 / 动态特性 |
|---|---|---|---:|---:|---:|---:|---|
| **`MN_in1, MN_in2`** | C-FIA NMOS 差分输入对 | `n18_ckt` | **56** | **0.30** | 14 | 1 | $I_{D,\text{avg}}=180\ \mu\text{A}$，中/弱反型 $g_m/I_D \approx 20\text{ V}^{-1}$，$g_{mn}=3.60\text{ mS}$ |
| **`MP_in1, MP_in2`** | C-FIA PMOS 互补差分输入对（电流复用） | `p18_ckt` | **168** | **0.30** | 42 | 1 | $W_p/W_n = 3.0$ 匹配迁移率，$g_{mp}=3.60\text{ mS}$，总 $g_{m,\text{eff}}=7.20\text{ mS}$ |
| **`MN_c1, MN_c2`** | NMOS 共源共栅管（栅接本地分压 `vcn_flt`） | `n18_ckt` | **36** | **0.30** | 12 | 1 | $r_{o,n}=14.2\text{ k}\Omega$，提升单级开环增益至 `64.5 dB` |
| **`MP_c1, MP_c2`** | PMOS 共源共栅管（栅接本地分压 `vcp_flt`） | `p18_ckt` | **108** | **0.30** | 36 | 1 | $r_{o,p}=11.7\text{ k}\Omega$；无独立有源 CMFB，共模自然居中 |
| **`MP_pre_res`** | 采样相 / 保护槽 $C_{\text{RES}}$ 顶板预充至 `VDD` | `p18_ckt` | **64** | 0.18 | 32 | 1 | $R_{\text{on}} \approx 40\ \Omega$，$\tau_{\text{pre}} \approx 1.3\text{ ns}$，`24 ns` 充至 `99.9999% VDD` |
| **`MN_pre_res`** | 采样相 / 保护槽 $C_{\text{RES}}$ 底板放电至 `VSS` | `n18_ckt` | **24** | 0.18 | 12 | 1 | 与 `MP_pre_res` 协同，保护槽强制自刷新归零历史压降 |
| **`MP_en_res / MN_en_res`** | 放大相 $\Phi_{\text{amp}}$ 接通浮空 $C_{\text{RES}}$ 开关 | `p18 / n18` | **48 / 16** | 0.18 | 24 / 8 | 1 | 极低压降（$< 15\text{ mV}$），保持满幅线性与高 $g_m/I_D$ |
| **`TG_est1/2, TG_cls1/2`** | Averaging-CLS 估计相/移位相切换传输门（4 组） | `n18 / p18` | **12 / 36** | 0.18 | 6 / 18 | 1 | $R_{\text{on}} \approx 100\ \Omega$，不引入额外极点衰减相位裕度 |
| **`TG_cls_rst1/2`** | **创新点 P1 $C_{\text{CLS}}$ 极板归零复位开关** | `n18 / p18` | **8 / 24** | 0.18 | 4 / 12 | 1 | 在采样相与 `win_pre_sense` 同步清空 $C_{\text{CLS}}$ 跨拍记忆 |
| **`C_RES`** | 浮空储能电容（MIM2 阵列） | `mim2_ckt` | **20.0** | **20.0** | — | **40** | 总容 **`32.0 pF`**（面积约 $126\ \mu\text{m}\times 126\ \mu\text{m}$，可叠放于逻辑/布线顶层不占额外有源面积！） |
| **`C_CLSp, C_CLSn`** | 全差分相关电平移位电容（每侧） | `mim2_ckt` | **10.025** | **10.025** | — | **10** | 每侧 **`2.00 pF`**，将单级 `64.5 dB` 倍增至 **`100.0 dB`** 等效增益 |

### 4.6 Block 4 · 低回踢双尾动态比较器（`comp_dt_180`，Fine 10b SAR 标配；Coarse 5b 按 `0.5×` 缩放）

| 实例名 | 级 / 功能 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | 关键设计指标与说明 |
|---|---|---|---:|---:|---:|---:|---|
| **`MN_t1`** | 第一级动态预放尾开关（栅接 `CLKC`） | `n18_ckt` | **16** | 0.18 | 8 | 1 | 设定积分电流 $I_{\text{pre}} \approx 300\ \mu\text{A}$，$t_{\text{int}} = 1.03\text{ ns}$ |
| **`MN_in1, MN_in2`** | 第一级 NMOS 差分输入对 | `n18_ckt` | **24** | **0.24** | 12 | 1 | $\sigma(V_{os}) = 2.12\text{ mV}$；$g_m/I_D \approx 18$；$A_{\text{pre}} = 12.6\text{ V/V}$ |
| **`MN_neu1, MN_neu2`** | 交叉耦合回踢中和虚拟管（源漏短接至 `VIP/VIN`） | `n18_ckt` | **12** | 0.24 | 6 | 1 | $C_{gd}$ 反向注入抵消 `fn/fp` 阶跃对 Fine CDAC 的回踢（降回踢 $> 3\times$） |
| **`MP_p1, MP_p2`** | 复位相 `fn/fp` 预充至 `VDD` 开关 | `p18_ckt` | **6** | 0.18 | 3 | 1 | 预充时间 $< 0.5\text{ ns}$ |
| **`C_fn, C_fp`** | 积分节点降噪显式 MIM2 电容（每侧） | `mim2_ckt` | **9.4** | **9.4** | — | **1** | 显式 `175 fF` + 寄生 `45 fF` = **`220 fF`** $\implies \sigma_{n,\text{comp}} = \mathbf{54.7\ \mu\text{V}_{\text{rms}}}$ |
| **`MN_t2`** | 第二级锁存尾管（反相时钟 `CLKCB` 或由 `fn/fp` 触发） | `n18_ckt` | **12** | 0.18 | 6 | 1 | 控制锁存建立窗口，避免静态直通电流 |
| **`MP_i2_1, MP_i2_2`** | 传递 `fn/fp` 差分信号的中间输入 PMOS | `p18_ckt` | **12** | 0.18 | 6 | 1 | 当 `fn/fp` 下落至 `VDD - |Vthp|` 时自然触发再生 |
| **`MN_l1/2, MP_l1/2`** | 第二级交叉耦合再生反相器对 | `n18 / p18` | **8 / 16** | 0.18 | 4 / 8 | 1 | $\tau_{\text{reg}} = 15\text{ ps}$，最坏 `0.1 LSB` 再生仅 **`0.10 ns`** |
| **`MN_r2_1, MN_r2_2`** | 第二级输出节点复位至 `VSS` 开关 | `n18_ckt` | **4** | 0.18 | 2 | 1 | 配合 NAND 型 SR 锁存器消除动态节点毛刺 |
| **`SR_NAND1/2`** | 输出静态 SR 锁存器（标准单元尺度） | `p18 / n18` | **4 / 2** | 0.18 | 2 / 1 | 1 | 稳定锁存比较结果驱动 SAR 异步逻辑 |

### 4.7 Block 5 · 级间电容阵列（`mdac_stage1_180` & `cdac_stage2_180`）与静默槽标定注入网络

| 模块 / 实例 | 电容权重与开关配置 | 器件模型 | 单位尺寸 / 宽长比 | 总容值 / 关键指标 |
|---|---|---|---|---|
| **Stage-1 5-bit Coarse CDAC**（每侧） | 二进制权重 `[16, 8, 4, 2, 1]` + `1` Dummy = **`32 C_u`** | `mim2_ckt` | `10.025u × 10.025u` (`200 fF`), 共质心版图 + 外圈 Dummy | 总采样容 **`6.40 pF`/边**，$\sigma_{kT/C,1} = 35.99\ \mu\text{V}_{\text{rms}}$ |
| **Stage-1 反馈电容 $C_F$**（每侧） | 独立非翻转重置电容 **`2 C_u`** | `mim2_ckt` | `10.025u × 10.025u` (`m=2`) | **`400 fF`/边**，精确级间增益 $G_1 = 32/2 = \mathbf{16}$ |
| **Stage-1 底板参考开关**（每单位 `C_u`） | `REFH` 用 PMOS (`p18`), `REFL` 用 NMOS (`n18`), `VCM` 用 TG | `p18 / n18` | 按位宽按比例缩放：单位 `C_u` 配 `W_p=3u, W_n=1u, L=0.18u`（MSB `16 C_u` 配 `48u/16u`） | 所有比特时间常数统一保持 $\tau_{\text{DAC}} \approx 0.18\text{ ns}$，粗 SAR 5 拍每拍 `< 4 ns` 充裕建立 |
| **创新点 P3 静默槽标定注入单元 `C_cal`** | 可开关正交双极性测试台阶电容（每侧） | `mim2_ckt` | `10.025u × 10.025u` (`m=1`, `200 fF`) + 低注入 TG (`n18 2u / p18 6u`) | 仅在驱动静默窗 `[0, 800)` 注入 $\pm V_{\text{cal}}$，实时反演 `M1+M2` 码权与斜率 |
| **Stage-2 10-bit Fine CDAC**（每侧） | **5b MSB + 5b LSB 分段桥接**（含 1b 内部非二进制冗余，共 11 次比较），单位 $C_{u2} = 37.5\text{ fF}$ | `mim2_ckt` | `4.34u × 4.34u` (`37.5 fF`)，MSB `32 C_u2 = 1.20 pF` | 有效负载 **`1.20 pF`/边**，$\sigma_{kT/C,2,\text{in}} = 5.19\ \mu\text{V}_{\text{rms}}$；细 SAR 11 拍仅耗 `~58 ns` |

### 4.8 Block 6 · 双轨 Class-AB FVF 参考缓冲器（`ref_buf_180`）

| 支路 / 实例名 | 功能说明 | 器件模型 | $W$ ($\mu\text{m}$) | $L$ ($\mu\text{m}$) | `nf` | `m` | $I_D$ ($\mu\text{A}$) | 设计要点与稳态指标 |
|---|---|---|---:|---:|---:|---:|---:|---|
| **`REFH(1.40V)` · `MP_buf`** | PMOS 主调整管（$V_{SD}=0.40\text{ V}$） | `p18_ckt` | **128** | 0.25 | 32 | 1 | 400 | $V_{ov}=160\text{ mV}, g_m = 5.0\text{ mS}$；大脉冲瞬间自动 Class-AB 扩流 |
| **`REFH` · `MN_fvf1/2`** | FVF 局部误差放大器输入/镜像对 | `n18_ckt` | **16 / 16** | 0.36 | 4 | 1 | 50 | 提供局部环路增益 $A_{\text{FVF}} \approx 20\text{ V/V} \implies R_{\text{out,cl}} = \mathbf{10.0\ \Omega}$ |
| **`REFH` · `MP_fvf_ld, MN_fvf_b`** | FVF 有源负载与尾电流源 | `p18 / n18` | **24 / 12** | 0.50 | 6 / 4 | 1 | 50 / 100 | 零点补偿电阻 $R_z = 2.5\ \text{k}\Omega$ + $C_c = 1.5\text{ pF}$ 保证 PM $> 65^\circ$ |
| **`REFL(0.40V)` · `MN_buf`** | NMOS 主调整管（$V_{DS}=0.40\text{ V}$） | `n18_ckt` | **40** | 0.25 | 10 | 1 | 400 | 与 `MP_buf` 严格对称，$g_m = 5.0\text{ mS}, R_{\text{out,cl}} = \mathbf{10.0\ \Omega}$ |
| **`REFL` · `MP_fvf1/2`** | PMOS 输入局部 FVF 误差对 | `p18_ckt` | **48 / 48** | 0.36 | 12 | 1 | 50 | 感测 `REFL = 0.40 V` 低共模无死区 |
| **`REFL` · `MN_fvf_ld, MP_fvf_b`** | FVF 有源负载与尾电流源 | `n18 / p18` | **10 / 32** | 0.50 | 4 / 8 | 1 | 50 / 100 | 总双轨缓冲静态电流 `1.00 mA`（`1.80 mW`） |
| **`C_dec_h, C_dec_l`** | 片上局部去耦电容（MIM2 + MOSCAP 叠层） | `mim2 + n18cap` | — | — | — | — | — | 每轨 **`200 pF`**，$\tau_{\text{rec}} = 2.0\text{ ns}$，`3.2 pC` 跳变在 `40 ns` 后残差 `< 0.001 µV` |

### 4.9 跨工艺迁移铁律：从 SMIC `ms018` 快速映射到自有 `1830an18ba` PDK（15 分钟重定标）

当在 Linux 服务器上切换到自有 **`1830an18ba`** PDK 搭建上述电路时，**严禁直接盲抄 $W$ 而不核对 $I_D/W$ 曲线**！只需在 W1 第 1 天跑一个单管 `tb_gmid_180` 直流扫描，记录目标 $L$ 与 $g_m/I_D$ 下的实测电流密度 $J_D = (I_D/W)_{\text{1830}}$，按公式一步缩放全部晶体管宽度：
$$W_{\text{1830}} = \frac{I_D}{(I_D/W)_{\text{1830}}\big|_{g_m/I_D,\ L}}$$
并核对：① 5 V 器件 $L_{\min,5V}$ 与 `n18/p18` 的 `w`（总宽 vs 单指宽）定义；② MIM 单位容值（$1\text{ fF}/\mu\text{m}^2$ 或 $2\text{ fF}/\mu\text{m}^2$）等比调整电容边长以严格锁定 $C_{S1} = 6.4\text{ pF}, C_F = 400\text{ fF}$。

---

## 五、下一步 Virtuoso 全流程仿真执行计划（双轨融合 · G0 → G6）

本计划无缝衔接既有 [`2217_2255_Virtuoso_Phase1电学仿真执行计划_20261202.md`](../codex_md/2217_2255_Virtuoso_Phase1电学仿真执行计划_20261202.md) 的台架命名与表达式规范，将 **Track I（`mypipe2255` 现成库收口）** 与 **Track II（自主原创 `HRG-PipeSAR-14` 晶体管级实现）** 整合为 7 道严格门禁（**G0–G6**），总历时 **7–8 周**。

### 5.1 建库与 ADE 统一仿真环境规范

1. **三库清晰隔离**：
   - `tb_mypipe2255`（Track I 测试库，只读挂载 `mypipe2255` / `ALIB` / `DLIB`）；
   - `hrg_pipesAR14_lib`（Track II 自研设计库，存放第 4 章全部原创子模块 schematic/symbol）；
   - `tb_hrg_pipesAR14`（Track II 专用测试库与 `maestro` ADE Explorer/Assembler 状态）。
2. **Spectre 精度与数值收敛铁律**：
   - **短窗建立 / 残差 / 电荷精度档**：`errpreset = conservative`，`reltol = 1e-5`（微伏级参考跌落验证切 `1e-6`），`vabstol = 1e-7`（微伏级切 `1e-8`），`maxstep = min(tr_clk/10, 50p)`，复核时将 `maxstep` 减半确认误差变化 `< 10%` 预算；
   - **严禁用全局 `rshunt` 掩盖浮空节点**；遇到顶层 DC 不收敛（如 `mypipe2217` 历史问题），先切子块检查开关全关态隔离节点，通过真实物理预充瞬态（`tran` 冷启动）替代人为 `ic`。

### 5.2 分阶段 Virtuoso 台架清单、激励设置与量化验收门禁（G0 → G6）

| 阶段 / 排期 | 测试台名称（Track I / Track II） | Spectre 分析类型与关键激励设置 | 核心观测表达式（ViVA Calculator） | 硬性准出门禁（Pass Criteria） |
|---|---|---|---|---|
| **G0**（W1，3天）<br/>工艺定标与网表 Diff | `tb_gmid_180` + `mypipe2255` CDL Diff | ① `n18/p18/n50/p50` 扫 `VGS=0..1.8/5V`、`L=0.18/0.25/0.36/0.5/0.72u`；<br/>② 导出 `mypipe2255` 源/目标网表逐实例 diff | `gm/Id`, `Id/W`, `gm/gds`, `fT = gm/(2*pi*cgg)`, MIM 密度与 `avth`；列出每管映射差异表 | ① 生成 180 nm 实测 $g_m/I_D$ 查表并回填第 4 章 $W$；<br/>② `mypipe2255` `w/l/nf/m` 与端序 0 意外差异 |
| **G1**（W1–W2）<br/>参考缓冲与自举开关 | Track I: `tb_2255_ref`<br/>Track II: `tb_ref_buf_180`、`tb_boot_sw_180` | ① 无 DUT 电容夹具校验（`-0.357 µV`）；<br/>② `ref_op/ref_start/ref_pulse`（`2255`: `1 pC`；`PipeSAR`: `3.2 pC`, `tr=0.5n, pw=4.5n`）；<br/>③ `boot_sw` 扫 `Vin=0.65..1.15 V`、`10.88 MS/s` 正弦与满幅阶跃、开 SOA assert | `VT("/refh")-VT("/refl")` 载/空载差；`Ron(Vin)`；`4096` 点采样输出 FFT 测 `HD3/SFDR`；全管 `VGS/VGD/VDS/VGB` min/max | ① 下一孔径参考残差 **`< 6.1 µV`**（`0.10 LSB14`）；<br/>② 自举开关 `SFDR > 96 dB`（近 Nyquist）、`Ron < 30 Ω`、**SOA 违例数 = `0`** |
| **G2**（W2–W3）<br/>残差放大器双方案背靠背对比 | Track I: `tb_2255_ota`<br/>Track II: `tb_ota_gbfc_180` vs `tb_cfia_cls_180` | ① **方案 A**：`dcOp`、`diffstbprobe` 扫 `10 Hz–10 GHz` 测主环与 `aux_amp_n/p` 局部环 `stb`、SC-CMFB 10 mV 共模阶跃 + `PSS/PSTB`、闭环 `±0.5 V` 阶跃建立、`noise` 积分；<br/>② **方案 B**：`tran` 测 `Φ_est(16ns)+Φ_cls(24ns)` 闭环残差建立、扫 `Vres` 线性度、`V_RES(t)` 压降、`tran noise`（`fmax=2 GHz`, 10 种子）与 5-Corner PVT | `A0_dB`, `GBW`, `PM`, `f_u,aux`；孔径处残余误差 `e_set = (Vout_act - Vout_set)/16`；`vn_in_rms`；平均功耗 `-mean(VDD*I_VDD)` | ① **方案 A**：`A0 ≥ 100 dB`, `PM ≥ 65°`, `e_set < 0.10 LSB14`, `vn_in < 32 µVrms`；<br/>② **方案 B**：等效闭环增益误差 `< 0.02%`（$A_{\text{eff}} \ge 96\text{ dB}$）、`e_set < 0.12 LSB14`、`P_RA < 0.35 mW @ 10.88M`、`vn_in < 22 µVrms` |
| **G3**（W3–W4）<br/>比较器与 Stage-1 MDAC 残差曲线 | Track I: `tb_2255_comp`、`tb_2255_stage12`<br/>Track II: `tb_comp_dt_180`、`tb_stage1_mdac_180` | ① 比较器扫过驱动 `±20/5/1/0.1 mV` 测判决时间；`100` 次 MC 失配；`tran noise` 扫输入测 CDF 求 $\sigma_{n,\text{comp}}$；测 CDAC 输入回踢峰值；<br/>② Stage-1 接真实 Stage-2 采样负载，双向 `65` 点慢/快阶梯扫描导出 `stage1_residue.csv` | `t_dec(0.1 mV)`, `σ(Vos)`, `σ_n,comp`, `V_kick_pk`；按粗码分段线性拟合残差斜率 $a_d$ 与截距 $b_d$、最坏建立与过载余量 | ① `t_dec < 2.0 ns`, `σ_n,comp < 60 µVrms`, `σ(Vos) < 3.0 mV`, 回踢 `< 0.5 mV`；<br/>② Stage-1 全部 `32` 段残差严格处于 Stage-2 线性区间内，留余量 `> 15%` |
| **G4**（W4–W5）<br/>**核心创新实验**：保护槽硬清零与静默槽标定 | Track I: `tb_2255_tdm_memory`<br/>Track II: `tb_tdm_guard_cal_180` | ① **跨窗记忆对决**：通道 B 固定 `+0.10 FS`，前窗 A 分别设 `+0.42 FS`（H）与 `-0.42 FS`（L）持续 16 拍后切换，记录 B 前 8 拍，对比**关闭 vs 开启保护槽清零（P1）**；<br/>② **静默槽自标定（P3）**：模拟 `[0, 800)` 注入 32 拍 $\pm V_{\text{cal}}$，在 **TT/SS/FF × `-40/27/85 °C` × 30 次 MIM2 MC 失配**下导出原始级码喂入 `mypipe_residue_cal.m` | `Δhist[k] = yH[k] - yL[k]`（$k=0..7$）；`M1` 与 `M1+M2` 标定前后残差 RMS、SFDR、INL/DNL 与收敛拍数 | ① **P1 门禁**：首拍跨窗记忆 `Δhist[0]` 压降 **`> 20×`**，稳定压至 **`< 0.15 LSB14`**（第 1 拍即达标可用！）；<br/>② **P3 门禁**：30 次 MIM2 失配 + 全温漂下静默槽校准使 SFDR 提升 **`≥ 18 dB`**，INL 压至 **`< ±0.6 LSB14`** |
| **G5**（W5–W6）<br/>两级整机 `HRG-PipeSAR-14` 动静态回归 | `tb_top_pipesAR14`（同时挂方案 A / 方案 B 两份 `config`） | ① `4096` 点相干单音 FFT（`-1 dBFS`）：低频 `k=37`（`98.3 kHz`）、陀螺实载波 `6.8 kHz`、近 Nyquist `k=1873`（`4.975 MHz`），双速率 `5.44 / 10.88 MS/s`；<br/>② 叠加真实 `tran noise`；<br/>③ 5-Corner（TT/FF/SS/SNFP/FNSP）× `-40/27/85 °C` × `VDD ±5%` | `SNDR`, `SNR`, `SFDR`, `ENOB`, `FoMw`, `FoMs`, 分轨功耗（模拟 RA / 比较器 / CDAC 开关 / 数字逻辑 / 参考） | ① `1.0 Vpp` 全角校准后：**`SNDR ≥ 74.5 dB`（ENOB ≥ 12.1）, `SFDR ≥ 88 dBc`**；<br/>② `1.6 Vpp`（方案 B）：**`SNDR ≥ 78.0 dB`（ENOB ≥ 12.6）, `FoMw < 15 fJ/step`**；全角 0 失码、0 亚稳态 |
| **G6**（W6–W8）<br/>关键模块版图 PEX 与 `HRG_WA` 系统回注 | `tb_top_pipesAR14` (`extracted` config) → MATLAB `HRG_WA` 闭环记分板 | ① 完成 Stage-1 `32×200 fF` 共质心 MIM2 阵列、自举开关、C-FIA/GBFC 差分对称版图与 DRC/LVS/PEX；<br/>② 绑定 `extracted` 复跑 G4/G5；<br/>③ 提取真实非线性/噪声/记忆/失真查表回灌 `HRG_WA` 五电极 `E4` 盲测记分板 | PEX 前后 SNDR/SFDR/首拍记忆退化量；回注后陀螺静止误宣向率与 `±0.01 mrad/s` 弱速同向命中率 | ① PEX 相对前仿 SNDR 退化 `< 1.5 dB`、跨窗记忆仍 `< 0.25 LSB14`；<br/>② 回注 `HRG_WA` 系统后，相对理想 ADC 静止误宣向退化 **`< 0.5%`** |

### 5.3 常见 Virtuoso 仿真故障快速排雷卡

| 典型异常现象 | 根因诊断 | 立即处置动作 |
|---|---|---|
| **C-FIA 在 SS / `-40 °C` 放大相建立不足** | 低温高 $V_{TH}$ 导致 $V_{DD} - V_{THn} - |V_{THp}|$ 过驱动余量收窄、动态 $g_m$ 下降 | 将 `C_RES` 预充支路改接片内轻微升压电荷泵（`1.95 V` 限幅）或加大 `MN_in/MP_in` 宽 20% 并复核 SOA |
| **GBFC `stb` 出现双极点振铃（相位裕度骤降）** | `aux_amp_n/p` 带宽 $f_{u,\text{aux}}$ 落入 $f_{cl}$ 附近或逼近 $f_{p2}$ | 检查 `MN3/MP7` 栅电容负载，微调 `aux_amp` 尾电流使其严格锁定在 `200–350 MHz` 安全窗内 |
| **自举开关高输入时 `SFDR` 掉至 `75 dB`** | ① `C_boot` 节点寄生过大导致 $\alpha_{\text{boot}} < 0.75$；② 未接 DNW 衬底导致 $V_{TH}$ 调制 | 检查 `MP_pre`/`MP_pass` 衬底是否误接 `VDD`（必须接 $C_{\text{boot}}$ 顶板！）；确认 `MN_sw` 采用 `n18_dnw_ckt` 或 `n50` |
| **顶层 `dcOp` 报 Jacobian 零对角 / 超时** | 开关电容节点在 DC 态所有开关均关断形成纯电容孤岛 | 冻结顶层时钟在有效采样相（`CLKS=VDD`, `CLKH=0`），使全部底板/顶板均具备真实低阻直流通路后再跑 `dcOp` |
| **瞬态 FFT 底噪虚高 15 dB** | 非相干采样频谱泄漏，或 `maxstep` 过粗导致插值相位噪声 | 严格执行 $f_{in} = \frac{k}{M} f_s$（$k$ 为奇数素数如 `37, 1873`），开启 `strobeperiod = 1/fs` 精确定点采样，并设 `maxstep ≤ 50 ps` |

---

## 六、明天即可启动的首周执行动作（最小起步闭环）

1. **动作 1（第 1–2 天，Track I 破冰）**：按 [`Phase 1 执行计划`](../codex_md/2217_2255_Virtuoso_Phase1电学仿真执行计划_20261202.md) 第 3.3 节建立 `tb_2255_ref`（先过无 DUT `-0.357 µV` 电荷极性自检，再取 `FLEXIBLE_REFERENCE` 首张 `dcOp` 与 `1 pC` 跳变波形），同时跑完 `tb_gmid_180` 拿到自有 `1830an18ba` 的 $(I_D/W, g_m/I_D, V_{TH})$ 实测曲线。
2. **动作 2（第 3–4 天，Track II 核心首建）**：在 `hrg_pipesAR14_lib` 照表 4.1 与表 4.5 搭建 **`boot_sw_180`（带 `sw_tdm_rst`）** 与 **`ra_cfia_cls_180`（方案 B）** 两个轻量级核心电路（总共仅 37 颗 MOS 管！半天即可画完原理图），优先在 `tb_cfia_cls_180` 跑通两相 CLS `100 dB` 级闭环残差建立与 `0.28 mW` 动态功耗验证。
3. **动作 3（第 5–7 天，双方案对照锁定）**：照表 4.2–4.4 补建 **`ota_gbfc_180`（方案 A）**，在同一 `6.4 pF / 400 fF / 1.2 pF` MDAC 台架上输出“方案 A 静态 GBFC vs 方案 B 动态 C-FIA+CLS”的真实 Spectre `建立时间 / 噪声 / 功耗 / 跨窗首拍记忆` 四维实测对照表，正式锁定博士芯片最终流片级方案！
