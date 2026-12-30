"""Check WA95 CIC5 against the original SLX subsystems, without loading the full loop for simulation.
Run python check95_cic.py --matlab /path/to/matlab [--project /path/to/HRG_WA].
Requires numpy, MATLAB and Simulink. Only cic95_check.json is retained.
"""
import argparse
import json
import math
import os
from pathlib import Path
import subprocess
import tempfile
import numpy as np

HERE = Path(__file__).resolve().parent
# Only copy the saved A/B scalar subsystems and their two following delay blocks.
# Tee off the CIC sum before its existing equalizer. The source model is never saved.
PROBE = r"""
function probe95
root=getenv('CIC95_SOURCE');addpath(fullfile(root,'Parameter'));
m='WA95_MypipeCIC_M2_N200';load_system(fullfile(root,'final',[m '.slx']));
src=onCleanup(@()close_system(m,0));
s='CIC95Probe';new_system(s);done=onCleanup(@()close_system(s,0));
X=load('samples.txt','-ascii'); t=(0:size(X,1)-1)';
set_param(s,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep','1',...
    'StopTime',num2str(t(end)),'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
for p={'v','tick'},add_block('built-in/Inport',[s '/' p{1}],'SampleTime','1');end
for q='AB'
    adc=[m '/Acquisition/ADC' q]; g=[s '/' q];
    add_block([adc '/CIC5'],g);add_block('built-in/Outport',[g '/raw'],'Port','2');
    add_line(g,'CIC/1','raw/1');add_line(s,'v/1',[q '/1']);add_line(s,'tick/1',[q '/2']);
    add_block([adc '/Sample1'],[g 'd1']);add_block([adc '/Sample2'],[g 'd2']);
    add_line(s,[q '/1'],[q 'd1/1']);add_line(s,[q 'd1/1'],[q 'd2/1']);
    from={[q '/2'],[q '/1'],[q 'd2/1']};
    for k=1:3
        nm=[q 'out' num2str(k)];add_block('built-in/Outport',[s '/' nm]);
        add_line(s,from{k},[nm '/1']);
    end
end
for chip=[2217 2255]
    a=pipe95(chip);in=Simulink.SimulationInput(s);
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',s);end
    in=in.setExternalInput([t X]);o=sim(in);y=zeros(numel(t),6);
    for k=1:6,y(:,k)=o.yout.getElement(k).Values.Data(:);end
    f=fopen(sprintf('trace%d.txt',chip),'w');fprintf(f,'%.17g %.17g %.17g %.17g %.17g %.17g\n',y');fclose(f);
    f=fopen(sprintf('params%d.json',chip),'w');fprintf(f,'%s',jsonencode(a));fclose(f);
end
end
"""


def slow_output(x, tick, r, masked=9):
    # Independent fast-rate implementation. Zero initial history, no state reset on frame wrap.
    y = np.repeat(np.where(tick >= 200, x, 0.), r)
    for start in np.flatnonzero(tick == 200) * r:
        y[start:start+masked] = 0.
    for _ in range(5):
        y = np.convolve(y, np.ones(r)/r)[:len(y)]
    return y[r-3::r]


