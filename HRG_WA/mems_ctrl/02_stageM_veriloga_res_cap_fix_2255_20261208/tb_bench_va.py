#!/usr/bin/env python3
"""tb_bench_va.py -- Verilog-A + native Spectre bench generator for Stage M & Stage H.

Fixes tb_bench.py defects (google_md/13 F6) and adds full Verilog-A co-simulation:
  1. Strict Line-1 title comment + `global 0 ...` placed strictly AFTER
     `simulator lang=spectre` (never on Line 1).
  2. Clean `ahdl_include` references to the 5 Verilog-A modules in --va-dir:
       va_clk_stim.va, va_cmfb_ideal.va, va_ref_pulse.va,
       va_adc_capture.va, va_sar11_backend.va
  3. Supports 7 complete benches:
       m1_ref_dc_tran   : FLEXIBLE_REFERENCE DC (SENSE sweep + -40..85C temp sweep)
                          + va_ref_pulse 1.5 pC dynamic ripple (100 pF vs 1 uF)
       m2_bias_mode     : BIAS1 & BIAS2 IREF (10/20/60 uA) + ADJ10/ADJ11 M3 sweep
       m3_sha_stb3loop  : SHA + va_cmfb_ideal + native iprobe (DM loop + CMFB loop)
                          running dc + stb + ac + noise (both 10uA gyro & 60uA fast)
       m3_sha_cmfb_tran : SHA + REAL switched-cap CMFB + va_clk_stim locking tran
       m4_ish_tran_m1   : INPUT_SH (SHA+CMFB+BOOTSTRAP+CLK_BUF) sine + Innovation M1
                          cross-window hard-reset transient
       m5_stage1_65pt   : PIPELINED_ADC_STAGE1 + va_clk_stim (65-pt ramp) +
                          va_adc_capture -> stage1_65pt.csv (for mypipe_residue_cal.m)
       h2_top_hybrid14  : Innovation M6 my2255-Hybrid 14-bit Top replacing U8 Flash
                          with va_sar11_backend.va -> hybrid14_fft.csv (for tb_fft.py)

Pure Python 3 stdlib (no numpy).
"""
import argparse
import os
import re
import sys

PDK = '/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0'
SOA_INC = os.path.join(PDK, 'models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs')


def extract_subckt_lib(deck_path):
    """Extract includes + all subckt..ends blocks from a repaired deck (strip Top calls/analyses)."""
    with open(deck_path, 'r', encoding='utf-8', errors='replace') as f:
        lines = f.read().splitlines()

    includes = []
    subckts = []
    in_sub = False
    for ln in lines:
        s = ln.strip()
        if re.match(r'^include\s+', s):
            if 'SOA.scs' not in s:
                includes.append(ln)
            continue
        if re.match(r'^subckt\s+', s):
            in_sub = True
            subckts.append(ln)
            continue
        if in_sub:
            subckts.append(ln)
            if re.match(r'^ends\b', s):
                in_sub = False
    return includes, subckts


