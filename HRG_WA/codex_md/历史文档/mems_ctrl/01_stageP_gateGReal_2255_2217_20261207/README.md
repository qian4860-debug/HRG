> Codex 文档归档副本｜原路径：[mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/README.md](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/README.md>)
> 来源提交：`a13a2aa04d33`；源 SHA256：`88d486a3082fa22b57abe1cc8baf59aabfab7e195d0a8c2d5e2351d7015b4412`。历史结论须结合版本阅读。

# Step 01 · Stage P 底座止血与 Gate G-Real 真通电过关交付包

> **对应计划**：[`google_md/10`](<../../../../google_md/10_MEMS_md_A0A1执行评审与下一步门禁驱动行动计划_20261207.md>) 的 `Stage P (P1–P4) → Gate G-Real` 及 `Stage K1 (只读导出 mypipe2217 精确电源表)`
> **部署目标**：Linux Virtuoso/Spectre 服务器 `/mnt/data/anqi/aq_pipeline/mypipe/document/tb/`
> **红线声明**：绝不修改黄金原库 `mypipe2255` / `mypipe2217`；所有 OA 写入仅针对克隆库 `mypipe2255_v1(+_DLIB)`，且默认 `DRY_RUN=1` 预演。

---

## 1. 本文件夹交付清单（共 7 个文件）

| 文件 | 角色 | 解决的核心缺陷（对标 `google_md/10`） |
|---|---|---|
| [`tb_deck.py`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_deck.py>) | `v2` 网表修复与 deck 组装器 | ① 显式写第 1 行标题注释、将 `global 0 ...` 严格置于 `simulator lang=spectre` 正下方（根治 `0 A` 断电假绿灯）；② 废除误杀 2,787 内部节点的正则 `--fix-power`，改用精确查表 `--power-map <json>`；③ `WHITELIST` 升级为 `(subckt, inst)` 精确二元组（清除对 `AMPLIFIER1/M188`、`DAC1/M421` 误伤，补齐 `INPUT_SH/M113`、`BOOTSTRAP/{M157,M463}`、`BOOTSTRAP1/{M518,M566}`、`SH_AMP/{M3263,M3265}`）；④ 增加 `--unify-1p8v`、`--fix-lmin`、`--fix-res`、`--fix-wl`（修 `INPUT_SH/M119`）、`--fix-dlib`、`--tie-top-dc`；⑤ 去重 `saveOptions`。 |
| [`tb_netlist_audit.py`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_netlist_audit.py>) | `v2` Gate `G0–G8` 门禁检查 | ① 新增 **G0** 校验 `global` 绝不在第 1 行；② **G2** 改为逐 `subckt` 计数且计入端口/子电路调用行（不再误报 62 条正常控制信号网）；③ **G3c** 检测高压自举 PMOS 衬底钳位；④ **G5/G6** 全浮点解析（兼容 `4.8e-12` / `4e-06` 且增加 `<20 fF` 退化警报）；⑤ 新增 **G8** 检出宽长倒置（`M119`）、退化电阻超标与 `1.8 V` 内核残留 `5p0v`。 |
| [`tb_check_dc.py`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_check_dc.py>) | 新增 Gate `G9` 真通电校验器 | 解析 Spectre `dc.log` + `soa.csv`，强制校验：`0 errors`、DC 收敛、`Only one connection` 不含任何电源/地轨、主供电电流 `|I| >= 10 µA`（永久封杀 `0 A` 假绿灯）、`0 SOA` 违例。 |
| [`tb_fix_cap_from_s.il`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_fix_cap_from_s.il>) | `v2` S2 电容重建脚本 | ① **强制护栏**：拒绝 `SRC_LIB=mypipe*`（防误读已清零库），要求 `SRC_LIB=LTC2255` 或 `LTC2217`；② `tbSI2` 兼容数字与字符串（修 `m` 返回 `nil` Bug）；③ 优先读取 `ALIB/pipcap` 面积属性 `s`（`1.1 fF/µm²`）；④ 精确解 $C_a s^2 + 4 C_f s = C_{\text{one}}$ 并写带单位字符串；⑤ 导出 109 颗全量核对表 `cap_audit_2255_v1.csv`。 |
| [`tb_fix_s3.il`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_fix_s3.il>) | `v2` S3 参数修正脚本 | 修复原脚本第 51–74 行全部 9 处缺括号 SKILL 语法错；全量钳位 `5p0v` $L \ge 0.50\text{ µm}$；重定标 `SHA` `50 Ω`、`AMPLIFIER1` `40/80 Ω`（及 `2217 AMP4` `160/110 Ω`）；同步修正 `INPUT_SH/M119` 宽长倒置（`W=10.1u, L=500n` + `ad/as`）。 |
| [`tb_export_2217_power_map.il`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/tb_export_2217_power_map.il>) | 新增 `Stage K1` 只读导出器 | 严格只读 `"r"` 扫描 `mypipe2217(+_DLIB)` 内全部 `*_ALIB/{P,VDD,GND,G}` 符号实际连网，导出 `power_map_2217.json` 供 `tb_deck.py --power-map` 实现 **0 误杀复电**。 |
| [`run_step01_gate_greal.sh`](<../../../../mems_ctrl/01_stageP_gateGReal_2255_2217_20261207/run_step01_gate_greal.sh>) | Linux 一键分阶段执行脚本 | 自动备份旧脚本、拷贝部署、执行 `py_compile` + `tb_lint.py`、抽检旧 MIM、按 `DRY_RUN` 跑 S2/S3、抽新鲜网表、组装并跑真通电 DC + SOA + G0–G9，最后只读导出 `power_map_2217.json` 并审计 `2217`。 |

