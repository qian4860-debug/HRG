# `mems_ctrl/23/cadence_tb` · Step-23 双芯纯 OA 可视化 Virtuoso 仿真台架子包（`mypipe_tb_sch`）

> 遵循 `AGENTS.md`（2026-12-25 起强制生效）Cadence 可视化仿真台架交付规范：本目录提供完整自包含的 Verilog-A 零负载观测器、OA 原理图/符号/CDF 一键生成 SKILL、晶体管 `spiceIn` 映射文件与实时 IC618 OCEAN 冒烟脚本。导入 `mypipe_tb_sch` 后，可在 Virtuoso Schematic Editor 中直观查看 `mypipe2255_v1/Top_Signoff` 与 `mypipe2217_b1/Top_Signoff` 的全部供电、激励、退耦与总线连接细节，并在 ADE L / OCEAN 中一键复现。

## 已在服务器 `anqi@192.168.1.3` 实测验收的内容

- **独立库路径**：`/home/anqi/workspace/anqi/google/mypipe_tb_sch`（已登记入 `/mnt/data/anqi/aq_pipeline/mypipe/cds.lib`，零触碰任何黄金原库）。
- **零负载 Verilog-A 观测器（2 单元，`veriloga` + `symbol` + `spectre` stop-view + CDF）**：
  - `va_xtor_bus_capture_v2`（24 端口）：观测 `mypipe2255_v1/Top_Signoff` 14-bit（`D13..D10 + B11..B0 + DONE`），纯电压采读、零电流注入。
  - `va_2217_bus_capture_v2`（37 端口）：观测 `mypipe2217_b1/Top_Signoff` 16-bit（`T1..T15 + B13..B0 + DONE`），`CLK_SAR` 下降沿锁存 Stage-1 残差与温度计码、`PRE_RST` 上升沿读取 SAR13 结果，零电流注入。
- **可视化 Virtuoso OA 原理图台架（6/6 `schCheck err = 0`，实线 `schCreateWire` + `schCreateWireLabel` + `schCreateNoteLabel`）**：
  1. `tb_2255_oa_clean_core`：`mypipe2255_v1/Top_Signoff` 1.2325 MHz / 10.88 Msps 核心动态台架；
  2. `tb_2255_oa_clean_qfn32`：4 并联键合线 QFN-32 RLC PDN 台架；
  3. `tb_2255_oa_clean_imd3`：双音 `1.2325 + 1.3175 MHz` IMD3 台架；
  4. `tb_2217_oa_clean_5m_16b`：`mypipe2217_b1/Top_Signoff` 16-bit 5.078 MHz / 25 Msps + `LTC2217.pdf` Page-17 `2.2 µF` 差分 / `1.0 µF`（`20 mΩ` ESR）MLCC 退耦台架；
  5. `tb_2217_oa_clean_imd3_16b`：双音 `5.078 + 5.859 MHz`（`-7 dBFS`）IMD3 台架；
  6. `tb_2217_oa_clean_shdn_ref`：双域基准与关断验证台架。
- **实时 IC618 OCEAN `+aps +mt=6` 端到端冒烟验收（强制 `checklimitdest=both`）**：
  - `smoke_tb_2255_oa_clean_core.ocn`：**`0 errors / 0 SPECTRE-17237 / 0 SOA`**；
  - `smoke_tb_2217_oa_clean_5m_16b.ocn`：**`0 errors / 0 SPECTRE-17237 / 0 SOA`**。

## 一键导入与运行

```bash
# 1) 干跑检查（默认 DRY_RUN=1）
bash import_cadence_tb_step23.sh

# 2) 实机导入 mypipe_tb_sch 并跑通双芯 OCEAN 冒烟
DRY_RUN=0 bash import_cadence_tb_step23.sh
```
