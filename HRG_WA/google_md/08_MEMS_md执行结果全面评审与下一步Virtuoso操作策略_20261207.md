# `MEMS_md` 本次 Virtuoso 执行结果全面评审与下一步操作策略

> **文档编号**：`google_md/08` · **日期**：`2026-12-07`
> **评审对象**：`G:\HRG_WA\MEMS_md\` 全量执行产出，包括：
> - 台架基础设施与 Step-0 审计包：`document/tb/`（`REPORT.md`、`README.md`、`tb_util.il`、`tb_probe.il`、`tb_audit.il`、`tb_audit_report.py`、`tb_lint.py`、`tb_run.sh`、`tb_bootstrap.il`、`results/aud2217_*.csv`、`aud2255_*.csv`、`rep2217.txt`、`rep2255.txt`、`tb_probe_dump.csv`）及测试库 `tb_pipe180/`；
> - Phase 0 迁移脚本与真实 Spectre 顶层网表：`document/mypipe2217_project/document/`（`PHASE0_REPORT.md`、`WP_A_README.md`、`netlist_2217_top.scs` 1.28 MB、`migrate_devices.il`、`restore_mos_params_all.il`、`restore_res_params_all.il`、`restore_cap_params_all.il`、`fix_global_nlaction.il`、`fix_2255_float_terminals.il`、`make_soa_tb.py`、`soa_smoke.scs`）、`document/mypipe2255_project/document/`（`netlist_2255_top.scs` 206 KB）及 `document/repoint/REPOINT_STATUS.md`。
> **上游对标基准**：[`06` 号报告](06_基于my2217与my2255的路线研判_前沿创新_全管公式推导与Virtuoso仿真计划_20261204.md) · [`codex_md/64`](../codex_md/64_mypipe审计复核与校准验证_20261130.md) · [`codex_md/2217_2255_Virtuoso_Phase1电学仿真执行计划_20261202.md`](../codex_md/2217_2255_Virtuoso_Phase1电学仿真执行计划_20261202.md) · [`DSH_md/44`](../DSH_md/44_Phase0结构收口与Phase1电学仿真准入_20261202.md)
> **独立取证脚本与机读证据**：[`audit_mems_md.ps1`](../research/mems_md_audit_20261207/audit_mems_md.ps1) · [`mems_md_forensic_audit.json`](../research/mems_md_audit_20261207/mems_md_forensic_audit.json)

---

## 0. 一页纸评审总判定（Executive Verdict）

| 评审维度 | 综合评级 | 核心结论 |
|---|---|---|
| **① Headless Virtuoso 台架工程基础设施**（`tb_pipe180` + 8 脚本） | **A-（通过，需修 3 处小 Bug）** | 非常扎实：踩平了 IC6.1.8/DBH OA 的 14 个真机深坑（`tbReopen` 暴露 `instTerms`、`dbReplaceProp` 绕开 CDF SIGSEGV、清空视图替代 `ddDeleteObj`、`*.cdslck*` 深清理、`LD_LIBRARY_PATH=` 救活 `sqlite3` 等），探针 `TB_STAGE=1..4,9` 全绿，对原 DUT **零修改、零锁残留**，且诚实标明了“尚未产生任何电学仿真波形”的证据边界。 |
| **② Step-0 审计准确性**（`REPORT.md` + `tb_audit_report.py`） | **B-（表层精准，深层漏雷）** | 逐位复现了 `06` 号报告的核心电阻（`R219=593.1 Ω`、`R70=495.2 Ω`、`R67/R90=440.2 Ω`、`R236=869.0 Ω`）与 28+11 条 1-hop 跨氧层边，并纠正了 `my2255/Top` 实例号映射（`U3→U8`，`U6=PAD_AIN_P`）。但因**只扫了 CSV 表层而未穿透两份真实 `.scs` 网表**，漏检了 4 项 P0 级电路瘫痪缺陷与 4 项 P1 级严重失真缺陷！ |
| **③ 当前 DUT 电学仿真就绪度**（`mypipe2217` / `mypipe2255`） | **❌ 阻塞（严禁直接跑仿真）** | **立即叫停 `README.md §6` 计划第一个建的 `tb_2217_shbias`！** 实查 `netlist_2217_top.scs` 发现：`fix_global_nlaction.il` 已导致 `mypipe2217` **`91.7%`（`211/230`）子电路彻底断电、`51.7%` 彻底断地**（`SH_BIAS` 全部 PMOS 源极悬空为 `net61/net58/net55...`）；两库 **`100.0%`（`541/541`）MIM 电容全被清空为 `1.00 pF`**；**`100.0%`（`6,273/6,273`）MOS 的 `B/ISO/SUB` 全悬空（累计 `17,803` 个孤立浮空节点）且 `ad/as/pd/ps` 全部冻结在默认 `4.8p/20.96u`**；**`84.7%/80.6%` 5 V 管非法使用 $L=0.35\text{ µm} < L_{\min}(0.50\text{ µm})$**！ |
| **④ 下一步 Virtuoso 战略转向** | **先克隆止血 → `2255` 抢跑首通 → `2217` 复电点亮** | 保持原始 `mypipe2217/mypipe2255` 只读不动，克隆工作库 **`mypipe2255_v1`**（主战）与 **`mypipe2217_b1/b2`**；先落“五把手术刀”SKILL 脚本清零全部 P0/P1，再**跳过 `tb_2217_shbias`，改以 `tb_2255_ref` → `tb_2255_sha` → `tb_2255_stage1` 夺取首个 Spectre 真机绿灯**！ |

---

## 1. 本次 `MEMS_md` 执行亮点与已验证成果评审

客观讲，本次在 Linux Virtuoso 真机环境推进的 `document/tb/` 基础设施工作质量很高，真正解决了无界面批量驱动 IC6.1.8 + DBH `1830an18ba` 的工程瓶颈，以下 **5 项成果**值得直接保留并复用：

1. **沉淀了一套可直接量产的无界面 Virtuoso/SKILL 防崩底座**：
   - `tb_run.sh` 统一封装 `/tmp/cdsenv.sh`、递归清理 `*.cdslck*`、强制前置 `tb_lint.py` 括号/顶层表平衡门禁与崩溃现场 `/tmp/tb_trace.log`；
   - `tb_util.il` 固化了 `tbReopen`（解决新创实例 `instTerms == nil` 必须 save+close+reopen 才能连线的 OA 机制）、`dbReplaceProp` 优先写入（规避 `cdfGetInstCDF` 类型不匹配 SIGSEGV）、清空对象替代 `ddDeleteObj` 防崩、`analogLib/gnd` 真实端子名 `gnd!` 与原生 `dbCreateTerm/dbCreatePin` 绕开 `ALIB` 无视图引脚符号；
   - 解决了 `LD_LIBRARY_PATH=` 清空以恢复系统 Python `sqlite3` 读取 Spectre `.sqldb` 的环境冲突。
2. **严格的只读零污染纪律**：
   - 本轮建台与审计全程以 `"r"` 只读打开 `mypipe2217/mypipe2255`，`find -newermt` 实证修改文件数为 `0`，无残留 `.cdslck`，`cds.lib` 仅安全追加 `DEFINE tb_pipe180`。
3. **诚实、克制的证据边界意识**：
   - `REPORT.md §0.5` 明确区分了“已完成（建台探针 + 结构审计 + 器件级 SOA smoke）”与“未完成（任何子电路/顶层 dcOp/tran/STB/FFT 波形）”，没有把“能出网表”夸大为“仿真通过”。
4. **精准落地并扩充了 `06` 号报告的 Trap 审计清单**：
   - 实测阻值与 `06` 号报告逐位吻合：`mypipe2217/AMP4/R219, R771 = 593.1 Ω`（`m=17`）、`mypipe2255/SHA/R70 = 495.2 Ω`（`m=16`）、`R67, R90 = 440.2 Ω`（`m=18`）、`AMPLIFIER1/R236 = 869.0 Ω`（`m=14`）；
   - 新补查出 `mypipe2217` 中 `06` 号未列出的 5 组跨氧层直连（`PGA(5V)→RES_25/VBIAS_7`、`REGULATOR(5V)→RES_ADJ4`、`VREF_GEN(5V)→RES_ADJ1/2`、后级 1.8 V 级→`VCM_GEN/BOOTSTRAP2`、`FIRST_STAGE(5V)→CLK_BUF_1/SWITCH_1/RESIDUE_CALCULUS1/AMP18`）。
5. **纠正了一处早期文档的顶层实例编号误读**：
   - 经 `aud2255_parts.csv` 核实：`mypipe2255/Top` 中第 2 级终端 Flash 的真实实例名是 **`U8`（`PIPELINED_ADC_STAGE2`）**，而 **`U6` 实际是 `PAD_AIN_P`**（`U1 = INPUT_SH`、`U2 = FLEXIBLE_REFERENCE`、`U3 = PIPELINED_ADC_STAGE1`、`U5 = PAD_AIN_N`、`U7 = BYPASS`）。后续顶层 deck 与 `my2255-Hybrid` 替换后端时，应替换 **`U8`** 而非 `U6`。

---

## 2. 深度穿透审计首次查明的 8 项致命/高危隐患（`REPORT.md` 未察觉的真雷）

`MEMS_md` 的 `tb_audit.il` 仅统计了原理图 CSV 的顶层表象，未对已导出的真实 Spectre 顶层网表（`netlist_2217_top.scs` 1.28 MB 与 `netlist_2255_top.scs` 206 KB）及 Phase 0 迁移脚本逐行穿透审计。本评审编写 [`audit_mems_md.ps1`](../research/mems_md_audit_20261207/audit_mems_md.ps1) 对两份真实网表与全部迁移/建台脚本做了全量机读核查（完整证据见 [`mems_md_forensic_audit.json`](../research/mems_md_audit_20261207/mems_md_forensic_audit.json)），查出 **4 项 P0 级必死阻断缺陷** 与 **4 项 P1 级严重失真/代码缺陷**：

### 总览表：8 项隐患量化核验清单

| 编号 | 级别 | 隐患定性 | `mypipe2255` 实测数据 | `mypipe2217` 实测数据 | 直接后果 |
|---|:---:|---|---|---|---|
| **P0-1** | 🔴 **P0** | **`fix_global_nlaction.il` 导致 `2217` 全片断电断地** | `global 0 VDD2! GND1! VDD1! P! G!`；仅 `13/75`（`17.3%`）纯开关/无源子块无 VDD | `global 0 G!`；**`211/230`（`91.7%`）MOS 子块无 VDD/P**，**`119/230`（`51.7%`）无 GND/G!**，**`109/230`（`47.4%`）电源和地全失！** | **`README.md §6` 的 `tb_2217_shbias` 上电即死！** 即使在 deck 写 `global VDD P` 也完全无效，因为器件源极连的是匿名浮空网 `net61/net58/...`！ |
| **P0-2** | 🔴 **P0** | **`restore_cap_params_all.il` 漏读 `s` 参数导致 100% MIM 电容清零至 `1 pF`** | **`109 / 109`（`100.0%`）** 总容值落在 **`1.0074–1.1332 pF`**（`75` 颗精准 `31.8029u` + `34` 颗 `1pF/m`） | **`432 / 432`（`100.0%`）** 总容值落在 **`1.0074–1.1360 pF`**（`265` 颗精准 `31.8029u` + `167` 颗 `1pF/m`） | **两库 541 颗电容无一幸免！** `C72/C275` (`7.3 pF`) 缩水 `7.3×`；`SH_CALIBRATION2` (`28.6 fF`) 暴涨 `35×`；`DAC1 / RESIDUE_CALCULUS1` 全部权重比彻底毁坏！ |
| **P0-3** | 🔴 **P0** | **100% MOS `B/ISO/SUB` 悬空（`17,803` 浮空节点）+ `fix_2255_float_terminals.il` 物理短接错误** | **`732 / 732`（`100.0%`）** 悬空；**`1,970` 个度-1 浮空自动网**横跨 77 子块 | **`5,541 / 5,541`（`100.0%`）** 悬空；**`15,833` 个度-1 浮空自动网**横跨 248 子块 | **直接解释了 `WP_A_README.md` 的 `48.8 fs` Jacobian 零对角崩溃与 20 分钟 DC 超时！** 且把 `ISO/SUB` 错短到 `S` 违反 DNW 器件物理！ |
| **P0-4** | 🔴 **P0** | **超 80% 5 V 厚氧管非法工作在 $L=0.35\text{ µm} < L_{\min}(0.50\text{ µm})$** | **`160 / 189`（`84.7%`）** 跨 13 子块（`BOOTSTRAP1=42`, `INPUT_SH=40`, `BOOTSTRAP=24`, `DIFF_AMP=15`, `SHA=12`, `BANDGAP=8`） | **`370 / 459`（`80.6%`）** 跨 24 子块（`SH_CALIBRATION2=38`, `SH_BIAS=38`, `SCK_BOOTSTRAP=34`, `VCM_GEN=86`） | 超出 DBH `5p0v` BSIM4 模型 bin 边界，产生虚假穿通电流、错误 $V_{\text{th}}$ 与失真 SOA 报警。 |
| **P1-1** | 🟠 **P1** | **100% MOS 扩散寄生 `ad/as/pd/ps` 全部冻结在默认值 `4.8p / 20.96u`** | **`732 / 732`（`100.0%`）** 全部为 `ad=4.8p as=4.8p pd=20.96u ps=20.96u` | **`5,541 / 5,541`（`100.0%`）** 全部为 `ad=4.8p as=4.8p pd=20.96u ps=20.96u` | 未触发 DBH CDF callback：`0.7 µm` 小管被强塞 **`14×` 虚假结电容**、`25 µm` 大管低估 `2.5×`，所有 AC/STB/建立时间仿真严重失真！ |
| **P1-2** | 🟠 **P1** | **100% `DLIB` 数字标准单元未恢复尺寸，卡死在 `W=10 µm / L=180 nm`** | **`37 / 37` DLIB 子块（`102 / 102` MOS）** 全员 `width=(10u) length=180n` | **`48 / 48` DLIB 子块（`148 / 148` MOS）** 全员 `width=(10u) length=180n` | 逻辑门功耗暴涨、$W_p/W_n = 1:1$ 翻转阈值偏移、非交叠时钟死区与建立时间被扭曲。 |
| **P1-3** | 🟠 **P1** | **`tb_audit_report.py` 双盲区：漏扫 0-MOS 包装层 + MIM 漏乘 `* m`** | 漏报 `Top` 包装混氧；`BYPASS` 真实 `24.06 pF` 误报 `2.59 pF`；**实锤 `1.8 V` 与 `5 V` 子块共挂同一 `VDD2!` 轨** | 漏报 **`S_H_AMP` / `IBIAS_ADJ` / `SH_CLK_GEN`** 3 个关键包装层 + 6 条间接跨域边；`RESIDUE_CALCULUS2` `47.73 pF` 误报 `21.99 pF` | 掩盖了最核心的 `SH_AMP → S_H_AMP → SH_CMFB(5V)/AMP4,5(1.8V)` 冲突，且令用户误以为 `REPORT.md §5.6` 容值可靠。 |
| **P1-4** | 🟠 **P1** | **`tb_util.il` 3 处代码 Bug + `README.md §6` 首台架 1.8 V 供电误配** | 影响所有即将新建的 V1 台架 | `tb_2217_shbias` 给 `5p0v` 管堆叠的 `SH_BIAS` 仅喂 `VVDD=1.8 V` + `10 µA` | `tbSet` 成功反回 `nil`、`tbVdc/tbIdc/...` 建实例时连线静默丢失、`tbIpulse` 参数名错写 `val0/val1`；`SH_BIAS` 即使通电在 1.8 V 下也死机！ |

---

### 2.1 [P0-1 · 灾难级] `mypipe2217` 91.7% 断电、51.7% 断地（`SH_BIAS` 现场铁证）

**物理根因**：对比 `fix_global_nlaction.il`（第 17–20 行）与两份顶层 Spectre 网表即刻水落石出：
- 在原厂 `LTC2255` 原理图中，连接电源符号的导线本身带有全局网络名（`VDD2!`、`VDD1!`、`P!`、`GND1!`、`G!`），因此将 `mypipe2255_ALIB/{P,G,VDD1,VDD2,GND1}` 设为 `nlAction="ignore"` 后，导线依然保留了 `VDD2! / GND1! / P! / G!` 全局名（`netlist_2255_top.scs` 第 7 行：`global 0 VDD2! GND1! VDD1! P! G!`）。
- **但在 `LTC2217` 原理图中，大量连接 `P / VDD / GND / G` 电源符号的导线是未命名的匿名线！** 原本全靠 `ALIB` 电源符号内部的全局终端将其归并到电源网；`fix_global_nlaction.il` 把 `mypipe2217_ALIB/{P,GND,VDD,G}` 标成 `nlAction="ignore"` 后，网表器在出网表时把这四个符号**直接删掉了**！结果 `netlist_2217_top.scs` 第 7 行只剩 `global 0 G!`，`VDD`、`P`、`GND` 从顶层彻底消失，230 个含 MOS 子电路中有 **211 个（`91.7%`）丢失电源、119 个（`51.7%`）丢失地、109 个（`47.4%`）电源和地全部变成孤立匿名网**！

**真实网表铁证（`netlist_2217_top.scs` 节选，已存入 `mems_md_forensic_audit.json`）**：

```spectre
// 1. README.md §6 计划第一个建台仿真的 SH_BIAS —— 全部 PMOS 源极断电为各自孤立的 net61/net58/net55！
M1    (net92 net92 net61 net093 net092) pch_svt_iso_5p0v length=1.50u width=(24.85u) multi=1 m=24 ad=4.8p as=4.8p ...
M702  (net191 VBPO1 net58 net095 net094) pch_svt_iso_5p0v length=0.35u width=(0.70u)  multi=1 m=17 ad=4.8p as=4.8p ...
M1446 (_BIAS_EN BIAS_EN net55 net097 net096) pch_svt_iso_5p0v length=0.35u width=(0.90u) multi=1 m=1 ad=4.8p as=4.8p ...

