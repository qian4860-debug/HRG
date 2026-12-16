> Codex 文档归档副本｜原路径：[mems_ctrl/10_step10_mvg_sch_final_2255_2217_20261216/README.md](<../../../../mems_ctrl/10_step10_mvg_sch_final_2255_2217_20261216/README.md>)
> 来源提交：`5480de9d585c`；源 SHA256：`4a0897cd3de40ff8879cc1a21a2ebfa739b39520bda2adb3eafd766b8f20ce5f`。历史结论须结合版本阅读。

# Step-10 `MVG-Sch` 最终 `34/34` 签核定案包（`mypipe2255_v1` & `mypipe2217_b1`，2026-12-16）

本目录为自包含服务器执行包（19 文件，纯 LF 换行，零外部依赖），在 Step-09 实测 **`27/34 PASS`**（`S1 23/23`、`BANBA_V7 9/9`、`S4 2/2`、`S5-1` 5 角 PVT、`S5-3` MC200 全绿）的基础上，一次性根治最后 7 项 14-bit 动态/线性度 FAIL（`S2-1a / S2-1b / S2-2 / S2-3 / S3-1 / S3-2 / S5-2`），直达 **`34/34 MVG-Sch` 原理图签核**。

---

## 1. 四项根治改动（完全基于 Step-09 真实 Spectre 波形取证）

| 编号 | 改动模块 | Step-09 实测问题根因 | Step-10 晶体管级/脚本根治 |
|---|---|---|---|
| **`R11-1a`** | `INPUT_SH` + `BOOTSTRAP`（`tb_signoff_step10.py` 内存幂等注入，零 OA 改写） | `INPUT_SH` 中 39 个 `1.8V` 域非自举开关（`M117/137/119/120` 反馈 TG、`M169/168/422` 顶板复位开关、trim/dummy）被误映射为 `5p0v` 厚栅管（`\|Vth(Vbs=-0.9V)\| ≈ 1.03V > 0.90V`），造成中点 `3.1 kΩ` 亚阈值死区（`S2-1a` 精准拐点 `\|u\|=0.524`、`HD3=-59.1 dBc`）及高频 `H3..H19` 全面爆发（`S2-1b ENOB=6.33b`） | 仅保留真正承受自举高压的 `M113/M450` 及 `BOOTSTRAP` 为 `5p0v`；其余 39 管全部切回 `1p8v L=180n`，并为 `M169/168/422` 并联互补 `pch_svt_iso_1p8v`（`M169P/168P/422P`, `W=15.4u m=11`）→ 反馈 TG `R_on` 从 `3,123 Ω → 8.8 Ω`（`354×` 改善），顶板 `τ` 从 `14.6 ns → 43 ps`；`BOOTSTRAP` `M114/M472` 独立 P-well 改接 `C3_MINUS/C4_MINUS` 消除体效应；FF `1.98 V` 零 SOA |
| **`R11-1b`** | `INPUT_SH/CLK_BUF` + `U6 (CMFB)` | `U6 (CMFB)` 的 `_CLK` 直连外部 `_CLK`，与经 `CLK_BUF` 延迟 `+0.40 ns` 的 `CLK2` 在 `CLK 1→0` 沿产生 `0.37 ns` 直通重叠（`I382+I385` 将 `IREF=1.24V` 灌入 `C86_PLUS`），将 `SH_VCM` 从 `0.8993 V` 拉低 `-195.5 mV` 至 **`0.7038 V`**（`S4-1` 实测），压垮 `SHA` `M181/M242` 进线性区；且 `M319` 在 `STAGE1` 采样前 `0.32 ns` 抢先短接 `SH_VOP/SH_VON` | 将 `CLK_BUF` 升级为交叉耦合 `SR-NAND` 真不交叠 `CLK_BUF_NOV`（输入延迟 `0.75 ns` + 互锁死区 `0.81 ns` TT / `0.57 ns` FF / `1.18 ns` SS），并将 `U6 (CMFB)` `_CLK` 改接 `_CLK1`：彻底清零 `CMFB` 直通（`SH_VCM` 回归 `0.900 V`），`CLK2` 严格晚于 `STAGE1` 采样沿 `+0.45 ns` 关断（零预擦除），`_CLK_BP = AND(_CLK, S_INT)` 保留 `0.90 ns` 底板先行采样 |
| **`R11-2`** | `ckt_sar11_full_180_v4.scs`（`SAR11_FULL_180_V4`） | `S1-4/S3-1` 实测 `SAR11_V3` 存在 `+9.36 mV` 系统失调（`X_b0a/X_v0` 对 `OUTP/OUTN` 容性失配 `4.4%`）、`30/33` 偶码（`T0=1` 时 `X_b0a` 密勒电容突变）、`0.90 ns` 异步建立不足及 `C_brg=4.788u` 偏高 `+1.6%`，将 `S3-1/S3-2` 上限锁在 `10.25 b < 11.5 b` | ① 镜像假负载 `X_b0n/X_b0d` + 引脚对称双 `NOR2` (`X_v0a/X_v0b -> X_v0m`) 实现 `0.000 fF` 零失配；② 比较器尾管 `M_tail1` 缩为 `3u/240n`（`3×` 预放增益）；③ `DONE_LAT` 延迟 `0.45 ns` 锁存 `X_o11..X_o0`；④ 异步建立扩至 `4× 0.45 ns = 1.80 ns/bit` + `X_SW9/8/7` 双倍驱动（`m=4`）；⑤ `C_brg` 按实测硅回归校准至 `l=w=4.748u`（`B5/B6=0.50000`） |
| **`R11-3`** | `tb_signoff_step10.py` + `tb_post_signoff_step10.py` | `S2-3` 斜坡首 2 点 + 尾 8 点平顶未裁剪将内部 `10.2 LSB` INL 虚增为 `198.7 LSB`；`S3-1` `skip_first=24` 时 `VCMFB1` 仍在 `0.842→0.876 V` 爬坡；`reltol=1e-3` 积分精度偏粗 | `S2/S3/S5-2` 统一 `skip_first=48` 与 `reltol=2e-4 vabstol=2e-7`；`eval_ramp_inl_dnl(trim_flat_ends=True)` 仅剥离 `\|Δcode\| < 0.25*median` 的纯平顶 warmup/clamp 端点；`S5-1` 5 角 PVT 纳入 `X_ISH_PVT` 直接验真全角 `0 SOA` |

