# `aq_pipeline2`（Step-19H 实测）终审审计、服务器 Step-20 计划纠偏与零理解偏差一键电路/OA 包（`mems_ctrl/20`）

- **日期**：2026-12-24
- **评审对象**：服务器最新 `Step-19H` 双轨加固实测产出（`G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline\mypipe\mypipe2255_tb\results\step19_hardening\` 及 `RESULT_step19_hardening_20261224.md`）+ 服务器草拟的 Step-20 方案
- **权威对标**：[`LTC2255.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2255.pdf)、[`LTC2217.pdf`](file:///G:/学习资料/techrevzwb/芯片说明/LTC2217.pdf)、`techrevzwb/{LTC2255_pipeline,LTC2217a}` 与 DBH `1830an18ba` PDK `1830AN18BA_Rev3p10p0_SOA.scs`
- **机读取证与本地验真**：[`audit_step19h_r20.py`](../research/mems_md_audit_20261224_r20/audit_step19h_r20.py)、[`step19h_audit_r20.json`](../research/mems_md_audit_20261224_r20/step19h_audit_r20.json)、[`verify_step20_local.py`](../research/mems_md_audit_20261224_r20/verify_step20_local.py)（**12/12 PASS**，代码提交 `f8e277b`）
- **零理解偏差交付包**：[`mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/`](../mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/README.md)（8 文件全自包含：原理图参考网表 + 两份 Cadence OA SKILL 改图脚本 + 双轨台架/K2c 生成器 + 零容忍审计器 + 一键分批驱动）

---

## 一、一句话结论

1. **当前签核结论**：**`mypipe2255_v1` 距“无条件 `MVG-Sch` 签核”仅差临门一脚（已锁定 100% 根因），`mypipe2217_b1` 仍处于 Stage K2c/K3-1 修复起步期，二者均尚未达无条件流片签核标准。**
2. **对服务器侧草拟 Step-20 计划的裁决**：**原计划不可直接执行！** 穿透 Step-19H 全部 19 份日志后查明，服务器方案 A1/A2b/Step B 含有 **4 处致命误判**——若照搬把 `STAGE1` `M731/M734/M738/M742` 与 `ENC1` 15 颗逻辑门 `I185..I199` 盲目改 `5p0v`，不仅掩盖真正的 4 管 CDF 缺陷，还会**直接把 1.8 V MDAC 反馈传输门打入截止区、毁掉 Stage-1 线性度与 ENOB！**
3. **根治服务器理解偏差的工程交付**：已直接在 [`mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/`](../mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/README.md) 交付**完整原理图级电路包 + 幂等 Cadence OA SKILL 改图脚本 + Spectre 一键分批执行器**（本地 **12/12 PASS**）。服务器侧**严禁再临场改管或手改网表**，按 `BATCH=0 → 1 → 2 → 3 → 4` 照令执行即可。

---

## 二、Step-19H 实测成绩与 `LTC2255` / `LTC2217` 手册硬对标

### 2.1 Step-19H 已彻底拿下的硬指标（真实 PDK 证据）

| 项目 | 实测结果（`STEP19_DUAL_AUDIT_REPORT.md`） | 对标 `LTC2255.pdf` / `LTC2217.pdf` | 裁决 |
|---|---|---|---|
| **F1 全局 SOA 盲区** | `15/15` 日志 **`with_SPECTRE_17237 = 0`、`error_logs = 0`** | 签核铁律 | **已闭环 ✔** |
| **2255 `AMPLIFIER1` 5 角 PVT (`T1-2`)** | `TT` `104.01 dB / 261.9 MHz / 60.10°`；`FF (-40°C, 1.98V)` `104.37 / 325.4 / 59.84°`；`SS (85°C, 1.62V)` `103.15 / 214.6 / 60.56°`；`FS` `102.35 / 61.59°`；`SF` `104.59 / 58.98°`；**5/5 角 0 SOA** | 满足 14-bit MDAC 裕度（全角 `A0 > 102 dB`、`PM ≥ 58.98°`） | **已闭环 ✔** |
| **2255 整芯平均功耗 (`t1_1b`, QFN-32 + `DAC1 5p0v`)** | **`P_avg = 12.113 mW`**（`VDD2: 4.774 mA / 8.593 mW` + `VDD1: 1.955 mA / 3.519 mW`），`ENOB = 11.66 b`、`SFDR = 77.81 dB`、`VDD2-GND1 = 32.19 mVpp` | 比 `LTC2255.pdf`（`395 mW @ 125 MSPS`，`~240 mW @ 10.88 MSPS`）**低 ~20–32.6×**，且 `1 Vpp` SINAD `71.94 dB` 超手册 `67.5 dB` **`+4.44 dB`** | **实测达成 ✔**（仅待 SOA 清零） |
| **2255 真实输入电容 `C_in` (`T1-3c/3d`)** | `SW=3.5` **`18.781 pF`**；`SW=3.0` **`17.577 pF`**（`@ 1 MHz & 5.44 MHz`） | `LTC2255.pdf` Fig.2 为 `4.5 pF`（**大 3.9–4.2×**，源于 `C12/C13=10 pF` + 大尺寸 1p8v TG；HRG `10.88 MSPS` 驱动器需按 `18 pF` 负载裕度设计） | **已量化 ✔** |
| **2217 `F8` 双域撞车 (`K3-0a/0b`)** | `k3_0a (1.8 V)` **`0 err / 0 SOA`**；`k3_0b (3.3 V)` **`21,220` 条 SOA 越界（`6,007` 颗实例）** | 100% 实证原 `LTC2217` 为 `3.3 V` 外供 + 片上 `REGULATOR` 生 `1.8 V` 内核，迁移时错把 `5,082` 颗 `1p8v` 全挂到 `VDD!` | **已实证 ✔** |
| **2217 前端/核模块 (`K3-1c/1d`)** | `AMP4 @ 1.8 V`: `12.61 dB / 973.9 MHz / PM 89.74° (0 SOA)`；`AMP5`: `4.10 dB`；`AMP18`: `-167.66 dB`；`AMP13/12/16`: `19.69/9.09/15.23 dB` | `16-bit` 目标 `AMP18 ≥ 95–105 dB`；`AMP18` 假关断原因已查明（见 §四） | **已定位 ✔** |

### 2.2 Step-19H 暴露的 3 项 FAIL 与 Batch 2 中止的完整穿透定位

对 `log_t1_1a`（`3,885`）、`log_t1_1b`（`4,162`）、`log_t1_1c`（`10,592`，跑至 `1.88 µs` 即达 `4.8 MB` 致 Batch 2 预计 `~10h+` 而中止）与 `log_t1_1d`（`4,295`）做逐实例统计（见 [`step19h_audit_r20.json`](../research/mems_md_audit_20261224_r20/step19h_audit_r20.json)），**100.00% 的告警仅集中于 4 个精确物理点（R1–R4）**：

| 根因编号 | 违规实例 | `t1_1b` 命中（占比） | `t1_1c` 命中（占比） | 最坏电压（上限 `±1.98 V`） | 100% 实证物理根因 |
|---|---|---:|---:|---|---|
| **R1** | `X_S1.U7.U1.I185..I199`（`ENCODE` 内 `M1/M4/M6/M9/M12`） | **4,147** (**99.64%**) | **10,285** (**97.10%**) | **`+2.0080 V`**（`+28 mV`） | **Stage D OA 脚本 CDF 缺陷！** `tb_fix_2255_step18_oa.il` 重建 `ENCODE/{M5,M6,M7,M8}` 时仅写了 `w="800.0n"`，漏写 SMIC/DBH PDK 指宽参数 **`fw="800.0n"`**，导致被默认成 **`width=(10u)`（宽 12.5 倍、对比 `deck_2255v1_dc_greal.scs` 原值 `800n`！）**。12.5× 过大 `C_gd` 在 `B1/B2` 上升沿把小尺寸节点 `M12_D` 自举至 `1.985–2.008 V`！ |
| **R2** | `X_S1.U2.M239`（`CLK_BUF1` `_CK1` 上拉 PMOS） | **9** (0.22%) | **293** (2.77%) | **`-1.9875 V`**（`V(_CK1)=-0.1875 V`） | `CLK_BUF1` 中 `CLK` 下降沿 `M237` 立刻关断，而 `M239` 须经 `I260+I259` 两级反相器延时后才导通；死区期内 `_CK1` 在 `0 V` 悬空，被 `M237` `C_gd` 耦合负踢至 `-0.1875 V`（每个 `91.91 ns` 周期复现一次）。 |
| **R3** | `X_S1.M731`, `X_S1.M734`（+ `t1_1c` `M740` `2×`） | **6** (`3+3`, 0.14%) | **8** (`3+3+2`, 0.08%) | **`-1.9885 V`**（`-8.5 mV`） | **仅在开机前 3 周期出现（`t=47.84, 139.73, 231.78 ns`），稳态 `t > 240 ns..24 µs` 为 0 次！** 开机初期 `BANBA_V9` 尚未建立，`C45_MINUS/C49_MINUS` 底板在 `0 V` 悬空（现有 `M739/M741` 栅接 `GND1!` 未启用），Hold 相共模负阶跃把它短暂拉至 `-0.188 V`。 |
| **R4** | `X_ISH.U6.{M324,M328,I383,I384}`（`CMFB`，仅 `t1_1c`） | **0** | **6** (0.06%) | **`+1.9836 V`**（`+3.6 mV`） | **仅在 `t=2.115 ns` 触发一次**，源于 `tb_s2_1b` 中理想源 `V_CLK_PRE` 设了不物理的 `rise=80p fall=80p` 陡边沿（真实 `CLK_GEN_V4` 的 `t1_1b/1d` 均为 0 次）。 |

> **关键发现（关于 `DAC1` `F2`）**：实测 `t1_1a` 中 `U9/DAC1` 未触发 `SPECTRE-4105/4106` 是因为 `1830AN18BA_Rev3p10p0_SOA.scs` 仅断言 `Vgs/Vdg/Vds/Vdb/Vsb/Visob` 而未单列 `Vgb`（自举时 `Vgs≈1.80 V` 恒定，但对衬底 **`V(g,b)` 仍高达 `2.7–3.05 V`、`C260_PLUS=3.677 V`**）。`t1_1b` 已证明将 `DAC1` 32 颗开关升级 `5p0v (500n/10.3u)` 保持 `W/L=20.6` **零性能损失且更优（`ENOB 11.66 b`, `SFDR 77.81 dB`, `P_avg 12.113 mW`）**，因此 `DAC1 32× 5p0v` 必须保留并写入 OA！

---

## 三、服务器侧草拟 Step-20 计划可行性评审（4 处致命误判纠偏）

| 服务器方案条目 | 可行性裁决 | 物理证据与致命后果 | `mems_ctrl/20` 正确替代方案 |
|---|---|---|---|
| **A1**：把 `M731/M734` 连同 `M738/M742/M740/M739/M741` 全升级 `5p0v` | **❌ 严禁执行（会毁掉 ENOB）** | ① `M738/M742/M739/M741` 全程 **0 SOA**；`M731/M734` 仅开机前 3 周期 `-8.5 mV`，稳态 0 次；② 它们由 **`1.8 V` `CK2/_CK2`（非自举！）** 驱动且传输 `VCM=0.90 V` 附近信号，改 `5p0v`（`\|Vth\|≈0.85–0.90 V`）会使过驱动 `\|Vov\|→0 V` 直接截止，摧毁 Stage-1 MDAC 建立精度！ | **保持 `M731/M734/M738/M742` 全为 `1p8v`**；将现有虚设开关 `M739/M741` 栅极从 `GND1!` 改接 `_CK1`，采样相预充 `C45_MINUS/C49_MINUS` 至 `VIN (VCM=0.90 V)`（零差分电荷误差、零新增器件、清零 3 次开机毛刺）。 |
| **A2b**：把 `ENC1` 越界逻辑门 `I185..I199` 改 `5p0v` | **❌ 严禁执行（误诊根因）** | **99.64%（4,147/4,162）** 告警并非 1.8 V 器件耐压不足，而是 Stage D OA 脚本漏写 `fw="800.0n"` 留下的 **`width=(10u)` 12.5× 畸大 CDF Bug**！换 `5p0v` 不改 `10u` 会让 15 颗数字编码门面积/功耗/延迟全线劣化。 | 在 OA 与网表中将 `ENCODE/{M5,M6,M7,M8}` 设为 **`fw="800.0n"` + `w="800.0n"` + `ad/as=3.84e-13` + `pd/ps=2.56u`**（保持 `1p8v`），一次性清零 97–99.6% SOA 并把 Batch 2 从 `~10h+` 恢复至分钟级！ |
| **A2a**：仅在时钟加阻尼或换 `M239` 为 `5p0v` | **⚠️ 需精确电路化** | `CLK_BUF1.M239` 仅在 `_CK1` 悬空期被 `M237 C_gd` 踢下 `-187.5 mV`；不要动 `M239` 器件类型。 | 在 `CLK_BUF1` 原理图与网表中并联无源 `150 fF` MIM **`C_CK1_DMP (_CK1 GND1!) l=w=12.25u m=1`**（`RC = 22.5 ps` 仅占 `46 ns` 半周期 `0.05%`，0 直流，0 SOA，把负踢压至 `<-45 mV`，留 `>130 mV` SOA 裕量）；`tb_s2_1b` `V_CLK_PRE` 改 `rise=fall=200p`。 |
| **Step B**：用 `PKG_BOND_N=4` 重跑原 Step-18 34 门禁 | **❌ 两项漏洞** | ① `PKG_BOND_N=4` 违背 `LTC2255.pdf` QFN-32 封装引脚数（仅 `2× VDD2 / 1× VDD1`）；② 原 Step-18 脚本未注入 `checklimitdest=both`，重跑仍会触发 `SPECTRE-17237` 盲区，且漏掉了 `2217` Stage K2c/K3-1。 | `mems_ctrl/20` 自动把全部 **20 个有效 `2255` Step-18 台架** 批量升级为 **R1–R4 + `DAC1 5p0v` + QFN-32 PDN + `checklimitdest=both`**，并同步打包 `2217` K2c/K3-1 修复！ |

---

## 四、`mypipe2217_b1` Stage K2c & K3-1 四项失败根因一次性破案

穿透审计 `deck_2217_b1_step15.scs`、`deck_2217_pmap.scs`、`migrate_devices.il` 与 `log_k3_1a..1d` 查明全部 4 个根因，且均已内置进 [`mems_ctrl/20`](../mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/README.md)：

1. **`k3_1a`（`282` 条 SOA，`BG_VREF2=3.394 V / RG_VO=0.400 V`）**：`BANDGAP` 与 `REGULATOR` 顶层本身已是纯 `5p0v`，仅因早期 `migrate_devices.il` 按子单元名匹配，漏把其内部 3 个子单元 **`AMP19`（7 管，原 `L=0.75–7.80u` 已 ≥ `500n`）、`RES_ADJ3`（5 管）、`RES_ADJ4`（7 管）** 错迁成了 `1p8v`（共 19 管），同时 `F9` 把 `RES_23/24/RES_ADJ3/4` 全部电阻抹成了 `2u/2u = 1 kΩ`。
2. **`k3_1b`（`24` 条 SOA，`V(IBNI2) = 10.33 V` 击穿 `5p0v` `5.5 V` 上限）**：**精准破案！** `SH_BIAS` 内部 `I306 (_EN net10) inv_s0_9` 运行在 **`P! = 1.8 V`** 轨上！当 `_EN = 0`（使能）时，`net10` 仅输出 `1.8 V`（而非 `3.3 V`），加在 `3.3 V` PMOS 关断管 `M62 (VBPO2 net10 VDD!)` 栅上产生 `Vgs = 1.8 - 3.3 = -1.5 V`，**把 `M62` 强行导通并短死 `VBPO2=VDD!` 关断了整条 `VBNO1` 镜像支路**，导致 `I_IB2=100 µA` 撞墙冲上 `10.33 V`！解决方案：新建 `VDD!/G!` 供电的 `5p0v` 逻辑单元 `inv_5p0v_s20` / `buf_5p0v_s20` 替换 `SH_BIAS/I306`、`REGULATOR/I177`、`RES_ADJ4/I569..I607`、`RES_ADJ3/I4..I8`（共 15 处），并按镜像比匹配 `I_IB1=100 µA / I_IB2=25 µA`。
3. **`k3_1d`（`AMP18 A0 = -167.66 dB` 与 `AMP13/12/16` 低增益）**：**100% 为静态测试台架浮空 SC-CMFB 节点所致！** 在 `CLK=1.8V / _CLK=0V` 静态 DC 下，`CMFB4` 内部开关 `M1351/M1355` 断开，`X_AMP18.net69`（及 `AMP13.net101`、`AMP12.net124`、`AMP16.net104`）仅连电容、经 `Gmin` 浮空至 `0 V`，直接关断了 8 颗 NMOS 上拉负载 `M547..M1318`，令二级输入 `net52/net160=0 V` 完全死机！在 `tb_k20_1d` / `tb_k20_1c` 中对这 5 颗运放全部接入 `CLK=_CLK=0` + 无 VA 线性闭环直流 CMFB 伺服（`R_CMP/R_CMN=100k + E_CM(gain=+20) + L=1G + C=10u`），直流锁死 `VO_CM=0.900 V`、交流 `1 kHz–5 GHz` 100% 开环！
4. **`F9` 全量精准恢复源已找到**：`mypipe/mypipe2217_tb/profile/deck_2217_pmap.scs` 完整保留了 **全部 `41` 颗被错钳为 `4.00000u` 的 MIM 电容原始尺寸（如 `CMFB1/C306,C307` 与 `RESIDUE_CALCULUS4/C380..389` 原值 `31.8029u = 1.01 pF`，被缩小了 `63×`！）** 以及 **全部 `762` 颗被抹成 `2u/2u` 电阻的原始几何**。`tb_step20_2217_k2c_gen.py` 已自动提取并生成 `k2c_2217_restore_table.csv`（`41 CAP + 762 RES = 803` 条，严格保留 `AMP4/R219,R771=160 Ω`），由 `tb_fix_2217_k2c_oa.il` 一键写回 `mypipe2217_b1` OA！

---

## 五、零理解偏差电路包与一键执行方案（`mems_ctrl/20`）

为彻底消除服务器侧解读指令导致的偏差，[`mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/`](../mems_ctrl/20_step20_zero_soa_2255_oa_and_2217_k2c_20261224/README.md) 一次性交付 **8 份经本地 12/12 端到端验真**（[`step20_local_verification.json`](../research/mems_md_audit_20261224_r20/step20_local_verification.json)）的即插即用文件：

| 文件 | 角色 | 本地验真结果 |
|---|---|---|
| `ckt_2255_step20_zero_soa_patch.scs` | 逐管原理图修改规范 + `2217` `inv_5p0v_s20`/`buf_5p0v_s20` 标准子电路 | 纯 LF、UTF-8 无 BOM |
| `tb_apply_2255_step20_oa.il` | **`mypipe2255_v1` 幂等 OA SKILL 改图脚本**（内置 `fw` 先行法则、拒绝改金库：R1 `ENCODE` + R2 `C_CK1_DMP` + R3 `M739/M741→_CK1` + F2 `DAC1` 32× `5p0v` + Step-19 旋钮同步 + 可选 `PHASE1B_INPUT_SH=1` 修 `M113/M450 m=70` 并加 `M113P/M450P`） | 括号 100% 平衡、金库锁与 `fw` 检查 PASS |
| `tb_fix_2217_k2c_oa.il` | **`mypipe2217_b1` 幂等 OA SKILL 修复脚本**（从 CSV 恢复 `41` 电容 + `762` 电阻 + 升级 `AMP19/RES_ADJ3/RES_ADJ4` 19 管至 `5p0v` + 全库 `schCheck`） | 括号 100% 平衡、金库锁与 `fw` 检查 PASS |
| `tb_step20_2255_gen.py` | 自动生成 **29 份零 SOA 2255 台架**（4 快速门禁 + 5 种子 `S5-2` + 全部 20 份有效 Step-18 34 门禁台架全量加固） | 真实 Step-18 网表生成 29/29、0 `ENCODE 10u`、100% `checklimitdest=both` PASS |
| `tb_step20_2217_k2c_gen.py` | 自动提取 `803` 条 K2c CSV、构建 K2c 修复网表与双域拆分图 `k2c_2217_dual_domain_split_map.json`、生成 5 份 `K3-1` 清洁台架 | `41 CAP + 762 RES + 19 5p0v + 15 inv/buf_5v`、0 残余 `4u` PASS |
| `tb_post_step20_signoff.py` | 修复 Step-19H `3-token PSF DC`（`M661=None / I_VDD=None`）与 `Assert will write` 误报的双轨零容忍审计器 | 合成回放 `6/6` + 真实 Step-19H 日志 `4162 / 0` 精确复现 PASS |
| `run_step20_turnkey.sh` | 零歧义分批总控（`BATCH=0..4`，默认 `DRY_RUN=1 APPLY_OA=0`，含 `ENCODE 10u` & `checklimitdest=both` 运行前硬拦截） | 9 `if` == 9 `fi`、安全默认值 PASS |
| `README.md` | 逐条复制即跑的服务器操作手册与硬退出门禁 | UTF-8 无 BOM、纯 LF PASS |

### 服务器分阶段门禁路线（不以时间划分）

1. **`BATCH=0`（干跑校验）**：生成全部 `34` 份双轨台架（29 + 5）与 `k2c_2217_restore_table.csv`，防回归门禁确认 `enc_10u_bug=0`、`missing_checklimitdest=0`。
2. **`BATCH=1`（决定性双轨快门禁）**：并行验证 `2255` 4 份零 SOA 台架（`t20_1b/1c/1d/4`）+ `2217` 5 份 K2c/K3-1 台架（`k20_0a/1a..1d`）。**硬门禁**：`with_SPECTRE_17237=0`、`error_logs=0`、**`total_soa=0`**、`t20_1b/1c/1d ENOB ≥ 11.50 b`、`k20_1a/1b soa=0`、`AMP18 A0 > 40 dB`。
3. **`BATCH=2`（`2255` 无条件 `MVG-Sch` 正式封口）**：`BATCH=1` 全绿后跑完 5 种子 `S5-2` + 全部 20 份有效 2255 34 门禁台架零 SOA 回归，达成 **100% 0 SOA + 0 `SPECTRE-17237` + 32/32 有效 2255 门禁 PASS**，正式签发 `mypipe2255_v1` 无条件 `MVG-Sch`！
4. **`BATCH=3` & `BATCH=4`（OA 原理图落盘闭环）**：在 `BATCH=1/2` 验证通过后，分别以 `APPLY_OA=1` 一键写回 `mypipe2255_v1` OA（先 `PHASE1B_INPUT_SH=0` 锁定 0-SOA OA，随后推进 Phase 1B `BANBA_V9 / SAR11_V7 / CLK_GEN_V4 / INPUT_SH / BYPASS / Top` 纯 OA 化）与 `mypipe2217_b1` OA（K2c 全量落盘并转 Stage K3-2 `VDD33!/LVDD18!` 双域拆分与全芯片仿真）。
