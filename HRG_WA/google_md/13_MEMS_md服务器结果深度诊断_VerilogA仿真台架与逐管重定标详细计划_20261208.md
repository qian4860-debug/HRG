# `MEMS_md/tb` 服务器执行结果深度诊断、Verilog-A 仿真台架与逐管重定标详细计划（无时间轴门禁版）

> **编制日期**：2026-12-08
> **评审输入（服务器回传 `G:\HRG_WA\MEMS_md\tb\`）**：[`REPORT_FULL_20261207.md`](../MEMS_md/tb/REPORT_FULL_20261207.md)、[`REPORT_A1_execution_20261207.md`](../MEMS_md/tb/REPORT_A1_execution_20261207.md)、`results/gate_greal/{deck_2255v1_dc_greal.scs, dc_greal.log, gate_g9_2255v1.json, gate0_greal_2255v1.json, gate0_postS23_2255.json, gate0_greal_2217_pmap.json, cap_audit_2255_v1.csv, power_map_2217.json}`、`tb_bench.py`、`tb_fix_cap_from_s.il`、`tb_fix_dlib_sizing.il`
> **交叉核验基线**：`G:\学习资料\techrevzwb\LTC2255_pipeline\` 原库 OA 原理图二进制、[`google_md/06`](06_基于my2217与my2255的路线研判_前沿创新_全管公式推导与Virtuoso仿真计划_20261204.md)、[`google_md/10`](10_MEMS_md_A0A1执行评审与下一步门禁驱动行动计划_20261207.md)
> **机读取证证据**：[`research/mems_md_audit_20261208/audit_mems_md_r3.ps1`](../research/mems_md_audit_20261208/audit_mems_md_r3.ps1) → [`mems_md_r3_forensic_audit.json`](../research/mems_md_audit_20261208/mems_md_r3_forensic_audit.json)
> **配套服务器交付包（Step 02）**：[`mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/`](../mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/README.md)（12 个全静态/端到端校验通过文件：3 个 SKILL + 5 个 Verilog-A + 3 个纯标准库 Python + 1 个 Bash 驱动）

---

## 1. 服务器本轮执行结果独立评审与 6 项深度根因查明

### 1.1 明确肯定的三大里程碑

使用 [`mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/`](../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/README.md) 在 `mems` 服务器执行后，工程正式跨越了此前最难的“假通电”与“误短内部节点”两道生死坎：

1. **首个真实通电的 `mypipe2255_v1` 顶层 `Gate G-Real` 通过**（`dc_greal.log` + `gate_g9_2255v1.json`）：
   - `0 errors, 10 warnings, 17 notices`，`Convergence achieved in 1320 iterations`；
   - 总电源电流 **`I(V_G:p) = 3.976 mA`**（`@ 1.8 V` 即 **`7.16 mW`**，与 [`google_md/06`](06_基于my2217与my2255的路线研判_前沿创新_全管公式推导与Virtuoso仿真计划_20261204.md) 理论预算 `7.73 mW` 偏差仅 7%），`disconnected_rails = []`，`soa_greal.csv = 0 violations`；
   - **关键基础设施验证**：`dc_greal.log` 第 72–77 行证实服务器 **`ahdlcmi`（Spectre 21.1 Verilog-A / behavioral C 编译器）原生畅通**，单模块编译仅需 `~7–8 s`，零权限或 GCC 报错。
2. **`Stage K1 (mypipe2217)` 只读电源映射清零**（`power_map_2217.json` + `gate0_greal_2217_pmap.json`）：
   - 从 OA 原库只读导出 `232 cells / 2,323` 条精确匿名网络到电源轨映射，`deck_2217_pmap.scs` 将 `G1: 214 → 0`、`G3: 5,541 → 0`、`G4: 370 → 0`，且**零误短**任何内部多端电路节点（彻底根治此前 `--fix-power` 误短 2,787 节点事故）。
3. **`Stage M2 (BIAS1 / BIAS2)` 单模块通过 + 服务器自纠亮点**：
   - `BIAS1`（`VBN1=0.436 V, VBP1=0.982 V, VBP2=1.099 V`）与 `BIAS2`（`VBN_1=0.410 V, VBN_2=0.474 V, VBP=1.201 V, VBP_1=0.903 V, VBP_2=1.284 V`）镜像 `10 µA → 9.977 µA`（误差 `0.23%`），`0` SOA；
   - 服务器侧主动发现了 `tb_bench.py` 遗漏 `V_G (G! 0)` 导致 `15 µA → 25 mA` 暴涨的脚本 bug，并核实 29 颗同端电阻为原版 `LTC2255` 版图匹配哑电阻（非换库错误）。

### 1.2 穿透网表与 `LTC2255` 原库二进制查明的 6 项深层根因（F1–F6）

尽管 `G-Real` 通过，但 `REPORT_FULL_20261207.md §5.1`（`M1 FLEXIBLE_REFERENCE`）与 `§5.3`（`M3 SHA`）均出现严重异常。通过编写 [`audit_mems_md_r3.ps1`](../research/mems_md_audit_20261208/audit_mems_md_r3.ps1) 对 `deck_2255v1_dc_greal.scs`（2,207 行、87 子电路、732 MOS、109 MIM、209 电阻）、`cap_audit_2255_v1.csv` 与 `G:\学习资料\techrevzwb\LTC2255_pipeline\LTC2255\` 原始 OA 原理图二进制交叉取证，我们彻底查明了**全部 6 项根因**（并纠正了 `REPORT_FULL` 中的两处误判）：

| 编号 | 现象（`REPORT_FULL` 实测） | 真相与物理机制（精确到实例名与欧姆值） | 影响等级 |
|---|---|---|---|
| **F1** | **M3 `SHA` 输出顶死 `1.78 V`**，扫 `VCMFB = 0.3..1.5 V`（5 点）输出与电流 `1.078 mA` 逐位纹丝不动；`REPORT_FULL §5.3` 归因于“缺少外部 `VCMFB1`” | **归因错误！** 即使开环，扫直接接在 `M180/M240` 栅极（$W_{\text{tot}}=1108.8\text{ µm}$）的 `VCMFB` 也必然产生 `>20 mA` 电流变化。真实三连杀：① **`SHA/R66`（`M296_S↔VDD2!`）被 `tb_fix_s3.il` 与 `tb_deck.py` 漏修**（脚本误写不存在的 `R68`！），导致左臂 `R66 = 440.17 Ω` 而右臂对称管 `R67 = 50 Ω`（`8.8×` 失配）；② **下侧共源共栅增益提升运放 `AMP3 (U2)` 的全部 6 颗电阻仍停在 20× `1 kΩ/sq`**：尤其 **`R81 (VI_N↔M130_D) = 17.67 kΩ`、`R125 (VI_P↔M246_D) = 17.67 kΩ`**（原值 `883 Ω`），仅 `100 µA` 偏置即产生 `1.77 V` 压降，将 `M131/M263` 彻底打穿导通，把 **`U2_VO_P/U2_VO_N`（即主级 `M181/M242` 栅极！）死拉到 `~0 V` 彻底夹断**！串联在其下的 `M180/M240` 被完全隔离，扫 `VCMFB` 自然 0 电流变化；③ `AMP4 (U4)`（`R79/R126=2.64 kΩ`、`R83/R129=4.89 kΩ`）、`BIAS1 (U3)`（`R74/R75=3.96 kΩ`）与 `SHA` 真实配套模块 **`CMFB (U6)`**（注：`VCMFB1` 已实例化在 `AMPLIFIER1` 内部，`SHA` 的外部共模反馈是 `CMFB`！）全部滞留 20× | **P0 致命** |
| **F2** | **M1 `FLEXIBLE_REFERENCE` 拉流 `9.65–19.8 mA`**、`REFL = 0.000 V`、中点塌至 `0.274 V`、`VCM = 0.879 V` | **双重致命缺陷同时爆发！** ① **6 颗 `res_pdiff` 电阻宽长倒置（`segL=1.30u, segW=52.50u`）**：`FLEXIBLE_REFERENCE/{R28,R29,R30,R31}`（`DIFF_AMP` 2:1 反馈桥）与 `DIFF_AMP/{R27,R32}`（PMOS 共源共栅偏置分压）原图即为 `W=52.5u, L=1.3u` 错置，致每颗塌成 **`24.76 Ω`**！于是 **`R28 + R30 = 49.52 Ω` 直接把 `REFH` 短接到 `GND1!`**（验证：$0.548\text{ V}/49.52\text{ }\Omega = \mathbf{11.07\text{ mA}}$，加上 `R29+R31` 负反馈短路负载即达 `19.8 mA`，与服务器实测逐位吻合！）；② **`BANDGAP/Q100` 面积倍数退化为 `m=1`（与 `Q300 m=1` 相等！）**：原 `LTC2255/BANDGAP` 为非对称面积 `vpnp`，换库至 `pnp_v_5v_1x1` 后 `Q100` 与 `Q300` 均变为 `m=1`，致 $\Delta V_{BE} = V_T\ln(1) = \mathbf{0\text{ mV}}$！按电路分压方程理论预言 $V_{\text{CM}} = V_{BE}/(1 - R_{53}/(R_{53}+R_{57})) = 0.72/0.8266 = \mathbf{0.871\text{ V}}$，与服务器实测 **`0.879 V` 误差仅 0.9%**！同时 `BANDGAP` 全部 `res_pdiff` 阻值放大了 ~`8×` | **P0 致命** |
| **F3** | **`tb_fix_cap_from_s.il` (v2) 将 34/109 颗 `m>1` 电容缩水 `m` 倍**；且 `deck_2255v1_dc_greal.scs` 109/109 电容全停在 `4.00000u` | 在原库 `LTC2255_ALIB/{pipcap,nmoscap,pmoscap}` 中，**属性 `s` 是“单颗并联单元”的面积（µm²），而非 `m` 颗总面积！** 铁证：`DAC1/C29..C44`（`V_N` 侧 `16` 颗）与 `C53..C68`（`V_P` 侧 `16` 颗）（`m=1, s=203.40u`）单颗 `223.74 fF`（`14.86 µm`）；Stage-1 反馈电容 `PIPELINED_ADC_STAGE1/{C45,C49}`（`m=4, s=203.40u`）真值应为 $4\times 223.74 = \mathbf{895.0\text{ fF}}$（单侧精确满足 $G_1 = 16 C_u / (4 C_u) = \mathbf{4.000}$）。v2 误除 `m=4` 将其缩水 4× 至 `223.74 fF`，把 Stage-1 闭环增益炸成 **$G_1 = 16$**（M5 必饱和！），并把 `BYPASS/C124`（`m=367`, `0.917 µm`）、`DAC1/C27,C278`（`m=102`, `1.276 µm`）、`BOOTSTRAP1/C728`（`m=20`, `2.473 µm`）等 **17 颗电容压破 DBH `4.0 µm` DRC 下限**！另查明 `deck_2255v1_dc_greal.scs` 是在跑 S2v2 前生成的，109/109 颗 MIM 均为 `4.00000u × 4.00000u`（`17.57 fF`） | **P0 致命** |
| **F4** | 原库 **三类不同方块电阻**被全部统一换为 `res_pp1_hsr_1k`（`1000 Ω/sq`） | 穿透 `G:\学习资料\techrevzwb\LTC2255_pipeline\LTC2255\*\schematic\sch.oa` 首次查清全部 180 颗有效电阻的原物种分类：① **`res_poly`（~`50 Ω/sq`, 需 `÷20`）**：`SHA, AMP3, AMP4, AMP6, AMPLIFIER1, BIAS1, BIAS2, CMFB, DIFF_AMP/{R9,R10,R13,R15}, PAD_AIN_P/N, ADC1, ADC2, RES1, RES2`（注：`CMFB` 内 `R142+R143=792 Ω` 与 `R138//R140=79.2 Ω` 精确满足 `10.000:1`，与 `M348 m=20 / M351 m=2` 严丝合缝！）；② **`res_pdiff`（~`125 Ω/sq`, 需 `÷8`）**：`BANDGAP, FLEXIBLE_REFERENCE, DIFF_AMP/{R27,R32}, AMP1/R14, RANGE_SELECT`；③ **`res_nwell`（~`1000 Ω/sq`, 保持 `1×`）**：`BYPASS/{R11,R12}` | **P0 致命** |
| **F5** | `tb_fix_dlib_sizing.il` 括号未闭且**管宽写反** | 除第 36–42 行缺 6 个 `)` 外，第 31–32 行 `wf = 4.0e-6; unless(isN wf = 2.0e-6)` 将 NMOS 写为 `4.0 µm`、PMOS 写为 `2.0 µm`（与注释 `nch 2.0u / pch 4.0u, Wp/Wn=2:1` 恰好相反） | **P1 严重** |
| **F6** | `tb_bench.py` 三处测试台架缺陷 | ① 第 182/250 行兜底分支仍执行 `out.insert(0, 'global ...')`；② `sha` 台架将 `5.1 pF` 差分电容与 `2.55 pF` 对地电容叠加为 `12.75 pF` 等效差分负载（重 `2.5×`）且用 `1 TΩ` 电阻接 `VCMFB`（时间常数 `1 s`）；③ 缺少原生 `iprobe` `stb` 与 Verilog-A 激励/采样 | **P1 严重** |

