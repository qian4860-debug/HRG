# Step-22 Dual-Track Unconditional Signoff Audit Report

- **Gates Passed**: **11/12** (FAIL = `0`)
- **Track-1 (`mypipe2255_v1`) Verdict**: **`PASS_UNCONDITIONAL_MVG_SCH`** (`with_SPECTRE_17237=0`, `total_soa=0`)

| Track | Gate | Status | Detail |
|---|---|---|---|
| `T1-GLOBAL-2255` | 2255 Zero SPECTRE-17237 & Zero Errors & Zero SOA across ALL Track-1 logs | **PASS** | `t1_logs=29, with_17237=0, err_logs=0, total_soa=0` |
| `T1-2255` | t22_1b_s3_2_zero_soa_qfn32: 0 err / 0 SOA & ENOB >= 11.50b | **PASS** | `err=0, soa=0, ENOB=11.66b, SFDR=78.57dB, ANA_MDAC=12.89b, SAR11_rms=0.627LSB, P_avg=12.208mW` |
| `T1-2255` | t22_1c_s2_1b_zero_soa_sw3p0: 0 err / 0 SOA & ENOB >= 11.50b | **PASS** | `err=0, soa=0, ENOB=12.37b, SFDR=87.01dB, ANA_MDAC=Noneb, SAR11_rms=NoneLSB, P_avg=NonemW` |
| `T1-2255` | t22_1d_s3_1_zero_soa_pwr: 0 err / 0 SOA & ENOB >= 11.50b | **PASS** | `err=0, soa=0, ENOB=11.51b, SFDR=77.25dB, ANA_MDAC=13.21b, SAR11_rms=0.78LSB, P_avg=9.56mW` |
| `T1-2255-F7` | t22_4_pelgrom_mc200: 0 SOA & non-zero SHA/AMP1/CMP Pelgrom + BANBA process | **PASS** | `err=0, soa=0, SHA={'n': 201, 'mean': 0.0071, 'sigma': 0.6878}, AMP1={'n': 201, 'mean': 0.0027, 'sigma': 0.5019}, CMP={'n': 201, 'mean': 0.014, 'sigma': 2.6739}, VCM_proc={'n': 202, 'mean': 0.9, 'sigma': 0.005}` |
| `T1-2255-SOA6` | Targeted 6 Previously-Failing benches_34 (S22-1..S22-5): 6/6 0 err / 0 SOA | **PASS** | `n=6/6, err=0, soas={'log_s5_1_pvt_ff_m40_1p80.txt': 0, 'log_s1_4_sar11_full_tran.txt': 0, 'log_s1_1_banba_signoff.txt': 0, 'log_s5_1_pvt_tt_27_1p80.txt': 0, 'log_s5_1_pvt_sf_27_1p80.txt': 0, 'log_s1_3b_stage1_129pt.txt': 0}` |
| `T1-2255-5SEED` | 5-Seed S5-2 Tran-Noise: 5/5 0 SOA, mean(ENOB)>=11.50b, min>=11.45b | **PASS** | `n=5, enobs=[11.73, 11.62, 11.69, 11.69, 11.77], mean=11.7b, min=11.62b, soas=[0, 0, 0, 0, 0]` |
| `T1-2255-34GATE` | Full 20-Bench Active 2255 0-SOA & 5-Corner PVT SAR_DONE Regression (benches_34) | **PASS** | `n=20, err=0, 17237=0, total_soa=0, pvt_done={'ss_85_1p62': '6/6', 'ff_m40_1p80': '6/6', 'tt_27_1p80': '6/6', 'fs_27_1p80': '6/6', 'sf_27_1p80': '6/6'}` |
| `T2-2217-K3_3` | k22_1a BANDGAP Trim + High-Z REGULATOR @ 3.3V (0 SOA, RG_VO>1.0V, net43~1.2V) | **PASS** | `err=0, soa=0, BG0..3=[1.594225357959117, 1.5943384179955, 1.594361147881072, 1.596420855961338], RG_VO=2.716477889902266V, net43=1.202474343261583V` |
| `T2-2217-K3_3` | k22_1d Core Opamps Mirror-Matched Biases + 100M High-Z (0 SOA, AMP18 A0 >= 70 dB) | **PASS** | `err=0, soa=0, AMP18={'A0_dB': 73.63, 'fu_MHz': 785.08, 'PM_ol_deg': -26.7, 'f_mdac_MHz': 223.79, 'PM_mdac_deg': 48.17}, A13={'A0_dB': 67.36, 'fu_MHz': 774.6, 'PM_ol_deg': -21.49, 'f_mdac_MHz': 389.36, 'PM_mdac_deg': 19.58}, A12={'A0_dB': 74.71, 'fu_MHz': 1292.08, 'PM_ol_deg': -33.69, 'f_mdac_MHz': 693.9, 'PM_mdac_deg': -4.09}, A16={'A0_dB': 62.48, 'fu_MHz': 958.66, 'PM_ol_deg': -16.94, 'f_mdac_MHz': 433.19, 'PM_mdac_deg': 32.07}, A18_dc={VBN:0.4882861377540449,VBP1:1.166063376921092,VBP2:1.224823837331914,net69:1.318502818022091}` |
| `T2-2217-K3_3-DIAG` | k22_2a Dual-Domain Top DC (VCM/VREF on LVDD18! + SENSE=1.25V): convergence & SOA drop | **WARN_BOUNDARY_SOA** | `err=0, soa=36, I33=2.2mA, I18=12.39mA, IP=16.36mA, P_tot=59.01mW, VCM=0.6566358080931881V, VREF=1.789464203820712V` |
| `T2-2217-K3_3` | k22_2b AMP4 (>=10dB) & AMP5 (>=60dB) Restored Biases + 100M High-Z @ 1.8V (0 SOA) | **PASS** | `err=0, soa=0, AMP4={'A0_dB': 12.61, 'fu_MHz': 973.84, 'PM_ol_deg': 89.74, 'f_mdac_MHz': 433.93, 'PM_mdac_deg': 111.64}, AMP5={'A0_dB': 78.9, 'fu_MHz': 2186.92, 'PM_ol_deg': 63.95, 'f_mdac_MHz': 575.09, 'PM_mdac_deg': 85.72}` |
