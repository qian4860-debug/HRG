function [st, o] = adc_b7_out_formatter(st, data_in, of_in, cfg)
%ADC_B7_OUT_FORMATTER Sample-level Full/Demux/LVDS digital output contract.
%   Clocks and analog LVDS current controls are verified in the RTL testbench.
if ~isfield(st, 'b7')
    st.b7 = struct();
end
b = st.b7;
if ~isfield(b, 'phase'), b.phase = 0; end
if ~isfield(b, 'half_tog'), b.half_tog = 0; end
for fn = {'da_data','db_data','da_of','db_of','da_oen','db_oen','lvds_mode'}
    if ~isfield(b, fn{1}), b.(fn{1}) = 0; end
end
n = cfg.n_out;
mask = pow2(n) - 1;
data_in = bitand(data_in, mask);
b.out_valid = 1;
b.out_data = data_in;
b.out_of = of_in;
mode = cfg.outmode;
demux = (mode == 1) || (cfg.ddr_en && mode >= 2);
if demux
    if b.phase == 0
        b.da_data = data_in;
        b.da_of = of_in;
    else
        b.db_data = data_in;
        b.db_of = of_in;
    end
    b.phase = 1 - b.phase;
    b.half_tog = 1 - b.half_tog;
    b.da_oen = 1;
    b.db_oen = 1;
    b.lvds_mode = double(mode >= 2);
else
    b.da_data = data_in;
    b.da_of = of_in;
    b.da_oen = 1;
    b.db_oen = 0;
    b.lvds_mode = double(mode >= 2);
end
b.lvds_curr_sel = 0;
if mode >= 2
    if cfg.ilvds ~= 0
        b.lvds_curr_sel = cfg.ilvds;
    elseif mode == 2
        b.lvds_curr_sel = 1;
    else
        b.lvds_curr_sel = 2;
    end
end
b.lvds_term_on = double(cfg.termon ~= 0);
b.ddr_lvds = double(cfg.ddr_en ~= 0 && mode >= 2);
if cfg.outoff
    b.da_oen = 0;
    b.db_oen = 0;
end
st.b7 = b;
o = b;
end