---

## 2. 是否可以用 Verilog-A 搭建测试电路？—— 明确拍板与工程边界

### 2.1 明确结论：**完全可以，且是 Stage M4 → M5 → H2 提速 10 倍的关键杠杆**

1. **工具链已实证就绪**：`dc_greal.log` 第 72–77 行证明 `mems` 服务器上的 Spectre 21.1 + `ahdlcmi` 已能无障碍编译行为级 C 共享库（约 `7–8 s` 首次编译，之后缓存直跑零耗时）。
2. **省掉 Virtuoso 繁琐手工搭图与多 GB `.raw` 解析**：用 `ahdl_include` 直接挂载 5 个标准 Verilog-A 测试模块，即可用纯文本 Spectre 网表在后台批量跑完时钟激励、保护槽清零、脉冲参考负载、65 点残差斜坡直出 CSV，甚至用行为级 **11-bit SAR 后端**无缝替换终端 Flash `U8` 先跑通 `my2255-Hybrid` 14-bit 相干 FFT。

### 2.2 严格的“用与不用”工程红线（防止仿真失真）

| 测试台架角色 | 是否用 Verilog-A | 工程理由与对应模块 |
|---|---|---|
| **非交叠两相时钟 + M1 保护槽硬清零 + 相干正弦 / 65 点同步斜坡** | **✅ 强烈推荐** | `va_clk_stim.va`：用 `timer()` + 无条件 `transition()` 生成精确死区 `t_dead`、零抖动相干采样频率 $f_{\text{in}}=(M/N)f_s$ 及在保持相中点跳变的 65 点同步阶梯波 |
| **隔离级运放起步用连续时间理想 CMFB** | **✅ 强烈推荐** | `va_cmfb_ideal.va`：用 $C^\infty$ 光滑 `tanh` 限幅压控源先锁死 `SHA` / `AMPLIFIER1` 的输出共模 `0.90 V` 并测准 3 环 `STB`，**随后在 M3b 立刻换回晶体管级真实 SC `CMFB` / `VCMFB1`** |
| **参考缓冲动态开关电容脉冲电荷负载（M1 / 创新 M4）** | **✅ 强烈推荐** | `va_ref_pulse.va`：在 `CLK2` 上升沿精确抽取 `1.5 pC` 梯形电流脉冲，直接对比 `100 pF` 片上退耦 vs `1 µF` 片外退耦的纹波与建立时间 |
| **时钟边沿锁存残差与数字码直出 CSV** | **✅ 强烈推荐** | `va_adc_capture.va`：在 `CLK2` 下降沿（残差最充分建立时刻）直接 `$fwrite` `stage1_65pt.csv`，零内存占用无缝喂给 MATLAB `mypipe_residue_cal.m` |
| **创新 M6 11-bit SAR 行为级后端（替代 `U8`）** | **✅ 阶段性强烈推荐** | `va_sar11_backend.va`：带真实 `1.2 pF` 单端 CDAC 负载与可设 `58 µVrms` $kT/C$ 噪声，先验证晶体管级 `INPUT_SH + Stage-1 + REF` 的 14-bit 联合 SNDR/SFDR，在 Stage H3 再替换为晶体管级 SAR11 |
| **环路稳定性注入（`stb`）、电源轨与 SOA 监控** | **❌ 严禁用 VA，必须用原生 Spectre** | 环路注入必须用原生 `iprobe`（保证 Rosenstark/Tian 精确双向阻抗）；电源轨必须用原生 `vsource`/`isource`（以便 `tb_check_dc.py` 抓电流与噪声）；SOA 必须挂载 `1830AN18BA_Rev3p10p0_SOA.scs` |
| **被测模拟核心（`BANDGAP/DIFF_AMP/SHA/CMFB/INPUT_SH/STAGE1`）** | **❌ 严禁用 VA 替代** | 100% 保持 DBH `1830an18ba` 真实晶体管级 BSIM4 / MIM / HSR 电阻 / PNP 模型 |

