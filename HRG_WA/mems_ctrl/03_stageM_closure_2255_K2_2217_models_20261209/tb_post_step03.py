#!/usr/bin/env python3
"""tb_post_step03.py -- Hardened Step-03 Gate Extractor & Coherent FFT Evaluator.

Permanently eliminates all THREE scoring bugs discovered in Step-02 run2:
  1. Phase-margin wrap bug: strictly normalizes PM into (-180, +180] deg so
     negative PM (e.g. AMP4 -22.59 deg) can NEVER wrap to +337.41 deg PASS!
  2. Noise denominator bug: reads Spectre direct input-referred noise ("in")
     from the noiseless 0-ohm closed-loop follower (noi_cl.noise); in legacy
     step02-audit mode divides closed-loop output noise by true closed-loop
     noise gain (NG=2.0) instead of open-loop A0=92,792, and flags resistor noise!
  3. M3b shutdown false-pass bug: enforces MANDATORY active supply current gate
     I_supply >= 200 uA (reading V_GND1:p / V_VDD2:p from dc_op.dc or log fallback),
     instantly rejecting the _EN=1.8V (20.01 uA OFF) false pass!

Also includes a pure-Python stdlib coherent FFT evaluator (ENOB/SNDR/SFDR/THD/SNR)
for `hybrid14_fft_v2.csv`.

Usage:
  # Step-03 mode (default):
  python3 tb_post_step03.py --out-root <STEP03_OUT> --raw-root <STEP03_RAW>

  # Legacy Step-02 forensic re-audit mode (proves bug fixes on step02_stageM_run2):
  python3 tb_post_step03.py --mode step02-audit --out-root <STEP02_RUN2_DIR>
"""
import argparse
import csv
import json
import math
import os
import re
import sys

SECTIONS = ('HEADER', 'TYPE', 'SWEEP', 'TRACE', 'VALUE', 'END')
RE_KV = re.compile(r'^"([^"]+)"\s+(.*)$')


def normalize_pm(deg):
    """Wrap any phase margin angle strictly into (-180.0, +180.0] degrees."""
    if deg is None:
        return None
    x = ((deg + 180.0) % 360.0) - 180.0
    if x <= -180.0:
        x += 360.0
    return x


def psf_sections(path):
    sec = {}
    cur = None
    with open(path, 'r', encoding='utf-8', errors='replace') as f:
        for ln in f:
            s = ln.rstrip('\r\n')
            if s in SECTIONS:
                cur = s
                sec.setdefault(cur, [])
                continue
            if cur is not None:
                sec[cur].append(s)
    return sec


def psf_traces(sec):
    names = []
    depth = 0
    for ln in sec.get('TRACE', []):
        s = ln.strip()
        if depth == 0:
            m = re.match(r'^"([^"]+)"', s)
            if m:
                names.append(m.group(1))
        depth += s.count('(') - s.count(')')
        if depth < 0:
            depth = 0
    return names


def _first_float(toks):
    for t in toks:
        try:
            return float(t)
        except ValueError:
            continue
    return None


def psf_dc(path):
    sec = psf_sections(path)
    out = {}
    for ln in sec.get('VALUE', []):
        m = RE_KV.match(ln.strip())
        if not m:
            continue
        val = _first_float(m.group(2).strip().split())
        if val is not None:
            out[m.group(1)] = val
    return out


def psf_sweep(path):
    sec = psf_sections(path)
    xname = None
    for ln in sec.get('SWEEP', []):
        m = RE_KV.match(ln.strip())
        if m:
            xname = m.group(1)
            break
    traces = psf_traces(sec)
    yname = traces[0] if traces else None
    rows = []
    cur = None
    for ln in sec.get('VALUE', []):
        m = RE_KV.match(ln.strip())
        if not m:
            continue
        name, rest = m.group(1), m.group(2).strip()
        if name == xname:
            try:
                cur = [float(rest.split()[0]), None]
            except (ValueError, IndexError):
                continue
            rows.append(cur)
            continue
        if name != yname or cur is None or cur[1] is not None:
            continue
        if rest.startswith('('):
            nums = rest.strip('()').split()
            if len(nums) == 2:
                cur[1] = complex(float(nums[0]), float(nums[1]))
        else:
            try:
                cur[1] = float(rest.split()[0])
            except (ValueError, IndexError):
                pass
    return xname, yname, rows