// 2. 核心运放 AMP4 —— 全部 NMOS 源极与偏置管接地变成孤立的 net11/net9，且无 VDD！
M1404 (net024 IBNI net11 net029 net030 net031) nch_svt_iso_1p8v length=0.35u width=(24.55u) multi=1 m=64 ...
M20   (net017 net017 net9 net032 net033 net034) nch_svt_iso_1p8v length=0.35u width=(19.60u) multi=1 m=1 ...

// 3. 标准数字反相器 inv_s0_1 —— PMOS 源极悬空在 net7，彻底没有 VDD！
M2 (ZN I G!   net07 net08 net09) nch_svt_iso_1p8v length=180n width=(10u) multi=1 m=1 ...
M1 (ZN I net7 net011 net010)     pch_svt_iso_1p8v length=180n width=(10u) multi=1 m=1 ...
```

> **为什么 `README.md §6` 提示“在 deck 加 `global 0 G! P VDD GND G`”救不了它？**
> 因为 `SH_BIAS` 内部器件源极连的是互不相连的 **`net61`、`net58`、`net55`、`net52`、`net49`、`net46`、`net43`、`net37`**，网表里根本就不存在叫 `VDD` 或 `P` 的节点！在顶层 deck 声明再多 `global` 也无法把 `net61` 接回 `VP`！

---

### 2.2 [P0-2 · 灾难级] 100.0% MIM 电容（541 / 541）被抹除为 `~1.00 pF`

`REPORT.md §0.4`（D4/D5）和 `§5.6` 误以为只是“2255 部分无 `c/w/l` 的 `pipcap` 落了 1 pF”，并把 `RESIDUE_CALCULUS1 = 67.35 pF`、`DAC1 = 32.36 pF` 当作真实参考容量。本评审对 `aud2255_parts.csv`（109 颗）和 `aud2217_parts.csv`（432 颗）逐颗还原总容值 $C_{\text{tot}} = m \cdot [C_a W L + 2 C_f (W+L)]$，结果令人震惊：

- **`mypipe2255`**：**`109 / 109`（`100.0%`）** 的 MIM 电容 $C_{\text{tot}} \in [1.0074,\ 1.1332]\text{ pF}$！其中 `75` 颗是原封不动的 `31.8029u × 31.8029u`（`m=1`），其余 `34` 颗（`m > 1`）按 `1 pF / m` 切分后乘回 `m` 依然等于 `1.01–1.13 pF`！
- **`mypipe2217`**：**`432 / 432`（`100.0%`）** 的 MIM 电容 $C_{\text{tot}} \in [1.0074,\ 1.1360]\text{ pF}$！其中 `265` 颗是精确 `31.8029u × 31.8029u`（`m=1`），其余 `167` 颗（`m > 1`）同样全是 `1 pF / m`！

**双层脚本根因（定位至精确代码行）**：
1. `restore_cap_params_all.il` 第 76–84 行只查 `getVal(oi "c")`，**从未读取原厂 `ALIB/pipcap` 真正存容值的面积属性 `s`（例如 `SH_AMP/C72` 的 `s=6601.81u` = `7.26 pF`、`SH_CALIBRATION2` 单元的 `s=25.97u` = `28.6 fF`、`CMFB/C27` 的 `s=61.98u` = `68.2 fF`）**，于是 541 颗电容 100% 读到 `c = nil`，全部跌进第 82 行保底分支 `when(!c || c <= 0 c = 1e-12)`，再被第 84 行 `c = c / m` 强行捏成 `1 pF`！
2. `restore_cap_params_all.il` 第 94 行解正方形边长方程写错周长项：将正方形总周长 $4s$ 误写成 $2s$（`ca*s^2 + 2*cf*s = c`，正确应为 $C_a s^2 + 4 C_f s = C$），导致算出的 `31.8029u` 在 `m=1` 时多出 `0.74%`（`1.0074 pF`），在 `m=16` 小电容时多出高达 `13.6%`！
3. `tb_audit_report.py` 第 124 行汇总单元总电容时**漏乘并发倍数 `m`**，导致 `REPORT.md §5.6` 对多并联单元给出严重错估：

| 单元（`m>1` 典型受灾区） | 真实网表总容（含 `* m`，已全毁为 `N × 1 pF`） | `REPORT.md §5.6` 漏乘 `m` 误报值 | 真实设计物理容值（`06` 号核定） |
|---|---:|---:|---|
| `mypipe2255/BYPASS` | `24.06 pF` | `2.59 pF`（少报 **9.3×**） | 片上去耦阵列（须回读原 `s=`） |
| `mypipe2255/DAC1` | `35.41 pF`（35 颗全 `1 pF`！） | `32.36 pF` | 4-bit MDAC 精确单位电容阵（`C_s1 = 6.0 pF`） |
| `mypipe2217/RESIDUE_CALCULUS1` | `72.72 pF`（66 颗全 `1 pF`！） | `67.35 pF` | 16-bit 首级精确电容比阵（B2：`8.0 pF / 2.75 pF`） |
| `mypipe2217/RESIDUE_CALCULUS2` | `47.73 pF` | `21.99 pF`（少报 **2.2×**） | 第 2 级缩放 MDAC 阵列 |
| `mypipe2217/SH_CALIBRATION2` | `17.33 pF` | `6.54 pF`（少报 **2.6×**） | 5-bit 二进制修调阵（单元 **`28.6 fF`**，现暴涨 **35×**！） |
| `mypipe2217/SH_AMP` (`C72/C275`) | `1.01 pF`（每颗） | `12.09 pF`（12 颗合计） | 原采样电容 **`7.3 pF`**（现缩水 **7.3×**！） |

> **关键结论**：**D4 / D5 根本不需要“抽检”——两库 541 颗 MIM 电容已 100% 损坏，必须立即通过读取源库 `LTC2217/LTC2255` 的 `s` 属性（结合 `06` 号目标值）全量重建！**

---

### 2.3 [P0-3 · 灾难级] 100.0% MOS 的 `B/ISO/SUB` 悬空（17,803 浮空节点）+ 物理错误的短接脚本

实测两份顶层网表发现：
- `netlist_2255_top.scs`：**`732 / 732`（`100.0%`）MOS 的 `B/ISO/SUB` 全部连在独立生成的 `net1, net2, net3...` 上，共产生 `1,970` 个度为 1（全电路再无第二端连接）的真浮空节点，横跨 77 个子块！** 甚至 `PHASE0_REPORT.md` 声称已修的 `PIPELINED_ADC_STAGE1/M133` 在网表里依然是 `M133 (VCM GND1! GND1! net1 net2 net3)`（说明 `netlist_2255_top.scs` 是在修补之前导出的旧快照，或者修改未覆盖 `DLIB` 和 `2217`）。
- `netlist_2217_top.scs`：**`5,541 / 5,541`（`100.0%`）MOS 的 `B/ISO/SUB` 全部浮空，累计 `15,833` 个度-1 真浮空节点，横跨 248 个子块！**

这正是 `WP_A_README.md` 记录“Spectre 在 `48.8 fs` 报 `Zero diagonal found in Jacobian`、DC 20 分钟超时”的**第一直接元凶**！

**更危险的是：`fix_2255_float_terminals.il`（第 17–25 行）的修补策略在半导体物理上是错误的，绝不可推广到 `2217` 或保留在 `2255`！**
查看其源码：
```skill
when( member( it~>term~>name '( "B" "ISO" "SUB" ) )
  ...
  it~>net = snet )   ;; <--- 致命错误！把 B、ISO、SUB 三个完全不同物理层的引脚全短到了源极 S！
```
在 DBH `1830an18ba` 深 N 阱（DNW）工艺中：
- **6 端 NMOS（`nch_svt_iso_1p8v / 5p0v`，引脚序 `D G S B ISO SUB`）**：
  - **`B`（内部隔离 P-well）**：普通管接 **`GND`（`GND1! / G!`）**；仅自举主采样开关（`M450 / M1288`）或特殊隔离管才允许局部接 `S`；
  - **`ISO`（深 N 阱 Deep N-well 环）**：**必须接本电压域最高正电源 `VDD_domain`（`1.8 V` 或 `3.3 V / 5.0 V`）**以保证 `P-well / DNW` 与 `P-sub / DNW` 两个 PN 结全程反偏！若按旧脚本短接到 `S = GND` 或摆动源极，一旦 $V_B > V_{\text{ISO}} + 0.6\text{ V}$ 即刻触发 **DNW 正偏大电流与闩锁（Latch-up）**！
  - **`SUB`（整片晶圆公共 P-substrate）**：**全芯片物理上只有一块硅衬底，必须无条件死接全局最低地 `0 / GND`（`GND1! / G!`）**！把它接到任意摆动节点 `S` 或 `VDD` 上在流片物理上是绝对非法的，且会在不同器件间引入虚假衬底电容/二极管路径！
- **5 端 PMOS（`pch_svt_iso_1p8v / 5p0v`，引脚序 `D G S B SUB`）**：
  - **`B`（N-well）**：普通管接 **`VDD_domain`**（仅需消除体效应的共源共栅/源随管允许局部接 `S`）；
  - **`SUB`（晶圆 P-substrate）**：**同样必须无条件死接全局 `0 / GND`**！旧脚本把 PMOS 的 `SUB` 短到源极 `S = VDD`，相当于把整个 P 衬底拉到 `1.8 V / 5.0 V`，令 `N-well / P-sub` 零偏甚至正偏！

---

### 2.4 [P0-4 · 高危] 84.7%（`2255`）与 80.6%（`2217`）5 V 管非法使用 $L = 0.35\text{ µm} < L_{\min}$

`restore_mos_params_all.il` 将原 0.35 µm 工艺的 `l=0.35u` 原封不动抄进了 DBH `nch/pch_svt_iso_5p0v`（该厚氧管模型最小合法沟长为 **$L_{\min} = 0.50\text{ µm}$**，见 `soa_smoke.scs`），造成：
- **`mypipe2255`**：**`160 / 189`（`84.7%`）** 的 5 V 管沟长非法（重灾区：`BOOTSTRAP1=42`, `INPUT_SH=40`, `BOOTSTRAP=24`, `DIFF_AMP=15`, `SHA=12`, `BANDGAP=8`）；
- **`mypipe2217`**：**`370 / 459`（`80.6%`）** 的 5 V 管沟长非法（重灾区：`SH_CALIBRATION2=38`, `SH_BIAS=38`, `SCK_BOOTSTRAP=34`, `VCM_GEN1..4=86`, `BOOTSTRAP1/2=46`, `HCK_BOOTSTRAP*=46`）。

在 Spectre 中跑 $L < L_{\min}$ 的厚氧管会落到 BSIM4 外推区，轻则跨导/输出阻抗失真与虚假短沟道穿通，重则导致 DC 收敛振荡。**凡保留为 `5p0v` 的器件，必须严格钳位 $L \ge 0.50\text{ µm}$（模拟电流源/镜像建议 $0.70–1.50\text{ µm}$）；凡迁回 `1p8v` 的器件，按 `06` 号表重定标 $L \in [0.18, 0.70]\text{ µm}$。**

---

### 2.5 [P1-1 · 严重失真] 100.0% MOS 的扩散区寄生 `ad/as/pd/ps` 全部冻结在默认值

穿透检查真实网表参数行发现了一个**之前所有文档都未注意到的全芯片隐蔽大坑**：
- **`mypipe2255`**：**`732 / 732`（`100.0%`）** MOS 的网表行全部带着相同的 `ad=4.8p as=4.8p pd=20.96u ps=20.96u`；
- **`mypipe2217`**：**`5,541 / 5,541`（`100.0%`）** MOS 同样 **100.0%** 冻结在 `ad=4.8p as=4.8p pd=20.96u ps=20.96u`！

数值反推一眼看穿成因：$10\text{ µm} \times 0.48\text{ µm} = 4.8\text{ pF}\cdot\text{µm}^2$（实为 `4.8e-12 m² = 4.8 µm²`）、$2\times(10 + 0.48)\text{ µm} = 20.96\text{ µm}$ —— 这正是 DBH PDK 器件刚实例化时默认 `W = 10 µm` 的初始扩散面积/周长！因为 `restore_mos_params_all.il` 第 58–59 行直接写属性 `inst~>w = ow; inst~>fw = ow`，绕过了 DBH CDF callback，所以无论你把管宽改成 `0.70 µm` 还是 `24.85 µm`，Spectre 网表里的源漏结电容始终按 `10 µm` 算！
- **对小管（如 `0.70 µm` 比较器/开关/反相器）**：漏源结电容虚高 **`14.3×`**，直接拖慢时钟与锁存器再生时间；
- **对大管（如 `24.85 µm` 运放管）**：漏源结电容低估 **`2.5×`**，导致 AC/STB 相位裕量过于乐观！
- **修复极简**：在修复脚本里对每只 MOS 显式按实际单指宽 $W_f$ 和最小扩散延伸 $L_{\text{diff}} \approx 0.48\text{ µm}$ 同步回写 `ad / as / pd / ps`（或调用 PDK 的 CDF 刷新函数 `abInvokeCdfCallbacks` 安全重算），即可 100% 根治！

---

### 2.6 [P1-2 · 高危失真] 100.0% `DLIB` 数字标准单元未恢复尺寸（全员 `10u / 180n`）

`restore_mos_params_all.il` 仅跑了主库 `mypipe2217` 与 `mypipe2255`，漏跑了 `mypipe2217_DLIB` 与 `mypipe2255_DLIB`：
- 实测 **`mypipe2255` 全部 `37/37` 个 DLIB 子块（`102/102` MOS）**、**`mypipe2217` 全部 `48/48` 个 DLIB 子块（`148/148` MOS）** 均停留在 `width=(10u) length=180n m=1`；
- 这会造成全数字编码/时钟缓冲功耗暴涨 `5×–10×`、$W_p/W_n=1:1$ 逻辑门上下沿不对称，甚至破坏两相非交叠时钟（`CLK1/CLK2`）的死区裕量！必须对 `*_DLIB` 补跑一次尺寸恢复（按源库 `LTC2255_DLIB/LTC2217_DLIB` 映射，并将 `L` 按工艺等比缩放至 `0.18 µm`，维持 $W_p/W_n \approx 2:1$）。

---

### 2.7 [P1-3 · 审计盲区] `tb_audit_report.py` 1-hop 漏报与 `VDD2!` 共轨实锤

1. **漏报 3 个 0-MOS 关键结构包装层与 6 条间接跨域冲突**：`tb_audit_report.py` 第 69–82 行只检查“直接含 MOS 的父单元 → 直接含 MOS 的子单元”，完全放过了本身不含 MOS、但内部同时实例化 1.8 V 与 5 V 子块的“透明包装层”。[`audit_mems_md.ps1`](../research/mems_md_audit_20261207/audit_mems_md.ps1) 的递归闭包扫描补抓出以下关键冲突：
   - **`mypipe2217/S_H_AMP`** → `[AMP4(1.8V), AMP5(1.8V), CMFB(1.8V), SH_CMFB(5V)]`（`06` 号报告最核心的 5 V/1.8 V 互锁炸弹，却从 `rep2217.txt` 28 条冲突里隐身了！）
   - **`mypipe2217/IBIAS_ADJ`** → `[REGULATOR(MIX), IBIAS_3(1.8V), VBIAS_6(1.8V), ADJUSTABLE_CURRENT_SOURCE/SINK(1.8V)]`
   - **`mypipe2217/SH_CLK_GEN`** → `[RC_DELAY(1.8V), SCK/HCK/EQCK_BOOTSTRAP(5V)]`
   - 6 条父→包装层间接边：`SH_AMP(5V)→S_H_AMP / SH_CLK_GEN`、`REFERENCE_CIRCUIT(5V)→IBIAS_ADJ`、`FIRST_PIPELINED_ADC_STAGE(5V)→FIRST_STAGE_CALIBRATION / FLASH_ADC1 / ENCODE1`。
2. **真实网表 100% 实锤 `mypipe2255` 跨氧层单轨碰撞**：
   `mems_md_forensic_audit.json` 的 `key_subckt_rails` 证实：`AMP1/2/4/5 (1.8V)`、`AMPLIFIER1 (1.8V)`、`BIAS1/2 (1.8V)`、`CMFB (1.8V)` 与 `BANDGAP (5V)`、`DIFF_AMP (5V)`、`INPUT_SH (5V)`、`RANGE_SELECT (5V)`、`REF_BUF (5V)`、`BOOTSTRAP/BOOTSTRAP1 (5V)` **全部硬连在同一条全局网 `VDD2!` 上**！绝不是“可能分轨”，而是板上钉钉的同轨生死冲突！

---

### 2.8 [P1-4 · 工具隐患] `tb_util.il` 3 处代码 Bug 与 `README.md §6` 偏置误配

直接审读 [`tb_util.il`](file:///G:/HRG_WA/MEMS_md/document/tb/tb_util.il) 与 [`README.md §6`](file:///G:/HRG_WA/MEMS_md/document/tb/README.md#L135-L154) 查出 4 处立刻会绊脚的细节：

1. **`tbSet` 返回值写错括号层级（`tb_util.il` 第 70–83 行）**：
   ```skill
   unless(ok
     ...
   ok))))  ;; <--- ok 放在了 unless(ok ...) 体内！当 dbReplaceProp 成功(ok=t)时，unless 不执行，整个 tbSet 反而返回 nil！
   ```
   **修复**：将 `ok` 移出 `unless(...)` 之外作为 `let` 最后一个返回表达式。
2. **`tbVdc / tbIdc / tbVpulse / tbVsin / tbIpulse / tbCap / tbRes / tbGnd` 连线静默失效（`tb_util.il` 第 120–188 行）**：
   每个快捷构造函数都在新建实例后**立刻调用 `tbConns`**，而此时尚未 `tbReopen`，因此第 96 行 `defer = null(inst~>instTerms)` 为真，**所有连线都被静默丢弃（仅往 `/tmp/tb_trace.log` 打一句 `conn-deferred`）**！用户按 `README.md §6` 若不小心调用 `tbVdc(cv "VP" "P" "GND" 5.0)`，以为接好了线，其实 `VP` 两脚全悬空！
   **修复**：在 `tb_util.il` 中引入一个待连线队列全局变量 `tbPendingConns`，`tbConn` 遇到 `null(inst~>instTerms)` 时把 `(list inst~>name termName netName)` 压栈，并在 `tbReopen(cv)` 末尾自动遍历队列完成全部真实接线后清空！这样业务台架代码只需写一遍 `tbVdc(...)` + 一句 `cv = tbReopen(cv)`，彻底杜绝手工写两遍漏线！
3. **`tbIpulse` 属性名错误（`tb_util.il` 第 155–163 行）**：
   实例化的是 `analogLib/ipulse`，第 159 行却写了 `val0/val1`（那是 `analogLib/isource` 在 `type=pulse` 下的参数名）；`analogLib/ipulse` 对应的低/高电流参数名是 **`i1` / `i2`**（或改实例化 `analogLib/isource` 并加 `tbSet(inst "type" "pulse")`）。
4. **`README.md §6` `tb_2217_shbias` 的供电与电流设置物理不可行**：
   - `mypipe2217/SH_BIAS` 内部是 `5p0v` 管（$V_{\text{th}} \approx 0.75\text{ V}$）且有共源共栅/启动堆叠，即使修复了 P0-1 断电问题，在 **`VVDD = 1.8 V`** 下厚氧管也无法正常建立 4 路偏置电压（B2 方案需 `3.3 V`；B1 方案需先将 `SH_BIAS` 换成 `1p8v` 管）；
   - `SH_BIAS` 内部 `M1` 宽 `24.85 µm × m=24`（总宽 `596 µm`），只灌 `IIBN1/2 = 10 µA` 会把管子压入深亚阈值区，与设计电流（`~100–200 µA` 标称档）差 1 个数量级。

---

## 3. 对 `REPORT.md §0.4` 五项待决问题（D1–D5）的明确工程拍板

为让下一步 Virtuoso 操作零扯皮、零犹豫，在此对 `REPORT.md §0.4` 的 D1–D5 逐项下达**终审工程决议**：

| 决策项 | `REPORT.md` 原问题 | **终审工程拍板决议** |
|---|---|---|
| **D1（跨氧层 28+11 条 + 包装层）** | 逐条判定真冲突 vs 有意跨域 | **严格遵循 `06` 号报告双库分治定案，零妥协**：<br>① **`mypipe2255_v1`（主战 14-bit）**：**全内核统一 `1.8 V`（`VDD2!=VDD1!=P!=1.8 V`）**！把 `SHA`、`VCMFB1`、`FLEXIBLE_REFERENCE`、`REF_BUF`、`DIFF_AMP`、`BANDGAP`、`BG_AMP`、`RANGE_SELECT`、`INPUT_SH` 内部逻辑/非自举管全部改为 `1p8v`；**仅在 `PAD_AIN_P/N`、主采样开关 `M450` 及 `BOOTSTRAP / BOOTSTRAP1`（且预充限幅 `1.8 V`）保留 `5p0v`（且 $L \ge 0.50\text{ µm}$）**。11 条冲突瞬间清零至 0 条真冲突！<br>② **`mypipe2217_b1`（快速通核版）**：同上全核统一 `1.8 V`（仅自举开关留 `5p0v`），先把 5 级链路点亮。<br>③ **`mypipe2217_b2`（81 dB 旗舰版）**：拆出独立前端电源域 **`AVDD_H = 3.3 V`**（`SH_AMP` 含 `AMP4/AMP5/AMP2/AMP3/CMFB/SH_CMFB/SH_BIAS` + `REFERENCE_CIRCUIT` 全家族 + `FIRST_STAGE` 前端采样侧全用 `5p0v` 且 $L \ge 0.50\text{ µm}$），在 `RESIDUE_CALCULUS1` 电容阵电荷域实现 $g_1=2.909$ 缩放隔直，下游 `AMP18` 及第 2–5 级全用 `1.8 V` `1p8v`！ |
| **D2（电阻重定标）** | 退化/负载电阻 20× 暴涨 | **批准并立刻执行脚本重定标**：<br>① `mypipe2255_v1`：`SHA/{R70,R68,R67,R71,R90,R137} = 50 Ω`（`segW=10u, segL=1.0u, m=2`）；`AMPLIFIER1/{R236,R226} = 40 Ω`、`{R244..R247} = 80 Ω`；`AMP3/AMP4/BANDGAP` 偏置电阻按目标阻值缩减 `10×`（或直接校验原库 `res_poly` 方阻比，统一换算至设计阻值）。<br>② `mypipe2217_b1/b2`：`AMP4/{R219,R771} = 160 Ω (B1) / 110 Ω (B2)`；其余 >200 Ω 候选按“偏置分压保留、电流源退化/共源负载重定标”白名单批量处理。 |
| **D3（`Top` 无 symbol）** | 顶层台架做法 | **批准**：完全同意 `Top` 走 Spectre deck（`tb_deck.py`），不破坏性给 `Top` 硬塞 symbol。 |
| **D4 & D5（MIM 容值复核与抽检）** | 误以为局部 1 pF，拟靠抽检反查 | **否决“局部抽检”方案，升级为“全量源参数重建”**！本评审已证伪“局部默认”假设——**两库 541 颗 MIM 电容已 100.0% 归零为 1 pF**！必须编写 `fix_cap_from_s_param.il` 直接读取源库 `LTC2255/LTC2217` 的 `pipcap` 属性 `s`（面积 `µm²`，按原厂 `1.1 fF/µm²` 折算目标 $C_{\text{orig}}$），再按**修正后的精确正方形方程 $C_a s^2 + 4 C_f s = C_{\text{orig}} / m$** 重建全部 541 颗 `cap_mim_m3m4_1f`；并对关键电容（`C12=6.0 pF`、`C_boot=3.6 pF`、`C72/C275=7.3 pF`、`RESIDUE_CALCULUS1` 阵列）执行 `06` 号设计表定向覆盖！ |

---

## 4. 下一步操作 Virtuoso 的实战策略与可执行步骤

### 4.1 总体战略路线图（“安全克隆 → 五刀清雷 → `2255` 首通 → `2217` 复电”）

```mermaid
flowchart TD
    S0["原库冻结只读<br/>mypipe2255 / mypipe2217 (严禁直接修改)"] --> S1["Step A0: 库克隆隔离<br/>mypipe2255_v1 (主战) & mypipe2217_b1 (次战)"]
    S1 --> S2["Step A1-A5: 五把手术刀 SKILL/Python 一次性清零 P0+P1"]
    S2 --> G0{"Gate-0 机读门禁<br/>(复跑 audit_mems_md 级校验)<br/>0断电 · 0浮空 · 0非法L · 0归零MIM · 0冻结ad/as"}
    G0 -- "未通过" --> S2
    G0 -- "全绿 PASS" --> B1["Step B1 (Day 3): tb_2255_ref + tb_2255_bias1<br/>夺取首个 Spectre dcOp/tran/SOA 绿灯!"]
    B1 --> B2["Step B2 (Day 4): tb_2255_sha<br/>主环 + AMP4 + AMP3 三环 STB (A0>90dB, PM>60°)"]
    B2 --> B3["Step B3 (Day 5): tb_2255_boot & tb_2255_ish<br/>SOA 0违规 + M1 硬清零 (<0.05 LSB)"]
    B3 --> B4["Step B4 (Day 6-8): tb_2255_stage1<br/>65点残差特性 + M2 校准回注 MATLAB"]
    B4 --> B5["Step B5 (Day 9-11): mypipe2217_b1 复电点亮<br/>tb_2217_shbias(1.8V) -> tb_2217_shamp(R219扫参)"]
    B5 --> B6["Step B6 (Day 12-14): tb_deck.py + tb_sim.sh 自动化<br/>切入 my2255-Hybrid 11b SAR 与 my2217_b2 (3.3V)"]
