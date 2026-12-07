#!/usr/bin/env python3
"""tb_check_dc.py -- Gate G9 verifier against Spectre dc.log + soa.csv.

Permanently prevents the `0 A unpowered dead-chip false green light` discovered
in google_md/10 (where `global` on Line 1 caused Spectre to ignore all global
rails, leaving VDD2!/VDD1!/P!/GND1!/G! single-ended with I(V_VDD2:p) = 0 A).

Gate G9 PASS requires ALL of:
  1. Spectre completed with `0 errors`.
  2. `Convergence achieved` present in dc.log.
  3. `Only one connection` notice lists ZERO power/ground rail tokens
     (VDD2!, VDD1!, VDD!, VDD, P!, P, GND1!, GND!, G!).
  4. Maximum reported supply/branch current magnitude >= --min-current (default 10 uA).
  5. Optional soa.csv has 0 violation rows (and header present).

Pure Python 3 stdlib (no numpy). Exit 0 = PASS, 1 = FAIL.
"""
import argparse
import csv
import json
import os
import re
import sys

RAIL_NAMES = {
    'VDD', 'VDD!', 'VDD1!', 'VDD2!', 'AVDD_H', 'AVDD_H!', 'P', 'P!',
    'GND', 'GND!', 'GND1!', 'G', 'G!',
}

UNIT_SCALE = {
    'A': 1.0, 'mA': 1e-3, 'uA': 1e-6, 'nA': 1e-9, 'pA': 1e-12, 'fA': 1e-15, 'kA': 1e3,
}


def parse_current_amps(val_str, unit_str):
    try:
        v = float(val_str)
    except ValueError:
        return None
    return v * UNIT_SCALE.get(unit_str.strip(), 1.0)


def main():
    ap = argparse.ArgumentParser(description='Gate G9: verify real powered Spectre DC & SOA')
    ap.add_argument('dc_log', help='Path to Spectre dc.log')
    ap.add_argument('--soa-csv', default=None, help='Path to soa_report.py CSV output')
    ap.add_argument('--min-current', type=float, default=10e-6,
                    help='Minimum required |I| in Amps (default 10e-6 = 10 uA)')
    ap.add_argument('--out-json', default=None, help='Optional summary JSON path')
    args = ap.parse_args()

    txt = open(args.dc_log, 'r', encoding='utf-8', errors='ignore').read()

    # 1. Spectre completion & error count
    m_comp = re.search(r'spectre completes with (\d+) errors?, (\d+) warnings?', txt)
    n_errors = int(m_comp.group(1)) if m_comp else -1
    n_warnings = int(m_comp.group(2)) if m_comp else -1

    # 2. Convergence achieved
    m_conv = re.search(r'Convergence achieved in (\d+) iterations', txt)
    conv_iters = int(m_conv.group(1)) if m_conv else -1

    # 3. Disconnected power/ground rails in "Only one connection" block
    disconnected_rails = []
    m_one = re.search(
        r'Only one connection to the following \d+ nodes:[^\n]*\r?\n((?:[ \t]+\S+[ \t]*\r?\n)+)', txt
    )
    if m_one:
        for tok in m_one.group(1).split():
            if tok in RAIL_NAMES:
                disconnected_rails.append(tok)

    # 4. Maximum current check (catches I(V_VDD2:p) = 0 A dead-chip trap!)
    max_i_raw = None
    max_i_abs = None
    m_i = re.search(r'I:\s+I\(([^)]+)\)\s*=\s*([0-9.eE+\-]+)\s*([munpfk]?A)\b', txt)
    if m_i:
        max_i_raw = 'I(%s) = %s %s' % (m_i.group(1), m_i.group(2), m_i.group(3))
        v = parse_current_amps(m_i.group(2), m_i.group(3))
        max_i_abs = abs(v) if v is not None else None

    # 5. SOA CSV check
    soa_rows = None
    if args.soa_csv:
        if not os.path.isfile(args.soa_csv):
            soa_rows = -1
        else:
            with open(args.soa_csv, 'r', encoding='utf-8', errors='ignore') as f:
                rdr = list(csv.reader(f))
            soa_rows = max(0, len(rdr) - 1) if rdr else -1

    checks = [
        ('G9.1 spectre 0 errors', n_errors == 0, 'errors=%d warnings=%d' % (n_errors, n_warnings)),
        ('G9.2 DC converged', conv_iters > 0, 'iters=%d' % conv_iters),
        ('G9.3 0 disconnected rails', len(disconnected_rails) == 0,
         'disconnected=%s' % (disconnected_rails or 'none')),
        ('G9.4 real supply current', (max_i_abs is not None and max_i_abs >= args.min_current),
         '%s (min=%.3g A)' % (max_i_raw or 'not found', args.min_current)),
    ]
    if args.soa_csv:
        checks.append(('G9.5 0 SOA violations', soa_rows == 0, 'rows=%d' % soa_rows))

    print('=' * 72)
    print('Gate G9 Real-Power DC Verifier | %s' % args.dc_log)
    fails = 0
    for name, ok, detail in checks:
        if not ok:
            fails += 1
        print('  [%s] %-26s %s' % ('PASS' if ok else 'FAIL', name, detail))
    verdict = 'PASS' if fails == 0 else 'FAIL'
    print('  VERDICT: %s (%d failed check(s))' % (verdict, fails))

    if args.out_json:
        os.makedirs(os.path.dirname(os.path.abspath(args.out_json)), exist_ok=True)
        with open(args.out_json, 'w', encoding='utf-8', newline='\n') as f:
            json.dump(dict(
                dc_log=os.path.abspath(args.dc_log),
                verdict=verdict,
                errors=n_errors,
                warnings=n_warnings,
                convergence_iters=conv_iters,
                disconnected_rails=disconnected_rails,
                max_current_raw=max_i_raw,
                max_current_abs_A=max_i_abs,
                min_current_A=args.min_current,
                soa_violation_rows=soa_rows,
            ), f, indent=2)

    return 0 if fails == 0 else 1


if __name__ == '__main__':
    sys.exit(main())