def common_header(title, includes, va_files, soa=True):
    out = [
        '// ' + title,
        'simulator lang=spectre',
        'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ]
    out.extend(includes)
    if soa and os.path.exists(SOA_INC):
        out.append('include "%s"' % SOA_INC)
    for vf in va_files:
        out.append('ahdl_include "%s"' % vf)
    out.append('')
    return out


def power_rails(vdd=1.8):
    return [
        '// All 5 mypipe2255 global rails explicitly driven',
        'V_VDD2 (VDD2! 0) vsource dc=%.4g' % vdd,
        'V_VDD1 (VDD1! 0) vsource dc=%.4g' % vdd,
        'V_P    (P!    0) vsource dc=%.4g' % vdd,
        'V_GND1 (GND1! 0) vsource dc=0',
        'V_G    (G!    0) vsource dc=0',
        '',
    ]


def build_m1_ref_dc_tran(args, includes, subckts):
    va = [
        os.path.join(args.va_dir, 'va_clk_stim.va'),
        os.path.join(args.va_dir, 'va_ref_pulse.va'),
    ]
    out = common_header('Stage M1: FLEXIBLE_REFERENCE DC + Temp + Dynamic Ripple Bench', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters v_sense=0.0 c_dec=100p q_load=1.5p ref_en=1.8',
        'V_EN    (EN       0) vsource dc=ref_en',
        'V_SENSE (SENSE_IN 0) vsource dc=v_sense',
        'V_A0    (ADJ0     0) vsource dc=0',
        'V_A1    (ADJ1     0) vsource dc=0',
        'V_A2    (ADJ2     0) vsource dc=0',
        'V_A3    (ADJ3     0) vsource dc=0',
        'V_A4    (ADJ4     0) vsource dc=0',
        '',
        'X_DUT (ADJ0 ADJ1 ADJ2 ADJ3 ADJ4 EN REFH REFL SENSE_IN VCM) FLEXIBLE_REFERENCE',
        'C_REFH (REFH 0) capacitor c=c_dec',
        'C_REFL (REFL 0) capacitor c=c_dec',
        'C_VCM  (VCM  0) capacitor c=100p',
        '',
        'X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST NC_P NC_N 0) va_clk_stim fs=%.6e vdd=%.4g vcm=0.9 stim_mode=0 v_amp=0.0' % (args.fs, args.vdd),
        'X_LOAD (REFH REFL CLK2 0) va_ref_pulse q_pulse=q_load t_width=2n t_edge=200p enable=1.0',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_s0   dc homotopy=all',
        'sw_s    sweep param=v_sense values=[0 0.9 1.8] {',
        '  dc_s  dc homotopy=all',
        '}',
        'sw_t    sweep param=temp start=-40 stop=85 step=25 {',
        '  dc_t  dc homotopy=all',
        '}',
        'tran_100p tran stop=%.6e errpreset=moderate' % (20.0 / args.fs),
        'alt_1u alter param=c_dec value=1u',
        'tran_1u   tran stop=%.6e errpreset=moderate' % (20.0 / args.fs),
        'save V_VDD2:p VCM REFH REFL SENSE_IN X_DUT.U5.VBN X_DUT.U5.VBP',
        'saveOptions options save=selected',
    ])
    return out


def build_m2_bias_mode(args, includes, subckts):
    out = common_header('Stage M2: BIAS1 & BIAS2 IREF + ADJ10/ADJ11 Power-Scaling Bench', includes, [], args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters iref_val=10u adj10_v=0 adj11_v=0',
        'V_EN  (EN  0) vsource dc=%.4g' % args.vdd,
        'V_ENb (_EN 0) vsource dc=0',
        'V_A10 (ADJ10 0) vsource dc=adj10_v',
        'V_A11 (ADJ11 0) vsource dc=adj11_v',
        'I_B1  (VDD2! IREF1) isource dc=iref_val',
        'I_B2  (VDD2! IREF2) isource dc=iref_val',
        '',
        'X_B1 (ADJ10 ADJ11 IREF1 B1_VBN1 B1_VBP1 B1_VBP2 _EN) BIAS1',
        'X_B2 (ADJ10 ADJ11 EN IREF2 B2_VBN1 B2_VBN2 B2_VBP B2_VBP1 B2_VBP2) BIAS2',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_nom dc homotopy=all',
        'sw_iref sweep param=iref_val values=[5u 10u 20u 60u] {',
        '  dc_i dc homotopy=all',
        '}',
        'alt_m01 alter param=adj11_v value=%.4g' % args.vdd,
        'dc_m01 dc homotopy=all',
        'alt_m10a alter param=adj10_v value=%.4g' % args.vdd,
        'alt_m10b alter param=adj11_v value=0',
        'dc_m10 dc homotopy=all',
        'alt_m11 alter param=adj11_v value=%.4g' % args.vdd,
        'dc_m11 dc homotopy=all',
        'save V_VDD2:p IREF1 IREF2 B1_VBN1 B1_VBP1 B1_VBP2 B2_VBN1 B2_VBN2 B2_VBP B2_VBP1 B2_VBP2',
        'saveOptions options save=selected',
    ])
    return out


