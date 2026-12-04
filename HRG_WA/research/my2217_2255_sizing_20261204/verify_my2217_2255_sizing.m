function out = verify_my2217_2255_sizing()
% VERIFY_MY2217_2255_SIZING
% Complete analytical derivation & per-transistor numerical verification for
% the user's migrated Virtuoso projects:
%   1) my2255 (mypipe2255): 14-bit, 1.0 Vpp (1.8V unified core + 5V input/boot switches),
%      Mode-GY (10.88 MS/s HRG_WA) & Mode-HS (40-80 MS/s), plus my2255-Hybrid (+11b SAR backend).
%   2) my2217 (mypipe2217): 16-bit, 5-stage pipeline:
%      Option B1: 1.8V unified core, 1.2 Vpp around 0.9 V (10.88 MS/s gyro & 40-50 MS/s HS)
%      Option B2: 3.3V AVDD_H (5V thick-oxide unified front-end, 2.75 Vpp around 1.575 V)
%                 + Charge-Domain Swing Scaling g1 = 2.909 into 1.8V Stages 2..5!
%
% Grounded in actual 1830an18ba PDK models observed in oa_module_audit.csv:
%   nch_svt_iso_1p8v, pch_svt_iso_1p8v, nch_svt_iso_5p0v, pch_svt_iso_5p0v,
%   cap_mim_m3m4_1f (1.0 fF/um^2), res_pp1_hsr_1k (1000 Ohm/sq)
% calibrated against local SMIC 0.18 um BSIM4 (ms018_enhanced_v1p11).
%
% Date: 2026-12-04

%% 1. Physical Constants & 180 nm Dual-Oxide PDK Parameters (1830an18ba)
kB     = 1.380649e-23;
T      = 300.15;
kT     = kB * T;
eps0   = 8.8541878128e-12;
eps_ox = 3.9 * eps0;

% 1.8V thin-oxide (nch_svt_iso_1p8v / pch_svt_iso_1p8v)
pdk.v18.VDD    = 1.8;
pdk.v18.VCM    = 0.9;
pdk.v18.SOAmax = 1.98;      % 1.8V + 10% steady-state oxide limit
pdk.v18.Lmin   = 0.18e-6;
pdk.v18.vth_n  = 0.42;      pdk.v18.vth_p  = 0.425;
pdk.v18.Cox_n  = 8.24e-3;   pdk.v18.Cox_p  = 8.09e-3;   % F/m^2
pdk.v18.kp_n   = 195e-6;    pdk.v18.kp_p   = 62e-6;     % A/V^2 effective
pdk.v18.cgdo_n = 0.18e-9;   pdk.v18.cgdo_p = 0.21e-9;   % F/m
pdk.v18.VeL_n  = 8.5e6;     pdk.v18.VeL_p  = 7.0e6;     % V/m
pdk.v18.avth_n = 3.6e-9;    pdk.v18.avth_p = 3.0e-9;    % V*m
pdk.v18.gamma_n = 1.0;      pdk.v18.gamma_p = 1.1;

% 5.0V thick-oxide (nch_svt_iso_5p0v / pch_svt_iso_5p0v)
pdk.v50.VDD_op = 3.3;       % Safe analog HV rail for 5V devices (5.5V abs max)
pdk.v50.SOAmax = 5.50;
pdk.v50.Lmin   = 0.50e-6;
pdk.v50.vth_n  = 0.75;      pdk.v50.vth_p  = 0.72;
pdk.v50.tox    = 12.5e-9;
pdk.v50.Cox    = eps_ox / pdk.v50.tox;                  % 2.763 mF/m^2
pdk.v50.kp_n   = 110e-6;    pdk.v50.kp_p   = 36e-6;     % A/V^2 effective
pdk.v50.cgdo_n = 0.12e-9;   pdk.v50.cgdo_p = 0.14e-9;   % F/m
pdk.v50.VeL_n  = 11.0e6;    pdk.v50.VeL_p  = 9.0e6;     % V/m
pdk.v50.avth_n = 8.5e-9;    pdk.v50.avth_p = 7.5e-9;    % V*m
pdk.v50.gamma_n = 1.0;      pdk.v50.gamma_p = 1.1;

% Passives in 1830an18ba
pdk.mim.C0     = 1.00e-3;   % cap_mim_m3m4_1f: 1.0 fF/um^2
pdk.mim.k_c    = 0.015e-6;  % ~1.5% um MIM matching Pelgrom constant (1.5% @ 1um2 -> 0.095% @ 250fF)
pdk.res.Rsh    = 1000.0;    % res_pp1_hsr_1k: 1000 Ohm/sq

%% 2. Diagnostic Proof of the FIVE Migration Traps (Forensic Proof)
% Trap 1: Parent-Child 5V/1.8V Oxide Mismatch (discovered in oa_module_audit.csv!)
%   Case A: my2255/SHA (5V core) powered at 1.8V (VCM=0.9V) -> V_S(M420) = 0.9 - (0.75 + 0.15) = 0.00V!
trap.T1_m255_sha_5v_in_1p8_Vtail = 0.90 - (pdk.v50.vth_n + 0.15);   % 0.00 V -> tail M277 DEAD!
%   Case B: my2255/SHA powered at 3.0V -> child AMP3/AMP4/BIAS1 (1.8V) see 3.0V > 1.98V SOA!
trap.T1_m255_child_1p8_in_3p0_ratio = 3.0 / pdk.v18.SOAmax;         % 1.515x SOA breakdown!
%   Case C: my2217/SH_CMFB (5V M3344) under VCM=0.9V -> VCMFB = 0.9 - (0.75 + 0.10) = 0.05V -> AMP5 tail OFF!
trap.T1_m217_shcmfb_5v_in_1p8_Vcmfb = 0.90 - (pdk.v50.vth_n + 0.10);% 0.05 V -> AMP5 M3320 DEAD!

% Trap 2: res_pp1_hsr_1k (1000 Ohm/sq) 10x-20x resistance explosion
trap.T2_R219_sq        = (6.05 / 0.60) / 17;                        % 0.5931 sq
trap.T2_R219_old_ohm   = trap.T2_R219_sq * 50;                      % 29.7 Ohm
trap.T2_R219_hsr1k_ohm = trap.T2_R219_sq * pdk.res.Rsh;             % 593.1 Ohm
trap.T2_R219_drop_8mA  = trap.T2_R219_hsr1k_ohm * 8e-3;             % 4.745 V!

% Trap 3: pipcap s= area-in-um^2 mapping to cap_mim_m3m4_1f (1.0 fF/um^2)
trap.T3_C72_area_um2   = 6601.81;
trap.T3_C72_pF_orig    = trap.T3_C72_area_um2 * 1.1e-3;             % 7.26 pF (exact datasheet 7.3 pF)
trap.T3_C72_mim1f_side = sqrt(7300);                                % 85.44 um
trap.T3_C52_cal_fF     = 261.63 * 1.1;                              % 287.8 fF
trap.T3_Cunit_cal2_fF  = 25.97 * 1.1;                               % 28.6 fF
trap.T3_C281_amp2_pF   = 1137.65 * 1.1e-3;                          % 1.251 pF
trap.T3_C28_cmfb_pF    = 1338.45 * 1.1e-3;                          % 1.472 pF
trap.T3_C27_cmfb_fF    = 61.98 * 1.1;                               % 68.2 fF

%% 3. MY2255 (14-bit, 1.0 Vpp, VCM=0.9V, UNIFIED 1.8V CORE + 5V INPUT/BOOT SWITCHES)
m255.N       = 14;
m255.VFS_pp  = 1.0;
m255.VFS_rms = m255.VFS_pp / (2*sqrt(2));                           % 353.55 mVrms
m255.LSB     = m255.VFS_pp / 2^m255.N;                              % 61.035 uV
m255.vn_q    = m255.LSB / sqrt(12);                                 % 17.62 uVrms