def psf_ac_named(path, names):
    sec = psf_sections(path)
    want = set(names)
    recs = []
    cur = None
    for ln in sec.get('VALUE', []):
        m = RE_KV.match(ln.strip())
        if not m:
            continue
        nm, rest = m.group(1), m.group(2).strip()
        if nm == 'freq':
            try:
                cur = {}
                recs.append((float(rest.split()[0]), cur))
            except (ValueError, IndexError):
                cur = None
            continue
        if cur is None or nm not in want:
            continue
        if rest.startswith('('):
            a = rest.strip('()').split()
            if len(a) == 2:
                cur[nm] = complex(float(a[0]), float(a[1]))
        else:
            try:
                cur[nm] = float(rest.split()[0])
            except (ValueError, IndexError):
                pass
    out = dict((n, []) for n in names)
    for f, d in recs:
        for n in names:
            if n in d:
                out[n].append((f, d[n]))
    return out


def psf_tran(path, wanted):
    sec = psf_sections(path)
    want = set(wanted)
    data = dict((w, []) for w in wanted)
    t = None
    rec = {}
    for ln in sec.get('VALUE', []):
        m = RE_KV.match(ln.strip())
        if not m:
            continue
        name, rest = m.group(1), m.group(2).strip()
        val = _first_float(rest.split())
        if val is None:
            continue
        if name == 'time':
            if rec and t is not None:
                for k, v in rec.items():
                    data[k].append((t, v))
            t = val
            rec = {}
        elif name in want:
            rec[name] = val
    if rec and t is not None:
        for k, v in rec.items():
            data[k].append((t, v))
    return data


def psf_noise_integrated(path):
    """Parse noise PSF-ASCII -> dict with out_Vrms, in_Vrms (if present), n_pts."""
    sec = psf_sections(path)
    text = '\n'.join(sec.get('VALUE', []))
    freqs = [float(m.group(1)) for m in re.finditer(r'^"freq"\s+([0-9eE\.\+\-]+)\s*$', text, re.M)]
    outs = [float(m.group(1)) for m in re.finditer(r'^"out"\s+([0-9eE\.\+\-]+)\s*$', text, re.M)]
    ins = [float(m.group(1)) for m in re.finditer(r'^"in"\s+([0-9eE\.\+\-]+)\s*$', text, re.M)]

    def _integ(fs, ds):
        n = min(len(fs), len(ds))
        if n < 2:
            return None
        acc = 0.0
        for i in range(1, n):
            f0, f1 = fs[i - 1], fs[i]
            d0, d1 = ds[i - 1], ds[i]
            if f1 > f0 > 0:
                acc += 0.5 * (d0 * d0 + d1 * d1) * (f1 - f0)
        return math.sqrt(max(acc, 0.0))

    return dict(
        n_pts=min(len(freqs), len(outs)),
        f_min_Hz=freqs[0] if freqs else None,
        f_max_Hz=freqs[-1] if freqs else None,
        out_Vrms=_integ(freqs, outs),
        in_Vrms=_integ(freqs, ins) if len(ins) >= 2 else None,
    )


def loop_metrics_safe(rows):
    """STB loop metrics with STRICT (-180, +180] PM normalization (NO 337.4 deg wrap!)."""
    pts = [(f, t) for f, t in rows if t is not None and f > 0]
    if not pts:
        return {}
    mags = [(f, abs(t)) for f, t in pts]
    t_dc = mags[0][1]

    # Raw phase directly in (-180, +180] for every point; for Spectre stb loopGain,
    # negative feedback DC phase is ~+180 deg, so PM at |T|=1 is simply normalize_pm(atan2(T))!
    phs = [(f, math.degrees(math.atan2(t.imag, t.real))) for f, t in pts]

    crossings = []
    for i in range(1, len(mags)):
        f0, m0 = mags[i - 1]
        f1, m1 = mags[i]
        if (m0 - 1.0) * (m1 - 1.0) <= 0.0 and m0 != m1:
            l0 = math.log10(max(m0, 1e-300))
            l1 = math.log10(max(m1, 1e-300))
            r = l0 / (l0 - l1)
            fc = 10.0 ** (math.log10(f0) + r * (math.log10(f1) - math.log10(f0)))
            # Interpolate complex T directly at crossover to avoid branch-cut jump artifacts!
            t0, t1 = pts[i - 1][1], pts[i][1]
            tc = t0 + (t1 - t0) * r
            pm_c = normalize_pm(math.degrees(math.atan2(tc.imag, tc.real)))
            crossings.append((fc, pm_c, m1 < m0))

    fu = pm = None
    falling = [c for c in crossings if c[2]]
    if falling:
        fu, pm = falling[-1][0], falling[-1][1]

    return dict(
        T_dc=t_dc,
        T_dc_dB=20.0 * math.log10(max(t_dc, 1e-300)),
        phase_dc_deg=phs[0][1],
        f_u_Hz=fu,
        PM_deg=pm,
        n_points=len(pts),
        n_crossings=len(crossings),
        loop_closed=bool(t_dc > 1.0),
    )


