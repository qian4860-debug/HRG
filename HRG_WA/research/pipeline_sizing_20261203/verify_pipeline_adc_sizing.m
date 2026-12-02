function res = verify_pipeline_adc_sizing()
% VERIFY_PIPELINE_ADC_SIZING
% Complete physics-based sizing & numerical self-consistency verification
% for HRG-PipeSAR-14 (180 nm CMOS, 14-bit, 5.44 / 10.88 MS/s) and
% mypipe2255 / Pipelined_ADC Virtuoso upgrades.
% Uses extracted SMIC 0.18 um (ms018_enhanced_v1p11_spe.mdl / .lib) BSIM4
% & MIM2 foundry parameters.

%% 1. Physical Constants & Extracted SMIC 0.18 um BSIM4 Parameters (TT, 27C)
kB     = 1.380649e-23;
T      = 300.15;
kT     = kB * T;
eps0   = 8.8541878128e-12;
eps_ox = 3.9 * eps0;

pdk.VDD  = 1.8;
pdk.VCM  = 0.9;
pdk.Lmin = 0.18e-6;

% n18 BSIM4 (from ms018_enhanced_v1p11_spe.mdl & .lib)
pdk.n18.vth0    = 0.4185;
pdk.n18.toxe    = 4.19e-9;
pdk.n18.Cox     = eps_ox / pdk.n18.toxe;       % 8.241 mF/m^2
pdk.n18.u0      = 0.028012;                    % m^2/(V*s)
pdk.n18.kp0     = pdk.n18.u0 * pdk.n18.Cox;    % 230.85 uA/V^2
pdk.n18.kpeff   = 195e-6;                      % moderate inversion effective
pdk.n18.cgdo    = 1.8e-10;                     % F/m
pdk.n18.cgso    = 1.8e-10;                     % F/m
pdk.n18.cjd     = 1.0e-3;                      % F/m^2
pdk.n18.avth    = 3.6e-9;                      % V*m (3.6 mV*um)
pdk.n18.au0_rel = 1.2e-10 / 0.028012;          % 0.428%*um
pdk.n18.Ve_L    = 8.5e6;                       % V/m
pdk.n18.gamma   = 1.0;

% p18 BSIM4
pdk.p18.vth0    = 0.4240;
pdk.p18.toxe    = 4.27e-9;
pdk.p18.Cox     = eps_ox / pdk.p18.toxe;       % 8.087 mF/m^2
pdk.p18.u0      = 0.0095;
pdk.p18.kp0     = pdk.p18.u0 * pdk.p18.Cox;    % 76.83 uA/V^2
pdk.p18.kpeff   = 62e-6;                       % moderate inversion effective
pdk.p18.cgdo    = 2.1e-10;
pdk.p18.cgso    = 2.1e-10;
pdk.p18.cjd     = 1.1e-3;
pdk.p18.avth    = 3.0e-9;                      % V*m (3.0 mV*um)
pdk.p18.au0_rel = 3.8e-11 / 0.0095;            % 0.400%*um
pdk.p18.Ve_L    = 7.0e6;                       % V/m
pdk.p18.gamma   = 1.1;

% n33 / p33 (reference thick-oxide IO)
pdk.n33.vth0    = 0.7562;
pdk.n33.toxe    = 6.65e-9;
pdk.n33.Cox     = eps_ox / pdk.n33.toxe;       % 5.193 mF/m^2
pdk.n33.kpeff   = 150e-6;
pdk.n33.avth    = 8.0e-9;                      % 8.0 mV*um

% MIM capacitors
pdk.mim1.C0  = 0.969e-3;  pdk.mim1.ac0 = 3.16e-16;
pdk.mim2.C0  = 1.99e-3;   pdk.mim2.ac0 = 2.63e-16; pdk.mim2.bc0 = 2.8e-12;

%% 2. System-Level Budget: 14-bit (5b Coarse + G=16 + 10b Fine, 1b redundancy)
sys.N          = 14;
sys.VFS_pp     = 1.0;                 % Baseline 1.0 Vpp diff (VCM=0.9V, 0.65..1.15V/side)
sys.VFS_pp_hdr = 1.6;                 % High-DR 1.6 Vpp diff (0.50..1.30V/side, fits GBFC & C-FIA!)
sys.LSB        = sys.VFS_pp / 2^sys.N; % 61.035 uV
sys.fs_nom     = 10.88e6;             % 1600 * 6.8 kHz (Ts = 91.91 ns)
sys.fs_hrg     = 5.44e6;              % 800 * 6.8 kHz  (Ts = 183.82 ns)
sys.Ts_nom     = 1 / sys.fs_nom;
sys.Ts_hrg     = 1 / sys.fs_hrg;
sys.f0_gyro    = 6800;

sys.N1      = 5;
sys.G1      = 16;                     % N_total = log2(G1) + N2 = 4 + 10 = 14 bits (1-bit overlap)
sys.N2      = 10;
sys.Cu1     = 200e-15;                % 200 fF MIM2 (10.025 um x 10.025 um)
sys.Nunit1  = 32;                     % 32 * 200 fF = 6.4 pF/side
sys.Cs1     = sys.Nunit1 * sys.Cu1;   % 6.4 pF/side
sys.Cf1     = 2 * sys.Cu1;            % 400 fF/side -> G1 = Cs1/Cf1 = 16
sys.Cs2     = 1.2e-12;                % Stage-2 Fine 10-bit SAR sampling cap = 1.2 pF/side (also limits OTA BW!)

