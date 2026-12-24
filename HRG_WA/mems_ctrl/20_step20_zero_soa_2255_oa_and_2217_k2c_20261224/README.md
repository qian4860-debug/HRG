# `20_step20_zero_soa_2255_oa_and_2217_k2c_20261224` — Step-20 零理解偏差一键电路包与 OA 修改/仿真执行手册

本交付包直接回应 Step-19H 服务器实测结果与用户要求：**不再由服务器侧手工解读或临场改管，直接提供可接入原理图（Cadence Virtuoso OA SKILL）与 Spectre 网表的完整电路包、生成器、运行器与审计器。**

## 1. 为什么必须替代服务器侧草拟的 Step-20 方案

对 Step-19H 全部 19 份实测日志穿透审计（`research/mems_md_audit_20261224_r20/step19h_audit_r20.json`）证实，服务器草拟方案存在 **4 处致命误判**，本包已彻底纠正：

1. **严禁把 `ENCODE` 逻辑门（`I185..I199`）升级 `5p0v`**：`t1_1b` 中 **99.64%（4,147/4,162）**、`t1_1c` 中 **97.10%（10,285/10,592）** 的 SOA 告警来自 Stage D OA 脚本的一个 CDF 缺陷——`ENCODE/{M5,M6,M7,M8}` 仅写了 `w="800.0n"` 未写 PDK 指宽参数 **`fw="800.0n"`**，导致被默认成 **`width=(10u)`（宽了 12.5 倍！）**。恢复 `fw=800.0n` 即可瞬间清零 97–99.6% 告警，并把 `t1_1c` 从 ~10h 恢复至 ~5 min！
2. **严禁把 `STAGE1` `M731/M734/M738/M742` 升级 `5p0v`**：`M738/M742/M739/M741` 实测 **0 次 SOA**；`M731/M734` 仅在开机前 3 周期（`47.8/139.7/231.8 ns`）越界 `-8 mV`，稳态 `t > 240 ns..24 us` 为 **0 次**。它们是 `1.8 V` `CK2/_CK2` 驱动的 MDAC 反馈传输门（中心 `VCM=0.9 V`），若盲目换 `5p0v`（`|Vth|≈0.85-0.90 V`）会直接截止毁掉 ENOB！正确做法是保持 `1p8v`，将现有虚设开关 `M739/M741` 栅极由 `GND1!` 改接 `_CK1`，采样相预充 `C45_MINUS/C49_MINUS` 到 `VIN (VCM=0.9 V)`。
3. **`CLK_BUF1.M239`（`-1.9875 V`）**：`CLK` 下降沿 `M237` 先关断而 `M239` 延迟 2 级反相器才导通，`_CK1` 悬空被 `C_gd` 踢至 `-0.1875 V`。在 `CLK_BUF1` 并联无源 `150 fF` MIM `C_CK1_DMP (_CK1 GND1!) l=w=12.25u`（`RC=22.5 ps`，0 直流，0 SOA），将下冲压到 `<-45 mV`。
4. **全 34 门禁重跑严禁用 `PKG_BOND_N=4` 或漏掉 `checklimitdest=both`**：本包统一强制 **QFN-32 引脚级 PDN（`1.0 nH / 2.0 nH / 0.375 nH`）+ `checklimitdest=both` + `DAC1` 32× `5p0v`**；同时一步修复 `2217` Stage K2c（`762` 被覆盖 `1k` 电阻 + `41` 被钳位 `4u` 电容 + `AMP19/RES_ADJ3/RES_ADJ4` 19 颗 `1p8v→5p0v` + `SH_BIAS/I306` `inv_5p0v_s20` + `AMP18/13/12/16/5` 闭环 SC-CMFB 直流伺服）。

## 2. 文件清单（8 文件，全纯 LF / UTF-8 无 BOM / 零外部依赖）

