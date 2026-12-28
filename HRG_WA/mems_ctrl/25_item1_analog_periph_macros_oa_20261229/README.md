# mems_ctrl/25 — Item 1: DBH `1830an18ba` 4 大模拟/混合信号外围物理宏晶体管级实现与 Cadence OA 签核

- **日期**：`2026-12-29`
- **服务器隔离路径**：`/home/anqi/workspace/anqi/google/item1_macros_work/`（网表与 36 项 Spectre 仿真）及 `/home/anqi/workspace/anqi/google/oa_fullchip_work/mypipe_periph_v1/`（27 单元 Cadence IC618 OA 原理图+符号库）
- **黄金库守卫**：全程零修改 `mypipe2255`、`mypipe2217`、`mypipe2255_v1`、`mypipe2217_b1` 及其 `_ALIB/_DLIB`

## 1. 交付文件清单

| 文件 | 作用 |
|---|---|
| `ckt_dither_cap_dac_180.scs` | Macro 1：`DITHER_CAP_DAC_15U_180`（15 单位 `cap_mim_1f` 差分电容阵 + `5p0v` 电平转换 + TG 互补开关） |
| `ckt_dcs_analog_stab_180.scs` | Macro 2：`DCS_ANALOG_STAB_180`（非 PLL/DLL 3 级饿流调制器 + 互补 RC 占空比检测 + `12 pF` 主极点 OTA，对标 `US7432752B1`） |
| `ckt_pin4_win_cmp_180.scs` | Macro 3：`PIN4_WIN_CMP_180`（6 段 `res_pp1_hsr_1k` 分压梯 + 滞回施密特比较器 + 延时匹配无毛刺译码 + `5p0v` 降压级） |
| `ckt_io_pad_cmos_lvds_esd_180.scs` | Macro 4：`PAD_CMOS_43R_180`、`PAD_LVDS_TX_180`（带隙参考 `1.20 V` CMFB + `3.5/1.75 mA` 电流舵 + `100 Ω` 片上终端）、`PAD_CLK_DIFF_RX_180`、`IO_ESD_RAIL_CLAMP`（官方 DBH `dio_psd_sdnw_esd` / `dio_nsd_pw_esd`） |
| `run_item1_macros.py` | 36 项 5 角 PVT + PSS/PNOISE 抖动 + `checklimitdest=both` 官方 DBH SOA 自动化签核脚本 |
| `results/item1_macros_audit.json` | 实机签核 JSON 证据（36/36 `rc=0`，`total_err=0`，`total_17237=0`，`total_soa=0`） |
| `cadence_tb/` | Virtuoso OA 可视化仿真台架（`va_item1_macro_stim.va`、`tb_build_item1_oa.il`、`run_item1_visual_tb.ocn`、`import_cadence_tb.sh`） |

## 2. 实机签核结果摘要（36/36 零错误、零 SOA + 27/27 OA `schCheck=0`）

| 宏单元 | 关键实测指标（TT + 5 角 PVT） | 商用手册目标 | 签核判定 |
|---|---|---|---|
| **Macro 1 · `DITHER_CAP_DAC_15U_180`** | 16 码差分步进 `-77.541..+77.541 mV`（`10.339 mV/step`，`~6% FS`），**`max_abs_inl = 0.0000 LSB`**，`DITH_EN=0` 残余 `0.000 µV`，5/5 PVT `0 SOA` | `±6% FS`、单调低失真 | **PASS** |
| **Macro 2 · `DCS_ANALOG_STAB_180`** | `30% / 70%` 畸变输入锁定至 `49.27%–50.86%`（TT `105 MHz`: `50.02% / 49.40%`；TT `125 MHz`: `50.05% / 49.27%`；SS `49.99%` / FF `50.86%` / FS `49.79%` / SF `49.47%`）；`SHDN = 0.124 µA (409 nW)`；**`PSS+PNOISE` 时钟路径抖动 `14.46 fs` RMS**（`0.2157 mVrms / 14.92 V/ns`）；11/11 `0 SOA` | `LTC2217` `30–70% → 50%`，抖动 `< 85 fs` | **PASS** |
| **Macro 3 · `PIN4_WIN_CMP_180`** | 4 电平编码严格输出 `[0, 1, 2, 3]`，翻转阈值 `0.186 / 0.514 / 0.846 VDD`，全 5 角单调无竞争毛刺，5/5 `0 SOA` | `1/6, 1/2, 5/6 VDD` 无毛刺 | **PASS** |
| **Macro 4a · `PAD_CMOS_43R_180`** | TT 实测驱动内阻 **`44.28 Ω`**，`125 MHz / 5 pF` 全摆幅 `3.305 V / -0.004 V`，5/5 `0 SOA` | `43 Ω` 阻尼 CMOS Pad | **PASS** |
| **Macro 4b · `PAD_LVDS_TX_180`** | TT 标准档 `+383 / -397 mV @ VCM 1.192 V`（SS `±338 mV @ 1.241 V`，FF `±467 mV @ 1.162 V`）；低功耗档 + `TERMON` + `OEN=0` 高阻全过，5/5 `0 SOA` | `±350 mV @ 1.20 V` / `±175 mV` LP | **PASS** |
| **Macro 4c · `PAD_CLK_DIFF_RX_180`** | `200 mVpp` 差分 `125 MHz` 输入恢复满摆幅 `3.343 V`，`SHDN = 6.2 µA`，5/5 `0 SOA` | `≥200 mVpp` 差分接收 | **PASS** |
| **Cadence IC618 OA 原理图入库** | `spiceIn` 自动入库 `/home/anqi/workspace/anqi/google/oa_fullchip_work/mypipe_periph_v1/` 共 **27 单元**，`ocean` `schCheck` **`ok=27, err=0`** | 零错可导入 OA 原理图 | **PASS** |

## 3. 复现与可视化导入命令

```bash
# 1. 重跑 36 项 5 角 PVT + PSS/PNOISE + SOA 签核
cd /home/anqi/workspace/anqi/google/item1_macros_work && python3 run_item1_macros.py

# 2. 在 Virtuoso 中构建 mypipe_tb_sch/tb_item1_4macros_vis 可视化台架
bash cadence_tb/import_cadence_tb.sh /home/anqi/workspace/anqi/google/oa_fullchip_work
```
