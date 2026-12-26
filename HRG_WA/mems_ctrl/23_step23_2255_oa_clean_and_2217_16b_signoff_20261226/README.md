# `mems_ctrl/23_step23_2255_oa_clean_and_2217_16b_signoff_20261226`

## Step-23 · 双芯 100% 纯 Cadence OA 原理图签核包（`mypipe2255_v1` 21/21 全 0-SOA 封口 + `mypipe2217_b1` 16-bit 全实管 44 单元纯 OA 首通 + `mypipe_tb_sch` 可视化 OA 台架）

> **关联评审与实测终审报告**：[`google_md/53_aq_pipeline_Step23双芯纯OA签核实测_2255全21套零SOA与2217真管16bit首次达标及可视化OA台架_20261226.md`](../../google_md/53_aq_pipeline_Step23双芯纯OA签核实测_2255全21套零SOA与2217真管16bit首次达标及可视化OA台架_20261226.md)
> **机读实测证据**：[`research/mems_md_audit_20261226_r23/step23_master_live_audit.json`](../../research/mems_md_audit_20261226_r23/step23_master_live_audit.json)

### 1. 本步核心成果与退出门禁（已在 `anqi@192.168.1.3` 实测验收）

| 芯片 / 目标 | OA 写回与零补丁状态 | 实测关键指标（对标 `LTC2255.pdf` / `LTC2217.pdf`） | 门禁判定 |
|---|---|---|---|
| **`mypipe2255_v1/Top_Signoff`**（14-bit 1.8 V 移植） | 100% 纯 OA（`CLK_BUF1` `C_CK1_DMP`/`C_M238D_DMP` 实线接线 + `ENC1_2ND` `C_DMP_476..479` 实线接线，0 文本补丁，`sha256=9c3f97aa...`） | **21/21 台架 `0 err / 0 SPECTRE-17237 / 0 SOA`**；Core `70.82 dB (11.47 b) / SFDR 79.50 dBc / Peak \|INL\| 3.61 LSB`；QFN-32 `70.94 dB (11.49 b) / SFDR 81.00 dBc`；3 种子真热噪均值 **`SNR 69.76 dB / SINAD 69.51 dB (11.25 b)`**；IMD3 `89.82 dBc`；5/5 PVT 全 0 SOA；MC200 Pelgrom (`0.69/0.50/2.68 mV`)；CMRR `>120 dB`；PSRR `70.02 dB`；OD `1 clk`；FPBW `-0.10 dB @ 503 MHz` | **`PASS_OA_CLEAN_SIGNOFF_SCH`**（可进物理版图与 PEX `Level S6`） |
| **`mypipe2217_b1/Top_Signoff`**（16-bit 3.3 V + 1.8 V 双域 SHA-less 架构） | 100% 纯 OA（44 单元全部 `schCheck err = 0`、578 器件导出 `Errors: 0 / Warnings: 0`、0 文本补丁，`sha256=1a34fbf4...`） | **19/19 台架 `0 err / 0 SPECTRE-17237`（16/19 `0 SOA`）**；5 MHz `SINAD 82.47 dBFS / SFDR 88.67 dBc`（v1 `±0.70 V` 达 `84.37 dBFS / 90.91 dBc / INL 4.55 LSB`、Stage-1 独立 `94.86 dB / 102.46 dBc`）；15 MHz **`86.30 dBFS (13.88 b) / SFDR 94.57 dBc`**；3 种子真热噪均值 **`SNR 83.17 dBFS`（超手册 81.2 typ `+1.97 dB`）**；IMD3 **`94.37 dBc`**；CMRR `86.21 dB`；FPBW `-1.49 dB @ 401.2 MHz`；OD `1 clk`；`VCM_3V 1.571 V / TC 3.09 ppm/°C / Rout 0.279 Ω`；整芯功耗 **`101.84 mW`**（手册 `1190 mW` 1/11.7）；MC200 Pelgrom+Process 全过；诚实单列 3 项角/直流微抛光项（`ss` 慢角速度与 `36` 条边界 SOA、`ff/sf` `+0.1..+2.2 mV` 边缘过冲、`shdn` SR 锁存器直流亚稳态） | **`PASS_OA_CLEAN_CORE_16B_SIGNOFF_SCH`**（核心 16-bit 纯 OA 首次全面达标，3 项角微抛光后进 `Level K6`） |
| **可视化 Cadence OA 仿真台架（`mypipe_tb_sch`）** | 6 套可视化 OA 原理图 + 2 套被动 Verilog-A 观测器，已注册至 `cds.lib` | **6/6 `schCheck err = 0`**，IC618 OCEAN `+aps +mt=6` 端到端实测 `tb_2255_oa_clean_core` 与 `tb_2217_oa_clean_5m_16b` 均 **`0 err / 0 SPECTRE-17237 / 0 SOA`** | **PASS** |