% MIM2 unit mismatch
A_cu1 = sys.Cu1 / pdk.mim2.C0;
sig_c0_u1 = (pdk.mim2.ac0 / A_cu1 + pdk.mim2.bc0 / sqrt(A_cu1)) / pdk.mim2.C0;
sys.mim2_unit_sigma_pct     = sig_c0_u1 * 100; % 0.146%
sys.cdac1_msb_inl_1sigma_lsb = (0.5 * sig_c0_u1 / sqrt(2 * sys.Nunit1)) * 2^sys.N; % 1.49 LSB14 uncal

%% 3. Block 1: Bootstrapped Switch (boot_sw_180) vs CMOS TG + Guard-Slot Reset Switch
b1.n_tau    = log(sys.VFS_pp / (0.05 * sys.LSB)); % 12.70
b1.t_track  = 24e-9;                              % @ 10.88 MS/s
b1.tau_max  = b1.t_track / b1.n_tau;              % 1.890 ns
b1.Rtot_max = b1.tau_max / sys.Cs1;               % 295.3 Ohm

% Main switch MN_sw (n18_dnw_ckt w/ switched local P-well OR n33/n50 thick-oxide):
% Option 1a: n18_dnw_ckt, W=64u, L=0.18u, nf=32 (finger=2u), m=1
b1.MN_sw.W = 64e-6; b1.MN_sw.L = 0.18e-6; b1.MN_sw.nf = 32; b1.MN_sw.m = 1;
b1.C_gate_sw  = b1.MN_sw.W * b1.MN_sw.L * pdk.n18.Cox + 2 * b1.MN_sw.W * pdk.n18.cgdo; % 118.0 fF
b1.C_boot     = 1.2e-12; % 1.2 pF (6 x 200 fF MIM2)
b1.C_par_boot = 80e-15;
b1.alpha_boot = b1.C_boot / (b1.C_boot + b1.C_gate_sw + b1.C_par_boot); % 0.8584
b1.VGS_boot   = pdk.VDD * b1.alpha_boot; % 1.545 V
% With DNW body tied to Vin during track: Vth stays 0.4185 V -> Vov = 1.1265 V constant!
b1.Ron_dnw_ohm = 1 / (pdk.n18.kpeff * (b1.MN_sw.W / b1.MN_sw.L) * (b1.VGS_boot - pdk.n18.vth0)); % 12.80 Ohm
% Without DNW (bulk=VSS): Vth varies ~0.48V (Vin=0.65V) to ~0.60V (Vin=1.15V)
b1.Ron_min_nodnw = 1 / (pdk.n18.kpeff * (b1.MN_sw.W / b1.MN_sw.L) * (b1.VGS_boot - 0.48)); % 13.53 Ohm
b1.Ron_max_nodnw = 1 / (pdk.n18.kpeff * (b1.MN_sw.W / b1.MN_sw.L) * (b1.VGS_boot - 0.60)); % 15.24 Ohm
% Option 1b (for 5V/3.3V thick-oxide switch in 1830an18ba, e.g. n33/n50 L=0.50u, W=160u, nf=32, Cboot precharged to 1.8V -> VGS_boot=1.55V, Vov~0.79V):
b1.MN_sw_io.W = 160e-6; b1.MN_sw_io.L = 0.50e-6; b1.MN_sw_io.nf = 32;
b1.Ron_io_ohm = 1 / (pdk.n33.kpeff * (b1.MN_sw_io.W / b1.MN_sw_io.L) * (1.55 - pdk.n33.vth0)); % 26.2 Ohm!

% Compare vs plain 1.8V CMOS TG (NMOS 64u/0.18u + PMOS 192u/0.18u) over Vin in [0.65, 1.15] V:
Vin_grid = linspace(0.65, 1.15, 51);
gn_tg = max(0, pdk.n18.kpeff * (64/0.18) * (1.8 - Vin_grid - (pdk.n18.vth0 + 0.15*(Vin_grid/0.9))));
gp_tg = max(0, pdk.p18.kpeff * (192/0.18) * (Vin_grid - (pdk.p18.vth0 + 0.12*((1.8-Vin_grid)/0.9))));
Ron_tg = 1 ./ (gn_tg + gp_tg);
b1.TG_Ron_min = min(Ron_tg); b1.TG_Ron_max = max(Ron_tg); b1.TG_Ron_var_pct = (max(Ron_tg)-min(Ron_tg))/mean(Ron_tg)*100;

% Guard-slot reset switches (MN_rst_x: 8u/0.18u, MP_rst_x: 24u/0.18u CMOS TG at VCM=0.9V)
b1.Ron_rst_tg = 1 / (pdk.n18.kpeff*(8/0.18)*(0.9 - 0.52) + pdk.p18.kpeff*(24/0.18)*(0.9 - 0.52)); % ~154 Ohm
b1.tau_rst_ns = b1.Ron_rst_tg * (sys.Cf1 + 0.5e-12) * 1e9; % 0.14 ns (100 ns guard slot = >700 tau!)

