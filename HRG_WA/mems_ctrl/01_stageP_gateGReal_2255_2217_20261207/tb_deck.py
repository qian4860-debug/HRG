#!/usr/bin/env python3
"""tb_deck.py (v2) -- Netlist-level electrical repair + Spectre deck assembler.

Fixes all Round-2 forensic audit defects (google_md/10):
  1. NEVER inserts `global` on Line 1 (Spectre treats Line 1 as a title comment!).
     Writes explicit Line-1 title comment and places `global 0 ...` strictly
     AFTER `simulator lang=spectre`.
  2. REMOVES destructive regex `--fix-power` (which shorted 2,787 degree>=2
     internal nodes in mypipe2217). Replaces it with exact OA-exported
     `--power-map <power_map.json>` lookup rewriting.
  3. Upgrades WHITELIST from bare instance name to exact `(subckt, inst)` tuples
     so AMPLIFIER1/M188 and DAC1/M421 are NOT mis-wired, while real floating-well
     switches (INPUT_SH/{M450,M113}, BOOTSTRAP/{M157,M463}, BOOTSTRAP1/{M518,M566},
     SH_AMP/{M1288,M3263,M1149,M3265,M1211,M921,M1214}) keep B=S properly.
  4. Adds deterministic deck-level repair switches for rapid Stage P -> Gate G-Real:
       --unify-1p8v   : convert 1.8 V core cells' *_5p0v -> *_1p8v (Trap-1)
       --fix-lmin     : clamp remaining *_5p0v L < 0.50 um -> length=500n (P0-4)
       --fix-res      : rescale core degeneration/load resistors (Trap-2 / D2)
       --fix-wl       : fix INPUT_SH/M119 swapped W/L (350n/10.1u -> 10.1u/500n)
       --fix-dlib     : scale stuck 10u/180n DLIB gates to realistic 180 nm widths
       --tie-top-dc   : weakly tie unconnected Top signal ports for clean DC op
  5. Deduplicates `saveOptions` to prevent Spectre WARNING (SFE-884).

Pure Python 3 stdlib (no numpy).
"""
import argparse
import collections
import json
import os
import re
import sys

MOS_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+([np]ch_\S+)(.*)$')
RES_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(res_pp1_hsr_1k\S*)(.*)$')
ANY_CALL_RE = re.compile(r'^(\s*)(\S+)\s+\(\s*([^)]*?)\s*\)\s+(\S+)(.*)$')

PDK = '/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0'
SOA_INC = os.path.join(PDK, 'models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs')

RAIL_SETS = {
    '2217': dict(gnds=['G!', 'GND!', '0'], vdds=['VDD!', 'P!']),
    '2255': dict(gnds=['GND1!', 'G!', '0'], vdds=['VDD2!', 'VDD1!', 'P!']),
}

# Exact (subckt, inst) tuples whose bulk B intentionally tracks source S
# (ISO stays on vdd rail, SUB ALWAYS stays on global ground rail!)
BULK_FOLLOW_S = {
    # mypipe2255 differential sampling switches & boosted PMOS pass devices
    ('INPUT_SH', 'M450'),
    ('INPUT_SH', 'M113'),
    ('BOOTSTRAP', 'M157'),
    ('BOOTSTRAP', 'M463'),
    ('BOOTSTRAP1', 'M518'),
    ('BOOTSTRAP1', 'M566'),
    # mypipe2217 differential S/H switches & equalization switches
    ('SH_AMP', 'M1288'),
    ('SH_AMP', 'M3263'),
    ('SH_AMP', 'M1149'),
    ('SH_AMP', 'M3265'),
    ('SH_AMP', 'M1211'),
    ('SH_AMP', 'M921'),
    ('SH_AMP', 'M1214'),
}

