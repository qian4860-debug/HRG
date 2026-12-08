#!/usr/bin/env python3
"""tb_fft.py -- Pure Python 3 stdlib (NO numpy) coherent ADC FFT & SNDR/SFDR/ENOB analyzer.

Reads CSV output from va_sar11_backend.va (`comb_14b`) or va_adc_capture.va (`vres_diff_V`),
performs exact radix-2 Cooley-Tukey FFT (with optional Hann or rectangular window), and
computes SNDR, SNR, SFDR, THD, ENOB, HD2, HD3, DC offset, and JSON PASS/FAIL gate report.
"""
import argparse
import cmath
import csv
import json
import math
import os
import sys


def bit_reverse_indices(n):
    bits = n.bit_length() - 1
    out = [0] * n
    for i in range(n):
        r = 0
        x = i
        for _ in range(bits):
            r = (r << 1) | (x & 1)
            x >>= 1
        out[i] = r
    return out


def fft_radix2(samples):
    """Iterative radix-2 Cooley-Tukey FFT on power-of-2 real/complex list."""
    n = len(samples)
    if n == 0 or (n & (n - 1)) != 0:
        raise ValueError('FFT length must be a power of 2, got %d' % n)
    rev = bit_reverse_indices(n)
    a = [complex(samples[rev[i]], 0.0) for i in range(n)]
    size = 2
    while size <= n:
        half = size // 2
        ang = -2.0 * math.pi / size
        w_step = complex(math.cos(ang), math.sin(ang))
        for start in range(0, n, size):
            w = complex(1.0, 0.0)
            for k in range(half):
                u = a[start + k]
                v = a[start + k + half] * w
                a[start + k] = u + v
                a[start + k + half] = u - v
                w *= w_step
        size *= 2
    return a


def alias_bin(harm_bin, n):
    """Fold harmonic bin index into [0, n//2]."""
    b = harm_bin % n
    if b > n // 2:
        b = n - b
    return b


def analyze(vals, window='rect', min_enob=11.0, min_sfdr=78.0):
    n_avail = len(vals)
    # Trim to largest power of 2 <= n_avail
    n = 1
    while (n * 2) <= n_avail:
        n *= 2
    if n < 16:
        raise ValueError('Need at least 16 samples, got %d' % n_avail)
    x = vals[-n:]
    mean_v = sum(x) / float(n)
    x0 = [v - mean_v for v in x]

    if window == 'hann':
        w = [0.5 * (1.0 - math.cos(2.0 * math.pi * i / float(n))) for i in range(n)]
        leak_r = 2
    else:
        w = [1.0] * n
        leak_r = 0

    xw = [x0[i] * w[i] for i in range(n)]
    spec = fft_radix2(xw)
    half = n // 2
    pwr = [(spec[k].real * spec[k].real + spec[k].imag * spec[k].imag) for k in range(half + 1)]
    # Single-sided power scaling (exclude DC bin 0)
    pwr[0] = 0.0
    for k in range(1, half):
        pwr[k] *= 2.0

    # Fundamental bin (max power in 1..half-1)
    k_sig = max(range(1, half), key=lambda k: pwr[k])
    sig_bins = set(range(max(1, k_sig - leak_r), min(half, k_sig + leak_r) + 1))
    p_sig = sum(pwr[k] for k in sig_bins)

    # Harmonics 2..10
    harm_bins = {}
    all_harm_idx = set()
    for h in range(2, 11):
        kh = alias_bin(h * k_sig, n)
        if kh == 0 or kh in sig_bins:
            continue
        hset = set(range(max(1, kh - leak_r), min(half, kh + leak_r) + 1)) - sig_bins
        harm_bins[h] = sum(pwr[k] for k in hset)
        all_harm_idx |= hset

    p_dist = sum(pwr[k] for k in all_harm_idx)
    p_noise_dist = sum(pwr[k] for k in range(1, half + 1) if k not in sig_bins)
    p_noise = max(1e-30, p_noise_dist - p_dist)

    # SFDR: highest non-signal spur
    spur_bins = [k for k in range(1, half + 1) if k not in sig_bins]
    k_spur = max(spur_bins, key=lambda k: pwr[k]) if spur_bins else 1
    p_spur = max(1e-30, pwr[k_spur])

    eps = 1e-30
    sndr = 10.0 * math.log10(max(p_sig, eps) / max(p_noise_dist, eps))
    snr  = 10.0 * math.log10(max(p_sig, eps) / max(p_noise, eps))
    thd  = 10.0 * math.log10(max(p_dist, eps) / max(p_sig, eps)) if p_dist > 0 else -200.0
    sfdr = 10.0 * math.log10(max(p_sig, eps) / p_spur)
    enob = (sndr - 1.76) / 6.02
    hd2  = 10.0 * math.log10(max(harm_bins.get(2, eps), eps) / max(p_sig, eps))
    hd3  = 10.0 * math.log10(max(harm_bins.get(3, eps), eps) / max(p_sig, eps))

    passed = (enob >= min_enob) and (sfdr >= min_sfdr)
    return {
        'n_fft': n,
        'n_samples_raw': n_avail,
        'window': window,
        'dc_mean': round(mean_v, 6),
        'fund_bin': k_sig,
        'max_spur_bin': k_spur,
        'SNDR_dB': round(sndr, 3),
        'SNR_dB': round(snr, 3),
        'SFDR_dB': round(sfdr, 3),
        'THD_dB': round(thd, 3),
        'HD2_dBc': round(hd2, 3),
        'HD3_dBc': round(hd3, 3),
        'ENOB_bit': round(enob, 3),
        'gate_min_enob': min_enob,
        'gate_min_sfdr': min_sfdr,
        'PASS': passed,
    }