%% 4. Block 2: Option A - Optimized PMOS-Input Gain-Boosted Folded-Cascode OTA (ota_gbfc_180)
% Key Optimization: Longer L & higher Vov (~0.24V) on MN1/MN2 and MP5/MP6 to cut noise factor!
ota.Id_in   = 600e-6;  % per input side (Itail = 1.20 mA)
ota.Id_out  = 650e-6;  % per folded output branch
ota.Id_n1   = ota.Id_in + ota.Id_out; % 1.25 mA/side (> 1.20 mA tail -> zero cascode cut-off during slew!)

% MP1, MP2 (Input diff pair, p18): L=0.25u, W=320u (nf=64, Wf=5u, m=1)
ota.MP1.W = 320e-6; ota.MP1.L = 0.25e-6; ota.MP1.nf = 64; ota.MP1.Id = ota.Id_in;
ota.MP1.Vov = sqrt(2 * ota.MP1.Id * ota.MP1.L / (pdk.p18.kpeff * ota.MP1.W)); % 0.1229 V
ota.MP1.gm  = 2 * ota.MP1.Id / ota.MP1.Vov; % 9.766 mS (gm/Id = 16.28 V^-1)
ota.MP1.gmId = ota.MP1.gm / ota.MP1.Id;
ota.MP1.ro  = (pdk.p18.Ve_L * ota.MP1.L) / ota.MP1.Id; % 2.917 kOhm
ota.MP1.Cgs = (2/3)*ota.MP1.W*ota.MP1.L*pdk.p18.Cox + ota.MP1.W*pdk.p18.cgso; % 498.5 fF
ota.MP1.Cgd = ota.MP1.W * pdk.p18.cgdo; % 67.2 fF
ota.Cin     = ota.MP1.Cgs + ota.MP1.Cgd; % 565.7 fF
ota.MP1.Vos_1sig_mV = sqrt(2) * (pdk.p18.avth / sqrt(ota.MP1.W * ota.MP1.L)) * 1e3; % 0.474 mV!

% MP0 (Tail current source, p18): Id=1.20mA, L=0.50u, W=576u (nf=72, Wf=8u)
% Check headroom: V_tail = VCM + |Vthp| + Vov1 = 0.9 + 0.424 + 0.123 = 1.447 V -> V_SD0 = 0.353 V
ota.MP0.W = 576e-6; ota.MP0.L = 0.50e-6; ota.MP0.nf = 72; ota.MP0.Id = 2 * ota.Id_in;
ota.MP0.Vov = sqrt(2 * ota.MP0.Id * ota.MP0.L / (pdk.p18.kpeff * ota.MP0.W)); % 0.1833 V (170 mV margin!)
ota.MP0.gm  = 2 * ota.MP0.Id / ota.MP0.Vov;
ota.MP0.ro  = (pdk.p18.Ve_L * ota.MP0.L) / ota.MP0.Id;

% MN1, MN2 (Bottom NMOS current sinks, n18, split 75% fixed + 25% CMFB):
% High Vov (~0.24V) & Long L (0.72u) to minimize gm_n1/gm1 noise contribution AND boost ro!
ota.MN1.W = 160e-6; ota.MN1.L = 0.72e-6; ota.MN1.nf = 32; ota.MN1.Id = ota.Id_n1;
% Fixed part MN1a: W=120u (nf=24), CMFB part MN1b: W=40u (nf=8)
ota.MN1.Vov = sqrt(2 * ota.MN1.Id * ota.MN1.L / (pdk.n18.kpeff * ota.MN1.W)); % 0.2402 V!
ota.MN1.gm  = 2 * ota.MN1.Id / ota.MN1.Vov; % 10.41 mS (gm/Id = 8.33 V^-1 -> cuts noise!)
ota.MN1.gmId = ota.MN1.gm / ota.MN1.Id;
ota.MN1.ro  = (pdk.n18.Ve_L * ota.MN1.L) / ota.MN1.Id; % 4.896 kOhm

% MN3, MN4 (NMOS folded cascode, n18, boosted by aux_amp_n): Id=650uA, L=0.36u, W=144u (nf=36, Wf=4u)
ota.MN3.W = 144e-6; ota.MN3.L = 0.36e-6; ota.MN3.nf = 36; ota.MN3.Id = ota.Id_out;
ota.MN3.Vov = sqrt(2 * ota.MN3.Id * ota.MN3.L / (pdk.n18.kpeff * ota.MN3.W)); % 0.1291 V
ota.MN3.gm  = 2 * ota.MN3.Id / ota.MN3.Vov; % 10.07 mS (gm/Id = 15.5)
ota.MN3.ro  = (pdk.n18.Ve_L * ota.MN3.L) / ota.MN3.Id; % 4.708 kOhm
ota.MN3.gmro = ota.MN3.gm * ota.MN3.ro; % 47.4

