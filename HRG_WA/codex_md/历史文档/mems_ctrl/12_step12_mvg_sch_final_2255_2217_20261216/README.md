> Codex 文档归档副本｜原路径：[mems_ctrl/12_step12_mvg_sch_final_2255_2217_20261216/README.md](<../../../../mems_ctrl/12_step12_mvg_sch_final_2255_2217_20261216/README.md>)
> 来源提交：`5480de9d585c`；源 SHA256：`c1851fc318a0a22d12a7325d00a55a1a7111e5a82c25fbb284df326de1285fe1`。历史结论须结合版本阅读。

# Step-12 Final `MVG-Sch` (`34/34`) Signoff Package — `mypipe2255_v1` & `mypipe2217_b1`

- **Deliverable**: `mems_ctrl/12_step12_mvg_sch_final_2255_2217_20261216/` (19 self-contained LF files, zero OA writes by default: `APPLY_OA=0 EXPORT_NL=0`).
- **Official Datasheet Benchmark**: `G:\学习资料\techrevzwb\芯片说明\LTC2255.pdf` (`14-bit, 125 MS/s, 1 Vpp/2 Vpp, 3.0 V`; Fig. 9 reference bypass) & `LTC2217.pdf` (`16-bit, 105 MS/s, 2.75 Vpp, 3.3 V`; top-level 16-bit deferred to separate `Stage K3–K5` after `mypipe2255_v1` `34/34`).
- **Companion Audit Report**: `google_md/35_MEMS_md_Step11穿透评审_LTC2255_2217对标与Step12最终34_34签核包_20261216.md`.

---

## 1. What Step-12 Locks & Fixes (Round-13 Forensic Root-Cause Closure)

Step-11 proved **`BANBA_V8 + Fig.9` (`9/9` PASS, PSRR peak `-55..-60 dB`, STB `88–105°`)**, **`SAR11_V5` (`C_brg=4.826u`, `MSB m=8/LSB m=4`, `INL=1.234 LSB11`, `0.06%` bit weights, `33/33` LSB active)**, and **`S4-2` (`0.0046°`)** — all locked bit-for-bit in Step-12.

Step-12 closes **all 5 remaining Step-11 FAILs + `B26`** with zero guesswork and zero SOA violations at `FF -40°C / 1.98 V`:

