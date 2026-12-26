# Step-24 · `mypipe2217_b1` 100% 纯 OA 无条件前仿签核封口交付包（`PASS_OA_CLEAN_SIGNOFF_SCH`）

> **签核裁决（2026-12-26 服务器实机实测达成）**：
> - **`mypipe2217_b1/Top_Signoff`**（`P3-GOLD` 46 单元 100% 纯 Cadence OA、`2,435` 颗真实 DBH `1830an18ba` BSIM3v3 MOS + `2` 颗 BJT、零文本网表补丁、`deck_sha256 = 1fa75ba28db9022f...`）：**20/20 纯 OA 签核台架（19 项正式 + `13b` 反向时钟关断）全部 `0 err / 0 SPECTRE-17237 / 0 SPECTRE-4106 SOA`**，正式晋级并签发 **`PASS_OA_CLEAN_SIGNOFF_SCH`**。
> - 叠加 Step-23 已锁定的 **`mypipe2255_v1/Top_Signoff`**（21/21 纯 OA `0 err / 0 17237 / 0 SOA`），**双芯合计 `41/41` 套纯 OA 前仿签核台架实现 100% 全零错误、全零 SOA 违规**，且 6 座黄金原库零触碰。

---

## 1. Step-23 → Step-24 全部 3 项微抛光闭环实测对照

| 缺陷项 | Step-23 纯 OA 基线 | Step-24 晶体管级根治方案（100% 写入 `mypipe2217_b1` OA） | Step-24 纯 OA 实测结果 |
|---|---|---|---|
| **① Shutdown 关断漏电 (`13_ext_shdn`)** | `I33 = 6.88 mA`（`22.71 mW`），`15× COMP_BP_3V3` 锁存器中轨亚稳态 `Q=QB=1.334 V` | `COMP_BP_3V3` 新增 `ENB` 端口与 `M_sd_q` 下拉管（强制 `Q=0, QB=3.3 V` 无竞争）；`STAGE1` 新增 1 级 `NAND5_3IN(PHI1B, EV_D2, EN_S1)` 确保任意 `CLK_IN` 极性均关断评估脉冲 | `CLK=3.3V`: **`86 nW` (`15.20 nA`)**、`CLK=0V`: **`79 nW` (`15.28 nA`)**，**降耗 `264,000×`**，双极性 `0 SOA` |
| **② 5 角 PVT SOA 与 `SS` `DONE` (`08–12_pvt`)** | `SS`: `DONE=0/25`, `36 SOA`；`FF`: `1,662 SOA`；`SF`: `1,113 SOA`（Banba 启动管在 `SS/SF` 错锁拉高 `REFH_1V8` 致推顶 + `1p8v` 逻辑边沿过冲） | ① `BANBA_REF_2217_DUAL` 改 `B_TOP` 供电 CMOS 反相器启动 + `M_st_sd` 关断钳位 + `R_bg_z=14u/C_bg_m=30u m=6`（6/6 角精准锁定）；② `STAGE1` 加 `5p0v` 软钳位 `M_clmp_p/n`；③ `SL7_NAND2/NOR2` 加 `C_nm=3.5u`、`SL7_LATCH_NAND` 加 `C_q/C_qb=3u`、`SAR13_DT_COMP` 保持 `M_pr=m=4` 并加 `C_lnn/lnp=2.2u`、`DONEB/CONV_EN` 加 `C_dnb/C_ce=4.5u`；④ `SAR13` 精简 3 级 `RDY_B` 环路 + `SL7_NOR2_W` + 非对称时钟驱动 **`SL7_INV_CCK (Mp=4.0u, Mn=6.0u)`** + `SL7_INV4` 位锁存缓冲 + `CLK_SAR_TRACK_3V3 (R_d1=15.4u, R_d2=2.5u, R_d3=0.9u)` | **5/5 PVT 全部 `DONE = 25/25`、`0` 削波、`0` 零码、`0 SOA`**（`TT 80.58 / SS 60.66 / FF 79.39 / FS 79.42 / SF 80.36 dBFS`） |
| **③ `70.7 MHz` 欠采样削波 (`03_70m_64pt`)** | `4/64` 数字边界削波（`\|vres\|=0.854 V`），`SINAD = 63.40 dBFS / SFDR = 71.96 dBc`（SHA-less `310 ps` 孔径失配） | `TG5_ULTRA m=8→16`（保持 `MDAC_SLICE M_sp/M_sn=12u m=2` 不掉自举 `Vgs`）+ `COMP_BP_3V3 M_in=1.5u, C_p/C_n=7.5u×7.5u` 精确匹配 MDAC 与比较器输入时间常数 | **`0/64` 削波**（`\|vres\|=0.483 V`），跃升 **`+18.45 dB`** 至 **`SINAD = 81.85 dBFS / SNR = 83.86 dBFS / SFDR = 86.65 dBc` (`0 SOA`)**，全面超越 [`LTC2217.pdf`](../../google_md/54_aq_pipeline_Step24_2217纯OA全19套零SOA无条件前仿签核封口与双芯Signoff_Sch达标_20261226.md) 典型值！ |

---

## 2. 交付包文件清单

- **6 份最终定稿 `P3-GOLD` 16-bit 全实管电路源码**：`ckt_ota_sc_gbfc_3v3.scs`、`ckt_banba_ref_2217_dual.scs`、`ckt_sh_amp_2217_16b.scs`、`ckt_stage1_mdac_4p5b_2217.scs`、`ckt_sar13_red_180_2217.scs`、`ckt_pipe2217_top_16b.scs`。
- **纯 OA 构建与零补丁导出**：`build_2217_oa_sch.py`（自动建 46 单元 OA 原理图与符号，内置 8 座黄金原库写保护）、`export_2217_oa.ocn`。
- **一键执行、严审与本地验真**：`run_step24_2217_oa_signoff.sh`（默认 `DRY_RUN=1`）、`audit_step24_2217_oa.py`（13 项硬门禁 0 放宽）、`verify_step24_local.py`。
- **标配可视化 OA 仿真台架子包**：[`cadence_tb/`](cadence_tb/README.md)（7/7 `mypipe_tb_sch` 可视化 OA 原理图 + 2 套零负载被动 VA 观测器 + 4 套实时 IC618 OCEAN 脚本）。

## 3. 快速验真与复现

```bash
# 本地离线验真（无需 Cadence 许可，含 46 单元解析、SKILL 括号、CSV 复算与 13 项严审）
python3 verify_step24_local.py

# Linux 服务器只读预检
bash run_step24_2217_oa_signoff.sh

# Linux 服务器全量执行（OA 重建 + 可视化台架冒烟 + 20 项签核 + 严审）
DRY_RUN=0 BATCH=ALL bash run_step24_2217_oa_signoff.sh
```
