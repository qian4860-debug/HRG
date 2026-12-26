function [s1, bubble_events] = adc_b0_raw_decode(s1_raw, cfg)
%ADC_B0_RAW_DECODE Decode the captured Stage-1 word.
%   CHIP 2255: s1_raw[3:0] is a signed two's-complement Stage-1 code.
%   CHIP 2217: s1_raw[14:0] is T1..T15 (bit0 = T1); popcount tolerates bubbles.
s1_raw = double(s1_raw);
if cfg.chip_id == 0
    s1 = mod(s1_raw, 16);
    if s1 >= 8
        s1 = s1 - 16;
    end
    bubble_events = 0;
else
    therm = bitand(s1_raw, 32767);
    pop = 0;
    for k = 0:14
        pop = pop + bitand(bitshift(therm, -k), 1);
    end
    s1 = 2 * pop - 15;
    % A local bubble is a high bit above a low adjacent bit:
    % sum(T[k] & ~T[k-1], k=1..14).  Align T[k] with ~T[k-1].
    infl = bitand(bitand(bitshift(therm, -1), bitxor(therm, 32767)), 16383);
    bubble_events = 0;
    for k = 0:13
        bubble_events = bubble_events + bitand(bitshift(infl, -k), 1);
    end
end
end
