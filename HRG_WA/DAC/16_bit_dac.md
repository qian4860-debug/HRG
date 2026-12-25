# 16-bit 数模转换器（DAC）深度技术调研报告

> **调研范围**：16-bit DAC 主流架构、近五年（2021–2026）学术发展脉络、核心专利布局、商业代表产品与权威技术手册、50 篇精选文献总表，以及面向 **180nm 制程左右或 1–100 MSPS 级** 的 20 篇核心文献深度拆解与获取指引。

---

## 一、16-bit DAC 主流架构与应用场景全景

在 16-bit 分辨率下（$1\text{ LSB} = \text{FS} / 65536 \approx 15.26\text{ ppm}$，理论理想量化信噪比 $\text{SQNR} \approx 98.08\text{ dB}$），器件本征失配（通常仅 10–12 bit 水平）无法直接满足静态（INL/DNL）与动态（SFDR/IMD3）指标，必须依赖**分段架构 + 修调/校准/动态元件匹配（DEM/DWA）**。

| 架构类型 | 典型速率范围 | 典型工艺节点 | 核心优势 | 核心瓶颈与关键解决技术 | 典型应用 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **分段电流舵（Current-Steering）** | 10 MSPS – 28 GSPS | 180nm / 65nm / 40nm / 28nm / 16nm / 7nm CMOS | 速度极快、可直接驱动 $50\ \Omega$ 负载 | 电流源失配、有限输出阻抗、开关毛刺与码相关调制；需采用分段、DQS、DWA/DEM、CALDAC 或数字预失真 | 无线通信、雷达、DDS、任意波形发生器（AWG） |
| **R-2R 电阻梯（电压/电流型）** | DC – 10 MSPS | $0.5\ \mu\text{m}$ / $0.35\ \mu\text{m}$ / 180nm CMOS & BCD | 面积紧凑、低噪声、低功耗、建立较快 | 电阻失配、MOS 开关导通电阻（$R_{on}$）非线性、中码跳变毛刺；需采用激光修调、开关 $R_{on}$ 自适应校准或分段全数字校准 | 工业过程控制、ATE、精密仪器、锁相放大器 |
| **电阻串（Resistor String）/ 分段电阻型** | DC – 1 MSPS | $0.5\ \mu\text{m}$ / 180nm CMOS & BCD | 天然保证单调性、低毛刺、低成本 | 串电阻梯度导致 INL 恶化、高位译码与开关面积大；需采用两级/三段插值、OTP 分段线性校准 | 医疗/工业偏置、光通信驱动、多通道精密设定 |
| **过采样 $\Delta\Sigma$ 型** | 音频 – 数 MSPS | 180nm / 65nm / 45nm CMOS | 极高动态范围（105–120 dB SNR）、对模拟器件精度要求低 | 带宽受限、对时钟抖动与带外噪声敏感；需采用多比特反馈、三电平 DEM、噪声整形 | Hi-Fi 音频、工业 4–20 mA 电流环、传感器激励 |
| **混合型（Hybrid：电阻+电流舵/电容）** | 1 MSPS – 1 GSPS | 180nm / 65nm CMOS | 折中面积、功耗、速度与线性度 | 段间增益与时序失配；需数字消毛刺（Deglitch）与段间权重校准 | 精密伺服环、5G Sub-6GHz 发射机 |

---

## 二、近五年（2021–2026）16-bit DAC 文献发展情况深度分析

结合 2021–2026 年 IEEE JSSC、ISSCC、CICC、ESSCIRC、TCAS-I/II、JLT、Microelectronics Journal 及国内核心期刊的发表态势，16-bit DAC 的研究呈现出明显的**“两极分化、数字赋能、成熟工艺精密化”**特征：

### 1. 超高速射频直采：从“复杂模拟校准”转向“免校准动态失配整形（DWA/DEM）”
* **核心突破**：传统高速 16-bit 电流舵 DAC 依赖后台模拟电流校准或复杂片上测量电路，面积和复杂度高。近五年清华大学李学清团队等持续推动 **Calibration-Free（免校准）** 路线：
  * **2021 ESSCIRC $\rightarrow$ 2022/2023 TCAS-I**：在 65nm CMOS 上实现 **16-bit 4.0 GS/s** 免校准 DAC，提出**恒定开关活动度数据加权平均（CSA-DWA）**，利用冗余单元消除码相关开关活动度，在 1 GHz 带宽内实现 $\text{SFDR} > 70\text{ dBc}$、$\text{IM3} < -80\text{ dBc}$。
  * **2024 CICC $\rightarrow$ 2026 JSSC**：推进至 28nm CMOS **16-bit 10 GS/s**，进一步提出**开关活动度受控 DWA（SAC-DWA）**（结合 50% 冗余单元与时域随机化单元翻转率 ETR），在全奈奎斯特带宽（高达 4.95 GHz）实现 $\text{SFDR} > 65\text{ dBc}$、$\text{IM3} < -75\text{ dBc}$。
* **数字预失真与跨时钟域校准**：如 **2024 TCAS-II**（40nm，16-bit 5 GS/s）采用**冗余 MSB 数字预失真（Redundant-MSB DPD）**在 2.4 GHz 实现 $\text{SFDR} > 61\text{ dBc}$；**2026 Microelectronics Journal** 则聚焦 10 GS/s DAC 的**跨时钟域自适应对准**与鲁棒 **CALDAC 校准**。

