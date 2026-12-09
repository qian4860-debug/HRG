> Codex 文档归档副本｜原路径：[mems_ctrl/README.md](<../../../mems_ctrl/README.md>)
> 来源提交：`755ddfcd124e`；源 SHA256：`544707da8f63e04035d7a3a80f684704047ccd82c70e60385dec6f8d992be3bd`。历史结论须结合版本阅读。

# `mems_ctrl` · 服务器端（Virtuoso / Spectre / 2217 & 2255 等）分步修改交付目录

> **持续规范（2026-12-07 起生效，同步写入 [`AGENTS.md`](<../../../AGENTS.md>)）**：
> 凡涉及对 Linux 服务器中 `mypipe2217`、`mypipe2255` 以及后续提出的其他需在服务器侧修改/仿真的任务，**每一步均在本目录 `mems_ctrl/` 下新建独立编号子文件夹**（命名规范：`NN_<阶段或主题>_<对象>_<日期>/`），放入该步完整的自包含脚本（`.il` / `.py` / `.sh`）、操作手册 `README.md` 与明确退出门禁，禁止零散覆盖旧步骤文件；同步保留双工作区镜像（活跃主仓 `G:\学习资料\HRG\HRG_WA\mems_ctrl\` 与工作区 `G:\HRG_WA\mems_ctrl\`）并纳入 Git 与 GitHub 远端同步。

---

## 步骤交付总索引

| 步骤文件夹 | 对应阶段 / 目标 | 适用对象 | 核心交付内容 | 退出门禁 | 关联评审报告 |
|---|---|---|---|---|---|
| [`01_stageP_gateGReal_2255_2217_20261207/`](<01_stageP_gateGReal_2255_2217_20261207/README.md>) | **Stage P → Gate G-Real** + **Stage K1 只读导出** | `mypipe2255_v1`、`mypipe2217` | `tb_deck.py` v2、`tb_netlist_audit.py` v2、`tb_check_dc.py`（G9）、`tb_fix_cap_from_s.il` v2、`tb_fix_s3.il` v2、`tb_export_2217_power_map.il`、`run_step01_gate_greal.sh` | `G0–G8` 全 0 + `G9` 真通电（`|I| ≥ 10 µA`、0 断轨、0 SOA）+ `power_map_2217.json` 零误杀 | [`google_md/10`](<../../../google_md/10_MEMS_md_A0A1执行评审与下一步门禁驱动行动计划_20261207.md>) |
| [`02_stageM_veriloga_res_cap_fix_2255_20261208/`](<02_stageM_veriloga_res_cap_fix_2255_20261208/README.md>) | **Stage P-v2（三项根治）→ Stage M1–M5 & Stage H2** | `mypipe2255_v1`、`mypipe2255_v1_DLIB` | `tb_fix_cap_from_s_v3.il`（消 `m` 除数 bug）、`tb_fix_analog_res_all.il`（`SHA/R66` + 6 颗倒置 `52.5u/1.3u` + `Q100 m=8` + 三类电阻重定标）、`tb_fix_dlib_sizing_v2.il`、5 个 Verilog-A 台架（`va_clk_stim/va_cmfb_ideal/va_ref_pulse/va_adc_capture/va_sar11_backend`）、`tb_deck_v3.py`、`tb_bench_va.py`、`tb_fft.py`、`run_step02_stageM.sh` | `G-S2v3`（0 `<4 µm`、`C45/C49=895 fF` `$G_1=4$`）+ `G-M1`（`I<1.5 mA`、`VCM≈0.9 V`）+ `G-M3`（`SHA` 解锁 + 3 环 `PM≥55°` + 真实 `CMFB` 锁定）+ `G-M4/M5` 65 点曲线 + `G-H2` 14b FFT | [`google_md/13`](<../../../google_md/13_MEMS_md服务器结果深度诊断_VerilogA仿真台架与逐管重定标详细计划_20261208.md>) |

---

## 协同闭环约定（`mems_ctrl` ⇄ `MEMS_md`）

1. **下发（本目录 `mems_ctrl/NN_.../`）**：每步提供经过静态语法检查（SKILL 括号与顶层表平衡、Python 编译/自测）的完整脚本与 `README.md`；默认遵循红线 1（不改黄金原库、`DRY_RUN=1` 先行）。
2. **上机执行**：将对应步骤文件夹同步至 Linux 服务器，按文件夹内 `README.md` 运行一键驱动脚本或分步命令。
3. **回传评审（`G:\HRG_WA\MEMS_md\`）**：将服务器产出的结果目录（网表、`.log`、`.csv`、`.json`）同步回 `MEMS_md`，由下一次评审验证退出门禁后，再新建下一步 `mems_ctrl/NN+1_.../` 交付包。
