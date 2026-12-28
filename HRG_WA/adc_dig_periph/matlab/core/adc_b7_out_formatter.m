function [st, o] = adc_b7_out_formatter(st, in_data, in_of, pad_oen, cfg)
%ADC_B7_OUT_FORMATTER B7 Full CMOS, 1:2 Demux CMOS (TD03), LP/Std/DDR LVDS.
demux = (cfg.outmode == 1) || (cfg.ddr_en && cfg.outmode >= 2);

if demux
    if st.demux_phase == 0
        st.da_data = in_data;
        st.da_of = in_of;
    else
        st.db_data = in_data;
        st.db_of = in_of;
    end
    st.demux_phase = 1 - st.demux_phase;
    st.clkout_div2 = 1 - st.clkout_div2;
else
    st.da_data = in_data;
    st.da_of = in_of;
end

o = struct();
o.out_data = in_data;
o.out_of   = in_of;
o.da_data  = st.da_data;
o.db_data  = st.db_data;
o.da_of    = st.da_of;
o.db_of    = st.db_of;
o.da_oen   = double(pad_oen && ~cfg.outoff);
o.db_oen   = double(pad_oen && ~cfg.outoff && demux);
o.lvds_mode = double(cfg.outmode >= 2);
o.ddr_lvds  = double(cfg.ddr_en && cfg.outmode >= 2);
if cfg.outmode >= 2
    if cfg.ilvds ~= 0
        o.lvds_curr_sel = cfg.ilvds;
    elseif cfg.outmode == 2
        o.lvds_curr_sel = 1; % Low-Power LVDS 1.75 mA
    else
        o.lvds_curr_sel = 2; % Standard LVDS 3.5 mA
    end
else
    o.lvds_curr_sel = 0;
end
o.lvds_term_on    = double(cfg.termon);
o.clkout_div2     = st.clkout_div2;
o.clkout_is_demux = double(demux);
o.clkout_pol      = double(bitxor(logical(cfg.clkinv), logical(bitget(cfg.clkphase, 2))));
o.clkout_quad_en  = double(bitget(cfg.clkphase, 1));
end
