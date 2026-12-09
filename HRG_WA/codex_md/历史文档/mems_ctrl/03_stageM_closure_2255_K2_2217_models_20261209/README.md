> Codex 文档归档副本｜原路径：[mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/README.md](<../../../../mems_ctrl/03_stageM_closure_2255_K2_2217_models_20261209/README.md>)
> 来源提交：`366bcbb88348`；源 SHA256：`a5cbaa125bfda720986241b4467041aaf3f84ad277ffed60eddcbc702997f719`。历史结论须结合版本阅读。

# Step 03 — `mypipe2255_v1` Stage-M 闭环修复 + `mypipe2217_b1` Stage-K2/K3 交付包（2026-12-09）

> **目的**：彻底消除 Round-4 审计在 `MEMS_md/mypipe2255_tb`（`step02_stageM_run2 + E5b`）中暴露的 **5 项深层电路/台架/门禁根因**，并同步推进 `mypipe2217_b1` Stage K2/K3 落地；提供可直接导入 Virtuoso (`veriloga` view / `ahdl_include` / `spectre` subckt) 的 **5 个 Verilog-A 仿真模型** 与 **2 个 `1830an18ba` 晶体管级完整电路模型**。
> **红线**：黄金源库 `mypipe2255`、`LTC2255`、`mypipe2217`、`LTC2217` 永不修改；所有脚本默认 `DRY_RUN=1`，纯 UTF-8 无 BOM + LF 换行。

## 1. 解决的 5 项 Round-4 根因清单

| 编号 | Step-02 run2 暴露现象 | 根因（Round-4 证伪/定位） | 本步闭环修复 |
|---|---|---|---|
| **R4-1** | `G-M3b` 标记 `PASS`（`_EN=1.8 V`） | **假通过**：`_EN=1.8 V` 导通 `CMFB/M134` 短路 `IREF->GND1!`，总电流 `1.44 mA -> 20.01 uA`（SHA+CMFB 全关断），`VO` 靠 100k 电阻浮到 `0.90 V`！真根因是 `va_clk_stim` 把 `CLK2` 驱动成与 `CLK` 反相，违背 `INPUT_SH/CLK_BUF` 的同相延迟逻辑。 | `va_clk_stim_v2.va` (`clk_mode=0` 同相 `CLK/CLK1/CLK2`) + `_EN=0` 真激活 + `tb_post_step03.py` 强制 `I_supply >= 200 uA` 防关断门禁。 |
| **R4-2** | `M3a` 报告 `RTI = 11.5 nVrms` 且 `AMP4 PM = 337.4 deg PASS` | **双统计 Bug**：① 闭环 `4x100 kΩ` 台架电阻占 `73.12%` 噪声功率，且用闭环 `1063 uVrms` 错除以开环 `A0=92792` 导致 `46,396x` 分母错误；② `AMP4` 负相位裕度 `-22.59 deg` 绕回 `+337.41 deg` 被误判 `PASS`。 | `tb_m3a_sha_ol_noise.scs` 引入**零欧姆无噪跟随器**直测本征 `RTI` 噪声 + `tb_post_step03.py` 严格归一化 `PM in (-180, +180]`。 |
| **R4-3** | `M3a` `SHA PM = 28.1 deg @ 103.6 MHz`、`AMP4 PM = -22.6 deg` | **折叠节点极点 $f_{p2}=55\text{ MHz}$**：`SHA` 1.8V 管仍滞留 `L=500n` 且沿用 125 MS/s 巨宽 `4257 um`（$C_{\text{fold}}\approx 9\text{ pF}$）；`AMP4` 在 `10 uA` 下 `C78/C79=400 fF` 过大、`R83/R129=244.5 Ω` 过小。 | `tb_fix_2255_step03_oa.il` & 幂等 deck 补丁：`SHA` 含 `M277 (m=42)` 电流守恒等比 `/3` 缩容 + 信号管恢复 `L=350n`（`PM 28.1° -> 64°–69°`）；`AMP4 C78/C79 -> 8.50u (76 fF)`、`R83/R129 -> 1.20 kΩ`（`PM -22.6° -> >=72°`）。 |
| **R4-4** | `M5` `STAGE1` `code4 == 0`、`G1 = -0.427`、偶/奇跳变 `±0.238 V` | **时钟反相 + `RZ=0` 复位锁死**：`STAGE1` 要求 `CLK = _CLK1` 反相（`CLK=1` 采样/复位，`CLK1=1` 放大），且 `ENC1_2ND` 中 `RZ=0` 为低有效复位锁死输出！ | `va_clk_stim_v2.va` (`clk_mode=1` 反相 `CLK=_CLK1` + `rz_init_cyc=2` 后拉高 `RZ=1.8 V`) + `CLK1` 下降沿选通采样。 |
| **R4-5** | `M1` `VCM = 1.587 V`、`TC = 296 ppm/°C`、`I = 1.62 mA` | 原厂 `BANDGAP` 满足 $(1-\alpha)V_{\text{CM}}=V_{\text{BG}}\ge 1.20\text{ V}$，`1.8 V` 下缩 `R57` 反而把 `M758` 顶入三极管区。 | 双路线：① `BANDGAP R53=10 Ω / R57=40 kΩ` 稳压 `1.20 V`；② 新增完整晶体管级 **`ckt_bandgap_sub1v_180.scs`** Banba 电流模式亚 1V 带隙 + M4 单位缓冲器直出 `VCM=0.90 V / REFH=1.15 V / REFL=0.65 V`。 |

## 2. 交付文件总表（共 13 件）

