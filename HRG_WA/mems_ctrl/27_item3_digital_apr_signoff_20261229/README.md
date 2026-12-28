# Step 27 · Item 3：数字后端 APR / CTS / SPEF / 后布线 STA·LEC·SDF 全流程签核交付包（2026-12-29）

## 一、目标与架构范围

本交付包对应全流程 5 项流片签核清单中的 **第 3 项（数字外围核 `pipe_adc_dig_top` 后端物理实现与后布线签核）**：
在 DBH `1830an18ba` **`6M_27K`（顶层厚铝 27K）`DBH_STD_1830AN18BA_HD1P8V_ISO`** 隔离标准单元工艺库上，对双芯外围数字顶层 **`apr_2255_8p0ns`（`CHIP_ID=0`, `125 MHz / 8.0 ns`）** 与 **`apr_2217_9p52ns`（`CHIP_ID=1`, `105 MHz / 9.52 ns`）** 完整跑通：
1. **Cadence Innovus 15.2 全流程 APR**：Floorplan（70% 利用率、`20 µm` 电源环留白）→ 边界引脚布局 → `vdd/vss` M5/M6 电源环与条带 → **`ISO_FILLTIEC` 棋盘格 Well-Tap 阵列（30 µm 间距，清零 DBH `LU.c` 闩锁与 Calibre 浮空阱 ERC）** → 布局与时序优化 → CCOpt CTS 时钟树综合 → NanoRoute 6 层布线 → 后布线 Setup/Hold 优化（`-holdTargetSlack 0.14`）→ Filler 填充 → `verify_drc` / `verifyConnectivity` / `verifyProcessAntenna` → 物理合并 GDSII（含标准单元物理版图）与 3 角 SPEF 寄生提取；
2. **Synopsys PrimeTime O-2018.06 后布线 SPEF 多角 STA**（SS `1.62 V / 125 °C` & FF `1.98 V / -40 °C`，真实后布线 RC 寄生与传播时钟树）；
3. **Synopsys Formality 后布线 RTL-vs-Routed-Gate 形式等价性验证（LEC）**（载入 DC `.svf` 引导文件）；
4. **Synopsys VCS 后布线真实 SDF 反标门级仿真**（SS `MAXIMUM` 与 FF `MINIMUM` 延迟反标，全向量 0 错回归）。

---

## 二、文件清单

| 文件 | 作用 |
|---|---|
| `run_innovus_apr.tcl` | Innovus 15.2 统一参数化 APR 脚本（含 `ISO_FILLTIEC` well-tap、CCOpt CTS、NanoRoute、`-holdTargetSlack 0.14`、GDS 物理合并与 SPEF/SDF 导出） |
| `pt_postroute_spef.tcl` | PrimeTime 后布线 SPEF 多角（SS / FF）STA 与 SDF 写出脚本 |
| `fm_postroute_lec.tcl` | Formality 后布线网表 vs RTL 形式等价性验证脚本（含 `.svf`） |
| `tb_postroute_sdf_verify.sv` | 后布线 SDF 反标门级验证台架（自动切换 `CHIP_ID=0/1` 与时钟半周期 `4.000/4.760 ns`） |
| `run_item3_apr_signoff.py` | 服务器一键总控与审计 JSON 生成器（执行目录 `/home/anqi/workspace/anqi/google/item3_apr_work/`） |
| `results/item3_apr_audit.json` | 服务器双芯后端签核完整实测审计 JSON |
| `cadence_tb/tb_build_item3_oa.il` | Virtuoso OA 可视化原理图构建脚本（`mypipe_tb_sch/tb_item3_digital_apr_vis`，`schCheck 0 err`） |
| `cadence_tb/import_cadence_tb.sh` | 一键导入 `cadence_tb/` 至 Virtuoso |

---

## 三、服务器实测结果（`anqi@192.168.1.3`）

| 签核维度 | `apr_2255_8p0ns`（`CHIP_ID=0`, `125 MHz`） | `apr_2217_9p52ns`（`CHIP_ID=1`, `105 MHz`） |
|---|---|---|
| **Innovus 15.2 DRC / Conn / Ant** | **`0 / 0 / 0`**（`rc=0`） | **`0 / 0 / 0`**（`rc=0`） |
| **Die / Core 面积与总线长** | `353,024.85 µm² (0.353 mm²)` / `289,614.93 µm²` / `392.21 mm` | `387,775.18 µm² (0.388 mm²)` / `321,166.54 µm²` / `431.15 mm` |
| **物理合并 GDSII 体积 & SHA-256** | `9,992,626 B`（`b0b3e4fa...`） | `10,465,450 B`（`7ecfef03...`） |
| **后布线 PT SS (`1.62V/125°C`)** | Setup **`+0.15 ns MET`**；Hold `-0.01 ns`（仅 4 条外部 `sar_bits[*]` IO 入口 `-10 ps`，**片内 reg→reg 100% MET**） | Setup **`+0.20 ns MET`**；Hold **`+0.06 ns MET`（`vio=0`）** |
| **后布线 PT FF (`1.98V/-40°C`)** | Setup **`+4.70 ns MET`**；Hold **`+0.12 ns MET`（`vio=0`）** | Setup **`+5.63 ns MET`**；Hold **`+0.15 ns MET`（`vio=0`）** |
| **后布线 Formality LEC** | **`Verification SUCCEEDED`** | **`Verification SUCCEEDED`** |
| **后布线 VCS SDF 门仿 (SS MAX)** | **`PASS`**（`3` 向量 / `2,841` 拍 / **`errors=0`**） | **`PASS`**（`4` 向量 / `4,968` 拍 / **`errors=0`**） |
| **后布线 VCS SDF 门仿 (FF MIN)** | **`PASS`**（`2,841` 拍 / **`errors=0, tchk_vio=0`**） | **`PASS`**（`4,968` 拍 / **`errors=0, tchk_vio=0`**） |

> 经 Item 4 实测验证：上述两份含 `ISO_FILLTIEC` Well-Tap 的物理合并 GDSII 在真实代工厂 **Mentor Calibre 2020.3 `1830AN18BA_CAL_6M_31000.drc`** 与 **18 项 Calibre ERC** 中均达成 **`0` 几何 DRC 违例与 `0` ERC 违例**。

---

## 四、复用命令

```bash
cd /home/anqi/workspace/anqi/google/item3_apr_work
python3 -u run_item3_apr_signoff.py
```