### 2.3 Verilog-A + 晶体管级 DUT 协同测试架构

```mermaid
flowchart LR
    CLK["va_clk_stim.va\n(CLK/CLK1/CLK2 + WIN_RST\n+ 3-Mode Sine/Ramp/M1)"] --> ISH["INPUT_SH\n(BOOTSTRAP+SHA+CMFB\n全晶体管级)"]
    REF["FLEXIBLE_REFERENCE\n(BANDGAP+REF_BUF+DIFF_AMP\n全晶体管级)"] -->|"REFH/REFL/VCM"| S1["PIPELINED_ADC_STAGE1\n(DAC1+AMPLIFIER1+VCMFB1\n+AMP5/6+ADC1 全晶体管级)"]
    REF -->|"M1/M4 脉冲测试"| RP["va_ref_pulse.va\n(1.5 pC @ CLK2)"]
    ISH -->|"SH_VOP/VON"| S1
    CLK -->|"CLK/CLK1/CLK2"| S1
    S1 -->|"M5: 残差+4b码"| CAP["va_adc_capture.va\n→ stage1_65pt.csv\n→ mypipe_residue_cal.m"]
    S1 -->|"H2: 残差+4b码\n(替 U8)"| SAR["va_sar11_backend.va\n(C_load=1.2pF, 11b SAR)\n→ hybrid14_fft.csv\n→ tb_fft.py"]
```

---

## 3. 下一步门禁驱动详细计划（不以时间划分）—— 细化至电路搭建与逐管/逐阻/逐容参数选取

> **说明**：严格遵循用户要求，**不按日/周划分排期**，全部按“**前置依赖 → 电路搭建 → 逐器件定标 → 仿真激励与验收门禁**”逐级推进；只有当前阶段退出门禁全绿，才解锁下一阶段。

```mermaid
flowchart TD
    P2["Stage P-v2\nS2v3电容 + 三类电阻/Q100\n+ DLIB v2 → Gate G-Real v2"] --> M1["Stage M1\nFLEXIBLE_REFERENCE\nDC/温漂/M4纹波"]
    P2 --> M2["Stage M2\nBIAS1/BIAS2\n10uA vs 60uA & M3缩放"]
    P2 --> M3a["Stage M3a\nSHA + va_cmfb_ideal\nDC + 3环STB + 噪声"]
    M3a --> M3b["Stage M3b\nSHA + 真实SC CMFB\n32拍锁相瞬态"]
    M1 --> M4["Stage M4\nINPUT_SH + BOOTSTRAP\n自举线性度 + M1保护槽清零"]
    M3b --> M4
    M4 --> M5["Stage M5\nPIPELINED_ADC_STAGE1\n65点残差曲线 → 校准拟合"]
    M5 --> H1["Stage H1-H2\nmy2255-Hybrid 14b\n(va_sar11替U8) 相干FFT"]
    H1 --> H3["Stage H3-H4\n晶体管级 11b SAR11\n+ PVT/MC 100次收口"]
    P2 -.-> K2["平行支线 Stage K2-K3\nmypipe2217_b1/b2\nS2v3+AMP4重定标+3.3V前端"]
```

---

### Stage P-v2：三项根治手术（MIM `m` 除数 + 三类电阻/`Q100` + DLIB v2）与 `Gate G-Real v2`

#### 1. 执行脚本（全部打包于 `mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/`）
- **手术 1（`tb_fix_cap_from_s_v3.il`）**：对来自 `LTC2255_ALIB` 属性 `s` 的电容，严格按 $C_{\text{one}} = 1.1\text{ fF/µm}^2 \times s$ 计算单颗边长（**不再除以 `m`**），再由 $C_a w^2 + 4 C_f w = C_{\text{one}}$（$C_a=981.35\text{ aF/µm}^2, C_f=116.96\text{ aF/µm}$）求解边长 $w$ 并钳位 $w \ge 4.00000\text{ µm}$ 满足 DBH DRC。关键电容修复前后对比如下：

| 单元 / 实例 | 原 `s`（µm²） | `m` | v2 误除后边长 / 总容（Bug） | **v3 正确边长 / 单颗 / 总容** | 物理意义 |
|---|---:|---:|---|---|---|
| `PIPELINED_ADC_STAGE1/{C45,C49}` | `203.40u` | `4` | `7.12 µm` / `223.7 fF`（**4× 缩水，G=16！**） | **`14.8629 µm` / `223.74 fF` / `895.0 fF`** | 恢复 Stage-1 单侧精确增益 $G_1 = 16 C_u / (4 C_u) = \mathbf{4.000}$ |
| `DAC1/{C29..C44, C53..C68}`（32 颗） | `203.40u` | `1` | `14.8629 µm` / `223.74 fF` | **`14.8629 µm` / `223.74 fF` / `223.74 fF`** | Stage-1 4-bit 单位电容 $C_u$（总采样 $C_s = 16 C_u = 3.58\text{ pF}$/侧） |
| `DAC1/{C27, C278}` | `203.40u` | `102` | `1.2756 µm`（**DRC 违例!**）/ `223.7 fF` | **`14.8629 µm` / `223.74 fF` / `22.82 pF`** | `REFH`/`REFL` 内部局部开关电容退耦 |
| `BOOTSTRAP1/C728` | `131.60u` | `20` | `2.4734 µm`（**DRC 违例!**）/ `144.8 fF` | **`11.8446 µm` / `144.76 fF` / `2.895 pF`** | `IREF` 偏置滤波电容 |
| `BYPASS/C124`（及 `C112,C21,C120`） | `418.20u` | `367` | `0.9167 µm`（**DRC 违例!**）/ `460 fF` | **`21.4139 µm` / `460.02 fF` / `168.8 pF`** | `VDD2!` 片上电源去耦阵列（17 颗 DRC 违例全部清零） |
| `INPUT_SH/{C12, C13}` | `4545.6u` | `1` | `67.59 µm` / `5.00 pF` | **`67.59 µm` / `5.00 pF` / `5.00 pF`** | `INPUT_SH` 主差分采样保持电容（$kT/C$ 噪声 $28.8\text{ µV}_{\text{rms}}$） |
| `INPUT_SH/{C7, C10}` | `11.60u` | `1` | `3.4824 µm`（`<4 µm`） | **`4.0000 µm`（`CLAMP_4U`, `17.57 fF`）** | 微调电容最小边长 DRC 合法化 |

- **手术 2（`tb_fix_analog_res_all.il` + `tb_deck_v3.py --fix-res-global`）**：一次性补修 `SHA/R66`、反倒置 6 颗 `52.5u/1.3u`、恢复 `BANDGAP/Q100 m=8`、按三类电阻全局重定标 178 颗有效电阻（保留 2 颗 `BYPASS` `res_nwell` 原值，跳过 29 颗合法 dummy）。
- **手术 3（`tb_fix_dlib_sizing_v2.il`）**：修正括号与 `isN` 反转，使 `mypipe2255_v1_DLIB` 全部门电路恢复 `nch W=2.0 µm / pch W=4.0 µm / L=180 nm` 及对应 `ad/as/pd/ps`。
- **退出门禁 `G-Real v2`**：`tb_netlist_audit.py` `G0/G1/G3/G3b/G3c/G4/G5/G6/G7/G8a/G8b/G8c` 全 `0`（109/109 电容无 `4u` 塌陷、无 `<4 µm` DRC 违例），Spectre 顶层 `dc1` 0 错误、0 SOA、`I(VDD2!)` 回归合理静态功耗（预期 `~3.5–5.5 mA`）。

---

### Stage M1：`FLEXIBLE_REFERENCE`（`BANDGAP + BG_AMP + REF_BUF/AMP1 + DIFF_AMP/AMP2 + RANGE_SELECT`）