### A. Verilog-A 仿真模型（5 件，可直接作为 Virtuoso `veriloga` 视图或 `ahdl_include`）
1. `va_clk_stim_v2.va` — 双模式非交叠时钟与激励源（`clk_mode=0` `INPUT_SH/CMFB` 同相；`clk_mode=1` `STAGE1/Top` 反相 + `RZ` 上电释放；`stim_mode=0/1/2` 正弦/65点斜坡/M1 阶跃）
2. `va_hrg_piezo_afe_src.va` — 5 电极压电 HRG 6.8 kHz 时分驱动/泄放/检测（TDM）行为级前端信号源
3. `va_sar11_backend_v2.va` — 创新 M6 11-bit SAR 行为级后端（`s1_gain=4.0`、`s1_pol=-1.0`、`c_load_se=1.2 pF`、`sigma_v=58 uVrms`、`CLK1` 下降沿选通）
4. `va_cmfb_ideal_v2.va` — `tanh` 限幅理想连续时间共模反馈（隔离 AC/STB/噪声调试用）
5. `va_adc_capture_v2.va` — 时钟边沿选通 CSV 采集器（含 `aux_V` 辅助通道，记录 `RZ` 或 `WIN_SENSE`）

### B. `1830an18ba` 晶体管级完整仿真模型（2 件）
6. `ckt_bandgap_sub1v_180.scs` — `BANBA_SUB1V_REF_180`（实库 `pnp_v_5v_1x1` 1:8 + Banba 分流电阻 + 自偏折叠运放 + 创新 M4 单位增益参考缓冲器 `REF_UNITY_BUF_180`）
7. `ckt_sar11_core_180.scs` — `SAR11_CORE_ANALOG_180`（5 V `B=S` 自举开关 + 10b+1b 冗余桥接 MIM CDAC `4.20u×4.20u` + 低回踢双尾动态比较器 `SAR11_DT_COMP_180`）

### C. OA SKILL 修复器、Spectre 台架生成、加固门禁与执行脚本（6 件）
8. `tb_fix_2255_step03_oa.il` — `mypipe2255_v1` OA 原理图修复器（`SHA` 含 `M277` `/3` 缩容 + `L=350n`、`AMP4`、`BANDGAP` + 全库 `schCheck+dbSave` 根治 `OSSHNL-109`）
9. `tb_fix_2217_k2_clone_s2s3.il` — 克隆库 `mypipe2217_b1/b2` Stage K2 OA 修复器（432 颗 MIM S2v3 重建 + 5,541 MOS `ad/as` + `5p0v Lmin` + `AMP4/R219,R771=160R/110R` + `schCheck+dbSave`）
10. `tb_bench_step03.py` — 9 套 Step-03 Spectre 台架一键生成器（内置 `// STEP03_PATCHED_V1` 幂等保护，绝不二次缩放）
11. `tb_post_step03.py` — 加固门禁与纯 Python 相干 FFT 评估器（修复 PM 绕回、噪声分母与 M3b 关断假通过；支持 `--mode step02-audit` 历史复审）
12. `run_step03_closure_and_2217.sh` — `nohup/setsid` 安全后台一键执行器（内置 SLES12 `LD_LIBRARY_PATH` 修复与 `+mt=4`）
13. `README.md` — 本操作手册与退出门禁

## 3. 服务器执行命令

```bash
# 1) 进入本步骤目录（假设已同步至服务器 mypipe2255_tb/step03_closure/）
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step03_closure

# 2) 先执行 DRY_RUN=1 干跑：检查 OA 补丁与 9 套 Spectre 台架生成
DRY_RUN=1 APPLY_OA=1 RUN_2217_K2=1 bash run_step03_closure_and_2217.sh

# 3) 干跑确认无误后，用 nohup 脱离交互会话全量运行（含 2255 闭环 + 2217 K2/K3）
DRY_RUN=0 APPLY_OA=1 RUN_2217_K2=1 SPECTRE_MT=4 \
  nohup bash run_step03_closure_and_2217.sh > /tmp/step03_closure.log 2>&1 &
tail -f /tmp/step03_closure.log
```

## 4. 退出门禁（全部硬性通过才算 Stage-M 闭环）

| 门禁 | 指标要求 |
|---|---|
| `G-M1-Banba` | `VCM = 0.900 ± 0.025 V`、`REFH = 1.150 ± 0.030 V`、`REFL = 0.650 ± 0.030 V`、`I < 1.2 mA`、`TC < 35 ppm/°C` |
| `G-M3a` | `A0 >= 80 dB`、`SHA PM >= 60 deg @ 10 uA`（`>= 55 deg, fu >= 70 MHz @ 20 uA`）、`AMP3/AMP4/CMFB PM in [50, 180] deg`（禁绕回）、零欧姆本征 `RTI < 40 uVrms` |
| `G-M3b` | **`I_supply >= 200 uA`（`_EN=0` 真激活防关断）**、`VO_cm = 0.900 ± 0.025 V`、纹波 `< 25 mVpp` |
| `G-M4-HRG` | `va_hrg_piezo_afe_src` TDM 激励下 2 周期保护槽后残余 `< 5 mV`，稳态残余 `< 0.05 LSB14 (3.05 uV)`，`HVCK1/2 in [2.3, 2.7] V` |
| `G-M5-v2` | `65` 点满量程 `15` 次清晰码字跳变（16 段全覆盖）、`|G1| in [3.85, 4.10]`、残差无削波 |
| `G-H2-v2` | `my2255-Hybrid` 14b 未校准相干 FFT `ENOB >= 11.5 bit`、`SFDR >= 80 dB` |
| `G-K2/K3-2217` | `mypipe2217_b1` 432 颗 MIM `missing=0`、`G5 ad/as = 0`、`AMP4/R219,R771 = 160 Ω`、`AMP4 Gain >= 6 dB, fu >= 100 MHz` |
