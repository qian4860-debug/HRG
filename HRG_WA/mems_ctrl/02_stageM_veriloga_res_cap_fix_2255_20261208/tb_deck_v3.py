#!/usr/bin/env python3
"""tb_deck_v3.py -- Netlist-level electrical repair (v3) + Spectre deck assembler.

Upgrades tb_deck.py (v2) with all Round-3 forensic audit fixes (google_md/13 F1-F5):
  1. Fixes SHA/R66 (missed in v2 where R68 was listed instead of R66) -> 50 ohm.
  2. Adds --fix-res-global implementing the verified 3-species LTC2255 resistor map:
       - Unswaps all 6 W/L-swapped 52.5u/1.3u res_pdiff resistors:
           FLEXIBLE_REFERENCE/{R28,R29,R30,R31} & DIFF_AMP/{R27,R32} -> 5.048 kohm
       - Rescales active res_poly cells (/20): AMP3, AMP4, AMP6, BIAS1, BIAS2, CMFB,
           DIFF_AMP/{R9,R10,R13,R15}, PAD_AIN_P, PAD_AIN_N
       - Rescales active res_pdiff cells (/8): BANDGAP, FLEXIBLE_REFERENCE, AMP1, RANGE_SELECT
       - Rescales flash/divider ladders (/5 -> 2 kohm/seg): ADC1, ADC2, RES1, RES2
       - Preserves res_nwell (1x): BYPASS/{R11,R12}
       - Restores BANDGAP/Q100 multiplier m=1 -> m=8 (fixes dVbe=0 mV collapse!)
       - Optional --vcm-1p8-tune (default ON with --fix-res-global): sets BANDGAP R57/R53
         so VCM = 0.900 V zero-TC under 1.8 V supply.
  3. Adds --fix-cap-csv <cap_audit_v3.csv> to patch 4u-stuck or m-divided MIM caps
     directly in the Spectre deck when needed for instant A/B verification.
  4. Preserves all v2 rules: Line-1 title comment, global strictly AFTER
     `simulator lang=spectre`, exact `(subckt, inst)` B=S whitelist, OA --power-map.

Pure Python 3 stdlib (no numpy).
"""
import argparse
import collections
import csv
import json
import math
import os
import re
import sys

MOS_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+([np]ch_\S+)(.*)$')
RES_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(res_pp1_hsr_1k\S*)(.*)$')
CAP_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(cap_mim_m3m4_1f\S*)(.*)$')
BJT_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(pnp_\S+)(.*)$')
ANY_CALL_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(\S+)(.*)$')

PDK = '/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0'
SOA_INC = os.path.join(PDK, 'models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs')

RAIL_SETS = {
    '2217': dict(gnds=['G!', 'GND!', '0'], vdds=['VDD!', 'P!']),
    '2255': dict(gnds=['GND1!', 'G!', '0'], vdds=['VDD2!', 'VDD1!', 'P!']),
}

BULK_FOLLOW_S = {
    ('INPUT_SH', 'M450'),
    ('INPUT_SH', 'M113'),
    ('BOOTSTRAP', 'M157'),
    ('BOOTSTRAP', 'M463'),
    ('BOOTSTRAP1', 'M518'),
    ('BOOTSTRAP1', 'M566'),
    ('SH_AMP', 'M1288'),
    ('SH_AMP', 'M3263'),
    ('SH_AMP', 'M1149'),
    ('SH_AMP', 'M3265'),
    ('SH_AMP', 'M1211'),
    ('SH_AMP', 'M921'),
    ('SH_AMP', 'M1214'),
}

KEEP_5P0V_CELLS = {
    '2255': {'INPUT_SH', 'BOOTSTRAP', 'BOOTSTRAP1', 'PAD_AIN_P', 'PAD_AIN_N'},
    '2217': {
        'SH_AMP', 'BOOTSTRAP1', 'BOOTSTRAP2',
        'SCK_BOOTSTRAP', 'HCK_BOOTSTRAP', 'HCK_BOOTSTRAP_1', 'EQCK_BOOTSTRAP',
    },
}

