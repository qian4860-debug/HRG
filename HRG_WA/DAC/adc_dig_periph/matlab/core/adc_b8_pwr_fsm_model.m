function [st, o] = adc_b8_pwr_fsm_model(st, inp, cfg)
%ADC_B8_PWR_FSM_MODEL One clk edge of Sleep/Nap/Wake/Active+DCS/Gyro FSM.
%   inp.shdn, inp.oe : pin levels (OE high = outputs Hi-Z)
%   inp.pwroff       : SPI override (00 normal, 10 nap, 11 sleep)
%   inp.win_gate_in  : high-Z gyro drive window when cfg.gyro_win_mode=1
%   st is initialized by adc_b8_pwr_fsm_reset(cfg).
ST_SLEEP = 0; ST_NAP = 1; ST_WAKE = 2; ST_ACTIVE = 3;
if nargin < 3, cfg = []; end
if ~isfield(st, 'state')
    st = adc_b8_pwr_fsm_reset(cfg);
end

req_sleep = logical(inp.shdn && inp.oe) || inp.pwroff == 3;
req_nap = logical(inp.shdn && ~inp.oe) || inp.pwroff == 2 || ...
    (cfg.gyro_win_mode && inp.win_gate_in);
st.pipe_clr = 0;

if req_sleep
    st.state = ST_SLEEP;
    st.wake_cnt = 0;
    st.dcs_cnt = 0;
    st.dcs_locked = 0;
elseif req_nap
    st.state = ST_NAP;
    st.wake_cnt = 0;
    st.dcs_cnt = 0;
    st.dcs_locked = 0;
else
    switch st.state
        case ST_SLEEP
            st.state = ST_WAKE;
            st.wake_cnt = cfg.wake_sleep_clks;
            st.dcs_cnt = 0;
            st.dcs_locked = 0;
        case ST_NAP
            st.state = ST_WAKE;
            st.wake_cnt = cfg.wake_nap_clks;
            st.dcs_cnt = 0;
            st.dcs_locked = 0;
        case ST_WAKE
            dcs_done = ~cfg.dcs_en || ...
                (st.dcs_cnt >= max(cfg.dcs_lock_clks - 1, 0));
            if st.wake_cnt <= 1 && dcs_done
                st.state = ST_ACTIVE;
                st.wake_cnt = 0;
                st.pipe_clr = 1;
                if cfg.dcs_en
                    st.dcs_locked = 1;
                    st.dcs_cnt = cfg.dcs_lock_clks;
                else
                    st.dcs_locked = 0;
                    st.dcs_cnt = 0;
                end
            else
                if st.wake_cnt > 0
                    st.wake_cnt = st.wake_cnt - 1;
                end
                if cfg.dcs_en
                    if st.dcs_cnt < cfg.dcs_lock_clks
                        st.dcs_cnt = st.dcs_cnt + 1;
                    end
                else
                    st.dcs_cnt = 0;
                    st.dcs_locked = 0;
                end
            end
        case ST_ACTIVE
            if cfg.dcs_en
                if ~st.dcs_locked
                    if st.dcs_cnt >= max(cfg.dcs_lock_clks - 1, 0)
                        st.dcs_locked = 1;
                        st.dcs_cnt = cfg.dcs_lock_clks;
                    else
                        st.dcs_cnt = st.dcs_cnt + 1;
                    end
                end
            else
                st.dcs_cnt = 0;
                st.dcs_locked = 0;
            end
        otherwise
            st.state = ST_WAKE;
            st.wake_cnt = cfg.wake_sleep_clks;
            st.dcs_cnt = 0;
            st.dcs_locked = 0;
    end
end

o = struct();
o.state = st.state;
o.pipe_clr = logical(st.pipe_clr);
o.ana_bg_en = logical(st.state ~= ST_SLEEP);
o.ana_core_en = logical(st.state == ST_WAKE || st.state == ST_ACTIVE);
o.ana_dcs_en = logical(cfg.dcs_en && ...
    (st.state == ST_WAKE || st.state == ST_ACTIVE));
o.pad_oen = logical(st.state == ST_ACTIVE && ~inp.oe && ~cfg.outoff);
o.data_valid = logical(st.state == ST_ACTIVE && ~st.pipe_clr);
o.dcs_locked = logical(st.dcs_locked);
end