### 2. 文件清单（25 文件全自包含，纯 UTF-8 无 BOM + 纯 LF）

- **16-bit `mypipe2217_b1` 实管核心电路源（6 份，100% DBH `1830an18ba` 器件）**：
  - `ckt_ota_sc_gbfc_3v3.scs`（`104.68 dB / 354.8 MHz / PM 80.9°` 对称折叠镜像增益自举 OTA + `M_rb_en` 关断开关）
  - `ckt_banba_ref_2217_dual.scs`（`3.09 ppm/°C` 双域 Banba 基准 + 高摆幅 NMOS 输入 `REF_BUF_3V3_LOWZ_NMOS` + 跟踪 `LVDD18` 钳位 `REF_BUF_1V8_LOWZ`）
  - `ckt_sh_amp_2217_16b.scs`（3.3 V 5p0v 时钟非重叠与基础开关/门单元）
  - `ckt_stage1_mdac_4p5b_2217.scs`（SHA-less 4.5-bit Stage-1 MDAC、共享栅自举驱动 `BOOT_GATE_DRV_3V3`、`TG5_ULTRA`、`COMP_BP_3V3`、互斥 `MDAC_SLICE_3V3`）
  - `ckt_sar13_red_180_2217.scs`（1.8 V 14 周期冗余异步 SAR13：`1.20 pF` 分裂桥接 MIM CDAC、`80 µm` `5p0v` 零漏电自举开关、`DT_COMP m=3`、`5p0v` 零记忆 `PRE_RST`、全静态 `SL7_LATCH_NAND`）
  - `ckt_pipe2217_top_16b.scs`（双域顶层 `PIPE2217_TOP_16B_SHALESS`、`LS_3V3_TO_1V8` 5p0v 零 SOA 电平移位与 `CLK_SAR_TRACK_3V3`）
- **纯 OA 构建、导出与一键验真脚本（7 份）**：`fix_2255_oa_wired.il`、`build_2217_oa_sch.py`、`export_2255_oa.ocn`、`export_2217_oa.ocn`、`run_step23_oa_signoff.sh`、`audit_step23_dual_oa.py`、`verify_step23_local.py`
- **标配 Cadence 可视化仿真台架子包（`cadence_tb/`，11 份）**：详见 [`cadence_tb/README.md`](cadence_tb/README.md)

### 3. 复现命令（安全默认 `DRY_RUN=1 APPLY_OA=0`）

```bash
# 本地或服务器预检（9/9 PASS）
BATCH=0 bash run_step23_oa_signoff.sh

# 仅在需要重放 OA 写回时显式解锁（不触碰黄金原库）
DRY_RUN=0 APPLY_OA=1 BATCH=OA_2255 bash run_step23_oa_signoff.sh
DRY_RUN=0 APPLY_OA=1 BATCH=OA_2217 bash run_step23_oa_signoff.sh

# 导入可视化台架并运行实时 OCEAN 冒烟
DRY_RUN=0 BATCH=TB_IMPORT bash run_step23_oa_signoff.sh

# 复核机读签核总账
BATCH=AUDIT bash run_step23_oa_signoff.sh
```
