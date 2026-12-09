#!/usr/bin/env python3
"""tb_bench_step03.py -- Step-03 Spectre bench generator for mypipe2255_v1 & mypipe2217_b1.

Fixes EVERY Round-4 forensic root cause found in Step-02 run1/run2:
  1. Idempotent deck-level patcher (guarded by `// STEP03_PATCHED_V1`) for SHA
     (current-balanced /3 folding-node scaling incl. M277 m=42 + signal L=350n),
     AMP4 (C78/C79=8.50u, R83/R129=1.20k), and BANDGAP (R53=10R, R57=40k), plus
     optional AMP3/AMP4 iprobe insertion.
  2. Dual-mode clock generator (`va_clk_stim_v2.va`):
       - `clk_mode=0` for standalone M3b (CLK/CLK1/CLK2 IN-PHASE, matching INPUT_SH/CLK_BUF)
       - `clk_mode=1` for STAGE1 & Top (CLK=_CLK1 ANTI-PHASE + RZ=1.8V normal run)
  3. True noiseless RTI noise bench in `m3a_sha_ol_noise` (ZERO 100k series resistors!).
  4. Real ACTIVE (`_EN=0`) M3b transient bench saving V_GND1:p for anti-shutdown gating.
  5. Concrete transistor-level Banba sub-1V reference (`ckt_bandgap_sub1v_180.scs`)
     and 11-bit SAR core (`ckt_sar11_core_180.scs`) benches.
  6. HRG 5-electrode piezo TDM front-end bench (`va_hrg_piezo_afe_src.va`).
  7. Stage K2/K3 `mypipe2217_b1` AMP4 (R219/R771=160R/110R) verification bench.

Pure Python 3 stdlib (no numpy).

Usage:
  python3 tb_bench_step03.py --deck2255 <deck_2255.scs> --model-dir <step03_dir> \
      --out-dir <out_benches> [--deck2217 <deck_2217.scs>] [--bench all|<name>]
"""
import argparse
import os
import re
import sys

PDK_BASE_DEFAULT = (
    '/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/'
    '1830an18ba/../models/Spectre_lib/1830AN18BA_Rev3p10p0.scs'
)
PDK_SOA_DEFAULT = (
    '/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/'
    'models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs'
)

PDK_SECTIONS = (
    'tt_svt018', 'tt_svt050', 'tt_lvt018', 'tt_lvt050', 'tt_dvt050',
    'tt_bip', 'typ_res', 'typ_cap', 'tt_mom', 'tt_var', 'tt_dio',
    'setup', 'tt_bc018',
)

ALL_BENCHES = (
    'm1_ref_banba',
    'm1_ref_orig_patched',
    'm3a_sha_ol_noise',
    'm3b_sha_cmfb_real',
    'm4_ish_hrg_piezo',
    'm5_stage1_65pt_v2',
    'h2_top_hybrid14_v2',
    'h3_sar11_core_tran',
    'k2_k3_2217_amp4',
)

SHA_PATCH_SPEC = {
    'M277': ('700n', '42'),
    'M171': ('350n', '20'),
    'M420': ('350n', '20'),
    'M173': ('500n', '21'),
    'M359': ('500n', '21'),
    'M172': ('500n', '24'),
    'M296': ('500n', '24'),
    'M170': ('350n', '24'),
    'M178': ('350n', '24'),
    'M181': ('350n', '20'),
    'M242': ('350n', '20'),
    'M180': ('500n', '24'),
    'M240': ('500n', '24'),
}


def extract_includes_and_subckts(deck_path):
    """Return (global_line, include_lines, subckt_lines) stripping top-level insts/analyses."""
    txt = open(deck_path, 'r', encoding='utf-8', errors='replace').read()
    lines = txt.splitlines()
    global_line = None
    inc_lines = []
    sub_lines = []
    in_sub = False
    for ln in lines:
        s = ln.strip()
        if not in_sub:
            if s.startswith('global ') and global_line is None:
                global_line = s
                continue
            if s.startswith('include '):
                inc_lines.append(s)
                continue
            if s.startswith('subckt '):
                in_sub = True
                sub_lines.append(ln)
                continue
        else:
            sub_lines.append(ln)
            if s.startswith('ends '):
                in_sub = False
    return global_line, inc_lines, sub_lines


def _replace_param(line, key, val):
    pat = re.compile(r'\b' + re.escape(key) + r'=[^\s]+')
    if pat.search(line):
        return pat.sub('%s=%s' % (key, val), line, count=1)
    return line


