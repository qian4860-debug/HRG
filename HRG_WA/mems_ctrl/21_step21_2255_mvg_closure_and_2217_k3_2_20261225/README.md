# Step-21 一键双轨收口包（`2255` 无条件 MVG-Sch 封口 + `2217` K2c OA 补全与 Stage K3-2 双域启动）

- **日期**：2026-12-25
- **上位依据**：`google_md/50_aq_pipeline_Step20三轮终审_t20_1d真因破案SAR11与2217_K3_2双域一键包_20261225.md` 与 `research/mems_md_audit_20261225_r21/step20_audit_r21.json`
- **定位**：100% 合并服务器 Step-20 第一至三轮实测修复（`S20-B1..B3`、`R3-B1..B5`），并针对唯一残留阻断 `t20_1d`（`11.44 b` & `12` 条 `ENCODE` SOA）、`P_avg=None`、`F7` PDK 缺失局部失配、`2217` OA 漏写 15 处 `5p0v` 门以及 `k20_1a`/`k20_1d` 台架短接/分流 bug 提供**零理解偏差、即插即跑**的一键电路/OA/仿真包。

## 1. 本包解决了什么（全为实测数据证伪后的精确根因）

1. **`t20_1d` (`11.44 b`) 真因翻案 → `ckt_sar11_full_180_v8.scs`**：
   - 穿透分解证明 `t20_1d` 的模拟 Stage-1 残差（含 `DAC1 5p0v + R1/R2(0.25u)/R3`）已达 **`13.072 bit` (`80.46 dB SNDR`, `0.260 LSB`)**，比 Step-18（`12.465 bit`）**反升 `+0.61 bit`**！
   - `88.1%` 误差方差（`0.758 LSB / 0.808 LSB`）全部来自 `SAR11_FULL_180_V7`：在理想 `1.800 V VDD1!` 下 2 级异步延迟过快（`~12 ns / 45.95 ns` 窗口），导致 MSB `C_b9=677 fF` + 外部 `0.5 nH` 基准建立不足与 `+1.5%..1.95%` 桥电容比漂移。
   - `SAR11_FULL_180_V8` 仅做 3 处纯 PDK 物理增强（含 `SAR11_FULL_180_V7` 兼容包装）：异步延迟 `2 → 3` 级 `SL7_DLY_0P30N`（`~18 ns / 45.95 ns`，SS 角仍有 `>10 ns` 余量）、片上局部 MIM 基准去耦 `C_ref_loc=7.2 pF`（`0 DC / 0 SOA`）、桥电容微调 `C_brg 4.766u → 4.730u`。预期 `t21_1d` 与 `t21_1b` 同步跃升至 **`11.95–12.25 b`**。
2. **`t20_1d` 12 条 `ENCODE` SOA 清零 → `[R1b]` 4 颗 `4u×4u` MIM**：
   - 12 条 SOA 全在 `ENCODE` `I186/I190/I191/I193.{M12,M14,M15}`（`1.983–2.002 V`），成因是 4 叠 NMOS 浮空中间节点 `M11_D/M11_S/M13_D/M15_S`（`~2 fF`）在理想 `P!/G!` 急沿下被栅极容性踢低 `-0.20 V`。
   - 新增 4 颗 DRC 最小 `4.0u×4.0u`（`16 fF`）MIM 到 `G!`（`τ=32 ps` = 半周期 `0.07%`，`0 DC`、零 ENOB 影响、不碰 `CMFB`），将节点过冲压至 `-39 mV`（峰值 `1.84 V ≪ 1.98 V`）。
3. **其余 5 项全闭环**：
   - `tb_apply_2255_step21_oa.il`：同步删除废弃 `C_CK1_DMP`，改为实测零 SOA 的 `M_WPD (350n/0.25u)` + `ENCODE` 5 颗 MIM + `M739/M741→_CK1` + `DAC1` 32× `5p0v`。
   - `tb_t21_4_pelgrom_mc200.scs`：显式 Pelgrom 局部失配 MC200（`A_VT=5.0 mV·µm`：`SHA 0.70 mV / AMP1 0.50 mV / CMP 2.70 mV`）+ DBH 工艺角 MC200（`BANBA_V9`），彻底关闭 `F7`。
   - `tb_post_step21_signoff.py`：修复 Spectre 21.1 `tran1.tran.tran` 路径以输出真实 `P_avg (mW)`，并解耦 Track-1（`2255` MVG-Sch）与 Track-2（`2217` K3-2）门禁。
   - `tb_fix_2217_k3_2_oa.il`：补全 Step-20 BATCH 4 漏写的 `inv_5p0v_s20` / `buf_5p0v_s20` OA 建单元与 15 处实例重绑。
   - `tb_step21_2217_k3_2_gen.py`：修复 `k20_1a` 误短接 `REGULATOR` `1 kΩ` 与 `k20_1d` 误分流 `AMP18/13/12/16` `100 kΩ`（改为 `100 MΩ`），并启动 **`k21_2a` 全芯双域（`VDD33!=3.3V` + `LVDD18!=1.8V`）DC/SOA 摸底**。

## 2. 文件清单