# Exact core resistor targets (segW, segL, m) -> R = 1000 * (segL / segW) / m
RES_TARGETS = {
    '2255': {
        ('SHA', 'R66'):  ('10.000u', '1.000u', '2'),      # 50 ohm (FIXED: was R68!)
        ('SHA', 'R67'):  ('10.000u', '1.000u', '2'),      # 50 ohm
        ('SHA', 'R70'):  ('10.000u', '1.000u', '2'),      # 50 ohm
        ('SHA', 'R71'):  ('10.000u', '1.000u', '2'),      # 50 ohm
        ('SHA', 'R90'):  ('10.000u', '1.000u', '2'),      # 50 ohm
        ('SHA', 'R137'): ('10.000u', '1.000u', '2'),      # 50 ohm
        ('AMPLIFIER1', 'R236'): ('12.500u', '1.000u', '2'),  # 40 ohm
        ('AMPLIFIER1', 'R226'): ('12.500u', '1.000u', '2'),  # 40 ohm
        ('AMPLIFIER1', 'R244'): ('12.500u', '1.000u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R245'): ('12.500u', '1.000u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R246'): ('12.500u', '1.000u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R247'): ('12.500u', '1.000u', '1'),  # 80 ohm
    },
    '2217_b1': {
        ('AMP4', 'R219'): ('6.250u', '1.000u', '1'),   # 160 ohm (B1)
        ('AMP4', 'R771'): ('6.250u', '1.000u', '1'),   # 160 ohm (B1)
    },
    '2217_b2': {
        ('AMP4', 'R219'): ('9.091u', '1.000u', '1'),   # 110 ohm (B2)
        ('AMP4', 'R771'): ('9.091u', '1.000u', '1'),   # 110 ohm (B2)
    },
}

UNSWAP_5K05 = {
    ('FLEXIBLE_REFERENCE', 'R28'),
    ('FLEXIBLE_REFERENCE', 'R29'),
    ('FLEXIBLE_REFERENCE', 'R30'),
    ('FLEXIBLE_REFERENCE', 'R31'),
    ('DIFF_AMP', 'R27'),
    ('DIFF_AMP', 'R32'),
}

RES_SPECIES_DIV = {
    # res_poly -> /20
    'AMP3': 20.0, 'AMP4': 20.0, 'AMP6': 20.0, 'BIAS1': 20.0, 'BIAS2': 20.0,
    'CMFB': 20.0, 'PAD_AIN_P': 20.0, 'PAD_AIN_N': 20.0, 'DIFF_AMP': 20.0,
    # flash/divider ladders -> /5 (2 kohm/seg)
    'ADC1': 5.0, 'ADC2': 5.0, 'RES1': 5.0, 'RES2': 5.0,
    # res_pdiff -> /8
    'AMP1': 8.0, 'BANDGAP': 8.0, 'FLEXIBLE_REFERENCE': 8.0, 'RANGE_SELECT': 8.0,
}

DLIB_NAME_RE = re.compile(
    r'^(inv|nand|nor|and|or|xor|xnor|buf|dff|lat|lae[nz]|mux|trans|tie|clkbuf|tbuf|aoi|oai)[A-Za-z0-9_]*$'
)
SI_MUL = {'f': 1e-15, 'p': 1e-12, 'n': 1e-9, 'u': 1e-6, 'm': 1e-3, 'k': 1e3, 'meg': 1e6}


def parse_si(tok):
    s = (tok or '').strip().strip('()"')
    if not s:
        return None
    m_prod = re.match(r'^\(([0-9eE.+\-]+)\)\*\(([0-9eE.+\-]+)\)\*\(([0-9eE.+\-]+)\)$', tok.strip())
    if m_prod:
        return float(m_prod.group(1)) * float(m_prod.group(2)) * float(m_prod.group(3))
    for suf in ('meg', 'f', 'p', 'n', 'u', 'm', 'k'):
        if s.endswith(suf) and len(s) > len(suf):
            try:
                return float(s[:-len(suf)]) * SI_MUL[suf]
            except ValueError:
                return None
    try:
        return float(s)
    except ValueError:
        return None


def res_geom_for_r(r_target, m_pref):
    m_use = max(1, int(round(m_pref)))
    if r_target >= 2000.0:
        seg_w = 1.0
        seg_l = (r_target * m_use * seg_w) / 1000.0
        if seg_l < 1.0:
            seg_l = 1.0
            seg_w = (1000.0 * seg_l) / (r_target * m_use)
    elif r_target >= 200.0:
        seg_w = 2.0
        seg_l = (r_target * m_use * seg_w) / 1000.0
        if seg_l < 1.0:
            seg_l = 1.0
            seg_w = (1000.0 * seg_l) / (r_target * m_use)
    else:
        seg_l = 1.0
        seg_w = (1000.0 * seg_l) / (r_target * m_use)
        if seg_w > 20.0:
            m_use = max(1, int(math.ceil((1000.0 * seg_l) / (r_target * 12.5))))
            seg_w = (1000.0 * seg_l) / (r_target * m_use)
    return ('%.3fu' % seg_w, '%.3fu' % seg_l, str(m_use))


