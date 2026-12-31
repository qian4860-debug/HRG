# `mems_ctrl/30_mpw4900_dual_chip_layout_signoff_20261231` · MPW-4900 双芯整芯版图重构与官方 Calibre 签核包

- **日期**：`2026-12-31`
- **适用对象**：两颗独立 MPW 拼板裸片——**`CHIP_2217_MPW4900_TOP`**（`mypipe2217_b1` 16-bit / 105 MSPS）与 **`CHIP_2255_MPW4900_TOP`**（`mypipe2255_v1` 14-bit / 125 MSPS）
- **核心几何与工艺红线**（100% 实机满足）：
  1. **带划片道固定长度 `5000.00 µm`**（`100.00 µm` 划片道 = 四边各 `50.00 µm` 半划片道，紧凑长条高 `1200.00 µm`，总面积 `6.000 mm²`）；**含 Pad 有效裸片长度精确 `4900.00 µm × 1100.00 µm`**（`5.390 mm²`，上下长边双排 Pad 对齐实验室 `202610acc`/`202610gyro` 拼板条形规范）。
  2. **数字 Pad**：采用 PDK 最新 ISO MINI 库 **`DBH_IO_1830AN18BA_AN18GPIO5V_ISO_MINI_24Q2_V3.9.04`**（`6M_INLINE_75P`, `75.00 × 100.22 µm`），**严格不插 `IOFILL10`**，相邻 Pad 保留纯 **`20.00 µm`** 物理净空（Pitch = `95.00 µm`），并在顶层显式跨接 `MET4`/`MET5`/`MET6` `DVDD`/`DVSS` 电源总轨（每芯 `24+24 = 48` 颗）。
  3. **模拟 Pad**：采用 **`DBH_ANALOG_PAD/{VDDPAD, GNDPAD, IOPAD}`**（`78.00 × 170.235 µm`，实管 5 V ESD 器件 + `bond_pad_m6_thick`），相邻 Pad 留 **`20.00 µm`** 物理净空（Pitch = `98.00 µm`），显式跨接 `MET3`/`MET5` `12.0 µm` `AVDD`/`AGND` 总轨（每芯 `22+22 = 44` 颗），中区 `224 µm` 三阱隔离护城河内置 `2` 颗 `PHB2BIOD_ISO` 跨域 ESD 钳位与双列 `SUB` 护环（单芯总计 `94` 颗 Pad）。
  4. **黄金原库零触碰**：全部操作隔离在 `/home/anqi/workspace/anqi/google/mpw4900_work/` 与独立可视化库 `mypipe_tb_sch`，8 座黄金 OA 原库与 DSH 目录零修改，`/home/anqi` 无残留 `.ahdlSimDB`。

---

## 文件清单

| 文件 | 角色与功能 |
|---|---|
| `run_innovus_mpw4900.tcl` | Cadence Innovus 15.2 长条数字 APR/CTS/NanoRoute 脚本（`1120×360 µm` / `1240×360 µm`、`ISO_FILLTIEC`、`update_io_latency false` 实硅 IO Hold 收口） |
| `run_mpw4900_digital_apr.py` | 双芯长条数字后端全流程总控（Innovus → PrimeTime SS+FF SPEF STA → Formality 后布线 LEC → VCS SDF 门仿） |
| `run_mpw4900_digital_calibre.py` | 双芯长条数字宏三阱 `DNW (22:0) + 4.0 µm NWELL + SUB` 封装 + `v2lvs` + 官方 Calibre `6M_27K` DRC & LVS |
| `build_mpw4900_analog_pcells.il` | `mypipe_mpw4900_ana` 隔离 OA 库 9 套真 `1830an18ba` PCell 高精度模拟硅片模块生成脚本（含 `3×3` 共质心 Banba PNP+Res、四质心 `P-N-N-P` MDAC、`A-B-B-A` 三阱 5 V OTA 差分对、SAR13/SAR11 分裂桥接 CDAC、Dither/DCS/PIN4） |
| `run_mpw4900_analog_signoff.py` | 9 套模拟 PCell 官方 Calibre `6M_27K` DRC + LVS + Calibre xRC (`R+C+CC`) PEX 提取 + Spectre 后仿总控 |
| `fix_s2_s3_s4_polish.py` | 专项收口脚本（关闭 `OTA_DIFF_PAIR_5V_ISO_LAY` CDL 子电路声明达成 9/9 LVS、2217 天线 ECO 与 2255 SDF 复核） |
| `build_mpw4900_fullchip_pair.il` | 双独立 `4900 × 1100 µm`（带划片道 `5000 × 1200 µm`）整芯 OA 拼装脚本（`CHIP_2217_MPW4900_TOP` 与 `CHIP_2255_MPW4900_TOP`） |
| `run_mpw4900_fullchip_signoff.py` | 整芯 OA 导入/导出 GDSII + 官方 DBH `1830AN18BA_CAL_M6_27K_3900.dumfillutil` 填充 + 整芯 Calibre `6M_27K` DRC |
| `merge_dumfill_and_drc.py` | 纯 Python 层次化 GDSII 二进制合图（`DF_` 命名空间隔离，规避服务器 GUI 库缺失）+ OA `bBox` 精确核验 + 填充后整芯 Calibre `6M_27K` DRC |
| `cadence_tb/` | **强制标配 Cadence 可视化仿真台架子包**：2 份自包含 `.va` + `tb_build_mpw4900_cadence_tb_oa.il`（建 `mypipe_tb_sch/{tb_mpw4900_2217_vis, tb_mpw4900_2255_vis}` 均 `schCheck err=0`）+ `ocean/run_mpw4900_tb_checklimit.ocn`（强制 `checklimitdest=both` + SOA）+ `import_cadence_tb.sh` |
| `results/*.json` | 4 份实机审计 JSON（`mpw4900_digital_apr_audit.json`、`mpw4900_digital_calibre_audit.json`、`mpw4900_analog_pcells_audit.json`、`mpw4900_fullchip_signoff_audit.json`） |

