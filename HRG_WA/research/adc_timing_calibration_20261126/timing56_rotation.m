function R=timing56_rotation(omega,delay_s)
% 原始两个 ADC 通道的解调向量排列 [Ix,Iy,Qx,Qy]'，载波列按 [cos,sin]。
% 实际采样晚 d 时，测量相位相对名义值旋转 -omega*d；以相反旋转还原相位。
% R 在标定矩阵 c.detect 前使用。机械和干净 C/V 观测链仍用名义解调。
arguments
    omega (1,1) double {mustBeFinite,mustBePositive}
    delay_s (1,2) double {mustBeFinite}
end
cosine=diag(cos(omega*delay_s)); sine=diag(sin(omega*delay_s));
R=[cosine,-sine;sine,cosine];
end
