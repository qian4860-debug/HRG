# HRG_WA/DAC 资料下载与本地归档总清单（DOWNLOAD_MANIFEST）

**归档日期**：2026-12-25  
**来源清单**：[`16_bit_dac.md`](16_bit_dac.md) + 本地原有两份数据手册  
**本地 PDF 存放路径**：`G:\HRG_WA\DAC\`（按仓库 `.gitignore` 规则，`*.pdf` 留本地工作区，Markdown 索引与深度解析同步入库并推送 GitHub）  
**全量完整性验真结果**：**56 / 56 份 PDF 全部通过 `%PDF-` 文件头 + `%%EOF` 文件尾 + SHA-256 去重校验（`VALID = 56, BAD = 0, DUP = 0`）**

---

## 一、归档汇总统计

| 分类目录 | 计划条目（源自 `16_bit_dac.md` + 补充） | 已下载并验真（份） | 总体积 | 未直下条目说明 |
| :--- | :---: | :---: | :---: | :--- |
| **根目录原有数据手册** | 2（AD9704–07 Rev.D + TI DAC11001B ZHCSPG5） | **2** | 4.13 MB | 原文件完整保留，零改动 |
| **`patents/` 核心专利全文** | 12（US×7、KR×1、CN×4） | **12 / 12（100%）** | 17.80 MB | 无遗漏，12 份 SHA-256 全唯一 |
| **`datasheets/` 商用 DAC 数据手册** | 17（TI×8、ADI×7 + 2 份最新官方原版对照）+ SGMICRO×2 | **17 / 19** | 33.43 MB | 圣邦微 `SGM5355-16`、`SGM71622R8B` 官网采用动态鉴权防直链，需浏览器手动检索下载 |
| **`appnotes_handbooks/` 权威手册与应用笔记** | ADI Handbook 全 9 章 + MT×5 + TI 精密 DAC 指南/EVM×4 | **18 / 18（100%）** | 40.70 MB | 含 Walt Kester *The Data Conversion Handbook* 完整 9 章、MT-014/015/016/017/091、TI BP-DAC11001EVM 手册等 |
| **`papers/` 精选 16-bit DAC 开源论文** | 50 篇中合法 OA 论文（原标 🟢 8 篇 + 新实证 🟢 `#15` IEEE Access） | **7**（实收 OA） | 33.31 MB | `#31 IJETTCS`、`#37 IJRDET` 原小期刊站点超时无响应；41 篇 🟡/🔵 论文属机构订阅（IEEE/Elsevier/Springer/SPIE/CNKI），见第五节 |
| **合计** | — | **56 份有效 PDF** | **129.37 MB** | 0 损坏、0 截断、0 重复 |

---

## 二、根目录原有两份核心数据手册（本次深度解析对象）

| 文件名 | 芯片型号与版本 | 体积 (Bytes) | SHA-256 (前16位) | 说明 |
| :--- | :--- | ---: | :--- | :--- |
| `C514293_E984F0269A928A2F1747C6E18BD8CD31.pdf` | **ADI AD9704/AD9705/AD9706/AD9707**（Rev. D, 11/2017, 42 页） | 1,355,930 | `970CAD1CEC5C8802` | 原文件保留；已在 `datasheets/` 同步下载最新 Rev. G (07/2023) 做逐项勘误对照 |
| `TI-DAC11001B(1).pdf` | **TI DAC11001B**（ZHCSPG5 中文版, 12/2021, 53 页） | 2,979,315 | `4C7A29A376D05559` | 原文件保留；已在 `datasheets/` 同步下载英文原版 `SLASF03` 及 `appnotes_handbooks/` EVM 手册 `SLAU806` |

> **两份手册超详细技术剖析报告**：[`../google_md/51_AD9707系列与TI_DAC11001B数据手册深度解析及16bit_DAC资料归档_20261225.md`](../google_md/51_AD9707系列与TI_DAC11001B数据手册深度解析及16bit_DAC资料归档_20261225.md)

---

## 三、已下载文件逐项清单（含 SHA-256 验真）

### 3.1 `patents/` — 12 项核心专利全文（12 / 12 全齐）

