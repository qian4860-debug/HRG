#!/usr/bin/env python3
"""tb_netlist_audit.py (v2) -- Gate-0 / Gate G-Real machine audit for Spectre netlists.

Fixes all Round-2 audit blind spots (google_md/10):
  G0 header: checks `global` is NOT on Line 1 (Spectre title comment!) and appears
             strictly AFTER `simulator lang=spectre`.
  G1 power : MOS subckts missing supply rail with dangling anonymous sources.
  G2 float : PER-SUBCKT degree-1 floating auto-nets (`^net\\d+$`), counting subckt
             header ports + ALL instance calls (MOS/R/C/BJT/diode/subckt), so valid
             signal ports (ADJ11N, I363_ZN, U8_VO_P) are NEVER falsely flagged!
  G3 bulk  : MOS SUB not grounded, ISO==SUB latch-up, or boosted PMOS B clamped to VDD.
  G4 lmin  : *_5p0v devices with L < 0.50 um.
  G5 adas  : non-10um MOS still frozen at default ad=4.8p (4.8e-12) (float-parsed!).
  G6 mim   : MIM capacitance health (scientific-notation safe!): flags BOTH ~1 pF
             wipe [0.95, 1.20] pF (if majority/wiped) AND < 20 fF 4u*4u collapse!
  G7 dlib  : DLIB standard cells stuck at width=10u & length=180n.
  G8 arch  : W/L-swapped MOS (W<=0.45u & L>=5u, e.g. INPUT_SH/M119), unrescaled core
             degeneration resistors (SHA>100 ohm, AMPLIFIER1/R236>100 ohm, AMP4/R219>200 ohm),
             and (with --expect-1p8v-core) residual 5p0v in 1.8 V core cells.

Pure Python 3 stdlib (no numpy). Exit 0 = ALL PASS, 1 = FAIL.
"""
import argparse
import collections
import csv
import json
import os
import re
import sys

CA, CF, RSH = 981.35e-6, 116.96e-12, 1000.0
GROUNDS = {'G!', 'GND1!', 'GND!', '0', 'gnd', 'GND'}
SUPPLIES = {'VDD', 'P', 'VDD!', 'P!', 'VDD1!', 'VDD2!', 'AVDD_H!', 'AVDD_H'}

MOS_RE = re.compile(r'^\s*(\S+)\s+\(\s*([^)]*?)\s*\)\s+([np]ch_\S+)(.*)$')
CAP_RE = re.compile(r'^\s*(\S+)\s+\(\s*([^)]*?)\s*\)\s+(cap_mim_m3m4_1f)\s+(.*)$')
RES_RE = re.compile(r'^\s*(\S+)\s+\(\s*([^)]*?)\s*\)\s+(res_pp1_hsr_1k\S*)\s+(.*)$')
ANY_RE = re.compile(r'^\s*(\S+)\s+\(\s*([^)]*?)\s*\)\s+(\S+)')

BOOSTED_PMOS = {
    ('BOOTSTRAP', 'M157'),
    ('BOOTSTRAP', 'M463'),
    ('BOOTSTRAP1', 'M518'),
    ('BOOTSTRAP1', 'M566'),
}

CORE_1P8V_2255 = {
    'SHA', 'VCMFB1', 'FLEXIBLE_REFERENCE', 'REF_BUF', 'DIFF_AMP',
    'BANDGAP', 'BG_AMP', 'RANGE_SELECT',
}

CORE_RES_MAX = {
    ('SHA', 'R70'): 100.0, ('SHA', 'R68'): 100.0, ('SHA', 'R67'): 100.0,
    ('SHA', 'R71'): 100.0, ('SHA', 'R90'): 100.0, ('SHA', 'R137'): 100.0,
    ('AMPLIFIER1', 'R236'): 100.0, ('AMPLIFIER1', 'R226'): 100.0,
    ('AMPLIFIER1', 'R244'): 120.0, ('AMPLIFIER1', 'R245'): 120.0,
    ('AMPLIFIER1', 'R246'): 120.0, ('AMPLIFIER1', 'R247'): 120.0,
    ('AMP4', 'R219'): 200.0, ('AMP4', 'R771'): 200.0,
}

SI_MUL = {'meg': 1e6, 'u': 1e-6, 'n': 1e-9, 'p': 1e-12, 'f': 1e-15, 'm': 1e-3, 'k': 1e3, 'g': 1e9}


