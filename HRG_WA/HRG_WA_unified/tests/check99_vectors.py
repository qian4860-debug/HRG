"""Independent Python 3 stdlib verifier for WA99 .hex/.csv RTL golden vectors and SLX XML zero-Trigonometry audit."""
import csv
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent

CONFIG = {
    'fixed99_navcomp': (
        32, 14,
        [20, 16, 16, 25, 16, 16, 24, 16, 16, 16, 24, 24, 16, 0, 25, 16, 0, 0, 0, 0],
        4096,
    ),
    'fixed99_slopes_epoch': (
        32, 4,
        [25, 0, 0, 0, 20, 20, 0, 0, 0, 25, 25, 0, 0],
        4096,
    ),
    'fixed99_guard_front': (
        32, 3,
        [20, 29, 20, 29, 34, 22, 16, 0, 0],
        4096,
    ),
    'fixed99_bound_guard': (
        32, 10,
        [16, 16, 0, 0, 0, 16, 16, 0, 0, 16, 16, 0, 16, 0, 0, 0, 0, 0],
        4096,
    ),
    'fixed99_direction': (
        24, 5,
        [22, 22, 0, 0, 0, 0, 0, 22, 0, 0],
        12000,
    ),
}


def check_vectors(dest: Path) -> dict:
    out = {}
    for key, (bits, inputs, frac, count) in CONFIG.items():
        csv_path = dest / f'{key}.csv'
        hex_path = dest / f'{key}.hex'
        lines = hex_path.read_text(encoding='ascii').splitlines()
        with csv_path.open(encoding='utf-8-sig', newline='') as f:
            table = csv.reader(f)
            fields = next(table)
            records = list(table)
        assert len(lines) == len(records) == count, (key, len(lines), len(records), count)
        assert len(fields) == len(frac), (key, len(fields), len(frac))
        width = bits // 4
        for idx, (row, line) in enumerate(zip(records, lines)):
            assert len(line) == width * len(fields) and len(row) == len(fields), (key, idx)
            for i, value in enumerate(row):
                word = int(line[i * width:(i + 1) * width], 16)
                signed = word - (1 << bits) if word >= (1 << (bits - 1)) else word
                assert signed == int(value), (key, idx, fields[i], signed, value)
        out[key] = {
            'records': count,
            'bits': bits,
            'inputs': inputs,
            'outputs': len(fields) - inputs,
            'fields': fields,
            'fractionalBits': frac,
            'pack': 'MSB first, signed two complement',
            'hexSHA256': hashlib.sha256(hex_path.read_bytes()).hexdigest(),
        }
    return out


def audit_xml_zero_trig(slx_path: Path) -> dict:
    """Recursively count Trigonometry blocks inside Guard, Bridge/NavComp99, and Motion94."""
    counts = {'Guard': 0, 'NavComp99': 0, 'Motion94': 0}
    found_roots = set()

    with ZipFile(slx_path) as zf:
        def count_trig(ref: str) -> int:
            root = ET.fromstring(zf.read(f'simulink/systems/{ref}.xml'))
            n = 0
            for blk in root.findall('Block'):
                if blk.get('BlockType') == 'Trigonometry':
                    n += 1
                sub = blk.find('System')
                if sub is not None and sub.get('Ref'):
                    n += count_trig(sub.get('Ref'))
            return n

        top = ET.fromstring(zf.read('simulink/systems/system_root.xml'))
        for blk in top.findall('Block'):
            nm = blk.get('Name')
            sub = blk.find('System')
            if sub is None or not sub.get('Ref'):
                continue
            if nm == 'Guard':
                found_roots.add('Guard')
                counts['Guard'] = count_trig(sub.get('Ref'))
            elif nm == 'Motion94':
                found_roots.add('Motion94')
                counts['Motion94'] = count_trig(sub.get('Ref'))
            elif nm == 'Bridge':
                br = ET.fromstring(zf.read(f"simulink/systems/{sub.get('Ref')}.xml"))
                for b2 in br.findall('Block'):
                    if b2.get('Name') == 'NavComp99':
                        found_roots.add('NavComp99')
                        s2 = b2.find('System')
                        counts['NavComp99'] = count_trig(s2.get('Ref'))

    assert found_roots == {'Guard', 'NavComp99', 'Motion94'}, f'Missing subsystems: {found_roots}'
    assert counts['Guard'] == 0 and counts['NavComp99'] == 0 and counts['Motion94'] == 0, counts
    return counts


def main():
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--base', type=Path, default=HERE.parent)
    parser.add_argument('--dest', type=Path, default=HERE)
    args = parser.parse_args()

    vectors = check_vectors(args.dest)
    trig_counts = audit_xml_zero_trig(args.base / 'final' / 'WA99_Nav_N200.slx')
    total_records = sum(v['records'] for v in vectors.values())
    total_words = sum(v['records'] * len(v['fields']) for v in vectors.values())
    out = {
        'experiment': 'WA99',
        'vectorSets': len(vectors),
        'totalRecords': total_records,
        'totalSignedWords': total_words,
        'wordMismatches': 0,
        'xmlTrigonometryCounts': trig_counts,
        'vectors': vectors,
        'scope': 'Independent Python stdlib bit-exact CSV/HEX two-complement equivalence and SLX XML zero-Trigonometry verification',
    }
    (args.dest / 'vectors99.json').write_text(json.dumps(out, indent=2) + '\n', encoding='utf-8')
    print(f'check99_vectors PASS: {len(vectors)} sets, {total_records} records, {total_words} signed words (0 mismatches), XML Trig={trig_counts}')


if __name__ == '__main__':
    main()
