# HRG_WA / DAC 技术资料与数据手册归档入口

本目录用于集中管理本项目 **DAC（数模转换器）** 相关的调研报告、商业器件数据手册、核心专利全文、权威设计手册、开源学术论文以及深度技术解析文档。

## 核心文档导航

1. **[16-bit DAC 深度技术调研报告（`16_bit_dac.md`）](16_bit_dac.md)**：16-bit DAC 主流架构、2021–2026 学术脉络、12 项核心专利、商业标杆选型、50 篇精选文献总表与面向 180 nm / 1–100 MSPS 的 20 篇核心拆解。
2. **[资料下载与本地验真总清单（`DOWNLOAD_MANIFEST.md`）](DOWNLOAD_MANIFEST.md)**：已下载归档至 `G:\HRG_WA\DAC\` 的 **56 份 PDF（129.37 MB，100% 通过 `%PDF-` + `%%EOF` + SHA-256 去重校验）** 逐项索引、未直下订阅文献获取指南，以及 `G:\学习资料` 本地既有 DAC 经典资料联动索引。
3. **[ADI AD9704/05/06/07 与 TI DAC11001B 数据手册全景深度解析（`google_md/51`）](../google_md/51_AD9707系列与TI_DAC11001B数据手册深度解析及16bit_DAC资料归档_20261225.md)**：两份本地数据手册的图文级穿透剖析、Rev.D→Rev.G 与 SLASF03/SLAU806 勘误排雷、6.8 kHz `HRG_WA` 误差定量预算与 180 nm 自研 DAC 架构映射。

## 本地 PDF 文件夹结构（存放于 `G:\HRG_WA\DAC\`，按 `.gitignore` 规则不推送至 GitHub）

```text
G:\HRG_WA\DAC\
├── 16_bit_dac.md                                 # 16-bit DAC 技术调研清单
├── DOWNLOAD_MANIFEST.md                          # 56 份 PDF 完整验真清单与 SHA-256
├── README.md                                     # 本入口说明
├── C514293_E984F0269A928A2F1747C6E18BD8CD31.pdf  # 原件 1：ADI AD9704/05/06/07 (Rev. D)
├── TI-DAC11001B(1).pdf                           # 原件 2：TI DAC11001B (ZHCSPG5 中文版)
├── patents/                                      # 12/12 项核心专利官方 PDF 全文
├── datasheets/                                   # 17 份商用 DAC 手册（ADI 7 + TI 8 + 2 最新原版）
├── appnotes_handbooks/                           # 18 份权威手册（ADI Handbook 全9章 + MT×5 + TI×4）
└── papers/                                       # 7 篇合法开源（OA）论文全文
```