#### 1. 电路搭建与台架拓扑（`tb_m1_ref_dc_tran.scs`）
- **静态扫描**：固定 `VDD2!=VDD1!=P!=1.8 V`、`EN=1.8 V`、`ADJ0..4=0`，扫 `SENSE_IN ∈ {0.0, 0.9, 1.8} V` 验证三档满量程切换，并扫温度 `T ∈ [-40, 85] °C`（步长 `25 °C`）实测带隙温漂系数（ppm/°C）。
- **动态开关电容纹波测试（创新 M4 H-RRM 评估）**：在 `REFH` 与 `REFL` 之间挂载 `va_ref_pulse.va`（$Q_{\text{pulse}} = 1.5\text{ pC}$、`t_width = 2 ns`、`t_edge = 0.2 ns`，同步 `CLK2 @ 10.88 MS/s`），分别跑 `C_dec = 100 pF`（纯片上去耦，验证过冲/回落建立时间）与 `C_dec = 1 µF`（片外陶瓷电容对照）。

#### 2. `1.8 V` 带隙与差分参考核心解析推导
在 `BANDGAP` 拓扑中，`Q100` 与 `Q300` 基极共接电阻分压点 `R53_PLUS`（分压比 $\alpha = \frac{R_{53}}{R_{53}+R_{57}}$），`BG_AMP (U6)` 钳位 $V(\text{R59\_PLUS}) = V(\text{Q300\_E})$，使 `R59` 上产生 $\Delta V_{BE} = V_T \ln(m_{Q100}/m_{Q300})$，支路电流 $I_{\text{PTAT}} = \Delta V_{BE}/R_{59}$。当 `ADJ0..4 = 0`（`M544..M574` 全开，不短接微调串）时，输出 `VCM` 满足：
$$(1 - \alpha)\,V_{\text{CM}} = V_{BE}(Q_{300}) + \frac{R_{61} + 2 R_{\text{trim}}}{R_{59}}\,V_T\ln(N)$$
- **原网表 $N=1$ 退化校验**：$\ln(1)=0 \implies V_{\text{CM}} = 0.72 / (1 - 0.1734) = 0.871\text{ V}$（纯负温漂 `-2.2 mV/°C`，与服务器实测 `0.879 V` 吻合）。
- **重定标目标（$N=8$, `res_pdiff ÷ 8`）**：取 `Q100 m=8`, `Q300 m=1`（$\Delta V_{BE}=53.75\text{ mV}$ @ `300 K`），`R59 = 1.795 kΩ`（$I_{\text{PTAT}} = 29.9\text{ µA}$），`R61 = R62 = 8.097 kΩ`（比值 $R_{61}/R_{59}=4.510$），总微调串 $R_{\text{trim}} \approx 2.6\text{ k}\Omega$，则右侧 $V_{\text{BG,core}} \approx 0.70 + (4.510 + 2\times 1.45)\times 0.05375 \approx 1.098\text{ V}$（正负温漂抵消至 `< 30 ppm/°C`）。
- 针对 `1.8 V` 电源定 `VCM = 0.900 V`：由于 `VCM` 与 `R53_PLUS` 决定共模基准，在 `tb_fix_analog_res_all.il` 中先设定 `R57 = 1.483 kΩ`, `R53 = 311 Ω`（$\alpha = 0.1734$，若首跑实测 `VCM` 偏离 `0.90 V` 至 `~1.20 V`，微调 `ADJ0..4` 开关或将 `R53` 调小/下移分压抽头从 `VCM` 输出 `0.900 V`，使 `REFH = 1.150 V`、`REFL = 0.650 V`、`V_pp,diff = 1.00 V`）。
- 在 `DIFF_AMP` 差分反馈桥中，反倒置 `R28..R31 = 5.048 kΩ` 后，负反馈精确强制 $V_{\text{REFH}} - V_{\text{REFL}} = V_{\text{REF\_O}}$，且由 `U2 (AMP2)` 通过 `RES1/RES2` 与 `R15/R13`（`5.35 kΩ / 5.43 kΩ`）将中点 $\frac{V_{\text{REFH}}+V_{\text{REFL}}}{2}$ 精确钳在 $V_{DD2}/2 = \mathbf{0.900\text{ V}}$，桥路静态电流从 `19.8 mA` 暴降至 **`114 µA`**！

#### 3. Stage M1 逐管、逐阻与逐容定标参数表

| 子电路 | 实例名 | 器件型号 | 现网表值（故障态） | **Step 02 目标参数（`W / L / m` 或 `segL / segW / m`）** | 预期电学值 / 作用 |
|---|---|---|---|---|---|
| `BANDGAP` | `Q100` | `pnp_v_5v_1x1` | `m=1`（$\Delta V_{BE}=0$） | **`m=8`** | 8:1 发射极阵列，$\Delta V_{BE}=53.75\text{ mV}$ |
| `BANDGAP` | `Q300, Q200` | `pnp_v_5v_1x1` | `m=1` | **`m=1`** | 基准单管 PNP 与启动 PNP |
| `BANDGAP` | `R61, R62` | `res_pp1_hsr_1k` | `64.77 kΩ`（8× 偏大） | **`segL=8.097u, segW=1.000u, m=1` (`8.097 kΩ`)** | 相等支路电阻，$I_1=I_2\approx 30\text{ µA}$ |
| `BANDGAP` | `R59` | `res_pp1_hsr_1k` | `14.36 kΩ` | **`segL=3.591u, segW=2.000u, m=1` (`1.795 kΩ`)** | PTAT 电流设定电阻 |
| `BANDGAP` | `R52` | `res_pp1_hsr_1k` | `54.91 kΩ` | **`segL=6.864u, segW=1.000u, m=1` (`6.864 kΩ`)** | `VBN` 基准电流注入（`I(M94) ≈ 55 µA`） |
| `BANDGAP` | `R57 / R53` | `res_pp1_hsr_1k` | `11.86 kΩ / 2.49 kΩ` | **`R57: 2.966u/2.0u/m=1 (1.483 kΩ)`；`R53: 1.244u/2.0u/m=2 (311 Ω)`** | `1.8 V` 带隙基极分压（可按实测微调） |
| `BANDGAP` | `M758` | `pch_svt_iso_1p8v` | `W=30.9u, L=600n, m=12` | 保持（$W_{\text{tot}}=370.8\text{ µm}$） | 带隙 PMOS 调整输出管 |
| `BANDGAP` | `M94, M93` | `nch_svt_iso_1p8v` | `W=41.3u, L=1.5u, m=1` | 保持（`VBN` 镜流基准） | 长沟道高 $r_o$ 偏置基准 |
| `FLEXIBLE_REF` | `R28, R29, R30, R31` | `res_pp1_hsr_1k` | `L=1.3u, W=52.5u`（**`24.76 Ω` 短路！**） | **`segL=5.048u, segW=1.000u, m=1` (`5.048 kΩ`)** | **反倒置根治 `19.8 mA` 短路**，`2:1` 差分反馈桥 |
| `FLEXIBLE_REF` | `R17..R25`（9 颗） | `res_pp1_hsr_1k` | `11.22 kΩ` | **`segL=2.806u, segW=2.000u, m=1` (`1.403 kΩ`)** | `VCM` 满量程分压串（`0.5× / 1×` 档位） |
| `DIFF_AMP` | `R27, R32` | `res_pp1_hsr_1k` | `L=1.3u, W=52.5u`（**`24.76 Ω` 倒置！**） | **`segL=5.048u, segW=1.000u, m=1` (`5.048 kΩ`)** | **反倒置恢复 PMOS cascode `M24/M25` 栅偏置 `~0.35 V`** |
| `DIFF_AMP` | `R15, R13` | `res_pp1_hsr_1k` | `107.0 / 108.6 kΩ` | **`segL=5.350u / 5.429u, segW=1.000u, m=1` (`5.35 / 5.43 kΩ`)** | `C20_PLUS` 中点基准（`VDD2!/2 = 0.90 V`） |
| `DIFF_AMP` | `R9, R10` | `res_pp1_hsr_1k` | `39.0 kΩ` | **`segL=3.900u, segW=2.000u, m=1` (`1.950 kΩ`)** | 栅偏置拉高/拉低电阻 |
| `DIFF_AMP` | `M4 / M14 / M759` | `pch/nch_svt_iso_1p8v` | `W=31u, L=350n, m=30 / 18 / 2` | 保持（若 M4 纹波偏大，将 `M759` `m=2 → 8` 增强 `REFL` 吸收） | `REFH`/`REFL` 推挽输出与 CMFB 调节管 |
| `DIFF_AMP` | `M29, M30` | `pch_svt_iso_1p8v` | `W=38.7u, L=4.1u, m=4` | 保持（低失调差分输入对） | 面积大、$1/f$ 噪声与失调极低 |
| `AMP1` | `R14 / C16` | `res_1k / cap_mim` | `28.86 kΩ` / `4u×4u` | **`R14: 3.607u/1.0u (3.607 kΩ)`；`C16: S2v3 真实边长`** | `REF_BUF` 密勒零点抵消网络 |
| `RES1, RES2` | 32 颗串联电阻 | `res_pp1_hsr_1k` | `10 kΩ/段`（`160 kΩ`/串） | **`segL=2.000u, segW=1.000u, m=1` (`2.0 kΩ`/段, `32 kΩ`/串)** | 兼顾低静态电流（`7.8 µA`）与快速中点跟踪 |

