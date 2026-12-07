"""第73号估计器。单位为帧、rad、mHz。静止标定完成后，方向判决和运动标签均不进入频差估计。"""
import numpy as np

HZ=1700
N=20400


def basis(a):
    # 输入是观测四倍驻波角；跨越正负π不影响谐波基函数。
    return np.column_stack((np.ones(len(a)),np.cos(a),np.sin(a),np.cos(2*a),np.sin(2*a)))


def calibrate(phases,rows,bryan,protocol):
    """仅用三个固定频差、已知静止的独立校准记录。用全段斜率去除相位常数。"""
    knots=protocol["split_mHz"]
    assert knots==[44,50,56]
    table=[];stats=[]
    for knot in knots:
        X=[];y=[]
        for raw,row in zip(phases,rows):
            assert row["polarity"]==0
            if row["split"]!=knot:
                continue
            a,s=raw[:,protocol["start"]:]
            t=np.arange(len(a))/HZ
            t-=t.mean()
            X.append(basis(a).mean(axis=0))
            y.append([-np.dot(t,np.unwrap(a)-a[0])/(4*bryan*np.dot(t,t)),s.mean()])
        X=np.array(X);y=np.array(y)
        assert X.shape==(12,5) and np.linalg.matrix_rank(X)==5
        w=np.linalg.lstsq(X,y,rcond=None)[0]
        table.append(w)
        stats.append(dict(knot=knot,condition=float(np.linalg.cond(X)),
                          rms=np.sqrt(np.mean((X@w-y)**2,axis=0)).tolist()))
    w=np.array(table)
    # 只按标定表计算灵敏度下限，禁止用新的留出角选阈值。
    m=(w[2,:,1]-w[0,:,1])/12
    minimum=.1*float(np.abs(basis(np.arange(4096)*2*np.pi/4096)@m).max())
    assert minimum>0
    return dict(knots=knots,bias=w[:,:,0].T.tolist(),s3=w[:,:,1].T.tolist(),
                min_sensitivity=minimum,stats=stats)


def phase_sensor(physical,panel,seed_index):
    # 假设可独立测得两模态的相位差；本函数是合成传感器，绝不把频差真值传给下游更新器。
    idx=np.arange(212,len(physical),425)
    rng=np.random.default_rng(730007+100*panel+seed_index)
    phase=np.r_[0.,np.cumsum(physical[:-1])]*(2*np.pi/(1000*HZ))
    values=phase[idx]+rng.normal(0,30e-6,len(idx))
    return idx,values


def from_reference(n,idx,values):
    # 只在两次实际到达的连续相位样本之间求差，缺测或跳变使当前刷新周期不可用。
    assert np.array_equal(idx,np.arange(212,n,425))
    est=np.full(n,50.)
    for k in range(1,len(idx)):
        f=(values[k]-values[k-1])*HZ*1000/(2*np.pi*425)
        est[idx[k]:idx[k]+425]=f
    return est


def moving_sum(x,width):
    cs=np.r_[0.,np.cumsum(x)]
    return cs[width:]-cs[:-width]


def from_iq(X,s3,cal):
    # 短窗按带符号的平均灵敏度作除法。近盲角或窗内灵敏度相消，都禁止强行求逆。
    h=X@np.array(cal["s3"])
    width=408
    den=moving_sum((h[:,2]-h[:,0])/12,width)
    num=moving_sum(s3-h[:,1],width)
    est=np.full(len(s3),np.nan)
    use=abs(den)>=cal["min_sensitivity"]*width
    est[width-1:][use]=50+num[use]/den[use]
    return est


def guard(est):
    # 仅以最后可信值继续积分。频差无效时整段480 ms历史重新填满才能恢复方向发布。
    valid=np.isfinite(est)&(est>=44)&(est<=56)
    last=np.maximum.accumulate(np.where(valid,np.arange(len(est))+1,0))
    held=np.r_[50.,est][last]
    ok=np.zeros(len(est),dtype=bool)
    ok[815:]=moving_sum(valid.astype(int),816)==816
    return held,ok


def correct(X,raw,held,cal):
    # 三结点拉格朗日插值，不外推。第k帧角度只扣除到第k-1帧的积分。
    f=(held-50)/6
    v=X@np.array(cal["bias"])
    bias=v[:,1]+.5*f*(v[:,2]-v[:,0])+.5*f*f*(v[:,2]+v[:,0]-2*v[:,1])
    return raw-np.r_[0.,np.cumsum(bias[:-1])/HZ]


def test_guard():
    # 合成异常只验证参考端接口。单个坏端点污染两个差分区间，第三个区间开始重新积累。
    idx,z=phase_sensor(np.full(N,50.),1,1)
    for fault in (np.nan,.2):
        v=z.copy();v[20]+=fault
        f=from_reference(N,idx,v)
        h,ok=guard(f)
        start=idx[20]; end=idx[22]
        assert ok[start-1] and not ok[start:end+815].any() and ok[end+815]
        assert np.all(h[start:end]==h[start-1])
    a=np.array([44.,56.,43.999,56.001,np.nan])
    assert np.array_equal(guard(np.r_[a,np.full(816,50.)])[0][:5],[44,56,56,56,56])
    return dict(faults=["missing","jump"],blocked_frames_each=2*425+815,passed=True)