def join_lines(raw_lines):
    out, buf = [], ''
    for line in raw_lines:
        s = line.rstrip('\r\n')
        if buf:
            buf = buf + ' ' + s.lstrip()
        else:
            buf = s
        if buf.rstrip().endswith('\\'):
            buf = buf.rstrip()[:-1].rstrip()
        else:
            out.append(buf)
            buf = ''
    if buf:
        out.append(buf)
    return out


def split_subckts(lines):
    blocks, cur, acc = [], None, []
    for ln in lines:
        m = re.match(r'^\s*subckt\s+(\S+)', ln)
        if m:
            if acc:
                blocks.append((cur, acc))
            cur, acc = m.group(1), [ln]
            continue
        if re.match(r'^\s*ends\b', ln):
            acc.append(ln)
            blocks.append((cur, acc))
            cur, acc = None, []
            continue
        acc.append(ln)
    if acc:
        blocks.append((cur, acc))
    return blocks


def detect_cell_rails(body, fam):
    rs = RAIL_SETS[fam]
    toks = set(re.findall(r'[A-Za-z_][A-Za-z0-9_]*!', '\n'.join(body)))
    gnd = next((g for g in rs['gnds'] if g in toks), rs['gnds'][0])
    vdd = next((v for v in rs['vdds'] if v in toks), rs['vdds'][0])
    return gnd, vdd


def replace_param(rest, key, val):
    pat = re.compile(r'(\b' + re.escape(key) + r'\s*=\s*)([^\s]+)')
    if pat.search(rest):
        return pat.sub(lambda m: m.group(1) + val, rest, count=1)
    return rest + ' %s=%s' % (key, val)


def compute_adas(wf_m, ldiff=0.48e-6):
    ad = wf_m * ldiff
    pd = 2.0 * (wf_m + ldiff)
    return ('%.4e' % ad, '%.4e' % pd)


def load_cap_csv(path):
    """Map (cell, inst) -> side_um string from cap_audit_v3.csv."""
    cmap = {}
    with open(path, 'r', encoding='utf-8') as f:
        for row in csv.DictReader(f):
            if row.get('status') in ('OK', 'CLAMP_4U'):
                side = float(row['side_um'])
                if side >= 4.0:
                    cmap[(row['cell'], row['inst'])] = '%.5fu' % side
    return cmap