```

**为什么必须调整 `REPORT.md §8` 的台架顺序？**
1. **`mypipe2255` 结构完好得多**：仅有 48 个主单元、`732` 只 MOS，且全局电源网（`VDD2! / VDD1! / P! / GND1! / G!`）天然连通，只需修掉体端/电容/氧层/电阻即可在 **48 小时内拿下首个 100% 真机 dcOp + STB + SOA 绿灯**，极大提振信心并验证 `tb_deck.py` / `tb_sim.sh` 整条仿真自动化流水线！
2. **`mypipe2217` 必须先做电源网复原手术**（修补 211 个断电子块），否则拿原 `mypipe2217` 建 `tb_2217_shbias` 只会陷入无穷的浮空矩阵奇异排错黑洞！

---

### 4.2 Phase A（第 1–2 天）：必须先落的“五把手术刀”修复方案

> **硬性前提（Step A0 — 安全克隆）**：
> 在 Virtuoso 中将 `mypipe2255` + `mypipe2255_DLIB` 克隆为 **`mypipe2255_v1`** + **`mypipe2255_v1_DLIB`**（在 `cds.lib` 中定义，并用已有 `repoint_v2.il` 把内部引用重指至 `*_v1`）；同理需要启动 `2217` 时克隆为 **`mypipe2217_b1`** + **`mypipe2217_b1_DLIB`**。**永远保留原始 `mypipe2217/mypipe2255` 作只读黄金快照！**

#### 手术刀 1：修补 `tb_util.il` 与 `tb_audit_report.py`（半小时完成）
- **`tb_util.il` 必改 3 处**：
  1. `tbSet`（L70–83）：将最终返回值 `ok` 移到 `unless(ok ...)` 外部；
  2. 引入全局延迟连线表 `tbPendingConns = nil`：当 `tbConn` 检测到 `null(inst~>instTerms)` 时将 `(list inst~>name termName netName)` 存入 `tbPendingConns`，在 `tbReopen(cv)` 末尾自动回放并调用 `tbConn` 落实全部连线；
  3. `tbIpulse`（L159）：改为 `tbSet(inst "i1" i1)`、`tbSet(inst "i2" i2)`（或实例化 `analogLib/isource` 并设 `type="pulse"`）。
- **`tb_audit_report.py` 必改 3 处**：
  1. 升级 Trap-1b 为**图传递闭包（递归展开所有 0-MOS 包装层）**，确保抓出 `S_H_AMP / IBIAS_ADJ / SH_CLK_GEN`；
  2. 第 124 行修正为 `c = (CA * w * l + 2.0 * CF * (w + l)) * mm`（乘上并行倍数 `m`）；
  3. 新增 **Trap-5（5 V 管 $L < 0.50\text{ µm}$ 检查）**、**Trap-6（MIM 1 pF 清零检测）** 与 **Trap-7（网表 `ad=4.8p` 冻结及度-1 浮空节点门禁）**。

#### 手术刀 2：`fix_body_iso_sub_correct.il`（物理合规地消灭 17,803 个浮空节点 + 同步刷新 `ad/as/pd/ps`）
按以下**绝对不可违背的 DNW 物理规则**同时处理主库与 `*_DLIB`：

| 器件类型 | `B`（局部阱） | `ISO`（深 N 阱） | `SUB`（晶圆 P 衬底） | 特例白名单（仅限） |
|---|---|---|---|---|
| `nch_svt_iso_1p8v` | 接本库地网（`2255`: `GND1!` / DLIB: `G!`；`2217`: `G!`） | 接本域正电源（`2255`: `VDD2!` / DLIB: `P!`；`2217`: `VDD!`） | **永远接全局地 `GND1!` / `G!`** | 无 |
| `nch_svt_iso_5p0v` | 默认接本库地网 | 接本域最高正电源（`2255_v1`: `VDD2!`；`2217_b2`: `AVDD_H!`） | **永远接全局地 `GND1!` / `G!`** | 仅自举主开关（`INPUT_SH/M450`、`SH_AMP/M1288`、`BOOTSTRAP*` 浮动管）将 `B` 接 `S`，但 **`ISO` 仍接高轨、`SUB` 仍死接地！** |
| `pch_svt_iso_1p8v` / `5p0v` | 接本域正电源（共源共栅/源随可按白名单接 `S`） | （5 端器件无 `ISO`） | **永远接全局地 `GND1!` / `G!`** | 仅高压自举浮动 PMOS 允许 `B → S`，**`SUB` 永远死接地！** |

核心 SKILL 片段（含同步刷新 `ad/as/pd/ps`，消灭 `P1-1`）：
```skill
;; 关键逻辑：禁止把 ISO/SUB 接到 S！并同步重算 ad/as/pd/ps（Ldiff=0.48u）
procedure( fixMosBulkAndDiff( cv vddName gndName bootInsts )
  let( ( vddNet gndNet isN isBoot wf ldiff adVal pdVal snet targetNet )
    vddNet = tbNetByName( cv vddName )
    gndNet = tbNetByName( cv gndName )
    ldiff  = 0.48e-6
    foreach( inst cv~>instances
      when( rexMatchp( "^[np]ch_svt_iso_" inst~>master~>cellName )
        isN    = rexMatchp( "^nch_" inst~>master~>cellName )
        isBoot = member( inst~>name bootInsts )
        snet   = nil
        foreach( it inst~>instTerms when( it~>term~>name == "S" snet = it~>net ) )
        foreach( it inst~>instTerms
          targetNet = nil
          cond(
            ( it~>term~>name == "SUB" targetNet = gndNet )
            ( it~>term~>name == "ISO" targetNet = vddNet )
            ( it~>term~>name == "B"
              targetNet = if( isBoot && snet then snet else if( isN gndNet vddNet ) ) )
          )
          when( targetNet
            it~>net = nil
            it~>net = targetNet ) )
        ;; 同步刷新 ad/as/pd/ps，消除 100% 冻结的 4.8p/20.96u 假寄生！
        wf = parseSI( inst~>fw )
        when( wf && wf > 0
          adVal = wf * ldiff
          pdVal = 2.0 * (wf + ldiff)
          dbReplaceProp( inst "ad" "string" sprintf(nil "%.4gp" adVal * 1e12) )
          dbReplaceProp( inst "as" "string" sprintf(nil "%.4gp" adVal * 1e12) )
          dbReplaceProp( inst "pd" "string" sprintf(nil "%.4gu" pdVal * 1e6) )
          dbReplaceProp( inst "ps" "string" sprintf(nil "%.4gu" pdVal * 1e6) ) ) ) ) ) )