#### 4. Stage M1 退出门禁
- `I(VDD2!) < 1.5 mA`（此前 `19.8 mA` 降低 >13×）；`VCM = 0.900 V ± 30 mV`；`-40..85 °C` 温漂 `< 50 ppm/°C`；`SENSE_IN = 0 V` 时 `REFH ≈ 1.15 V`、`REFL ≈ 0.65 V`、中点 `(REFH+REFL)/2 = 0.90 V ± 30 mV`；`1.5 pC` 脉冲负载下 `C_dec = 100 pF` 单拍结束回落误差 `< 1.0 mV`（若超标则按创新 M4 在 `REFH`/`REFL` 并联 Class-AB FVF 局部缓冲）；`0` SOA。

---

### Stage M2：`BIAS1` 与 `BIAS2`（双工况偏置树与创新 M3 功耗缩放）

#### 1. 电路搭建（`tb_m2_bias_mode.scs`）
- 同时实例化 `BIAS1`（服务 `SHA`）与 `BIAS2`（服务 `AMPLIFIER1`），扫 `IREF ∈ {5, 10, 20, 60} µA` 及 4 档控制字 `(ADJ10, ADJ11) ∈ {00, 01, 10, 11}`。

#### 2. 电阻修复与双工况设计选取表

| 子电路 | 实例名 | 现网表值（故障态） | **Step 02 目标参数** | 双工况设计意义（创新 M3 功耗弹性） |
|---|---|---|---|---|
| `BIAS1` | `R74, R75` | `3.96 kΩ`（20×） | **`segL=1.000u, segW=2.524u, m=2` (`198.1 Ω`)** | 精准匹配 `SHA` 主级退化比例（`m=2` vs `m=18` → `9:1`） |
| `BIAS2` | `R216, R217, R218` | `10.83 kΩ`（20×） | **`segL=1.083u, segW=2.000u, m=1` (`541.7 Ω`)** | 恢复 `M464/M466/M468` PMOS 偏置支路线性度 |
| `BIAS2` | `R213` | `12.17 kΩ`（20×） | **`segL=1.217u, segW=2.000u, m=1` (`608.3 Ω`)** | 恢复 `VBN_2` 共源共栅偏置电平 |
| **工况 A（陀螺主线）** | `IREF = 10 µA`, `ADJ=00` | — | **`I_tail(SHA) = 64 × 10 µA = 640 µA`** | `10.88 MS/s` 陀螺超低功耗档（全片 `~7 mW`） |
| **工况 B（高速对照）** | `IREF = 60 µA`, `ADJ=00` | — | **`I_tail(SHA) = 64 × 60 µA = 3.84 mA`** | `80 MS/s` 商业高速对照档（GBW 提升 `~2.4×`） |

#### 3. Stage M2 退出门禁
- `IREF` `5→60 µA` 下 `VBN1 / VBP1 / VBP2 / VBN_1 / VBN_2 / VBP_1 / VBP_2` 单调无饱和，4 档 `ADJ10/ADJ11` 产生清晰步进电流缩放，`0` SOA。

---

### Stage M3：`SHA + AMP3 + AMP4 + CMFB`（先理想 Verilog-A CMFB 3 环 `STB`，再挂真实 SC `CMFB`）

#### 1. 两步隔离台架搭建（彻底解耦主运放与开关电容 CMFB）
- **M3a（`tb_m3_sha_stb3loop.scs` — 隔离 DC / 3 环 `STB` / `AC` / `Noise`）**：
  - 差分负反馈网络：由我们在真实 `SHA` 网表核定的非反相极性（`VI_P ↑ → M171 ↑ → M170_S ↓ → VO_N ↓`，`VO_P ↑`），用匹配电阻 `R_INP/R_INN = 100 kΩ` 与 **`R_FBP (VO_N_FB ↔ VI_P) = 100 kΩ`、`R_FBN (VO_P_FB ↔ VI_N) = 100 kΩ`** 构成 $\beta = 0.5$ 严格负反馈（直流偏置自然锁定 `VI_P = VI_N = VO_P = VO_N = 0.90 V`）。
  - 负载电容修正：`C_LP (VO_P, 0) = 4.0 pF`、`C_LN (VO_N, 0) = 4.0 pF`（对应 Stage-1 真实 `3.58 pF + 寄生` 单端负载，纠正原 `tb_bench.py` `12.75 pF` 过重问题）。
  - 共模环路：挂接 **`va_cmfb_ideal.va`**（`vcm_ref=0.90, v_nom=0.55, a_cm=40, pol=+1.0` 正极性匹配 NMOS 下沉管 `M180/M240`）。
  - 原生环路探针：在 `VO_P → VO_P_FB` 插 **`IP_DM_P`** 跑 `stb_dm`，在 `VCMFB_DRV → VCMFB` 插 **`IP_CM`** 跑 `stb_cm`，并以 `(VO_P VO_N)` 为输出端、`V_ID` 为输入源跑 `noi_dm`（`1 Hz – 100 MHz` 积分噪声）。
- **M3b（`tb_m3_sha_cmfb_tran.scs` — 真实开关电容 `CMFB` 协同锁相）**：
  - 拆掉 `va_cmfb_ideal`，挂接 `mypipe2255_v1/CMFB` 与 `va_clk_stim.va`（`10.88 MS/s`），注入 `1 MHz / 50 mV` 差分正弦波跑 `32` 周期瞬态，验证 `VCMFB` 经开关电容刷新后将 `0.5*(VO_P + VO_N)` 锁在 `0.90 V ± 25 mV`。

#### 2. `SHA` 主级 + `AMP3` + `AMP4` + `CMFB` 逐管/逐阻/逐容定标表

