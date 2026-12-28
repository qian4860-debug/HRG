function s = adc_lfsr31_next(s)
%ADC_LFSR31_NEXT One Galois LFSR step for P(x) = x^31 + x^28 + 1.
lsb = bitand(s, 1);
s = bitshift(s, -1);
if lsb ~= 0
    s = bitxor(s, hex2dec('48000000'));
end
end