### 2. 成熟工艺（180nm CMOS / 180nm BCD）的精密化与高压多通道复兴
* **动态失真建模深化**：**2024 Electronics** 针对 **180nm CMOS 16-bit 250 MS/s** 电流舵 DAC，建立了差分四开关（DQS）下的**输出相关调制（Output-Dependent Modulation）**解析模型并引入隔离管抑制失真，完成流片实测（$\text{SFDR} = 76.13\text{ dB}$）。
* **180nm BCD 高压集成**：**2026 IEEE/Optica JLT** 采用 **180nm BCD** 工艺实现 **16-bit 16 通道高压（最高 26 V）DAC**，直接服务光通信微镜/硅光相位调制驱动；**2022《微电子学》**与 **2024 JPCS** 也均基于 **$0.18\ \mu\text{m}$ BCD** 实现了 16-bit 分段电阻型与低噪低功耗 R-2R DAC（0.5 mW，87 dB SNR）。
* **三段冗余插值与面积压缩**：**2025 年**最新 180nm CMOS 研究采用**冗余插值三段架构（Redundancy-Interpolated Three-Segment）**，在无需昂贵激光修调的前提下实现 16-bit 线性度。

### 3. 精密 R-2R / 电阻串架构全面“去激光修调化”
* **开关导通电阻（$R_{on}$）自适应校准**（Wu et al.，电子科大）：使 R-2R 网络中所有 MOS 开关保持相同尺寸，大幅缩减开关阵列面积并消除非线性误差。
* **全数字前台校准与冗余 LSB/分段修正**（2026 ASDIT；2023 Sekyere et al.；2023 IMWS-AMP 6R-3R 校准）：在标准 CMOS 工艺下用数字查找表或冗余权重将 INL 压缩至 $\pm 0.5\text{–}1\text{ LSB}$。
* **R-2R 专用 DEM 算法**（2024 Gagliardi et al.）：将动态元件匹配从电流舵拓展到 R-2R 拓扑中。

### 4. 低功耗混合架构与特定领域定制（5G / 惯导伺服 / 音频）
* **混合消毛刺架构**：2024 年 65nm 1 GS/s 混合型 DAC 通过数字消毛刺机制将功耗压低至 45 mW（FOM 达 $13.83\text{ fJ/step}$）。
* **精密伺服与音频**：2026 年针对石英挠性加速度计数字伺服环提出 16-bit 混合型 DAC；2024 年《电子与信息学报》系统梳理了 16-bit+ 高精度音频 $\Delta\Sigma$ 调制器与反馈 DAC 失配抑制路线。

---

## 三、核心专利调研（附免费全文下载入口）

> **下载说明**：所有已公开/授权的中、美、韩专利均可在 **Google Patents** 直接免费查看并下载官方 PDF 全文。

