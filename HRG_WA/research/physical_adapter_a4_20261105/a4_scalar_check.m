function report=a4_scalar_check(project)
% 用旧 MATLAB 实数/定点基准中的整数分支作独立对拍，不重写六项既有试验。
root=fileparts(mfilename('fullpath'));
if nargin<1
    project=root;
    while ~isfolder(fullfile(project,'HRG_WA_simulink','piezo_v10'))
        upper=fileparts(project); assert(~strcmp(project,upper),'请传入 HRG_WA 根目录'); project=upper;
    end
end
src=fullfile(project,'research','physical_adapter_a4_20261105');
for folder={'models',fullfile('evidence','scalar82')}
    if ~isfolder(fullfile(root,folder{1})), mkdir(fullfile(root,folder{1})); end
end
addpath(src); a4_setup; addpath(root);
cfg=jsondecode(fileread(fullfile(src,'config.json')));
p=comp_config;p.enable_iq_estimator=false;p.predict_heading=false;p.enable_tensor_ff=false;p.virtual_rate=0;p.duration=cfg.duration_s;
profile=jsondecode(fileread(fullfile(project,'HRG_WA_simulink','piezo_v10','revision_v10_2_cn','evidence','calibration_profile.json')));
c=pcn_calibration;c.frequency_Hz=profile.frequency_Hz;c.adapter=a4_adapter_config(p,c);
z=a4_prepare_plant(p,[.5 -.5 .25]);
ri=a4_reference(p,c,z,true);
mdl=a4_build(p,c,z);
done=onCleanup(@()close_system(mdl,0));
report=a4_scalar_score(mdl,ri);
pcn_json(fullfile(root,'evidence','scalar82','simulink_scoreboard.json'),report);
print(['-s' mdl],'-dpng','-r120',fullfile(root,'models','a4_structure82.png'));
end