def process_subckt(name, body, args, pmap, cap_map, stats):
    if not name or name.endswith('_pcell_0'):
        return body

    # Step 1: exact OA power-map rewriting
    cell_pmap = pmap.get(name, {}) if pmap else {}
    if cell_pmap:
        new_body = []
        for ln in body:
            m = ANY_CALL_RE.match(ln)
            if m and not ln.lstrip().startswith(('subckt ', 'ends', '//', '*')):
                lead, inst, node_s, cell, rest = m.groups()
                nodes = node_s.split()
                changed = False
                for i, tok in enumerate(nodes):
                    if tok in cell_pmap:
                        nodes[i] = cell_pmap[tok]
                        changed = True
                        stats['pmap_rewrites'] += 1
                if changed:
                    ln = '%s%s (%s) %s%s' % (lead, inst, ' '.join(nodes), cell, rest)
            new_body.append(ln)
        body = new_body

    gnd, vdd = detect_cell_rails(body, args.family)
    is_dlib = bool(DLIB_NAME_RE.match(name))
    res_tbl = RES_TARGETS.get(args.res_profile or args.family, {})
    keep_5v = KEEP_5P0V_CELLS.get(args.family, set())

    out = []
    for ln in body:
        # 1. BANDGAP Q100 m=1 -> m=8 fix
        mb = BJT_RE.match(ln)
        if mb and args.fix_res_global and name == 'BANDGAP':
            lead, inst, node_s, model, rest = mb.groups()
            if inst == 'Q100':
                rest = replace_param(rest, 'm', '8')
                stats['bjt_fixed'] += 1
                ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
            out.append(ln)
            continue

        # 2. Capacitor fix from cap_audit_v3.csv (if provided)
        mc = CAP_RE.match(ln)
        if mc and cap_map:
            lead, inst, node_s, model, rest = mc.groups()
            side_s = cap_map.get((name, inst))
            if side_s:
                rest = replace_param(rest, 'l', side_s)
                rest = replace_param(rest, 'w', side_s)
                stats['cap_fixed'] += 1
                ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
            out.append(ln)
            continue

        # 3. Resistor fixes (core + global 3-species + 52.5u/1.3u unswap + VCM 1.8V tune)
        mr = RES_RE.match(ln)
        if mr and (args.fix_res or args.fix_res_global):
            lead, inst, node_s, model, rest = mr.groups()
            nodes = node_s.split()
            is_dummy = (len(nodes) >= 2 and nodes[0] == nodes[1])
            if not is_dummy:
                tgt = res_tbl.get((name, inst))
                if tgt:
                    w_s, l_s, m_s = tgt
                    rest = replace_param(rest, 'segW', w_s)
                    rest = replace_param(rest, 'segL', l_s)
                    rest = replace_param(rest, 'm', m_s)
                    stats['res_fixed'] += 1
                    ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
                elif args.fix_res_global:
                    if (name, inst) in UNSWAP_5K05:
                        rest = replace_param(rest, 'segW', '1.000u')
                        rest = replace_param(rest, 'segL', '5.048u')
                        rest = replace_param(rest, 'm', '1')
                        stats['res_unswapped'] += 1
                        ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
                    elif args.vcm_1p8_tune and name == 'BANDGAP' and inst == 'R57':
                        rest = replace_param(rest, 'segW', '2.000u')
                        rest = replace_param(rest, 'segL', '2.966u')
                        rest = replace_param(rest, 'm', '1')
                        stats['res_global_scaled'] += 1
                        ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
                    elif args.vcm_1p8_tune and name == 'BANDGAP' and inst == 'R53':
                        rest = replace_param(rest, 'segW', '2.000u')
                        rest = replace_param(rest, 'segL', '1.244u')
                        rest = replace_param(rest, 'm', '2')
                        stats['res_global_scaled'] += 1
                        ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
                    elif name in RES_SPECIES_DIV:
                        div = RES_SPECIES_DIV[name]
                        ml = re.search(r'\bsegL=([^\s]+)', rest)
                        mw = re.search(r'\bsegW=([^\s]+)', rest)
                        mm = re.search(r'\bm=([^\s]+)', rest)
                        lv = parse_si(ml.group(1)) if ml else None
                        wv = parse_si(mw.group(1)) if mw else None
                        mv = parse_si(mm.group(1)) if mm else 1.0
                        if lv and wv and wv > 0 and mv and mv > 0:
                            r_old = 1000.0 * (lv / wv) / mv
                            if r_old > 150.0 or (name in ('PAD_AIN_P', 'PAD_AIN_N') and r_old > 80.0):
                                w_s, l_s, m_s = res_geom_for_r(r_old / div, mv)
                                rest = replace_param(rest, 'segW', w_s)
                                rest = replace_param(rest, 'segL', l_s)
                                rest = replace_param(rest, 'm', m_s)
                                stats['res_global_scaled'] += 1
                                ln = '%s%s (%s) %s%s' % (lead, inst, node_s, model, rest)
            out.append(ln)
            continue

        # 4. MOS fixes (body/ISO/SUB, unify 1.8V, Lmin, W/L swap, DLIB sizing)
        m = MOS_RE.match(ln)
        if not m:
            out.append(ln)
            continue

        lead, inst, node_s, model, rest = m.groups()
        nodes = node_s.split()
        is_n = model.startswith('nch')
        changed = False

        if args.fix_body:
            follow_s = (name, inst) in BULK_FOLLOW_S
            if is_n and len(nodes) == 6:
                d, g, s, b, iso, sub = nodes
                nb = s if follow_s else gnd
                niso = vdd
                nsub = gnd
                if (b, iso, sub) != (nb, niso, nsub):
                    nodes = [d, g, s, nb, niso, nsub]
                    changed = True
                    stats['mos_body'] += 1
            elif (not is_n) and len(nodes) == 5:
                d, g, s, b, sub = nodes
                nb = s if follow_s else vdd
                nsub = gnd
                if (b, sub) != (nb, nsub):
                    nodes = [d, g, s, nb, nsub]
                    changed = True
                    stats['mos_body'] += 1

        if args.unify_1p8v and ('_5p0v' in model) and (name not in keep_5v):
            model = model.replace('_5p0v', '_1p8v')
            changed = True
            stats['unify_1p8v'] += 1

        if args.fix_wl and name == 'INPUT_SH' and inst == 'M119':
            rest = replace_param(rest, 'width', '(10.1u)')
            rest = replace_param(rest, 'length', '500n')
            ad_s, pd_s = compute_adas(10.1e-6)
            rest = replace_param(rest, 'ad', ad_s)
            rest = replace_param(rest, 'as', ad_s)
            rest = replace_param(rest, 'pd', pd_s)
            rest = replace_param(rest, 'ps', pd_s)
            changed = True
            stats['wl_fixed'] += 1

        if args.fix_lmin and '_5p0v' in model:
            ml = re.search(r'\blength=([^\s]+)', rest)
            lv = parse_si(ml.group(1)) if ml else None
            if lv is not None and lv < 0.499e-6:
                rest = replace_param(rest, 'length', '500n')
                changed = True
                stats['lmin_fixed'] += 1

        if args.fix_dlib and is_dlib:
            mw = re.search(r'\bwidth=([^\s]+)', rest)
            ml = re.search(r'\blength=([^\s]+)', rest)
            wv = parse_si(mw.group(1)) if mw else None
            lv = parse_si(ml.group(1)) if ml else None
            if wv is not None and lv is not None and abs(wv - 10e-6) < 0.2e-6 and abs(lv - 0.18e-6) < 0.02e-6:
                new_w = 2.0e-6 if is_n else 4.0e-6
                ad_s, pd_s = compute_adas(new_w)
                rest = replace_param(rest, 'width', '(%.2fu)' % (new_w * 1e6))
                rest = replace_param(rest, 'ad', ad_s)
                rest = replace_param(rest, 'as', ad_s)
                rest = replace_param(rest, 'pd', pd_s)
                rest = replace_param(rest, 'ps', pd_s)
                changed = True
                stats['dlib_fixed'] += 1

        if changed:
            ln = '%s%s (%s) %s%s' % (lead, inst, ' '.join(nodes), model, rest)
        out.append(ln)
    return out