def build_m3_sha_stb3loop(args, includes, subckts):
    va = [os.path.join(args.va_dir, 'va_cmfb_ideal.va')]
    out = common_header('Stage M3a: SHA + Ideal Verilog-A CMFB DC / 3-Loop STB / AC / Noise Bench', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters iref_sha=%.4gu cl_se=4.0p vid_dc=0.0' % args.iref_uA,
        'V_A10 (ADJ10 0) vsource dc=0',
        'V_A11 (ADJ11 0) vsource dc=0',
        'V_ENb (_EN   0) vsource dc=0',
        'I_REF (VDD2! IREF1) isource dc=iref_sha',
        '',
        '// Differential closed-loop unity-gain DC bias via giant feedback R + AC break',
        '// Native Spectre iprobe for exact DM loop stability (stb_dm) & CMFB loop (stb_cm)',
        'V_CM_IN (VCM_REF 0) vsource dc=0.9',
        'V_ID    (VID_P VCM_REF) vsource dc=vid_dc mag=1.0',
        'V_IDN   (VID_N VCM_REF) vsource dc=-vid_dc mag=-1.0',
        '',
        '// Differential feedback resistors (100k) + large AC coupling C for STB loop gain',
        'R_INP (VID_P VI_P) resistor r=100k',
        'R_INN (VID_N VI_N) resistor r=100k',
        'R_FBP (VO_N_FB VI_P) resistor r=100k',
        'R_FBN (VO_P_FB VI_N) resistor r=100k',
        'IP_DM_P (VO_P VO_P_FB) iprobe',
        'IP_DM_N (VO_N VO_N_FB) iprobe',
        '',
        '// Realistic Stage-1 sampling load (4.0 pF SE per side = 2.0 pF diff)',
        'C_LP (VO_P 0) capacitor c=cl_se',
        'C_LN (VO_N 0) capacitor c=cl_se',
        '',
        '// Ideal continuous-time Verilog-A CMFB for isolated DC & STB bring-up',
        'X_CMFB (VO_P VO_N VCMFB_DRV 0) va_cmfb_ideal vcm_ref=0.90 v_nom=0.55 v_span=0.45 a_cm=40.0 pol=1.0 r_out=100.0',
        'IP_CM  (VCMFB_DRV VCMFB) iprobe',
        '',
        'X_DUT (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op  dc homotopy=all',
        'stb_dm stb start=10 stop=2G dec=20 probe=IP_DM_P',
        'stb_cm stb start=10 stop=2G dec=20 probe=IP_CM',
        'ac_cl  ac  start=10 stop=2G dec=20',
        'noi_dm noise (VO_P VO_N) iprobe=V_ID start=1 stop=100M dec=10',
        'save V_VDD2:p VI_P VI_N VO_P VO_N VCMFB X_DUT.U2_VO_P X_DUT.U2_VO_N X_DUT.U4_VO_P X_DUT.U4_VO_N',
        'saveOptions options save=selected',
    ])
    return out


def build_m3_sha_cmfb_tran(args, includes, subckts):
    va = [os.path.join(args.va_dir, 'va_clk_stim.va')]
    out = common_header('Stage M3b: SHA + REAL Switched-Cap CMFB Transient Locking Bench', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters iref_sha=%.4gu iref_cm=10u cl_se=4.0p' % args.iref_uA,
        'V_A10 (ADJ10 0) vsource dc=0',
        'V_A11 (ADJ11 0) vsource dc=0',
        'V_ENb (_EN   0) vsource dc=0',
        'V_VCM (VCM   0) vsource dc=0.9',
        'I_SHA (VDD2! IREF1) isource dc=iref_sha',
        'I_CM  (VDD2! IREF0) isource dc=iref_cm',
        '',
        'X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim fs=%.6e vdd=%.4g vcm=0.9 stim_mode=0 v_amp=0.05 fin=1.0e6' % (args.fs, args.vdd),
        'R_IP (INP  VI_P) resistor r=100k',
        'R_IN (INN  VI_N) resistor r=100k',
        'R_FP (VO_N VI_P) resistor r=100k',
        'R_FN (VO_P VI_N) resistor r=100k',
        'C_LP (VO_P 0) capacitor c=cl_se',
        'C_LN (VO_N 0) capacitor c=cl_se',
        '',
        'X_SHA  (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA',
        'X_CMFB (CLK2 IREF0 VCMFB VCM VO_N VO_P _CLK _CLK1 _CLK2 _EN) CMFB',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % (32.0 / args.fs),
        'save V_VDD2:p VO_P VO_N VCMFB CLK2 X_SHA.U2_VO_P X_SHA.U2_VO_N',
        'saveOptions options save=selected',
    ])
    return out


