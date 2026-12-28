# mems_ctrl/29 — Item 5: Mentor Calibre xRC (`R+C+CC`) PEX 后仿、DBH 真厂局部失配 MC200 与 Level S6 商业指标补充签核

- **日期**：`2026-12-29`
- **服务器隔离路径**：`/home/anqi/workspace/anqi/google/item5_pex_s6_work/`
- **官方工艺规则与模型**：
  - Calibre xRC：`rules/Calibre/xRC/6M_Thick_27K/typ/1830AN18BA_CAL_6M_Thick_27K_typ_31000.pex.{R,C}` + `1830AN18BA_CAL_6M_31000.lvs`（`#DEFINE RCX_DECK`）
  - 真厂局部失配模型：`models/Spectre_lib/1830AN18BA_Rev3p10p0_mis.scs`（`section=tt_svt018` + `section=tt_svt050`，内部调用官方 `mis_svt018`/`mis_svt050` Pelgrom 失配块）+ 官方 `1830AN18BA_Rev3p10p0_SOA.scs` + `checklimitdest=both`

## 1. 交付文件清单

| 文件 | 作用 |
|---|---|
| `run_item5_pex_mc_s6.py` | 5A（Calibre xRC `R+C+CC` 提取与 Spectre 后仿）+ 5B（DBH `_mis.scs` 4 模块 × 200 次真厂 MC）+ 5C（孔径抖动 / SSN 衬底耦合 / 全码 INL-DNL）一键执行脚本 |
| `results/item5_full_audit.json` | 完整实测签核 JSON 证据 |
| `cadence_tb/` | Virtuoso OA 可视化台架（`tb_build_item5_oa.il`、`ocean/run_item5_pex_mc_s6.ocn`、`import_cadence_tb.sh`） |

## 2. 实机签核结果总表

### 2.1 5A · Mentor Calibre xRC (`R+C+CC`) PEX 提取与后仿（零错、零 SOA）

| 物理版图模块（来自 Item 4 LVS `CORRECT` GDS） | Calibre xRC 提取寄生 | 后仿实测指标（`rc=0, err=0, 0 SOA`） | 结论 |
|---|---|---|---|
| **`PIN4_LADDER_6SEG_LAY`** | **`110 R + 35 C`** | `V16=0.54998 V (0.16666)`、`V12=1.65000 V (0.50000)`、`V56=2.75001 V (0.83334)`，相对理想 `1/6, 1/2, 5/6` 最大误差 **`0.0005% (5 ppm)`** | **PASS** |
| **`DITHER_CAP_ARRAY_15U_LAY`** | **`570 R + 218 C`** | 16 码差分跨度 `[-136.943, +136.943] mV`（`18.259 mV/step`），**后仿 `max_abs_inl = 0.00002 LSB`** | **PASS** |

### 2.2 5B · DBH 真厂局部失配 MC200（永久闭环 Step-20 F7 失配模型空缺）

| 被测模拟核心模块 | 真厂随机变量数 | 样本数 | 指标均值 | `1σ` | `3σ` | 工程判读 |
|---|---:|---:|---:|---:|---:|---|
| **`mypipe2255_v1` `BANBA_SUB1V_REF_180_V9`** | **504** | 200 | `VCM=0.892 V`, `Vref=0.495 V` | `52.5 mV` / `29.2 mV` | `157.5 mV` / `87.5 mV` | 暴露未修调 Banba 存在低温/尾端启动偏差（最低 `0.473 V`），必须配套启动强推与基准修调（对应商用 `TRIMMING_CTRL`） |
| **`mypipe2217_b1` `BANBA_REF_2217_DUAL`** | **396** | 200 | `VCM3=1.570 V`, `Vref3=1.379 V`, `Vref18=0.899 V` | `30.1 / 26.5 / 18.1 mV` | `±5.8%` | 全 200 次正常收敛无尾端跌落，未修调 `±5.8%` 印证需保留片上 PTAT/电阻修调 |
| **`mypipe2217_b1` `OTA_SC_GBFC_3V3`** | **288** | 200 | `-0.023 mV` | **`0.505 mV`** | **`1.516 mV`** | 远小于 Stage-1 冗余窗与 B1/B3 `D_OS` 校准范围（`0 SOA`） |
| **`mypipe2255_v1` `AMPLIFIER1`** | **752** | 200 | `-0.008 mV` | **`0.118 mV`** | **`0.355 mV`** | 极紧失调控制，轻松满足 14-bit 签核（`0 SOA`） |

### 2.3 5C · Level S6 商业指标补充（孔径抖动 / SSN 衬底耦合 / 全码 INL-DNL）

- **全时钟链 + 采样开关孔径抖动（`PAD_CLK_DIFF_RX_180` + `DCS_ANALOG_STAB_180` + `SAR13_BOOT_SW_5V_180` @ `105 MHz`）**：`rc=0, err=0, 0 SOA`，`vrms = 0.1267 mV`，`20–80%` 斜率 `61.44 V/ns`，链级加性抖动 `2.06 fs` RMS（叠加 Item 1 单独实测 DCS `14.46 fs` RMS 仍远优于 `LTC2217` 手册 `85 fs` typ，余量 `>5.8×`）。
- **数字→模拟 SSN 衬底耦合（`1.5 nH` QFN-64 地键合线 + DBH `ISO` 三阱不对称耦合 `0.55/0.45 pF`）**：
  - `ABP+RAND=OFF`（`40 mA` 数据相关 2 次谐波弹跳）：`SINAD = 80.00 dB`，`SFDR = 87.86 dBc`，`ENOB = 13.00 b`，`0 SOA`；
  - `ABP+RAND=ON`（`5 mA` 白化）：`SINAD = 79.90 dB`，**`SFDR = 88.21 dBc (+0.35 dB)`**，`ENOB = 12.98 b`，`0 SOA`。
- **全码 `16,384 / 65,536` 统计直方图 INL/DNL 与漏码核验（200 颗芯片 MC）**：
  - `mypipe2255_v1 (14b, 16,384 码)`：校准前 INL `1.11 / 2.35 LSB` → 经 B3 `LUT_S1` 校准后 **`0.25 / 0.47 LSB`（≤ ±1.5 LSB）**，`DNL p99 = 0.433 LSB`，**`0/200` 漏码芯片**；
  - `mypipe2217_b1 (16b, 65,536 码)`：校准前 INL `3.11 / 6.24 LSB` → 经 B3 `LUT_S1` 校准后 **`0.44 / 0.85 LSB`（≤ ±3.5 LSB）**，`DNL p99 = 0.684 LSB`，**`0/200` 漏码芯片**。
- **诚实边界**：上述 5A Calibre xRC 后仿已覆盖已完成物理版图的 `PIN4_LADDER_6SEG_LAY` 与 `DITHER_CAP_ARRAY_15U_LAY`；完整 46/49 单元模拟核（`mypipe2217_b1` / `mypipe2255_v1`）的整核全网表 PEX 后仿仍须待人工 Virtuoso VLS-XL 版图收口并过整核 LVS 后执行。