| 专利号 | 国家/状态 | 专利名称（中/英） | 核心技术方案与创新点 | 免费下载链接 |
| :--- | :--- | :--- | :--- | :--- |
| **US9548752B1** | 美国（授权） | *Calibration technique for current steering DAC* | 上电前台估计模式通过固定电流源、ADC 与数字引擎测量主节点电压，再用校正 DAC 生成偏置电压，使各单元电流精准一致 | [Google Patents PDF](https://patents.google.com/patent/US9548752B1/en) |
| **US9184764B1** | 美国（授权） | *High-speed low-latency current-steering DAC* | 双子单元互补开关结构，相互抵消开关毛刺，无需额外中和电路；16-bit LSB 开关速度提升约 75% | [Google Patents PDF](https://patents.google.com/patent/US9184764B1/en) |
| **US7994957B2** | 美国（授权） | *Current steering digital-to-analog converter* | 上采样插入零值 + 三电平（tri-level）电流舵单元 + 单时钟同沿同步，显著抑制时钟抖动与码间干扰（ISI） | [Google Patents PDF](https://patents.google.com/patent/US7994957B2/en) |
| **US9584152B1** | 美国（授权） | *Current steering DAC with dual current switch modules* | 双电流开关模块架构，降低高速切换时的寄生充放电与动态非线性 | [Google Patents PDF](https://patents.google.com/patent/US9584152B1/en) |
| **US20140167988A1** | 美国（公开） | *DAC circuit and weight error estimation* | 无需片上高精度校准 ADC 的 DAC 权重误差估计与校正技术，降低自校准面积与功耗开销 | [Google Patents PDF](https://patents.google.com/patent/US20140167988A1/en) |
| **US20160149587A1** | 美国（公开） | *Efficient decoder for current-steering DAC* | 高效温度计译码器结构，减少分段电流舵高位译码逻辑门数与翻转功耗 | [Google Patents PDF](https://patents.google.com/patent/US20160149587A1/en) |
| **US8487800B2** | 美国（授权） | *Resistive digital-to-analog conversion* | 电阻型 DAC 拓扑优化与线性度增强方案 | [Google Patents PDF](https://patents.google.com/patent/US8487800B2/en) |
| **KR100727884B1** | 韩国（授权） | *Glitch Suppression Circuit for Improving DAC Performance* | 针对码字翻转瞬态毛刺的抑制电路，提升中高速 DAC 无杂散动态范围 | [Google Patents PDF](https://patents.google.com/patent/KR100727884B1/en) |
| **CN106330184A** | 中国（公开） | 基于动态误差校正技术的电流舵 DAC | 引入动态误差校正机制改善中高频段电流舵 DAC 的动态线性度 | [Google Patents PDF](https://patents.google.com/patent/CN106330184A/zh) |
| **CN109586725B** | 中国（授权） | 超高精度 R-2R 电阻网络开关阵列 | 优化 R-2R 梯形网络中的 MOS 开关阵列匹配，消除开关导通电阻引起的 INL/DNL 退化 | [Google Patents PDF](https://patents.google.com/patent/CN109586725B/zh) |
| **CN113114246B** | 中国（授权，2023） | 高精度微电流线性校准电路 | 面向高精度数据转换器的微电流步进线性校准电路，支撑 16-bit 级静态精度 | [Google Patents PDF](https://patents.google.com/patent/CN113114246B/zh) |
| **CN114070319A** | 中国（公开，2022） | R-2R 型数模转换器 | 改进型 R-2R 拓扑结构，兼顾版图匹配与功耗 | [Google Patents PDF](https://patents.google.com/patent/CN114070319A/zh) |

---

## 四、商业代表产品与权威技术手册（官网免费下载）

### 1. 商业 16-bit DAC 标杆产品对比（重点覆盖 1–100 MSPS 级）

| 速率分段 | 厂商与型号 | 采样率 / 建立时间 | 架构类型 | 核心实测指标（摘自官方手册） | 官方手册获取 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **1–100 MSPS 标杆** | **ADI / LTC LTC1668** | **50 MSPS** | 电流舵 | $\pm 5\text{ V}$ 供电，10 mA 差分输出，内置基准；极佳 AC/DC 平衡 | [ADI 官网](https://www.analog.com/en/products/ltc1668.html) |
| **1–100 MSPS 标杆** | **ADI AD9786** | **100 MSPS**（支持 2x/4x/8x 插值） | 分段电流舵（CMOS） | $f_{\text{DATA}}=100\text{ MSPS}, f_{\text{OUT}}=5\text{ MHz}$ 时 $\text{SFDR} = 93\text{ dBc}$，经典 $0.18\ \mu\text{m}$ TxDAC 路线 | [ADI 官网](https://www.analog.com/en/products/ad9786.html) |
| **1–100 MSPS 标杆** | **TI DAC8811 / DAC8830** | **~1–2 MSPS**（建立 0.5–1 $\mu\text{s}$） | 精密 R-2R（无缓冲） | $\text{INL} \pm 1\text{ LSB}$，超低功耗，单电源，8-Pin MSOP/SON | [TI 官网](https://www.ti.com/product/DAC8811) |
| **1–100 MSPS 标杆** | **ADI AD5541A / AD5542A** | **~1 MSPS**（建立 1 $\mu\text{s}$） | 分段 R-2R（无缓冲） | 2.7–5.5 V，$\text{INL/DNL} \pm 1\text{ LSB}$，低毛刺（1.1 nV·s） | [ADI 官网](https://www.analog.com/en/products/ad5541a.html) |
| **低速高精度（国际）** | **TI DAC716** | ~100 kSPS（建立 6 $\mu\text{s}$） | 精密电压输出 | 0–10 V 输出，$\pm 2\text{ LSB}$ INL，内置基准，噪声 $120\text{ nV}/\sqrt{\text{Hz}}$ | [TI 官网](https://www.ti.com/product/DAC716) |
| **低速高精度（国际）** | **TI DAC161P997** | 低速（4–20 mA 环路） | $\Delta\Sigma$ 架构 | 单线接口（SWIF），总供电电流 $< 190\ \mu\text{A}$，温漂 $29\text{ ppm}/^\circ\text{C}$ | [TI 官网](https://www.ti.com/product/DAC161P997) |
| **低速高精度（国际）** | **ADI AD5665R / TI DAC8550** | ~100 kSPS（建立 10 $\mu\text{s}$） | 电阻串 / 电压输出 | 四通道/单通道低功耗，内置基准，保证单调性 | [ADI 官网](https://www.analog.com/en/products/ad5665r.html) |
| **低速高精度（国产）** | **圣邦微 SGM5355-16 / SGM71622R8B** | I²C 400 kHz / SPI | 低功耗电压输出 | SGM5355-16：2.7–5.5 V，$100\ \mu\text{A}$ 典型功耗，6 LSB 典型精度，保证单调性 | 圣邦微官网检索型号 |
| **高速通信级** | **ADI/Maxim MAX5891** | **600 MSPS** | 分段电流舵 | 298 mW，NSD $-163\text{ dBFS/Hz}$ @ 36 MHz，SFDR 80 dBc @ 30 MHz | [ADI 官网](https://www.analog.com/en/products/max5891.html) |
| **高速通信级** | **TI DAC5681 / DAC3482** | **1.0 / 1.25 GSPS** | 分段电流舵 | 2–20 mA 输出，片上 DLL + LVDS FIFO，ACLR 73 dBc @ 180 MHz | [TI 官网](https://www.ti.com/product/DAC3482) |
| **超高速 RF-DAC** | **ADI AD9084 / TI DAC39RF20** | **28 GSPS / 22 GSPS** | 射频直采电流舵 | SFDR 65–66 dBc，NSD $-160\text{ dBm/Hz}$，功耗 $> 1\text{ W}$ | [ADI](https://www.analog.com/en/products/ad9084.html) / [TI](https://www.ti.com/product/DAC39RF20) |

### 2. 权威技术手册与设计参考指南（免费下载）
1. **ADI *The Data Conversion Handbook*（Walt Kester 主编）**：[ADI 官方免费电子书页面](https://www.analog.com/en/resources/technical-books/data-conversion-handbook.html)
2. **ADI MT 系列应用笔记（官方免费 PDF）**：
   * `MT-014`：String DACs and Thermometer DACs
   * `MT-015`：Binary DACs & R-2R Ladders
   * `MT-016`：Segmented DACs
   * `MT-017`：Oversampling Interpolating DACs
   * `MT-091`：DAC Glitch Impulse & Settling Time Measurement
3. **TI Precision Labs – DACs**：[TI 官方培训文档与视频](https://www.ti.com/video/series/precision-labs/ti-precision-labs-digital-to-analog-converters-dacs.html)
4. **经典学术专著**：Marcel J. M. Pelgrom, *Analog-to-Digital Conversion*（4th Ed., Springer, 2021，含完整的 DAC 与 MOS 失配理论推导，需图书馆/Springer 订阅）。

---

## 五、50 篇精选 16-bit DAC 文献总表（含获取状态标注）

> **获取状态说明**：
> * **🟢 开源可直下**：Open Access（OA）期刊或官方免费全文库，可直接点击链接下载 PDF。
> * **🟡 需机构订阅（IEEE / Elsevier / Springer / SPIE）**：需通过高校/企业机构账号在 IEEE Xplore、ScienceDirect、SpringerLink 等平台下载，或通过 Google Scholar / ResearchGate 查找作者预印本。
> * **🔵 中文数据库（CNKI / 万方）**：需通过中国知网（CNKI）或万方数据下载。
> * 标有 **★** 者入选第六节的 **20 篇重点精选（180nm 左右或 1–100 MSPS 级）**。

### A. 近五年（2021–2026）前沿研究与综述（#1–#25）

| 编号 | 作者（年份） | 论文标题 | 期刊 / 会议 | 工艺 / 速率 / 架构 | 获取状态与入口 |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 1 | C.-Y. Huang, K.-Z. Ma, ..., X.-Q. Li (2026) | A 16-bit 10-GS/s DAC Achieving >65-dBc SFDR and <–75-dBc IM3 up to the Nyquist in 28-nm CMOS | *IEEE JSSC* | 28nm / 10 GS/s / 电流舵 | 🟡 IEEE Xplore 订阅 |
| **2 ★** | P. Luo et al. (2026) | A 16-Bit 16-Channel High-Voltage (Up to 26 V) DAC With Integrated... | *IEEE/Optica JLT* | **180nm BCD** / 多通道高压 | 🟡 IEEE Xplore / Optica 订阅 |
| **3 ★** | Y.-D. Yuan, J. Wei, ..., X.-Y. Wang (2026) | A Monolithic 16-Bit Digitally Calibrated Digital-To-Analog Converter | *IEEE ASDIT* | 分段电压型 R-2R | 🟡 IEEE Xplore 订阅 |
| 4 | X.-C. Pang, J. Zhang (2026) | A 16-bit Hybrid DAC for the Digital Servo Loop of Quartz Flexible Accelerometers | *5th ICE...* | 混合型 16-bit / 精密伺服 | 🟡 IEEE Xplore 订阅 |
| 5 | C. Nie, G.-Q. Chen, C. Huang, et al. (2026) | Robust CALDAC-based calibration for high-resolution current-steering DACs | *Microelectron. J.* | 高分辨率电流舵 | 🟡 ScienceDirect 订阅 |
| 6 | T. Zhang, J. Wu, ..., J.-H. Wei (2026) | A High-Precision Adaptive Calibration Circuit for Cross-Domain Clock Alignment in 10 GS/s DACs | *Microelectron. J.* | 10 GS/s 高速 DAC | 🟡 ScienceDirect 订阅 |
| 7 | C. Jia, J.-T. Zhou, Z. Jin (2026) | Review on Digital Calibration Algorithms for High-Speed Digital-to-Analog Converters | *6th ICE...* | 高速 DAC 综述 | 🟡 IEEE Xplore 订阅 |
| 8 | K. Ma et al. (2025) | Modern Digital-to-Analog Converter Design for High Speed and High Linearity | *Electromagnetic Science* | 高速高线性度综述 | 🟢 OA 期刊（官网检索免费下载） |
| **9 ★** | Semantic Scholar / IEEE (2025) | Redundancy-Interpolated Three-Segment 16-bit DAC in 180 nm CMOS | *2025* | **180nm CMOS** / 三段冗余插值 | 🟡 IEEE / Semantic Scholar |
| 10 | Springer OriginalPaper (2025) | A Comprehensive Examination of Current Steering DAC | *Springer* | 电流舵综合评述 | 🟡 SpringerLink 订阅 |
| 11 | C.-Y. Huang, K.-Z. Ma, ..., X.-Q. Li (2024) | A 16-bit 10-GS/s Calibration-Free DAC Achieving <-77dBc IM3 up to 4.95GHz in 28nm CMOS | *IEEE CICC* | 28nm / 10 GS/s / 免校准电流舵 | 🟡 IEEE Xplore 订阅 |
| 12 | X. Li, L. Zhou, X. Guo, et al. (2024) | A 16-Bit 5 GS/s DAC With Redundant-MSB-Based Digital Pre-Distortion Achieving SFDR >61 dBc Up to 2.4 GHz in 40-nm CMOS | *IEEE TCAS-II* | 40nm / 5 GS/s / 电流舵 + DPD | 🟡 IEEE Xplore 订阅 |
| **13 ★** | Y. Sun, Z. Zhang, Y. Shan, L. Lang, Y. Dong (2024) | Modeling and Mitigating Output-Dependent Modulation in Current-Steering DAC Based on Differential-Quad Switching Scheme | *Electronics* (MDPI) | **180nm CMOS** / 250 MS/s / DQS 电流舵 | 🟢 [MDPI 免费 PDF](https://doi.org/10.3390/electronics13101992) |
| **14 ★** | X. Liu, S.-H. Wei, J. Zhang, J. Yan (2024) | Design of a R-2R type digital to analog converter with low noise and low power consumption | *J. Phys.: Conf. Ser.* (EICT) | **$0.18\ \mu\text{m}$ BCD** / 精密 R-2R | 🟢 IOPscience JPCS（OA 免费） |
| 15 | N. Idros et al. (2024) | A 65-nm CMOS 1 GS/s 45 mW Hybrid DAC With Digital Deglitch Mechanism Achieving 13.83 fJ/step FOM for 5G NR Sub-6 GHz | *IEEE / UM* | 65nm / 1 GS/s / 混合型 | 🟡 IEEE Xplore 订阅 |
| 16 | F. Gagliardi, D. Scintu, M. Piotto, P. Bruschi (2024) | Averaging Dynamic Element Matching Architectures for R-2R Digital-to-Analog Converters | *IEEE* | 精密 R-2R + DEM | 🟡 IEEE Xplore 订阅 |
| 17 | 孙奥运 等 (2024) | 高精度音频 Sigma-Delta 调制器综述 | 《电子与信息学报》 | 音频 16-bit+ / $\Delta\Sigma$ | 🟢 《电子与信息学报》官网 OA / CNKI |
| **18 ★** | B. Qiao, X. Li (2023) | A 16-bit high-low two-stage digital-to-analog converter | *SPIE DSCC* | 成熟工艺 / 高低两级 R-2R | 🟡 SPIE Digital Library 订阅 |
| **19 ★** | K.-J. Wu, Y.-C. Liu, Y.-H. Hu, Y. He, Z. Yu, N. Ning (2023) | An Area-Efficient 16-Bit Four-Channel R-2R DAC Based on Switching On-Resistance Adaptive Calibration Technique | *IEEE* | 多通道 16-bit R-2R | 🟡 IEEE Xplore 订阅 |
| 20 | Y.-S. Fu, C.-Y. Huang, L. Lai, N. Sun, X.-Q. Li, H.-Z. Yang (2022/2023) | A 16-Bit 4.0-GS/s Calibration-Free 65 nm DAC Achieving >70 dBc SFDR and < −80 dBc IM3 Up to 1 GHz With Enhanced CSA-DWA | *IEEE TCAS-I* | 65nm / 4.0 GS/s / 电流舵 | 🟡 IEEE Xplore 订阅 |
| **21 ★** | 张皓然, 焦子豪, 盛炜, 章宇新, 曹燕杰, 陈旻琦 (2022) | 一种 16 位高精度分段式电阻型 DAC 设计 | 《微电子学》 | **$0.18\ \mu\text{m}$ BCD** / 分段电阻型 | 🔵 CNKI / 万方 |
| 22 | C.-Y. Huang, Y.-S. Fu, Z.-K. Yang, et al. (2021) | A 16-bit 4.0-GS/s calibration-free 65 nm DAC with >70 dBc SFDR and <–80 dBc IM3 up to 1 GHz using constant-activity element switching | *IEEE ESSCIRC* | 65nm / 4.0 GS/s / 电流舵 | 🟡 IEEE Xplore 订阅 |
| 23 | Y. Li (2023) | A 20-bit, low-noise, and low-power R-2R DAC with built-in 6R-3R calibration scheme | *IEEE IMWS-AMP* | 超高精度 R-2R（$\ge 16$-bit） | 🟡 IEEE Xplore 订阅 |
| 24 | Sekyere et al. (2023) | Ultra-Small Area High-Linearity R-2R DAC Using Redundancy and Topology Modification | *IEEE* | 精密 R-2R + 数字校准 | 🟡 IEEE Xplore 订阅 |
| 25 | M. J. M. Pelgrom (2021) | Digital-to-Analog Conversion (in *Analog-to-Digital Conversion*) | *Springer* | 系统理论专著 | 🟡 SpringerLink 订阅 |

### B. 2010–2020 年 16-bit DAC 重要里程碑文献（#26–#40）

| 编号 | 作者（年份） | 论文标题 | 期刊 / 会议 | 工艺 / 速率 / 架构 | 获取状态与入口 |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 26 | X. Li et al. (2020) | A survey of high-speed high-resolution current steering DACs | *J. Semicond.* | 14–16 bit 高速综述 | 🟢 JOS 官网 / IOPscience |
| **27 ★** | 张海磊, 居水荣, 戈益坚, 谢亚伟 (2019) | 一种 16 位 1 GHz 四开关电流舵 DAC | 《微电子学》 | **$0.18\ \mu\text{m}$ CMOS** / 1 GS/s | 🔵 CNKI / 万方 |
| 28 | Y. Li, D. Chen (2019) | Low-Cost, High-Precision DAC Design Based on Ordered Element Matching | *IEEE TCAS-I* | 精密电阻/电流 DAC | 🟡 IEEE Xplore 订阅 |
| 29 | C.-H. Lin, K. Wong, et al. (2018) | A 16b 6GS/s Nyquist DAC with IMD <-90dBc up to 1.9GHz in 16nm CMOS | *IEEE ISSCC* | 16nm / 6 GS/s / 电流舵 | 🟡 IEEE Xplore 订阅 |
| 30 | S. Su, M. S.-W. Chen (2018) | A 16-bit 12-GS/s Single-/Dual-Rate DAC With a Successive Bandpass $\Delta\Sigma$ Modulator | *IEEE JSSC* | 65nm / 12 GS/s / 双速率电流舵 | 🟡 IEEE Xplore 订阅 |
| **31 ★** | N. Gulati (2017) | Design of 16 bit 180nm CMOS Fully Segmented DAC | *IJETTCS* | **180nm CMOS** / 全分段电流舵 | 🟢 IJETTCS 官网（OA 免费） |
| **32 ★** | IEEE (2016) | A 16-bit 4 MSPS DAC for lock-in amplifier in 65nm CMOS | *IEEE* | 65nm / **4 MSPS** / R-2R | 🟡 IEEE Xplore 订阅 |
| **33 ★** | W. Yang, J. Zang, T. Li, P. Luo, et al. (2015) | A 16 b 2 GHz digital-to-analog converter in 0.18 μm CMOS with digital calibration technology | *J. Semicond.*（中电科24所） | **$0.18\ \mu\text{m}$ CMOS** / 2 GS/s | 🟢 [JOS 官网免费全文](https://www.jos.ac.cn/article/doi/10.1088/1674-4926/36/10/105002) |
| 34 | G. Engel, M. Clara, H. Zhu, P. S. Wilkins (2015) | A 16-bit 10Gsps current steering RF DAC in 65nm CMOS achieving 65dBc ACLR multi-carrier performance at 4.5GHz Fout | *IEEE VLSI Circuits* | 65nm / 10 GS/s / RF 电流舵 | 🟡 IEEE Xplore 订阅 |
| 35 | E. Bechthum, G. I. Radulov, J. Briaire, et al. (2015/2016) | A 5.3 GHz 16b 1.75 GS/s Wideband RF Mixing-DAC Achieving IMD < -82 dBc Up to 1.9 GHz | *IEEE ISSCC / JSSC* | 65nm / 1.75 GS/s / Mixing-DAC | 🟡 IEEE Xplore 订阅 |
| 36 | H. Van de Vel, J. Briaire, ..., P. Zijlstra (2014) | A 240mW 16b 3.2GS/s DAC in 65nm CMOS with <-80dBc IM3 up to 600MHz | *IEEE ISSCC* | 65nm / 3.2 GS/s / 电流舵 | 🟡 IEEE Xplore 订阅 |
| 37 | R. J. Acharya (2014) | A 45-nm CMOS 16-bit Segmented Current-Steering Digital-to-Analog Converter | *IJRDET* | 45nm / 1 GS/s / 6+10 分段 | 🟢 IJRDET 官网（OA 免费） |
| 38 | R. K. Mahapatro, S. Pine (2015) | Design of a Low Power Current Steering Digital to Analog Converter in CMOS | *Proc.* | CMOS / 低功耗 16-bit 电流舵 | 🟡 会议论文集检索 |
| 39 | R. Hezar, L. Risbo, et al. (2012/2013) | A 110dB SNR and 0.5mW current-steering audio DAC implemented in 45nm CMOS | *IEEE* | 45nm / 音频电流舵 | 🟡 IEEE Xplore 订阅 |
| **40 ★** | ResearchGate (368474620) | A Design of 16-bit $\Pi$-Type DAC Employing Three-Stage Indirect Feedback Compensation OPAMP | *IEEE / Proc.* | **$0.18\ \mu\text{m}$ CMOS** / $\Pi$ 型电阻网络 | 🟡 ResearchGate / IEEE |

### C. 经典奠基与成熟工艺 / 1–100 MSPS 标杆文献（#41–#50）

| 编号 | 作者（年份） | 论文标题 | 期刊 / 会议 | 工艺 / 速率 / 架构 | 获取状态与入口 |
| :---: | :--- | :--- | :--- | :--- | :--- |
| 41 | M. C. Bh, S. Dasgupta (2009) | A 1.2 volt, 90nm, 16-bit three way segmented digital to analog converter (DAC) for low power applications | *IEEE ISQED* | 90nm / 1.2 V / 三段分段 | 🟡 IEEE Xplore 订阅 |
| 42 | A. Jha, P. Kinget (2008) | Wideband Signal Synthesis Using Interleaved Partial-Order Hold Current-Mode DACs | *IEEE TCAS-II* | 电流模交织理论 | 🟡 IEEE Xplore 订阅 |
| **43 ★** | D. Mercer (2007) | Low-Power Approaches to High-Speed Current-Steering Digital-to-Analog Converters in 0.18-μm CMOS | *IEEE JSSC* | **$0.18\ \mu\text{m}$ CMOS** / 低功耗电流舵 | 🟡 IEEE Xplore 订阅 |
| **44 ★** | T. Parthasarathy, T. Kuyel, et al. (2006/2007) | A 16-bit resistor string DAC with full-calibration at final test | *IEEE* | **$0.5\ \mu\text{m}$ 5V CMOS** / 电阻串 + OTP | 🟡 IEEE Xplore 订阅 |
| **45 ★** | G. Raja, B. Bhaumik (2006) | 16-bit segmented type current steering DAC for video applications | *IEEE VLSI Design* | **$0.35\ \mu\text{m}$ CMOS** / **50 MS/s** | 🟡 IEEE Xplore 订阅 |
| 46 | K. Nguyen, A. Bandyopadhyay, B. Adams, et al. (2005) | A 108 dB SNR, 1.1 mW Oversampling Audio DAC With A Three-Level DEM Technique | *IEEE JSSC* | 过采样音频 DAC | 🟡 IEEE Xplore 订阅 |
| **47 ★** | W. G. Schofield, D. Mercer, L. P. St-Onge (2003) | A 16b 400MS/s DAC with <-80dBc IMD to 300MHz and <-160dBm/Hz noise power spectral density | *IEEE ISSCC* | **$0.18\ \mu\text{m}$ CMOS** / 400 MS/s | 🟡 IEEE Xplore 订阅 |
| **48 ★** | J. Pirkkalaniemi, M. Kosunen, K. Halonen (2003) | A digital calibration for a 16-bit, 400-MHz current-steering DAC | *IEEE ISCAS* | **$0.18\ \mu\text{m}$ 时代** / 400 MHz | 🟡 IEEE Xplore 订阅 |
| **49 ★** | D. A. Mercer (1994) | A 16-b D/A converter with increased spurious free dynamic range | *IEEE JSSC* | **BiCMOS** / **40 MSPS** / 电流舵 | 🟡 IEEE Xplore 订阅 |
| **50 ★** | D. W. J. Groeneveld, H. J. Schouwenaars, H. A. H. Termeer, C. A. A. Bastiaansen (1989) | A self-calibration technique for monolithic high-resolution D/A converters | *IEEE JSSC* | **成熟 CMOS** / 自校准电流舵 | 🟡 IEEE Xplore 订阅 |

---

## 六、精选 20 篇核心文献深度拆解（180nm 制程左右 OR 1–100 MSPS 级）

### 第一组：180nm CMOS 电流舵架构（高动态线性度与片上校准，7 篇）
1. **【#13】Sun et al. (2024, *Electronics*)** — *180nm CMOS，16-bit 250 MS/s 电流舵（流片实测，🟢 免费可下）*
   * 深度剖析差分四开关（DQS）中开关栅漏电容与尾节点耦合引起的“输出相关调制”失真，通过增加隔离管实现 $\text{SFDR} = 76.13\text{ dB}$ 与 $\pm 2/\pm 4\text{ LSB}$ DNL/INL。
2. **【#47】Schofield, Mercer, St-Onge (2003, *IEEE ISSCC*)** — *$0.18\ \mu\text{m}$ CMOS，16-bit 400 MS/s（流片实测）*
   * ADI 16-bit $0.18\ \mu\text{m}$ TxDAC 工业级标杆：片上自校准引擎保证 16-bit 单调性，阱自举 + 局部偏置实现 $<-160\text{ dBm/Hz}$ NSD。
3. **【#33】Yang et al. (2015, *J. Semicond.*，中电科24所)** — *$0.18\ \mu\text{m}$ CMOS，16-bit 2 GS/s（流片实测，🟢 免费可下）*
   * 高 5 位电流源数字域校准 + $\min(\max|\text{INL}|)$ 约束 DNL 算法，INL 从 $\pm 12.7\text{ LSB}$ 压缩至 $\pm 4.3\text{ LSB}$。
4. **【#27】张海磊 等 (2019, 《微电子学》)** — *$0.18\ \mu\text{m}$ CMOS，16-bit 1 GHz 四开关电流舵*
   * 验证 $0.18\ \mu\text{m}$ CMOS 下四开关（Quad-Switch）结构对码相关开关毛刺和偶次谐波的抑制效果。
5. **【#43】D. Mercer (2007, *IEEE JSSC*)** — *$0.18\ \mu\text{m}$ CMOS 低功耗高速电流舵方法论*
   * 针对 $0.18\ \mu\text{m}$ 节点讲透开关驱动摆幅优化、低交叉点锁存器与低功耗设计技巧。
6. **【#48】Pirkkalaniemi et al. (2003, *IEEE ISCAS*)** — *$0.18\ \mu\text{m}$ 时代 16-bit 400 MHz 数字校准*
   * 低硬件开销的数字校准状态机实现思路，适合在 180nm 数字库面积受限时采用。
7. **【#31】N. Gulati (2017, *IJETTCS*)** — *180nm CMOS 全分段 16-bit 电流舵（🟢 免费可下）*
   * 双 8-bit 温度计全分段级联结构，可作为 180nm 下分段比例权衡（如 6+4+6 vs 8+8）的对比参考。

### 第二组：180nm CMOS / BCD 精密电阻型、R-2R 与高压多通道（7 篇）
8. **【#2】Luo et al. (2026, *IEEE/Optica JLT*)** — *180nm BCD，16-bit 16 通道 26 V 高压 DAC（流片实测）*
   * 示范如何在 180nm BCD 工艺下兼顾 16-bit 高分辨率、16 通道串扰隔离与 26 V DMOS 高压输出级设计。
9. **【#9】Redundancy-Interpolated Three-Segment 16-bit DAC (2025)** — *180nm CMOS，三段冗余插值*
   * 利用三段结构与冗余插值机制解决 16-bit 静态失配与非单调问题。
10. **【#14】Liu et al. (2024, *JPCS/EICT*)** — *$0.18\ \mu\text{m}$ BCD，16-bit 低噪低功耗 R-2R（🟢 免费可下）*
    * 输出 10–14 V 宽摆幅，核心功耗仅 0.5 mW，重点优化电阻网络与开关阻抗匹配。
11. **【#21】张皓然 等 (2022, 《微电子学》)** — *$0.18\ \mu\text{m}$ BCD，16-bit 分段式电阻型 DAC*
    * 贴合国内 $0.18\ \mu\text{m}$ BCD 代工模型，对分段电阻网络版图梯度抑制与失配分析具有直接实操参考价值。
12. **【#40】$\Pi$-Type 16-bit DAC (ResearchGate 368474620)** — *$0.18\ \mu\text{m}$ CMOS，$\Pi$ 型电阻网络 + 三级间接反馈运放*
    * 用 26 只电阻的 $\Pi$ 型网络替代 33 只电阻 T 型网络，配套 100 dB 增益、90 MHz 单位增益带宽的三级间接反馈补偿缓冲器。
13. **【#19】Wu et al. (2023，电子科大)** — *16-bit 四通道 R-2R，开关 $R_{on}$ 自适应校准*
    * 通过自适应校准实现全统一开关尺寸，解决 CMOS R-2R 开关面积随比特权重按比例缩放导致的面积爆炸问题。
14. **【#3】Yuan et al. (2026, *IEEE ASDIT*)** — *单片 16-bit 全数字校准分段电压型 R-2R*
    * 代表 2026 年“无激光修调”单片 16-bit 电压模式 R-2R 的最新全数字校准实现路径。

### 第三组：1–100 MSPS 速率段标杆及成熟工艺核心校准奠基（6 篇）
15. **【#32】IEEE Lock-in Amplifier DAC (2016)** — *65nm CMOS，**16-bit 4 MSPS** R-2R*
    * 精准落在 1–10 MSPS 精密中速区间的 16-bit R-2R 实测设计。
16. **【#45】Raja & Bhaumik (2006, *IEEE VLSI Design*)** — *$0.35\ \mu\text{m}$ CMOS，**16-bit 50 MS/s** 分段电流舵*
    * 给出完整的 Pelgrom 失配面积计算、温度计/二进制最优分段推导以及防电流源进入线性区的开关驱动交叉点优化法（$\text{INL} < 0.3\text{ LSB}, \text{DNL} < 0.1\text{ LSB}$）。
17. **【#49】D. A. Mercer (1994, *IEEE JSSC*)** — *BiCMOS，**16-bit 40 MSPS** 高 SFDR 电流舵*
    * 40 MSPS 中速 16-bit DDS DAC 里程碑论文，详述高速开关瞬态非线性对频域 SFDR 的限制及低毛刺开关改进方案。
18. **【#18】Qiao & Li (2023, *SPIE DSCC*)** — *16-bit 高低两级 R-2R 架构*
    * 在精密中低速 16-bit R-2R 设计中通过高低两级隔离减少模拟开关压降误差。
19. **【#44】Parthasarathy, Kuyel et al. (2006/2007, *IEEE*)** — *$0.5\ \mu\text{m}$ 5V CMOS，四通道 16-bit 电阻串 + 终测 OTP 全校准*
    * 仅用普通 CMOS 电阻串 + 33 控制点分段线性（PWL）OTP 存储 + 12-bit 辅助 Cal-DAC，封装后终测一次完成校准，INL 改善约 10 倍，完全消除激光修调。
20. **【#50】Groeneveld et al. (1989, *IEEE JSSC*)** — *成熟 CMOS，16-bit 电流源片上自校准鼻祖*
    * 经典“1 个参考电流源 + 轮询校准（Current Copier）”后台自校准原理，是 180nm 下实现 16-bit 1–100 MSPS 电流舵 DAC 最稳健的静态校准底座。

---

## 七、面向“180nm / 1–100 MSPS 16-bit DAC”的工程选型速查建议

* **1–5 MSPS 精密电压输出（低功耗、低 INL）**：首选 **分段 R-2R（高 4–6 位温度计 + 低位 R-2R）**，结合 **#19（开关 $R_{on}$ 自适应校准）** 或 **#44（OTP 分段线性 + 辅助 Cal-DAC）**，对标商用 **TI DAC8811 / ADI AD5541A**。
* **10–100 MSPS 通信/DDS/仪器（高 SFDR、低毛刺）**：首选 **180nm CMOS 三段电流舵（如 6T+4T+6B 或 5T+5T+6B）**，静态精度采用 **#50（后台电流轮询自校准）** 或 **#33（高位数字校准/CALDAC）**，动态性能引入 **#13/#27（DQS 四开关 + 隔离管）** 与 **#43/#47（低交叉点开关驱动 + 共源共栅电流源）**，对标商用 **LTC1668（50 MSPS）** 与 **AD9786（100 MSPS）**。
* **高压/多通道工业驱动（$> 10\text{ V}$）**：采用 **180nm BCD** 工艺，结合 **#2（高压输出级）** 与 **#21/#14（分段电阻/低噪 R-2R）**。