def si(s):
    s = (s or '').strip().strip('()"')
    if not s:
        return None
    for suf in ('meg', 'u', 'n', 'p', 'f', 'm', 'k', 'g'):
        if s.endswith(suf) and len(s) > len(suf):
            try:
                return float(s[:-len(suf)]) * SI_MUL[suf]
            except ValueError:
                return None
    try:
        return float(s)
    except ValueError:
        return None


def param(ln, name):
    m = re.search(r'(?:^|\s)' + re.escape(name) + r'=\(?([0-9.eE+\-]+(?:meg|[a-zA-Z])?)\)?', ln)
    return si(m.group(1)) if m else None


def mult(ln):
    m = re.search(r'\bm=\(([^)]*)\)\*\(([^)]*)\)\*\(([^)]*)\)', ln)
    if m:
        v = 1.0
        for g in m.groups():
            v *= (si(g) or 1.0)
        return v
    m = re.search(r'\bm=\(?([0-9.eE+\-]+)\)?', ln)
    return float(m.group(1)) if m else 1.0


def load_lines(path):
    raw = open(path, 'r', encoding='utf-8', errors='ignore').read()
    raw_lines = raw.splitlines()
    joined = raw.replace('\\\r\n', ' ').replace('\\\n', ' ').splitlines()
    return raw_lines, joined


def check_header(raw_lines):
    issues = []
    if not raw_lines:
        return ['empty_file'], '(none)'
    sim_idx = None
    glob_idx = None
    glob_line = '(none)'
    for idx, ln in enumerate(raw_lines, 1):
        s = ln.strip()
        if sim_idx is None and re.match(r'^simulator\s+lang\s*=\s*spectre\b', s):
            sim_idx = idx
        if glob_idx is None and re.match(r'^global\b', s):
            glob_idx = idx
            glob_line = s
    if glob_idx is None:
        issues.append('missing_global_statement')
    elif glob_idx == 1:
        issues.append('FATAL_global_on_line1_ignored_as_spectre_title_comment')
    elif sim_idx is not None and glob_idx < sim_idx:
        issues.append('global_before_simulator_lang_spectre')
    return issues, glob_line


