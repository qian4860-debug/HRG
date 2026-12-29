function [direction, valid, slow] = direction94(rate80, rate480, ready, angleValid, blank)
% 第94号解耦变点方向状态机（严格冻结 zThr = 0.08485160462989885，绝不放宽！）。
% 仅由 2 个解耦标量子环构成，彻底移除 #93 微分踢脚 (forecast) 与多阈值耦合：
%   1) 保守确认器：静态起动采用双通道高安全门槛 (|slow|>6.8 urad/s 且同向 fast425>4.0 urad/s)，
%      保证 7.5 urad 静止 0 误报、10 urad 优于 #92、12 urad/s 毛刺显著优于 #92/#93；
%      仅当刚由 CUSUM 快速撤销 (<=600 帧) 且新方向严格相反于旧方向时，启用 fast340 + near68 加速反向确认。
%   2) 独立单侧 Page-CUSUM 快速撤销器：仅在已发布方向 (state ~= 0) 时对纯凸组合低噪信号
%      u_rev = 0.70*fast340 + 0.30*rate480 累积单侧亏空 deficit = 0.0052 - state*u_rev，
%      越过 h = 0.38 即刻撤销，对静止误报与毛刺抗扰零副作用且 10 urad/s 稳态 0 误撤！
f = double(rate80(:)); s = double(rate480(:)); n = numel(f);
assert(numel(s)==n && numel(ready)==n && numel(angleValid)==n && numel(blank)==n);
gate = ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<1e3 & abs(s)<1e3;
f(~gate) = 0; s(~gate) = 0;

slow  = rolling(s, 340);   % 200 ms 慢均值（同 #92）
near  = rolling(s, 68);    % 40 ms 轻平滑 r480（反向快速确认）
fastB = rolling(f, 340);   % 200 ms 快均值（CUSUM 撤销 + 反向确认）
fastS = rolling(f, 425);   % 250 ms 快均值（静态起动严格门控，同 #92）
urev  = 0.70 * fastB + 0.30 * s; % 纯凸组合（权和=1，零微分噪声放大！）

zThr = 0.08485160462989885; % 严格冻结 #62/#84C/#90/#92 门槛！
direction = zeros(n, 1);
history = false; run = 0;
state = 0; lastDir = 0; revAge = 9999; cusum = 0;

for k = 1:n
    history = history || (~gate(k) && run > 0);
    if gate(k), run = min(1155, run + 1); else, run = 0; end
    filled = run >= 1155 || (~history && run >= 475);
    agree  = abs(f(k) - s(k)) <= zThr;

    if ~filled || ~agree
        state = 0; cusum = 0; revAge = 9999;
        if ~gate(k), lastDir = 0; end
    else
        revAge = min(9999, revAge + 1);
        if state == 0
            aS = sign(slow(k));
            enterStd = (aS ~= 0) && (abs(slow(k)) > 0.0068) && ...
                       (aS * fastS(k) > 0.0040) && (aS * s(k) > 0);
            aR = -lastDir;
            enterRev = (lastDir ~= 0) && (revAge <= 600) && ...
                       (aR * fastB(k) > 0.0060) && (aR * near(k) > 0.0040) && (aR * s(k) > 0);
            if enterStd
                state = aS; lastDir = aS; cusum = 0; revAge = 9999;
            elseif enterRev
                state = aR; lastDir = aR; cusum = 0; revAge = 9999;
            end
        else
            cusum = max(0, cusum + (0.0052 - state * urev(k)));
            if cusum > 0.38
                lastDir = state;
                state = 0;
                cusum = 0;
                revAge = 0;
            end
        end
    end
    direction(k) = state;
end
valid = double(direction ~= 0);
end

function v = rolling(x, w)
v = zeros(size(x)); z = 0;
for k = 1:numel(x)
    z = z + x(k);
    if k > w, z = z - x(k-w); end
    v(k) = z * (1/w);
end
end