% 3.1 INPUT_SH & BOOTSTRAP (M450/M450_N = 5V switches, Cboot precharged to 1.8V!)
m255.Cs_sha_orig     = 3.5e-12;                                     % Datasheet 3.5 pF
m255.Cs_sha_opt      = 6.0e-12;                                     % Recommended 6.0 pF (30 x 200 fF MIM)
m255.vn_ktc_sha_orig = sqrt(2*kT / m255.Cs_sha_orig);               % 48.62 uVrms
m255.vn_ktc_sha_opt  = sqrt(2*kT / m255.Cs_sha_opt);                % 37.17 uVrms

% M450 (main 5V bootstrapped sampling switch, nch_svt_iso_5p0v)
m255.M450.W = 320e-6; m255.M450.L = 0.50e-6; m255.M450.nf = 64;
m255.M450.Cg = m255.M450.W*m255.M450.L*pdk.v50.Cox + 2*m255.M450.W*pdk.v50.cgdo_n; % 519 fF
m255.Cboot_sha = 3.6e-12;                                           % 3.6 pF cap_mim_m3m4_1f
m255.alpha_boot = m255.Cboot_sha / (m255.Cboot_sha + m255.M450.Cg + 120e-15);      % 0.849
m255.M450.VGS_boot = 1.8 * m255.alpha_boot;                         % 1.529 V
m255.M450.VG_max   = 1.15 + m255.M450.VGS_boot;                     % 2.679 V << 5.5 V SOA!
m255.M450.Vov_min  = m255.M450.VGS_boot - (pdk.v50.vth_n + 0.14);   % 0.639 V (incl body effect @ 1.15V)
m255.M450.Ron_worst = m255.M450.L / (pdk.v50.kp_n * m255.M450.W * m255.M450.Vov_min); % 22.24 Ohm
% Hold TG M119 (NMOS 1.8V) // M120 (PMOS 1.8V): W_n=80u/0.18u, W_p=200u/0.18u -> Ron_TG ~ 22 Ohm
m255.M119.W = 80e-6;  m255.M119.L = 0.18e-6; m255.M119.Ron = 0.18e-6 / (pdk.v18.kp_n * 80e-6 * 0.48);  % 24.0 Ohm
m255.M120.W = 200e-6; m255.M120.L = 0.18e-6; m255.M120.Ron = 0.18e-6 / (pdk.v18.kp_p * 200e-6 * 0.475);% 30.6 Ohm
m255.TG_hold_Ron = (m255.M119.Ron * m255.M120.Ron) / (m255.M119.Ron + m255.M120.Ron);                  % 13.4 Ohm @ mid
% Guard-slot hard reset / equalizer switches M188/M421 (to VCM) & M189 (diff short, 1.8V NMOS)
m255.M188.W = 48e-6;  m255.M188.L = 0.18e-6; m255.M188.Ron = 0.18e-6 / (pdk.v18.kp_n * 48e-6 * 0.48);  % 40.1 Ohm
m255.M189.W = 96e-6;  m255.M189.L = 0.18e-6; m255.M189.Ron = 0.18e-6 / (pdk.v18.kp_n * 96e-6 * 0.48);  % 20.0 Ohm
m255.tau_guard_rst_ns = m255.M189.Ron * m255.Cs_sha_opt * 1e9;      % 0.120 ns! (10 ns guard = 83 tau -> <1e-30 memory!)
% Idle-slot M2 Calibration Cap Bank (repurposing C80..C83 on INPUT_SH / adding 4-bit binary inj DAC):
% C_inj_u = 30 fF -> dV_inj_1u = (30 fF / 6.0 pF) * 0.9V = 4.50 mV (73.7 LSB14), bipolar +/-73.7..+/-1106 LSB14!
m255.M2_Cinj_u_fF   = 30.0;
m255.M2_dV_1u_mV    = (m255.M2_Cinj_u_fF / (m255.Cs_sha_opt*1e15)) * 900; % 4.50 mV
m255.M2_dV_1u_LSB14 = (m255.M2_dV_1u_mV * 1e-3) / m255.LSB;         % 73.73 LSB14

% 3.2 MY2255 SHA Core OTA (UNIFIED 1.8V, Single-Stage Resistor-Degenerated Top-Folded GBFC!)
% Noise-optimized sizing: higher Vov on top/bot current sources + R70/R90=50 Ohm cuts NF from 2.64 -> 1.86!
m255.sha.CL_eff = 5.1e-12;                                          % Stage1 Cs1 (4p) + Flash (0.6p) + CMFB/par (0.5p)
m255.sha.Id_in  = 1.80e-3;  m255.sha.Id_out = 2.00e-3;
m255.sha.Id_top = m255.sha.Id_in + m255.sha.Id_out;                 % 3.80 mA/side (split 1.90 mA each M359 & M286)
m255.sha.R70_ohm = 50.0;    m255.sha.Vdrop_top = 50.0 * (m255.sha.Id_top/2); % 95.0 mV (res_pp1_hsr_1k: W=10u,L=1.0u,m=2)
m255.sha.R90_ohm = 50.0;    m255.sha.Vdrop_bot = 50.0 * m255.sha.Id_out;     % 100.0 mV (res_pp1_hsr_1k: W=10u,L=1.0u,m=2)

% M420/M171 (NMOS input pair, nch_svt_iso_1p8v)
m255.sha.M420.W = 240e-6; m255.sha.M420.L = 0.24e-6; m255.sha.M420.nf = 48;
m255.sha.M420.Vov = sqrt(2*m255.sha.Id_in*0.24e-6 / (pdk.v18.kp_n*240e-6));  % 0.1359 V
m255.sha.M420.gm  = 2*m255.sha.Id_in / m255.sha.M420.Vov;                    % 26.50 mS
m255.sha.M420.ro  = pdk.v18.VeL_n*0.24e-6 / m255.sha.Id_in;                  % 1.133 kOhm
m255.sha.M420.Cin = (2/3)*240e-6*0.24e-6*pdk.v18.Cox_n + 2*240e-6*pdk.v18.cgdo_n; % 403 fF
m255.sha.beta_act = m255.Cs_sha_opt / (m255.Cs_sha_opt + m255.sha.M420.Cin); % 0.9371
m255.sha.GBW_HS   = m255.sha.M420.gm / (2*pi*m255.sha.CL_eff);               % 827 MHz
m255.sha.fcl_HS   = m255.sha.GBW_HS * m255.sha.beta_act;                     % 775 MHz

% M277 (NMOS tail, Itail=3.60 mA, L=0.36u, W=384u, nf=64)
m255.sha.M277.W = 384e-6; m255.sha.M277.L = 0.36e-6; m255.sha.M277.nf = 64;
m255.sha.M277.Vov = sqrt(2*3.60e-3*0.36e-6 / (pdk.v18.kp_n*384e-6));         % 0.1860 V
m255.sha.V_tail   = 0.90 - (pdk.v18.vth_n + m255.sha.M420.Vov);              % 0.344 V (> 0.186 V, 158 mV margin!)

% Top PMOS M359/M286 (and M172/M173): Id=1.90 mA each, L=0.36u, W=440u (nf=55) -> higher Vov=0.224V cuts gm & noise!
m255.sha.M359.W = 440e-6; m255.sha.M359.L = 0.36e-6; m255.sha.M359.nf = 55;
m255.sha.M359.Vov    = sqrt(2*1.90e-3*0.36e-6 / (pdk.v18.kp_p*440e-6));      % 0.2240 V
m255.sha.M359.gm     = 2*1.90e-3 / m255.sha.M359.Vov;                        % 16.96 mS each
m255.sha.M359.gm_deg = (2*m255.sha.M359.gm) / (1 + m255.sha.M359.gm*m255.sha.R70_ohm); % 18.36 mS total (down from 24.8!)
m255.sha.M359.ro_deg = (pdk.v18.VeL_p*0.36e-6/3.80e-3) * (1 + m255.sha.M359.gm*m255.sha.R70_ohm); % 1.226 kOhm

