"""参考年龄加权。输入仅为当前和历史参考、量化I/Q的估计与标定量。单位 mHz、帧。"""
import numpy as np

PERIOD=425
FIRST=212
WIDTH=408


def ref_variance(f,sigma):
    """相邻差分共享相位端点，差分之差的噪声方差为单次差分的三倍。"""
    v=np.full(len(f),sigma**2)
    tick=np.arange(len(f))
    # 第一份有效斜率从637开始，1062帧才有两个真实区间，启动时的名义值从不参与趋势。
    valid=np.isfinite(f)&(f>=44)&(f<=56)
    k=np.flatnonzero((tick>=FIRST+2*PERIOD)&valid&np.r_[np.zeros(PERIOD,bool),valid[:-PERIOD]])
    age=.5+((k-FIRST)%PERIOD)/PERIOD
    v[k]+=np.maximum(0,(f[k]-f[k-PERIOD])**2-3*sigma**2)*age**2
    return v


def fuse(iq,sensitivity,ok,fref,cal,adaptive):
    """继承线性半窗的五倍噪声方差和新息门，候选仅改变参考信息权重。"""
    ramp=np.clip((sensitivity-cal['min_sensitivity'])/
                 (cal['taper_high_sensitivity']-cal['min_sensitivity']),0,1)
    j_iq=np.where(ok,ramp*WIDTH*sensitivity**2/(5*cal['sigma_s3_frame']**2),0)
    raw=np.isfinite(fref)&(fref>=44)&(fref<=56)
    use=raw&(~ok|(abs(fref-iq)<=1.2))
    base=cal['sigma_ref_mHz']
    var=ref_variance(fref,base) if adaptive else np.full(len(iq),base**2)
    j_ref=np.where(use,1/var,0)
    total=j_iq+j_ref
    safe=np.where(total>0,total,1.)
    f=(j_iq*np.where(ok,iq,0)+j_ref*np.where(use,fref,0))/safe
    return np.where(total>0,f,np.nan),np.where(total>0,1/np.sqrt(safe),np.nan),var


def margin_proxy(X,held,sigma,weights):
    # 对三点二次偏置表求局部导数。仅为瞬时等效速率不确定度，未建模480 ms窗内误差相关性。
    v=X@np.asarray(weights)
    deriv=(v[:,2]-v[:,0])/12+(held-50)*(v[:,2]+v[:,0]-2*v[:,1])/36
    return abs(deriv)*sigma*1e6


def test_age():
    f=np.full(7000,50.);s=.027
    f[1062:1487]=50.5
    v=ref_variance(f,s)
    assert np.all(v[:1062]==s*s) and v[1062]>s*s and v[1486]>v[1062]
    # 缺测不外推，复原首段也不能与缺测前的陈旧区间作差。
    f[1062:1487]=np.nan
    assert np.all(ref_variance(f,s)==s*s)
    f[3000:]=55.
    np.testing.assert_array_equal(ref_variance(f,s)[:3000],ref_variance(f[:3000],s))
    # 盲角只有一个参考源。降低其权重会提高不确定度，但不能独自纠正参考误差。
    cal=dict(min_sensitivity=1.,taper_high_sensitivity=2.,sigma_s3_frame=.1,sigma_ref_mHz=s)
    out,_,_=fuse(np.full(len(f),np.nan),np.zeros(len(f)),np.zeros(len(f),bool),f,cal,True)
    np.testing.assert_allclose(out,f,atol=1e-12,equal_nan=True)