| 文件名 | 专利类型与核心主题 | 体积 (Bytes) | SHA-256 (前16位) | 状态 |
| :--- | :--- | ---: | :--- | :---: |
| `patents/US9548752B1.pdf` | 电流舵 DAC 上电前台估计与校正 DAC 偏置校准 | 1,186,493 | `650149FE273C8CA9` | ✅ OK |
| `patents/US9184764B1.pdf` | 高速低延迟双子单元互补开关消毛刺电流舵 DAC | 810,208 | `5D6749503F76C393` | ✅ OK |
| `patents/US7994957B2.pdf` | 上采样归零 + 三电平电流舵单元抑抖动与 ISI | 1,415,230 | `77E8122222E1A8FC` | ✅ OK |
| `patents/US9584152B1.pdf` | 双电流开关模块高速电流舵 DAC | 1,347,344 | `107BE9DA8CAC3FB0` | ✅ OK |
| `patents/US20140167988A1.pdf` | 免片上高精度校准 ADC 的 DAC 权重误差估计与校准 | 1,615,162 | `C5F74FAE69BFAF12` | ✅ OK |
| `patents/US20160149587A1.pdf` | Broadcom 高效 DEM 行列/N 维电流舵译码器 | 2,502,715 | `AE58D39C88020B37` | ✅ OK |
| `patents/US8487800B2.pdf` | 电阻型 DAC 拓扑优化与线性度增强 | 3,302,928 | `CEFC8EFE8D0AADD2` | ✅ OK |
| `patents/KR100727884B1.pdf` | 中高速 DAC 码字翻转毛刺抑制电路 | 1,164,661 | `FDD46AF7D3136E35` | ✅ OK |
| `patents/CN106330184A.pdf` | 基于动态误差校正技术的电流舵 DAC | 908,765 | `B183DB62DA6DB58D` | ✅ OK |
| `patents/CN109586725B.pdf` | 超高精度 R-2R 电阻网络 MOS 开关阵列匹配 | 1,476,759 | `0810AA709409C31F` | ✅ OK |
| `patents/CN113114246B.pdf` | 成都华微电子：高精度微电流 R-2R 线性校准电路 | 2,574,925 | `5D01496DD6D8DE8A` | ✅ OK |
| `patents/CN114070319A.pdf` | 改进型 R-2R 数模转换器 | 365,919 | `8E0C3FABDF01B61F` | ✅ OK |

### 3.2 `datasheets/` — 商业 16-bit DAC 标杆手册与最新对照版（17 份）

