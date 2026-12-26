function nxt = adc_lfsr31_next(s)
%ADC_LFSR31_NEXT One Galois right-shift step of x^31 + x^28 + 1.
%   Polynomial bits 0x90000001; the right-shift Galois tap mask is
%   (poly >> 1) = 0x48000000 (bit30 and bit27).
s = double(s);
nxt = floor(s / 2);
if bitand(s, 1)
    nxt = bitxor(nxt, hex2dec('48000000'));
end
nxt = bitand(nxt, hex2dec('7FFFFFFF'));
end
