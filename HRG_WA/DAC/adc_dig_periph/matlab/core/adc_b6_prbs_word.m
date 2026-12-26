function [word, next_state] = adc_b6_prbs_word(kind, state, n_out)
%ADC_B6_PRBS_WORD ITU-T O.150 PN9/PN23 parallel word, first serial bit at MSB.
%   PN9 : x^9+x^5+1, feedback = bit8 ^ bit4, seed 9'h092.
%   PN23: x^23+x^18+1, feedback = bit22 ^ bit17, seed 23'h003AFF.
state = double(state);
word = 0;
if kind == 9
    n = 9;
    for i = 1:n_out
        obit = bitand(bitshift(state, -(n - 1)), 1);
        word = bitor(bitshift(word, 1), obit);
        fb = bitxor(bitget(state, 9), bitget(state, 5));
        state = bitor(bitand(bitshift(state, 1), 511), fb);
    end
else
    n = 23;
    for i = 1:n_out
        obit = bitand(bitshift(state, -(n - 1)), 1);
        word = bitor(bitshift(word, 1), obit);
        fb = bitxor(bitget(state, 23), bitget(state, 18));
        state = bitor(bitand(bitshift(state, 1), 8388607), fb);
    end
end
next_state = state;
end