| 子电路 | 实例名 | 器件型号 | 现网表值 | **Step 02 目标参数** | 工况 A (`IREF=10 µA`) / 物理角色 |
|---|---|---|---|---|---|
| `SHA` | `R66`（**漏修真凶!**） | `res_pp1_hsr_1k` | **`440.17 Ω` (`10.3u/1.3u, m=18`)** | **`segL=1.000u, segW=10.000u, m=2` (`50.0 Ω`)** | 与 `R67` 完全对称，消除左/右臂 `8.8×` 失调 |
| `SHA` | `R67, R70, R71, R90, R137` | `res_pp1_hsr_1k` | `50.0 Ω` | **`segL=1.000u, segW=10.000u, m=2` (`50.0 Ω`)** | 上/下退化电阻，压降仅 `~16 mV @ 320 µA` |
| `SHA` | `M171, M420` | `nch_svt_iso_1p8v` | `W=15.4u, L=350n, m=60` | 保持（$W_{\text{tot}}=924\text{ µm}$） | 主差分输入对，$I_D=320\text{ µA}$, 弱反型高 $g_m/I_D \approx 22\text{ V}^{-1}$, $g_m \approx 7.0\text{ mS}$ |
| `SHA` | `M277` | `nch_svt_iso_1p8v` | `W=10.2u, L=700n, m=128` | 保持（$W_{\text{tot}}=1305.6\text{ µm}$） | 主尾电流源（`64×` `BIAS1/M302`），$I_{\text{tail}} = 640\text{ µA}$ |
| `SHA` | `M178, M170` | `pch_svt_iso_1p8v` | `W=17.2u, L=350n, m=72` | 保持（由 `AMP4` 增益提升） | 顶折 PMOS 共源共栅管 |
| `SHA` | `M181, M242` | `nch_svt_iso_1p8v` | `W=10.2u, L=350n, m=60` | 保持（由 `AMP3` 增益提升） | **下侧 NMOS 共源共栅管（修复 `AMP3` 后栅压从 `0 V` 恢复至 `~0.85 V` 导通！）** |
| `SHA` | `M180, M240` | `nch_svt_iso_1p8v` | `W=15.4u, L=350n, m=72` | 保持（栅接 `VCMFB`） | 底部 CMFB 受控电流沉（$I_D \approx 320\text{ µA}$） |
| `AMP3` | **`R81, R125`**（**夹断元凶!**） | `res_pp1_hsr_1k` | **`17.67 kΩ` (`10.6u/0.6u, m=1`)** | **`segL=1.767u, segW=2.000u, m=1` (`883.5 Ω`)** | 电平移位电阻；压降从 `1.77 V` 降至 `~50–88 mV`，**立刻解锁 `U2_VO_P/N`！** |
| `AMP3` | `R72, R277, R123, R124` | `res_pp1_hsr_1k` | **`7.92 kΩ` (`10.3u/1.3u, m=1`)** | **`segL=1.000u, segW=2.524u, m=1` (`396.2 Ω`)** | PMOS 负载源极退化电阻（恢复 `50 Ω/sq` 等效值） |
| `AMP4` | `R79, R126` | `res_pp1_hsr_1k` | **`2.64 kΩ` (`10.3u/1.3u, m=3`)** | **`segL=1.000u, segW=2.524u, m=3` (`132.1 Ω`)** | `AMP4` PMOS 负载退化电阻 |
| `AMP4` | `R83, R129` | `res_pp1_hsr_1k` | **`4.89 kΩ` (`8.8u/0.6u, m=3`)** | **`segL=1.467u, segW=2.000u, m=3` (`244.5 Ω`)** | 与 `C78/C79` 串联的密勒调零电阻（防高频双极点振铃） |
| `AMP4` | `C78, C79` | `cap_mim_m3m4_1f` | `4u×4u`（`17.6 fF`） | **S2v3 真实 `s` 复原边长** | 辅助运放主极点补偿电容（保障 `AMP4` 副环 `PM > 65°`） |
| `CMFB` | `R138` / `R140` | `res_pp1_hsr_1k` | **`7.92 kΩ` / `1.98 kΩ`** | **`R138: 1.585u/2.0u/m=2 (396 Ω)`；`R140: 1.0u/2.524u/m=4 (99 Ω)`** | 并联 `79.2 Ω`，与 `M348 (m=20)` 配套 |
| `CMFB` | `R142, R143` | `res_pp1_hsr_1k` | **`7.92 kΩ` × 2 串** | **`segL=1.000u, segW=2.524u, m=1` (`396 Ω` × 2 串 = `792 Ω`)** | 与 `M351 (m=2)` 精确保持 **`10.000:1`** 镜像比例！ |

- **微调预案（如实测双极点裕度不足）**：在工况 A（$10\text{ µA}$, $g_m \approx 7\text{ mS}$, $C_L=4\text{ pF}$）下，理论单位增益带宽 $f_u \approx \frac{g_m}{2\pi C_L} \approx 278\text{ MHz}$（足够 `10.88 MS/s` 建立 $\tau = 1/(2\pi\beta f_u) \approx 1.1\text{ ns}$，半周期 `44 ns` 可达 `38τ`，远超 14-bit 所需的 `10.4τ`！）。若 `stb_dm` 因 `AMP3/AMP4` 辅环过慢出现增益提升双极点（`PM < 55°`），将 `IREF` 提至 `15–20 µA` 或微调 `AMP4/C78,C79` 降 `20%` 即可拉回 `PM ≥ 65°`。

#### 3. Stage M3 退出门禁
- **M3a**：`VO_P ≈ VO_N = 0.90 V ± 15 mV`、`U2_VO_P/N > 0.65 V`（`M181/M242` 饱和导通）、`DC Gain ≥ 65 dB`、`stb_dm` & `stb_cm` 相位裕度 **`PM ≥ 55°`**、积分输入折算噪声 `< 40 µVrms`、`0` SOA。
- **M3b**：挂真实 `CMFB` 跑 `32` 拍瞬态，`0.5*(VO_P+VO_N)` 稳定锁定 `0.90 V ± 25 mV`，差分信号无削顶、无自激。

---

### Stage M4：`INPUT_SH + BOOTSTRAP + CLK_BUF`（自举采样线性度与创新 M1 跨窗保护槽硬清零）

#### 1. 电路搭建（`tb_m4_ish_tran_m1.scs`）
- 实例化完整 `INPUT_SH`（内部含 `SHA + CMFB + BOOTSTRAP + CLK_BUF`），由 `va_clk_stim.va` 分别执行：
  - **测试 A（`stim_mode=0` 满幅正弦）**：$f_s = 10.88\text{ MS/s}$，$V_{\text{pp,diff}} = 0.90\text{ V}$，$f_{\text{in}} = 1.0\text{ MHz}$，核查 `BOOTSTRAP` 抬压波形 `U2__HVCK1 / U2__HVCK2` 满足 $V_{GS} \approx 1.8\text{ V}$ 恒定（不随输入电压调制，且 5 V 厚氧管 `VGS/VGD/VDS < 5.0 V` 零 SOA）、采样建立精度及 HD3 `< -82 dBc`。
  - **测试 B（`stim_mode=2` 创新 M1 跨窗保护槽硬清零）**：先连续 8 拍注入 `+0.45 V`（模拟压电驱动窗饱和残余），随后插入 `2` 拍保护槽复位（`WIN_RST=1.8 V`，在 `CLK` 门控中拉高 `_CLK` 使 `M169/M422/M168` 强制短接 `VI_P/VI_N` 至 `VCM` 并泄放 `C12/C13` 记忆电荷），再切入 `10 mV` 微弱检测信号；用 `va_adc_capture.va` 逐拍记录首拍至第 10 拍的 `VO_P - VO_N`，直接量化跨窗首拍残差（目标 `< 0.05 LSB14 = 3 µV` 相对稳态）。

#### 2. 逐管与逐容定标核查表

| 子电路 | 实例名 | 器件型号 | **Step 02 核定参数** | 关键物理核查点 |
|---|---|---|---|---|
| `INPUT_SH` | `M450, M113` | `nch_svt_iso_5p0v` | `W=18.5u, L=500n, m=20`（$W_{\text{tot}}=370\text{ µm}$），**`B=S (C12_MINUS/C13_MINUS)`、`ISO=VDD2!`、`SUB=GND1!`** | 顶极板主采样开关，$R_{\text{on}} \approx 18\text{ }\Omega$，$RC = 90\text{ ps}$，厚氧耐压 `5 V` |
| `INPUT_SH` | `M119, M117` | `nch_svt_iso_5p0v` | **`W=10.1u, L=500n, m=14`**（`M119` 已由 `350n/10.1u` 倒置修复！） | 保持相反馈 NMOS 开关，与 `M120/M137` (`pch W=20.3u, L=500n, m=14`) 组成对称 CMOS 传输门 |
| `INPUT_SH` | `M169, M422, M168` | `nch_svt_iso_5p0v` | `W=15.4u, L=500n, m=11`（`B=GND1!`） | 虚地与差分短接复位开关——**创新 M1 物理载体**：增加 `OR(win_rst, _CLK)` 门控即可在保护槽零额外面积彻底洗清 `C12/C13` 电荷记忆！ |
| `INPUT_SH` | `C12, C13` | `cap_mim_m3m4_1f` | **`67.59 µm × 67.59 µm, m=1` (`5.00 pF` 每侧)** | 由 S2v3 恢复，$kT/C$ 差分采样噪声仅 `28.8 µVrms`（满足 >13.5-bit 噪声底） |
| `BOOTSTRAP` | `M157, M463` | `pch_svt_iso_5p0v` | `W=10.2u, L=500n, m=6`，**`B=S (C3_PLUS/C4_PLUS)`、`SUB=GND1!`** | 自举电荷泵输出隔离 PMOS，保持浮动 N-well 防止抬压时阱二极管正偏钳位 |
| `BOOTSTRAP` | `C3, C4, C11, C14` | `cap_mim_m3m4_1f` | **S2v3 真实 `s` 复原边长**（非 `4u×4u`！） | 自举升压泵电容（`4u×4u` 时容值过小根本抬不起 `M450/M113` 栅容！） |

#### 3. Stage M4 退出门禁
- `HVCK1/HVCK2` 峰值抬升至 `~2.3–2.7 V`（`V_in + VDD2`），0 SOA 违例；满幅跟踪增益 `0.98–1.01`、THD `< -78 dB`；M1 保护槽启用前后首拍阶跃建立误差明显压低（启用后首拍残余相对第 8 拍稳态误差 `< 1 mV` → 微调复位时序至 `< 0.05 LSB14`）。

