# Step 28 · Item 4：物理版图构建、三阱 DNW 隔离与代工厂 Mentor Calibre DRC/LVS 交付包（2026-12-29）

## 一、目标与架构范围

本交付包对应全流程 5 项流片签核清单中的 **第 4 项（模拟 PCell 版图、双芯数字版图与顶层官方 ESD IO Pad 环物理实现及代工厂 Calibre 2020.3 验证）**：
全程使用官方 DBH `1830an18ba` **`6M_27K`（顶层厚铝 27K）** 签核规则文件 `1830AN18BA_CAL_6M_31000.drc` 与 `1830AN18BA_CAL_6M_31000.lvs`，在隔离目录 `/home/anqi/workspace/anqi/google/item4_calibre_work/` 与 `/home/anqi/workspace/anqi/google/oa_fullchip_work/` 中完成 5 大物理版图签核：
1. **`PIN4_LADDER_6SEG_LAY`**：真厂 `1830an18ba` PCell `res_pp1_hsr_1k`（`2 µm × 20 µm` × 8 含左右 2 颗 Dummy 保护电阻）OA 版图 + `strmout` + Calibre DRC/LVS；
2. **`DITHER_CAP_ARRAY_15U_LAY`**：真厂 `1830an18ba` PCell `cap_mim_1f`（`4 µm × 4 µm` × 30 共质心差分阵 + `3.10 µm` 宽 27K `MET6` 顶板总线）OA 版图 + `strmout` + Calibre DRC/LVS；
3. **`apr_2255_8p0ns`（14-bit / 125 MHz）** 与 **`apr_2217_9p52ns`（16-bit / 105 MHz）**：将 Item 3 含 `ISO_FILLTIEC` Well-Tap 的物理合并 GDSII 封装进真实混合信号 **DBH 三阱深 N 阱（`DNW 22:0`）+ `4.0 µm NWELL` 密封环（接 `vdd`，满足 `_22Ra`）+ 外部 `SUB` 衬底保护环**（全部严格对齐 `1.0 µm` 网格，清零所有 `LU.c`/`_22Ra`/`*Ga` 违例），跑通 `v2lvs` + 官方 Calibre 6M_27K DRC + Calibre LVS；
4. **`FULLCHIP_2217_IO_RING_FP.gds`**：集成官方 DBH `DBH_1830AN18BA_AN18GPIO5V_ISO_MINI_6M_INLINE_75P.gds` 44 颗 ESD IO Pad 环（`PH18C0810_ISO`、`PH18ANALOG30_ISO`、`PHDVDD/DVSS/AVDD/AVSS_ISO`、`PHB2BIOD_ISO`）+ 三阱 DNW 隔离 `apr_2217_9p52ns` 数字核 + `DITHER_CAP_ARRAY_15U_LAY` + `2× PIN4_LADDER_6SEG_LAY` + `ANALOG_CORE_2217_KEEPOUT (1150 × 900 µm)` 模拟核交互式版图预留区。

---

## 二、文件清单

| 文件 | 作用 |
|---|---|
| `build_item4_oa_layouts.il` | Virtuoso OA 真厂 PCell 版图自动构建脚本（生成 `mypipe_lay_v1/{PIN4_LADDER_6SEG_LAY, DITHER_CAP_ARRAY_15U_LAY}`） |
| `run_item4_calibre_drc_lvs.py` | 5 步全自动 Calibre 2020.3 DRC/LVS（含 `wrap_digital_dnw_isolation` 三阱封装、`v2lvs` 与 `FULLCHIP_2217_IO_RING_FP.gds` 拼装）与审计 JSON 生成器 |
| `results/item4_calibre_audit.json` | 4/4 Calibre DRC/LVS + 顶层 IO 环 GDSII 完整实测审计 JSON |
| `cadence_tb/tb_build_item4_oa.il` | Virtuoso OA 可视化原理图构建脚本（`mypipe_tb_sch/tb_item4_layout_calibre_vis`，`schCheck 0 err`） |
| `cadence_tb/import_cadence_tb.sh` | 一键导入 `cadence_tb/` 至 Virtuoso |

---

## 三、服务器实测结果（`anqi@192.168.1.3` — 4/4 真厂 Calibre DRC `0` 几何违例 + LVS `# CORRECT #`）

| 物理版图模块 | GDSII 体积 & SHA-256 | Calibre 6M_27K 几何 DRC | Calibre LVS 结果 | Ports / Nets / Devices（Layout vs Source） |
|---|---:|---:|---|---|
| **`PIN4_LADDER_6SEG_LAY`** | `4,096 B` (`e7f55e2c...`) | **`0` 违例**（仅单模块全局密度/封环提示） | **`# CORRECT #`** (`ERC=0`) | `5/5` · `5/5` · `4/4`（串联化简后） |
| **`DITHER_CAP_ARRAY_15U_LAY`** | `8,192 B` (`ba3460ce...`) | **`0` 违例**（仅单模块全局密度/封环提示） | **`# CORRECT #`** | `32/32` · `32/32` · `30/30` MIM |
| **`apr_2255_8p0ns`（DNW 三阱版）** | `10,848,256 B` (`209737f6...`) | **`0` 违例**（`LU.c=0, _22Ra=0, *Ga=0`） | **`# CORRECT #`**（**`0` 差异**） | **`249/249`** · **`52,011/52,011`** · **`102,482/102,482`** 隔离管 |
| **`apr_2217_9p52ns`（DNW 三阱版）** | `11,374,592 B` (`69bbe990...`) | **`0` 违例**（`LU.c=0, _22Ra=0, *Ga=0`） | **`# CORRECT #`**（**`0` 差异**） | **`249/249`** · **`56,481/56,481`** · **`112,881/112,881`** 器件 |
| **`FULLCHIP_2217_IO_RING_FP`** | `11,563,008 B` (`4bff02e5...`) | 顶层拼装 `strmin=0, build=0, strmout=0` | 44 颗官方 DBH ESD IO + DNW 数字核 + PCell 宏 + `1150×900 µm` 模拟核预留区 | 整芯封装就绪，待人工 VLS-XL 完成模拟核版图嵌入 |

> **诚实边界**：上述 4/4 模块（合计 **`215,397` 颗真实硅片器件**）已全部实机通过官方 DBH Mentor Calibre 2020.3 DRC (`0` 几何违例) 与 LVS (`# CORRECT #`)；但完整 46/49 单元手绘高精度模拟核（`mypipe2217_b1` / `mypipe2255_v1` 的共质心 CDAC、差分匹配 OTA 与屏蔽时钟树）物理版图及整芯顶层全金属互联仍须在 Virtuoso Layout Suite XL 中交互式收口后，再执行整芯 DRC/LVS/天线/密度填充与整核 PEX。

---

## 四、复用命令

```bash
cd /home/anqi/workspace/anqi/google/item4_calibre_work
python3 -u run_item4_calibre_drc_lvs.py
```
