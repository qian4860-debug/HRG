# Step-24 `cadence_tb/` · Cadence Virtuoso 可视化 OA 仿真台架子包（`mypipe_tb_sch`）

> 本子包严格遵循 `AGENTS.md`（2026-12-25 起生效）强制交付规范，对标 `techrevzwb` 中可直接在 Virtuoso Schematic Editor 中打开审视并一键仿真的工程结构，所有可视化台架登记于独立 OA 库 `mypipe_tb_sch`（`/home/anqi/workspace/anqi/google/mypipe_tb_sch`，已登记 `/mnt/data/anqi/aq_pipeline/mypipe/cds.lib`），**零触碰任何黄金原库**。

## 1. 可视化 OA 原理图台架清单（7/7 套 `schCheck = (0 errors, 0 warnings)`）

| 原理图单元（`mypipe_tb_sch`） | 被测纯 OA DUT | 激励与外围电路 | 实测 IC618 OCEAN `+aps` 冒烟 |
|---|---|---|---|
| `tb_2255_oa_clean_core` | `mypipe2255_v1/Top_Signoff` | `1.23 MHz` `-1 dBFS`、`10.88 MSPS`、全晶体管 Banba + 偏置 + 被动 VA 观测器 | **0 err / 0 17237 / 0 SOA** |
| `tb_2255_oa_clean_qfn32` | `mypipe2255_v1/Top_Signoff` | QFN-32 4 键合线寄生 PDN（`L=0.125 nH / R=25 mΩ / C=10 nF`） | 沿用 Step-23 已验 |
| `tb_2255_oa_clean_imd3` | `mypipe2255_v1/Top_Signoff` | 双音 `1.2325 + 1.3175 MHz` | 沿用 Step-23 已验 |
| `tb_2217_oa_clean_5m_16b` | `mypipe2217_b1/Top_Signoff`（Step-24 `P3-GOLD` 46 单元） | `5.078125 MHz` `-1 dBFS`、`25 MSPS`、`LTC2217.pdf` Page-17 `2.2 µF / 1.0 µF / 20 mΩ` 退耦 + 零负载被动 VA 观测器 | **0 err / 0 17237 / 0 SOA**（实测） |
| **`tb_2217_oa_clean_70m_16b`**（Step-24 新增） | `mypipe2217_b1/Top_Signoff` | **`70.703125 MHz` 欠采样** `-1 dBFS`、`25 MSPS`、`LTC2217.pdf` Page-17 退耦 + 被动 VA 观测器 | **0 err / 0 17237 / 0 SOA**（实测，`0` 削波） |
| `tb_2217_oa_clean_imd3_16b` | `mypipe2217_b1/Top_Signoff` | 双音 `5.078125 + 5.859375 MHz`（`-7 dBFS` 各音） | 实测 `95.18 dBc / 0 SOA` |
| `tb_2217_oa_clean_shdn_ref` | `mypipe2217_b1/Top_Signoff` | `ENB = 3.3 V, CLK_IN = 3.3 V` 关断与双域基准 TC/Rout | **0 err / 0 17237 / 0 SOA**（实测 `I33 = 15.20 nA, P_shdn = 86 nW`） |

## 2. 子包文件清单

- `tb_build_step24_visual_oa.il`：一键在 `mypipe_tb_sch` 中重建/更新全部 4 套 `2217` 可视化 OA 原理图（含新增 `tb_2217_oa_clean_70m_16b`），全部使用 `schCreateWire` + `schCreateWireLabel` + `schCreateNoteLabel`，零错误零告警。
- `import_cadence_tb_step24.sh`：一键导入并执行 3 项 IC618 OCEAN `+aps +mt=6` 实时冒烟（默认 `DRY_RUN=1`，强制 `checklimitdest=both` + PDK SOA 模型）。
- `veriloga/va_2217_bus_capture_v2.va`、`veriloga/va_xtor_bus_capture_v2.va`：100% 零负载纯被动总线观测器 Verilog-A 源码（不驱动任何电路节点，不替代任何晶体管模块）。
- `reg_va_oa.il`、`fix_va_cdf.il`、`va_defs_step24.scs`、`spicein_dbh1830.devmap`：OA Verilog-A 注册、CDF 修复与 `spiceIn` 映射表。
- `ocean/smoke_tb_2217_oa_5m_s24.ocn`、`smoke_tb_2217_oa_70m_s24.ocn`、`smoke_tb_2217_oa_shdn_s24.ocn`、`smoke_tb_2255_oa_core.ocn`：实机验证通过的 IC618 OCEAN 脚本。

## 3. 一键复现命令

```bash
# 先只读自检
bash import_cadence_tb_step24.sh

# 实机导入并跑 3 项 live IC618 OCEAN 冒烟（均须 0 err / 0 SPECTRE-17237 / 0 SOA）
DRY_RUN=0 bash import_cadence_tb_step24.sh
```
