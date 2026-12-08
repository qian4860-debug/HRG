"""第75号连续温漂零斜坡滞后线性趋势估计器与 Fisher 融合。
严格复用第74号独立标定表 (timing74_fit.json)，零接触第75号任何测试数据。
核心升级：将 408 帧滑窗拆分为近半窗 H2(204帧) 与远半窗 H1(204帧)，构造因果零斜坡滞后端点估计：
    df_iq_lin = (3 * num_H2 - num_H1) / (3 * den_H2 - den_H1)
在线性热频差斜坡 f(t) = f0 + R*t 下理论动态滞后严格为 0.000 mHz（箱式为 -0.12*R），
白噪声方差为箱式的 5 倍，同步在 Fisher 信息 J_iq 中引入 1/5 先验系数。
"""
import sys
from pathlib import Path
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "obs_split_comp_20261208"))
from split74 import (  # noqa: E402
    HZ, IQ_WIDTH, GUARD_WIDTH, REF_PERIOD, REF_START,
    basis_1d, basis_2d_compact, moving_sum,
    phase_sensor, from_reference, inject_ref_fault,
    iq_channel, fuse_fisher, guard, correct, bias_rate_from_split,
)

HALF_W = IQ_WIDTH // 2  # 204


def iq_channel_linear(X1, s3, cal):
    """零斜坡滞后双半窗一阶线性趋势 I/Q(S3) 估计器。"""
    n = len(s3)
    w_s3 = np.asarray(cal["s3"], dtype=np.float64)
    h = X1 @ w_s3
    slope = (h[:, 2] - h[:, 0]) / 12.0
    res = s3 - h[:, 1]

    # 近半窗 H2 [k-203..k] 与远半窗 H1 [k-407..k-204]
    num204 = moving_sum(res, HALF_W)
    den204 = moving_sum(slope, HALF_W)
    # 完整 408 帧自索引 407 起具备完整 H1 与 H2
    num_h2 = num204[HALF_W:]       # 长度 n - 407
    num_h1 = num204[:-HALF_W]
    den_h2 = den204[HALF_W:]
    den_h1 = den204[:-HALF_W]

    eff_num = 3.0 * num_h2 - num_h1
    eff_den = 3.0 * den_h2 - den_h1

    s_bar = np.zeros(n, dtype=np.float64)
    s_bar[IQ_WIDTH - 1:] = np.abs(eff_den) / IQ_WIDTH

    est = np.full(n, np.nan, dtype=np.float64)
    k_min = cal["min_sensitivity"]
    obs = np.abs(eff_den) >= k_min * IQ_WIDTH
    tail = np.full(len(eff_den), np.nan, dtype=np.float64)
    tail[obs] = 50.0 + eff_num[obs] / eff_den[obs]
    est[IQ_WIDTH - 1:] = tail

    valid = np.isfinite(est) & (est >= 44.0) & (est <= 56.0)
    return est, s_bar, valid


def fuse_fisher_linear(f_iq, s_bar, iq_valid, f_ref, cal, gate_mHz=1.2):
    """针对线性趋势 5x 方差先验严格定标的局部 Fisher 融合 + 双源新息故障门控。"""
    cal_lin = dict(cal)
    # 线性趋势端点估计方差 = 5 * 箱式方差 -> 等效 sigma_s3 乘 sqrt(5)
    cal_lin["sigma_s3_frame"] = float(cal["sigma_s3_frame"] * np.sqrt(5.0))
    return fuse_fisher(f_iq, s_bar, iq_valid, f_ref, cal_lin, gate_mHz=gate_mHz)