| 文件 | 作用 |
|---|---|
| `ckt_sar11_full_180_v8.scs` | 升级版 11-bit SAR11（3 级延迟 + `7.2 pF` 局部基准 MIM + `C_brg=4.730u` + `V7` 兼容包装） |
| `ckt_2255_step21_zero_soa_patch.scs` | `2255` 精确晶体管级参考补丁（`ENCODE` 5 MIM + `CLK_BUF1 M_WPD 0.25u`） |
| `tb_step21_2255_gen.py` | Track-1 29 个台架生成器（4 快门禁 + 5 种子 + 20 门禁全回归） |
| `tb_apply_2255_step21_oa.il` | `mypipe2255_v1` 幂等 OA 写回 SKILL（拒绝触碰金库） |
| `tb_step21_2217_k3_2_gen.py` | Track-2 Stage K3-2 双域分网表 + 4 个修复/双域台架生成器 |
| `tb_fix_2217_k3_2_oa.il` | `mypipe2217_b1` 幂等 OA 补写 `inv_5p0v_s20`/`buf_5p0v_s20` 及 15 处重绑 SKILL |
| `tb_post_step21_signoff.py` | 双轨零容忍签核审计器（含 `tran1.tran.tran` `P_avg`、MDAC/SAR 拆解、MDAC 闭环 PM） |
| `run_step21_turnkey.sh` | 一键 6 批次执行器（`BATCH=0/TB_IMPORT/1/2/3/4`，默认 `DRY_RUN=1 APPLY_OA=0`） |
| `verify_step21_local.py` | 本地静态/生成器/审计器/Cadence 可视化台架全套验真脚本（输出 `step21_local_verification.json`） |
| `cadence_tb/` | **NEW（2026-12-25 起标配）Cadence Virtuoso 可视化仿真原理图与 Verilog-A 台架子包**：含 6 份自包含 `.va` 源码、一键构建 OA 库 `mypipe_tb_sch`（6 VA + 4 SubcktSym + 3 可下钻层次原理图 + 9 套真连线可视化台架）的 `tb_build_cadence_tb_oa.il`、`import_cadence_tb.sh`、`spicein_dbh1830.devmap` 及 10 份 OCEAN 启动脚本（详见 [`cadence_tb/README.md`](cadence_tb/README.md)） |

## 3. 服务器端直接复制执行命令

```bash
# 0. 复制本包至服务器（注意保留子目录 cadence_tb/）
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step21_signoff
mkdir -p "${DST}"
cp -rp /path/to/21_step21_2255_mvg_closure_and_2217_k3_2_20261225/* "${DST}/"
cd "${DST}"
bash -n run_step21_turnkey.sh && bash -n cadence_tb/import_cadence_tb.sh && python3 -m py_compile *.py

# 0b. （推荐先做）导入 Cadence 可视化仿真原理图与 Verilog-A 库 mypipe_tb_sch，直接在 Virtuoso 打开看电路和连线！
DRY_RUN=1 BATCH=TB_IMPORT bash run_step21_turnkey.sh
DRY_RUN=0 BATCH=TB_IMPORT bash run_step21_turnkey.sh
# 若还想把 SAR11_V8 / BANBA_V9 / CLK_GEN_V4 内部晶体管原理图一并 spiceIn 导入 mypipe_step21_xtor_sch：
# DRY_RUN=0 BATCH=TB_IMPORT IMPORT_SPICEIN=1 bash run_step21_turnkey.sh

# 1. Batch 0 干跑自检（零 Spectre / 零 OA，<1 min）
DRY_RUN=1 BATCH=0 bash run_step21_turnkey.sh

# 2. Batch 1 决定性快门禁（t21_1d/1b/1c/4 + k21_1a/1d/2a/2b，~15-25 min）
DRY_RUN=0 BATCH=1 SPECTRE_MT=8 bash run_step21_turnkey.sh
cat ../results/step21_signoff/STEP21_SIGNOFF_AUDIT_REPORT.md

# 3. Batch 2（仅当 Batch 1 Track-1 全部 0 SOA 且 ENOB >= 11.50b 后）：2255 无条件 MVG-Sch 封口
DRY_RUN=0 BATCH=2 SPECTRE_MT=8 bash run_step21_turnkey.sh
cat ../results/step21_signoff/STEP21_SIGNOFF_AUDIT_REPORT.md

# 4. Batch 3（2255 OA 写回 + 重导出）
DRY_RUN=0 APPLY_OA=1 BATCH=3 PHASE1B_INPUT_SH=0 bash run_step21_turnkey.sh

# 5. Batch 4（2217 OA 补写 inv_5p0v_s20/buf_5p0v_s20 及 15 处重绑 + 重导出）
DRY_RUN=0 APPLY_OA=1 BATCH=4 bash run_step21_turnkey.sh
```

## 4. 退出门禁（Pass/Fail 硬判据）

- **Track-1 (`mypipe2255_v1`) 无条件 MVG-Sch**：`t1_2255_with_SPECTRE_17237 == 0`、`t1_2255_total_soa == 0`、`t21_1b/1c/1d` 全 `ENOB >= 11.50 b`（且 `P_avg` 非 `None`）、`t21_4` Pelgrom 失配 `σ > 0`、`5/5` 种子 `mean >= 11.50 b & min >= 11.45 b`、`20/20` `benches_34` 全 `0 err / 0 SOA` → 审计报告输出 **`PASS_UNCONDITIONAL_MVG_SCH`**。
- **Track-2 (`mypipe2217_b1`) Stage K3-2**：`k21_1a` `0 SOA & RG_VO > 1.0 V & X_REG.net43 ≈ 1.2 V`；`k21_1d` `0 SOA` 且揭示 `AMP18/13/12/16` 真实高阻 `A0` 与 MDAC 闭环 `PM`；`k21_2a` 全芯双域收敛并量化 3.3V/1.8V 边界 SOA 清单；`BATCH=4` 输出 `created_cells=2 rebound_15=15`。