# Cells that MUST remain 5p0v even when --unify-1p8v is enabled (high-V/ESD/boot)
KEEP_5P0V_CELLS = {
    '2255': {'INPUT_SH', 'BOOTSTRAP', 'BOOTSTRAP1', 'PAD_AIN_P', 'PAD_AIN_N'},
    '2217': {
        'SH_AMP', 'BOOTSTRAP1', 'BOOTSTRAP2',
        'SCK_BOOTSTRAP', 'HCK_BOOTSTRAP', 'HCK_BOOTSTRAP_1', 'EQCK_BOOTSTRAP',
    },
}

# Core degeneration / load resistor targets (google_md/06 & D2):
#   R = 1000 * (segL / segW) / m
RES_TARGETS = {
    '2255': {
        ('SHA', 'R70'):  ('10u', '1.0u', '2'),      # 50 ohm
        ('SHA', 'R68'):  ('10u', '1.0u', '2'),      # 50 ohm
        ('SHA', 'R67'):  ('10u', '1.0u', '2'),      # 50 ohm
        ('SHA', 'R71'):  ('10u', '1.0u', '2'),      # 50 ohm
        ('SHA', 'R90'):  ('10u', '1.0u', '2'),      # 50 ohm
        ('SHA', 'R137'): ('10u', '1.0u', '2'),      # 50 ohm
        ('AMPLIFIER1', 'R236'): ('12.5u', '1.0u', '2'),  # 40 ohm
        ('AMPLIFIER1', 'R226'): ('12.5u', '1.0u', '2'),  # 40 ohm
        ('AMPLIFIER1', 'R244'): ('12.5u', '1.0u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R245'): ('12.5u', '1.0u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R246'): ('12.5u', '1.0u', '1'),  # 80 ohm
        ('AMPLIFIER1', 'R247'): ('12.5u', '1.0u', '1'),  # 80 ohm
    },
    '2217_b1': {
        ('AMP4', 'R219'): ('6.25u', '1.0u', '1'),   # 160 ohm (B1)
        ('AMP4', 'R771'): ('6.25u', '1.0u', '1'),   # 160 ohm (B1)
    },
    '2217_b2': {
        ('AMP4', 'R219'): ('9.09u', '1.0u', '1'),   # 110 ohm (B2)
        ('AMP4', 'R771'): ('9.09u', '1.0u', '1'),   # 110 ohm (B2)
    },
}

DLIB_NAME_RE = re.compile(
    r'^(inv|nand|nor|and|or|xor|xnor|buf|dff|lat|lae[nz]|mux|trans|tie|clkbuf|tbuf|aoi|oai)[A-Za-z0-9_]*$'
)
SI_MUL = {'f': 1e-15, 'p': 1e-12, 'n': 1e-9, 'u': 1e-6, 'm': 1e-3, 'k': 1e3, 'meg': 1e6}


def parse_si(tok):
    s = (tok or '').strip().strip('()"')
    if not s:
        return None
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


def join_continuations(path):
    raw = open(path, 'r', encoding='utf-8', errors='ignore').read()
    return raw.replace('\\\r\n', ' ').replace('\\\n', ' ').splitlines()


def extract_subckts(lines):
    out = collections.OrderedDict()
    ports = {}
    cur = None
    for ln in lines:
        m = re.match(r'^\s*subckt\s+(\S+)\s*(.*)$', ln)
        if m:
            cur = m.group(1)
            out[cur] = []
            ports[cur] = m.group(2).split()
            continue
        if cur is not None and re.match(r'^\s*ends\b', ln):
            cur = None
            continue
        if cur is not None:
            out[cur].append(ln)
    return out, ports


def subckt_node_counts(ls, hdr_ports):
    cnt = collections.Counter()
    for p in hdr_ports:
        cnt[p] += 1
    for ln in ls:
        m = ANY_CALL_RE.match(ln)
        if m and not ln.lstrip().startswith('//'):
            for tok in m.group(3).split():
                cnt[tok] += 1
    return cnt