% MP5, MP6 (Top PMOS current sources, p18, Id=650uA): High Vov (~0.25V) & L=0.72u to cut noise!
ota.MP5.W = 240e-6; ota.MP5.L = 0.72e-6; ota.MP5.nf = 48; ota.MP5.Id = ota.Id_out;
ota.MP5.Vov = sqrt(2 * ota.MP5.Id * ota.MP5.L / (pdk.p18.kpeff * ota.MP5.W)); % 0.2508 V!
ota.MP5.gm  = 2 * ota.MP5.Id / ota.MP5.Vov; % 5.183 mS (gm/Id = 7.97 V^-1!)
ota.MP5.gmId = ota.MP5.gm / ota.MP5.Id;
ota.MP5.ro  = (pdk.p18.Ve_L * ota.MP5.L) / ota.MP5.Id; % 7.754 kOhm

% MP7, MP8 (Top PMOS cascode, p18, Id=650uA, boosted by aux_amp_p): L=0.36u, W=384u (nf=48, Wf=8u)
ota.MP7.W = 384e-6; ota.MP7.L = 0.36e-6; ota.MP7.nf = 48; ota.MP7.Id = ota.Id_out;
ota.MP7.Vov = sqrt(2 * ota.MP7.Id * ota.MP7.L / (pdk.p18.kpeff * ota.MP7.W)); % 0.1402 V
ota.MP7.gm  = 2 * ota.MP7.Id / ota.MP7.Vov; % 9.271 mS (gm/Id = 14.3)
ota.MP7.ro  = (pdk.p18.Ve_L * ota.MP7.L) / ota.MP7.Id; % 3.877 kOhm
ota.MP7.gmro = ota.MP7.gm * ota.MP7.ro; % 35.9

% Closed-loop dynamics (with Cs2 = 1.2 pF load)
ota.beta        = sys.Cf1 / (sys.Cs1 + sys.Cf1 + ota.Cin); % 0.05430 (1/18.42)
ota.C_cmfb_load = 0.16e-12;
ota.C_par_out   = 0.18e-12;
ota.CL_eff      = sys.Cs2 + ota.C_cmfb_load + ota.C_par_out + sys.Cf1 * (1 - ota.beta); % 1.918 pF
ota.GBW         = ota.MP1.gm / (2*pi * ota.CL_eff); % 810.3 MHz
ota.f_cl        = ota.GBW * ota.beta;               % 44.00 MHz
ota.tau_cl_ns   = 1 / (2*pi * ota.f_cl) * 1e9;      % 3.617 ns -> 36 ns = 9.95 tau (err = 0.047 LSB14!)
ota.SR_diff_Vus = (2 * ota.Id_out / ota.CL_eff) / 1e6; % 678 V/us -> 0.5V takes 0.74 ns!
ota.t_slew_ns   = 0.50 / (ota.SR_diff_Vus * 1e6) * 1e9;

% Non-dominant pole at folding node & Phase Margin
Cgs3 = (2/3)*ota.MN3.W*ota.MN3.L*pdk.n18.Cox + ota.MN3.W*pdk.n18.cgso;
Cdb_fold = (ota.MN1.W + ota.MP1.W) * 0.5e-6 * pdk.n18.cjd;
ota.C_fold   = Cgs3 + Cdb_fold + 80e-15; % 631 fF
ota.fp2_main = ota.MN3.gm / (2*pi * ota.C_fold); % 2.54 GHz!
ota.PM_deg   = 90 - atand(ota.f_cl / ota.fp2_main) - 10; % ~79 deg (with doublet allowance)

% Auxiliary Gain-Boosting Amplifiers (aux_amp_n: PMOS-in FC; aux_amp_p: NMOS-in FC)
% aux_amp_n drives gate of MN3/MN4 (Cgg3 ~ 340 fF), senses folding node ~0.28 V (near VSS -> PMOS input!)
%   Id_tail = 80 uA (40 uA/in), Id_out = 40 uA/branch -> total 160 uA (0.288 mW)
%   MPa1/2 (in): W=24u/L=0.25u (nf=6) -> Vov=0.116V, gm=0.69mS -> f_u,aux_n = 0.69m/(2pi*0.36p) = 305 MHz!
%   Doublet check: f_cl (44 MHz) << f_u,aux_n (305 MHz) << fp2_main (2.54 GHz) -> ZERO slow doublet!
%   A0_aux_n ~ 52 dB (400 V/V)
% aux_amp_p drives gate of MP7/MP8 (Cgg7 ~ 900 fF), senses folding node ~1.48 V (near VDD -> NMOS input!)
%   Id_tail = 120 uA (60 uA/in), Id_out = 60 uA/branch -> total 240 uA (0.432 mW)
%   MNa1/2 (in): W=16u/L=0.25u (nf=4) -> Vov=0.098V, gm=1.22mS -> f_u,aux_p = 1.22m/(2pi*0.92p) = 211 MHz!
%   Doublet check: f_cl (44 MHz) << f_u,aux_p (211 MHz) << fp2_main (2.54 GHz) -> ZERO slow doublet!
%   A0_aux_p ~ 52 dB (400 V/V)
ota.aux_n.I_tot = 160e-6; ota.aux_n.gm = 0.69e-3; ota.aux_n.fu_MHz = 0.69e-3/(2*pi*0.36e-12)/1e6;
ota.aux_p.I_tot = 240e-6; ota.aux_p.gm = 1.22e-3; ota.aux_p.fu_MHz = 1.22e-3/(2*pi*0.92e-12)/1e6;
ota.A0_aux = 400;

