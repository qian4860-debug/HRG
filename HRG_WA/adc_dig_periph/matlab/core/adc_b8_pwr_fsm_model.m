function [fst, fo] = adc_b8_pwr_fsm_model(fst, inp, cfg)
%ADC_B8_PWR_FSM_MODEL B8 Sleep/Nap/Wake/Active + DCS 100clk + GyroWin FSM.
%   States: 0=ST_SLEEP, 1=ST_NAP, 2=ST_WAKE, 3=ST_ACTIVE.
%   Supports dedicated fast wake (wake_gyro_clks) when waking from GyroWin.
ST_SLEEP = 0; ST_NAP = 1; ST_WAKE = 2; ST_ACTIVE = 3;

if isempty(fst)
    fst = struct('state', ST_WAKE, 'wake_cnt', cfg.wake_sleep_clks, ...
        'dcs_cnt', 0, 'dcs_locked', 0, 'pipe_clr', 0, 'gyro_nap', 0);
end

req_sleep = (inp.shdn && inp.oe) || (cfg.pwroff == 3);
req_gyro  = logical(cfg.gyro_win_mode) && logical(inp.win_gate_in);
req_nap   = (inp.shdn && ~inp.oe) || (cfg.pwroff == 2) || req_gyro;
dcs_done  = (~cfg.dcs_en) || (cfg.dcs_lock_clks == 0) || ...
            (fst.dcs_cnt >= cfg.dcs_lock_clks - 1) || logical(fst.dcs_locked);

fst.pipe_clr = 0;
if req_sleep
    fst.state = ST_SLEEP;
    fst.wake_cnt = 0;
    fst.dcs_cnt = 0;
    fst.dcs_locked = 0;
    fst.gyro_nap = 0;
elseif req_nap
    fst.state = ST_NAP;
    fst.wake_cnt = 0;
    if req_gyro && ~(inp.shdn && ~inp.oe) && (cfg.pwroff ~= 2)
        fst.gyro_nap = 1;
        % Preserve DCS lock during fast gyro TDM shutter window
    else
        fst.gyro_nap = 0;
        fst.dcs_cnt = 0;
        fst.dcs_locked = 0;
    end
else
    switch fst.state
        case ST_SLEEP
            fst.state = ST_WAKE;
            fst.wake_cnt = cfg.wake_sleep_clks;
            fst.dcs_cnt = 0;
            fst.dcs_locked = 0;
            fst.gyro_nap = 0;
        case ST_NAP
            fst.state = ST_WAKE;
            if fst.gyro_nap
                fst.wake_cnt = cfg.wake_gyro_clks;
            else
                fst.wake_cnt = cfg.wake_nap_clks;
                fst.dcs_cnt = 0;
                fst.dcs_locked = 0;
            end
            fst.gyro_nap = 0;
        case ST_WAKE
            if fst.wake_cnt <= 1 && dcs_done
                fst.state = ST_ACTIVE;
                fst.wake_cnt = 0;
                fst.pipe_clr = 1;
                if cfg.dcs_en
                    fst.dcs_locked = 1;
                    fst.dcs_cnt = cfg.dcs_lock_clks;
                else
                    fst.dcs_locked = 0;
                    fst.dcs_cnt = 0;
                end
            else
                if fst.wake_cnt > 0
                    fst.wake_cnt = fst.wake_cnt - 1;
                end
                if cfg.dcs_en
                    if fst.dcs_cnt < cfg.dcs_lock_clks
                        fst.dcs_cnt = fst.dcs_cnt + 1;
                    end
                else
                    fst.dcs_cnt = 0;
                    fst.dcs_locked = 0;
                end
            end
        case ST_ACTIVE
            if cfg.dcs_en
                if ~fst.dcs_locked
                    if fst.dcs_cnt >= cfg.dcs_lock_clks - 1
                        fst.dcs_locked = 1;
                        fst.dcs_cnt = cfg.dcs_lock_clks;
                    else
                        fst.dcs_cnt = fst.dcs_cnt + 1;
                    end
                end
            else
                fst.dcs_cnt = 0;
                fst.dcs_locked = 0;
            end
    end
end

fo = struct();
fo.ana_bg_en   = double(fst.state ~= ST_SLEEP);
fo.ana_core_en = double(fst.state == ST_WAKE || fst.state == ST_ACTIVE);
fo.ana_dcs_en  = double(cfg.dcs_en && (fst.state == ST_WAKE || fst.state == ST_ACTIVE || fst.gyro_nap));
fo.pad_oen     = double(fst.state == ST_ACTIVE && ~inp.oe && ~cfg.outoff);
fo.data_valid  = double(fst.state == ST_ACTIVE && ~fst.pipe_clr);
fo.dcs_locked  = fst.dcs_locked;
fo.fsm_state   = fst.state;
fo.pipe_clr    = fst.pipe_clr;
end