def apply_power_map_to_block(cell, ls, pmap_cell, stats):
    """Exact OA-sourced power-net substitution across ALL instances in `cell`."""
    if not pmap_cell:
        return ls
    out = []
    for ln in ls:
        m = ANY_CALL_RE.match(ln)
        if not m or ln.lstrip().startswith('//'):
            out.append(ln)
            continue
        nd = m.group(3).split()
        changed = False
        new_nd = []
        for tok in nd:
            if tok in pmap_cell:
                tgt = pmap_cell[tok]
                new_nd.append(tgt)
                stats['pmap_' + tgt] = stats.get('pmap_' + tgt, 0) + 1
                changed = True
            else:
                new_nd.append(tok)
        if changed:
            ln = ln[:m.start(3)] + ' '.join(new_nd) + ln[m.end(3):]
        out.append(ln)
    return out


def unify_2217_vdd_tokens(ls, stats):
    """Unify bare `VDD` onto `VDD!` so 2217 never splits into two separate rails."""
    out = []
    for ln in ls:
        m = ANY_CALL_RE.match(ln)
        if not m or ln.lstrip().startswith('//'):
            out.append(ln)
            continue
        nd = m.group(3).split()
        if 'VDD' in nd:
            nd = ['VDD!' if t == 'VDD' else t for t in nd]
            stats['vdd_unified'] = stats.get('vdd_unified', 0) + 1
            ln = ln[:m.start(3)] + ' '.join(nd) + ln[m.end(3):]
        out.append(ln)
    return out


def infer_rails(ls, fb):
    gnd = collections.Counter()
    vdd = collections.Counter()
    for ln in ls:
        m = MOS_RE.match(ln)
        if not m:
            continue
        nd = m.group(3).split()
        if len(nd) < 5:
            continue
        is_n = m.group(4).startswith('nch')
        src, bulk = nd[2], nd[3]
        for tok in (src, bulk):
            if is_n and tok in fb['gnds']:
                gnd[tok] += 1
            if (not is_n) and tok in fb['vdds']:
                vdd[tok] += 1
    g = gnd.most_common(1)[0][0] if gnd else fb['gnd_default']
    v = vdd.most_common(1)[0][0] if vdd else fb['vdd_default']
    return g, v


def replace_param(rest, pname, new_expr):
    pat = re.compile(r'(\b' + re.escape(pname) + r'=)(\(?[0-9.eE+\-]+[a-zA-Z]*\)?)')
    if pat.search(rest):
        return pat.sub(r'\g<1>' + new_expr, rest, count=1)
    return rest + ' ' + pname + '=' + new_expr


def update_ad_as(rest, w_m):
    ldiff = 0.48e-6
    ad = w_m * ldiff
    pd = 2.0 * (w_m + ldiff)
    rest = replace_param(rest, 'ad', '%.4e' % ad)
    rest = replace_param(rest, 'as', '%.4e' % ad)
    rest = replace_param(rest, 'pd', '%.4e' % pd)
    rest = replace_param(rest, 'ps', '%.4e' % pd)
    return rest


def dlib_drive_factor(cell):
    m = re.search(r'_s(\d+)', cell)
    if m:
        s = int(m.group(1))
        return max(1, min(s if s > 0 else 1, 6))
    return 1