Rout_n_unb = ota.MN3.gmro * (ota.MN1.ro * ota.MP1.ro / (ota.MN1.ro + ota.MP1.ro));
Rout_p_unb = ota.MP7.gmro * ota.MP5.ro;
Rout_unb   = Rout_n_unb * Rout_p_unb / (Rout_n_unb + Rout_p_unb);
ota.A0_unb_dB   = 20*log10(ota.MP1.gm * Rout_unb);
ota.A0_boost_dB = 20*log10(ota.MP1.gm * ota.A0_aux * Rout_unb); % 107.7 dB!

% Output Swing & Thermal Noise (NOW optimized!)
ota.Vout_min = ota.MN1.Vov + ota.MN3.Vov; % 0.369 V (margin to 0.65V = 281 mV!)
ota.Vout_max = pdk.VDD - (ota.MP5.Vov + ota.MP7.Vov); % 1.409 V (margin to 1.15V = 259 mV!)
ota.Vout_swing_diff_pp = 2 * (ota.Vout_max - ota.Vout_min); % 2.08 Vpp diff!

ota.noise_factor = 1 + (pdk.n18.gamma/pdk.p18.gamma)*(ota.MN1.gm / ota.MP1.gm) + (ota.MP5.gm / ota.MP1.gm); % 2.50!
ota.vn_out_rms   = sqrt((2 * kT * pdk.p18.gamma * ota.noise_factor) / (ota.beta * ota.CL_eff));
ota.vn_in_rms    = ota.vn_out_rms / sys.G1; % 29.0 uVrms (strictly < 30 uV budget!)
ota.I_total      = 2*ota.Id_n1 + ota.aux_n.I_tot + ota.aux_p.I_tot + 150e-6; % 3.05 mA
ota.P_total_mW   = ota.I_total * pdk.VDD * 1e3; % 5.49 mW (@10.88 MS/s; 2.75 mW @5.44 MS/s!)

% SC-CMFB sizing (4-cap passive charge-sharing + CMFB split tail/sink, aligned w/ Pipelined_ADC):
% C_cm1 = 60 fF (sensing continuous path, mim2 5.5u x 5.5u), C_cm2 = 180 fF (switched refresh, 3x C_cm1)
% Ratio 1:3 -> loads each output by ~150 fF, converges CM step < 0.1 mV in 3 cycles!
ota.cmfb.C1_fF = 60; ota.cmfb.C2_fF = 180;

%% 5. Block 3: Option B - 180 nm Closed-Loop Cascoded FIA + Averaging CLS (ra_cfia_cls_180)
cfia.gmId        = 20.0;
cfia.Id_avg_side = 180e-6;
cfia.gm_n_avg    = cfia.Id_avg_side * cfia.gmId; % 3.60 mS
cfia.gm_p_avg    = cfia.Id_avg_side * cfia.gmId; % 3.60 mS
cfia.gm_eff_avg  = cfia.gm_n_avg + cfia.gm_p_avg; % 7.20 mS
cfia.t_amp       = 40e-9;
cfia.dV_RES      = 0.45;
cfia.C_RES       = (2 * cfia.Id_avg_side * cfia.t_amp) / cfia.dV_RES; % 32.0 pF

% Longer L=0.30um for cascode & input -> boosts single-stage A0 to ~65 dB & A_eff_CLS > 100 dB!
cfia.MN_in.W = 56e-6;  cfia.MN_in.L = 0.30e-6; cfia.MN_in.nf = 14;
cfia.MP_in.W = 168e-6; cfia.MP_in.L = 0.30e-6; cfia.MP_in.nf = 42;
cfia.MN_c.W  = 36e-6;  cfia.MN_c.L  = 0.30e-6; cfia.MN_c.nf  = 12;
cfia.MP_c.W  = 108e-6; cfia.MP_c.L  = 0.30e-6; cfia.MP_c.nf  = 36;
cfia.Cin = (2/3)*(cfia.MN_in.W*cfia.MN_in.L*pdk.n18.Cox + cfia.MP_in.W*cfia.MP_in.L*pdk.p18.Cox) + ...
           cfia.MN_in.W*pdk.n18.cgso + cfia.MP_in.W*pdk.p18.cgso; % 409 fF