| 文件名 | 器件型号 / 速率 / 架构 | 体积 (Bytes) | SHA-256 (前16位) | 状态 |
| :--- | :--- | ---: | :--- | :---: |
| `datasheets/ADI_LTC1668.pdf` | ADI/LTC LTC1668（16b / 50 MSPS 电流舵） | 903,272 | `AE7D046312D10ADD` | ✅ OK |
| `datasheets/ADI_AD9786.pdf` | ADI AD9786（16b / 100 MSPS 经典 0.18 µm TxDAC） | 1,558,784 | `840EAD11FC36BB78` | ✅ OK |
| `datasheets/ADI_AD5541A.pdf` | ADI AD5541A（16b / 1 µs 分段 R-2R 无缓冲） | 438,984 | `AEC921FA32A27EDE` | ✅ OK |
| `datasheets/ADI_AD5542A.pdf` | ADI AD5542A（16b / 1 µs 分段 R-2R 带开尔文/双极） | 508,653 | `8AD00FEC331DDE5F` | ✅ OK |
| `datasheets/ADI_AD5665R.pdf` | ADI AD5665R（4 通道 16b 电阻串 + 基准 + I²C） | 1,515,604 | `92AE60D05500E362` | ✅ OK |
| `datasheets/ADI_MAX5891.pdf` | ADI/Maxim MAX5891（16b / 600 MSPS 电流舵） | 1,654,175 | `F38302B9E9257FB7` | ✅ OK |
| `datasheets/ADI_AD9084.pdf` | ADI AD9084（16b / 28 GSPS MxFE RF-DAC） | 5,122,023 | `FACEEF49C7230B2B` | ✅ OK |
| `datasheets/TI_DAC8811.pdf` | TI DAC8811（16b / 0.5 µs 精密电流输出 R-2R MDAC） | 1,234,955 | `4F4BA229F2392A77` | ✅ OK |
| `datasheets/TI_DAC8830.pdf` | TI DAC8830（16b / 1 µs 超低功耗无缓冲 R-2R） | 1,482,711 | `0D278957E743753A` | ✅ OK |
| `datasheets/TI_DAC716.pdf` | TI DAC716（16b / 6 µs 0–10 V 精密电压输出） | 295,083 | `95503257247A2D9E` | ✅ OK |
| `datasheets/TI_DAC161P997.pdf` | TI DAC161P997（16b 4–20 mA ΔΣ 环路 DAC） | 953,407 | `CE9CEE9B0CD75E7A` | ✅ OK |
| `datasheets/TI_DAC8550.pdf` | TI DAC8550（16b 10 µs 电阻串低功耗电压输出） | 999,814 | `4F163F5E0F6057CF` | ✅ OK |
| `datasheets/TI_DAC5681.pdf` | TI DAC5681（16b / 1.0 GSPS 电流舵） | 2,188,618 | `02EE51F710D0DEC8` | ✅ OK |
| `datasheets/TI_DAC3482.pdf` | TI DAC3482（双通道 16b / 1.25 GSPS 电流舵） | 3,087,883 | `5F42A7F5FC092084` | ✅ OK |
| `datasheets/TI_DAC39RF20.pdf` | TI DAC39RF20（16b / 22–24 GSPS RF-DAC） | 7,347,353 | `E4C6EF6AF4544716` | ✅ OK |
| `datasheets/ADI_AD9704_9705_9706_9707_Latest.pdf` | **补充对照**：AD9704–07 官方最新 Rev. G (2023-07) | 2,893,838 | `C8F0BF9BD6FC5B3D` | ✅ OK |
| `datasheets/TI_DAC11001B_EN_SLASF03.pdf` | **补充对照**：TI DAC11001B 英文官方原版 SLASF03 | 3,476,745 | `3D8FB1D4EBEFDE71` | ✅ OK |
| *SGM5355-16 / SGM71622R8B* | 圣邦微官网 Next.js 鉴权防直链 | — | — | ⚠️ 需浏览器访问 `sg-micro.com` 手动下载 |

### 3.3 `appnotes_handbooks/` — 权威设计手册与应用笔记（18 份）

| 文件名 | 内容主题 | 体积 (Bytes) | SHA-256 (前16位) | 状态 |
| :--- | :--- | ---: | :--- | :---: |
| `appnotes_handbooks/ADI_MT-014.pdf` | String DACs and Thermometer (Fully Decoded) DACs | 67,436 | `3085D39D362D12F9` | ✅ OK |
| `appnotes_handbooks/ADI_MT-015.pdf` | Basic DAC Architectures II: Binary DACs & R-2R Ladders | 103,060 | `06EFBA12D365C95D` | ✅ OK |
| `appnotes_handbooks/ADI_MT-016.pdf` | Basic DAC Architectures III: Segmented DACs | 81,537 | `C7B1EA5E205B3BCF` | ✅ OK |
| `appnotes_handbooks/ADI_MT-017.pdf` | Oversampling Interpolating DACs | 155,512 | `BC28F094CE15FF39` | ✅ OK |
| `appnotes_handbooks/ADI_MT-091.pdf` | DAC Glitch Impulse & Settling Time Measurement | 241,619 | `9E9BACD6914F731E` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch1_History.pdf` | Walt Kester *Data Conversion Handbook* Ch.1 发展史 | 9,682,385 | `DA307731A892668B` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch2_Fundamentals.pdf` | Ch.2 采样数据系统基础（静态/动态指标定义） | 1,451,092 | `E59373C54E4A2D18` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch3_Architectures.pdf` | **Ch.3 数据转换器架构（含 DAC 全架构精讲）** | 4,655,963 | `EC0256D33212F331` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch4_ConvertersInSystem.pdf` | Ch.4 数据转换器在系统中的应用 | 5,652,365 | `555C3DFD6C9E9E6F` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch5_Testing.pdf` | Ch.5 数据转换器测试（INL/DNL/SFDR/Glitch） | 3,209,418 | `7165121ABB1117E0` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch6_Interfacing.pdf` | Ch.6 数字与模拟接口设计 | 1,099,944 | `5FE3A792EA95256D` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch7_SupportCircuitry.pdf` | Ch.7 基准、运放驱动与支持电路 | 1,943,569 | `C58A3F5A698E279E` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch8_HardwareDesignPart1.pdf` | Ch.8 硬件设计技术（电源/接地/去耦上） | 5,610,438 | `619E715C4B1A9581` | ✅ OK |
| `appnotes_handbooks/ADI_DataConversionHandbook_Ch9_HardwareDesign.pdf` | Ch.9 硬件设计技术（布板/EMI/热电动势下） | 3,246,651 | `4483A23EA2E50B58` | ✅ OK |
| `appnotes_handbooks/TI_BP-DAC11001EVM_UserGuide_SLAU806.pdf` | **TI BP-DAC11001EVM 官方评估板原理图、PCB 与 BOM** | 3,343,900 | `B69C511E246CF382` | ✅ OK |
| `appnotes_handbooks/TI_DAC_All_Precision_Occasions_SLYT300.pdf` | TI *A DAC for All Precision Occasions*（R-2R vs 电阻串毛刺/建立） | 704,916 | `D341ECB9E667FD4F` | ✅ OK |
| `appnotes_handbooks/TI_Precision_DAC_SelectionGuide_SDAA326.pdf` | TI Precision Data Converter Selection Guide | 1,314,855 | `4DAE9DBC56D1009D` | ✅ OK |
| `appnotes_handbooks/TI_Understanding_Data_Converters_SLAA013.pdf` | TI *Understanding Data Converters* 基础权威指南 | 127,660 | `38798E2D27E88F6D` | ✅ OK |