def main():
    ap = argparse.ArgumentParser(description='tb_netlist_audit v2 (Gate G0-G8)')
    ap.add_argument('netlist')
    ap.add_argument('--tag', default=None)
    ap.add_argument('--out', default=None)
    ap.add_argument('--expect-1p8v-core', action='store_true',
                    help='Fail G8 if 1.8 V core cells (SHA, BANDGAP, REF_BUF...) still contain 5p0v')
    ap.add_argument('--check-core-res', action='store_true',
                    help='Fail G8 if core degeneration/load resistors exceed target')
    args = ap.parse_args()

    tag = args.tag or os.path.splitext(os.path.basename(args.netlist))[0]
    outdir = args.out or os.path.dirname(os.path.abspath(args.netlist))
    raw_lines, lines = load_lines(args.netlist)

    hdr_issues, glob_line = check_header(raw_lines)

    blocks = collections.OrderedDict()
    ports = {}
    cur = None
    for ln in lines:
        m = re.match(r'^\s*subckt\s+(\S+)\s*(.*)$', ln)
        if m:
            cur = m.group(1)
            blocks[cur] = []
            ports[cur] = m.group(2).split()
            continue
        if cur is not None and re.match(r'^\s*ends\b', ln):
            cur = None
            continue
        if cur is not None:
            blocks[cur].append(ln)

    rows = []
    g = collections.Counter()
    g['header_bad'] = len(hdr_issues)
    tot_mos = 0
    tot_caps = 0
    float_auto_sample = []
    wl_swapped = []
    core_res_bad = []
    core_5v_bad = []
    boosted_clamped = []
    cap_values_fF = []

    for cell, ls in blocks.items():
        # Per-subckt degree count across ports + ALL calls (MOS, R, C, BJT, subckt)
        sub_occ = collections.Counter()
        for pt in ports.get(cell, []):
            sub_occ[pt] += 1
        for x in ls:
            if x.lstrip().startswith('//'):
                continue
            am = ANY_RE.match(x)
            if am:
                for tok in am.group(2).split():
                    sub_occ[tok] += 1

        # True degree-1 floating auto-nets inside this subckt
        cell_float = [n for n, c in sub_occ.items() if c == 1 and re.match(r'^net\d+$', n)]
        g['float_auto_nets'] += len(cell_float)
        for fn in cell_float:
            if len(float_auto_sample) < 25:
                float_auto_sample.append('%s:%s' % (cell, fn))

        # Check core degeneration resistors
        for x in ls:
            rm = RES_RE.match(x)
            if rm:
                rinst = rm.group(1)
                if (cell, rinst) in CORE_RES_MAX:
                    sw = param(rm.group(4), 'segW')
                    sl = param(rm.group(4), 'segL')
                    mm = mult(rm.group(4))
                    if sw and sl and mm:
                        rtot = RSH * (sl / sw) / mm
                        if rtot > CORE_RES_MAX[(cell, rinst)]:
                            core_res_bad.append('%s/%s=%.1fohm' % (cell, rinst, rtot))
            cm = CAP_RE.match(x)
            if cm:
                tot_caps += 1
                L = param(cm.group(4), 'l')
                W = param(cm.group(4), 'w')
                mm = mult(cm.group(4))
                if L is not None and W is not None:
                    c_tot = (CA * W * L + 2.0 * CF * (W + L)) * mm
                    cap_values_fF.append((cell, cm.group(1), c_tot * 1e15, W * 1e6, L * 1e6, mm))
                    if 0.95e-12 <= c_tot <= 1.20e-12:
                        g['cap_1pf'] += 1
                    if c_tot < 20e-15:
                        g['cap_collapsed_lt20fF'] += 1

        mos = [MOS_RE.match(x) for x in ls]
        mos = [m for m in mos if m]
        if not mos:
            continue
        tot_mos += len(mos)

        has_pwr = bool(set(sub_occ.keys()) & SUPPLIES)
        anon_dangling_src = 0
        bad_sub = iso_sub = lmin = adas = dlib = 0
        for m in mos:
            inst, nd_str, model, rest = m.groups()
            nd = nd_str.split()
            is_n = model.startswith('nch')
            is50 = '_5p0v' in model

            if len(nd) >= 3 and re.match(r'^net\d+$', nd[2]) and sub_occ.get(nd[2], 0) == 1:
                anon_dangling_src += 1

            bulk = nd[3] if len(nd) >= 4 else None
            iso = nd[4] if (is_n and len(nd) >= 6) else None
            sub = nd[5] if (is_n and len(nd) >= 6) else (nd[4] if len(nd) >= 5 else None)
            if sub not in GROUNDS:
                bad_sub += 1
            if iso is not None and iso == sub:
                iso_sub += 1
            if (cell, inst) in BOOSTED_PMOS and bulk in SUPPLIES:
                boosted_clamped.append('%s/%s(B=%s)' % (cell, inst, bulk))

            L = param(rest, 'length')
            W = param(rest, 'width')
            AD = param(rest, 'ad')
            if is50 and L is not None and L < 0.50e-6 - 1e-12:
                lmin += 1
            if W is not None and L is not None:
                if W <= 0.45e-6 + 1e-12 and L >= 5.0e-6 - 1e-12:
                    wl_swapped.append('%s/%s(W=%.2fu,L=%.2fu)' % (cell, inst, W * 1e6, L * 1e6))
                if abs(W - 10e-6) < 1e-12 and abs(L - 0.18e-6) < 1e-12:
                    dlib += 1
            if W is not None and AD is not None:
                # Non-10um device stuck at 4.8e-12 (4.8p) default!
                if abs(W - 10e-6) > 0.2e-6 and abs(AD - 4.8e-12) < 1e-14:
                    adas += 1
            if args.expect_1p8v_core and is50 and cell in CORE_1P8V_2255:
                core_5v_bad.append('%s/%s' % (cell, inst))

        status = 'OK_NAMED' if has_pwr else ('BROKEN_ANON' if anon_dangling_src else 'OK_PARTIAL')
        rows.append(dict(
            cell=cell, mos=len(mos), status=status, anon_dangling_src=anon_dangling_src,
            float_auto=len(cell_float), bad_sub=bad_sub, iso_eq_sub=iso_sub,
            lmin_viol=lmin, adas_frozen=adas, dlib_like=dlib,
        ))
        g['broken_power'] += int(status == 'BROKEN_ANON')
        g['bad_sub'] += bad_sub
        g['iso_eq_sub'] += iso_sub
        g['lmin'] += lmin
        g['adas'] += adas
        g['dlib_cells'] += int(dlib == len(mos))

    g['boosted_pmos_clamped'] = len(boosted_clamped)
    g['wl_swapped'] = len(wl_swapped)
    g['core_res_bad'] = len(core_res_bad) if args.check_core_res else 0
    g['core_5v_bad'] = len(core_5v_bad) if args.expect_1p8v_core else 0

    # MIM wipe alert: flag if >= 50% of all caps are ~1 pF OR >= 20% collapsed < 20 fF
    cap_wipe_fail = int(tot_caps > 0 and (g['cap_1pf'] >= 0.5 * tot_caps))
    cap_collapse_fail = int(tot_caps > 0 and (g['cap_collapsed_lt20fF'] >= 0.2 * tot_caps))
    g['cap_health_fail'] = cap_wipe_fail + cap_collapse_fail

    os.makedirs(outdir, exist_ok=True)
    csv_path = os.path.join(outdir, 'gate0_%s_cells.csv' % tag)
    with open(csv_path, 'w', newline='', encoding='utf-8') as f:
        wr = csv.DictWriter(f, fieldnames=list(rows[0].keys()) if rows else ['cell'])
        wr.writeheader()
        wr.writerows(rows)

    json_path = os.path.join(outdir, 'gate0_%s.json' % tag)
    summary = dict(
        tag=tag,
        netlist=os.path.abspath(args.netlist),
        global_line=glob_line,
        header_issues=hdr_issues,
        subckts=len(blocks),
        mos_total=tot_mos,
        cap_total=tot_caps,
        gates=dict(g),
        float_auto_sample=float_auto_sample,
        boosted_pmos_clamped=boosted_clamped,
        wl_swapped=wl_swapped,
        core_res_bad=core_res_bad,
        core_5v_bad_count=len(core_5v_bad),
        cap_range_fF=(
            [round(min(x[2] for x in cap_values_fF), 2),
             round(max(x[2] for x in cap_values_fF), 2)]
            if cap_values_fF else []
        ),
        cells=rows,
    )
    with open(json_path, 'w', encoding='utf-8', newline='\n') as f:
        json.dump(summary, f, indent=1)

    print('=' * 72)
    print('Gate G0-G8 Audit (v2) | %s | %s' % (tag, args.netlist))
    print('  global : %s' % glob_line)
    if hdr_issues:
        print('  HEADER ISSUES: %s' % ', '.join(hdr_issues))
    print('  subckts=%d (MOS subckts=%d)  MOS=%d  MIM=%d  C_tot range=%s fF'
          % (len(blocks), len(rows), tot_mos, tot_caps, summary['cap_range_fF']))

    fails = 0
    checks = [
        ('G0  header/global order', g['header_bad']),
        ('G1  broken-power subckts', g['broken_power']),
        ('G2  per-subckt deg-1 netNNN', g['float_auto_nets']),
        ('G3  SUB not grounded', g['bad_sub']),
        ('G3b ISO shorted to SUB', g['iso_eq_sub']),
        ('G3c boosted PMOS B clamped', g['boosted_pmos_clamped']),
        ('G4  5p0v L < 0.50um', g['lmin']),
        ('G5  non-10u ad frozen 4.8p', g['adas']),
        ('G6  MIM wipe/collapse fail', g['cap_health_fail']),
        ('G7  DLIB stuck 10u/180n', g['dlib_cells']),
        ('G8a W/L swapped MOS', g['wl_swapped']),
        ('G8b core res > target', g['core_res_bad']),
        ('G8c 5p0v in 1.8V core', g['core_5v_bad']),
    ]
    for label, val in checks:
        ok = (val == 0)
        if not ok:
            fails += 1
        print('  [%s] %-28s %6d' % ('PASS' if ok else 'FAIL', label, val))
    print('  (info: cap_1pf=%d/%d, cap_<20fF=%d/%d, core_res_over=%d)'
          % (g['cap_1pf'], tot_caps, g['cap_collapsed_lt20fF'], tot_caps, len(core_res_bad)))
    if wl_swapped:
        print('  W/L SWAPPED : %s' % ', '.join(wl_swapped))
    if boosted_clamped:
        print('  BOOST CLAMP : %s' % ', '.join(boosted_clamped))
    if core_res_bad:
        print('  CORE RES BAD: %s' % ', '.join(core_res_bad[:12]))
    print('  VERDICT: %s' % ('ALL GATES PASS' if fails == 0 else '%d GATE(S) FAIL' % fails))
    return 0 if fails == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