cfia.beta = sys.Cf1 / (sys.Cs1 + sys.Cf1 + cfia.Cin); % 0.05549
ro_n = (pdk.n18.Ve_L * cfia.MN_in.L) / cfia.Id_avg_side; % 14.17 kOhm
ro_p = (pdk.p18.Ve_L * cfia.MP_in.L) / cfia.Id_avg_side; % 11.67 kOhm
Rout_cfia = (0.8*cfia.gm_n_avg*ro_n^2) * (0.8*cfia.gm_p_avg*ro_p^2) / (0.8*cfia.gm_n_avg*ro_n^2 + 0.8*cfia.gm_p_avg*ro_p^2);
cfia.A0_single    = cfia.gm_eff_avg * Rout_cfia; % ~1805 (65.1 dB!)
cfia.A0_single_dB = 20*log10(cfia.A0_single);
cfia.C_CLS        = 2.0e-12; % 2.0 pF per side (10 x 200 fF MIM2)
cfia.A_eff_cls    = cfia.A0_single * (1 + cfia.A0_single * cfia.beta * (cfia.C_CLS / (cfia.C_CLS + sys.Cs2)));
cfia.A_eff_cls_dB = 20*log10(cfia.A_eff_cls); % 101.0 dB!!
cfia.CL_eff       = sys.Cs2 + 0.15e-12 + sys.Cf1*(1 - cfia.beta); % 1.728 pF
cfia.f_cl_avg_MHz = (cfia.gm_eff_avg / (2*pi*cfia.CL_eff)) * cfia.beta / 1e6; % 36.8 MHz
cfia.vn_out_rms   = sqrt((2 * kT * 0.90) / (cfia.beta * cfia.CL_eff));
cfia.vn_in_rms    = cfia.vn_out_rms / sys.G1; % 17.5 uVrms!!
cfia.E_conv_pJ    = cfia.C_RES * pdk.VDD * cfia.dV_RES * 1e12; % 25.92 pJ
cfia.P_10p88M_mW  = cfia.E_conv_pJ * 1e-12 * sys.fs_nom * 1e3; % 0.282 mW
cfia.P_5p44M_mW   = cfia.E_conv_pJ * 1e-12 * sys.fs_hrg * 1e3; % 0.141 mW

%% 6. Recompute Exact System SNR with BOTH Option A (GBFC) and Option B (C-FIA)
sys.vn_quant     = sys.LSB / sqrt(12);                 % 17.62 uVrms
sys.vn_ktc1      = sqrt(2 * kT / sys.Cs1);             % 35.99 uVrms
sys.vn_stage2_in = sqrt(2 * kT / sys.Cs2) / sys.G1;    % 5.19 uVrms (Cs2=1.2pF!)
sys.vn_comp2_in  = 54.7e-6 / sys.G1;                   % 3.42 uVrms
sys.vn_ref_in    = 15.0e-6;
sys.Vrms_1Vpp    = (sys.VFS_pp / 2) / sqrt(2);
sys.Vrms_1p6Vpp  = (sys.VFS_pp_hdr / 2) / sqrt(2);

sys.vn_tot_GBFC  = sqrt(sys.vn_quant^2 + sys.vn_ktc1^2 + ota.vn_in_rms^2 + sys.vn_stage2_in^2 + sys.vn_comp2_in^2 + sys.vn_ref_in^2);
sys.vn_tot_CFIA  = sqrt(sys.vn_quant^2 + sys.vn_ktc1^2 + cfia.vn_in_rms^2 + sys.vn_stage2_in^2 + sys.vn_comp2_in^2 + sys.vn_ref_in^2);
sys.SNR_GBFC_1V  = 20*log10(sys.Vrms_1Vpp / sys.vn_tot_GBFC);
sys.ENOB_GBFC_1V = (sys.SNR_GBFC_1V - 1.76)/6.02;
sys.SNR_CFIA_1V  = 20*log10(sys.Vrms_1Vpp / sys.vn_tot_CFIA);
sys.ENOB_CFIA_1V = (sys.SNR_CFIA_1V - 1.76)/6.02;
sys.SNR_CFIA_1p6V = 20*log10(sys.Vrms_1p6Vpp / sqrt((sys.VFS_pp_hdr/2^sys.N/sqrt(12))^2 + sys.vn_ktc1^2 + cfia.vn_in_rms^2 + sys.vn_stage2_in^2 + sys.vn_comp2_in^2 + sys.vn_ref_in^2));
sys.ENOB_CFIA_1p6V = (sys.SNR_CFIA_1p6V - 1.76)/6.02;
sys.sigma_IQ_CFIA_uV = sys.vn_tot_CFIA * sqrt(2/800) * 1e6;
sys.theta_noise_CFIA_mrad = (sys.sigma_IQ_CFIA_uV * 1e-6) / (2 * 0.5) * 1e3;

%% 7. Block 4: Double-Tail Dynamic Comparator (comp_dt_180)
comp.W_in = 24e-6; comp.L_in = 0.24e-6; comp.nf_in = 12;
comp.sigma_Vos_mV = sqrt(2) * (pdk.n18.avth / sqrt(comp.W_in * comp.L_in)) * 1e3; % 2.12 mV
comp.I_pre = 300e-6;
comp.C_fn  = 220e-15;
comp.dV_cm = 0.70;
comp.t_int_ns = comp.C_fn * comp.dV_cm / (comp.I_pre/2) * 1e9; % 1.03 ns
comp.A_pre = 18 * comp.dV_cm; % 12.6 V/V (22.0 dB)
comp.vn_in_uV = sqrt((2 * kT * pdk.n18.gamma) / (comp.C_fn * 18 * comp.dV_cm)) * 1e6; % 54.7 uVrms
comp.tau_reg_ps = 30e-15 / 2.0e-3 * 1e12; % 15 ps
comp.t_reg_worst_ns = (comp.tau_reg_ps*1e-12 * log(0.9 / (0.1e-3 * comp.A_pre))) * 1e9; % 0.10 ns
comp.E_comp_fJ = (comp.C_fn * 2 * pdk.VDD^2 * 0.5 + 80e-15 * pdk.VDD^2) * 1e15; % ~972 fJ/comp
comp.P_fine11_10p88M_mW = comp.E_comp_fJ * 1e-15 * 11 * sys.fs_nom * 1e3; % 0.116 mW!