def fix_block(cell, ls, hdr_ports, gnd, vdd, args, res_map, keep_5v, stats):
    cnt = subckt_node_counts(ls, hdr_ports)
    is_dlib = bool(DLIB_NAME_RE.match(cell))
    drv = dlib_drive_factor(cell) if is_dlib else 1
    out = []

    for ln in ls:
        # 1. Core resistor rescaling (D2 / Trap-2)
        if args.fix_res:
            rm = RES_RE.match(ln)
            if rm and (cell, rm.group(2)) in res_map:
                sw, sl, sm = res_map[(cell, rm.group(2))]
                rest = rm.group(5)
                rest = replace_param(rest, 'segW', sw)
                rest = replace_param(rest, 'segL', sl)
                rest = replace_param(rest, 'm', sm)
                ln = '%s%s (%s) %s%s' % (rm.group(1), rm.group(2), rm.group(3), rm.group(4), rest)
                stats['res_rescaled'] = stats.get('res_rescaled', 0) + 1
                out.append(ln)
                continue

        mm = MOS_RE.match(ln)
        if not mm:
            out.append(ln)
            continue

        lead, inst, nd_str, model, rest = mm.groups()
        nd = nd_str.split()
        if len(nd) < 5:
            out.append(ln)
            continue

        is_n = model.startswith('nch')
        orig_model = model

        # 2. Trap-1: 1.8 V core oxide unification
        if args.unify_1p8v and model.endswith('_5p0v') and (cell not in keep_5v):
            model = model[:-5] + '_1p8v'
            stats['oxide_to_1p8v'] = stats.get('oxide_to_1p8v', 0) + 1

        # 3. Fix INPUT_SH/M119 W/L swap (W=350n, L=10.1u -> W=10.1u, L=500n)
        if args.fix_wl and cell == 'INPUT_SH' and inst == 'M119':
            rest = replace_param(rest, 'width', '(10.1u)')
            rest = replace_param(rest, 'length', '500n' if model.endswith('_5p0v') else '350n')
            rest = update_ad_as(rest, 10.1e-6)
            stats['wl_fixed'] = stats.get('wl_fixed', 0) + 1

        # 4. P0-4: 5p0v Lmin clamp (L < 0.50 um -> 500n)
        if args.fix_lmin and model.endswith('_5p0v'):
            lm = re.search(r'\blength=\(?([0-9.eE+\-]+[a-zA-Z]*)\)?', rest)
            lv = parse_si(lm.group(1)) if lm else None
            if lv is not None and lv < 0.50e-6 - 1e-12:
                rest = replace_param(rest, 'length', '500n')
                stats['lmin_clamped'] = stats.get('lmin_clamped', 0) + 1

        # 5. P1-2: DLIB realistic sizing (break stuck 10u/180n default)
        if args.fix_dlib and is_dlib:
            wm = re.search(r'\bwidth=\(?([0-9.eE+\-]+[a-zA-Z]*)\)?', rest)
            lm = re.search(r'\blength=\(?([0-9.eE+\-]+[a-zA-Z]*)\)?', rest)
            wv = parse_si(wm.group(1)) if wm else None
            lv = parse_si(lm.group(1)) if lm else None
            if (wv is not None and lv is not None
                    and abs(wv - 10e-6) < 1e-12 and abs(lv - 0.18e-6) < 1e-12):
                new_w_um = (0.8 if is_n else 1.6) * drv
                rest = replace_param(rest, 'width', '(%.2fu)' % new_w_um)
                rest = update_ad_as(rest, new_w_um * 1e-6)
                stats['dlib_scaled'] = stats.get('dlib_scaled', 0) + 1

        # 6. P0-3: DNW-compliant B / ISO / SUB bulk wiring (NEVER touch S!)
        d, g, s, b = nd[0], nd[1], nd[2], nd[3]
        iso = nd[4] if (is_n and len(nd) >= 6) else None
        sub = nd[5] if (is_n and len(nd) >= 6) else nd[4]

        def repl_bulk(tok, target, force=False):
            if tok is None or tok == target:
                return tok
            if force or re.match(r'^net\d+$', tok) or cnt.get(tok, 0) <= 1:
                stats['bulk_' + target] = stats.get('bulk_' + target, 0) + 1
                return target
            return tok

        is_wl = (cell, inst) in BULK_FOLLOW_S
        target_b = s if is_wl else (gnd if is_n else vdd)
        # Force bulk correction on whitelist devices (fixes M157/M463/M518/M566 even if
        # previously written to VDD2!) and on non-whitelist if dangling/auto or mis-tied.
        nb = repl_bulk(b, target_b, force=is_wl)
        nsub = repl_bulk(sub, gnd, force=True)
        if iso is not None:
            niso = repl_bulk(iso, vdd, force=True)
            new_nd = [d, g, s, nb, niso, nsub]
        else:
            new_nd = [d, g, s, nb, nsub]

        if new_nd != nd[:len(new_nd)] or model != orig_model:
            stats['mos_touched'] = stats.get('mos_touched', 0) + 1

        out.append('%s%s (%s) %s%s' % (lead, inst, ' '.join(new_nd), model, rest))

    return out