---

### Stage M5：`PIPELINED_ADC_STAGE1`（`AMPLIFIER1 + VCMFB1 + AMP5 + AMP6 + DAC1 + ADC1 + COMPARATOR`）

#### 1. 电路搭建（`tb_m5_stage1_65pt.scs`）
- 施加 `REFH=1.15 V, REFL=0.65 V, VCM=0.90 V`（隔离验证 Stage-1 本体），由 `va_clk_stim.va` 工作在 **`stim_mode=1`（65 点同步阶梯波，`[-0.45 V, +0.45 V]`，每点保持 `2` 拍，预热 `4` 拍，总计 `136` 拍 ≈ `12.5 µs @ 10.88 MS/s`）** 驱动 `INP/INN`；输出接 `1.2 pF` 单端负载电容（模拟后级 `SAR11` CDAC）与 **`va_adc_capture.va`**，自动在每拍 `CLK2` 下降沿将 `(vin_diff, vres_diff, vres_cm, D13..D10_A, code4)` 写入 **`stage1_65pt.csv`**。
- 直接把 `stage1_65pt.csv` 喂给本工程已验收的 [`research/mypipe_calibration_20261130/mypipe_residue_cal.m`](../research/mypipe_calibration_20261130/mypipe_residue_cal.m)，一步提取实际晶体管级 Stage-1 的**精确级间增益 $G_1$、15 个子 DAC 权重误差、比较器失调与非线性残差（INL/DNL）**！

#### 2. 逐管、逐阻与逐容定标核查表

| 子电路 | 实例名 | 器件型号 | 现网表值 | **Step 02 目标参数** | 关键物理角色与验算 |
|---|---|---|---|---|---|
| `STAGE1` | **`C45, C49`**（**v2 致命 Bug!**） | `cap_mim_m3m4_1f` | v2 误缩为 `223.7 fF`（$G_1=16$） | **`14.8629 µm, m=4` (`895.0 fF` 每侧)** | MDAC 反馈电容 $C_f = 4 C_u$，精确恢复单侧增益 $G_1 = \frac{16 C_u}{4 C_u} = \mathbf{4.000}$ |
| `DAC1` | `C29..C44, C53..C68`（32 颗） | `cap_mim_m3m4_1f` | `4u×4u`（`deck_greal`） | **`14.8629 µm, m=1` (`223.74 fF` 每颗)** | 15+1 单位电容阵列，单侧 $C_s = 16 C_u = 3.58\text{ pF}$ |
| `DAC1` | `C27, C278` | `cap_mim_m3m4_1f` | v2 误缩为 `1.276 µm` | **`14.8629 µm, m=102` (`22.82 pF` 每颗)** | `REFH`/`REFL` 局部电荷池 |
| `AMPLIFIER1` | `R226, R236` / `R244..R247` | `res_pp1_hsr_1k` | `40 Ω` / `80 Ω` | 保持 **`40.0 Ω` (`12.5u/1.0u, m=2`) / `80.0 Ω` (`12.5u/1.0u, m=1`)** | 顶折主运放退化电阻（已通过 G8b） |
| `AMPLIFIER1` | `M194, M195`（输入对）等 | `nch/pch_svt_iso_1p8v` | 已统一 `1.8 V` 器件 | 保持（由 `BIAS2` 供电，`IREF2 = 10–20 µA`） | 级间残差运放，内部已含 `VCMFB1` |
| `AMP6` | **`R221, R233`** | `res_pp1_hsr_1k` | **`6.08 kΩ` (`7.3u/0.6u, m=2`)** | **`segL=1.217u, segW=2.000u, m=2` (`304.2 Ω`)** | `AMP6` PMOS 负载源极退化（**此前滞留 20×，现根治！**） |
| `AMP6` | **`R227, R239`** | `res_pp1_hsr_1k` | **`9.80 kΩ` (`19.6u/0.4u, m=5`)** | **`segL=4.900u, segW=2.000u, m=5` (`490.0 Ω` × 2 并 = `245 Ω`)** | `AMP6` 尾电流退化（**此前滞留 20×，现根治！**） |
| `AMP5` | `M714, M673, M717, M677, M711, M678` | `nch/pch_svt_iso_1p8v` | `W=20.7u/16.6u, L=350n` | 保持，在 M5 若出现振铃则在 `VO_P/VO_N` 并联 `150 fF` 补偿电容 | `AMPLIFIER1` 下侧增益提升辅运放 |
| `ADC1` | `R148..R179`（32 颗电阻梯） | `res_pp1_hsr_1k` | `10 kΩ/段`（`320 kΩ` 总长） | **`segL=2.000u, segW=1.000u, m=1` (`2.0 kΩ`/段, `64 kΩ` 总长)** | 降 5× 抑制比较器回踢 RC，同时直流电流仅 `7.8 µA` |
| `COMPARATOR` | `C1, C2, C3, C4` | `cap_mim_m3m4_1f` | `4u×4u`（`deck_greal`） | **S2v3 真实 `s` 复原（`~7.09 µm / 54.4 fF`）** | 子 Flash 比较器输入自调零采样电容 |

#### 3. Stage M5 退出门禁
- `stage1_65pt.csv` 呈现清晰完整的 16 段锯齿残差曲线（15 个跳变点单调无漏码，残差峰峰值稳定在 `[-0.50 V, +0.50 V]` 无削顶）；
- 拟合级间斜率 $G_1 \in [3.85, 4.10]$；`VCM` 稳定在 `0.90 V ± 30 mV`；`0` SOA；`mypipe_residue_cal.m` 校准后线性残差 `< 0.5 LSB14`。

---

### Stage H：`my2255-Hybrid` 14-bit 顶层闭环（`H1–H2` Verilog-A 11b SAR 首通 → `H3–H4` 晶体管级 SAR11）

#### 1. `H1–H2`：零阻力 14-bit 顶层相干 FFT（`tb_h2_top_hybrid14.scs` + `tb_fft.py`）
- 用 **`va_sar11_backend.va`** 直接替换 `mypipe2255_v1/Top` 中的 4-bit 终端 Flash **`U8`（`PIPELINED_ADC_STAGE2`）**，接入全晶体管级 `FLEXIBLE_REFERENCE + INPUT_SH + PIPELINED_ADC_STAGE1`；
- 先跑 `N=256, M=11` 快检（`~24 µs` 瞬态），再跑 `N=1024, M=19`（`~95 µs`）与 `N=4096, M=73`（`~378 µs`）相干 FFT，直出 `hybrid14_fft.csv` 经纯标准库 **`tb_fft.py`** 产出 SNDR/SNR/SFDR/THD/ENOB JSON 门禁报告。
- **阶段验收门禁（G-H2）**：未校准 `ENOB ≥ 11.0 bit, SFDR ≥ 78 dB`；套用 `mypipe_residue_cal.m` 静默槽前台/后台校准后 **`ENOB ≥ 12.2 bit (SNDR ≥ 75.2 dB), SFDR ≥ 86 dB`**，全芯片功耗 **`≤ 9.0 mW @ 10.88 MS/s`**。

#### 2. `H3`：晶体管级 11-bit 异步 SAR ADC 后端逐管定标表（待 `G-H2` 绿灯后落图）
在 DBH `1830an18ba` `1.8 V` 下，11-bit SAR 后端仅需处理经 Stage-1 `4×` 放大后的残差（单侧 $G_1 = 16 C_u / 4 C_u = 4.000$，1-bit 冗余重合后 `4b + 11b → 14b` 满量程覆盖），其输入折算噪声与失配均被 Stage-1 衰减 `4×`（$16\times$ 功率衰减），故可采用超低功耗 `0.45 mW` 紧凑晶体管级实现：