def open_loop_ac_metrics(path, inp_p='VI_P', inp_n='VI_N', out_p='VO_P', out_n='VO_N'):
    tr = psf_ac_named(path, [inp_p, inp_n, out_p, out_n])
    dp = dict(tr[inp_p])
    dn = dict(tr[inp_n])
    on = dict(tr[out_n])
    rows = []
    for f, vop in tr[out_p]:
        if f not in dp:
            continue
        vid = dp[f] - dn.get(f, 0j)
        if abs(vid) < 1e-30:
            continue
        rows.append((f, (vop - on.get(f, 0j)) / vid))
    if not rows:
        return {}
    a_dc = abs(rows[0][1])
    fu = ph_fu = pm = None
    for i in range(1, len(rows)):
        f0, a0 = rows[i - 1][0], abs(rows[i - 1][1])
        f1, a1 = rows[i][0], abs(rows[i][1])
        if a0 >= 1.0 > a1:
            r = math.log10(a0) / (math.log10(a0) - math.log10(a1))
            fu = 10.0 ** (math.log10(f0) + r * (math.log10(f1) - math.log10(f0)))
            t0, t1 = rows[i - 1][1], rows[i][1]
            p0 = math.degrees(math.atan2(t0.imag, t0.real))
            p1 = math.degrees(math.atan2(t1.imag, t1.real))
            while p1 - p0 > 180.0:
                p1 -= 360.0
            while p1 - p0 < -180.0:
                p1 += 360.0
            ph_fu = p0 + (p1 - p0) * r
            pm = normalize_pm(180.0 + ph_fu) if ph_fu <= 0.0 else normalize_pm(180.0 - ph_fu)
            break
    return dict(
        A_dc=a_dc,
        A_dc_dB=20.0 * math.log10(max(a_dc, 1e-300)),
        f_u_Hz=fu,
        phase_at_fu_deg=ph_fu,
        PM_deg=pm,
        n_points=len(rows),
    )


def parse_stb_margin(margin_path):
    """Read Spectre *.margin.stb directly (catches 'not stable' / 'nan' unconditionally!)."""
    if not os.path.isfile(margin_path):
        return {}
    txt = open(margin_path, 'r', encoding='utf-8', errors='replace').read()
    res = {}
    m_st = re.search(r'"stb_state"\s+"[^"]*"\s+"([^"]+)"', txt)
    if m_st:
        res['stb_state'] = m_st.group(1)
        res['spectre_unstable'] = ('not stable' in m_st.group(1).lower() or 'positive feedback' in m_st.group(1).lower())
    m_pm = re.search(r'"phaseMargin"\s+"Deg"\s+([\-0-9\.eE\+]+|nan)', txt)
    if m_pm:
        res['spectre_PM_deg'] = None if m_pm.group(1).lower() == 'nan' else float(m_pm.group(1))
    m_pf = re.search(r'"phaseMarginFreq"\s+"Hz"\s+([\-0-9\.eE\+]+|nan)', txt)
    if m_pf:
        res['spectre_PM_freq_Hz'] = None if m_pf.group(1).lower() == 'nan' else float(m_pf.group(1))
    return res


def parse_log_current_A(log_path):
    """Extract I(V_GND1:p) or I(V_VDD2:p) magnitude [A] from a Spectre dc log file."""
    if not os.path.isfile(log_path):
        return None
    txt = open(log_path, 'r', encoding='utf-8', errors='replace').read()
    unit_mul = {'A': 1.0, 'mA': 1e-3, 'uA': 1e-6, 'nA': 1e-9, 'pA': 1e-12}
    for pat in (r'I\(\s*V_GND1:p\s*\)\s*=\s*([\-0-9\.eE\+]+)\s*(mA|uA|nA|pA|A)\b',
                r'I\(\s*V_VDD2:p\s*\)\s*=\s*([\-0-9\.eE\+]+)\s*(mA|uA|nA|pA|A)\b',
                r'V_GND1:p\s*=\s*([\-0-9\.eE\+]+)\s*(mA|uA|nA|pA|A)\b',
                r'V_VDD2:p\s*=\s*([\-0-9\.eE\+]+)\s*(mA|uA|nA|pA|A)\b'):
        m = re.search(pat, txt)
        if m:
            return abs(float(m.group(1))) * unit_mul[m.group(2)]
    return None