def patch_2255_subckts_idempotent(sub_lines, insert_aux_iprobes=False,
                                  apply_sha_scale=True, apply_amp4_comp=True,
                                  apply_bg_fix=True):
    """Apply Step-03 circuit fixes idempotently to extracted 2255 subckt lines."""
    already_patched = any('STEP03_PATCHED_V1' in ln for ln in sub_lines[:10])
    out = []
    if not already_patched:
        out.append('// STEP03_PATCHED_V1: SHA(/3+L=350n) + AMP4(8.5u/1.2k) + BANDGAP(R53=10R/R57=40k)')

    cur_sub = None
    stats = dict(sha=0, amp4_c=0, amp4_r=0, bg_r=0, aux_ip=0, already_patched=already_patched)

    for ln in sub_lines:
        s = ln.strip()
        if s.startswith('subckt '):
            toks = s.split()
            cur_sub = toks[1] if len(toks) > 1 else None
        elif s.startswith('ends '):
            cur_sub = None

        # Auxiliary iprobes in SHA (always idempotent: check IP_AUX_P not already present)
        if cur_sub == 'SHA' and insert_aux_iprobes:
            if re.match(r'^U2 \(VBP1 VBP2 M180_D M240_D U2_VO_N U2_VO_P\) AMP3\b', s):
                out.append('    U2 (VBP1 VBP2 M180_D M240_D U2_VO_N_DRV U2_VO_P_DRV) AMP3')
                out.append('    IP_AUX_N (U2_VO_N_DRV U2_VO_N) iprobe')
                out.append('    IP_AUX_P (U2_VO_P_DRV U2_VO_P) iprobe')
                stats['aux_ip'] += 1
                continue
            if re.match(r'^U4 \(V VBN1 IREF VBP1 VBP2 M178_S M170_S U4_VO_N U4_VO_P\) AMP4\b', s):
                out.append('    U4 (V VBN1 IREF VBP1 VBP2 M178_S M170_S U4_VO_N_DRV U4_VO_P_DRV) AMP4')
                out.append('    IP_AU4_N (U4_VO_N_DRV U4_VO_N) iprobe')
                out.append('    IP_AU4_P (U4_VO_P_DRV U4_VO_P) iprobe')
                stats['aux_ip'] += 1
                continue

        if not already_patched:
            if cur_sub == 'SHA' and apply_sha_scale:
                toks = s.split()
                if toks and toks[0] in SHA_PATCH_SPEC:
                    new_l, new_m = SHA_PATCH_SPEC[toks[0]]
                    ln = _replace_param(ln, 'length', new_l)
                    ln = _replace_param(ln, 'm', new_m)
                    stats['sha'] += 1

            elif cur_sub == 'AMP4' and apply_amp4_comp:
                toks = s.split()
                if toks and toks[0] in ('C78', 'C79'):
                    ln = _replace_param(ln, 'l', '8.50000u')
                    ln = _replace_param(ln, 'w', '8.50000u')
                    stats['amp4_c'] += 1
                elif toks and toks[0] in ('R83', 'R129'):
                    ln = _replace_param(ln, 'm', '3')
                    ln = _replace_param(ln, 'segL', '3.600u')
                    ln = _replace_param(ln, 'segW', '1.000u')
                    stats['amp4_r'] += 1

            elif cur_sub == 'BANDGAP' and apply_bg_fix:
                toks = s.split()
                if toks and toks[0] == 'R53':
                    ln = _replace_param(ln, 'm', '4')
                    ln = _replace_param(ln, 'segL', '1.000u')
                    ln = _replace_param(ln, 'segW', '25.000u')
                    stats['bg_r'] += 1
                elif toks and toks[0] == 'R57':
                    ln = _replace_param(ln, 'm', '1')
                    ln = _replace_param(ln, 'segL', '40.000u')
                    ln = _replace_param(ln, 'segW', '1.000u')
                    stats['bg_r'] += 1

        out.append(ln)

    return out, stats


def _default_pdk_includes():
    incs = ['include "%s" section=%s' % (PDK_BASE_DEFAULT, s) for s in PDK_SECTIONS]
    incs.append('include "%s"' % PDK_SOA_DEFAULT)
    return incs


def _write_scs(path, lines):
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    with open(path, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(lines) + '\n')


def _p(base_dir, fname):
    return os.path.join(base_dir, fname).replace('\\', '/')


def _rails_2255(vdd=1.8):
    return [
        '// All 5 mypipe2255 global rails explicitly driven',
        'V_VDD2 (VDD2! 0) vsource dc=%.3f' % vdd,
        'V_VDD1 (VDD1! 0) vsource dc=%.3f' % vdd,
        'V_P    (P!    0) vsource dc=%.3f' % vdd,
        'V_GND1 (GND1! 0) vsource dc=0',
        'V_G    (G!    0) vsource dc=0',
    ]


