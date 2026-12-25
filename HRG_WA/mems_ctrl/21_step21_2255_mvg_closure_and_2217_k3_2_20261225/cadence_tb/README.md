# `cadence_tb/` · Cadence Virtuoso 可视化仿真原理图与 Verilog-A 台架包（Step-21 起标配）

> **定位（对标 `techrevzwb/pipeline/Pipelined_ADC/Testbench_*` 与 `max640/MAX640_hhnec_tb`）**：
> 一键在服务器端创建独立、可写、绝不污染黄金原库的 Cadence OA 仿真库 **`mypipe_tb_sch`**（自动登记至 `cds.lib`），把全部 Verilog-A 行为/采集模块、层次化封装/参考旁路电路，以及 9 套核心测试电路台架直接以 **真实可打开、带完整可见连线（`schCreateWire` + `schCreateWireLabel` + 参数注释）的 Virtuoso OA `schematic` / `symbol` / `veriloga` 视图** 导入 Cadence，并在 Virtuoso Schematic Editor / ADE L / CIW 中直观查看与仿真，彻底消除脚本理解偏差。

---

## 1. 导入后在 Virtuoso Library Manager 中看到的完整内容（`mypipe_tb_sch`）

### A. 6 颗真实可查看/可编辑 Verilog-A 单元（`veriloga` + 网格对齐 `symbol` + Spectre CDF）
| 单元名 | 作用 |
|---|---|
| `va_clk_stim_v4` | 非重叠/非对称零擦除 6 相时钟 + 差动正弦/斜坡/双音激励源 |
| `va_sar11_backend_v3` | 行为级 11-bit SAR 后端 + CSV 波形/组合码记录器 |
| `va_xtor_bus_capture_v2` | 零负载双边沿时间对齐全晶体管 16-bit 总线观测器 |
| `va_adc_capture_v3` | S/H 与 Stage-1 边沿配对观测器（含 `R3-B2` 独立 `_aux2.csv` 拆分） |
| `va_cmfb_ideal_v4` | 零自激一阶阻尼连续时间理想 CMFB（用于开环运放 AC/MC 台架） |
| `va_hrg_piezo_afe_src_v3` | 全角压电陀螺 6.8 kHz 驱动/泻放/检测 TDM 激励源 |

### B. 3 颗可按 `Shift+E` 下钻查看全部 RLC 元件的层次化原理图模块（`schematic` + `symbol`）
| 单元名 | 下钻后看到的真实电路 |
|---|---|
| `PKG_RAIL_180` | LTC2255 QFN-32 引脚键合线 RLC 模型（`L_BOND`, `R_BOND`, `C_PAD`，采用标准 `pPar(...)` 参数透传） |
| `LTC2255_FIG9_REF_BYP` | `LTC2255.pdf` Figure 9 全部 5 条 0402 MLCC 去耦支路（`0.1u/2.2u/1.0u/1.0u/2.2u` + `ESL/ESR/50Ω` 阻尼，共 20 颗 RLC 元件） |
| `BYPASS_R18_2_180` | QFN-32 片上 `1.32 nF @ 1.25 Ω` 阻尼 MIM 退耦网络 |

### C. 4 颗子电路/内部探针符号（`symbol` + `spectre` 停止视图 + 可选 `spiceIn` 晶体管原理图）
- `SAR11_FULL_180_V8`（3 级 `SL7_DLY_0P30N` + `7.2 pF` 片上基准 MIM + `C_brg=4.730u`）、`BANBA_SUB1V_REF_180_V9`、`CLK_GEN_NONOV_180_V4`、`ctb_node_tap`（用于显式标注冻结时钟 AC/MC 时连至内部 SC-CMFB 栅极的探针，杜绝“看不见连哪”的困惑）。
- 需要下钻查看 `SAR11_FULL_180_V8` / `BANBA_V9` / `CLK_GEN_V4` 内部每一颗晶体管原理图时，执行导入时加上 **`IMPORT_SPICEIN=1`**，自动调用 Cadence 官方 `spiceIn` + `subckts/spicein_dbh1830.devmap` 导入至独立库 `mypipe_step21_xtor_sch`。