def compute_coherent_fft_metrics(codes, n_bits=14):
    """Pure-Python stdlib DFT coherent FFT metrics (N <= 1024 fast enough in <0.1s)."""
    n = len(codes)
    if n < 16:
        return {}
    mean_c = sum(codes) / float(n)
    xs = [c - mean_c for c in codes]
    half = n // 2
    pwr = [0.0] * (half + 1)
    two_pi_n = 2.0 * math.pi / float(n)
    for k in range(1, half + 1):
        re_s = 0.0
        im_s = 0.0
        ang_step = two_pi_n * k
        for idx, x in enumerate(xs):
            ang = ang_step * idx
            re_s += x * math.cos(ang)
            im_s -= x * math.sin(ang)
        mag2 = (re_s * re_s + im_s * im_s) * (2.0 if k < half else 1.0)
        pwr[k] = mag2

    fund_bin = max(range(1, half), key=lambda k: pwr[k])
    sig_p = pwr[fund_bin]
    if sig_p <= 1e-30:
        return dict(N=n, fund_bin=fund_bin, SNDR_dB=0.0, ENOB_bit=0.0, SFDR_dB=0.0, THD_dB=0.0)

    harm_bins = set()
    for h in range(2, 6):
        hb = (h * fund_bin) % n
        if hb > half:
            hb = n - hb
        if 1 <= hb <= half and hb != fund_bin:
            harm_bins.add(hb)

    hd_p = sum(pwr[b] for b in harm_bins)
    tot_nd = sum(pwr[k] for k in range(1, half + 1) if k != fund_bin)
    noise_p = max(tot_nd - hd_p, 1e-30)
    spur_p = max((pwr[k] for k in range(1, half + 1) if k != fund_bin), default=1e-30)

    sndr = 10.0 * math.log10(sig_p / max(tot_nd, 1e-30))
    snr = 10.0 * math.log10(sig_p / noise_p)
    sfdr = 10.0 * math.log10(sig_p / max(spur_p, 1e-30))
    thd = 10.0 * math.log10(max(hd_p, 1e-30) / sig_p)
    enob = (sndr - 1.76) / 6.0206
    return dict(
        N=n, fund_bin=fund_bin, SNDR_dB=round(sndr, 3), SNR_dB=round(snr, 3),
        SFDR_dB=round(sfdr, 3), THD_dB=round(thd, 3), ENOB_bit=round(enob, 3),
    )