| `SAR11` 子模块 | 关键器件 / 实例规划 | 型号（`1830an18ba`） | **推荐尺寸（`W / L / m` 或 `side / m`）** | 关键指标核算 |
|---|---|---|---|---|
| **桥接差分 CDAC** | 单位电容 `C_u`（5b MSB + 6b LSB 含 1b 冗余） | `cap_mim_m3m4_1f` | **`4.20 µm × 4.20 µm` (`C_u = 19.3 fF`)**，MSB 总容 `1.24 pF`/侧（总采样 $C_{\text{tot}}=1.24\text{ pF}$） | 满足 DRC `≥4.0 µm`；单端 $kT/C$ 噪声 $57.8\text{ µV}_{\text{rms}}$，折合到 ADC 输入仅 **`14.5 µVrms`**（远低于前端 `28.8 µVrms`！） |
| **自举采样开关** | `M_sw_p, M_sw_n` | `nch_svt_iso_5p0v` | `W=6.0u, L=500n, m=4`（$W_{\text{tot}}=24\text{ µm}$, `B=S`） | $R_{\text{on}} \approx 140\text{ }\Omega$，$\tau = 170\text{ ps}$，`44 ns` 采样相可达 `>250τ` 零跟踪误差 |
| **双尾动态比较器** | 预放尾管 `M_tail1` | `nch_svt_iso_1p8v` | `W=4.0u, L=180n, m=2` | 预放跨导高、单次翻转能耗 `< 80 fJ` |
| **双尾动态比较器** | 预放差分输入对 `M_in1, M_in2` | `nch_svt_iso_1p8v` | **`W=8.0u, L=240n, m=4`**（$W_{\text{tot}}=32\text{ µm}$） | $3\sigma$ 失调 `< 12 mV`（被冗余全覆盖），噪声 `< 90 µVrms`（折合输入 `22.5 µVrms`） |
| **双尾动态比较器** | 再生锁存交叉对 `M_ln1/2`, `M_lp1/2` | `nch/pch_svt_iso_1p8v` | `nch W=3.0u/180n m=2`；`pch W=5.0u/180n m=2` | 再生时间常数 $\tau_{\text{reg}} \approx 45\text{ ps}$，11 次异步比较总耗时 `< 18 ns`（远小于 `44 ns` 半周期） |
| **异步 SAR 逻辑** | 动态移位寄存器 + DFF + 延时链 | `nch/pch_svt_iso_1p8v` | `nch W=1.0u/180n`, `pch W=2.0u/180n` | 11 拍异步控制总动态功耗 `< 180 µW @ 10.88 MS/s` |
| **H4 签核** | PVT（`tt/ff/ss/fnsp/snfp` × `-40/27/85°C` × `±5% VDD`）+ 100 次 MC | 全顶层 `my2255-Hybrid` | 全晶体管级 | 最坏角 `ENOB ≥ 11.8 b`（校后）、0 SOA、全片功耗 `< 9.5 mW` |

---

### Stage K2–K3（平行支线）：`mypipe2217_b1 / b2`（16-bit 宽动态对照路线）

依托本轮已通过的 **`Stage K1 (power_map_2217.json)`（232 cells / 2,323 条精确映射、0 误短）**，在不阻塞 `my2255-Hybrid` 主线的前提下推进：
1. **Stage K2（安全克隆与四项清零）**：克隆 `mypipe2217 → mypipe2217_b1`（原库零触碰），依次运行：① `tb_fix_cap_from_s_v3.il`（无 `m` 除数修复 432 颗 MIM）；② `tb_fix_body_iso_sub.il` + 精确 `BULK_FOLLOW_S`（`SH_AMP/{M1288,M3263,M1149,M3265,M1211,M921,M1214}`）；③ 3.3 V 前端（`SH_AMP` + `BOOTSTRAP*` 全留 `5p0v` 器件且 `L ≥ 500 nm`、`AMP4/R219,R771 = 160 Ω` B1 / `110 Ω` B2）+ 1.8 V 后端转换与三类电阻定标；④ `tb_deck_v3.py --family 2217 --power-map power_map_2217.json` 验收 `Gate G-Real (2217)`（目标 `G0–G8` 全 0 + `G9` 真通电 0 SOA）。
2. **Stage K3（`SH_AMP` + `SH_BIAS` + `Stage1` 独立台架）**：按 [`google_md/06`](06_基于my2217与my2255的路线研判_前沿创新_全管公式推导与Virtuoso仿真计划_20261204.md) 电荷域缩放 $g_1 = 2.909$ 验证 `3.3 V` 前端 `SFDR ≥ 92 dB` 与 `1.8 V` 后端无 SOA 衔接。

---

## 4. 本次下发服务器实验技能包（`mems_ctrl/02`）验证实证

[`mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/`](../mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/README.md) 共交付 **12 个自包含文件**，在提交前已于本地完成全部 **8 项静态与端到端实跑校验**：

1. **真实服务器 `tb_lint.py` 校验**：`tb_fix_cap_from_s_v3.il`（`6/6 OK`）、`tb_fix_analog_res_all.il`（`6/6 OK`）、`tb_fix_dlib_sizing_v2.il`（`1/1 OK`）全部 `depth=+0, negative=[], str=False`。
2. **`py_compile` 字节码编译**：`tb_deck_v3.py`、`tb_bench_va.py`、`tb_fft.py` 全部 `OK`（零第三方/无 `numpy` 依赖）。
3. **`bash -n` 语法校验**：`run_step02_stageM.sh`（自动集成 `tb_run.sh` 锁清理、支持 `DRY_RUN=1/0` 与 `ocean` 导出网表）退出码 `0`。
4. **Verilog-A 结构校验**：全部 5 个 `.va` 模块均包含 `constants.vams`/`disciplines.vams`，`module/endmodule`、`begin/end`、括号 100% 平衡，且严格遵循无条件 `transition()`（规避 `ahdlcmi` 条件模拟算子告警）。
5. **端到端实网表跑测（`tb_deck_v3.py` 实跑服务器 `deck_2255v1_dc_greal.scs`）**：实测精确修补 `178/180` 颗有效电阻（`res_fixed=12` 含 `SHA/R66=50 Ω`、`res_unswapped=6` 含 `R28..R31/R27/R32=5.048 kΩ`、`res_global_scaled=160` 含 `AMP3/R81,R125=883.5 Ω`）+ `BANDGAP/Q100 m=8`，并保留 `BYPASS/{R11,R12}` 原值。
6. **端到端 7 台架生成校验（`tb_bench_va.py --bench all`）**：`tb_m1_ref_dc_tran.scs` 至 `tb_h2_top_hybrid14.scs` 全部生成成功，首行 `//` 标题、第 2 行 `simulator lang=spectre`、第 3 行 `global 0 G! GND1! P! VDD1! VDD2!`。
7. **纯 Python FFT 精度自检（`tb_fft.py`）**：对 `1024` 点 `M=19` 理想 14-bit 相干正弦实测 `SNDR=85.53 dB, SFDR=101.34 dB, ENOB=13.92 b | PASS`（与理论值 `85.8 dB` 吻合）。
8. **编码纪律校验**：12 个文件全部为 **UTF-8 无 BOM + 纯 LF（`\n`）**，`CR=0, BOM=0`。

---

## 5. 上机最小执行指令与回传清单

在 Linux 服务器 `mems` 上传 `mems_ctrl/02_stageM_veriloga_res_cap_fix_2255_20261208/` 后，仅需两行命令即可闭环验证：

```bash
# 第一步：零修改 OA 预演 + 网表层全量跑通 M1..M5（立刻验证 SHA 解锁、M1 电流降 13 倍与 Stage-1 65 点曲线！）
DRY_RUN=1 bash /mnt/data/anqi/aq_pipeline/mypipe/document/tb/step02_stageM/run_step02_stageM.sh

# 第二步：确认 log_m1..m5 绿灯后，将 S2v3 / 三类电阻 / Q100 / DLIB v2 正式落盘 OA 并可选跑 H2 14-bit FFT
DRY_RUN=0 RUN_H2=1 N_FFT=256 M_BIN=11 bash /mnt/data/anqi/aq_pipeline/mypipe/document/tb/step02_stageM/run_step02_stageM.sh
```

**下轮回传至 `G:\HRG_WA\MEMS_md\tb\results\step02_stageM\` 的核心文件**：
- `cap_audit_v3_2255_v1.csv`、`res_fix_2255_v1.csv`、`gate0_step02_2255v1.json`、`gate_g9_step02.json`；
- `log_m1_ref_dc_tran.txt`、`log_m2_bias_mode.txt`、`log_m3_sha_stb3loop.txt`、`log_m3_sha_cmfb_tran.txt`、`log_m4_ish_tran_m1.txt`、`log_m5_stage1_65pt.txt`；
- `benches/m4_ish_m1_capture.csv`、`benches/stage1_65pt.csv`（及可选 `benches/hybrid14_fft.csv` + `h2_hybrid14_fft.json`）。