def build_m4_ish_tran_m1(args, includes, subckts):
    va = [
        os.path.join(args.va_dir, 'va_clk_stim.va'),
        os.path.join(args.va_dir, 'va_adc_capture.va'),
    ]
    cap_csv = os.path.abspath(os.path.join(args.out_dir, 'm4_ish_m1_capture.csv'))
    out = common_header('Stage M4: INPUT_SH (SHA+CMFB+BOOTSTRAP) Innovation M1 Cross-Window Bench', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters iref_cm=10u iref_sha=%.4gu' % args.iref_uA,
        'V_EN    (EN        0) vsource dc=%.4g' % args.vdd,
        'V_VCM   (VCM       0) vsource dc=0.9',
        'V_VIN   (VIN_CM    0) vsource dc=0.9',
        'V_A5    (ADJ5      0) vsource dc=0',
        'V_A6    (ADJ6      0) vsource dc=0',
        'V_A7    (ADJ7      0) vsource dc=0',
        'V_A8    (ADJ8      0) vsource dc=0',
        'V_A9    (ADJ9      0) vsource dc=0',
        'V_A10   (ADJ10     0) vsource dc=0',
        'V_A11   (ADJ11     0) vsource dc=0',
        'V_AEN   (ADJ567_EN 0) vsource dc=0',
        'I_REF   (VDD2! IREF)  isource dc=iref_cm',
        'I_REF1  (VDD2! IREF1) isource dc=iref_sha',
        '',
        '// Mode 2: 8 cycles at +0.45V (drive sat) -> 2 guard-slot reset cycles -> 10mV sense probe',
        'X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST AIN _AIN 0) va_clk_stim fs=%.6e vdd=%.4g vcm=0.9 stim_mode=2 v_amp=0.45 m1_pre_cyc=8 m1_rst_cyc=2 m1_v_sense=0.01' % (args.fs, args.vdd),
        '',
        'X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ567_EN AIN CLK EN IREF IREF1 VCM VIN_CM VO_N VO_P _AIN _CLK) INPUT_SH',
        'C_LP (VO_P 0) capacitor c=3.6p',
        'C_LN (VO_N 0) capacitor c=3.6p',
        'V_ZERO (Z0 0) vsource dc=0',
        'X_CAP (CLK2 AIN _AIN VO_P VO_N Z0 Z0 Z0 Z0 0) va_adc_capture out_file="%s" v_th=0.9 trig_dir=-1 skip_first=0' % cap_csv,
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % (24.0 / args.fs),
        'save V_VDD2:p AIN _AIN VO_P VO_N CLK WIN_RST X_ISH.U2__HVCK1 X_ISH.U2__HVCK2 X_ISH.U6_VCMFB',
        'saveOptions options save=selected',
    ])
    return out