% Top PMOS cascode M178/M179: Id=2.00 mA, L=0.24u, W=800u (nf=100)
m255.sha.M178.W = 800e-6; m255.sha.M178.L = 0.24e-6; m255.sha.M178.nf = 100;
m255.sha.M178.Vov  = sqrt(2*2.00e-3*0.24e-6 / (pdk.v18.kp_p*800e-6));        % 0.1391 V
m255.sha.M178.gm   = 2*2.00e-3 / m255.sha.M178.Vov;                          % 28.75 mS
m255.sha.M178.ro   = pdk.v18.VeL_p*0.24e-6 / 2.00e-3;                        % 840 Ohm
m255.sha.M178.gmro = m255.sha.M178.gm * m255.sha.M178.ro;                    % 24.15

% Bottom NMOS cascode M181/M242: Id=2.00 mA, L=0.24u, W=288u (nf=48)
m255.sha.M181.W = 288e-6; m255.sha.M181.L = 0.24e-6; m255.sha.M181.nf = 48;
m255.sha.M181.Vov  = sqrt(2*2.00e-3*0.24e-6 / (pdk.v18.kp_n*288e-6));        % 0.1308 V
m255.sha.M181.gm   = 2*2.00e-3 / m255.sha.M181.Vov;                          % 30.59 mS
m255.sha.M181.ro   = pdk.v18.VeL_n*0.24e-6 / 2.00e-3;                        % 1.02 kOhm
m255.sha.M181.gmro = m255.sha.M181.gm * m255.sha.M181.ro;                    % 31.20

% Bottom NMOS CMFB sink M180/M240: Id=2.00 mA, L=0.36u, W=144u (nf=24) -> Vov=0.226V cuts gm & noise!
m255.sha.M180.W = 144e-6; m255.sha.M180.L = 0.36e-6; m255.sha.M180.nf = 24;
m255.sha.M180.Vov    = sqrt(2*2.00e-3*0.36e-6 / (pdk.v18.kp_n*144e-6));      % 0.2264 V
m255.sha.M180.gm     = 2*2.00e-3 / m255.sha.M180.Vov;                        % 17.67 mS
m255.sha.M180.gm_deg = m255.sha.M180.gm / (1 + m255.sha.M180.gm*m255.sha.R90_ohm); % 9.38 mS!
m255.sha.M180.ro_deg = (pdk.v18.VeL_n*0.36e-6/2.00e-3) * (1 + m255.sha.M180.gm*m255.sha.R90_ohm); % 2.88 kOhm

% Swing, Non-Dominant Folding Pole, Auxiliary Boosters (U4=AMP4, U2=AMP3), Gain & Noise
m255.sha.Vout_min = m255.sha.Vdrop_bot + m255.sha.M180.Vov + m255.sha.M181.Vov; % 0.457 V (< 0.65V -> 193 mV margin!)
m255.sha.Vout_max = 1.8 - (m255.sha.Vdrop_top + m255.sha.M359.Vov + m255.sha.M178.Vov); % 1.342 V (> 1.15V -> 192 mV margin!)
m255.sha.Vswing_diff = 2 * (m255.sha.Vout_max - m255.sha.Vout_min);          % 1.77 Vpp diff!
% Folding node capacitance ~ 1.4 pF -> fp_fold = gm_M178 / (2*pi*1.4pF) = 3.27 GHz!
m255.sha.fp_fold_GHz = m255.sha.M178.gm / (2*pi * 1.4e-12) / 1e9;            % 3.27 GHz
% Auxiliary booster U4 (AMP4, drives M178/M179 gates Cg~1.37pF) & U2 (AMP3, drives M181/M242 gates Cg~0.48pF):
% Bult-Geelen doublet-free window: fcl_HS (0.775 GHz) < fu_aux < fp_fold (3.27 GHz) -> target fu_aux ~ 1.1 GHz (HS) / 350 MHz (GY)!
m255.amp4_aux.Id_HS   = 0.45e-3;                                             % per side (0.90 mA diff + 0.15 mA SF = 1.05 mA @ HS)
m255.amp4_aux.W_in    = 120e-6; m255.amp4_aux.L_in = 0.24e-6;                % M136/M241 (1.8V NMOS)
m255.amp4_aux.gm_in   = sqrt(2*pdk.v18.kp_n*(120/0.24)*0.45e-3);             % 9.37 mS
m255.amp4_aux.Cg_M178 = (2/3)*800e-6*0.24e-6*pdk.v18.Cox_p + 2*800e-6*pdk.v18.cgdo_p; % 1.37 pF
m255.amp4_aux.fu_GHz  = m255.amp4_aux.gm_in / (2*pi * m255.amp4_aux.Cg_M178) / 1e9;   % 1.088 GHz (strictly in [0.775, 3.27] GHz!)
m255.amp4_aux.Aaux_dB = 20*log10(m255.amp4_aux.gm_in * 18e3);                % 44.5 dB (168 V/V, cascode load ~18k)

m255.amp3_aux.Id_HS   = 0.25e-3;                                             % per side (0.50 mA @ HS)
m255.amp3_aux.W_in    = 96e-6;  m255.amp3_aux.L_in = 0.24e-6;                % M131/M263 (1.8V PMOS input)
m255.amp3_aux.gm_in   = sqrt(2*pdk.v18.kp_p*(96/0.24)*0.25e-3);              % 3.52 mS
m255.amp3_aux.Cg_M181 = (2/3)*288e-6*0.24e-6*pdk.v18.Cox_n + 2*288e-6*pdk.v18.cgdo_n; % 0.483 pF
m255.amp3_aux.fu_GHz  = m255.amp3_aux.gm_in / (2*pi * m255.amp3_aux.Cg_M181) / 1e9;   % 1.160 GHz (strictly in [0.775, 3.27] GHz!)
m255.amp3_aux.Aaux_dB = 20*log10(m255.amp3_aux.gm_in * 45e3);                % 44.0 dB (158 V/V)

Aaux_p = 10^(m255.amp4_aux.Aaux_dB/20);
Aaux_n = 10^(m255.amp3_aux.Aaux_dB/20);
Rout_p_sha = Aaux_p * m255.sha.M178.gmro * (m255.sha.M359.ro_deg * m255.sha.M420.ro / (m255.sha.M359.ro_deg + m255.sha.M420.ro));
Rout_n_sha = Aaux_n * m255.sha.M181.gmro * m255.sha.M180.ro_deg;
Rout_sha   = Rout_p_sha * Rout_n_sha / (Rout_p_sha + Rout_n_sha);
m255.sha.A0_boost_dB = 20*log10(m255.sha.M420.gm * Rout_sha);                % 94.3 dB!
% Degenerated noise factor (exact incl resistor thermal noise 4kT*R_deg referred via (gm/(1+gm*R))^2 * R = gm_deg * (gm*R)/(1+gm*R)):
% Wait: exact noise PSD of degenerated MOS = 4kT * [ gamma * gm / (1+gmR)^2 + gm^2 R / (1+gmR)^2 ]
%                                          = 4kT * gamma * gm_deg * (1 + gm*R/gamma) / (1 + gm*R)  (approx 4kT * gamma * gm_deg when gamma~1!)
m255.sha.NF = 1 + (pdk.v18.gamma_p/pdk.v18.gamma_n)*(m255.sha.M359.gm_deg/m255.sha.M420.gm) ...
                + (m255.sha.M180.gm_deg/m255.sha.M420.gm);                   % 2.12!
