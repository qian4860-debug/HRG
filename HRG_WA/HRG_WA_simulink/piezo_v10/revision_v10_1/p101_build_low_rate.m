function mdl=p101_build_low_rate(p)
% 包络长时程模型。原内核的六项读出分别记录，示波器使用独立输入。
if nargin<1,p=p101_envelope_config;end
root=fileparts(mfilename('fullpath'));addpath(root,fileparts(root));mdl='hrg_wa_v10_1_low_rate';
if bdIsLoaded(mdl),close_system(mdl,0);end
new_system(mdl);mw=get_param(mdl,'ModelWorkspace');assignin(mw,'p',p);
set_param(mdl,'Solver','FixedStepDiscrete','FixedStep','p.envTs','StopTime','p.envDuration','ReturnWorkspaceOutputs','on');
add_block('simulink/User-Defined Functions/Level-2 MATLAB S-Function',[mdl '/Envelope_step'],...
    'FunctionName','p101_envelope_sfun','Parameters','p','Position',[90 85 305 385]);
add_block('simulink/Sinks/Scope',[mdl '/Scope_IQ_Cp_Voltage'],'NumInputPorts','6','Position',[535 85 636 385]);
names={'Ix','Iy','Qx','Qy','virtual_rate','voltage'};
for k=1:6
    y=110+50*(k-1);
    add_block('simulink/Sinks/To Workspace',[mdl '/' names{k}],'VariableName',sprintf('p101_envelope_%02d',k),...
        'SaveFormat','Timeseries','Position',[784 y-13 966 y+13]);
    src=sprintf('Envelope_step/%d',k);
    add_line(mdl,src,sprintf('Scope_IQ_Cp_Voltage/%d',k),'autorouting','on');
    add_line(mdl,src,[names{k} '/1'],'autorouting','on');
end
folder=fullfile(root,'models');if ~exist(folder,'dir'),mkdir(folder);end
save_system(mdl,fullfile(folder,[mdl '.slx']));
end