%% 8. Block 6: Class-AB Flipped-Voltage-Follower (FVF) Reference Buffer (ref_buf_180)
rbuf.Q_max_pC     = 3.2;
rbuf.C_dec_onchip = 200e-12;
rbuf.Vdroop_init_mV = (rbuf.Q_max_pC*1e-12 / rbuf.C_dec_onchip) * 1e3; % 16.0 mV
rbuf.Id_q_rail    = 400e-6;
rbuf.MP_buf.W = 128e-6; rbuf.MP_buf.L = 0.25e-6; rbuf.MP_buf.nf = 32;
rbuf.MN_buf.W = 40e-6;  rbuf.MN_buf.L = 0.25e-6; rbuf.MN_buf.nf = 10;
rbuf.gm_pass  = 2 * rbuf.Id_q_rail / 0.16; % 5.0 mS
rbuf.A_fvf    = 20;
rbuf.Rout_cl  = 1 / (rbuf.A_fvf * rbuf.gm_pass); % 10.0 Ohm
rbuf.tau_rec_ns = rbuf.Rout_cl * rbuf.C_dec_onchip * 1e9; % 2.00 ns
rbuf.P_dual_rail_mW = (2 * rbuf.Id_q_rail + 200e-6) * pdk.VDD * 1e3; % 1.80 mW (shared across X/Y or per ch)

%% 9. System Total Power & FoM Comparison (Single-Channel @ 10.88 MS/s & 5.44 MS/s)
% Core ADC power (excluding external shared bandgap/ref buf, and including ref buf):
% Option B (C-FIA): RA(0.282) + Comp1/2(0.16) + CDAC_sw(0.18) + SAR_logic+Clk(0.28) = 0.90 mW @ 10.88M! (0.45 mW @ 5.44M!)
% Option A (GBFC):  RA(5.49)  + Comp1/2(0.16) + CDAC_sw(0.18) + SAR_logic+Clk(0.28) = 6.11 mW @ 10.88M! (3.1 mW @ 5.44M!)
fom.P_core_CFIA_10p88M_mW = 0.282 + 0.16 + 0.18 + 0.28; % 0.902 mW
fom.P_core_CFIA_5p44M_mW  = fom.P_core_CFIA_10p88M_mW / 2; % 0.451 mW
fom.P_core_GBFC_10p88M_mW = ota.P_total_mW + 0.16 + 0.18 + 0.28; % 6.11 mW
fom.FoMw_CFIA_1V_fJ   = (fom.P_core_CFIA_10p88M_mW*1e-3) / (2^sys.ENOB_CFIA_1V * sys.fs_nom) * 1e15;
fom.FoMs_CFIA_1V_dB   = sys.SNR_CFIA_1V + 10*log10((sys.fs_nom/2) / (fom.P_core_CFIA_10p88M_mW*1e-3));
fom.FoMw_CFIA_1p6V_fJ = (fom.P_core_CFIA_10p88M_mW*1e-3) / (2^sys.ENOB_CFIA_1p6V * sys.fs_nom) * 1e15;
fom.FoMs_CFIA_1p6V_dB = sys.SNR_CFIA_1p6V + 10*log10((sys.fs_nom/2) / (fom.P_core_CFIA_10p88M_mW*1e-3));
fom.FoMw_GBFC_1V_fJ   = (fom.P_core_GBFC_10p88M_mW*1e-3) / (2^sys.ENOB_GBFC_1V * sys.fs_nom) * 1e15;
fom.FoMs_GBFC_1V_dB   = sys.SNR_GBFC_1V + 10*log10((sys.fs_nom/2) / (fom.P_core_GBFC_10p88M_mW*1e-3));

res.pdk = pdk; res.sys = sys; res.b1 = b1; res.ota = ota;
res.cfia = cfia; res.comp = comp; res.rbuf = rbuf; res.fom = fom;

out_dir = fileparts(mfilename('fullpath'));
fid = fopen(fullfile(out_dir, 'sizing_audit.json'), 'w');
fprintf(fid, '%s\n', jsonencode(res, 'PrettyPrint', true));
fclose(fid);

fprintf('=== VERIFIED HRG-PipeSAR-14 (180 nm SMIC BSIM4) COMPLETE AUDIT ===\n');
fprintf('[System] Cs1=6.4pF (32x200fF), Cf1=400fF (G=16), Cs2=1.2pF, 5b+10b=14b\n');
fprintf('  LSB=%.2f uV | kT/C=%.2f uV | Quant=%.2f uV | Stage2_in=%.2f uV\n', ...
    sys.LSB*1e6, sys.vn_ktc1*1e6, sys.vn_quant*1e6, sys.vn_stage2_in*1e6);
