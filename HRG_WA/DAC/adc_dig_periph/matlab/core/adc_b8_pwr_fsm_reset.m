function st = adc_b8_pwr_fsm_reset(cfg)
% Reset enters the conservative startup wake from the full-sleep interval.
st = struct('state', 2, 'wake_cnt', 0, 'dcs_cnt', 0, ...
    'dcs_locked', 0, 'pipe_clr', 0);
if nargin >= 1 && ~isempty(cfg)
    st.wake_cnt = cfg.wake_sleep_clks;
end
end