```
> **实操注意**：改完后须验证 `netlist` 中 `ad/as` 是否已随 `width` 变化（若 DBH 网表模板用 `simAd/simAs` 或固定回调，则直接在 Virtuoso 里调用 `abInvokeCdfCallbacks(cv ?callInitProc t)` 触发 PDK 原生计算，随后 grep 网表确认不再出现 100% `ad=4.8p`！）。

#### 手术刀 3：`fix_cap_from_s_param.il`（一次性恢复全部 541 颗真实 MIM 电容）
- 遍历 `mypipe2255_v1` / `mypipe2217_b1` 全部 `cap_mim_m3m4_1f` 实例，打开源库 `LTC2255` / `LTC2217` 同名单元与实例 `oi`；
- 依次按优先级读取真实电容值：
  1. 若 `oi` 有显式 `c` 属性 → 直接取 $C_{\text{orig}} = c$；
  2. **否则读取原厂 `pipcap` 面积属性 `s`（`getVal(oi "s")` 或 `oi~>s`）** → 按原厂双多晶电容密度 $C_{\text{orig}} = 1.1\text{ fF/µm}^2 \times s_{\text{µm}^2}$（与 `06` 号报告 `SH_AMP/C72`: `s=6601.81u → 7.26 pF ≈ 7.3 pF` 手册值严丝合缝！）；
  3. 若二者皆无（极少数情况），记录到 `cap_missing_log.csv` 人工核对，**绝不静默填 `1 pF`**！
- 按**修正后的精确正方形周长方程** $C_a s^2 + 4 C_f s - C_{\text{one}} = 0$（其中 $C_{\text{one}} = C_{\text{orig}} / m$）求解单颗边长：

$$s_{\text{side}} = \frac{-4 C_f + \sqrt{(4 C_f)^2 + 4 C_a C_{\text{one}}}}{2 C_a} = \frac{-2 C_f + \sqrt{4 C_f^2 + C_a C_{\text{one}}}}{C_a}$$

  （带入 $C_a = 981.35\text{ aF/µm}^2$, $C_f = 116.96\text{ aF/µm}$，$C_{\text{one}} = 1\text{ pF}$ 给出精确边长 `31.685 µm`，回代总电容精确为 `1.0000 pF` 而非错误代码的 `1.0074 pF`！）
- 最后按 `06` 号报告核心参数表对 `INPUT_SH/C12 (=6.0 pF)`、`BOOTSTRAP/Cboot (=3.6 pF)`、`SH_AMP/C72,C275 (=7.3 pF)`、`RESIDUE_CALCULUS1` 阵列执行精确覆盖并输出核验表 `cap_restored_audit.csv`。

#### 手术刀 4：`fix_2255_v1_oxide_res_dlib.il`（一次清零 `my2255_v1` 的氧层 + `Lmin` + 电阻 + `DLIB`）
1. **统一 `1.8 V` 氧层**：将 `SHA`、`VCMFB1`、`FLEXIBLE_REFERENCE`、`REF_BUF`、`DIFF_AMP`、`BANDGAP`、`BG_AMP`、`RANGE_SELECT` 全部 `5p0v` 管换回 `1p8v`（保持 `INPUT_SH` 主开关 `M450`、`PAD_AIN_P/N`、`BOOTSTRAP`、`BOOTSTRAP1` 为 `5p0v`）；
2. **强制 `5p0v` 沟长合规**：所有保留的 `5p0v` 管若 `L < 0.50 µm` 统一拉至 `L = 0.50 µm`（并按 `06` 号表把 `M450` 设为 `W=320 µm, L=0.50 µm`）；
3. **重定标致命电阻**：
   - `SHA/{R70,R68,R67,R71,R90,R137}` → `segW=10u, segL=1.0u, m=2`（**`50 Ω`**）；
   - `AMPLIFIER1/{R236,R226}` → **`40 Ω`**、`{R244..R247}` → **`80 Ω`**；
   - `AMP3/AMP4/BANDGAP/BIAS1/BIAS2` 偏置电阻按原 `res_poly`（`~50 Ω/sq`）vs `res_pp1_hsr_1k`（`1000 Ω/sq`）折算比核对重设；
4. **恢复 `mypipe2255_v1_DLIB` 全部 37 个标准单元尺寸**：从 `LTC2255_DLIB` 读出 `w/l/m`，按 `0.35 µm → 0.18 µm` 等比映射到合法最小沟长 `180n`、合理 `W_n / W_p`（打破全员 `10u/180n` 畸形默认）。

#### 手术刀 5：`fix_2217_power_nets.il`（专治 `mypipe2217_b1/b2` 的 91.7% 断电灾难）
针对 `P0-1`，**绝对不要去改 `nlAction` 试图让空符号出子电路**，正确且一劳永逸的 OA 治本手术是：
- 在 `mypipe2217_b1` 与 `mypipe2217_b1_DLIB` 的每一个 schematic 中，遍历所有实例化了 `mypipe2217_ALIB/{P, VDD, GND, G}` 符号的实例 `pinst`；
- 查出 `pinst` 唯一引脚所连的当前匿名网 `oldNet`（如 `SH_BIAS` 里的 `net61, net58, net55...`、`inv_s0_1` 里的 `net7`）；
- 把 `oldNet` 上挂载的**全部其他 `instTerms`**（即全部 PMOS 源极 / NMOS 源极 / 电阻端）全部改接到本视图的**显式全局网** `P!` / `VDD!` / `GND!` / `G!`（注意带 `!` 叹号，与 `mypipe2255` 一致！），随后删除孤立的 `oldNet` 并移除无效的空 `ALIB` 电源符号实例，再 `schCheck + dbSave`！
- 完成后重跑 OCEAN 顶层网表，确认 `global 0 VDD! P! GND! G!` 出现，且 **`230/230`（`100%`）MOS 子块供电与接地完整率恢复正常**！

#### Gate-0 强制机读准入门禁（必须全绿才允许启动 Spectre！）
在执行 Phase B 任何一条仿真前，对新导出的 `netlist_2255_v1_top.scs`（及后续 `netlist_2217_b1_top.scs`）复跑 [`audit_mems_md.ps1`](../research/mems_md_audit_20261207/audit_mems_md.ps1)，**以下 6 项指标必须全部清零**：
1. `mos_subckts_missing_vdd`（除纯开关/无源块外） = **`0`**；
2. `true_degree1_floating_auto_nets` = **`0`**；
3. `mos_SUB_not_tied_to_GND` = **`0`** 且 `nmos_ISO_shorted_to_SUB` = **`0`**；
4. `v50_L_lt_0p5um` = **`0`**；
5. `cap_wiped_to_exact_1pF_31p8029u` 恢复合理分布（非全员 `1 pF`）；
6. `mos_stale_default_ad_as_4p8p` = **`0`**（或 `< 1%` 仅剩真实 `W=10 µm` 管）且 `dlib_subckts_100pct_default_10u_180n` = **`0`**！

---

### 4.3 Phase B（第 3–10 天）：调整后的 V1 递进仿真顺序与门禁表

放弃原 `README.md §5–6` 以坏掉的 `tb_2217_shbias` 开局的做法，按以下 **6 站渐进式台架顺序**执行（每站均由 `tb_build_*.il` → `tb_deck.py` → `tb_sim.sh` 一键跑通，输出 CSV + SOA 报告）：

| 站次 | 台架名 & 目标 DUT | 仿真类型 | 核心激励与供电配置 | 严苛 Go/No-Go 门禁指标 | 排雷要点 |
|---|---|---|---|---|---|
| **V1.1（首通里程碑）** | `tb_2255_ref`<br>`mypipe2255_v1/FLEXIBLE_REFERENCE` | `dcOp` + `tran` (阶跃负载) + `SOA` | `VDD2!=VDD1!=P!=1.8 V`、`GND1!=G!=0`；输出端接片上 `100 pF`（对标 M4）与原厂 `1 µF` 两组对照，施加 `1.5 pC` 周期电荷脉冲 | ① DC 3 秒内收敛（0 Jacobian warning）；<br>② `VCM = 0.90 V ± 15 mV`、`VREFH - VREFL = 0.50 V ± 20 mV`（`1 Vpp` 档）；<br>③ **`chkEOS*` = 0 违规** | 先在 `dcOp` 校验 `BANDGAP` 是否需启动脉冲（`pwl` `0→1.8 V` `20 ns` 上电斜坡防零电流简并态！） |
| **V1.2** | `tb_2255_bias1`<br>`mypipe2255_v1/BIAS1` + `BIAS2` | `dcOp` + `ADJ10..17` 数字字扫参 | `1.8 V`，扫 `ADJ` 控制字验证 M3 编程档（`1×` 高速档 vs `1/6×` 陀螺档） | ① 全部电流镜支路 $V_{DS} > V_{DS,\text{sat}} + 50\text{ mV}$；<br>② 电流缩放线性度 `< 5%`，`1/6×` 档正常工作 | 顺带锁定喂给 `SHA` 和 `AMPLIFIER1` 的真实偏置电压/电流值 |
| **V1.3（模拟核心验收）** | `tb_2255_sha`<br>`mypipe2255_v1/SHA` | `dcOp` + **三环 `STB`**（主环 + `U4/AMP4` + `U2/AMP3`）+ `noise` + `tran` 大信号建立 | 差分负载 `C_L = 5.1 pF`；用 `analogLib/iprobe` 分别打断主环、`AMP4` 辅环、`AMP3` 辅环测 `stb` | ① **主环**：$A_0 \ge 90\text{ dB}$、`GBW >= 700 MHz (1×) / 280 MHz (1/6×)`、$\text{PM} \ge 60^\circ$；<br>② **Bult–Geelen 窗口**：$f_{\text{cl,main}} < f_{u,\text{AMP3/4}} < f_{p,\text{fold}}$，两辅环 $\text{PM} \ge 55^\circ$；<br>③ 瞬态阶跃无偶极子拖尾（`10.88 MS/s` 建立精度 `< 0.05 LSB14`）；<br>④ 积分热噪声 $\le 75\text{ µV}_{\text{rms}}$；`0 SOA` | 若 `R70/R67/R90` 未降到 `50 Ω`，此处 `dcOp` 一眼就能抓出饱和裕量崩溃；确认 `M420` 源极电压 $\ge 0.25\text{ V}$ |
| **V1.4（高压/M1 创新验收）** | `tb_2255_ish`<br>`mypipe2255_v1/INPUT_SH` + `BOOTSTRAP` | `tran` + `SOA` + **双音/跨窗记忆测试（创新 M1）** | `f_s = 10.88 MS/s` 与 `80 MS/s` 双档；`V_in = 1.0 Vpp` 正弦 + `win_pre_sense` `10 ns` 清零脉冲驱 `M188/M421/M189` | ① `BOOTSTRAP` 顶栅压 $V_{G,\max} \le 2.8\text{ V} \ll 5.5\text{ V}$，**全瞬态 `0 SOA` 违规**；<br>② 采样保持 SFDR `>= 84 dB`（14-bit 余量）；<br>③ **创新 M1 实证**：满幅跳变后首拍残余误差由无清零 `> 10 LSB` 压至 **`< 0.1 LSB14`** | 严查自举电容预充不超过 `1.8 V`（防止预充过高导致关断态 $V_{GD} > 5.5\text{ V}$） |
| **V1.5（级间残差 + M2 校准闭环）** | `tb_2255_stage1`<br>`mypipe2255_v1/PIPELINED_ADC_STAGE1` | `dcOp` + `STB`（`AMPLIFIER1`）+ **65 点全输入斜坡残差扫描 + M2 静默槽校准验证** | 输入 $-0.5\text{ V} \to +0.5\text{ V}$ 步进 65 点；导出残差曲线与 4-bit 粗码 CSV，直接喂给仓库 [`mypipe_residue_cal.m`](../research/mypipe_calibration_20261130/mypipe_residue_cal.m) | ① 残差曲线在 15 个比较器跳变点严格位于 $\pm 0.5\text{ V}$ 冗余窗内（无饱和削顶）；<br>② `AMPLIFIER1` 10.88 MS/s 建立误差 `< 0.1 LSB14`；<br>③ 经 M2（+$\alpha_3 v_{\text{in}}^3$）校准后有效线性度 **`>= 13.5 bit`** | **此步是整套 14-bit 芯片最关键的数模联合里程碑**，数据直接反哺 `HRG_WA` 系统级仿真！ |
| **V1.6（2217 复电起跑）** | `tb_2217_shbias` → `tb_2217_shamp`<br>`mypipe2217_b1/SH_BIAS` → `S_H_AMP` | `dcOp` + `R219` 阻值参数扫 + `STB`（无密勒两级 `AMP4→AMP5`） | `mypipe2217_b1`（已跑手术刀 2/3/5 且统一 `1.8 V`）下，扫 `R219 = 110..250 Ω` 定位最佳次极点 $f_{p2}$ | ① `SH_BIAS` 全部 4 路偏置 `VBNO1/2, VBPO1/2` 正常建立、`0` 浮空；<br>② `S_H_AMP` 实现 `A0 >= 100 dB, PM >= 65°`（确认 `06` 号报告 `R219=160 Ω` 黄金点） | 跑通 `b1` 确认接口极性与时序后，再克隆 `mypipe2217_b2`（`3.3 V` 5 V 器件前端 + 创新 M5 $g_1=2.909$）冲 `81 dB` 旗舰！ |

---

### 4.4 Phase C（第 2–4 周）：脚本化自动化与系统闭环

1. **落成 `tb_deck.py` + `tb_sim.sh` + `tb_fft.py`（纯标准库，不依赖 `numpy`）**：
   - `REPORT.md §1.1` 指出服务器 Python 3.10 **没有 `numpy`**，因此后处理脚本 `tb_fft.py` 必须用纯 Python 实现了基-2 Cooley-Tukey FFT（4096 点纯 Python 计算耗时 `< 80 ms`，零外部依赖）或直接调用 Spectre 内置 `dft()` / OCEAN `dft()` 导出 SNDR/SFDR/ENOB！
   - `tb_sim.sh <tb_cell>` 串联：**`tb_lint.py` → `virtuoso -nograph` 建台 → `ocean` 抽网表 → `tb_deck.py` 注入 `1830AN18BA_Rev3p10p0.scs` + `_SOA.scs` + 激励/分析 → `spectre +aps +mt=4` → `LD_LIBRARY_PATH= python3 soa_report.py` + 指标判定 PASS/FAIL**！
2. **完成 `my2255-Hybrid` 完整 14-bit 合拢（创新 M6）**：
   - 在 `mypipe2255_v1/Top` 顶层 deck 中，将残缺的终端 4-bit Flash **`U8`**（注意是 `U8`，不是旧文档误称的 `U6`）替换为 11-bit 异步分裂电容 SAR（先用 Verilog-A 行为级 11-bit 含热噪声/失配模型快速跑通 4096 点顶层 FFT 拿首个 14-bit ENOB，再替换为晶体管级动态 SAR 完成全管流片级仿真）。
3. **PVT 角点与蒙特卡洛（MC）闭环**：
   - 至少覆盖 `tt/ss/ff/sf/fs × {-40, 27, 85}°C × ±5% VDD` 关键角点，以及 `N=100` 次电容/电阻失配 MC 验证创新 M2 的校准鲁棒性。

---

## 5. 未来 14 天逐日可执行计划与风险止损红线

| 日期窗口 | 执行目标 | 交付物与硬性验收标志 |
|---|---|---|
| **Day 1** | 修补 `tb_util.il` + `tb_audit_report.py`；克隆 `mypipe2255_v1`（含 `DLIB`）；编写并运行手术刀 2/3/4 | `netlist_2255_v1_top.scs` 复跑 `audit_mems_md` **6 项 Gate-0 指标全部为 `0` 报错**！ |
| **Day 2** | 编写 `tb_deck.py`、`tb_sim.sh`（通用化 `make_soa_tb.py`）与纯 Python `tb_fft.py`；验证 `tb_probe` 走通 `spectre` 全链路 | 一条命令 `./tb_sim.sh tb_probe` 产出 `dcOp` CSV + `soa_report`（`0` 违规） |
| **Day 3** | 建并跑通 **V1.1 `tb_2255_ref`** 与 **V1.2 `tb_2255_bias1/2`** | **拿下本项目首个真实 Spectre 模拟模块绿灯**；确认 M3 电流缩放字表与 M4 片上 `100 pF` 纹波 |
| **Day 4–5** | 建并跑通 **V1.3 `tb_2255_sha`**（三环 `STB` + 噪声 + 阶跃建立）与 **V1.4 `tb_2255_ish`**（`BOOTSTRAP` SOA + M1 硬清零） | `SHA` 三环 $\text{PM} \ge 60^\circ / 55^\circ$、无偶极子拖尾、`0 SOA`；M1 清零前后残余误差实测对比 CSV 归档 |
| **Day 6–8** | 建并跑通 **V1.5 `tb_2255_stage1`**（`AMPLIFIER1` STB + 65 点残差扫描 + M2 校准回注 MATLAB） | 产出 65 点晶体管级残差曲线与校准后 `> 13.5 bit` 实证报告；同步跑通 `my2255_v1` 顶层 + Verilog-A 11b SAR 首个 1024/4096 点 FFT |
| **Day 9–11** | 克隆 `mypipe2217_b1`（含 `DLIB`）；运行手术刀 5（复原 211 子块电源网）+ 手术刀 2/3/4；跑通 **V1.6 `tb_2217_shbias` → `tb_2217_shamp`** | `mypipe2217_b1` 全库 `0` 断电、`0` 浮空；`AMP4→AMP5` 实测 `R219` 扫描曲线验证 `06` 号报告理论预测 |
| **Day 12–14** | 启动 `mypipe2217_b2`（`3.3 V` 5 V 器件前端 + 创新 M5 $g_1=2.909$ 首级）与 `my2255-Hybrid` 11b 晶体管级 SAR 拼接 | 产出两套架构首批真实 Spectre 性能对照表，回注 `HRG_WA` Simulink 全角陀螺闭环验证！ |

### 四条不可触碰的 Virtuoso 操作止损红线
1. **红线 1（只读原库）**：绝不在原始 `mypipe2217` / `mypipe2255` 上直接跑修改脚本；所有手术只在 `*_v1 / *_b1 / *_b2` 克隆库执行，且每个修改脚本默认提供 `DRY_RUN=1` 预览日志。
2. **红线 2（零浮空零断电才准跑 Spectre）**：若新导出的 `.scs` 网表未通过 Gate-0 机读门禁（哪怕只剩 1 个浮空 `B/ISO/SUB` 或 1 个断电子块），**严禁启动 Spectre 盲调 `gmin` 或 `homotopy`**——调收敛参数掩盖拓扑断线只会浪费整天算力！
3. **红线 3（DNW 物理铁律）**：任何脚本**严禁**再将 `ISO` 或 `SUB` 短接到源极 `S`；`SUB` 永远死接全局地、`ISO` 永远接本域最高电源。
4. **红线 4（证据回传与 Git 留痕）**：每完成一个 V1 台架，将 `netlist` 校验摘要、`dcOp/STB/tran/SOA` 汇总 CSV 与脚本回传仓库 `research/` 并提交 Git，保持仿真波形结论与文档 100% 机读可追溯。
