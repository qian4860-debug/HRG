"""第77号复核。临时副本运行第74–76号三套评分器，保留原始归档不变。"""
from pathlib import Path
import hashlib, json, tempfile, subprocess, sys, shutil

here=Path(__file__).resolve().parent
research=Path(sys.argv[1]) if len(sys.argv)>1 else here.parent
folders=['dac_drive_trace_20261202','split_tracking_20261207','obs_split_comp_20261208',
         'ramp_full_rtl_20261208','prl_serial_soc_20261208']
def digest(p):
    return hashlib.sha256(p.read_bytes().replace(b'\r\n',b'\n')).hexdigest()
with tempfile.TemporaryDirectory() as temp:
    root=Path(temp)
    for name in folders:
        dst=root/name
        dst.mkdir()
        for f in (research/name).iterdir():
            if f.is_file() and (f.suffix in {'.json','.py'} or (f.suffix=='.bin' and name!=folders[0])):
                shutil.copyfile(f,dst/f.name)
    # 第74至76号历史实验仅提交了部分原始波形。在临时副本复跑前按历史评分器记录的哈希检查。
    for i,folder in enumerate(folders[2:],74):
        meta=json.loads((root/folder/f'timing{i}_score.json').read_bytes())
        for name,sha in meta['sha256'].items():
            f=root/folder/name
            if not f.exists():
                raise FileNotFoundError(f'{f.name}: run timing{i}_sweep in MATLAB first')
            assert hashlib.sha256(f.read_bytes()).hexdigest()==sha,name
    results={}
    for i,folder in enumerate(folders[2:],74):
        d=root/folder
        files={74:['fit','score','attrib_score','fault_dphi','stress_mirror'],75:['score'],76:['fit','score']}[i]
        # 先移除临时副本中的期望输出，避免把原位文件当成复算结果。
        targets=[f'timing{i}_{s}.json' for s in files]
        for f in targets:
            (d/f).unlink()
        proc=subprocess.run([sys.executable,'-B','-X','utf8',str(d/f'check_timing{i}.py')],cwd=d,
                            stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
        if proc.returncode:
            print(proc.stdout.decode('utf-8','replace')[-1200:])
            proc.check_returncode()
        for f in targets:
            archive=research/folder/f
            results[f]=dict(recomputed=digest(d/f),original=digest(archive),equal=json.loads((d/f).read_bytes())==json.loads(archive.read_bytes()))
            print(f,results[f]['equal'],flush=True)
(here/'timing77_prior.json').write_text(json.dumps(results,indent=2)+'\n',encoding='utf-8',newline='\n')
assert all(v['equal'] for v in results.values())