### D. 9 套直接可在 Virtuoso Schematic Editor 打开查看连接细节的完整测试台架（`schematic`）
| 轨道 | Virtuoso OA 台架单元名 | 对应 Step-21 验证项 | 一键 OCEAN 仿真脚本 |
|---|---|---|---|
| `2255` | `tb_2255_t21_1d_s3_1_ideal_top` | 理想轨全晶体管顶层 FFT（`SAR11_V8` + `ENCODE` 5 MIM + `DAC1 5p0v`） | `ocean/ocn_run_2255_t21_1d.ocn` |
| `2255` | `tb_2255_t21_1b_s3_2_qfn32_top` | QFN-32 封装键合线 PDN + 阻尼 `BYPASS` 全晶体管顶层 FFT | `ocean/ocn_run_2255_t21_1b.ocn` |
| `2255` | `tb_2255_t21_1c_s2_1b_nyq_top` | 近奈奎斯特 `4.8025 MHz` 混合 14-bit（`va_clk_stim_v4` + `va_sar11_backend_v3` + `va_adc_capture_v3`） | `ocean/ocn_run_2255_t21_1c.ocn` |
| `2255` | `tb_2255_t21_4_pelgrom_mc200` | `F7` Pelgrom 本地失配（`SHA` + `AMPLIFIER1`）+ `BANBA_V9` 工艺角 MC200 | `ocean/ocn_run_2255_t21_4_mc.ocn` |
| `2255` | `tb_2255_s1_3a_amp1_ol_ac` | `AMPLIFIER1` 经典 `Testbench_OTA` 开环 AC/STB 复核（`IREF=32u`） | `ocean/ocn_run_2255_s1_3a_ac.ocn` |
| `2217` | `tb_2217_k21_1a_bg_reg_3p3v` | `BANDGAP` 4 档修整并行对比 + 修复 `REGULATOR`（`100 MΩ` 高阻探针，去 1k 短路） | `ocean/ocn_run_2217_k21_1a.ocn` |
| `2217` | `tb_2217_k21_1b_sh_bias_3p3v` | `SH_BIAS` + `SH_CMFB` 3.3 V 偏置复核（`I_IB1=100u`, `I_IB2=25u`） | `ocean/ocn_run_2217_k21_1b.ocn` |
| `2217` | `tb_2217_k21_1d_core_opamps_hiz` | `AMP18/13/12/16` 4 行并行 `100 MΩ` 高阻 CM 采样开环 AC（解钳真实 `A0` 与 MDAC `PM`） | `ocean/ocn_run_2217_k21_1d.ocn` |
| `2217` | `tb_2217_k21_2b_amp4_amp5_hiz` | `AMP4` + `AMP5` 1.8 V 前端高阻 AC（100% 外部引脚，零内部探针） | `ocean/ocn_run_2217_k21_2b.ocn` |

---

## 2. 服务器端一键导入与 Virtuoso 查看步骤

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step21_signoff

# 1. 干跑检查（零 OA 写入）
DRY_RUN=1 BATCH=TB_IMPORT bash run_step21_turnkey.sh

# 2. 一键导入 6 VA + 4 SubcktSym + 3 HierSch + 9 Visual TB Schematics 到 mypipe_tb_sch
DRY_RUN=0 BATCH=TB_IMPORT bash run_step21_turnkey.sh

# （可选）同时用 Cadence spiceIn 导入 SAR11_V8 / BANBA_V9 / CLK_GEN_V4 晶体管级原理图至 mypipe_step21_xtor_sch
DRY_RUN=0 BATCH=TB_IMPORT IMPORT_SPICEIN=1 bash run_step21_turnkey.sh
```

### 在 Virtuoso GUI 中直观检查与仿真
1. 在 `/mnt/data/anqi/aq_pipeline/mypipe` 启动 `virtuoso &`。
2. 打开 **Library Manager → `mypipe_tb_sch`**，双击任意 `tb_2255_*` 或 `tb_2217_*` 的 `schematic` 视图，按 `f` 键全屏适配：
   - 左侧查看供电/偏置/时钟/输入激励；
   - 中间查看真实 DUT 实例（按 `Shift+E` 可直接下钻进入 `mypipe2255_v1`/`mypipe2217_b1` 晶体管原理图，或下钻 `X_PKG_*` / `X_FIG9` / `X_BYP`）；
   - 右侧查看负载、高阻 CMFB 与 Verilog-A 采集块（选中 `va_*` 按 `Shift+E` 可直接查看 Verilog-A 源码）。
3. 在 Virtuoso CIW 窗口一键运行对应 OCEAN 脚本（自动带 DBH 模型 + `1830AN18BA_Rev3p10p0_SOA.scs` + `checklimitdest="both"`）：
   ```lisp
   load("/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step21_signoff/cadence_tb/ocean/ocn_run_2217_k21_1d.ocn")
   ```
   或在 CLI 下运行：`ocean -nograph < cadence_tb/ocean/ocn_run_2217_k21_1d.ocn`。