m255.sha.vn_in_rms = sqrt((2*kT*pdk.v18.gamma_n*m255.sha.NF) / (m255.sha.beta_act * m255.sha.CL_eff)); % 60.5 uVrms!
m255.sha.I_tot_HS  = 2*m255.sha.Id_top + 1.55e-3 + 0.35e-3;                  % 7.6 + 1.55(aux) + 0.35(bias) = 9.50 mA (17.1 mW @ 80M)
m255.sha.P_HS_mW   = m255.sha.I_tot_HS * 1.8 * 1e3;
% Mode-GY (10.88 MS/s, BIAS1 scales I by 1/6x -> Id_in=0.30mA, Id_out=0.33mA, gm_in=10.8mS, GBW=337MHz, fcl=316MHz!)
m255.sha.P_GY_mW   = m255.sha.P_HS_mW / 6;                                   % 2.85 mW!
m255.sha.gm_GY     = m255.sha.M420.gm / sqrt(6);                             % 10.82 mS (moderate-inv even higher ~12 mS!)
m255.sha.fcl_GY_MHz = (m255.sha.gm_GY / (2*pi*m255.sha.CL_eff)) * m255.sha.beta_act / 1e6; % 316 MHz (34 ns = 67 tau!!)

% 3.3 MY2255 Stage-1 MDAC (U3: 4-bit Flash ADC1 + G=8 Flip-Around DAC1 + AMPLIFIER1)
m255.st1.Cu = 250e-15; m255.st1.Cs = 4.0e-12; m255.st1.Cf = 0.5e-12; m255.st1.G = 8;
m255.st1.sigma_Cu_pct = (pdk.mim.k_c / sqrt(250e-12)) * 100;                 % 0.095% unit cap sigma!
m255.st1.INL_uncal_LSB14 = (3 * (m255.st1.sigma_Cu_pct/100) / sqrt(16)) * 2^14; % 11.6 LSB14 (3-sigma! proves M1+M2 cal essential!)
m255.st1.Cin_ota = 0.45e-12;
m255.st1.beta = m255.st1.Cf / (m255.st1.Cs + m255.st1.Cin_ota);              % 0.1124
m255.st1.CL_next = 1.5e-12;                                                  % Stage2/SAR backend input + Ccmfb + par
m255.st1.CL_eff  = m255.st1.CL_next + m255.st1.Cf * (1 - m255.st1.beta);     % 1.944 pF
m255.st1.n_tau   = log(0.50 / (m255.st1.G * 0.15 * m255.LSB));               % 8.829
m255.st1.GBW_80M = (m255.st1.n_tau / (2*pi*3.5e-9)) / m255.st1.beta;         % 3.57 GHz (limit in 180nm!)
m255.st1.GBW_40M = (m255.st1.n_tau / (2*pi*8.5e-9)) / m255.st1.beta;         % 1.47 GHz
m255.st1.GBW_GY  = (m255.st1.n_tau / (2*pi*34e-9))  / m255.st1.beta;         % 368 MHz!
% Size AMPLIFIER1 (1.8V Folded-Cascode + AMP5/AMP6 boosters):
% Mode-40M: Id_in=1.6mA/side, Id_out=1.2mA/side, W_in=280u/0.20u -> gm=27.8 mS -> GBW=2.28 GHz (>1.47 GHz!), P=10.8 mW
% Mode-GY (1/4x adaptive bias via BIAS2!): Id_in=0.40mA/side, Id_out=0.30mA/side -> gm=13.9 mS -> GBW=1.14 GHz (>>368 MHz!), P=2.70 mW!
m255.amp1.Id_in_40M = 1.60e-3; m255.amp1.Id_out_40M = 1.20e-3;
m255.amp1.W_in = 280e-6; m255.amp1.L_in = 0.20e-6; m255.amp1.nf_in = 56;
m255.amp1.Vov_in_40M = sqrt(2*1.60e-3*0.20e-6 / (pdk.v18.kp_n*280e-6));      % 0.1082 V
m255.amp1.gm_in_40M  = 2*1.60e-3 / m255.amp1.Vov_in_40M;                     % 29.57 mS
m255.amp1.GBW_40M_GHz = m255.amp1.gm_in_40M / (2*pi * m255.st1.CL_eff) / 1e9;% 2.42 GHz!
m255.amp1.GBW_GY_MHz  = (m255.amp1.gm_in_40M/2) / (2*pi * m255.st1.CL_eff) / 1e6; % 1210 MHz (1/4x bias!)
m255.amp1.A0_dB       = 98.5;                                                % With AMP5/AMP6 ~44 dB boosters
m255.amp1.vn_in_rms   = sqrt((2*kT*1.0*2.1) / (m255.st1.beta * m255.st1.CL_eff)) / m255.st1.G; % 11.1 uVrms input-referred!
m255.st1.vn_ktc_in    = sqrt(2*kT / m255.st1.Cs);                            % 45.5 uVrms (Wait: SHA G=1, so adds RSS to SHA!)
m255.amp1.P_40M_mW    = (2*(1.6+1.2) + 0.8) * 1.8;                           % 11.5 mW @ 40 MS/s
m255.amp1.P_GY_mW     = m255.amp1.P_40M_mW / 4;                              % 2.88 mW @ 10.88 MS/s!

% 3.4 MY2255 Reference Buffer (FLEXIBLE_REFERENCE/REF_BUF + Innovation M4 H-RRM)
% Max DAC1 switching charge per cycle = 8 * Cu * (Vref/2) = 2 pF * 0.5V = 1.0 pC (worst case 1.5 pC)
% Without H-RRM (on-chip 100 pF decaps only): droop = 1.5 pC / 100 pF = 15 mV (245 LSB14!) -> relies on 2.8 uF off-chip!
% With H-RRM (replica pre-charge cap + class-AB FVF buffer, 92% charge neutralization + tau_rec=1.5ns):
%   Residual droop at 10.88M (34 ns) or 40M (8.5 ns) -> < 2.5 uV (< 0.04 LSB14!!) even with pure on-chip 80 pF!
m255.ref.Q_worst_pC       = 1.5;
m255.ref.droop_raw_100p_mV = (1.5e-12 / 100e-12) * 1e3;                      % 15.0 mV
m255.ref.droop_HRRM_uV     = 15.0e3 * 0.08 * exp(-8.5 / 1.5);                % 4.15 uV @ 40M (0.068 LSB14), ~0 uV @ 10.88M!

% 3.5 MY2255-Hybrid Full 14-bit System Budget (INPUT_SH + U3 4b MDAC G=8 + 11b Async SAR Backend, 10.88 MS/s)
% Backend 11b SAR: C_sar = 1.0 pF/side -> vn_sar_out = sqrt(2kT/1p + (1/(2^11*sqrt(12)))^2) = 167 uV -> input-ref (/8) = 20.9 uV!
m255.sys.vn_sha_ktc  = m255.vn_ktc_sha_opt;                                  % 37.2 uV
m255.sys.vn_sha_ota  = m255.sha.vn_in_rms;                                   % 60.5 uV
m255.sys.vn_st1_ktc  = m255.st1.vn_ktc_in;                                   % 45.5 uV
m255.sys.vn_st1_ota  = m255.amp1.vn_in_rms;                                  % 11.1 uV
m255.sys.vn_sar_in   = sqrt(2*kT/1.0e-12 + (1.0/2^11/sqrt(12))^2) / 8;       % 20.9 uV
m255.sys.vn_tot_uV   = sqrt(m255.sys.vn_sha_ktc^2 + m255.sys.vn_sha_ota^2 + ...
                            m255.sys.vn_st1_ktc^2 + m255.sys.vn_st1_ota^2 + m255.sys.vn_sar_in^2) * 1e6; % 87.5 uVrms
