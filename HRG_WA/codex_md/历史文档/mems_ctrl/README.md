> Codex 文档归档副本｜原路径：[mems_ctrl/README.md](<../../../mems_ctrl/README.md>)
> 来源提交：`366bcbb88348`；源 SHA256：`7d52d841395cd2673e3dee7f404a6de536219b3a22fe1e4252b9e780ec58e452`。历史结论须结合版本阅读。

# `mems_ctrl` · 服务器端（Virtuoso / Spectre / 2217 & 2255 等）分步修改交付目录

> **持续规范（2026-12-07 起生效，同步写入 [`AGENTS.md`](<../../../AGENTS.md>)）**：
> 凡涉及对 Linux 服务器中 `mypipe2217`、`mypipe2255` 以及后续提出的其他需在服务器侧修改/仿真的任务，**每一步均在本目录 `mems_ctrl/` 下新建独立编号子文件夹**（命名规范：`NN_<阶段或主题>_<对象>_<日期>/`），放入该步完整的自包含脚本（`.il` / `.py` / `.sh`）、操作手册 `README.md` 与明确退出门禁，禁止零散覆盖旧步骤文件；同步保留双工作区镜像（活跃主仓 `G:\学习资料\HRG\HRG_WA\mems_ctrl\` 与工作区 `G:\HRG_WA\mems_ctrl\`）并纳入 Git 与 GitHub 远端同步。

---

## 步骤交付总索引

| 步骤文件夹 | 对应阶段 / 目标 | 适用对象 | 核心交付内容 | 退出门禁 | 关联评审报告 |
|---|---|---|---|---|---|
| [`01_stageP_gateGReal_2255_2217_20261207/`](<01_stageP_gateGReal_2255_2217_20261207/README.md>) | **Stage P → Gate G-Real** + **Stage K1 只读导出** | `mypipe2255_v1`、`mypipe2217` | `tb_deck.py` v2、`tb_netlist_audit.py` v2、`tb_check_dc.py`（G9）、`tb_fix_cap_from_s.il` v2、`tb_fix_s3.il` v2、`tb_export_2217_power_map.il`、`run_step01_gate_greal.sh` | `G0–G8` 全 0 + `G9` 真通电（`|I| ≥ 10 µA`、0 断轨、0 SOA）+ `power_map_2217.json` 零误杀 | [`google_md/10`](<../../../google_md/10_MEMS_md_A0A1执行评审与下一步门禁驱动行动计划_20261207.md>) |
| [`02_stageM_veriloga_res_cap_fix_2255_20261208/`](<02_stageM_veriloga_res_cap_fix_2255_20261208/README.md>) | **Stage P-v2（三项根治）→ Stage M1–M5 & Stage H2** | `mypipe2255_v1`、`mypipe2255_v1_DLIB` | `tb_fix_cap_from_s_v3.il`（消 `m` 除数 bug）、`tb_fix_analog_res_all.il`（`SHA/R66` + 6 颗倒置 `52.5u/1.3u` + `Q100 m=8` + 三类电阻重定标）、`tb_fix_dlib_sizing_v2.il`、5 个 Verilog-A 台架（`va_clk_stim/va_cmfb_ideal/va_ref_pulse/va_adc_capture/va_sar11_backend`）、`tb_deck_v3.py`、`tb_bench_va.py`、`tb_fft.py`、`run_step02_stageM.sh` | `G-S2v3`（0 `<4 µm`、`C45/C49=895 fF` `$G_1=4$`）+ `G-M1`（`I<1.5 mA`、`VCM≈0.9 V`）+ `G-M3`（`SHA` 解锁 + 3 环 `PM≥55°` + 真实 `CMFB` 锁定）+ `G-M4/M5` 65 点曲线 + `G-H2` 14b FFT | [`google_md/13`](<../../../google_md/13_MEMS_md服务器结果深度诊断_VerilogA仿真台架与逐管重定标详细计划_20261208.md>) |
| [`03_stageM_closure_2255_K2_2217_models_20261209/`](<03_stageM_closure_2255_K2_2217_models_20261209/README.md>) | **Stage M-Closure（5 项 Round-4 根因闭环）→ Stage H2/H3 & `2217` Stage K2/K3** | `mypipe2255_v1`、`mypipe2217_b1/b2` | 5 个 Verilog-A 仿真模型（`va_clk_stim_v2` 双模式时钟+`RZ=1.8V`、`va_hrg_piezo_afe_src` 压电 6.8kHz TDM、`va_sar11_backend_v2`、`va_cmfb_ideal_v2`、`va_adc_capture_v2`）、2 套 `1830an18ba` 晶体管级完整电路（`ckt_bandgap_sub1v_180.scs` Banba 亚 1V 带隙+M4 缓冲器、`ckt_sar11_core_180.scs` 5V 自举+10b+1b 分裂桥接 MIM CDAC+双尾比较器）、`tb_fix_2255_step03_oa.il`（`SHA` 含 `M277` `/3` 缩容+`L=350n`+`AMP4`+`BANDGAP`+`OSSHNL-109` 清零）、`tb_fix_2217_k2_clone_s2s3.il`（432 MIM+5541 `ad/as`+`AMP4 160R/110R`）、`tb_bench_step03.py`（9 台架幂等生成含零欧姆无噪 RTI）、`tb_post_step03.py`（抗 PM 绕回+读 `margin.stb`+M3b `>=200uA` 防关断+纯 Python FFT）、`run_step03_closure_and_2217.sh` | `G-M1-Banba`（`0.90/1.15/0.65 V`, `TC<35 ppm/°C`）+ `G-M3a`（`SHA PM≥60°@10uA`, `AMP4` 稳定, 零欧姆 `RTI<40 uVrms`）+ `G-M3b`（`I≥200 uA` 真激活锁定）+ `G-M5-v2`（15 跳变 `|G1|≈4`）+ `G-H2-v2`（14b `ENOB≥11.5b`）+ `G-K2/K3-2217` | [`google_md/18`](<../../../google_md/18_MEMS_md_2217与2255台架评审_VerilogA与晶体管级仿真模型及Virtuoso计划_20261209.md>) |
| [`04_step04_signoff_s1s5_2255_2217_20261209/`](<04_step04_signoff_s1s5_2255_2217_20261209/README.md>) | **Levels S1 → S5 签核级全晶体管验证包**（Round-5 闭环 + 零 VA 全晶体管顶层 + HRG TDM + PVT/TranNoise/MC200） | `mypipe2255_v1`、`mypipe2217_b1` | 16 文件全自包含（8/8 本地验真通过，`1902df0`）：4 套 `1830an18ba` 晶体管电路（`ckt_bandgap_sub1v_180_v2.scs` 2× 镜像 `<0.5 mA`、`ckt_clk_gen_nonov_180.scs` 片上非重叠+重叠 `CLK2`、`ckt_sar11_full_180.scs` 5V 自举+精确 `C_brg=1.0323Cu` 分裂 CDAC+竞态清零异步 SAR 状态机、`step04_helpers.scs` + `PKG_RAIL_180` 2nH 封装模型）、6 套 Verilog-A v3（重叠 `CLK2` + 双音 IMD3 + 零负载总线观测器 + 预热 HRG TDM 源）、`tb_fix_2255_step04_oa.il`、`tb_export_netlists_step04.il`、22 组 S1–S5 签核台架生成器 `tb_signoff_step04.py`、纯 Python 签核评估器 `tb_post_signoff_step04.py` 与服务器总控 `run_step04_signoff.sh`（全内嵌 B1–B9 修复） | **S1**（Banba `<1 mA/<35 ppm`、SHA `PM≥60°/RTI<40 µV`、STAGE1 `0..15` 无死区、SAR11 `DONE=100%`、`2217_b1` `AMP4 ≥10 dB`）+ **S2**（`ENOB≥12.0 b, IMD3≤-80 dBc, 0` 失码）+ **S3**（零 VA 全晶体管 `ENOB≥11.5 b, ≤15 mW`）+ **S4**（HRG I/Q `<0.05°`）+ **S5**（5 角 PVT 0 SOA、`tran noise ENOB≥11.8 b`、200 次 MC `≥95%`） | [`google_md/20`](<../../../google_md/20_Step04_签核级服务器操作指南与全晶体管参数电路设计_S1至S5_20261209.md>) |

---

## 协同闭环约定（`mems_ctrl` ⇄ `MEMS_md`）

1. **下发（本目录 `mems_ctrl/NN_.../`）**：每步提供经过静态语法检查（SKILL 括号与顶层表平衡、Python 编译/自测）的完整脚本与 `README.md`；默认遵循红线 1（不改黄金原库、`DRY_RUN=1` 先行）。
2. **上机执行**：将对应步骤文件夹同步至 Linux 服务器，按文件夹内 `README.md` 运行一键驱动脚本或分步命令。
3. **回传评审（`G:\HRG_WA\MEMS_md\`）**：将服务器产出的结果目录（网表、`.log`、`.csv`、`.json`）同步回 `MEMS_md`，由下一次评审验证退出门禁后，再新建下一步 `mems_ctrl/NN+1_.../` 交付包。
