> Codex 文档归档副本｜原路径：[mems_ctrl/17_track0_aq_pipeline_reorg_archive_20261222/README.md](<../../../../mems_ctrl/17_track0_aq_pipeline_reorg_archive_20261222/README.md>)
> 来源提交：`8e6dc50e2260`；源 SHA256：`1344d880c06a61faa385cc2ead672ba0e0c4ca5ab42d8d475053ec9420b87769`。历史结论须结合版本阅读。

# Step-17 · 对标 `techrevzwb` 结构的 `aq_pipeline` 服务器总工程整理、简化与归档包（Track 0，2026-12-22）

> **定位与目标**：完全对标 `G:\学习资料\techrevzwb` 的多芯片 Cadence OA 电路工程组织规范（`ALIB + DLIB + Main + .oalib` 三库合一族、`cds.lib` `ASSIGN ... COMBINE` 分层视图、集中文档库 `芯片说明/`、零散落 `.log / .ahdlSimDB / ihnl`），将服务器 `/mnt/data/anqi/aq_pipeline`（现状 **`543.43 MB / 24,433 文件`**）安全、可逆、零断链地整理简化归档，使 `mypipe/` 活跃工作区体积直降 **`~75%`**、文件数直降 **`~56%`**，且 **100% 兼容 Step-16 签核脚本与 Virtuoso OA**。
>
> **铁律**：
> 1. 默认 **`DRY_RUN=1`**（只预览不改磁盘）；
> 2. **零丢失原则**：严禁删除任何 OA 库、原理图、PDK 或黄金基准；所有历史步骤（`step02..step14`）、历史结果与日志**先 `tar.gz` 冷归档至 `archive/` 并记入 `REORG_MANIFEST_*.txt`**，确认打包成功后再清理原位；
> 3. **仅删除 100% 可再生临时编译产物**：`360` 个 `*.ahdlSimDB`（`5,516` 文件 / `125.58 MB`）、`1,010` 份过时 `simulation/Top/ihnl`、`__pycache__`、`*.csv~` 与空目录。

---

## 一、包内文件清单（4 个纯 LF UTF-8 无 BOM 文件）

| 文件 | 作用 |
|---|---|
| `README.md` | 本指挥操作手册（分阶段命令、目标目录树、退出门禁与回滚 SOP） |
| `audit_aq_pipeline_layout.py` | 纯 Python 标准库只读盘点与验证脚本（扫描 `ahdlSimDB`/散落文档与日志/`cds.lib` 断链/Step-16 依赖，支持 `--strict-post-r1` 硬门禁） |
| `reorg_aq_pipeline.sh` | 安全可逆两阶段服务器总控脚本（`PHASE=R1` 零路径破坏整理归档 + `cds.lib COMBINE` + 只读锁；`PHASE=R2` 可选物理四族 OA 迁移 + 软链兼容） |
| `tb_verify_oa_after_reorg.il` | 只读 SKILL 验真脚本（`dbOpenCellViewByType(..., "r")` 逐一打开 6 颗黄金+活跃 `Top` 原理图，核验 `0` 缺失 master / `0` 断链） |

---

## 二、服务器执行指挥 SOP（严格阶段门禁，先干跑后落地）

假设已将本目录同步至服务器 `/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/track0_reorg/`：

```bash
cd /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/track0_reorg
```

### Stage R0 — 只读基线体检与干跑预览（0 磁盘改动）
```bash
python3 audit_aq_pipeline_layout.py --aq-root /mnt/data/anqi/aq_pipeline
DRY_RUN=1 PHASE=R1 LOCK_GOLDEN=1 bash reorg_aq_pipeline.sh
```
- **退出门禁**：核对输出中 `ahdlSimDB` 计数、`loose log` 计数、历史 `step03..14` 归档列表，确认 `step15_signoff`、`step16_signoff`、`step02_stageM/tb_deck_v3.py` 与 `decks/` **不在删除/移走名单内**。