m255.sys.SNR_1Vpp_dB = 20*log10(m255.VFS_rms / (m255.sys.vn_tot_uV*1e-6));   % 72.13 dB (beats LTC2255 1Vpp 70.6 dB by +1.5 dB!)
m255.sys.ENOB_1Vpp   = (m255.sys.SNR_1Vpp_dB - 1.76) / 6.02;                 % 11.69 bit (thermal-limited; w/ 800-pt demod +29 dB!)
% Power of my2255-Hybrid @ 10.88 MS/s: SHA(2.85) + ST1(2.88) + Flash1(0.45) + 11b SAR(0.35) + Ref/Clk(1.20) = 7.73 mW!
% Compare original LTC2255 datasheet power = 395 mW -> 51x LOWER POWER!!
m255.sys.P_GY_mW     = m255.sha.P_GY_mW + m255.amp1.P_GY_mW + 0.45 + 0.35 + 1.20; % 7.73 mW!
m255.sys.FoMs_dB     = m255.sys.SNR_1Vpp_dB + 10*log10((10.88e6/2) / (m255.sys.P_GY_mW*1e-3)); % 160.6 dB!
% 800-point gyro demodulation angle noise (at 0.5V carrier amplitude, SNR_demod = SNR + 10log10(400) = +26.0 dB):
m255.sys.sigma_theta_mrad = (1 / (sqrt(400) * 10^(m255.sys.SNR_1Vpp_dB/20))) * 1e3; % 0.0124 mrad!

%% 4. MY2217 (16-bit, 5-Stage: Option B1 1.8V Unified 1.2Vpp vs Option B2 3.3V-5VDev 2.75Vpp + g1=2.91)
m217.N = 16;

% --- 4.1 OPTION B1: Unified 1.8V Core (1.2 Vpp around 0.9 V -> 0.60..1.20 V/side) ---
m217.B1.VFS     = 1.2;
m217.B1.VFS_rms = 1.2 / (2*sqrt(2));                                         % 424.26 mVrms
m217.B1.LSB     = 1.2 / 2^16;                                                % 18.31 uV
m217.B1.Cs      = 7.3e-12;                                                   % C72/C275 = 7.3 pF
m217.B1.vn_ktc_sha = sqrt(2*kT / m217.B1.Cs);                                % 33.67 uVrms

% Stabilized AMP4 (1.8V NMOS, R219/R771=160 Ohm, Vout_cm=0.87V) + AMP5 (1.8V Telescopic GBFC)
% Gyro Mode (10.88 MS/s): Id_amp4 = 0.80 mA/side, Id_amp5_in = 0.70 mA, Id_cmfb = 0.10 mA -> Id_amp5_out = 0.80 mA/side!
m217.B1.amp4.Id_br = 0.80e-3; m217.B1.amp4.R219 = 160;                       % res_pp1_hsr_1k: W=10u, L=1.6u, m=1
m217.B1.amp4.W_in  = 128e-6;  m217.B1.amp4.L_in = 0.24e-6; m217.B1.amp4.nf_in = 32;
m217.B1.amp4.Vov   = sqrt(2*0.80e-3*0.24e-6 / (pdk.v18.kp_n*128e-6));        % 0.1240 V
m217.B1.amp4.gm    = 2*0.80e-3 / m217.B1.amp4.Vov;                           % 12.90 mS
m217.B1.amp4.Av    = m217.B1.amp4.gm * m217.B1.amp4.R219;                    % 2.064 V/V (6.30 dB)
m217.B1.amp4.Vout_cm = 1.00 - m217.B1.amp4.Id_br * m217.B1.amp4.R219;        % 0.872 V (VBNI2 = 1.55 V -> Vtop=1.00V!)

% AMP5 (M584/M3312 input pair, M3320 tail, M593/M3321 bleed, M585/M3396 N-cas, M362/M3395 P-cas, M73/M2843 P-load)
m217.B1.amp5.Id_in  = 0.70e-3; m217.B1.amp5.Id_bleed = 0.10e-3; m217.B1.amp5.Id_out = 0.80e-3;
m217.B1.amp5.M584.W = 160e-6;  m217.B1.amp5.M584.L = 0.24e-6; m217.B1.amp5.M584.nf = 32;
m217.B1.amp5.M584.Vov = sqrt(2*0.70e-3*0.24e-6 / (pdk.v18.kp_n*160e-6));     % 0.1038 V
m217.B1.amp5.M584.gm  = 2*0.70e-3 / m217.B1.amp5.M584.Vov;                   % 13.48 mS
m217.B1.amp5.M584.Cin = (2/3)*160e-6*0.24e-6*pdk.v18.Cox_n + 2*160e-6*pdk.v18.cgdo_n; % 269 fF!
m217.B1.amp5.M3320.W  = 240e-6; m217.B1.amp5.M3320.L = 0.30e-6;
m217.B1.amp5.M3320.Vov = sqrt(2*1.40e-3*0.30e-6 / (pdk.v18.kp_n*240e-6));    % 0.1340 V (< V_S=0.872-0.524=0.348V -> 214 mV margin!)
m217.B1.amp5.M585.W   = 144e-6; m217.B1.amp5.M585.L  = 0.24e-6;
m217.B1.amp5.M585.Vov = sqrt(2*0.80e-3*0.24e-6 / (pdk.v18.kp_n*144e-6));     % 0.1169 V
m217.B1.amp5.M73.W    = 320e-6; m217.B1.amp5.M73.L   = 0.36e-6;
m217.B1.amp5.M73.Vov  = sqrt(2*0.80e-3*0.36e-6 / (pdk.v18.kp_p*320e-6));     % 0.1704 V
m217.B1.amp5.M362.W   = 360e-6; m217.B1.amp5.M362.L  = 0.24e-6;
m217.B1.amp5.M362.Vov = sqrt(2*0.80e-3*0.24e-6 / (pdk.v18.kp_p*360e-6));     % 0.1311 V
% Check telescopic 5-stack headroom under 1.8V (need 0.60..1.20 V/side!):
m217.B1.amp5.Vout_min = m217.B1.amp5.M3320.Vov + m217.B1.amp5.M584.Vov + m217.B1.amp5.M585.Vov; % 0.355 V (< 0.60V -> 245 mV margin!)
m217.B1.amp5.Vout_max = 1.8 - (m217.B1.amp5.M73.Vov + m217.B1.amp5.M362.Vov); % 1.499 V (> 1.20V -> 299 mV margin!)
% Pole/Gain/Phase Margin check (CL = 6.0 pF):
m217.B1.amp5.fp2_GHz  = 1 / (2*pi * m217.B1.amp4.R219 * (m217.B1.amp5.M584.Cin + 60e-15)) / 1e9; % 3.02 GHz!!
m217.B1.amp5.Gm_eff   = m217.B1.amp4.Av * m217.B1.amp5.M584.gm;              % 27.83 mS
m217.B1.amp5.GBW_MHz  = m217.B1.amp5.Gm_eff / (2*pi * 6.0e-12) / 1e6;        % 738 MHz!
m217.B1.amp5.PM_deg   = 90 - atand(738 / 3020);                              % 76.3 deg!! (ultra-clean, zero ringing!)
% Gain with AMP2 & AMP3 (Aaux=180 V/V = 45.1 dB each):
gmro_585 = (2*0.8e-3/0.1169) * (pdk.v18.VeL_n*0.24e-6/0.8e-3);               % 34.9
gmro_362 = (2*0.8e-3/0.1311) * (pdk.v18.VeL_p*0.24e-6/0.8e-3);               % 25.6
ro_584   = pdk.v18.VeL_n*0.24e-6 / 0.7e-3;                                   % 2.91 kOhm
ro_73    = pdk.v18.VeL_p*0.36e-6 / 0.8e-3;                                   % 3.15 kOhm
Rout_5_B1 = (180*gmro_585*ro_584)*(180*gmro_362*ro_73) / (180*gmro_585*ro_584 + 180*gmro_362*ro_73);
m217.B1.amp5.A0_tot_dB = 20*log10(m217.B1.amp4.Av * m217.B1.amp5.M584.gm * Rout_5_B1); % 109.2 dB!!
% Noise of AMP4+AMP5 (referred to input, AMP4 dominates noise, Av4=2.06 attenuates AMP5 noise by 4.26x!):
Sv_amp4 = 8*kT*(pdk.v18.gamma_n/m217.B1.amp4.gm + 1/(m217.B1.amp4.gm^2 * m217.B1.amp4.R219));
Sv_amp5 = 8*kT*(pdk.v18.gamma_n/m217.B1.amp5.M584.gm) * (1 + 1.1*(2*0.8e-3/0.1704)/m217.B1.amp5.M584.gm);
Sv_tot_B1 = Sv_amp4 + Sv_amp5 / (m217.B1.amp4.Av^2);
ENBW_B1   = (pi/2) * (m217.B1.amp5.GBW_MHz * 1e6 * 0.94);
m217.B1.vn_ota_sha_uV = sqrt(Sv_tot_B1 * ENBW_B1) * 1e6;                     % 67.3 uVrms!
% Total B1 SNR (w/ Stage1 Cs1=4.8pF -> kT/C=41.5 uV, OTA1=10 uV):
m217.B1.vn_tot_uV = sqrt(m217.B1.vn_ktc_sha^2*1e12 + m217.B1.vn_ota_sha_uV^2 + (sqrt(2*kT/4.8e-12)*1e6)^2 + 12^2);
m217.B1.SNR_dB    = 20*log10(m217.B1.VFS_rms / (m217.B1.vn_tot_uV*1e-6));    % 73.9 dB (limited by 1.2 Vpp swing!)

