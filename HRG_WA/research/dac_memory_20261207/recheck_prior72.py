"""只在临时副本执行第70、71号既有程序，比较重算与仓库记分板，避免改写历史证据。"""
from pathlib import Path
import argparse
import hashlib
import json
import subprocess
import sys
import tempfile
import shutil

HERE=Path(__file__).resolve().parent


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project",type=Path,default=HERE.parents[1])
    root=ap.parse_args().project.resolve()
    results=[]
    for k,folder in ((70,"dac_inl_cal_20261207"),(71,"dac_dyn_rtl_20261207")):
        source=root/"research"/folder
        with tempfile.TemporaryDirectory(prefix="check72_") as d:
            tmp=Path(d)
            name=f"timing{k}_score.json"
            for f in source.iterdir():
                if f.name!=name and f.suffix in (".bin",".json",".py"):
                    shutil.copyfile(f,tmp/f.name)
            subprocess.run([sys.executable,"-B",str(tmp/f"check_timing{k}.py"),"--project",str(root)],check=True)
            actual=(tmp/name).read_bytes()
            original=(source/name).read_bytes()
            assert json.loads(actual)==json.loads(original),k
            results.append(dict(experiment=k,score_match=True,byte_match=actual==original,
                                sha256=hashlib.sha256(original).hexdigest()))
    print(results)
    (HERE/"timing72_prior.json").write_text(json.dumps(results)+"\n",encoding="utf-8",newline="\n")


if __name__=="__main__":
    main()
