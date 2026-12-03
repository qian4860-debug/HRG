# google_md · Google Antigravity 生成文档与沟通索引

本目录与 [`DSH_md/`](../DSH_md/README.md)、[`codex_md/`](../codex_md/README.md) 并列存放 **Google Antigravity** 会话在本项目中产出的全部专题分析、架构设计、评审推导与博士路线规划 Markdown，以及完整沟通记录 [`HRG_WA_google.md`](HRG_WA_google.md)。专题文档按 `NN_主题_日期.md` 连续编号。

## 专题文档与沟通档案索引

| # | 文件 | 内容 | 首次提交 |
|---:|---|---|---|
| 01 | [全栈科研盘点·路线研判与博士创新规划](01_全栈科研盘点_路线研判与博士创新规划_20261202.md) | 双仓与学习资料全量审计（至 `36a25f6`）、L0–L4 完成度矩阵、5 项已确证发现、三大脱节风险、6 大芯片—系统协同创新（BP-EF-NSD 等）与博士三篇论文排产 | `8f78369`（迁移归位：`41789f5`） |
| 02 | [下一步实验完善总体执行计划](02_下一步实验完善执行计划_20261203.md) | 暂不写论文、聚焦四大实验主战线（A 算法/原生/RTL `E1–E4`、B 假负载/FPGA/表头 `H1–H4`、C 180 nm `mypipe2255` 电学与跨窗校准 `C1–C4`、D 数字核 180 nm PPA `D1–D2`）、硬性门禁与 8 周滚动排期 | `c5993f6` |
| 03 | [Pipeline / Pipelined-SAR ADC 路线研判、前沿创新、全管公式推导与 Virtuoso 仿真计划](03_Pipeline_ADC路线研判_前沿创新_全管公式推导与Virtuoso仿真计划_20261203.md) | 五套晶体管级 ADC 工程审计、SMIC 180 nm BSIM4/MIM2 参数实提与三项纠偏、Track I (`mypipe2255`) + Track II (`HRG-PipeSAR-14` 双残差放大器方案 A GBFC / 方案 B C-FIA+CLS) 路线定案、5 大前沿创新、全解析公式推导、8 张全管尺寸表及 G0–G6 Virtuoso 仿真计划 | `da6677f` |
| 04 | [可选全角/力平衡双模 PCB 最新版本（DualBoard R3）全面检视报告](04_双模全角力平衡PCB_R3全面检视报告_20261203.md) | 对照 `codex_md` 与 `DSH_md` 全部 28 项 PCB 要求，底层二进制解析 `HRG_WA_Altium_DualBoard_R3` 双板工程：判定不通过可投板验收，定位 6 项 P0 致命缺陷（含首次查明的 2 层 `0.41 mm` 叠层事故、C/V 电容 `"_F"` 悬空且误标 `X7R`、`HEAD_COM` 虚地互短与驱动电流灌入悖论、62 条数字线横穿表头区、21/52 去耦退化）、6 项 P1 架构失配与双路线修正方案 | 本次（证据 `5b8d20e`） |
| — | [HRG_WA_google（沟通与落地记录）](HRG_WA_google.md) | 用户在 Google Antigravity 会话中的全部提问/指令原文 + 执行动作 + 核心结论 + 产出文件 + 提交哈希 | `41789f5` |

## 并列维护的兄弟入口

- [`DSH_md/README.md`](../DSH_md/README.md) —— DSH 会话文档索引及 [`HRG_WA_DSH.md`](../DSH_md/HRG_WA_DSH.md) 提问记录
- [`codex_md/README.md`](../codex_md/README.md) —— Codex 会话文档统一入口及 [`00_用户提问记录.md`](../codex_md/00_用户提问记录.md)
- [`AGENTS.md`](../AGENTS.md) —— 本工程持续要求与统一维护规范

## 项目核心参考目录（后续工作不得遗漏）

- **活跃代码与文档主仓**：`G:\学习资料\HRG\HRG_WA`（历史独立工作区镜像：`G:\HRG_WA`）
- **全量电路、文献与硬件参考库**：`G:\学习资料`（含 `HRG_PCB_Review`、`ic-reference-library`、`techrevzwb`、`资料/{全角陀螺,半球PCB,ADI文件,电路学习,设计规范}`、`cadence使用` 等）

## 维护规则

1. **专题文档归位**：新增 Google Antigravity 调研、审计、电路/系统设计与论文规划文档一律写入本目录，按 `NN_主题_日期.md` 续编号，并在上表追加一行；研究脚本、JSON、波形与日志证据仍归入 `research/`。
2. **沟通全程留痕**：每次与用户进行新的沟通回合，均在 [`HRG_WA_google.md`](HRG_WA_google.md) 的“索引”表与“沟通条目”中追加原文、执行内容、关键结论、产出路径与 Git 提交哈希，不删改历史条目。
3. **编码与同步纪律**：严格采用 UTF-8 无 BOM（`newline="\n"`）写入并回读核验，完成后本地提交并经代理推送至 GitHub 远端仓库。