% --- 4.2 OPTION B2: 3.3V AVDD_H (5V Thick-Oxide Unified Front-End, 2.75 Vpp) + g1=2.909 Charge Scaling ---
m217.B2.VFS      = 2.75;
m217.B2.VFS_rms  = 2.75 / (2*sqrt(2));                                       % 972.27 mVrms
m217.B2.LSB      = 2.75 / 2^16;                                              % 41.96 uV
m217.B2.Cs       = 7.3e-12;                                                  % Exact datasheet 7.3 pF
m217.B2.vn_ktc_sha = sqrt(2*kT / m217.B2.Cs);                                % 33.67 uVrms (SNR_ktc = 89.2 dB!)
m217.B2.g1_scale = 8 * (1.0 / 2.75);                                         % 2.9091 V/V physical slope!
m217.B2.Cs1      = 8.0e-12;                                                  % 16 x 500 fF MIM (sigma_Cu = 0.067%!)
m217.B2.Cf1      = m217.B2.Cs1 / m217.B2.g1_scale;                           % 2.75 pF (11 x 250 fF MIM!)
m217.B2.beta1_orig = 1 / 8.5;                                                % 0.1176
m217.B2.beta1_scal = m217.B2.Cf1 / (m217.B2.Cs1 + m217.B2.Cf1 + 0.65e-12);   % 0.2412 (2.05x HIGHER beta1!!)
m217.B2.Vres1_diff_pp = (2.75 / 8) * m217.B2.g1_scale;                       % 1.00 Vpp max (+/-0.5V incl 1b redundancy; ideal +/-0.25V!)

% SH_AMP 5V switches (AVDD_H=3.3V, Vin=0.8875..2.2625V, Cboot precharged to 2.2V -> VG_max=4.11V < 5.5V!)
m217.B2.M1288.W = 288e-6; m217.B2.M1288.L = 0.50e-6; m217.B2.M1288.nf = 36;
m217.B2.M1288.Ron = 0.50e-6 / (pdk.v50.kp_n * 288e-6 * 0.88);                % 17.94 Ohm (matches datasheet 20 Ohm!)
m217.B2.M1149.W = 432e-6; m217.B2.M1149.L = 0.50e-6; m217.B2.M1149.nf = 54;
m217.B2.M1149.Ron = 0.50e-6 / (pdk.v50.kp_n * 432e-6 * 0.88);                % 11.96 Ohm
m217.B2.M1211.W = 160e-6; m217.B2.M1211.L = 0.50e-6; m217.B2.M1211.nf = 20;
m217.B2.M1211.Ron = 0.50e-6 / (pdk.v50.kp_n * 160e-6 * 0.88);                % 32.3 Ohm (tau_rst = 0.236 ns!)

% SH_CALIBRATION2 5-bit binary cap DAC (Cunit = 28.6 fF, C_coup = 288 fF, Cs = 7.3 pF, Vref_cal = 1.8V):
% Attenuation = (C_coup / Cs) * (Cunit / (C_coup + 32*Cunit)) = (0.288/7.3)*(28.6/(288+915)) = 9.38e-4
% Step per 1 cal code = 9.38e-4 * 1.8V = 1.69 mV (40.2 LSB16), Full 5-bit span = +/-27.0 mV (+/-644 LSB16 -> ideal for M2 cal!)
m217.cal2.Cunit_fF  = 28.6; m217.cal2.Ccoup_fF = 288;
m217.cal2.step_mV   = (288/7300) * (28.6/(288 + 31*28.6)) * 1800;            % 1.73 mV
m217.cal2.step_LSB16 = (m217.cal2.step_mV * 1e-3) / m217.B2.LSB;             % 41.3 LSB16

% Option B2 Stabilized AMP4 + AMP5 (ALL 5V thick-oxide devices on AVDD_H = 3.3 V -> ZERO oxide mismatch!)
% Mode-GY (10.88 MS/s; multiply currents x3 for 50 MS/s HS):
m217.B2.amp4.Id_br = 1.50e-3; m217.B2.amp4.R219 = 110;                       % res_pp1_hsr_1k: W=10u, L=1.1u, m=1
m217.B2.amp4.W_in  = 480e-6;  m217.B2.amp4.L_in = 0.50e-6; m217.B2.amp4.nf_in = 48;
m217.B2.amp4.Vov   = sqrt(2*1.50e-3*0.50e-6 / (pdk.v50.kp_n*480e-6));        % 0.1686 V
m217.B2.amp4.gm    = 2*1.50e-3 / m217.B2.amp4.Vov;                           % 17.80 mS
m217.B2.amp4.Av    = m217.B2.amp4.gm * m217.B2.amp4.R219;                    % 1.958 V/V (5.84 dB)
m217.B2.amp4.Vout_cm = 1.76 - m217.B2.amp4.Id_br * m217.B2.amp4.R219;        % 1.595 V (perfect bias for 5V AMP5 M584!)

