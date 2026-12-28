function [word, next_st] = adc_b6_prbs_word(st, n_out, kind)
%ADC_B6_PRBS_WORD Parallel ITU-T O.150 PN9 (x^9+x^5+1) & PN23 (x^23+x^18+1).
%   Shifts MSB-first, advancing N_OUT bits per sample.
w = 0;
s = st;
if strcmpi(kind, 'pn9')
    mask = 511;
    for i = 1:n_out
        b = bitget(s, 9);
        w = bitor(bitshift(w, 1), b);
        fb = bitxor(bitget(s, 9), bitget(s, 5));
        s = bitand(bitor(bitshift(s, 1), fb), mask);
    end
elseif strcmpi(kind, 'pn23')
    mask = pow2(23) - 1;
    for i = 1:n_out
        b = bitget(s, 23);
        w = bitor(bitshift(w, 1), b);
        fb = bitxor(bitget(s, 23), bitget(s, 18));
        s = bitand(bitor(bitshift(s, 1), fb), mask);
    end
else
    error('adc_b6_prbs_word:kind', 'Unknown PRBS kind: %s', kind);
end
word = w;
next_st = s;
end