### 3.4 `papers/` — 已下载合法开源（OA）论文全文（7 篇）

| `16_bit_dac.md` 编号 | 文件名 | 期刊 / DOI / 工艺要点 | 体积 (Bytes) | SHA-256 (前16位) |
| :---: | :--- | :--- | ---: | :--- |
| **#8** | `papers/08_Ma2025_Modern_DAC_Design_HighSpeed_HighLinearity_EmSci.pdf` | *Electromagnetic Science* (`10.23919/emsci.2025.0061`)，清华大学李学清团队高速高线性 DAC 权威综述（OA） | 10,400,933 | `732B5F330D02990D` |
| **#13 ★** | `papers/13_Sun2024_180nm_16bit_250MSs_DQS_CSDAC_Electronics.pdf` | MDPI *Electronics* (`10.3390/electronics13101992`)，**180 nm CMOS 16b 250 MS/s DQS 电流舵流片实测**（OA） | 2,233,613 | `71DA051C75E2A371` |
| **#14 ★** | `papers/14_Liu2024_180nmBCD_16bit_R2R_LowNoise_JPCS.pdf` | IOPscience *JPCS* (`10.1088/1742-6596/2810/1/012018`)，**0.18 µm BCD 16b 0.5 mW 低噪 R-2R**（OA） | 6,610,286 | `3275CD03EBDE10BA` |
| **#15** | `papers/15_Idros2024_65nm_1GSs_45mW_Hybrid_DAC_IEEEAccess.pdf` | *IEEE Access* (`10.1109/ACCESS.2024.3486069`)，65 nm 16b 1 GS/s 45 mW 数字消毛刺混合 DAC（实证为 CC-BY OA，已直下！） | 6,030,134 | `9E422E2255CC8A39` |
| **#17** | `papers/17_Sun2024_Audio_SigmaDelta_Review_JEIT.pdf` | 《电子与信息学报》(`10.11999/JEIT231208`)，高精度音频 ΔΣ 调制器与反馈 DAC 失配抑制综述（OA） | 3,354,529 | `59933D3FC4676EA2` |
| **#26** | `papers/26_Li2020_Survey_HighSpeed_HighRes_CSDAC_JOS.pdf` | *J. Semicond.* (`10.1088/1674-4926/41/11/111404`)，高速高分辨电流舵 DAC 综述（OA） | 1,596,292 | `32B764B72440D224` |
| **#33 ★** | `papers/33_Yang2015_180nm_16bit_2GHz_DAC_JOS.pdf` | *J. Semicond.* (`10.1088/1674-4926/36/10/105002`)，**中电科 24 所 0.18 µm CMOS 16b 2 GS/s 数字校准流片实测**（OA） | 4,706,053 | `E6F8EF8FDC966947` |

