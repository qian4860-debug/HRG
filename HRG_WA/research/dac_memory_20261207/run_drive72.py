"""第72号 xsim 整机和旧版回归。读取工程导出的原始参考，独立整数复算全部有效拍。"""
import argparse
import json
import re
import shutil
import subprocess
import tempfile
from pathlib import Path
import numpy as np

HERE=Path(__file__).resolve().parent
RTL=HERE.parents[1]/"HRG_WA_simulink/piezo_v10/five_electrode_20261110/rtl"
PRIOR=HERE.parent/"dac_dyn_rtl_20261207"


def verify(trace,lut,taps,cfg):
    # X/Y各自保留两级量化误差。帧内电平历史归零，跨帧校正仅从末码估计。
    assert trace.shape==(8000,9) and lut.shape==(4096,2) and taps.shape==(800,2)
    results=[]
    for ch in (0,1):
        gr,gf,ir,jf,gl=cfg[ch::2]
        h=g=prev=hits=peak=0
        for i,row in enumerate(trace.tolist()):
            k=i%800
            if k==0:
                y=last=0
            assert row[0]==(i//800)*3200+k
            corr=(prev*int(taps[k,ch])+2048)//4096
            assert corr==row[3+ch],(i,ch,corr,row)
            hits+=int(corr!=0)
            v=row[1+ch]
            assert -8388608<=v<=8384512
            w=v-corr+2*h-(h>>14)-(h>>20)-g
            pred=w+((w-y)*(ir if w>=y else jf)//4096)
            q0=min(2047,max(-2048,(pred+2048)//4096))
            q=(pred-int(lut[q0+2048,ch])+2048)//4096
            assert -2048<=q<=2047
            level=q*4096+int(lut[q+2048,ch])
            eff=level-(level-y)*(gr if level>=y else gf)//4096
            if q//64!=last//64:
                eff+=gl if q>last else -gl
            g,h=h,w-eff
            peak=max(peak,abs(h))
            assert (q,h)==(row[5+ch],row[7+ch]),(i,ch,q,h,row)
            y,last=level,q
            if k==799:
                prev=q
        results.append(dict(axis=ch,corrected_ticks=hits,peak_state=peak))
    assert sum(r["corrected_ticks"] for r in results)>0
    return results


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--bin",type=Path,default=Path("G:/vivado/xilinx/2025.1/Vivado/bin"))
    ap.add_argument("--vectors",type=Path,required=True,help="five_rtl_vectors 导出的连续与分时样本")
    ap.add_argument("--ref",type=Path,help="在暂存目录运行时指定第71号和原数字核依赖")
    ap.add_argument("--stage",type=Path,help="待测RTL所在目录")
    opts=ap.parse_args()
    prior=opts.ref or PRIOR
    ctl=json.loads((prior/"rtl_cfg_q12.json").read_text(encoding="utf-8-sig"))
    scalars=[int(v) for key in ("gamma_rise_q12","gamma_fall_q12","ginv_rise_q12","ginv_fall_q12","glitch_q12")
             for v in ctl[key]]
    taps=np.asarray(json.loads((HERE/"timing72_probe1.json").read_text())["tap_q24"],dtype=int)
    with tempfile.TemporaryDirectory(prefix="drive72_") as tmp:
        wd=Path(tmp)
        for name in ("hrg_five_math.vh","hrg_five_analog_plant.sv","hrg_dac_def12_q12.v","hrg_def12_drive.v",
                     "hrg_five_digital.v","tb_hrg_five_digital.sv"):
            source=opts.stage/name if opts.stage and (opts.stage/name).exists() else (opts.ref or RTL)/name
            shutil.copyfile(source,wd/name)
        for name in ("continuous.vec","continuous.cfg","tdm_shared.cfg","tdm_shared.plant","tdm_shared.vec"):
            shutil.copyfile(opts.vectors/name,wd/name)
        shutil.copyfile(prior/"rtl_lut_q12.txt",wd/"rtl_lut_q12.txt")
        shutil.copyfile(HERE/"tb_drive72.sv",wd/"tb_drive72.sv")
        np.savetxt(wd/"taps.txt",taps,fmt="%d")
        (wd/"dynamic.txt").write_text(" ".join(map(str,scalars))+"\n",encoding="ascii")
        def run(tool,*args):
            # xsim偶尔以0退出但日志包含fatal，必须再检查具体的完成标志。
            cp=subprocess.run(["cmd","/c",str(opts.bin/(tool+".bat")),*args],cwd=wd,
                              capture_output=True,text=True,errors="replace")
            log=cp.stdout+cp.stderr
            if cp.returncode or "Fatal:" in log or "ERROR:" in log:
                print(log[-2600:])
                raise RuntimeError(tool)
            return log
        run("xvlog","hrg_dac_def12_q12.v","hrg_def12_drive.v","hrg_five_digital.v")
        # 用显式顶层传参，避免Windows批处理将等号拆成两个独立参数。
        (wd/"legacy72.sv").write_text("`timescale 1ns/1ps\nmodule old0; tb_hrg_five_digital #(.TDM(0)) t(); endmodule\n"
                                      "module old1; tb_hrg_five_digital #(.TDM(1)) t(); endmodule\n",encoding="ascii")
        run("xvlog","--sv","hrg_five_analog_plant.sv","tb_drive72.sv","tb_hrg_five_digital.sv","legacy72.sv")
        # 旧机电模型没有延时语句，显式补充与数字核一致的默认仿真单位。
        run("xelab","tb_drive72","-timescale","1ns/1ps","-s","closed72")
        log=run("xsim","closed72","-runall")
        match=re.search(r"DRIVE72_PASS events=(\d+) ticks=32000",log)
        assert match,log[-900:]
        trace=np.loadtxt(wd/"rtl_trace.txt",dtype=np.int64)
        scores=verify(trace,np.loadtxt(wd/"rtl_lut_q12.txt",dtype=int),taps,scalars)
        print(match[0],scores,flush=True)
        out=dict(ticks=32000,active=8000,off=24000,events=int(match[1]),axes=scores,legacy=[])
        for tdm,name in enumerate(("continuous","tdm_shared")):
            run("xelab",f"old{tdm}","-s",name)
            log=run("xsim",name,"-runall")
            assert "PASS "+name in log,log[-950:]
            msg=next(v.strip() for v in log.splitlines() if "SCORE " in v)
            print(msg,flush=True)
            out["legacy"].append(msg)
        np.savetxt(HERE/"drive72_active.txt",trace,fmt="%d")
        (HERE/"drive72_score.json").write_text(json.dumps(out)+"\n",encoding="utf-8",newline="\n")


if __name__=="__main__":
    main()
