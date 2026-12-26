function p = adc_b9_pin_decode(mode_level, lvds_level, dith_pin, rand_pin)
%ADC_B9_PIN_DECODE LTC2255/LTC2217 four-level pin-strap truth table.
%   mode_level/lvds_level: 0=0V, 1=1/3VDD, 2=2/3VDD, 3=VDD.
%   MODE: 0/1 offset binary (DCS off/on); 2/3 two's complement (DCS on/off).
%   LVDS: 0 full CMOS, 1 demux CMOS, 2 LP-LVDS, 3 standard LVDS.
p = struct();
mode_level = max(0, min(3, round(mode_level)));
lvds_level = max(0, min(3, round(lvds_level)));
p.twoscomp = double(mode_level >= 2);
p.dcs_en = double(mode_level == 1 || mode_level == 2);
p.outmode = lvds_level;
p.lvds_mode_en = double(lvds_level >= 2);
p.dith_en = double(dith_pin ~= 0);
p.dith_tpdf = 1;
p.rand_en = double(rand_pin ~= 0);
end