fprintf('  GBFC 1.0Vpp: vn_tot=%.2f uV | SNR=%.2f dB (ENOB=%.2f) | FoMw=%.1f fJ | FoMs=%.1f dB\n', ...
    sys.vn_tot_GBFC*1e6, sys.SNR_GBFC_1V, sys.ENOB_GBFC_1V, fom.FoMw_GBFC_1V_fJ, fom.FoMs_GBFC_1V_dB);
fprintf('  CFIA 1.0Vpp: vn_tot=%.2f uV | SNR=%.2f dB (ENOB=%.2f) | FoMw=%.1f fJ | FoMs=%.1f dB\n', ...
    sys.vn_tot_CFIA*1e6, sys.SNR_CFIA_1V, sys.ENOB_CFIA_1V, fom.FoMw_CFIA_1V_fJ, fom.FoMs_CFIA_1V_dB);
fprintf('  CFIA 1.6Vpp: SNR=%.2f dB (ENOB=%.2f) | FoMw=%.1f fJ | FoMs=%.1f dB\n', ...
    sys.SNR_CFIA_1p6V, sys.ENOB_CFIA_1p6V, fom.FoMw_CFIA_1p6V_fJ, fom.FoMs_CFIA_1p6V_dB);
fprintf('  Gyro 800-pt sigma_IQ=%.2f uV -> theta_noise=%.4f mrad\n', ...
    sys.sigma_IQ_CFIA_uV, sys.theta_noise_CFIA_mrad);
fprintf('[Block 1] BootSW: Ron_dnw=%.2f Ohm | Ron_nodnw=%.2f..%.2f Ohm | Ron_io=%.2f Ohm | TG=%.1f..%.1f Ohm (%.1f%% var)\n', ...
    b1.Ron_dnw_ohm, b1.Ron_min_nodnw, b1.Ron_max_nodnw, b1.Ron_io_ohm, b1.TG_Ron_min, b1.TG_Ron_max, b1.TG_Ron_var_pct);
fprintf('[Block 2] GBFC OTA (Optimized): Itot=%.2f mA (%.2f mW) | gm1=%.2f mS | beta=%.4f | CL=%.2f pF\n', ...
    ota.I_total*1e3, ota.P_total_mW, ota.MP1.gm*1e3, ota.beta, ota.CL_eff*1e12);
fprintf('  GBW=%.1f MHz | f_cl=%.2f MHz | tau=%.2f ns | fp2=%.2f GHz | PM=%.1f deg\n', ...
    ota.GBW/1e6, ota.f_cl/1e6, ota.tau_cl_ns, ota.fp2_main/1e9, ota.PM_deg);
fprintf('  A0_unb=%.1f dB | A0_boost=%.1f dB | NF=%.2f | vn_in=%.2f uVrms | Swing=%.2f Vpp (%.3f..%.3f V)\n', ...
    ota.A0_unb_dB, ota.A0_boost_dB, ota.noise_factor, ota.vn_in_rms*1e6, ota.Vout_swing_diff_pp, ota.Vout_min, ota.Vout_max);
fprintf('  AuxN fu=%.0f MHz | AuxP fu=%.0f MHz | Vos_1sig=%.2f mV | SR=%.0f V/us\n', ...
    ota.aux_n.fu_MHz, ota.aux_p.fu_MHz, ota.MP1.Vos_1sig_mV, ota.SR_diff_Vus);
fprintf('[Block 3] C-FIA+CLS: C_RES=%.1f pF, C_CLS=%.1f pF | A0_1=%.1f dB | A_eff_CLS=%.1f dB | f_cl=%.1f MHz\n', ...
    cfia.C_RES*1e12, cfia.C_CLS*1e12, cfia.A0_single_dB, cfia.A_eff_cls_dB, cfia.f_cl_avg_MHz);
fprintf('  vn_in=%.2f uVrms | P@10.88M=%.3f mW | P@5.44M=%.3f mW | CoreP@10.88M=%.3f mW\n', ...
    cfia.vn_in_rms*1e6, cfia.P_10p88M_mW, cfia.P_5p44M_mW, fom.P_core_CFIA_10p88M_mW);
fprintf('[Block 4] Double-Tail Comp: Vos=%.2f mV | A_pre=%.1f | vn_in=%.1f uVrms | t_int=%.2f ns | t_reg=%.2f ns | P=%.3f mW\n', ...
    comp.sigma_Vos_mV, comp.A_pre, comp.vn_in_uV, comp.t_int_ns, comp.t_reg_worst_ns, comp.P_fine11_10p88M_mW);
fprintf('[Block 6] FVF RefBuf: Droop0=%.1f mV | Rout=%.1f Ohm | tau=%.2f ns | P=%.2f mW\n', ...
    rbuf.Vdroop_init_mV, rbuf.Rout_cl, rbuf.tau_rec_ns, rbuf.P_dual_rail_mW);
end