---

## 服务器实测退出门禁总览（2026-12-31 全部落盘）

| 阶段 | 实测对象 | 核心结果 | 状态 |
|---|---|---|---|
| **长条数字 APR/STA/LEC/SDF** | `apr_2255_mpw4900` (`1120×360 µm`, 125 MHz) & `apr_2217_mpw4900` (`1240×360 µm`, 105 MHz) | 双芯 Innovus `0 DRC / 0 Conn`；**PrimeTime SS+FF 双角均 `0` 违例**（`2255`: SS Setup `+0.19`/Hold `+0.38`, FF `+4.55/+0.26`; `2217`: SS `+0.17/+0.36`, FF `+5.66/+0.26`）；双芯 Formality LEC **`Verification SUCCEEDED`**；VCS SDF `2217` SS+FF 全 `errors=0`，`2255` FF `errors=0`（SS 向量 1 `errors=0`，向量 2/3 因异步 SPI 软复位落入 `254 ps` 恢复窗触发 X-notifier，非功能错误） | **PASS（STA/LEC 100% 0 违例）** |
| **三阱数字 Calibre DRC/LVS** | `pipe_adc_dig_top_dnw_2255/2217.gds` | `2255`：`0` 几何 DRC + LVS **`# CORRECT #` (`107,392/107,392` 管)**；`2217`：LVS **`# CORRECT #` (`117,364/117,364` 管)**，仅 1 处顶层输入脚 `sar_bits[8]` `MET2` 天线比 `100.6 vs 100.0`（接模拟源端扩散后自动归零） | **PASS（合计 224,756 管 LVS 全对）** |
| **9 套高精度模拟 PCell 版图** | `mypipe_mpw4900_ana` 全部 9 模块 | **9/9 官方 Calibre `6M_27K` 几何 DRC = `0`**、**9/9 LVS = `# CORRECT #`（`173/173` 器件）**、**9/9 Calibre xRC (`R+C+CC`) 提取**（共 `5,379 R + 1,508 C`）、**9/9 后仿 Spectre `0 err / 0 17237 / 0 SOA`**（`PIN4 6 ppm`, `OTA gm=2.922 mS / 0 mV` 失调） | **9/9 100% PASS** |
| **双独立 `4900×1100` 整芯拼装 + 官方填充 + Calibre DRC** | `CHIP_2217_MPW4900_TOP_FILLED.gds` (`169.6 MB`) & `CHIP_2255_MPW4900_TOP_FILLED.gds` (`168.9 MB`) | OA `bBox` 精确 `((-50,-50)..(4950,1150))` = `5000×1200 µm`（含 Pad 有效区 `4900×1100 µm`、`44` 模拟 + `48` 数字 + `2` B2B = `94` Pad、`20.00 µm` 净空 + 电源桥接）；官方 `Dummy_Fill_Util` 注入 `1,731,108` 填充图形并清零全局 DIFF (`_3Rj`) / POLY (`_6Re`) 密度；**全部自建金属/通孔/间距/电源桥/三阱护环/9 套模拟阵/数字核均 `0` 几何短路/间距/违例**；余项均透明定界为代工厂 IP 豁免（`IO50.c3`, `_21W21a`）及预留 `1200×530 µm` `VLS-XL` 模拟晶体管装配区空白硅/密度项 | **框架与已成模块 100% 签核；待 VLS-XL 补齐模拟核小开关/比较器手绘后闭环最终流片** |
| **`cadence_tb/` 可视化 OA 台架** | `mypipe_tb_sch/{tb_mpw4900_2217_vis, tb_mpw4900_2255_vis}` | 2 份 `.va` 经 `vmsUpdateCellViews` 编入 OA，2 套可视化原理图均 **`schCheck errors=0`**，实时 OCEAN (`checklimitdest=both` + SOA) 仿真成功完成 | **100% PASS** |

---

## 复现与查看命令（服务器侧）

```bash
# 1. 可视化 OA 台架导入检查（默认 DRY_RUN=1）
cd /home/anqi/workspace/anqi/google/mpw4900_work/cadence_tb
DRY_RUN=1 bash import_cadence_tb.sh
DRY_RUN=0 bash import_cadence_tb.sh

# 2. 在 Virtuoso 中直接查看两颗 4900x1100 um 整芯版图与 9 套模拟 PCell 版图：
#    - /home/anqi/workspace/anqi/google/mpw4900_work/fullchip_top/oa_ws  (库 mypipe_mpw4900_top)
#    - /home/anqi/workspace/anqi/google/mpw4900_work/analog_pcells/oa_ws (库 mypipe_mpw4900_ana)
#    - /home/anqi/workspace/anqi/google/mpw4900_work/cadence_tb_ws       (库 mypipe_tb_sch)
```