def build_top_ties_2255():
    """Weak/nominal DC bias ties for mypipe2255 Top open control/input pins."""
    return [
        '// Nominal DC ties for mypipe2255 Top open control/input ports (--tie-top-dc)',
        'V_AIN   (AIN   0) vsource dc=0.9',
        'V__AIN  (_AIN  0) vsource dc=0.9',
        'V_CLK   (CLK   0) vsource dc=0',
        'V__CLK  (_CLK  0) vsource dc=1.8',
        'V_CLK1  (CLK1  0) vsource dc=0',
        'V__CLK1 (_CLK1 0) vsource dc=1.8',
        'V_CLK2  (CLK2  0) vsource dc=1.8',
        'V__CLK2 (_CLK2 0) vsource dc=0',
        'V_RZ    (RZ    0) vsource dc=0',
        'V_EN    (EN    0) vsource dc=1.8',
        'V_EN1   (EN1   0) vsource dc=1.8',
        'V_REFEN (REF_EN 0) vsource dc=1.8',
        'V_ADJEN (ADJ_EN 0) vsource dc=0',
        'V_SENCE (SENCE_IN 0) vsource dc=0',
    ]


def main():
    ap = argparse.ArgumentParser(description='tb_deck v2: safe Spectre deck repair & assembly')
    ap.add_argument('--in', dest='inp', required=True)
    ap.add_argument('--out', dest='out', required=True)
    ap.add_argument('--project', default='2255', choices=['2217', '2255'])
    ap.add_argument('--mode', default='b1', choices=['b1', 'b2'],
                    help='2217 resistor mode (b1=160ohm, b2=110ohm)')
    ap.add_argument('--gnd', default=None)
    ap.add_argument('--vdd', default=None)
    ap.add_argument('--power-map', default=None,
                    help='OA-exported JSON mapping {cell: {anon_net: global_rail}} (exact P0-1 fix)')
    ap.add_argument('--unify-1p8v', action='store_true',
                    help='Convert 1.8 V core *_5p0v -> *_1p8v (keeps input/bootstrap 5p0v)')
    ap.add_argument('--fix-lmin', action='store_true', help='Clamp *_5p0v L < 0.50 um -> 500n')
    ap.add_argument('--fix-res', action='store_true', help='Rescale core degeneration/load resistors')
    ap.add_argument('--fix-wl', action='store_true', help='Fix INPUT_SH/M119 W/L swap')
    ap.add_argument('--fix-dlib', action='store_true', help='Scale stuck 10u/180n DLIB gates')
    ap.add_argument('--tie-top-dc', action='store_true', help='Tie open 2255 Top inputs for DC op')
    ap.add_argument('--soa', action='store_true', help='Include PDK SOA assert file')
    ap.add_argument('--source', action='append', default=[], help='Add DC source NAME=VALUE')
    ap.add_argument('--analysis', default=None, choices=['dc', 'tran'])
    ap.add_argument('--stop', default='100n')
    ap.add_argument('--maxstep', default='100p')
    ap.add_argument('--skipdc', action='store_true')
    args = ap.parse_args()

    fb = dict(RAIL_SETS[args.project])
    fb['gnd_default'] = args.gnd or fb['gnds'][0]
    fb['vdd_default'] = args.vdd or fb['vdds'][0]

    pmap = {}
    if args.power_map:
        raw_pm = json.load(open(args.power_map, 'r', encoding='utf-8'))
        pmap = raw_pm.get('cells', raw_pm)

    res_key = '2255' if args.project == '2255' else ('2217_' + args.mode)
    res_map = RES_TARGETS[res_key]
    keep_5v = KEEP_5P0V_CELLS[args.project]

    lines = join_continuations(args.inp)
    blocks, hdr_ports = extract_subckts(lines)

    stats = {}
    rails = {}
    fixed_blocks = {}
    for cell, ls in blocks.items():
        if cell in pmap:
            ls = apply_power_map_to_block(cell, ls, pmap[cell], stats)
        if args.project == '2217':
            ls = unify_2217_vdd_tokens(ls, stats)
        g, v = infer_rails(ls, fb)
        rails[cell] = (g, v)
        fixed_blocks[cell] = fix_block(
            cell, ls, hdr_ports.get(cell, []), g, v, args, res_map, keep_5v, stats
        )

    globs = set()
    for g, v in rails.values():
        globs.add(g)
        globs.add(v)
    for src in args.source:
        if '=' in src:
            globs.add(src.split('=', 1)[0].strip())
    for cm in pmap.values():
        for rail in cm.values():
            globs.add(rail)
    globs.discard('0')
    global_line = 'global 0 ' + ' '.join(sorted(globs))

    # Rebuild deck: ALWAYS Line-1 title comment, then `simulator lang=spectre`,
    # then `global 0 ...` strictly AFTER `simulator lang=spectre`!
    out = ['// tb_deck v2 generated Spectre deck (source: %s)' % os.path.basename(args.inp)]
    cur = None
    global_emitted = False

    for ln in lines:
        m = re.match(r'^\s*subckt\s+(\S+)', ln)
        if m:
            if not global_emitted:
                out.append('simulator lang=spectre')
                out.append(global_line)
                global_emitted = True
            cur = m.group(1)
            out.append(ln)
            out.extend(fixed_blocks[cur])
            continue
        if cur is not None and re.match(r'^\s*ends\b', ln):
            out.append(ln)
            cur = None
            continue
        if cur is not None:
            continue
        if re.match(r'^\s*global\b', ln):
            continue
        if re.match(r'^\s*saveOptions\b', ln):
            continue
        if re.match(r'^\s*simulator\s+lang\s*=\s*spectre', ln):
            out.append(ln)
            if not global_emitted:
                out.append(global_line)
                global_emitted = True
            continue
        out.append(ln)

    if not global_emitted:
        out.insert(1, 'simulator lang=spectre')
        out.insert(2, global_line)

    if args.soa:
        out.append('')
        out.append('include "%s"' % SOA_INC)
    if args.tie_top_dc and args.project == '2255':
        out.append('')
        out.extend(build_top_ties_2255())
    for src in args.source:
        if '=' not in src:
            sys.exit('--source must be NAME=VALUE, got %r' % src)
        nm, val = src.split('=', 1)
        out.append('V_%s (%s 0) vsource dc=%s' % (re.sub(r'\W', '', nm), nm.strip(), val.strip()))
    if args.analysis == 'dc':
        out.append('dc1 dc homotopy=all')
    elif args.analysis == 'tran':
        out.append('tran1 tran stop=%s maxstep=%s errpreset=conservative%s'
                   % (args.stop, args.maxstep, ' skipdc=yes' if args.skipdc else ''))
    out.append('saveOptions options save=allpub')

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, 'w', encoding='utf-8', newline='\n') as f:
        f.write('\n'.join(out) + '\n')

    print('tb_deck v2: %s -> %s' % (args.inp, args.out))
    print('  line1  : %s' % out[0])
    print('  global : %s (placed AFTER simulator lang=spectre)' % global_line)
    print('  subckts: %d' % len(blocks))
    for k in sorted(stats):
        print('    %-20s %d' % (k, stats[k]))
    return 0


if __name__ == '__main__':
    sys.exit(main())