def build_m5_stage1_65pt(args, includes, subckts):
    va = [
        os.path.join(args.va_dir, 'va_clk_stim.va'),
        os.path.join(args.va_dir, 'va_adc_capture.va'),
    ]
    cap_csv = os.path.abspath(os.path.join(args.out_dir, 'stage1_65pt.csv'))
    n_steps = 65
    warmup = 4
    hold = 2
    total_cyc = warmup + n_steps * hold + 2
    out = common_header('Stage M5: PIPELINED_ADC_STAGE1 65-Point Residue Curve Bench (Verilog-A Ramp + CSV Logger)', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        'parameters iref_st1=%.4gu' % args.iref_uA,
        'V_EN   (EN   0) vsource dc=%.4g' % args.vdd,
        'V_EN1  (EN1  0) vsource dc=%.4g' % args.vdd,
        'V_REFH (REFH 0) vsource dc=1.15',
        'V_REFL (REFL 0) vsource dc=0.65',
        'V_VCM  (VCM  0) vsource dc=0.90',
        'V_VH7  (VH7  0) vsource dc=0.90',
        'V_VH5  (VH5  0) vsource dc=0.90',
        'I_IR2  (VDD2! IREF2) isource dc=iref_st1',
        'I_IR3  (VDD2! IREF3) isource dc=10u',
        'V_IB1  (IB1  0) vsource dc=0.55',
        'V_IB2  (IB2  0) vsource dc=0.55',
        'V_IB3  (IB3  0) vsource dc=0.55',
        'V_IB4  (IB4  0) vsource dc=0.55',
        'V_IB5  (IB5  0) vsource dc=0.55',
    ])
    for a in range(10, 18):
        out.append('V_A%d (ADJ%d 0) vsource dc=0' % (a, a))
    out.extend([
        '',
        'X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim fs=%.6e vdd=%.4g vcm=0.9 stim_mode=1 v_amp=0.45 n_steps=%d warmup_cyc=%d hold_cyc=%d' % (args.fs, args.vdd, n_steps, warmup, hold),
        '',
        'X_S1 (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 INN INP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7 VH5 VO_N VO_P _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1',
        'C_LP (VO_P 0) capacitor c=1.2p',
        'C_LN (VO_N 0) capacitor c=1.2p',
        '',
        'X_CAP (CLK2 INP INN VO_P VO_N D13 D12 D11_A D10_A 0) va_adc_capture out_file="%s" v_th=0.9 trig_dir=-1 skip_first=%d' % (cap_csv, warmup),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % (total_cyc / args.fs),
        'save V_VDD2:p INP INN VO_P VO_N D13 D12 D11_A D10_A CLK1 CLK2',
        'saveOptions options save=selected',
    ])
    return out


def build_h2_top_hybrid14(args, includes, subckts):
    va = [
        os.path.join(args.va_dir, 'va_clk_stim.va'),
        os.path.join(args.va_dir, 'va_sar11_backend.va'),
    ]
    fft_csv = os.path.abspath(os.path.join(args.out_dir, 'hybrid14_fft.csv'))
    n_fft = args.n_fft
    m_bin = args.m_bin
    fin = (float(m_bin) / float(n_fft)) * args.fs
    skip = 8
    total_cyc = n_fft + skip + 2

    out = common_header('Stage H2: my2255-Hybrid 14-bit Top (INPUT_SH + STAGE1 + va_sar11_backend) Coherent FFT Bench', includes, va, args.soa)
    out.extend(subckts)
    out.append('')
    out.extend(power_rails(args.vdd))
    out.extend([
        '// Coherent sine parameters: fs=%.6e Hz, N=%d, M=%d -> fin=%.6f Hz' % (args.fs, n_fft, m_bin, fin),
        'parameters iref_sha=%.4gu iref_st1=%.4gu sar_sigma=%.4e' % (args.iref_uA, args.iref_uA, args.sar_sigma),
        'V_EN    (EN     0) vsource dc=%.4g' % args.vdd,
        'V_EN1   (EN1    0) vsource dc=%.4g' % args.vdd,
        'V_REFEN (REF_EN 0) vsource dc=%.4g' % args.vdd,
        'V_ADJEN (ADJ_EN 0) vsource dc=0',
        'V_SENCE (SENCE_IN 0) vsource dc=0',
        'I_IREF  (VDD2! IREF)  isource dc=10u',
        'I_IREF1 (VDD2! IREF1) isource dc=iref_sha',
        'I_IREF2 (VDD2! IREF2) isource dc=iref_st1',
        'I_IREF3 (VDD2! IREF3) isource dc=10u',
        'V_IB1   (IB1    0) vsource dc=0.55',
        'V_IB2   (IB2    0) vsource dc=0.55',
        'V_IB3   (IB3    0) vsource dc=0.55',
        'V_IB4   (IB4    0) vsource dc=0.55',
        'V_IB5   (IB5    0) vsource dc=0.55',
    ])
    for a in range(0, 18):
        out.append('V_A%d (ADJ%d 0) vsource dc=0' % (a, a))
    out.extend([
        '',
        'X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST AIN _AIN 0) va_clk_stim fs=%.6e vdd=%.4g vcm=0.9 stim_mode=0 v_amp=0.44 fin=%.10e' % (args.fs, args.vdd, fin),
        '',
        '// Reference block with 100 pF on-chip / H-RRM decoupling',
        'X_REF (ADJ0 ADJ1 ADJ2 ADJ3 ADJ4 REF_EN REFH REFL SENCE_IN VCM) FLEXIBLE_REFERENCE',
        'C_RH (REFH 0) capacitor c=100p',
        'C_RL (REFL 0) capacitor c=100p',
        'C_CM (VCM  0) capacitor c=100p',
        '',
        '// Transistor-level Front-End S/H + Stage-1 4-bit MDAC',
        'X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ_EN AIN CLK EN IREF IREF1 VCM VH7 SH_VON SH_VOP _AIN _CLK) INPUT_SH',
        'X_S1  (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 IB1 IB2 IB3 IB4 IB5 SH_VON SH_VOP IREF3 IREF2 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 REFH REFL RZ VCM VH7 VH5 S1_VON S1_VOP _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1',
        '',
        '// Innovation M6: Drop-in 11-bit SAR Verilog-A backend replacing terminal Flash U8',
        'X_SAR11 (CLK2 S1_VOP S1_VON D13 D12 D11_A D10_A 0) va_sar11_backend out_file="%s" vfs_diff=1.0 c_load_se=1.2p sigma_v=sar_sigma v_th=0.9 s1_mid=8 skip_first=%d' % (fft_csv, skip),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % (total_cyc / args.fs),
        'save V_VDD2:p AIN _AIN SH_VOP SH_VON S1_VOP S1_VON REFH REFL VCM CLK2',
        'saveOptions options save=selected',
    ])
    return out