def ensure_header_and_global(lines, rails):
    cleaned = []
    seen_global = False
    for ln in lines:
        if re.match(r'^\s*global\s+', ln):
            seen_global = True
            existing = ln.split()[1:]
            merged = sorted(set(existing + rails), key=lambda x: (x != '0', x))
            cleaned.append('global ' + ' '.join(merged))
        else:
            cleaned.append(ln)
    lines = cleaned

    if not lines or not lines[0].lstrip().startswith('//'):
        lines.insert(0, '// Auto-generated Spectre deck by tb_deck_v3.py (DO NOT put global on Line 1)')

    if not seen_global:
        idx_lang = next(
            (i for i, l in enumerate(lines) if re.match(r'^\s*simulator\s+lang\s*=\s*spectre', l)),
            None,
        )
        gline = 'global ' + ' '.join(sorted(set(['0'] + rails), key=lambda x: (x != '0', x)))
        if idx_lang is not None:
            lines.insert(idx_lang + 1, gline)
        else:
            lines.insert(1, 'simulator lang=spectre')
            lines.insert(2, gline)
    return lines


def strip_old_save_and_dc(lines):
    out = []
    for ln in lines:
        if re.match(r'^\s*saveOptions\s+options\b', ln):
            continue
        if re.match(r'^\s*dc\d*\s+dc\b', ln):
            continue
        out.append(ln)
    return out


