function d = adc_b9_pin_decode(mode_pin, lvds_pin, dith_pin, rand_pin)
%ADC_B9_PIN_DECODE 4-level MODE & LVDS pin-strap truth tables (LTC2255/2217).
%   MODE: 00=Offset+DCS_OFF, 01=Offset+DCS_ON, 10=2sComp+DCS_ON, 11=2sComp+DCS_OFF
%   LVDS: 00=Full CMOS, 01=Demux CMOS, 10=LP-LVDS, 11=Std-LVDS
%   DITH: 1 -> DITH_EN=1, DITH_TPDF=1, DITH_SUB_EN=1 (fixes DSH Bug #9!)
m = bitand(mode_pin, 3);
l = bitand(lvds_pin, 3);
dp = logical(dith_pin);
rp = logical(rand_pin);

d = struct();
d.twoscomp    = double(bitget(m, 2));
d.dcs_en      = double(bitxor(bitget(m, 1), bitget(m, 2)));
d.outmode     = l;
d.dith_en     = double(dp);
d.dith_tpdf   = double(dp);
d.dith_sub_en = double(dp);
d.rand_en     = double(rp);
% Corresponding register bytes (0x02..0x05)
d.reg02 = d.dcs_en;
d.reg03 = d.outmode;
d.reg04 = bitor(bitshift(d.rand_en, 1), d.twoscomp);
d.reg05 = bitor(bitshift(d.dith_sub_en, 6), bitor(bitshift(d.dith_tpdf, 1), d.dith_en));
end