| Tag | Step-11 FAIL Closed | Root Cause Proven from Silicon | Exact Step-12 Transistor-Level Fix |
|---|---|---|---|
| **R13-1a** | `S2-1a` (`11.19 b / 70.36 dB`), `S2-1b` (`9.48 b / 60.16 dB`), `S2-3` (`INL 2.178`), `S2-2`, `S3-1/2` | `STAGE1 DAC1` still used legacy `3.3 V` `42×5p0v` `BOOTSTRAP1` (`M536+M524` stacked `>1.8V`, dead `M508/M546`) driving 32× `1p8v` NMOS-only `L=350n` switches `M196..M631` (0 SOA proves `CK1/CK2 ≤ 1.8V`). Above `1.05 V` (`|u|>0.65`), `V_ov→0` → `R_on` jumps `337 Ω → 1 MΩ`, causing `S1-3b` `code4=1/14` `+0.42%` expansion + `s1_vcm` `-78 mV` collapse and `S2-1b` Nyquist `H3/H5/H7` all at `0°` phase. | Replace `DAC1 BOOTSTRAP1` + 32× NMOS-only `M196..M631 (L=350n)` with **32× `1p8v` `L=180n` CMOS TGs (`N: 8u×2=16u` + `P: 18u×2=36u`, `R_on = 58–80 Ω` flat across `[0.60, 1.20 V]`, `τ = 16 ps` TT / `47 ps` SS, 0 SOA)** + `DAC1_SW_DRV` (matched `<15 ps` skew + `1p8v` `M_iref` 10 µA sink); upgrade `STAGE1` `M732/M729/M730` to `L=180n` CMOS TG (`CLK_TP/_CLK_TP`, preserving exact `0.50 ns` bottom-plate lead) & `trans_s2_2` 2× (`4u N / 8u P`). |
| **R13-1b** | `S4-1` DC `+450 mV` `-2.0 mV` expansion & `INPUT_SH` Nyquist tracking | `INPUT_SH` still used `27×5p0v` `BOOTSTRAP` (`M474/M116` `V_th=1.15 V` cutoff at `AIN > 0.75 V`) driving `370u/500n` `5p0v` `M113/M450` + over-long `CB11` `1.35 ns` open-loop `SHA` deadband. | Replace `M113/M450 (5p0v)` + `U2(BOOTSTRAP)` with **`1p8v` `L=180n` CMOS TGs (`N: 10u×20=200u` + `P: 20u×24=480u`, `R_on = 6.2–7.8 Ω` flat, `τ = 32 ps`, `HD3_track < -92 dBc @ 4.8 MHz`, 0 SOA)** driven by `_CLK1/CLK1`; upgrade `CLK_BUF` → **`CLK_BUF_NOV3`** (`CB12_DLY_0P45N` `0.45 ns` + matched `TG+INV` `<20 ps` skew + `INV24/32/36` drivers). |
| **R13-2** | `S4-1 sh_vcm = 0.820 V` (`-80 mV`, FAIL vs `[0.87, 0.93] V`) | Two additive skew/charge-injection terms (`0 diff` in `CMFB/SHA` vs `S1-2b 0.8993 V`): (A) `_CLK2` lagged `CLK2` by `0.35 ns` (`M324/M328` early turn-off + uncompensated `I382` PMOS kick, `-36..-45 mV`); (B) `M318–M320` (`92.4 µm` NMOS) dumped `-55 fC` onto `0.8 pF` `VO_P/VO_N` (`-69 mV` plunge; absent in `S1-2b` `11 pF`) while slow `350n` `M325/M321` kept `I383–I385` PMOS ON (`-35..-43 mV`). | (1) Wire `INPUT_SH` `U6(CMFB)` `_CLK` pin to **`_CLK_BP`** (opens `I383–I385` `0.45 ns` strictly BEFORE `M318–M320` on `_CLK1`); (2) Add local `L=180n` `TG+INV` zero-skew (`<10 ps`) clock conditioners inside `CMFB` for BOTH `_CLK/CLK` and `CLK2/_CLK2` (keeping `M352 L=550n m=1` so `S1-2b ≈ 0.899 V` AND `S4-1 ≈ 0.898 V`). |
| **R13-3** | `B26` (`DONE` 0.15 ns pulse filtered) & `S5-1 SS 85°C/1.62 V SAR_DONE=False` | `SAR11_V5` had `M_tail1=3u/240n` + `4× SL5_DLY` → `T_12b(TT)=45.8 ns` (pre-B26) / `39.5 ns` (post-B26) → `T_12b(SS)~61 ns >> 45.96 ns`, plus slow `SL5_DLY` on `X_dndly`. | **`SAR11_FULL_180_V6`** (`ckt_sar11_full_180_v6.scs`): locks `C_brg=4.826u`, `MSB m=8/LSB m=4`, `M_in=8u×4/240n` (`15 vs 15` symmetry); restores **`M_tail1=6.0u/200n m=1`** (`2.4×` drive); halves async delay **`4× → 2× SL6_DLY_0P30N (450n/4.2u)`** (`~0.60 ns = 20 τ_MSB`); replaces `X_dndly` with **4× fast `SL6_INV` (`~0.28 ns`)** → `T_12b(TT)~21.5 ns` (`DONE` `24.5 ns`), `T_12b(SS)~34.4 ns < 45.96 ns` (`DONE` `11.6 ns`). |
| **Bonus** | `log_s4_1` `L_F9_*` numerical trap ringing | Ideal `0.5/0.8 nH` ESL with `30 mΩ` ESR rings numerically at `>20 GHz`. | Added parallel `R_DMP_* = 50 Ω` across every `L_F9_*` (`0.07%` at `10.88 MHz`, kills `>20 GHz` numerical ringing). |

---

## 2. Package Manifest (19 Files, Pure UTF-8 no-BOM LF)

- **Main drivers**: `run_step12_signoff.sh`, `tb_signoff_step12.py`, `tb_post_signoff_step12.py`
- **Custom transistor subcircuits**: `ckt_bandgap_sub1v_180_v8.scs`, `ckt_sar11_full_180_v6.scs`, `ckt_clk_gen_nonov_180_v3.scs`, `step12_helpers.scs`
- **Verilog-A harnesses**: `va_clk_stim_v4.va`, `va_cmfb_ideal_v4.va`, `va_adc_capture_v3.va`, `va_sar11_backend_v3.va`, `va_hrg_piezo_afe_src_v3.va`, `va_xtor_bus_capture_v2.va`
- **Environment & optional OA scripts** (`APPLY_OA=0 EXPORT_NL=0` default): `step12_env.sh`, `step12_cdsenv.sh`, `tb_fix_2255_step12_oa.il`, `tb_fix_2217_k2b_res_dlib.il`, `tb_export_netlists_step12.il`
- **Manual**: `README.md`