def check_chip(tmp, x, tick, proto, item2, item5, index):
    b, common = proto["B"], proto["common"]
    chip, r = b["adc"][index], b["R"][index]
    bench = next(v for k, v in item2.items() if f"_{chip}_fullchip" in k)
    static = next(v for k, v in item5.items() if k.startswith(f"mypipe{chip}_"))
    fft = bench["fft_64pt"]
    p99 = static["postcal_b3_inl_p99_lsb"]
    nominal = int(bench["chip"].split("/ ")[1].split(" ")[0])*1_000_000
    a = json.loads((tmp/f"params{chip}.json").read_text())
    native = np.loadtxt(tmp/f"trace{chip}.txt")
    expected = {"p95_inl":2*p99/static["n_codes"], "p95_spur":10**(-fft["sfdr_dbc"]/20),
                "p95_noise":10**(-fft["snr_dbfs"]/20)/math.sqrt(2*r), "p95_eff":b["adcBitsEff"][index]}
    match = p99 == b["p99INLLSB"][index] and all(math.isclose(a[k], val, rel_tol=2e-13) for k, val in expected.items())
    raw = slow_output(x, tick, r)
    h = raw[1200:1205]  # unmasked impulse in frame two
    c = np.sum(h*(np.arange(5)-2)**2)/2
    eq = np.array([-c, 1+2*c, -c])
    flat = np.convolve(raw, eq)[:len(raw)]
    reference = np.column_stack((raw, flat, np.r_[0, 0, flat[:-2]]))
    errors = np.max(np.abs(native - np.tile(reference, (1,2))), axis=0).reshape(2,3)
    chip_k = np.array([a[f"p95_k{i}"] for i in range(1,6)])
    chip_w = np.array([a[f"p95_w{i}"] for i in range(1,6)])
    coeff_err = np.max(np.abs(np.r_[chip_k-h, chip_w-(h-raw[200:205]), a["p95_c"]-c]))
    bands = []
    for harmonic in (1,5,9):
        freq = common["carrier"]*harmonic
        w = 2*np.pi*freq/common["fs"]
        pre = abs(np.dot(h,np.exp(-1j*w*np.arange(5))))
        post = pre*abs(np.dot(eq,np.exp(-1j*w*np.arange(3))))
        bands.append(dict(hz=freq, rawGain=pre, flatGain=post, flatGainErrorPPM=(post-1)*1e6,
                          flatDb=20*math.log10(post), phaseRadAtADC=-5*w))
    response = np.convolve(h,eq)
    delay = np.dot(response,np.arange(len(response)))/sum(response)+2
    fs = common["fs"]
    return dict(adc=chip, rawBits=int(math.log2(static["n_codes"])), item5PostcalB3INLP99LSB=p99,
                item2SNRdBFS=fft["snr_dbfs"], item2SFDRdBc=fft["sfdr_dbc"], modelParameterMatch=match,
                equivalentBits=a["p95_eff"], inputNoiseUV=a["p95_noise"]*1e6,
                rawHzNominal=nominal, rawHzEquivalent=r*fs, equivalentErrorPPM=(r*fs/nominal-1)*1e6,
                R=r, phaseZeroBased=r-3, rawImpulse=h.tolist(), eqTaps=eq.tolist(),
                maxCoefficientError=float(coeff_err), maxNativeAbsErrorAB=errors.tolist(),
                maskTwoOnlyMaxDelta=float(np.max(np.abs(raw-slow_output(x,tick,r,2)))),
                gain=bands, delayTicks={"CIC":2,"equalizer":1,"additionalRegisters":2,"totalMeasured":float(delay)},
                delayUs=1e6*delay/fs, whiteNoiseRMSGainAfterHold=float(np.linalg.norm(response)),
                passNumerics=bool(match and abs(delay-5)<1e-12 and max(errors.max(),coeff_err)<1e-12))


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project",type=Path,default=HERE.parents[1])
    ap.add_argument("--matlab",default="matlab")
    ap.add_argument("--dest",type=Path,default=HERE)
    args=ap.parse_args()
    data=args.project/"mems_ctrl"
    item2=json.loads((data/"26_item2_ams_fullchip_cosim_20261229/results/item2_ams_audit.json").read_text(encoding="utf-8-sig"))["benches"]
    item5=json.loads((data/"29_item5_pex_s6_signoff_20261229/results/item5_full_audit.json").read_text(encoding="utf-8-sig"))["5C_level_s6"]["fullcode_inl_dnl_audit"]
    proto=json.loads((HERE/"protocol95.json").read_text(encoding="utf-8-sig"))
    tick=np.arange(3200)%800
    x=np.random.default_rng(9502).uniform(-.9,.9,len(tick))
    x[:1600]=0.; x[[200,1200]]=1.  # masked / unmasked impulse then two random frames
    with tempfile.TemporaryDirectory(prefix="cic95_") as temp:
        tmp=Path(temp)
        np.savetxt(tmp/"samples.txt",np.column_stack((x,tick)),fmt="%.17g")
        (tmp/"probe95.m").write_text(PROBE,encoding="ascii")
        env=dict(os.environ,CIC95_SOURCE=str(HERE.parent),MATLAB_PREFDIR=str(tmp/"prefs"))
        subprocess.run([args.matlab,"-noFigureWindows","-sd",str(tmp),"-batch","probe95"],env=env,check=True,cwd=tmp)
        rows=[check_chip(tmp,x,tick,proto,item2,item5,i) for i in range(2)]
    result=dict(scope="Saved CIC5 A/B and following two delays, linear response from ToVolts. No full-loop or silicon claim.",
                samplesPerChannel=len(tick), seed=9502, releaseTick=200, maskedFastSamples=9,
                comparisonColumns=["CIC","Flat","ADC"], comparisonRows=["A","B"],
                maskEvidence="2+7 from protocol95. Item2 covers the 2217 power FSM, not sample-by-sample recovery of both chips.",
                tolerance=1e-12, passed=all(r["passNumerics"] for r in rows), converters=rows)
    (args.dest/"cic95_check.json").write_text(json.dumps(result,indent=2,allow_nan=False)+"\n",encoding="utf-8")
    if not result["passed"]:
        raise SystemExit("CIC5 mismatch; see cic95_check.json")
    print("CIC95 OK",[(r["adc"],np.max(r["maxNativeAbsErrorAB"])) for r in rows])


if __name__=="__main__":
    main()
