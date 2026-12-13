"""全工程端口审计。独立扫描磁盘 SLX 及 MATLAB 构建入口，再逐文件关联 R2025a 的编译报告。
静态检查不冒充重新编译，文件改变后应重新运行所属的仿真并更新证据。
"""
from pathlib import Path
import argparse
import collections
import hashlib
import json
import re
import zipfile

BANNED = set("""BusCreator BusSelector BusAssignment BusToVector BusElementIn BusElementOut
Mux Demux Selector Concatenate VectorConcatenate MatrixConcatenate Reshape MATLABFcn
InterpretedMATLABFcn""".split())
STAGING = {'wl_build.m', 'wl_build_envelope.m', 'w7_build.m', 'w7_envelope.m',
           'w8_build.m', 'wz_build.m', 'w9_build_envelope.m', 'w9_build_bias.m'}

def read(file):
    return json.loads(file.read_bytes())

def audit(root):
    app=root/'HRG_WA_simulink'
    research=root/'research'/'scalar_audit_20261213'
    proof={}
    def record(name, file, ports):
        assert name not in proof and ports>0, name
        proof[name]=(file.relative_to(root).as_posix(),ports)
    f=app/'tests/check_wa82_ports.json'
    assert read(f)['passed']
    for name, item in read(f)['models'].items():
        assert item['passed'] and not (item['non_scalar'] or item['bus_ports'] or item['forbidden_blocks'])
        record(name,f,item['ports'])
    f=research/'native58.json'
    for v in read(f)['reports']:
        assert v['passed'] and v['normalized']<=1e-7
        record(Path(v['model']).stem,f,v['ports'])
    f=research/'tdm_residual_serial.json'
    assert read(f)['passed']
    record(read(f)['model'],f,read(f)['ports'])
    for f in (root/'research').glob('*/evidence/scalar82/simulink_scoreboard.json'):
        v=read(f)['audit']
        assert v['non_scalar']==0
        [model]=list(f.parents[2].rglob('*.slx'))
        record(model.stem,f,v['scalar_ports'])
    for f in [app/'evidence/wa82/layers.json',app/'piezo_v10/evidence/scalar82.json']:
        for k,v in read(f).items():
            if k=='matlab':continue
            assert v['passed'] and not v.get('non_scalar',0) and not v.get('forbidden',0),k
            record(k,f,v['ports'])
    libraries={'hrg_wa_v10_2_modules','hrg_wa_v10_2_cn_modules'}
    models=[];seen=set()
    for path in sorted(root.rglob('*.slx'),key=lambda p:p.relative_to(root).as_posix()):
        if 'slprj' in path.parts or '_work' in path.parts:continue
        assert path.stem not in seen,path
        seen.add(path.stem)
        blocks=collections.Counter()
        with zipfile.ZipFile(path) as z:
            for name in z.namelist():
                if name.startswith('simulink/systems/') and name.endswith('.xml'):
                    blocks.update(t.decode() for t in re.findall(br'<Block\b[^>]*?BlockType="([^"]+)"',z.read(name)))
        assert blocks and not BANNED.intersection(blocks),(path, BANNED.intersection(blocks))
        if path.stem in libraries:
            source='linked library / piezo_v10';ports=None
        else:
            source,ports=proof[path.stem]
        models.append(dict(file=path.relative_to(root).as_posix(),sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                           xml_blocks=sum(blocks.values()),scalar_ports=ports,report=source,
                           level2=blocks['M-S-Function'],tags=blocks['From']+blocks['Goto']))
    assert seen==set(proof)|libraries,sorted((set(proof)|libraries)^seen)
    # 旧系列在生成过程中短暂利用 Simulink 编译获得各端口宽度。只有明确终结成标量图的生成器可这样做。
    stages=[]
    for f in sorted(root.rglob('*.m')):
        if 'slprj' in f.parts or '_work' in f.parts:continue
        s=f.read_text(encoding='utf-8-sig',errors='replace')
        if re.search(r"(?:simulink/Signal Routing/|built-in/)(?:Mux|Demux|Bus Creator|Bus Selector|MATLABFcn)['\"]",s):
            assert f.name in STAGING and 'wl82_finalize(name)' in s,f
            stages.append(f.relative_to(root).as_posix())
    tests=read(app/'evidence/wa82/validation_results.json')
    assert tests['pass'] and all(x['pass'] for x in tests['tests'])
    assert all(x['passed'] for x in read(app/'evidence/wa82/rebuild.json').values())
    window=read(app/'readout/evidence/window82.json')
    assert window['slx_sha256']==hashlib.sha256((app/'readout/hrg_wa82_readout.slx').read_bytes()).hexdigest()
    assert window['exact_discrete_mismatches']==0 and window['late_sample_leak']==0
    return dict(slx=len(models),compiled_models=len(proof),linked_libraries=len(libraries),
                compiled_ports=sum(p for _,p in proof.values()),forbidden_xml_blocks=0,
                level2_files=sum(m['level2']>0 for m in models),scalar_tag_files=sum(m['tags']>0 for m in models),
                main_tests=len(tests['tests']),transient_builders=stages,models=models)

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[2])
    p.add_argument('--write',type=Path,help='保存本次清单。如未指定，将逐项核对已提交的清单。')
    opts=p.parse_args();result=audit(opts.root)
    if opts.write:
        opts.write.parent.mkdir(exist_ok=True,parents=True)
        opts.write.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n',encoding='utf-8',newline='\n')
    else:
        assert result==read(opts.root/'research/scalar_audit_20261213/project.json'),'磁盘文件或报告发生变化'
    print({k:v for k,v in result.items() if k!='models'})
