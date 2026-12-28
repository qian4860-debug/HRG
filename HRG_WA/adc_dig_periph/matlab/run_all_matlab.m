function summary = run_all_matlab()
%RUN_ALL_MATLAB Execute full Phase M0 -> M5 MATLAB modeling & vector freeze.
here = fileparts(mfilename('fullpath'));
root = fileparts(here);
addpath(here, fullfile(here, 'core'), fullfile(here, 'metrics'));

fprintf('=================================================================\n');
fprintf('  HRG_WA/adc_dig_periph : Phase M0 -> M5 MATLAB Fixed-Point Suite\n');
fprintf('=================================================================\n');

m0 = replay_spectre_oa_csv(true);
m1 = run_phase_m1_dither();
m2 = run_phase_m2_cal_sign_lms();
m3 = run_phase_m3_emi_abp_rand();
m4 = run_phase_m4_interface();
m5 = run_phase_m5_freeze_vectors();

summary = struct();
summary.generated_at = datestr(now, 'yyyy-mm-ddTHH:MM:SS');
summary.m0_pass = m0.all_pass;
summary.m1_pass = m1.all_pass;
summary.m2_pass = m2.all_pass;
summary.m3_pass = m3.all_pass;
summary.m4_pass = m4.all_pass;
summary.m5_count = m5.count;
summary.m5_total_cycles = m5.total_cycles;
summary.all_pass = m0.all_pass && m1.all_pass && m2.all_pass && m3.all_pass && m4.all_pass && (m5.count == 14);

fid = fopen(fullfile(root, 'results', 'matlab_summary.json'), 'w');
fwrite(fid, jsonencode(summary, 'PrettyPrint', true), 'char');
fclose(fid);

fprintf('=================================================================\n');
fprintf('  SUMMARY: M0=%d M1=%d M2=%d M3=%d M4=%d M5=%d vectors -> ALL_PASS=%d\n', ...
    m0.all_pass, m1.all_pass, m2.all_pass, m3.all_pass, m4.all_pass, m5.count, summary.all_pass);
fprintf('=================================================================\n');
if ~summary.all_pass
    error('run_all_matlab:gate_fail', 'One or more Phase M0-M5 gates failed!');
end
end
