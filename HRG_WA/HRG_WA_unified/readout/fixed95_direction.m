function [direction, valid, slow] = fixed95_direction(rate80, rate480, ready, angleValid, blank)
% 按 Q22 角速率和资格信号生成方向、有效位及慢均值。
% Signed int24 scaled input. 48-bit integer sums; all operations exact in double up to 2^53.
S=2^22;
f = double(rate80(:)); s = double(rate480(:)); n = numel(f);
assert(numel(s)==n && numel(ready)==n && numel(angleValid)==n && numel(blank)==n);
gate = ready(:)==1 & angleValid(:)==1 & blank(:)==0 & abs(f)<2 & abs(s)<2;
f(~gate) = 0; s(~gate) = 0;
f=min(2^23-1,max(-2^23,round(S*f)));s=min(2^23-1,max(-2^23,round(S*s)));

slow  = rolling(s, 340);   % 200 ms 慢均值（同 #92）
near  = rolling(s, 68);    % 40 ms 轻平滑 r480（反向快速确认）
fastB = rolling(f, 340);   % 200 ms 快均值（CUSUM 撤销 + 反向确认）
fastS = rolling(f, 425);   % 250 ms 快均值（静态起动严格门控，同 #92）
urev  = 7 * fastB + 3 * s; % 纯凸组合（权和=1，零微分噪声放大！）

zThr = floor(S*0.08485160462989885); % 严格冻结 #62/#84C/#90/#92 门槛！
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
            enterStd = (aS ~= 0) && (abs(slow(k)) > floor(S*0.0068)) && ...
                       (aS * fastS(k) > floor(S*0.0040)) && (aS * s(k) > 0);
            aR = -lastDir;
            enterRev = (lastDir ~= 0) && (revAge <= 600) && ...
                       (aR * fastB(k) > floor(S*0.0060)) && (aR * near(k) > floor(S*0.0040)) && (aR * s(k) > 0);
            if enterStd
                state = aS; lastDir = aS; cusum = 0; revAge = 9999;
            elseif enterRev
                state = aR; lastDir = aR; cusum = 0; revAge = 9999;
            end
        else
            cusum = max(0, cusum + (round(10*S*0.0052) - state * urev(k)));
            if cusum > floor(10*S*0.38)
                lastDir = state;
                state = 0;
                cusum = 0;
                revAge = 0;
            end
        end
    end
    direction(k) = state;
end
valid = double(direction ~= 0); slow=slow/S;
end

function v = rolling(x, w)
v = zeros(size(x)); z = 0;
for k = 1:numel(x)
    z = z + x(k);
    if k > w, z = z - x(k-w); end
    assert(abs(z)<2^47); v(k) = round(z/w);
end
end
