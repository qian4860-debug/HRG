"""Independent file and scalar connectivity checks. Python 3, stdlib only."""
import csv
import hashlib
import json
from pathlib import Path
import xml.etree.ElementTree as ET
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent
CONFIG = {
    'control95': (32, 4, [22]*4 + [24]*4 + [22]*2 + [24]*3, 4096),
    'fixed95_direction': (24, 5, [22,22,0,0,0,0,0,22], 12000),
    'fixed95_dac': (24, 2, [24,0,0,22], 8000),
    'fixed95_pilot': (24, 10, [23]*8 + [16,0,8,8,16,9,9,0,0,0], 400),
    'fixed95_readout': (24, 8, [19,19,22,22,23,23,0,0,22,22]+[23]*8, 2401),
}


def check_vectors(dest):
    out = {}
    for key, (bits, inputs, frac, count) in CONFIG.items():
        csv_path = dest / (key + '.csv')
        hex_path = dest / (key + '.hex')
        lines = hex_path.read_text(encoding='ascii').splitlines()
        with csv_path.open(encoding='utf-8-sig', newline='') as f:
            table = csv.reader(f)
            fields = next(table)
            records = list(table)
        assert len(lines) == len(records) == count and len(fields) == len(frac), key
        width = bits // 4
        for index, (row, line) in enumerate(zip(records, lines)):
            assert len(line) == width * len(fields) and len(row) == len(fields)
            for i, value in enumerate(row):
                word = int(line[i*width:(i+1)*width], 16)
                signed = word - (1 << bits) if word >= 1 << (bits-1) else word
                assert signed == int(value), (key, index, fields[i])
        out[key] = dict(records=count, bits=bits, inputs=inputs, fields=fields,
                        fractionalBits=frac, pack='MSB first, signed two complement',
                        hexSHA256=hashlib.sha256(hex_path.read_bytes()).hexdigest())
    return out


def connections(model):
    # Compare actual source/destination tuples, including fanout, ignoring SIDs.
    targets = {'Motion94','ColdStartup_PRL','MainPilot94','MainPilotDemod',
               'DACx','DACy','AllPassA','AllPassB','EqualizeA','EqualizeB'}
    found = set()
    links = set()
    with ZipFile(model) as archive:
        def visit(ref, path):
            root = ET.fromstring(archive.read('simulink/systems/'+ref+'.xml'))
            by_id = {b.get('SID'): b.get('Name') for b in root.findall('Block')}
            def port(s):
                a, b = s.split('#')
                return by_id[a], b
            found.update(targets.intersection(by_id.values()))
            for line in root.findall('Line'):
                src = line.find("P[@Name='Src']")
                if src is None:
                    continue
                a, i = port(src.text)
                for dst in line.findall(".//P[@Name='Dst']"):
                    b, j = port(dst.text)
                    if a in targets or b in targets:
                        links.add((path, a, i, b, j))
            for b in root.findall('Block'):
                if b.get('Name') in {'Carrier','Drive','Acquisition','ThermalEQ'}:
                    visit(b.find('System').get('Ref'), path + '/' + b.get('Name'))
        visit('system_root', '')
    assert found == targets and len(links) >= 70
    return links


def main():
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument('--base', type=Path, default=HERE.parent)
    parser.add_argument('--dest', type=Path, default=HERE)
    args = parser.parse_args()
    ref = connections(args.base/'final/WA94_Nav_N200.slx')
    models = {}
    for name in ('WA95_Fixed_Nav_N200', 'WA95_FixedCIC_Nav_N200'):
        edges = connections(HERE.parent/'final'/(name+'.slx'))
        assert ref == edges, (ref-edges, edges-ref)
        models[name] = len(edges)
    out = dict(vectors=check_vectors(args.dest), nativeParentConnections=models,
               comparedTo='WA94_Nav_N200', codeDifferences=0,
               scope='CSV/HEX signed word equivalence and scalar parent wiring only')
    (args.dest/'vectors95.json').write_text(json.dumps(out, indent=2)+'\n', encoding='utf-8')
    print(models, 'vector records', sum(v['records'] for v in out['vectors'].values()))


if __name__ == '__main__':
    main()
