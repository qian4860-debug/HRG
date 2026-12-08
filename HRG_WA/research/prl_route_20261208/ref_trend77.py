"""第77号事后探索。仅对独立差相参考作时间对齐，不访问物理频差、角速度或换向时刻。"""
import numpy as np

def align_reference(n,ix,phase,held,cal):
    # 相邻相位差代表区间中点的平均频差。在最近四个完整区间上拟合直线，按当前帧因果外推。
    # 两个相邻差分共用一个端点，噪声反相关。将线性组合重新展开为五个相位端点的系数。
    y=held.copy()
    sigma=np.full(n,cal['sigma_ref_mHz'])
    step=425
    assert np.all(np.diff(ix)==step)
    center=np.array([-1.5,-.5,.5,1.5])
    for j in range(4,len(ix)):
        a=ix[j];b=min(a+step,n)
        window=phase[j-4:j+1]
        if not np.isfinite(window).all():
            continue
        f=np.diff(window)*1700*1000/(2*np.pi*step)
        # 缺测或异常端点不由拟合修复，按原始参考和既有保护规则处理。
        if np.any((f<44)|(f>56)):
            continue
        dt=2+np.arange(b-a)/step
        weights=.25+np.outer(dt,center)/5
        y[a:b]=weights@f
        coeff=np.diff(np.pad(weights,((0,0),(1,1))),axis=1)
        sigma[a:b]=cal['sigma_ref_mHz']*np.sqrt(np.sum(coeff**2,axis=1)/2)
    return y,dict(cal,sigma_ref_mHz=sigma)


def unit_test():
    # 无噪声线性斜坡应精确还原，未来端点扰动不能改变过去的输出。
    n=10000;ix=np.arange(212,n,425);t=ix/1700
    phase=(50*t+.25*t*t)*2*np.pi/1000;cfg={'sigma_ref_mHz':.027}
    held=np.full(n,50.);y,c=align_reference(n,ix,phase,held,cfg)
    assert np.max(np.abs(y[ix[4]:]-50-.5*np.arange(ix[4],n)/1700))<1e-9
    phase[12]+=1
    y2,_=align_reference(n,ix,phase,held,cfg)
    np.testing.assert_array_equal(y[:ix[12]],y2[:ix[12]])
    assert (c['sigma_ref_mHz']>0).all()
    phase[12]=np.nan;held[ix[12]:ix[14]]=np.nan
    y3,_=align_reference(n,ix,phase,held,cfg)
    assert np.isnan(y3[ix[12]:ix[14]]).all()