---

## 3. Stage & Gate-Driven Server Execution SOP (No Calendar Schedules)

### Gate E0 — Preflight & Zero-Corruption Sync
```bash
SRC=/mnt/data/anqi/mems_ctrl/12_step12_mvg_sch_final_2255_2217_20261216
DST=/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step12_signoff
mkdir -p "$DST" && cp -p "$SRC"/* "$DST"/
cd "$DST"
sha256sum * | diff -u <(cd "$SRC" && sha256sum *) -
bash -n run_step12_signoff.sh && python3 -m py_compile tb_signoff_step12.py tb_post_signoff_step12.py
python3 tb_post_signoff_step12.py --self-test
```
**Exit Gate E0**: 19/19 SHA-256 identical, zero syntax errors, `--self-test` PASS.

### Batch 0 — Dry-Run Netlist Generation (`DRY_RUN=1`, Zero OA Writes)
```bash
DRY_RUN=1 APPLY_OA=0 EXPORT_NL=0 bash run_step12_signoff.sh
```
**Exit Gate Batch 0**: 22 benches generated cleanly; verify `BANBA_SUB1V_REF_180_V8`, `SAR11_FULL_180_V6`, `DAC1_SW_DRV`, `CM12_TG`, `CB12_DLY_0P45N`, `M113P/M450P`, `M732P/M729P/M730P`, `R_DMP_RD1` present and `BOOTSTRAP1` / `U2.*BOOTSTRAP` / `V5` = 0 active instances.

### Batch 1 — 10-Bench `FAST` Smoke Gate (21 Evaluated Gates — Mandatory Stop Gate!)
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 STAGES="FAST" SPECTRE_MT=8 bash run_step12_signoff.sh
```
**Exit Gate Batch 1 (`21/21 PASS` required before full run)**:
1. `S1-1` (`9/9` PASS, `BANBA_V8 + Fig.9`);
2. `S1-2b` (`2/2` PASS, `cm ≈ 0.899 V ± 25 mV`, `ripple < 25 mVpp`);
3. `S1-3b` (`2/2` PASS, 16 codes, `code4=1/14` `G1` flat within `±0.15%`, `s1_vcm` no `-78 mV` collapse);
4. `S1-4` (`2/2` PASS, `all_done=True`, `INL < 1.5 LSB11`, `lsb_active = 33/33`);
5. `S2-1a` (`ENOB ≥ 12.0 b`, `SFDR ≥ 82.0 dB`), `S2-1b` (`ENOB ≥ 11.5 b`, `SFDR ≥ 78.0 dB`), `S2-3` (`INL < 2.0 LSB14`, `rev = 0`);
6. `S4-1` (`err < 1.0 mV` AND **`sh_vcm ∈ [0.870, 0.930] V`**) + `S4-2` (`< 0.05°`);
7. `S5-1` (`ff_m40_1p98` AND **`ss_85_1p62`**: `0 err / 0 SOA / SAR_DONE = True`!).

> **HALT RULE**: If Batch 1 does NOT reach **`21/21 PASS`**, HALT immediately and return `results/step12_signoff/` + `SIGNOFF_REPORT_step12.md` without wasting compute on `S3/S5-2/S5-3`.

### Batch 2 — Full `34/34 MVG-Sch` Closure (Only after Batch 1 = `21/21 PASS`!)
```bash
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 STAGES="S1"       SPECTRE_MT=8 bash run_step12_signoff.sh
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 STAGES="S2 S3 S4" SPECTRE_MT=8 bash run_step12_signoff.sh
DRY_RUN=0 APPLY_OA=0 EXPORT_NL=0 AUTO_TRIM_BANBA=0 STAGES="S5"       SPECTRE_MT=8 bash run_step12_signoff.sh
```
**Final Signoff Gate (`MVG-Sch`)**:
- `results/step12_signoff/SIGNOFF_REPORT_step12.md` & `signoff_report_step12.json` report **`34 PASS / 0 FAIL`**;
- All 22 Spectre runs `rc=0`, **`0 errors`**, **`0 SOA violations`**;
- Only after **`34/34 PASS`** is `mypipe2255_v1` signed off for **`MVG-Sch`** (proceeding to `Stage K3–K5` for `mypipe2217_b1` and `Level S6` layout/PEX for `Signoff-TO`).