BUILDERS = {
    'm1_ref_dc_tran':   build_m1_ref_dc_tran,
    'm2_bias_mode':     build_m2_bias_mode,
    'm3_sha_stb3loop':  build_m3_sha_stb3loop,
    'm3_sha_cmfb_tran': build_m3_sha_cmfb_tran,
    'm4_ish_tran_m1':   build_m4_ish_tran_m1,
    'm5_stage1_65pt':   build_m5_stage1_65pt,
    'h2_top_hybrid14':  build_h2_top_hybrid14,
}


def main():
    ap = argparse.ArgumentParser(description='Generate Spectre + Verilog-A benches for Stage M & Stage H')
    ap.add_argument('deck', help='Repaired mypipe2255_v1 deck (built by tb_deck_v3.py)')
    ap.add_argument('--bench', choices=list(BUILDERS.keys()) + ['all'], default='all')
    ap.add_argument('--va-dir', required=True, help='Directory containing va_*.va modules')
    ap.add_argument('--out-dir', required=True, help='Output directory for generated .scs benches')
    ap.add_argument('--vdd', type=float, default=1.8)
    ap.add_argument('--fs', type=float, default=10.88e6, help='Sampling rate Hz (default 10.88e6 gyro mode)')
    ap.add_argument('--iref-uA', type=float, default=10.0, help='Nominal SHA/Stage1 IREF [uA]')
    ap.add_argument('--n-fft', type=int, default=256, help='FFT length for h2_top_hybrid14 (256 quick / 1024 / 4096)')
    ap.add_argument('--m-bin', type=int, default=11, help='Coherent prime bin for h2_top_hybrid14')
    ap.add_argument('--sar-sigma', type=float, default=58e-6, help='SAR11 input-referred RMS noise [V]')
    ap.add_argument('--no-soa', dest='soa', action='store_false', default=True)
    args = ap.parse_args()

    args.va_dir = os.path.abspath(args.va_dir)
    os.makedirs(args.out_dir, exist_ok=True)
    includes, subckts = extract_subckt_lib(args.deck)
    if not subckts:
        sys.stderr.write('ERROR: no subckt blocks found in %s\n' % args.deck)
        sys.exit(2)

    targets = list(BUILDERS.keys()) if args.bench == 'all' else [args.bench]
    for bname in targets:
        lines = BUILDERS[bname](args, includes, subckts)
        out_path = os.path.join(args.out_dir, 'tb_%s.scs' % bname)
        with open(out_path, 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(lines) + '\n')
        print('tb_bench_va OK -> %s (%d lines)' % (out_path, len(lines)))


if __name__ == '__main__':
    main()
