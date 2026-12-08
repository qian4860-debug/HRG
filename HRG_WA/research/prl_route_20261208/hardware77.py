"""解析 Vivado 批处理证据，输出可复核摘要。只保留统计与内部路径，去除本机目录与主机名。"""
import re,sys,json,hashlib
from pathlib import Path
here=Path(__file__).resolve().parent
route,bram=map(Path,sys.argv[1:3])
def read(folder,name):
    return (folder/name).read_text(encoding='utf-8',errors='replace')
def first(pattern,text):
    m=re.search(pattern,text,re.M)
    assert m,pattern
    return m[1].strip()
def util(folder,prefix):
    u=read(folder,prefix+'_util.rpt')
    v=read(folder,prefix+'_timing.rpt')
    keys={'lut':r'Slice LUTs\*?','ff':'Slice Registers','lut_mem':'LUT as Memory','bram':'Block RAM Tile','dsp':'DSPs'}
    data={k:float(first(r'\|\s*'+s+r'\s*\|\s*([\d.]+)',u)) for k,s in keys.items()}
    nums=first(r'WNS\(ns\).*\n[- ]+\n([ .\d-]+)',v).split()
    for j,key in enumerate(['setup_ns','tns_ns','setup_fails','setup_total','hold_ns','ths_ns','hold_fails','hold_total','pulse_ns']):
        data[key]=float(nums[j])
    return data
def main():
    status=read(route,'route_status.rpt')
    drc=read(route,'route_drc.rpt')
    coverage=read(route,'coverage.rpt')
    power=read(route,'power.rpt')
    match=first(r'^(BRAM77_PASS .+)',read(bram,'test77.log'))
    assert 'OOC77_REPORTS_DONE' in read(route,'vivado.log') and 'samples=40194' in match
    out=dict(device='xc7a100tcsg324-1',scope='OOC, clk only, no board IO or fixed clock buffer, vectorless power',
             version=first(r'Tool Version\s*:\s*(.+)',drc),period_ns=183.824,
             synthesis=util(route,'synth'),routed=util(route,'route'),bram_only_synth=util(bram,'bram'),
             bram_period_ns=61.274,bram_test=match,paths=read(route,'slack.txt').splitlines(),
             route_status=status.strip().splitlines(),warnings=re.findall(r'^\| ([A-Z]+-\d+)\s*\| Warning\s*\| ([^|]+?)\s*\|\s+(\d+)',drc,re.M),
             checks=int(first(r'Checks found:\s*(\d+)',drc)),coverage=[s.strip() for s in coverage.splitlines() if 'There are' in s],
             power_summary=[s.strip() for s in power.splitlines() if any(k in s for k in
                ['Total On-Chip Power (W)','Dynamic (W)','Device Static (W)','Confidence Level ']) and '|' in s],
             hierarchy=[s.strip() for s in read(route,'route_hier.rpt').splitlines() if s.startswith('|') and ':' not in s],
             rtl_sha256={f.name:hashlib.sha256(f.read_bytes().replace(b'\r\n',b'\n')).hexdigest() for f in list(route.glob('hrg_*.v'))+list(bram.glob('*bram.v'))})
    assert not re.search(r'\|\s*(Critical Warning|Error)\s*\|',drc,re.I)
    assert int(first(r'of nets with routing errors\.+\s*:\s*(\d+)',status))==0
    assert out['warnings'] and out['bram_only_synth']['bram']==4 and out['bram_only_synth']['lut_mem']==0
    print(out['routed'],out['bram_only_synth'])
    (here/'timing77_hw.json').write_text(json.dumps(out,indent=2)+'\n',encoding='utf-8',newline='\n')
if __name__=='__main__':main()