### Stage R1 — 零路径破坏整理、冷归档、`cds.lib COMBINE` 升级与黄金库只读锁（推荐立即执行）
```bash
DRY_RUN=0 PHASE=R1 LOCK_GOLDEN=1 VERIFY_OA=1 bash reorg_aq_pipeline.sh
```
- **做了什么（零路径破坏，Step-16 可紧接着直接跑！）**：
  1. 清理 `360` 个 `*.ahdlSimDB`（释放 **`~125.6 MB / 5,516 文件`**）+ `simulation/Top/ihnl`（`1,010` 文件）+ `__pycache__` + `*.csv~` + 空目录；
  2. 将根与 `mypipe/` 下 `67` 份散落 `.log` / `nohup.out` / `cds.lib.bak.*` 打包入 `archive/logs_legacy_*.tar.gz`；
  3. 将 `26` 份散落 `.md` 集中归位至 **`aq_pipeline/docs/{plans,reviews}/`**（对标 `techrevzwb/芯片说明/`，另建 `docs/datasheets/` 供放入 `LTC2255.pdf / LTC2217.pdf`）；
  4. 将 `step03..step14` 脚本、结果、`53` 份 `gate0/vA..vK` 与历史 `RESULT_step02..14.md` 分别打包为 `archive/steps_legacy_03_14_*.tar.gz` 与 `archive/results_legacy_02_14_*.tar.gz`，仅在活跃区保留 `step15` 基线、`step16` 与 `tb_deck_v3.py`；
  5. 参照 `techrevzwb/cds.lib`（`cadence_lib/.oalib` 虚拟分组机制），升级 `aq_pipeline/cds.lib` 与 `mypipe/cds.lib` 为分层 `ASSIGN ... COMBINE` 树视图（`LTC2255_pipeline`、`LTC2217a`、`pipeline`、`mypipe2255_golden`、`mypipe2255_active`、`mypipe2217_golden`、`mypipe2217_active`、`scratch_oa`）；
  6. 对 5 大只读基准/参考库加 `chmod -R a-w`，并自动跑 `--strict-post-r1` 与只读 `tb_verify_oa_after_reorg.il`（6/6 `Top` 零断链）。
- **退出门禁**：`STRICT_POST_R1: PASS`、`Step16 deps_all_ok=True (7/7)`、`REORG_OA_VERIFY_SUMMARY: ALL_PASS (6/6)`。

### Stage R2（可选）— 物理目录四族归拢（100% 复刻 `techrevzwb` 物理文件夹结构）
> **前提**：必须先关闭全部 Virtuoso GUI 与 Spectre 进程（脚本自动拦截运行中的进程）。
```bash
# 先干跑预览
DRY_RUN=1 PHASE=R2 bash reorg_aq_pipeline.sh
# 确认无误后执行物理归拢 + 自动创建兼容软链 + OA 6/6 抽检
DRY_RUN=0 PHASE=R2 VERIFY_OA=1 bash reorg_aq_pipeline.sh
```
- **退出门禁**：`mypipe/` 顶层仅剩 5 大 OA 族目录（各含 `.oalib`）+ `mypipe2255_tb` + `mypipe2217_tb` + `document` + `cds.lib`，`cds.lib` 0 断链，`REORG_OA_VERIFY_SUMMARY: ALL_PASS (6/6)`，且 Step-16 干跑 `DRY_RUN=1 bash run_step16_signoff.sh` 退出码 `0`。

---

## 三、一键回滚说明

- **恢复 `cds.lib`**：`cp -p /mnt/data/anqi/aq_pipeline/archive/cds.lib.mypipe.bak.<TS> /mnt/data/anqi/aq_pipeline/mypipe/cds.lib`（及 `cds.lib.root.bak.<TS>`）；
- **恢复任意历史步骤**：`tar -xzf /mnt/data/anqi/aq_pipeline/archive/steps_legacy_03_14_<TS>.tar.gz -C /mnt/data/anqi/aq_pipeline`（`results` / `logs` 同理）；
- **解锁只读库（仅在确需维护时）**：`chmod -R u+w <target_lib>`。
