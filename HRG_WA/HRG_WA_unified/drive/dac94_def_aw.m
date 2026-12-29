function [v, code, carry] = dac94_def_aw(u, gate, bits, mode, nPts, decay, area)
% 第94号防饱和门控整形 DAC（支持 14b AD9707 / 16b / 20b DAC11001B）。
% mode: 0 = 裸取整(round), 1 = 1阶门控误差传递+防饱和(ef1_aw),
%       2 = 2阶谐振带通误差反馈+防饱和(def2_res_aw, 零点位于 exp(+-j*2*pi/nPts))。
% 所有状态在 gate < 0.5 期间严格冻结，且输入量化前限幅+余数钳位彻底消除过载复开尖峰。
u = double(u(:)); gate = double(gate(:)) >= 0.5;
N = numel(u);
fsCode = 2^bits;           % 双极性 1 V 跨度 (±0.5 V -> ±2^(bits-1))
limPos = 2^(bits-1) - 1;
limNeg = -2^(bits-1);
a1 = 2 * cos(2*pi / nPts);

v = zeros(N, 1); code = zeros(N, 1); carry = zeros(N, 1);
r1 = 0; r2 = 0; held = 0;
for k = 1:N
    if gate(k)
        % 抗饱和预处理：先将目标码字限幅到物理可表示区间，再叠加有界误差反馈
        lsbRaw = u(k) * fsCode;
        lsbLim = min(limPos, max(limNeg, lsbRaw));
        if mode == 0
            req = lsbLim;
            q = min(limPos, max(limNeg, round(req)));
        elseif mode == 1
            req = lsbLim + r1;
            q = min(limPos, max(limNeg, round(req)));
            r1 = min(0.5, max(-0.5, req - q));
        else
            req = lsbLim + (a1 * r1 - r2);
            q = min(limPos, max(limNeg, round(req)));
            e = min(1.5, max(-1.5, req - q));
            r2 = r1; r1 = e;
        end
    else
        q = 0;
    end
    code(k) = q;
    carry(k) = r1;
    volt = q / fsCode;
    errRC = held - volt;
    held = volt + decay * errRC;
    v(k) = volt + area * errRC;
end
end