---

## 2. 服务器执行命令（两步走：先预演，再落盘）

将本文件夹上传至服务器（如 `/tmp/01_stageP_gateGReal_2255_2217_20261207`）后执行：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe

# 第一步：DRY_RUN=1（不改 OA，先部署脚本、校验语法、检视 S2/S3 计划表、并在 deck 层首验真通电 DC + 导出 power_map_2217.json）
DRY_RUN=1 bash /tmp/01_stageP_gateGReal_2255_2217_20261207/run_step01_gate_greal.sh

# 检查 results/gate_greal/cap_audit_2255_v1.csv（确认 C12 ≈ 6 pF、0 缺失、无全员 17.5 fF）与 dc_greal.log 电流非零后：
# 第二步：DRY_RUN=0（向克隆库 mypipe2255_v1 落盘真实 MIM + Lmin + D2 电阻 + M119，再复跑全套 Gate G-Real）
DRY_RUN=0 bash /tmp/01_stageP_gateGReal_2255_2217_20261207/run_step01_gate_greal.sh
```

---

## 3. Gate G-Real 通过判据与回传清单

全部满足以下条件即视为 `Step 01` 正式过关，可解锁下一交付文件夹 `02_stageM_2255_block_tbs`：

1. `gate0_greal_2255v1.json`：`G0` 至 `G8c` **13 项全部为 `0`（ALL GATES PASS）**；
2. `cap_audit_2255_v1.csv`：`missing == 0`，且容值呈现合理多尺度分布（非全员 `1 pF` 亦非全员 `17.5 fF`）；
3. `gate_g9_2255v1.json`：**`verdict == "PASS"`**（`errors == 0`、`disconnected_rails == []`、**`max_current_abs_A >= 1e-5` 真通电非零电流**、`soa_violation_rows == 0`）；
4. `power_map_2217.json` 生成成功，`gate0_greal_2217_pmap.json` 中 **`G1 == 0, G3 == 0` 且零误短内部节点**。

**回传至 `G:\HRG_WA\MEMS_md\document\tb\results\gate_greal\` 的关键文件**：
- `pre_s2_cap_sample.txt`、`cap_audit_2255_v1.csv`
- `deck_2255v1_dc_greal.scs`、`dc_greal.log`、`soa_greal.csv`、`gate_g9_2255v1.json`
- `gate0_greal_2255v1.json`、`gate0_greal_2255v1_cells.csv`
- `power_map_2217.json`、`gate0_greal_2217_pmap.json`
