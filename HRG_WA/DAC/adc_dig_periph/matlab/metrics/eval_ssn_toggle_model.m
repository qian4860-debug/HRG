function m = eval_ssn_toggle_model(codes, n_bits)
%EVAL_SSN_TOGGLE_MODEL First-order digital-feedback/Ssn surrogate.
%   v_fb[n] ~= sum_i (Z_i[n]-Z_i[n-1]); both edges and a unit coefficient
%   are used.  An ABP comparison needs the caller to pass encoded streams.
if nargin < 2 || isempty(n_bits), n_bits = 16; end
codes = double(codes(:));
n = numel(codes);
mask = pow2(n_bits) - 1;
codes = bitand(codes, mask);
edges = zeros(n - 1, 1);
up = zeros(n - 1, 1);
dn = zeros(n - 1, 1);
dist = zeros(n - 1, 1);
for k = 2:n
    dx = bitxor(codes(k), codes(k - 1));
    c1 = codes(k);
    flips = 0;
    u = 0;
    d = 0;
    % each bit: +1 for 0->1, -1 for 1->0 for v_fb = sum(new-old)
    ham = 0;
    for b = 0:(n_bits - 1)
        f = bitand(bitshift(dx, -b), 1);
        if f
            flips = flips + 1;
            newbit = bitand(bitshift(c1, -b), 1);
            if newbit
                u = u + 1;
            else
                d = d + 1;
            end
        end
        ham = ham + f;
    end
    edges(k - 1) = flips;
    up(k - 1) = u;
    dn(k - 1) = d;
    dist(k - 1) = abs(u - d);
end
m = struct();
m.frames = max(0, n - 1);
m.mean_bit_flips = mean(edges);
m.max_bit_flips = max(edges);
m.max_common_mode_steps = max(dist);
m.rms_feedback = sqrt(mean((up - dn).^2));
m.mean_up = mean(up);
m.mean_down = mean(dn);
m.cancel_ratio = numel(up) * 0 + (mean(abs(up - dn)) / max(mean(edges), realmin));
end