def top_dc_ties(fam, vdd):
    if fam == '2255':
        vcm = 0.5 * vdd
        return [
            '',
            '// Nominal DC ties for mypipe2255 Top open control/input ports (--tie-top-dc)',
            'V_AIN   (AIN   0) vsource dc=%.3g' % vcm,
            'V__AIN  (_AIN  0) vsource dc=%.3g' % vcm,
            'V_CLK   (CLK   0) vsource dc=0',
            'V__CLK  (_CLK  0) vsource dc=%.3g' % vdd,
            'V_CLK1  (CLK1  0) vsource dc=0',
            'V__CLK1 (_CLK1 0) vsource dc=%.3g' % vdd,
            'V_CLK2  (CLK2  0) vsource dc=%.3g' % vdd,
            'V__CLK2 (_CLK2 0) vsource dc=0',
            'V_RZ    (RZ    0) vsource dc=0',
            'V_EN    (EN    0) vsource dc=%.3g' % vdd,
            'V_EN1   (EN1   0) vsource dc=%.3g' % vdd,
            'V_REFEN (REF_EN 0) vsource dc=%.3g' % vdd,
            'V_ADJEN (ADJ_EN 0) vsource dc=0',
            'V_SENCE (SENCE_IN 0) vsource dc=0',
            'I_IREF  (VDD2! IREF)  isource dc=10u',
            'I_IREF1 (VDD2! IREF1) isource dc=10u',
            'I_IREF2 (VDD2! IREF2) isource dc=10u',
            'I_IREF3 (VDD2! IREF3) isource dc=10u',
        ]
    return []


def main():
    ap = argparse.ArgumentParser(description='Spectre deck fixer v3 (global 3-species res + Q100 + cap CSV)')
    ap.add_argument('src', help='Input Spectre netlist')
    ap.add_argument('--family', choices=['2217', '2255'], required=True)
    ap.add_argument('--out', required=True, help='Output deck path')
    ap.add_argument('--power-map', help='Exact OA power_map JSON from tb_export_2217_power_map.il')
    ap.add_argument('--fix-cap-csv', help='cap_audit_v3.csv to patch MIM l/w at deck level')
    ap.add_argument('--fix-body', action='store_true')
    ap.add_argument('--unify-1p8v', action='store_true')
    ap.add_argument('--fix-lmin', action='store_true')
    ap.add_argument('--fix-res', action='store_true')
    ap.add_argument('--fix-res-global', action='store_true',
                    help='Apply full 3-species rescaling + 52.5u/1.3u unswap + BANDGAP Q100 m=8')
    ap.add_argument('--no-vcm-1p8-tune', dest='vcm_1p8_tune', action='store_false', default=True)
    ap.add_argument('--res-profile', choices=['2255', '2217_b1', '2217_b2'])
    ap.add_argument('--fix-wl', action='store_true')
    ap.add_argument('--fix-dlib', action='store_true')
    ap.add_argument('--tie-top-dc', action='store_true')
    ap.add_argument('--vdd', type=float, default=1.8)
    ap.add_argument('--soa', action='store_true')
    ap.add_argument('--dc', action='store_true')
    args = ap.parse_args()

    pmap = {}
    if args.power_map:
        with open(args.power_map, 'r', encoding='utf-8') as f:
            raw_pm = json.load(f)
        pmap = raw_pm.get('cells', raw_pm)

    cap_map = load_cap_csv(args.fix_cap_csv) if args.fix_cap_csv else {}

    with open(args.src, 'r', encoding='utf-8', errors='replace') as f:
        lines = join_lines(f.readlines())

    stats = collections.Counter()
    blocks = split_subckts(lines)
    rebuilt = []
    for name, body in blocks:
        rebuilt.extend(process_subckt(name, body, args, pmap, cap_map, stats))

    rs = RAIL_SETS[args.family]
    used_rails = sorted(set(re.findall(r'[A-Za-z_][A-Za-z0-9_]*!', '\n'.join(rebuilt))))
    rebuilt = ensure_header_and_global(rebuilt, used_rails)

    if args.dc:
        rebuilt = strip_old_save_and_dc(rebuilt)
        if args.soa and os.path.exists(SOA_INC):
            rebuilt.append('')
            rebuilt.append('include "%s"' % SOA_INC)
        if args.tie_top_dc:
            rebuilt.extend(top_dc_ties(args.family, args.vdd))
        rebuilt.append('')
        for r in rs['vdds']:
            if r in used_rails:
                rebuilt.append('V_%s (%s 0) vsource dc=%.4g' % (r.rstrip('!'), r, args.vdd))
        for r in rs['gnds']:
            if r != '0' and r in used_rails:
                rebuilt.append('V_%s (%s 0) vsource dc=0' % (r.rstrip('!'), r))
        rebuilt.append('dc1 dc homotopy=all')
        rebuilt.append('saveOptions options save=allpub')

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(rebuilt) + '\n')

    print('tb_deck_v3 OK -> %s | stats=%s | rails=%s' % (args.out, dict(stats), used_rails))


if __name__ == '__main__':
    main()