def main():
    ap = argparse.ArgumentParser(description='Pure-Python coherent FFT analyzer for Verilog-A ADC CSV')
    ap.add_argument('csv_path', help='Input CSV file (from va_sar11_backend.va or va_adc_capture.va)')
    ap.add_argument('--col', default='comb_14b', help='CSV column name to analyze (default: comb_14b)')
    ap.add_argument('--window', choices=['rect', 'hann'], default='rect')
    ap.add_argument('--min-enob', type=float, default=11.0)
    ap.add_argument('--min-sfdr', type=float, default=78.0)
    ap.add_argument('--json-out', help='Optional JSON summary path')
    args = ap.parse_args()

    vals = []
    with open(args.csv_path, 'r', encoding='utf-8') as f:
        rdr = csv.DictReader(f)
        if args.col not in (rdr.fieldnames or []):
            sys.stderr.write('ERROR: column %s not in %s\n' % (args.col, rdr.fieldnames))
            sys.exit(2)
        for row in rdr:
            vals.append(float(row[args.col]))

    res = analyze(vals, window=args.window, min_enob=args.min_enob, min_sfdr=args.min_sfdr)
    res['csv'] = os.path.abspath(args.csv_path)
    res['column'] = args.col

    if args.json_out:
        os.makedirs(os.path.dirname(os.path.abspath(args.json_out)), exist_ok=True)
        with open(args.json_out, 'w', encoding='utf-8', newline='\n') as f:
            json.dump(res, f, indent=2)
            f.write('\n')

    print('tb_fft [%s] N=%d bin=%d | SNDR=%.2f dB SNR=%.2f dB SFDR=%.2f dB THD=%.2f dB ENOB=%.2f b | %s' % (
        args.col, res['n_fft'], res['fund_bin'], res['SNDR_dB'], res['SNR_dB'],
        res['SFDR_dB'], res['THD_dB'], res['ENOB_bit'], 'PASS' if res['PASS'] else 'FAIL'))
    sys.exit(0 if res['PASS'] else 1)


if __name__ == '__main__':
    main()