def build_m1_ref_banba(out_dir, model_dir, inc_lines, vdd, fs):
    """Standalone transistor-level Banba sub-1V bandgap + M4 unity buffers bench."""
    incs = inc_lines if inc_lines else _default_pdk_includes()
    stop_t = 20.0 / fs
    lines = [
        '// Step 03 M1-Banba: Sub-1V Banba Bandgap + Innovation M4 Unity Buffers (1830an18ba)',
        'simulator lang=spectre',
        'global 0 GND1! VDD2!',
        '',
    ] + incs + [
        'include "%s"' % _p(model_dir, 'ckt_bandgap_sub1v_180.scs'),
        'ahdl_include "%s"' % _p(model_dir, 'va_clk_stim_v2.va'),
        '',
        'V_VDD2 (VDD2! 0) vsource dc=%.3f' % vdd,
        'V_GND1 (GND1! 0) vsource dc=0',
        'parameters c_dec=100p i_pulse=750u',
        'V_EN (EN 0) vsource dc=%.3f' % vdd,
        '',
        'X_REF (EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180',
        'C_REFH (REFH 0) capacitor c=c_dec',
        'C_REFL (REFL 0) capacitor c=c_dec',
        'C_VCM  (VCM  0) capacitor c=100p',
        '',
        '// Periodic 1.5 pC (750 uA * 2 ns) differential reference switching pulse @ fs',
        'I_P (REFH REFL) isource type=pulse val0=0 val1=i_pulse delay=40n rise=200p fall=200p width=2n period=%.6e' % (1.0 / fs),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_nom dc homotopy=all',
        'sw_t sweep param=temp start=-40 stop=85 step=25 {',
        '  dc_t dc homotopy=all',
        '}',
        'sw_vdd sweep param=vdd_sw values=[1.62 1.80 1.98] {',
        '  alt_vdd alter dev=V_VDD2 param=dc value=vdd_sw',
        '  dc_v dc homotopy=all',
        '}',
        'alt_vdd_rst alter dev=V_VDD2 param=dc value=%.3f' % vdd,
        'tran_100p tran stop=%.6e errpreset=moderate' % stop_t,
        'alt_1u alter param=c_dec value=1u',
        'tran_1u tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p VCM REFH REFL X_REF.VBG_RAW',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_m1_ref_banba.scs')
    _write_scs(path, lines)
    return path


def build_m1_ref_orig_patched(out_dir, model_dir, glb, incs, sub_patched, vdd, fs):
    """Patched original FLEXIBLE_REFERENCE (BANDGAP R53=10R/R57=40k -> VBG=1.20V clean)."""
    stop_t = 20.0 / fs
    lines = [
        '// Step 03 M1-OrigPatched: FLEXIBLE_REFERENCE with BANDGAP R53=10R/R57=40k Fix',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [''] + sub_patched + [''] + _rails_2255(vdd) + [
        '',
        'parameters v_sense=0.0 c_dec=100p',
        'V_EN    (EN       0) vsource dc=%.3f' % vdd,
        'V_SENSE (SENSE_IN 0) vsource dc=v_sense',
        'V_A0 (ADJ0 0) vsource dc=0',
        'V_A1 (ADJ1 0) vsource dc=0',
        'V_A2 (ADJ2 0) vsource dc=0',
        'V_A3 (ADJ3 0) vsource dc=0',
        'V_A4 (ADJ4 0) vsource dc=0',
        '',
        'X_DUT (ADJ0 ADJ1 ADJ2 ADJ3 ADJ4 EN REFH REFL SENSE_IN VCM) FLEXIBLE_REFERENCE',
        'C_REFH (REFH 0) capacitor c=c_dec',
        'C_REFL (REFL 0) capacitor c=c_dec',
        'C_VCM  (VCM  0) capacitor c=100p',
        'I_LOAD (REFH REFL) isource type=pulse val0=0 val1=750u delay=40n rise=200p fall=200p width=2n period=%.6e' % (1.0 / fs),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_s0 dc homotopy=all',
        'sw_t sweep param=temp start=-40 stop=85 step=25 {',
        '  dc_t dc homotopy=all',
        '}',
        'tran_100p tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p VCM REFH REFL X_DUT.U5.VBN X_DUT.U5.VBP X_DUT.U5.U6_VO',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_m1_ref_orig_patched.scs')
    _write_scs(path, lines)
    return path


def build_m3a_sha_ol_noise(out_dir, model_dir, glb, incs, sub_aux, vdd, iref_uA):
    """Step-03 M3a: AC-open (1 GH) OL + Aux STB (AMP3/AMP4) + NOISELESS 0-ohm RTI noise!"""
    lines = [
        '// Step 03 M3a: Patched SHA Open-Loop AC (1GH) + Aux STB (AMP3/AMP4) + True Noiseless RTI Noise',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [
        'ahdl_include "%s"' % _p(model_dir, 'va_cmfb_ideal_v2.va'),
        '',
    ] + sub_aux + [''] + _rails_2255(vdd) + [
        '',
        'parameters iref_sha=%.3fu cl_se=4.0p' % iref_uA,
        'V_A10 (ADJ10 0) vsource dc=0',
        'V_A11 (ADJ11 0) vsource dc=0',
        'V_ENb (_EN   0) vsource dc=0',
        'I_REF (VDD2! IREF1) isource dc=iref_sha',
        '',
        '// Noiseless DC-unity / AC-open (1 GH) differential feedback network (ZERO 100k noise resistors!)',
        'V_CM_IN (VCM_REF 0) vsource dc=%.3f' % (0.5 * vdd),
        'V_ID_P  (VI_P_AC VCM_REF) vsource dc=0 mag=0.5',
        'V_ID_N  (VI_N_AC VCM_REF) vsource dc=0 mag=-0.5',
        '// 1 GH inductor closes DC unity feedback (0 ohm thermal noise!), 1 GF cap injects AC/noise test',
        'L_FB_P  (VO_N VI_P) inductor l=1G',
        'L_FB_N  (VO_P VI_N) inductor l=1G',
        'C_IN_P  (VI_P_AC VI_P) capacitor c=1G',
        'C_IN_N  (VI_N_AC VI_N) capacitor c=1G',
        'C_LP    (VO_P 0) capacitor c=cl_se',
        'C_LN    (VO_N 0) capacitor c=cl_se',
        '',
        '// Ideal continuous-time Verilog-A CMFB + STB iprobe',
        'X_CMFB  (VO_P VO_N VCMFB_DRV 0) va_cmfb_ideal_v2 vcm_ref=%.3f v_nom=0.55 v_span=0.45 a_cm=40.0 pol=1.0 r_out=100.0' % (0.5 * vdd),
        'IP_CM   (VCMFB_DRV VCMFB) iprobe',
        '',
        'X_DUT   (ADJ10 ADJ11 IREF1 VCMFB VI_N VI_P VO_N VO_P _EN) SHA',
        '',
        '// Separate noiseless unity-gain closed-loop replica for direct true RTI noise measurement',
        '// (VO_N2 -> VI_P2, VO_P2 -> VI_N2 with ideal 0-ohm DC feedback + small 1-mV-free unity gain)',
        'V_ID_NOI (VNI_P VCM_REF) vsource dc=0 mag=1.0',
        'V_CM_N2  (VNI_N VCM_REF) vsource dc=0',
        'I_REF2   (VDD2! IREF1_N) isource dc=iref_sha',
        'E_SUM_P  (VI_P2 VNI_P VO_N2 VCM_REF) vcvs gain=-1.0',
        'E_SUM_N  (VI_N2 VNI_N VO_P2 VCM_REF) vcvs gain=-1.0',
        '// Wait: closed-loop unity feedback with 0-ohm noise uses direct voltage-follower wiring:',
        '// Direct differential unity-gain follower (VO_N2=VI_P2+V_ID_NOI/2):',
        'X_CMFB2  (VO_P2 VO_N2 VCMFB2 0) va_cmfb_ideal_v2 vcm_ref=%.3f v_nom=0.55 v_span=0.45 a_cm=40.0 pol=1.0 r_out=100.0' % (0.5 * vdd),
        'C_LP2    (VO_P2 0) capacitor c=cl_se',
        'C_LN2    (VO_N2 0) capacitor c=cl_se',
        'X_DUT_N  (ADJ10 ADJ11 IREF1_N VCMFB2 VI_N2 VI_P2 VO_N2 VO_P2 _EN) SHA',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op   dc homotopy=all',
        'ac_ol   ac start=10 stop=2G dec=20',
        'stb_cm  stb start=1k stop=2G dec=15 probe=IP_CM',
        'stb_a3  stb start=1k stop=2G dec=15 probe=X_DUT.IP_AUX_P',
        'stb_a4  stb start=1k stop=2G dec=15 probe=X_DUT.IP_AU4_P',
        '// True intrinsic SHA noise (ZERO external bench resistors; input-referred directly to V_ID_NOI!)',
        'noi_cl  noise (VO_P2 VO_N2) V_ID_NOI start=10 stop=100M dec=10',
        '',
        '// Sweep IREF = 20 uA for 14-bit settling bandwidth verification (f_u >= 72 MHz, PM >= 60 deg)',
        'alt_20u alter param=iref_sha value=20u',
        'dc_20u  dc homotopy=all',
        'ac_ol20 ac start=10 stop=2G dec=20',
        'stb_a4_20 stb start=1k stop=2G dec=15 probe=X_DUT.IP_AU4_P',
        'save V_VDD2:p V_GND1:p VO_P VO_N VI_P VI_N VCMFB X_DUT.U2_VO_P X_DUT.U2_VO_N VO_P2 VO_N2',
        'saveOptions options save=selected',
    ]
    # Note: Verify feedback polarity of E_SUM_P/E_SUM_N:
    # In SHA, VI_P -> M171 -> M170_S -> M170 -> VO_N (inverting!) and VI_N -> M420 -> M178_S -> M178 -> VO_P.
    # Actually: VI_P increases -> I(M171) increases -> I(M170) decreases -> VO_N falls!
    # So (VO_P - VO_N) / (VI_P - VI_N) > 0 (NON-INVERTING from VI_P to VO_P, INVERTING from VI_P to VO_N)!
    # Thus NEGATIVE feedback connects VO_N -> VI_P and VO_P -> VI_N (matching L_FB_P/L_FB_N!).
    # Wait: for unity-gain follower with V_ID_NOI in series between VO_N2 and VI_P2:
    #   VI_P2 = VO_N2 + 0.5*V_ID_NOI, VI_N2 = VO_P2 - 0.5*V_ID_NOI
    #   => (VI_P2 - VI_N2) = -(VO_P2 - VO_N2) + V_ID_NOI
    #   => (VO_P2 - VO_N2) = A*(VI_P2 - VI_N2) = A*(V_ID_NOI - (VO_P2 - VO_N2))
    #   => (VO_P2 - VO_N2) / V_ID_NOI = A / (1 + A) = +1.0000 !!
    # Let's replace E_SUM_P/E_SUM_N with clean 0-ohm series VCVS/vsource follower right now!
    fixed_lines = []
    skip_esum = False
    for ln in lines:
        if ln.startswith('V_ID_NOI '):
            fixed_lines.extend([
                '// Exact 0-ohm series unity-gain differential follower (noise gain = 1.0, ZERO bench R!)',
                'V_ID_NOI (VNI_D 0) vsource dc=0 mag=1.0',
                'I_REF2   (VDD2! IREF1_N) isource dc=iref_sha',
                'E_INJ_P  (VI_P2 VO_N2 VNI_D 0) vcvs gain=0.5',
                'E_INJ_N  (VI_N2 VO_P2 VNI_D 0) vcvs gain=-0.5',
            ])
            skip_esum = True
            continue
        if skip_esum:
            if ln.startswith('X_CMFB2 '):
                skip_esum = False
                fixed_lines.append(ln)
            continue
        fixed_lines.append(ln)

    path = os.path.join(out_dir, 'tb_m3a_sha_ol_noise.scs')
    _write_scs(path, fixed_lines)
    return path


def build_m3b_sha_cmfb_real(out_dir, model_dir, glb, incs, sub_patched, vdd, fs, iref_uA):
    """Step-03 M3b: REAL ACTIVE (_EN=0!) SHA + SC CMFB with IN-PHASE CLK1/CLK2 (clk_mode=0)."""
    stop_t = 32.0 / fs
    lines = [
        '// Step 03 M3b: Patched SHA + REAL SC CMFB Transient Locking (_EN=0 ACTIVE, clk_mode=0 IN-PHASE!)',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [
        'ahdl_include "%s"' % _p(model_dir, 'va_clk_stim_v2.va'),
        '',
    ] + sub_patched + [''] + _rails_2255(vdd) + [
        '',
        'parameters iref_sha=%.3fu iref_cm=10u cl_se=4.0p' % iref_uA,
        'V_A10 (ADJ10 0) vsource dc=0',
        'V_A11 (ADJ11 0) vsource dc=0',
        '// CRITICAL: _EN=0 is ACTIVE! _EN=1.8V turns M134 ON and shuts SHA+CMFB OFF (false pass!)',
        'V_ENb (_EN   0) vsource dc=0',
        'V_VCM (VCM   0) vsource dc=%.3f' % (0.5 * vdd),
        'I_SHA (VDD2! IREF1) isource dc=iref_sha',
        'I_CM  (VDD2! IREF0) isource dc=iref_cm',
        '',
        '// CRITICAL FIX: clk_mode=0 generates CLK, CLK1, CLK2 ALL IN-PHASE (exact INPUT_SH/CLK_BUF match!)',
        'X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim_v2 '
        'fs=%.6e vdd=%.3f vcm=%.3f clk_mode=0 stim_mode=0 v_amp=0.05 fin=1.0e6' % (fs, vdd, 0.5 * vdd),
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
        'tran1 tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p VO_P VO_N VCMFB CLK CLK1 CLK2 _CLK X_SHA.U2_VO_P X_SHA.U2_VO_N',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_m3b_sha_cmfb_real.scs')
    _write_scs(path, lines)
    return path


def build_m4_ish_hrg_piezo(out_dir, model_dir, glb, incs, sub_patched, vdd, fs, iref_uA):
    """Step-03 M4: INPUT_SH driven by HRG 5-electrode piezo TDM behavioral AFE source."""
    stop_t = 24.0 / fs
    csv_out = _p(out_dir, 'm4_hrg_piezo_capture.csv')
    lines = [
        '// Step 03 M4: INPUT_SH + Innovation M1 Guard-Slot driven by HRG Piezo TDM AFE Source',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [
        'ahdl_include "%s"' % _p(model_dir, 'va_clk_stim_v2.va'),
        'ahdl_include "%s"' % _p(model_dir, 'va_hrg_piezo_afe_src.va'),
        'ahdl_include "%s"' % _p(model_dir, 'va_adc_capture_v2.va'),
        '',
    ] + sub_patched + [''] + _rails_2255(vdd) + [
        '',
        'parameters iref_cm=10u iref_sha=%.3fu' % iref_uA,
        'V_EN  (EN        0) vsource dc=%.3f' % vdd,
        'V_VCM (VCM       0) vsource dc=%.3f' % (0.5 * vdd),
        'V_VIN (VIN_CM    0) vsource dc=%.3f' % (0.5 * vdd),
        'V_A5  (ADJ5      0) vsource dc=0',
        'V_A6  (ADJ6      0) vsource dc=0',
        'V_A7  (ADJ7      0) vsource dc=0',
        'V_A8  (ADJ8      0) vsource dc=0',
        'V_A9  (ADJ9      0) vsource dc=0',
        'V_A10 (ADJ10     0) vsource dc=0',
        'V_A11 (ADJ11     0) vsource dc=0',
        'V_AEN (ADJ567_EN 0) vsource dc=0',
        'I_REF  (VDD2! IREF)  isource dc=iref_cm',
        'I_REF1 (VDD2! IREF1) isource dc=iref_sha',
        '',
        'X_CLK (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST NC_P NC_N 0) va_clk_stim_v2 '
        'fs=%.6e vdd=%.3f vcm=%.3f clk_mode=0 stim_mode=0 v_amp=0.0' % (fs, vdd, 0.5 * vdd),
        '',
        '// HRG 5-electrode piezo TDM AFE source: fast TDM window (8 cyc drive -> 2 cyc bleed -> 14 cyc sense)',
        'X_HRG (AIN _AIN WIN_RST_HRG WIN_SENSE 0) va_hrg_piezo_afe_src '
        'vdd=%.3f vcm=%.3f f_car=6.8e3 t_frame=%.6e t_drive=%.6e t_bleed=%.6e '
        'tau_bleed=40e-9 v_sat=0.45 v_sense_pk=0.010 v_quad_pk=0.001' % (
            vdd, 0.5 * vdd, 24.0 / fs, 8.0 / fs, 2.0 / fs),
        '',
        'X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ567_EN AIN CLK EN IREF IREF1 VCM VIN_CM VO_N VO_P _AIN _CLK) INPUT_SH',
        'C_LP  (VO_P 0) capacitor c=3.6p',
        'C_LN  (VO_N 0) capacitor c=3.6p',
        'V_Z0  (Z0 0) vsource dc=0',
        'X_CAP (CLK2 AIN _AIN VO_P VO_N Z0 Z0 Z0 Z0 WIN_SENSE 0) va_adc_capture_v2 '
        'out_file="%s" v_th=%.3f trig_dir=-1 skip_first=0' % (csv_out, 0.5 * vdd),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p AIN _AIN VO_P VO_N CLK WIN_RST_HRG WIN_SENSE X_ISH.U2__HVCK1 X_ISH.U2__HVCK2 X_ISH.U6_VCMFB',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_m4_ish_hrg_piezo.scs')
    _write_scs(path, lines)
    return path


def build_m5_stage1_65pt_v2(out_dir, model_dir, glb, incs, sub_patched, vdd, fs, iref_st1_uA):
    """Step-03 M5: STAGE1 65-pt residue curve with FIXED anti-phase CLK=_CLK1 + RZ=1.8V!"""
    n_cyc = 4 + 65 * 2 + 4
    stop_t = n_cyc / fs
    csv_out = _p(out_dir, 'stage1_65pt_v2.csv')
    lines = [
        '// Step 03 M5: PIPELINED_ADC_STAGE1 65-Point Residue Curve (clk_mode=1 ANTI-PHASE + RZ=1.8V!)',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [
        'ahdl_include "%s"' % _p(model_dir, 'va_clk_stim_v2.va'),
        'ahdl_include "%s"' % _p(model_dir, 'va_adc_capture_v2.va'),
        '',
    ] + sub_patched + [''] + _rails_2255(vdd) + [
        '',
        'parameters iref_st1=%.3fu' % iref_st1_uA,
        'V_EN   (EN   0) vsource dc=%.3f' % vdd,
        'V_EN1  (EN1  0) vsource dc=%.3f' % vdd,
        'V_REFH (REFH 0) vsource dc=%.3f' % (0.5 * vdd + 0.25),
        'V_REFL (REFL 0) vsource dc=%.3f' % (0.5 * vdd - 0.25),
        'V_VCM  (VCM  0) vsource dc=%.3f' % (0.5 * vdd),
        'V_VH7  (VH7  0) vsource dc=%.3f' % (0.5 * vdd),
        'V_VH5  (VH5  0) vsource dc=%.3f' % (0.5 * vdd),
        'I_IR2  (VDD2! IREF2) isource dc=iref_st1',
        'I_IR3  (VDD2! IREF3) isource dc=10u',
        'V_IB1  (IB1  0) vsource dc=0.55',
        'V_IB2  (IB2  0) vsource dc=0.55',
        'V_IB3  (IB3  0) vsource dc=0.55',
        'V_IB4  (IB4  0) vsource dc=0.55',
        'V_IB5  (IB5  0) vsource dc=0.55',
        'V_A10 (ADJ10 0) vsource dc=0',
        'V_A11 (ADJ11 0) vsource dc=0',
        'V_A12 (ADJ12 0) vsource dc=0',
        'V_A13 (ADJ13 0) vsource dc=0',
        'V_A14 (ADJ14 0) vsource dc=0',
        'V_A15 (ADJ15 0) vsource dc=0',
        'V_A16 (ADJ16 0) vsource dc=0',
        'V_A17 (ADJ17 0) vsource dc=0',
        '',
        '// CRITICAL FIXES: clk_mode=1 (CLK=_CLK1 anti-phase to CLK1) + rz_init_cyc=2 (RZ=1.8V normal run!)',
        'X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST INP INN 0) va_clk_stim_v2 '
        'fs=%.6e vdd=%.3f vcm=%.3f clk_mode=1 rz_init_cyc=2 stim_mode=1 v_amp=0.45 n_steps=65 warmup_cyc=4 hold_cyc=2' % (
            fs, vdd, 0.5 * vdd),
        '',
        'X_S1 (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 '
        'IB1 IB2 IB3 IB4 IB5 INN INP IREF3 IREF2 '
        'Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 '
        'REFH REFL RZ VCM VH7 VH5 VO_N VO_P _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1',
        'C_LP (VO_P 0) capacitor c=1.2p',
        'C_LN (VO_N 0) capacitor c=1.2p',
        '',
        '// Strobe at END of amplify phase (falling edge of CLK1!)',
        'X_CAP (CLK1 INP INN VO_P VO_N D13 D12 D11_A D10_A RZ 0) va_adc_capture_v2 '
        'out_file="%s" v_th=%.3f trig_dir=-1 skip_first=4' % (csv_out, 0.5 * vdd),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p INP INN VO_P VO_N D13 D12 D11_A D10_A CLK CLK1 CLK2 RZ',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_m5_stage1_65pt_v2.scs')
    _write_scs(path, lines)
    return path


def build_h2_top_hybrid14_v2(out_dir, model_dir, glb, incs, sub_patched, vdd, fs,
                             iref_sha_uA, iref_st1_uA, n_fft=256, m_bin=11):
    """Step-03 H2: Full my2255-Hybrid 14-bit Top with Banba Ref + clk_mode=1 + RZ=1.8V + SAR11 v2."""
    fin = (float(m_bin) / float(n_fft)) * fs
    stop_t = (n_fft + 12) / fs
    csv_out = _p(out_dir, 'hybrid14_fft_v2.csv')
    lines = [
        '// Step 03 H2: my2255-Hybrid 14-bit Top (Banba Sub-1V Ref + Patched INPUT_SH + STAGE1 + va_sar11_backend_v2)',
        'simulator lang=spectre',
        glb or 'global 0 G! GND1! P! VDD1! VDD2!',
        '',
    ] + incs + [
        'include "%s"' % _p(model_dir, 'ckt_bandgap_sub1v_180.scs'),
        'ahdl_include "%s"' % _p(model_dir, 'va_clk_stim_v2.va'),
        'ahdl_include "%s"' % _p(model_dir, 'va_sar11_backend_v2.va'),
        '',
    ] + sub_patched + [''] + _rails_2255(vdd) + [
        '',
        '// Coherent sine: fs=%.6e Hz, N=%d, M=%d -> fin=%.6f Hz' % (fs, n_fft, m_bin, fin),
        'parameters iref_sha=%.3fu iref_st1=%.3fu sar_sigma=5.8000e-05' % (iref_sha_uA, iref_st1_uA),
        'V_EN    (EN     0) vsource dc=%.3f' % vdd,
        'V_EN1   (EN1    0) vsource dc=%.3f' % vdd,
        'V_REFEN (REF_EN 0) vsource dc=%.3f' % vdd,
        'V_ADJEN (ADJ_EN 0) vsource dc=0',
        'I_IREF  (VDD2! IREF)  isource dc=10u',
        'I_IREF1 (VDD2! IREF1) isource dc=iref_sha',
        'I_IREF2 (VDD2! IREF2) isource dc=iref_st1',
        'I_IREF3 (VDD2! IREF3) isource dc=10u',
        'V_IB1 (IB1 0) vsource dc=0.55',
        'V_IB2 (IB2 0) vsource dc=0.55',
        'V_IB3 (IB3 0) vsource dc=0.55',
        'V_IB4 (IB4 0) vsource dc=0.55',
        'V_IB5 (IB5 0) vsource dc=0.55',
    ] + ['V_A%d (ADJ%d 0) vsource dc=0' % (i, i) for i in range(5, 18)] + [
        '',
        '// clk_mode=1: CLK=Phi1 (INPUT_SH hold / STAGE1 sample), CLK1=Phi2 (INPUT_SH sample / STAGE1 amp), RZ=1.8V!',
        'X_STIM (CLK _CLK CLK1 _CLK1 CLK2 _CLK2 RZ WIN_RST AIN _AIN 0) va_clk_stim_v2 '
        'fs=%.6e vdd=%.3f vcm=%.3f clk_mode=1 rz_init_cyc=2 stim_mode=0 v_amp=0.44 fin=%.10e' % (
            fs, vdd, 0.5 * vdd, fin),
        '',
        '// Transistor-level Sub-1V Banba Reference + Innovation M4 Unity Buffers (VCM=0.90V, REFH=1.15V, REFL=0.65V)',
        'X_REF (REF_EN VCM REFH REFL VDD2! GND1!) BANBA_SUB1V_REF_180',
        'C_RH (REFH 0) capacitor c=100p',
        'C_RL (REFL 0) capacitor c=100p',
        'C_CM (VCM  0) capacitor c=100p',
        'V_VH7 (VH7 0) vsource dc=%.3f' % (0.5 * vdd),
        'V_VH5 (VH5 0) vsource dc=%.3f' % (0.5 * vdd),
        '',
        '// Transistor-level Front-End INPUT_SH + Stage-1 4-bit MDAC',
        'X_ISH (ADJ5 ADJ6 ADJ7 ADJ8 ADJ9 ADJ10 ADJ11 ADJ_EN AIN CLK EN IREF IREF1 VCM VH7 SH_VON SH_VOP _AIN _CLK) INPUT_SH',
        'X_S1  (ADJ10 ADJ11 ADJ12 ADJ13 ADJ14 ADJ15 ADJ16 ADJ17 CLK CLK1 CLK2 EN EN1 '
        'IB1 IB2 IB3 IB4 IB5 SH_VON SH_VOP IREF3 IREF2 '
        'Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 Q11 Q12 Q13 Q14 Q15 '
        'REFH REFL RZ VCM VH7 VH5 S1_VON S1_VOP _CLK1 _CLK2 D10_A D11_A D12 D13) PIPELINED_ADC_STAGE1',
        '',
        '// Innovation M6: Drop-in 11-bit SAR Verilog-A backend strobed at END of STAGE1 amplify (CLK1 falling edge)',
        'X_SAR11 (CLK1 S1_VOP S1_VON D13 D12 D11_A D10_A 0) va_sar11_backend_v2 '
        'out_file="%s" vfs_diff=1.0 c_load_se=1.2p sigma_v=sar_sigma v_th=%.3f '
        's1_mid=8 s1_gain=4.0 s1_pol=-1.0 skip_first=8' % (csv_out, 0.5 * vdd),
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=%.6e errpreset=moderate' % stop_t,
        'save V_VDD2:p V_GND1:p AIN _AIN SH_VOP SH_VON S1_VOP S1_VON REFH REFL VCM CLK CLK1 RZ',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_h2_top_hybrid14_v2.scs')
    _write_scs(path, lines)
    return path


def build_h3_sar11_core_tran(out_dir, model_dir, incs, vdd, fs):
    """Step-03 H3: Standalone transistor-level 11-bit SAR Core (5V B=S switch + split MIM CDAC + DT comp)."""
    incs_use = incs if incs else _default_pdk_includes()
    t_per = 1.0 / fs
    lines = [
        '// Step 03 H3: Transistor-Level 11-bit SAR Core Analog Bench (1830an18ba)',
        'simulator lang=spectre',
        'global 0 GND1! VDD2!',
        '',
    ] + incs_use + [
        'include "%s"' % _p(model_dir, 'ckt_sar11_core_180.scs'),
        '',
        'V_VDD2 (VDD2! 0) vsource dc=%.3f' % vdd,
        'V_GND1 (GND1! 0) vsource dc=0',
        'V_REFH (REFH  0) vsource dc=%.3f' % (0.5 * vdd + 0.25),
        'V_REFL (REFL  0) vsource dc=%.3f' % (0.5 * vdd - 0.25),
        'V_VCM  (VCM   0) vsource dc=%.3f' % (0.5 * vdd),
        '',
        '// Differential input step (+0.40V -> +0.5 mV overdrive recovery test!)',
        'V_INP  (VIN_P 0) vsource type=pwl wave=[0 1.10 85n 1.10 86n 0.90025 250n 0.90025]',
        'V_INN  (VIN_N 0) vsource type=pwl wave=[0 0.70 85n 0.70 86n 0.89975 250n 0.89975]',
        '// Bootstrapped sampling gate (2.5V high during sample, 0V during SAR compare)',
        'V_SAMP (CLK_SAMP 0) vsource type=pulse val0=0 val1=2.5 delay=5n rise=500p fall=500p width=35n period=%.6e' % t_per,
        '// High-speed comparator strobe (200 MHz burst inside SAR conversion window)',
        'V_COMP (CLK_COMP 0) vsource type=pulse val0=0 val1=%.3f delay=44n rise=150p fall=150p width=2.5n period=6n' % vdd,
        '',
        '// Fix CDAC bottom plates to midscale (BP9..BP0=0, BP_RED=0; BN9..BN0=VDD, BN_RED=VDD)',
    ] + ['V_BP%d (BP%d 0) vsource dc=0' % (i, i) for i in range(10)] + [
        'V_BPR  (BP_RED 0) vsource dc=0',
    ] + [
        'V_BN%d (BN%d 0) vsource dc=%.3f' % (i, i, vdd) for i in range(10)
    ] + [
        'V_BNR  (BN_RED 0) vsource dc=%.3f' % vdd,
        '',
        'X_SAR (CLK_SAMP CLK_COMP VIN_P VIN_N REFH REFL OUT_P OUT_N '
        'BP9 BP8 BP7 BP6 BP5 BP4 BP3 BP2 BP1 BP0 BP_RED '
        'BN9 BN8 BN7 BN6 BN5 BN4 BN3 BN2 BN1 BN0 BN_RED '
        'VDD2! GND1!) SAR11_CORE_ANALOG_180',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'tran1 tran stop=2.2e-7 errpreset=conservative',
        'save V_VDD2:p V_GND1:p VIN_P VIN_N X_SAR.TOP_P X_SAR.TOP_N OUT_P OUT_N CLK_SAMP CLK_COMP',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_h3_sar11_core_tran.scs')
    _write_scs(path, lines)
    return path


def build_k2_k3_2217_amp4(out_dir, deck2217_path, vdd_fe=3.3):
    """Stage K2/K3 mypipe2217_b1 AMP4 preamp DC/AC verification (R219/R771=160R vs 110R)."""
    glb, incs, subs = extract_includes_and_subckts(deck2217_path)
    # Extract ONLY AMP4 subckt + res_pp1_hsr_1k_pcell_0 for fast focused Stage K3 verification
    keep = []
    cur = None
    for ln in subs:
        s = ln.strip()
        if s.startswith('subckt '):
            toks = s.split()
            nm = toks[1] if len(toks) > 1 else ''
            if nm in ('AMP4', 'res_pp1_hsr_1k_pcell_0'):
                cur = nm
        if cur is not None:
            keep.append(ln)
            if s.startswith('ends '):
                cur = None

    lines = [
        '// Stage K2/K3 mypipe2217_b1: AMP4 Front-End Preamp DC + AC Gain/BW Bench (R219/R771=160R)',
        'simulator lang=spectre',
        glb or 'global 0 G! P! VDD!',
        '',
    ] + (incs if incs else _default_pdk_includes()) + [''] + keep + [
        '',
        'parameters vdd_fe=%.3f vcm_fe=%.3f' % (vdd_fe, 0.5 * vdd_fe),
        'V_VDD (VDD! 0) vsource dc=vdd_fe',
        'V_P   (P!   0) vsource dc=1.8',
        'V_G   (G!   0) vsource dc=0',
        '',
        'V_ENb   (_EN   0) vsource dc=0',
        'V_VBNI1 (VBNI1 0) vsource dc=1.20',
        'V_VBNI2 (VBNI2 0) vsource dc=2.20',
        'I_IBNI  (VDD! IBNI) isource dc=100u',
        'V_INP   (VI_P  0) vsource dc=vcm_fe mag=0.5',
        'V_INN   (VI_N  0) vsource dc=vcm_fe mag=-0.5',
        '',
        'X_AMP4 (IBNI VBNI1 VBNI2 VI_N VI_P VO_N VO_P _EN) AMP4',
        'C_LP (VO_P 0) capacitor c=1.0p',
        'C_LN (VO_N 0) capacitor c=1.0p',
        '',
        'simulatorOptions options reltol=1e-3 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12',
        'dc_op dc homotopy=all',
        'ac_dm ac start=1k stop=5G dec=20',
        'save V_VDD:p V_G:p VO_P VO_N VI_P VI_N IBNI',
        'saveOptions options save=selected',
    ]
    path = os.path.join(out_dir, 'tb_k2_k3_2217_amp4.scs')
    _write_scs(path, lines)
    return path


def main():
    ap = argparse.ArgumentParser(description='Step-03 Spectre bench generator (2255 closure + 2217 K2/K3)')
    ap.add_argument('--deck2255', required=True, help='Path to mypipe2255_v1 Spectre deck')
    ap.add_argument('--deck2217', default=None, help='Optional path to mypipe2217_b1 Spectre deck')
    ap.add_argument('--model-dir', required=True, help='Directory containing Step-03 .va and ckt_*.scs files')
    ap.add_argument('--out-dir', required=True, help='Output directory for generated tb_*.scs benches')
    ap.add_argument('--bench', default='all', choices=('all',) + ALL_BENCHES)
    ap.add_argument('--vdd', type=float, default=1.8)
    ap.add_argument('--fs', type=float, default=10.88e6)
    ap.add_argument('--iref-sha-uA', type=float, default=10.0)
    ap.add_argument('--iref-st1-uA', type=float, default=10.0)
    ap.add_argument('--skip-deck-patch', action='store_true',
                    help='Skip deck-level SHA/AMP4/BANDGAP patching (use when OA already patched)')
    args = ap.parse_args()

    glb25, inc25, sub25 = extract_includes_and_subckts(args.deck2255)
    sub_patched, st_plain = patch_2255_subckts_idempotent(
        sub25,
        insert_aux_iprobes=False,
        apply_sha_scale=not args.skip_deck_patch,
        apply_amp4_comp=not args.skip_deck_patch,
        apply_bg_fix=not args.skip_deck_patch,
    )
    sub_aux, st_aux = patch_2255_subckts_idempotent(
        sub25,
        insert_aux_iprobes=True,
        apply_sha_scale=not args.skip_deck_patch,
        apply_amp4_comp=not args.skip_deck_patch,
        apply_bg_fix=not args.skip_deck_patch,
    )

    targets = ALL_BENCHES if args.bench == 'all' else (args.bench,)
    generated = []
    for b in targets:
        if b == 'm1_ref_banba':
            generated.append(build_m1_ref_banba(args.out_dir, args.model_dir, inc25, args.vdd, args.fs))
        elif b == 'm1_ref_orig_patched':
            generated.append(build_m1_ref_orig_patched(args.out_dir, args.model_dir, glb25, inc25, sub_patched, args.vdd, args.fs))
        elif b == 'm3a_sha_ol_noise':
            generated.append(build_m3a_sha_ol_noise(args.out_dir, args.model_dir, glb25, inc25, sub_aux, args.vdd, args.iref_sha_uA))
        elif b == 'm3b_sha_cmfb_real':
            generated.append(build_m3b_sha_cmfb_real(args.out_dir, args.model_dir, glb25, inc25, sub_patched, args.vdd, args.fs, args.iref_sha_uA))
        elif b == 'm4_ish_hrg_piezo':
            generated.append(build_m4_ish_hrg_piezo(args.out_dir, args.model_dir, glb25, inc25, sub_patched, args.vdd, args.fs, args.iref_sha_uA))
        elif b == 'm5_stage1_65pt_v2':
            generated.append(build_m5_stage1_65pt_v2(args.out_dir, args.model_dir, glb25, inc25, sub_patched, args.vdd, args.fs, args.iref_st1_uA))
        elif b == 'h2_top_hybrid14_v2':
            generated.append(build_h2_top_hybrid14_v2(args.out_dir, args.model_dir, glb25, inc25, sub_patched, args.vdd, args.fs, args.iref_sha_uA, args.iref_st1_uA))
        elif b == 'h3_sar11_core_tran':
            generated.append(build_h3_sar11_core_tran(args.out_dir, args.model_dir, inc25, args.vdd, args.fs))
        elif b == 'k2_k3_2217_amp4':
            if args.deck2217:
                generated.append(build_k2_k3_2217_amp4(args.out_dir, args.deck2217))
            else:
                print('INFO: skipping k2_k3_2217_amp4 (--deck2217 not provided)')

    print('tb_bench_step03: generated %d benches -> %s' % (len(generated), args.out_dir))
    print('  patch stats (plain): %s' % st_plain)
    print('  patch stats (aux):   %s' % st_aux)
    for g in generated:
        print('  + %s' % g)
    return 0


if __name__ == '__main__':
    sys.exit(main())