---

## 四、未直下文献状态如实记录（不绕过付费墙）

1. **原标 🟢 但官网不可达（2 篇）**：
   - `#31 ★` N. Gulati (2017), *Design of 16 bit 180nm CMOS Fully Segmented DAC*, *IJETTCS* Vol.6 No.2 (`IJETTCS-2017-04-12-56.pdf`) — `ijettcs.org` 当前无响应；
   - `#37` R. J. Acharya (2014), *A 45-nm CMOS 16-bit Segmented Current-Steering DAC*, *IJRDET* Vol.2 No.3 — `ijrdet.com` 当前无响应。
2. **需高校/机构订阅下载（🟡 39 篇 + 🔵 中文 2 篇 = 41 篇）**：
   - **重点推荐通过校园网 IEEE Xplore / CNKI 优先补齐的 15 篇 ★ 核心文献**：`#2` (JLT 2026 180nm BCD 26V)、`#3` (ASDIT 2026 R-2R 数字校准)、`#9` (2025 180nm 三段冗余插值)、`#18` (SPIE 2023 两级 R-2R)、`#19` (Wu 2023 开关 $R_{on}$ 自适应校准)、`#21` (《微电子学》2022 0.18 µm BCD 分段电阻)、`#27` (《微电子学》2019 0.18 µm 四开关电流舵)、`#32` (IEEE 2016 4 MSPS 锁相放大器 R-2R)、`#40` (0.18 µm $\Pi$ 型 DAC)、`#43` (Mercer 2007 JSSC 0.18 µm 低功耗电流舵)、`#44` (Parthasarathy 2006 0.5 µm OTP 校准电阻串)、`#45` (Raja 2006 0.35 µm 50 MS/s 电流舵)、`#47` (Schofield 2003 ISSCC 0.18 µm 400 MS/s TxDAC)、`#48` (Pirkkalaniemi 2003 ISCAS 数字校准)、`#49` (Mercer 1994 JSSC 40 MSPS)、`#50` (Groeneveld 1989 JSSC 自校准电流源鼻祖)。
   - 其余 26 篇非 ★ 订阅文献（`#1, #4–#7, #10–#12, #16, #20, #22–#25, #28–#30, #34–#36, #38–#39, #41–#42, #46`）按 `16_bit_dac.md` 第五节标注通过 IEEE Xplore / ScienceDirect / SpringerLink 获取。
3. **TI Precision Labs – DACs**：TI 官方主载体为在线视频课程（`ti.com/video/series/precision-labs/ti-precision-labs-digital-to-analog-converters-dacs.html`），已将对应的核心书面参考文档（`SLAA013`、`SLYT300`、`SDAA326`、`SLAU806`）下载归入 `appnotes_handbooks/`。

---

## 五、`G:\学习资料` 已有本地 DAC 经典参考联动索引（避免重复寻找）

按本工程参考目录规范，以下高质量 DAC 经典资料已存在于 `G:\学习资料\`，可直接配合本目录使用：
- `G:\学习资料\学生学习资源\模拟集成电路经典书籍\Razavi\A circuit for all seasons\The Current-Steering DAC.pdf`（Razavi 电流舵 DAC 经典专文）
- `G:\学习资料\资料\电路学习\eetop.cn_鲁汶大学资料ADC-DAC.part01\鲁汶大学资料ADC-DAC\DAC.ppt`（KU Leuven 经典 CMOS DAC 设计讲义，15.7 MB）
- `G:\学习资料\资料\电路学习\eetop.cn_高速数据转换器设计\高速数据转换器设计.pdf`（高速数据转换器设计全书，68.0 MB）
- `G:\学习资料\资料\电路学习\eetop.cn_Sigma-Delta DAC数字调制器研究、设计及FPGA实现.pdf`（ΔΣ DAC 调制器与 FPGA 实现）
- `G:\学习资料\HRG\HRG_WA\google_md\09_DAC非线性独立标定_物理残差解耦与弱速反例闭环验证_20261207.md` & `11_动态感知Q12_DEF12闭环_多阶跃恢复与Vivado_RTL原生三方验证_20261207.md`（本项目驱动 DAC 非线性与动态建立误差实证）
