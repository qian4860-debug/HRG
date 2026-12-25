# `cadence_tb/` · Step-22 Cadence Virtuoso 可视化仿真原理图与 Verilog-A 台架包

> **强制交付标准（对标 `techrevzwb/pipeline/Pipelined_ADC/Testbench_*`）**：
> 一键在服务器端创建独立、可写、绝不触碰黄金原库的 Cadence OA 测试库 **`mypipe_tb_sch`**（自动写入 `cds.lib`），把全部 6 颗 Verilog-A 行为/采集模块、5 颗子电路/失配/探针符号、3 颗可 `Shift+E` 下钻的层次化 RLC 原理图，以及 **11 套完整带真实走线（`schCreateWire` + `schCreateWireLabel` + 注释）的 Virtuoso OA `schematic` 测试电路台架** 导入 Cadence，并在 Virtuoso Schematic Editor / ADE L / OCEAN 中直观检查每一条连线、偏置值与仿真配置。

---

## 1. 导入后 `mypipe_tb_sch` 库完整清单（6 VA + 5 Sym + 3 Hier + 11 Visual TBs）

### A. 6 颗自包含 Verilog-A 单元（`veriloga` + 网格对齐 `symbol` + Spectre CDF）
- `va_clk_stim_v4`、`va_sar11_backend_v3`、`va_xtor_bus_capture_v2`、`va_adc_capture_v3`、`va_cmfb_ideal_v4`、`va_hrg_piezo_afe_src_v3`

### B. 5 颗 Spectre 停止视图符号 + CDF（可选 `IMPORT_SPICEIN=1` 导入晶体管原理图至 `mypipe_step22_xtor_sch`）
- **`SAR11_FULL_180_V9`**（Step-22 专用零 SOA 输出寄存器 `SL7_DFF_OUT` `C_mfb=25 fF` + 3× `SL7_DLY` + `7.2 pF` `C_ref_loc` + `C_brg=4.730u`）
- `BANBA_SUB1V_REF_180_V9`、`CLK_GEN_NONOV_180_V4`
- **`PELGROM_VOS_UNIT`**（Step-22 升级为真实 subckt 失配单元符号 `P/N, sigma`，与 `tb_t22_4_pelgrom_mc200.scs` 100% 同步！）
- `ctb_node_tap`（显式可视化内部 SC-CMFB 节点探针）

### C. 3 颗可按 `Shift+E` 下钻查看全部 RLC 的层次化原理图
- `PKG_RAIL_180`（QFN-32 键合线 `L/R/C`）、`LTC2255_FIG9_REF_BYP`（手册 Fig.9 5 支路 20 颗 RLC）、`BYPASS_R18_2_180`（片上 `1.32 nF @ 1.25 Ω` 阻尼退耦）

### D. 11 套完整可视化 Virtuoso OA 原理图测试台架（7× `2255` + 4× `2217`）
| 轨道 | Virtuoso OA 台架名 | Step-22 关键改动可视化对照 | 一键 OCEAN 仿真脚本 |
|---|---|---|---|
| `2255` | `tb_2255_t22_1d_s3_1_ideal_top` | 理想轨顶层 FFT：`SAR11_FULL_180_V9` + `M_WPD=0.255u` + `ENCODE 5×MIM` + `DAC1 32×5p0v` | `ocean/ocn_run_2255_t22_1d.ocn` |
| `2255` | `tb_2255_t22_1b_s3_2_qfn32_top` | QFN-32 PDN + `BYPASS_R18_2_180` + `SAR11_FULL_180_V9` | `ocean/ocn_run_2255_t22_1b.ocn` |
| `2255` | `tb_2255_t22_1c_s2_1b_nyq_top` | 近奈奎斯特 `4.8025 MHz`：**永久保留 `va_clk_stim_v4 tr=80p`**（`S21-B3b`）+ `_aux2.csv` | `ocean/ocn_run_2255_t22_1c.ocn` |
| `2255` | `tb_2255_t22_4_pelgrom_mc200` | `F7` 闭环：使用真实 `PELGROM_VOS_UNIT`（`X_MIS_SHA 0.70m`、`X_MIS_A1 0.50m`）+ `BANBA_V9` Process | `ocean/ocn_run_2255_t22_4_mc.ocn` |
| `2255` | `tb_2255_s1_3a_amp1_ol_ac` | `AMPLIFIER1` 开环 AC/DC（`IREF=32u`，5 角 PVT `102.35–104.59 dB / 59–61.6°`） | `ocean/ocn_run_2255_s1_3a_ac.ocn` |
| `2255` | **`tb_2255_s1_1_banba_v9`** *(新增)* | `BANBA_V9` + Fig.9 旁路 + `X_REF_LD` 200 µA 负载支路（可视化 `S22-1` 休眠门控消零 `-2.267 V` SOA） | `ocean/ocn_run_2255_s1_1_banba.ocn` |
| `2255` | **`tb_2255_s1_4_sar11_v9`** *(新增)* | 独立全晶体管 `SAR11_FULL_180_V9` 33 步斜坡台架（可视化 `S22-3` `SL7_DFF_OUT` 实测 `0 SOA`） | `ocean/ocn_run_2255_s1_4_sar11.ocn` |
| `2217` | `tb_2217_k22_1a_bg_reg_3p3v` | `BANDGAP` 4 档修整 + 高阻 `REGULATOR`（`100 MΩ`） | `ocean/ocn_run_2217_k22_1a.ocn` |
| `2217` | `tb_2217_k22_1b_sh_bias_3p3v` | `SH_BIAS` + `SH_CMFB` 3.3 V 偏置验证 | `ocean/ocn_run_2217_k22_1b.ocn` |
| `2217` | **`tb_2217_k22_1d_core_opamps_mirror`** | `AMP18/13/12/16` **实测 0-SOA 镜像偏置**（`17u/190u`, `100u/20u`, `25u/80u`, `45u/VBNI2=0.62V/30u`）+ `100 MΩ` 高阻 | `ocean/ocn_run_2217_k22_1d.ocn` |
| `2217` | **`tb_2217_k22_2b_amp4_amp5_hiz`** | `AMP4` `1.5m/0.95/1.65/1.0pF` + `AMP5` `0.80/0.55/1.10/1.00` + **`L=1G/C=100` 直流闭环交流开环伺服**（实测 `78.9 dB / 0 SOA`） | `ocean/ocn_run_2217_k22_2b.ocn` |

---

## 2. 一键导入与 Virtuoso 查看

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step22_signoff
DRY_RUN=1 BATCH=TB_IMPORT bash run_step22_turnkey.sh
DRY_RUN=0 BATCH=TB_IMPORT bash run_step22_turnkey.sh
# 可选：同时 spiceIn 导入 SAR11_V9 / BANBA_V9 / CLK_GEN_V4 晶体管原理图至 mypipe_step22_xtor_sch
DRY_RUN=0 BATCH=TB_IMPORT IMPORT_SPICEIN=1 bash run_step22_turnkey.sh
```
然后在 Virtuoso CIW 中加载任意 `ocean/ocn_run_*.ocn` 即可直接从 OA 原理图仿真并强制开启 `checklimitdest="both"` + DBH SOA 模型。