| 文件 | 作用 |
|---|---|
| `ckt_2255_step20_zero_soa_patch.scs` | 完整晶体管级原理图修改说明书 + 2217 `inv_5p0v_s20`/`buf_5p0v_s20` 标准子电路 |
| `tb_apply_2255_step20_oa.il` | `mypipe2255_v1` 幂等 Cadence OA SKILL 改图脚本（含 `fw` 先行规则、拒绝修改金库） |
| `tb_fix_2217_k2c_oa.il` | `mypipe2217_b1` 幂等 Stage K2c OA SKILL 修复脚本（41 电容 + 762 电阻 + 19 颗 `5p0v`） |
| `tb_step20_2255_gen.py` | Track 1 零 SOA 台架生成器（4 快速门禁 + 5 种子 `S5-2` + 全 20 个有效 `2255` 签核台架） |
| `tb_step20_2217_k2c_gen.py` | Track 2 K2c 恢复表（CSV/JSON）+ 修复网表 + 5 份 `K3-1` 台架生成器 |
| `tb_post_step20_signoff.py` | 双轨零容忍审计器（修复 Step-19H 3-token PSF DC 解析与 benign 公告行误报） |
| `run_step20_turnkey.sh` | 零歧义分批总控驱动（`BATCH=0..4`，默认 `DRY_RUN=1 APPLY_OA=0`） |
| `README.md` | 本操作手册 |

## 3. 服务器零歧义分步执行命令（禁止手工修改任何参数）

假设同步路径为 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step20_signoff/`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step20_signoff

# E0：语法自检（零写入）
bash -n run_step20_turnkey.sh
python3 -m py_compile tb_step20_2255_gen.py tb_step20_2217_k2c_gen.py tb_post_step20_signoff.py

# BATCH 0（干跑，默认 DRY_RUN=1）：生成全部 35 份台架 + K2c 恢复表 + 静态防回归校验
DRY_RUN=1 BATCH=0 bash run_step20_turnkey.sh

# BATCH 1（决定性双轨快门禁）：4 份 2255 零 SOA 台架 + 5 份 2217 K2c/K3-1 台架 + 自动审计
DRY_RUN=0 BATCH=1 SPECTRE_MT=8 bash run_step20_turnkey.sh

# BATCH 2（BATCH 1 全 0 SOA 通过后执行）：5 种子 S5-2 + 全部 21 份 2255 34门禁零 SOA 回归
DRY_RUN=0 BATCH=2 SPECTRE_MT=8 bash run_step20_turnkey.sh

# BATCH 3（BATCH 2 全 0 SOA 通过后写入 2255 OA 并重导出验证）
DRY_RUN=0 BATCH=3 APPLY_OA=1 PHASE1B_INPUT_SH=0 bash run_step20_turnkey.sh
# 若继续写入 Phase 1B INPUT_SH 1p8v TG，改为 PHASE1B_INPUT_SH=1 即可！

# BATCH 4（BATCH 1 2217 K2c/K3-1 通过后写入 2217 OA 并重导出验证）
DRY_RUN=0 BATCH=4 APPLY_OA=1 bash run_step20_turnkey.sh
```

## 4. 严格退出门禁（全部硬性指标，禁止放宽判据）

1. **全局 SOA 铁律**：`with_SPECTRE_17237 == 0`、`error_logs == 0`、`total_soa == 0`。
2. **Track 1 (`mypipe2255_v1`) 无条件 MVG-Sch 封口**：
   - `t20_1b`（QFN-32 PDN + `DAC1` `5p0v` + R1..R3）：`soa == 0`、`ENOB >= 11.50 b`、`P_avg` 落盘；
   - `t20_1c`（Near-Nyquist `SW=3.0` + R1..R4）：`soa == 0`、`ENOB >= 11.50 b`、运行时间恢复分钟级；
   - `t20_1d`（核心理想轨）：`soa == 0`、`ENOB >= 11.50 b`；
   - `t20_3_seed1..5`：5/5 `soa == 0`、`mean(ENOB) >= 11.50 b`、`min >= 11.45 b`；
   - `benches_34` 全 21 份有效 2255 签核台架：`0 err`、`0 SPECTRE-17237`、`0 SOA`。
3. **Track 2 (`mypipe2217_b1`) Stage K2c / K3-1 收口**：
   - `k20_0a`（1.8 V 整芯 DC）：`0 err / 0 SOA`，成功解析真实 `I_VDD`；
   - `k20_1a`（`BANDGAP/REGULATOR` @ 3.3 V）：`0 err / 0 SOA`（原 `282` 条清零！）；
   - `k20_1b`（`SH_BIAS/SH_CMFB` @ 3.3 V）：`0 err / 0 SOA`、`V(IBNI2) < 3.3 V`（原 `24` 条、`10.33 V` 清零！）；
   - `k20_1c`（`AMP4/AMP5` @ 1.8 V）：`0 err / 0 SOA`；
   - `k20_1d`（`AMP18/13/12/16` @ 1.8 V）：`0 err / 0 SOA` 且 `AMP18 A0 > 40 dB`（彻底消除 `-167.66 dB` 关断假象！）。