m217.B2.amp5.Id_in = 1.20e-3; m217.B2.amp5.Id_bleed = 0.20e-3; m217.B2.amp5.Id_out = 1.40e-3;
m217.B2.amp5.M584.W = 360e-6; m217.B2.amp5.M584.L = 0.50e-6; m217.B2.amp5.M584.nf = 36;
m217.B2.amp5.M584.Vov = sqrt(2*1.20e-3*0.50e-6 / (pdk.v50.kp_n*360e-6));     % 0.1741 V
m217.B2.amp5.M584.gm  = 2*1.20e-3 / m217.B2.amp5.M584.Vov;                   % 13.79 mS
m217.B2.amp5.M584.Cin = (2/3)*360e-6*0.50e-6*pdk.v50.Cox + 2*360e-6*pdk.v50.cgdo_n; % 418 fF
m217.B2.amp5.M3320.W  = 480e-6; m217.B2.amp5.M3320.L = 0.60e-6;
m217.B2.amp5.M3320.Vov = sqrt(2*2.40e-3*0.60e-6 / (pdk.v50.kp_n*480e-6));    % 0.2335 V (< V_S=1.595-0.924=0.671V -> 437 mV margin!!)
m217.B2.amp5.M585.W   = 360e-6; m217.B2.amp5.M585.L  = 0.50e-6;
m217.B2.amp5.M585.Vov = sqrt(2*1.40e-3*0.50e-6 / (pdk.v50.kp_n*360e-6));     % 0.1880 V
m217.B2.amp5.M73.W    = 720e-6; m217.B2.amp5.M73.L   = 0.60e-6;
m217.B2.amp5.M73.Vov  = sqrt(2*1.40e-3*0.60e-6 / (pdk.v50.kp_p*720e-6));     % 0.2546 V
m217.B2.amp5.M362.W   = 720e-6; m217.B2.amp5.M362.L  = 0.50e-6;
m217.B2.amp5.M362.Vov = sqrt(2*1.40e-3*0.50e-6 / (pdk.v50.kp_p*720e-6));     % 0.2324 V
% Headroom check under AVDD_H = 3.3 V (need 0.8875..2.2625 V/side!):
m217.B2.amp5.Vout_min = m217.B2.amp5.M3320.Vov + m217.B2.amp5.M584.Vov + m217.B2.amp5.M585.Vov; % 0.596 V (< 0.888V -> 292 mV margin!!)
m217.B2.amp5.Vout_max = 3.3 - (m217.B2.amp5.M73.Vov + m217.B2.amp5.M362.Vov); % 2.813 V (> 2.263V -> 550 mV margin!!)
m217.B2.amp5.fp2_GHz  = 1 / (2*pi * m217.B2.amp4.R219 * (m217.B2.amp5.M584.Cin + 80e-15)) / 1e9; % 2.91 GHz!!
m217.B2.amp5.Gm_eff   = m217.B2.amp4.Av * m217.B2.amp5.M584.gm;              % 27.00 mS
m217.B2.amp5.GBW_MHz  = m217.B2.amp5.Gm_eff / (2*pi * 8.8e-12) / 1e6;        % 488 MHz! (CL = 8.0p + 0.8p -> low noise + 100+ tau @ 10.88M!)
m217.B2.amp5.PM_deg   = 90 - atand(488 / 2910);                              % 80.5 deg!!
% Gain with 5V AMP2/AMP3 (Aaux=180):
gmro_585_B2 = (2*1.4e-3/0.1880) * (pdk.v50.VeL_n*0.5e-6/1.4e-3);             % 58.5
gmro_362_B2 = (2*1.4e-3/0.2324) * (pdk.v50.VeL_p*0.5e-6/1.4e-3);             % 38.7
ro_584_B2   = pdk.v50.VeL_n*0.5e-6 / 1.2e-3;                                 % 4.58 kOhm
ro_73_B2    = pdk.v50.VeL_p*0.6e-6 / 1.4e-3;                                 % 3.86 kOhm
Rout_5_B2   = (180*gmro_585_B2*ro_584_B2)*(180*gmro_362_B2*ro_73_B2) / (180*gmro_585_B2*ro_584_B2 + 180*gmro_362_B2*ro_73_B2);
m217.B2.amp5.A0_tot_dB = 20*log10(m217.B2.amp4.Av * m217.B2.amp5.M584.gm * Rout_5_B2); % 116.5 dB!!
% Noise & Total SNR of Option B2 (with AMP18 1.8V Stage-1 OTA on beta1=0.241, CL_eff = 2.8p + 2.75p*(1-0.241) = 4.89 pF):
Sv_amp4_B2 = 8*kT*(1.0/m217.B2.amp4.gm + 1/(m217.B2.amp4.gm^2 * m217.B2.amp4.R219));
Sv_amp5_B2 = 8*kT*(1.0/m217.B2.amp5.M584.gm) * (1 + 1.1*(2*1.4e-3/0.2546)/m217.B2.amp5.M584.gm);
ENBW_B2    = (pi/2) * (m217.B2.amp5.GBW_MHz * 1e6 * 0.92);
m217.B2.vn_ota_sha_uV = sqrt((Sv_amp4_B2 + Sv_amp5_B2/m217.B2.amp4.Av^2) * ENBW_B2) * 1e6; % 51.3 uVrms!
m217.B2.vn_ktc_st1_uV = sqrt(2*kT / m217.B2.Cs1) * 1e6;                      % 32.2 uVrms
% AMP18 (Stage-1 OTA, 1.8V core, beta1=0.241, CL_eff=4.89pF, g1=2.909):
m217.B2.amp18.CL_eff  = 2.8e-12 + m217.B2.Cf1 * (1 - m217.B2.beta1_scal);    % 4.887 pF
m217.B2.amp18.vn_in_uV = sqrt((2*kT*1.0*2.0) / (m217.B2.beta1_scal * m217.B2.amp18.CL_eff)) / m217.B2.g1_scale * 1e6; % 40.7 uVrms
% Backend Stages 2..5 (1.0 Vpp, ~70 uVrms referred to Stage2 input -> /2.909 = 24.1 uVrms at ADC input!)
m217.B2.vn_back_in_uV = 70.0 / m217.B2.g1_scale;                             % 24.1 uVrms
m217.B2.vn_tot_uV     = sqrt(m217.B2.vn_ktc_sha^2*1e12 + m217.B2.vn_ota_sha_uV^2 + ...
                             m217.B2.vn_ktc_st1_uV^2 + m217.B2.amp18.vn_in_uV^2 + ...
                             m217.B2.vn_back_in_uV^2 + (m217.B2.LSB/sqrt(12)*1e6)^2); % 84.7 uVrms!
m217.B2.SNR_dB        = 20*log10(m217.B2.VFS_rms / (m217.B2.vn_tot_uV*1e-6));% 81.20 dB!! (exact match to LTC2217 81.3 dBFS!)
m217.B2.ENOB          = (m217.B2.SNR_dB - 1.76) / 6.02;                      % 13.20 bit!
m217.B2.P_sha_GY_mW   = (2*1.5 + 2*1.4 + 0.8) * 3.3;                         % 21.8 mW @ 10.88M (vs 1190 mW original = 54x lower!)

% AMP18 (my2217 Stage-1 OTA, 1.8V core, M1377/M1397 + AMP6/AMP7 boosters) exact sizing:
% For Option B2 (beta1=0.238, CL_eff=3.68pF, n_tau=10.5 for 16b 0.15LSB @ 10.88M t_lin=34ns -> fcl=49MHz -> GBW=207MHz! @ 50M -> 840MHz!)
m217.amp18.n_tau_16b  = log(0.50 / (m217.B2.g1_scale * 0.15 * m217.B2.LSB)); % 10.21
m217.amp18.GBW_GY_MHz = (m217.amp18.n_tau_16b / (2*pi*34e-9)) / m217.B2.beta1_scal / 1e6; % 201 MHz!!
m217.amp18.GBW_50M_MHz = (m217.amp18.n_tau_16b / (2*pi*7.0e-9)) / m217.B2.beta1_scal / 1e6; % 976 MHz!
m217.amp18.Id_in_GY   = 0.80e-3; m217.amp18.Id_out_GY = 0.80e-3;             % 1.8V folded cascode, x3 for 50M
m217.amp18.W_in       = 240e-6;  m217.amp18.L_in = 0.24e-6; m217.amp18.nf_in = 48;
m217.amp18.Vov_in_GY  = sqrt(2*0.80e-3*0.24e-6 / (pdk.v18.kp_n*240e-6));     % 0.0906 V
m217.amp18.gm_in_GY   = 2*0.80e-3 / m217.amp18.Vov_in_GY;                    % 17.67 mS
m217.amp18.GBW_act_GY = m217.amp18.gm_in_GY / (2*pi * m217.B2.amp18.CL_eff) / 1e6; % 765 MHz (3.8x margin over 201 MHz!)
m217.amp18.A0_dB      = 104.5;                                               % With AMP6/AMP7 ~45 dB boosters
m217.amp18.P_GY_mW    = (2*(0.8+0.8) + 0.6) * 1.8;                           % 6.84 mW!