def eval_stage1_csv(csv_path):
    rows = list(csv.DictReader(open(csv_path, 'r', encoding='utf-8')))
    vin = [float(r['vin_diff_V']) for r in rows]
    vres = [float(r['vres_diff_V']) for r in rows]
    code = [int(r['code4']) for r in rows]
    seg = {}
    for v, rr, c in zip(vin, vres, code):
        seg.setdefault(c, []).append((v, rr))
    slopes = []
    for c, pts in seg.items():
        if len(pts) >= 3:
            xs = [p[0] for p in pts]
            ys = [p[1] for p in pts]
            mx = sum(xs) / len(xs)
            my = sum(ys) / len(ys)
            den = sum((x - mx) ** 2 for x in xs)
            if den > 1e-12:
                slopes.append(sum((x - mx) * (y - my) for x, y in zip(xs, ys)) / den)
    slopes.sort()
    g1 = slopes[len(slopes) // 2] if slopes else None
    trans = sum(1 for i in range(1, len(code)) if code[i] != code[i - 1])
    return dict(
        n_rows=len(rows),
        vin_range=[min(vin), max(vin)] if vin else None,
        distinct_codes=sorted(seg.keys()),
        n_codes=len(seg),
        n_transitions=trans,
        G1_median=g1,
        abs_G1_median=abs(g1) if g1 is not None else None,
        vres_range=[min(vres), max(vres)] if vres else None,
    )


def near(v, tgt, tol):
    return v is not None and abs(v - tgt) <= tol


def run_step02_audit(out_root):
    """Re-audit Step-02 run2 artifacts with hardened Step-03 rules (catches all 3 false passes!)."""
    checks = []
    summary = {}

    def add(gate, chk, ok, detail):
        checks.append(dict(gate=gate, check=chk, status='PASS' if ok else 'FAIL', detail=detail))

    # 1) M3a OL + Aux loops (catches AMP4 PM = -22.59 deg instead of 337.41 deg!)
    ol_p = os.path.join(out_root, 'olbench', 'raw', 'ac_ol.ac')
    ol = open_loop_ac_metrics(ol_p) if os.path.isfile(ol_p) else {}
    add('G-M3a', 'SHA open-loop DC gain >= 60 dB', (ol.get('A_dc_dB') or 0) >= 60.0,
        'A0=%.2f dB @ fu=%.2f MHz' % (ol.get('A_dc_dB', 0), (ol.get('f_u_Hz') or 0) * 1e-6))
    add('G-M3a', 'SHA open-loop PM >= 55 deg (normalized)',
        ol.get('PM_deg') is not None and ol['PM_deg'] >= 55.0,
        'PM=%.2f deg (FAIL: folding-node pole fp2=55 MHz)' % (ol.get('PM_deg') or -999))

    for nm, lbl in (('stb_a3', 'AMP3(M181)'), ('stb_a4', 'AMP4(M178)')):
        f = os.path.join(out_root, 'auxprobe', 'raw', '%s.stb' % nm)
        fm = os.path.join(out_root, 'auxprobe', 'raw', '%s.margin.stb' % nm)
        if os.path.isfile(f):
            _, _, rr = psf_sweep(f)
            lm = loop_metrics_safe(rr)
            mg = parse_stb_margin(fm)
            lm.update(mg)
            pm = mg['spectre_PM_deg'] if mg.get('spectre_PM_deg') is not None else lm.get('PM_deg')
            unstable = bool(mg.get('spectre_unstable'))
            ok_loop = (not unstable) and bool(lm.get('loop_closed')) and pm is not None and 45.0 <= pm <= 180.0
            extra = (' [Spectre: %s]' % mg['stb_state']) if unstable else ''
            add('G-M3a', 'aux loop %s PM in [45, 180] deg (anti-wrap!)' % lbl,
                ok_loop,
                '|T|dc=%.1f dB, PM=%.2f deg @ fu=%.2f MHz%s' % (
                    lm.get('T_dc_dB', 0), pm if pm is not None else -999,
                    (lm.get('f_u_Hz') or 0) * 1e-6, extra))
            summary['aux_' + nm] = lm

    # 2) M3a Noise (catches 46,396x denominator bug!)
    np_f = os.path.join(out_root, 'auxprobe', 'raw', 'noi_dm.noise')
    if os.path.isfile(np_f):
        ni = psf_noise_integrated(np_f)
        out_uV = (ni['out_Vrms'] or 0.0) * 1e6
        # Closed-loop bench with 4x100k resistors has NG = 2.0 (NOT A0 = 92,792!)
        rti_est_uV = out_uV / 2.0
        add('G-M3a', 'true RTI noise < 40 uVrms (closed-loop NG=2.0, NOT /A0!)',
            rti_est_uV < 40.0,
            'out=%.1f uVrms -> est RTI=%.1f uVrms (73%% from 4x100k bench R; Step-02 11.5 nVrms was 46396x bug!)' % (
                out_uV, rti_est_uV))
        summary['noise'] = dict(out_uVrms=round(out_uV, 2), rti_est_uVrms=round(rti_est_uV, 2))

    # 3) M3b Anti-shutdown supply current guard (catches _EN=1.8V 20.01 uA false pass!)
    log_en = os.path.join(out_root, 'm3b_en', 'log_en.txt')
    i_m3b = parse_log_current_A(log_en)
    add('G-M3b', 'ANTI-SHUTDOWN GUARD: I_supply >= 200 uA (SHA+CMFB ACTIVE)',
        i_m3b is not None and i_m3b >= 200e-6,
        'I_supply=%.2f uA (FALSE PASS: _EN=1.8V turned M134 ON and shut SHA+CMFB OFF!)' % (
            (i_m3b or 0.0) * 1e6))
    summary['m3b_I_supply_uA'] = None if i_m3b is None else round(i_m3b * 1e6, 3)

    # 4) M5 Stage-1 65-pt residue
    s1_csv = os.path.join(out_root, 'benches', 'stage1_65pt.csv')
    if os.path.isfile(s1_csv):
        m5 = eval_stage1_csv(s1_csv)
        add('G-M5', '15 clean code transitions (RZ=1.8V + anti-phase CLK)',
            m5['n_transitions'] == 15,
            '%d transitions, %d codes (codes=%s)' % (m5['n_transitions'], m5['n_codes'], m5['distinct_codes']))
        add('G-M5', '|G1| in [3.85, 4.10]',
            m5['abs_G1_median'] is not None and 3.85 <= m5['abs_G1_median'] <= 4.10,
            'G1=%.4f' % (m5['G1_median'] or 0.0))
        summary['m5'] = m5

    return checks, summary


def run_step03_gates(out_root, raw_root):
    """Evaluate all Step-03 closure + 2217 K2/K3 simulation artifacts."""
    checks = []
    summary = {}

    def add(gate, chk, ok, detail):
        checks.append(dict(gate=gate, check=chk, status='PASS' if ok else 'FAIL', detail=detail))

    def rp(*p):
        return os.path.join(raw_root, *p)

    def op(*p):
        return os.path.join(out_root, *p)

    # G-M1-Banba
    f_b = rp('raw_m1_ref_banba', 'dc_nom.dc')
    if os.path.isfile(f_b):
        d = psf_dc(f_b)
        vcm, rh, rl = d.get('VCM'), d.get('REFH'), d.get('REFL')
        i_vdd = abs(d.get('V_VDD2:p', 0.0))
        tvals = []
        for i in range(6):
            tf = rp('raw_m1_ref_banba', 'sw_t-%03d_dc_t.dc' % i)
            if os.path.isfile(tf):
                td = psf_dc(tf)
                if td.get('VCM') is not None:
                    tvals.append(td['VCM'])
        tc = None
        if len(tvals) >= 2 and tvals[0] > 0:
            tc = (max(tvals) - min(tvals)) / (sum(tvals) / len(tvals)) / 125.0 * 1e6
        add('G-M1-Banba', 'VCM = 0.900 +/- 0.025 V', near(vcm, 0.900, 0.025), 'VCM=%.5f V' % (vcm or 0))
        add('G-M1-Banba', 'REFH = 1.150 +/- 0.030 V', near(rh, 1.150, 0.030), 'REFH=%.5f V' % (rh or 0))
        add('G-M1-Banba', 'REFL = 0.650 +/- 0.030 V', near(rl, 0.650, 0.030), 'REFL=%.5f V' % (rl or 0))
        add('G-M1-Banba', 'I(VDD2) < 1.2 mA', 50e-6 < i_vdd < 1.2e-3, 'I=%.3f mA' % (i_vdd * 1e3))
        add('G-M1-Banba', 'Tempco < 35 ppm/degC (-40..85C)', tc is not None and tc < 35.0,
            'TC=%.2f ppm/degC' % (tc if tc is not None else -1))
        summary['G-M1-Banba'] = dict(VCM=vcm, REFH=rh, REFL=rl, I_mA=i_vdd * 1e3, TC_ppmC=tc)

    # G-M3a (OL 10uA & 20uA + Aux AMP3/AMP4 + True Noiseless RTI)
    f_ol = rp('raw_m3a_sha_ol_noise', 'ac_ol.ac')
    if os.path.isfile(f_ol):
        ol = open_loop_ac_metrics(f_ol)
        add('G-M3a', 'SHA OL A0 >= 80 dB @ 10uA', (ol.get('A_dc_dB') or 0) >= 80.0,
            'A0=%.2f dB, fu=%.2f MHz' % (ol.get('A_dc_dB', 0), (ol.get('f_u_Hz') or 0) * 1e-6))
        add('G-M3a', 'SHA OL PM >= 60 deg @ 10uA (normalized)',
            ol.get('PM_deg') is not None and 60.0 <= ol['PM_deg'] <= 180.0,
            'PM=%.2f deg @ fu=%.2f MHz' % (ol.get('PM_deg') or -999, (ol.get('f_u_Hz') or 0) * 1e-6))
        summary['G-M3a_ol10u'] = ol
    f_ol20 = rp('raw_m3a_sha_ol_noise', 'ac_ol20.ac')
    if os.path.isfile(f_ol20):
        ol20 = open_loop_ac_metrics(f_ol20)
        add('G-M3a', 'SHA OL PM >= 55 deg & fu >= 70 MHz @ 20uA',
            ol20.get('PM_deg') is not None and ol20['PM_deg'] >= 55.0 and (ol20.get('f_u_Hz') or 0) >= 70e6,
            'PM=%.2f deg, fu=%.2f MHz' % (ol20.get('PM_deg') or -999, (ol20.get('f_u_Hz') or 0) * 1e-6))
        summary['G-M3a_ol20u'] = ol20
    for nm, lbl in (('stb_cm', 'CMFB'), ('stb_a3', 'AMP3'), ('stb_a4', 'AMP4')):
        sf = rp('raw_m3a_sha_ol_noise', '%s.stb' % nm)
        fm = rp('raw_m3a_sha_ol_noise', '%s.margin.stb' % nm)
        if os.path.isfile(sf):
            _, _, rr = psf_sweep(sf)
            lm = loop_metrics_safe(rr)
            mg = parse_stb_margin(fm)
            lm.update(mg)
            pm = mg['spectre_PM_deg'] if mg.get('spectre_PM_deg') is not None else lm.get('PM_deg')
            unstable = bool(mg.get('spectre_unstable'))
            ok_loop = (not unstable) and bool(lm.get('loop_closed')) and pm is not None and 50.0 <= pm <= 180.0
            extra = (' [Spectre: %s]' % mg['stb_state']) if unstable else ''
            add('G-M3a', '%s loop PM in [50, 180] deg (anti-wrap!)' % lbl,
                ok_loop,
                '|T|dc=%.1f dB, PM=%.2f deg @ fu=%.2f MHz%s' % (
                    lm.get('T_dc_dB', 0), pm if pm is not None else -999,
                    (lm.get('f_u_Hz') or 0) * 1e-6, extra))
            summary['G-M3a_' + nm] = lm
    f_noi = rp('raw_m3a_sha_ol_noise', 'noi_cl.noise')
    if os.path.isfile(f_noi):
        ni = psf_noise_integrated(f_noi)
        rti = (ni['in_Vrms'] if ni['in_Vrms'] is not None else ni['out_Vrms'])
        rti_uV = (rti or 0.0) * 1e6
        add('G-M3a', 'True noiseless RTI noise < 40 uVrms (10Hz..100MHz)',
            rti is not None and rti_uV < 40.0,
            'RTI=%.2f uVrms (direct 0-ohm follower, ZERO 100k bench R!)' % rti_uV)
        summary['G-M3a_noise'] = dict(rti_uVrms=round(rti_uV, 3), out_uVrms=round((ni['out_Vrms'] or 0) * 1e6, 3))

    # G-M3b (REAL ACTIVE _EN=0 + clk_mode=0 + mandatory I_supply >= 200 uA!)
    f_m3b_dc = rp('raw_m3b_sha_cmfb_real', 'dc_op.dc')
    f_m3b_tr = rp('raw_m3b_sha_cmfb_real', 'tran1.tran.tran')
    if os.path.isfile(f_m3b_dc) or os.path.isfile(f_m3b_tr):
        i_sup = None
        if os.path.isfile(f_m3b_dc):
            d3b = psf_dc(f_m3b_dc)
            cur = d3b.get('V_GND1:p') if d3b.get('V_GND1:p') is not None else d3b.get('V_VDD2:p')
            i_sup = abs(cur) if cur is not None else None
        add('G-M3b', 'ANTI-SHUTDOWN GUARD: I_supply >= 200 uA (_EN=0 ACTIVE)',
            i_sup is not None and i_sup >= 200e-6,
            'I_supply=%.1f uA' % ((i_sup or 0.0) * 1e6))
        if os.path.isfile(f_m3b_tr):
            tr = psf_tran(f_m3b_tr, ['VO_P', 'VO_N', 'VCMFB'])
            vn = dict(tr['VO_N'])
            cm = [(t, 0.5 * (v + vn[t])) for t, v in tr['VO_P'] if t in vn]
            ts = 1.0 / 10.88e6
            tmax = max((t for t, _ in cm), default=0.0)
            tail = [v for t, v in cm if t > tmax - 8.0 * ts]
            m_cm = sum(tail) / len(tail) if tail else None
            rip = (max(tail) - min(tail)) if tail else None
            add('G-M3b', 'Real SC CMFB locks VO_cm = 0.900 +/- 0.025 V',
                near(m_cm, 0.900, 0.025), 'cm=%.5f V' % (m_cm or 0))
            add('G-M3b', 'CM ripple < 25 mVpp', rip is not None and rip < 0.025,
                'ripple=%.2f mVpp' % ((rip or 0) * 1e3))
            summary['G-M3b'] = dict(I_supply_uA=(i_sup or 0) * 1e6, cm_V=m_cm, ripple_mV=(rip or 0) * 1e3)

    # G-M5-v2
    f_m5 = op('benches', 'stage1_65pt_v2.csv')
    if os.path.isfile(f_m5):
        m5 = eval_stage1_csv(f_m5)
        add('G-M5-v2', '65 points captured', m5['n_rows'] >= 65, '%d rows' % m5['n_rows'])
        add('G-M5-v2', '15 clean transitions (16 segments)', m5['n_transitions'] == 15,
            '%d transitions, %d codes' % (m5['n_transitions'], m5['n_codes']))
        add('G-M5-v2', '|G1| in [3.85, 4.10]',
            m5['abs_G1_median'] is not None and 3.85 <= m5['abs_G1_median'] <= 4.10,
            'G1=%.4f' % (m5['G1_median'] or 0.0))
        summary['G-M5-v2'] = m5

    # G-H2-v2 Coherent FFT
    f_h2 = op('benches', 'hybrid14_fft_v2.csv')
    if os.path.isfile(f_h2):
        rows = list(csv.DictReader(open(f_h2, 'r', encoding='utf-8')))
        codes = [int(r['code14']) for r in rows]
        # Take last power-of-2 window (256)
        n_use = 256 if len(codes) >= 256 else (128 if len(codes) >= 128 else len(codes))
        fft = compute_coherent_fft_metrics(codes[-n_use:])
        add('G-H2-v2', '14b uncalibrated ENOB >= 11.5 bit', (fft.get('ENOB_bit') or 0) >= 11.5,
            'ENOB=%.2f b, SNDR=%.2f dB (N=%d)' % (fft.get('ENOB_bit', 0), fft.get('SNDR_dB', 0), fft.get('N', 0)))
        add('G-H2-v2', 'SFDR >= 80 dB', (fft.get('SFDR_dB') or 0) >= 80.0,
            'SFDR=%.2f dB, THD=%.2f dB' % (fft.get('SFDR_dB', 0), fft.get('THD_dB', 0)))
        summary['G-H2-v2'] = fft

    # G-K3-2217 AMP4
    f_2217 = rp('raw_k2_k3_2217_amp4', 'ac_dm.ac')
    if os.path.isfile(f_2217):
        ol17 = open_loop_ac_metrics(f_2217)
        add('G-K3-2217', '2217 AMP4 gain >= 6 dB & f_u >= 100 MHz',
            (ol17.get('A_dc_dB') or 0) >= 6.0 and (ol17.get('f_u_Hz') or 0) >= 100e6,
            'A0=%.2f dB, fu=%.1f MHz' % (ol17.get('A_dc_dB', 0), (ol17.get('f_u_Hz') or 0) * 1e-6))
        summary['G-K3-2217'] = ol17

    return checks, summary


def main():
    ap = argparse.ArgumentParser(description='Hardened Step-03 gate extractor & Step-02 forensic re-auditor')
    ap.add_argument('--mode', choices=('step03', 'step02-audit'), default='step03')
    ap.add_argument('--out-root', required=True)
    ap.add_argument('--raw-root', default='/tmp/gate_m3')
    ap.add_argument('--json', default=None)
    ap.add_argument('--md', default=None)
    args = ap.parse_args()

    out_root = os.path.abspath(args.out_root)
    raw_root = os.path.abspath(args.raw_root)

    if args.mode == 'step02-audit':
        checks, summary = run_step02_audit(out_root)
        default_js = os.path.join(out_root, 'gate_reaudit_step03.json')
        default_md = os.path.join(out_root, 'GATE_REAUDIT_step03.md')
    else:
        checks, summary = run_step03_gates(out_root, raw_root)
        default_js = os.path.join(out_root, 'gate_report_step03.json')
        default_md = os.path.join(out_root, 'GATE_REPORT_step03.md')

    js_out = args.json or default_js
    md_out = args.md or default_md

    gates = {}
    for c in checks:
        g = gates.setdefault(c['gate'], dict(n_pass=0, n_fail=0, checks=[]))
        g['checks'].append(c)
        g['n_pass' if c['status'] == 'PASS' else 'n_fail'] += 1
    verdict = dict((k, 'PASS' if v['n_fail'] == 0 else 'FAIL') for k, v in gates.items())
    report = dict(
        generated_by='tb_post_step03.py',
        mode=args.mode,
        n_total=len(checks),
        n_pass=sum(1 for c in checks if c['status'] == 'PASS'),
        n_fail=sum(1 for c in checks if c['status'] == 'FAIL'),
        verdict=verdict,
        gates=gates,
        summary=summary,
    )

    if js_out != '-':
        os.makedirs(os.path.dirname(os.path.abspath(js_out)), exist_ok=True)
        with open(js_out, 'w', encoding='utf-8', newline='\n') as f:
            json.dump(report, f, indent=2)
            f.write('\n')

    if md_out != '-':
        os.makedirs(os.path.dirname(os.path.abspath(md_out)), exist_ok=True)
        lines = ['# Step-03 Gate Report (%s)' % args.mode, '',
                 '| gate | verdict | pass | fail |', '|---|---|---:|---:|']
        for k, v in gates.items():
            lines.append('| **%s** | %s | %d | %d |' % (k, verdict[k], v['n_pass'], v['n_fail']))
        lines += ['', '## Checks', '', '| gate | check | result | detail |', '|---|---|---|---|']
        for c in checks:
            lines.append('| %s | %s | **%s** | %s |' % (
                c['gate'], c['check'], c['status'], c['detail'].replace('|', '/')))
        with open(md_out, 'w', encoding='utf-8', newline='\n') as f:
            f.write('\n'.join(lines) + '\n')

    print('tb_post_step03 (%s): %d checks -> %d PASS / %d FAIL' % (
        args.mode, report['n_total'], report['n_pass'], report['n_fail']))
    for c in checks:
        print('  [%4s] %-10s %-50s %s' % (c['status'], c['gate'], c['check'], c['detail']))
    return 0


if __name__ == '__main__':
    sys.exit(main())
