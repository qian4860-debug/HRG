"""第79号参考隔离。只读取逐帧频差及其有效性，零基帧号，单位 mHz。"""
import numpy as np


def lag(x):
    # 上一完整差分区间。首段没有历史，不能使用循环移位环回末尾。
    z = np.zeros_like(x)
    z[425:] = x[:-425]
    return z


def isolate(f, mode):
    """固定、首段隔离、次段反号确认。拒绝参考不直接决定下游是否可发布。"""
    valid = np.isfinite(f) & (np.abs(f - 50) <= 6)
    clean = np.where(valid, f, 50.)
    ready = valid & lag(valid) & (np.arange(len(f)) >= 1062)
    delta = np.where(ready, clean - lag(clean), 0.)
    suspect = np.abs(delta) > .65
    confirm = suspect & lag(suspect) & (delta * lag(delta) < 0)
    reject = {'base': np.zeros_like(suspect), 'immediate': suspect, 'confirm': confirm}[mode]
    return np.where(valid & ~reject, clean, np.nan), reject, delta, confirm


def unit_tests():
    # 阶跃第一区间与真实频差改变可以产生相同观测。构造完全相同的后验输入，
    # 验证检测器不能仅凭单通道分辨相位错误和真实的区间频差脉冲。
    n = 5000
    k = 1912
    phase = np.arange(11) * .25 * .05 * 2 * np.pi
    phase[4:] += .005
    f = np.full(n, 50.)
    f[k:k+425] = np.diff(phase)[3] * 1000 / (.25 * 2*np.pi)
    real = np.full(n, 50.)
    real[k:k+425] += .005 * 1000 / (.25 * 2*np.pi)
    np.testing.assert_allclose(real, f, atol=1e-12, rtol=0)
    for mode, delay in [('immediate', 0), ('confirm', 425)]:
        _, rejected, _, _ = isolate(f, mode)
        assert np.flatnonzero(rejected)[0] == k + delay
        assert np.array_equal(rejected, isolate(real, mode)[1])
        # 修改未来值不得改变过去，且缺测后首个完整区间不能沿用陈旧历史。
        other = f.copy()
        other[k+100:] = np.nan
        assert np.array_equal(rejected[:k+100], isolate(other, mode)[1][:k+100])
    f[k-425:k] = np.nan
    assert not isolate(f, 'immediate')[1][k]
    f[1062:1487] = 56.01
    assert np.isnan(isolate(f, 'immediate')[0][1062])
    assert not isolate(f, 'immediate')[1][:1062].any()