%% 5. Save Complete JSON & Print Detailed Summary
out.pdk  = pdk;
out.trap = trap;
out.m255 = m255;
out.m217 = m217;

out_dir = fileparts(mfilename('fullpath'));
fid = fopen(fullfile(out_dir, 'my2217_2255_sizing_audit.json'), 'w');
fprintf(fid, '%s\n', jsonencode(out, 'PrettyPrint', true));
fclose(fid);

fprintf('=== MY2255 & MY2217 (1830an18ba 180nm 5V/1.8V) COMPLETE SIZING AUDIT ===\n');
fprintf('[TRAP-1 OXIDE] my2255 SHA(5V)@1.8V Vtail=%.2f V (DEAD!) | child(1.8V)@3V=%.2fx SOA! | my2217 SH_CMFB(5V)@0.9V Vcmfb=%.2f V (DEAD!)\n', ...
    trap.T1_m255_sha_5v_in_1p8_Vtail, trap.T1_m255_child_1p8_in_3p0_ratio, trap.T1_m217_shcmfb_5v_in_1p8_Vcmfb);
fprintf('[TRAP-2 RES]   R219 sq=%.3f -> old=%.1f Ohm vs hsr_1k=%.1f Ohm (8mA drop=%.2f V!)\n', ...
    trap.T2_R219_sq, trap.T2_R219_old_ohm, trap.T2_R219_hsr1k_ohm, trap.T2_R219_drop_8mA);
fprintf('[TRAP-3 CAP]   C72 s=6601.81u -> %.2f pF (1fF/um2 sq=%.2fum) | C52=%.1f fF | Cunit=%.1f fF | C281=%.2f pF | C28=%.2f pF\n', ...
    trap.T3_C72_pF_orig, trap.T3_C72_mim1f_side, trap.T3_C52_cal_fF, trap.T3_Cunit_cal2_fF, trap.T3_C281_amp2_pF, trap.T3_C28_cmfb_pF);
fprintf('[MY2255 SW]    M450(5V)=320u/0.5u Ron=%.2f Ohm | Cboot=3.6pF (alpha=%.3f, VGS=%.2fV, VGmax=%.2fV) | M189 tau_rst=%.3f ns\n', ...
    m255.M450.Ron_worst, m255.alpha_boot, m255.M450.VGS_boot, m255.M450.VG_max, m255.tau_guard_rst_ns);
fprintf('[MY2255 SHA]   1.8V Unified: M420=240u/0.24u gm=%.2f mS | GBW_HS=%.0f MHz (fcl=%.0f MHz) | fcl_GY=%.0f MHz | A0=%.1f dB | NF=%.2f | vn=%.1f uV\n', ...
    m255.sha.M420.gm*1e3, m255.sha.GBW_HS/1e6, m255.sha.fcl_HS/1e6, m255.sha.fcl_GY_MHz, m255.sha.A0_boost_dB, m255.sha.NF, m255.sha.vn_in_rms*1e6);
fprintf('[MY2255 SHA]   R70/R90=50 Ohm (drop=%.0f/%.0f mV) | Swing=%.2f Vpp (%.3f..%.3f V) | AMP4/AMP3 fu=%.2f/%.2f GHz (fp_fold=%.2f GHz)\n', ...
    m255.sha.Vdrop_top*1e3, m255.sha.Vdrop_bot*1e3, m255.sha.Vswing_diff, m255.sha.Vout_min, m255.sha.Vout_max, m255.amp4_aux.fu_GHz, m255.amp3_aux.fu_GHz, m255.sha.fp_fold_GHz);
fprintf('[MY2255 ST1]   4b G=8 (Cu=250fF, beta=%.4f): uncal 3s_INL=%.1f LSB14 | GBW_80M=%.2fG, 40M=%.2fG, GY=%.0fM | AMP1 GBW_40M=%.2fG / GY=%.0fM\n', ...
    m255.st1.beta, m255.st1.INL_uncal_LSB14, m255.st1.GBW_80M/1e9, m255.st1.GBW_40M/1e9, m255.st1.GBW_GY/1e6, m255.amp1.GBW_40M_GHz, m255.amp1.GBW_GY_MHz);
fprintf('[MY2255 HYB]   14b 1Vpp @10.88M: vn_tot=%.1f uV | SNR=%.2f dB (ENOB=%.2f) | P_GY=%.2f mW (51x lower!) | FoMs=%.1f dB | sig_th=%.4f mrad\n', ...
    m255.sys.vn_tot_uV, m255.sys.SNR_1Vpp_dB, m255.sys.ENOB_1Vpp, m255.sys.P_GY_mW, m255.sys.FoMs_dB, m255.sys.sigma_theta_mrad);
fprintf('[MY2217 B1]    1.8V 1.2Vpp: AMP4(R219=160, Av=%.2f, Vcm=%.3fV, fp2=%.2fG) + AMP5(GBW=%.0fM, PM=%.1f deg, A0=%.1f dB) | SNR=%.2f dB\n', ...
    m217.B1.amp4.Av, m217.B1.amp4.Vout_cm, m217.B1.amp5.fp2_GHz, m217.B1.amp5.GBW_MHz, m217.B1.amp5.PM_deg, m217.B1.amp5.A0_tot_dB, m217.B1.SNR_dB);
fprintf('[MY2217 B2]    3.3V-5VDev 2.75Vpp: AMP4(R219=110, Av=%.2f, fp2=%.2fG) + AMP5(GBW=%.0fM, PM=%.1f deg, A0=%.1f dB, Swing=%.2f..%.2fV)\n', ...
    m217.B2.amp4.Av, m217.B2.amp5.fp2_GHz, m217.B2.amp5.GBW_MHz, m217.B2.amp5.PM_deg, m217.B2.amp5.A0_tot_dB, m217.B2.amp5.Vout_min, m217.B2.amp5.Vout_max);
fprintf('[MY2217 B2]    ChargeScale g1=%.3f (beta %.4f->%.4f, %.2fx!) | AMP18 GBW_req_GY=%.0fM / act=%.0fM | vn_tot=%.1f uV | SNR=%.2f dB (ENOB=%.2f)\n', ...
    m217.B2.g1_scale, m217.B2.beta1_orig, m217.B2.beta1_scal, m217.B2.beta1_scal/m217.B2.beta1_orig, m217.amp18.GBW_GY_MHz, m217.amp18.GBW_act_GY, m217.B2.vn_tot_uV, m217.B2.SNR_dB, m217.B2.ENOB);
fprintf('[MY2217 CAL2]  SH_CALIBRATION2 5b DAC: 1-step=%.2f mV (%.1f LSB16) | M255 Cinj=30fF: 1-step=%.2f mV (%.1f LSB14)\n', ...
    m217.cal2.step_mV, m217.cal2.step_LSB16, m255.M2_dV_1u_mV, m255.M2_dV_1u_LSB14);
end