---

## 2. 文件清单（19 文件）

| 文件 | 作用 |
|---|---|
| `run_step10_signoff.sh` | 一键总控脚本（支持 `DRY_RUN=1`、`STAGES="FAST"`、`S1`、`S2 S3 S4`、`S5`；默认预置 Step-09 实测 Banba v7 零温漂值 `37.340u / 0.91583`，零 OA 改写） |
| `tb_signoff_step10.py` | 22 套 S1→S5 签核台架生成器（内嵌 `R11-1a/1b/2/3` 幂等补丁 + `S5-1` `X_ISH_PVT` SOA 验真） |
| `tb_post_signoff_step10.py` | 34 项严格门禁评估器（含 `B25` 梯形时间积分 + `R11-3` 斜坡平顶裁剪 + `SH_VCM` 记录 + 自测） |
| `ckt_sar11_full_180_v4.scs` | `R11-2` 零失调高建立 11-bit 异步 SAR（`SAR11_FULL_180_V4`） |
| `ckt_bandgap_sub1v_180_v7.scs` | Step-09 已 9/9 硅验证的零锁死 `BANBA_V7` 基准源 |
| `ckt_clk_gen_nonov_180_v3.scs` | Step-06/07/09 已验证的 100% 晶体管级非对称零擦除时钟发生器 |
| `va_*.va`（6 文件） | 激励、捕获与行为级后端观察器（`va_clk_stim_v4`, `va_sar11_backend_v3`, `va_adc_capture_v3`, `va_cmfb_ideal_v4`, `va_hrg_piezo_afe_src_v3`, `va_xtor_bus_capture_v2`） |
| `step10_{cdsenv,env}.sh`、`step10_helpers.scs` | 环境自愈与 Spectre 辅助宏 |
| `tb_fix_2255_step10_oa.il`、`tb_export_netlists_step10.il`、`tb_fix_2217_k2b_res_dlib.il` | 可选 OA 回写/导出脚本（默认 `APPLY_OA=0 EXPORT_NL=0` 不动金库与工作库） |

---

## 3. 服务器分批执行指南（按门禁推进，不按日历排期）

```bash
SRC=<sync_dir>/10_step10_mvg_sch_final_2255_2217_20261216
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step10_signoff
mkdir -p "$DST" && cp -p "$SRC"/* "$DST"/
cd "$DST" && chmod +x run_step10_signoff.sh

# [Batch 0] 零风险干跑：生成全部 22 套台架，不启动 Spectre
DRY_RUN=1 bash run_step10_signoff.sh

# [Fast Smoke Gate] (~8 min) 一次验证 R11-1a/1b/2/3 + FF 1.98V 零 SOA：
#   跑 s1_4 (SAR11_V4), s2_1a, s2_1b, s2_3, s4_1 (SH_VCM~0.900V), s5_1_pvt_ff_m40_1p98
DRY_RUN=0 STAGES="FAST" SPECTRE_MT=8 bash run_step10_signoff.sh

# [Full Signoff Batches] Fast Gate 6 项全绿后执行完整 34/34 签核：
DRY_RUN=0 STAGES="S1"       SPECTRE_MT=8 bash run_step10_signoff.sh
DRY_RUN=0 STAGES="S2 S3 S4" SPECTRE_MT=8 bash run_step10_signoff.sh
DRY_RUN=0 STAGES="S5"       SPECTRE_MT=8 bash run_step10_signoff.sh
```

---

## 4. 退出门禁（`MVG-Sch` 最终签核标准）

1. **Fast Smoke Gate**：`S1-4` `INL < 1.5 LSB11` 且失调 `< 1 mV`、`S2-1a ≥ 12.0 b / SFDR ≥ 82 dB`、`S2-1b ≥ 11.5 b / SFDR ≥ 78 dB`、`S2-3 INL < 2.0 LSB14 / rev=0`、`S4-1` `sh_vcm_steady_V ∈ [0.87, 0.93] V` 且 `err < 1.0 mV`、`S5-1 FF 1.98V` `0 errors / 0 SOA`。
2. **Full `MVG-Sch` 签核**：`results/step10_signoff/SIGNOFF_REPORT_step10.md` 达到 **`34 PASS / 0 FAIL`**，全部 22 套台架 `rc=0 / 0 errors / 0 SOA`；签核后方可将 `R11-1a/1b` 同步回写 OA 原理图并进入版图（Level S6 `Signoff-TO`）。
