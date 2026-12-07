function timing72_native(project,folder)
% 原生数字驱动分支，复用第71号Q12子系统。顶层输入为时隙、双轴Q24命令，输出依次为补偿、DAC码和更新后状态。
% 每个模型步代表一个物理拍，使用整数时间索引消除外部回放的浮点插值歧义。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','dac_dyn_rtl_20261207');
name='hrg_drive72_native';src='hrg_def12_71_native';
assert(~bdIsLoaded(name) && ~bdIsLoaded(src));load_system('simulink');
load_system(fullfile(prior,[src '.slx']));refGuard=onCleanup(@()close_system(src,0));
new_system(name);guard=onCleanup(@()close_system(name,0));
set_param(name,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','31999', ...
    'SaveOutput','on','OutputSaveName','yout','SaveFormat','Array','ReturnWorkspaceOutputs','on', ...
    'Description','每步一拍。输入 [slot, X命令, Y命令]。由 timing72_native 载入 xsim 真实命令并检查六列输出。');
p=jsondecode(fileread(fullfile(folder,'timing72_probe1.json')));
lut=readmatrix(fullfile(prior,'rtl_lut_q12.txt'),'FileType','text');
cfg=jsondecode(fileread(fullfile(prior,'rtl_cfg_q12.json')));
ws=get_param(name,'ModelWorkspace');assignin(ws,'c',struct('Ts',1));
assignin(ws,'dynEnable',1);assignin(ws,'codeBp',-2048:2047);
blk(name,'built-in/Inport','Slot and command',[25 90 55 104],'PortDimensions','3','SampleTime','1','Interpolate','off');
blk(name,'Signal Routing/Demux','Inputs',[90 58 95 145],'Outputs','[1 2]');
line72(name,'Slot and command','Inputs',1);
blk(name,'Logic and Bit Operations/Compare To Constant','Active',[150 25 220 55],'relop','<','const','800');
blk(name,'Logic and Bit Operations/Compare To Constant','End tick',[150 315 225 345],'relop','==','const','799');
line72(name,'Inputs','Active',1);line72(name,'Inputs','End tick',1);
blk(name,'Signal Routing/Mux','Coefficients',[350 185 355 259],'Inputs','2');
blk(name,'Math Operations/Product','Product',[400 210 430 245]);
blk(name,'Math Operations/Bias','Half',[465 210 510 245],'Bias','2048');
blk(name,'Math Operations/Gain','Divide',[550 210 605 245],'Gain','1/4096');
blk(name,'Math Operations/Rounding Function','Correction',[640 210 690 245],'Operator','floor');
blk(name,'Math Operations/Sum','Subtract',[730 88 755 128],'Inputs','+-');
blk(name,'Math Operations/Gain','To LSB',[785 90 840 125],'Gain','1/4096');
blk(name,'Signal Routing/Switch','Store last code',[1020 305 1060 360],'Criteria','u2 ~= 0');
blk(name,'Discrete/Unit Delay','Previous frame',[1115 310 1160 350],'InitialCondition','[0 0]','SampleTime','1');
blk(name,'Math Operations/Gain','Mute',[1040 60 1080 90],'Gain','0');
blk(name,'Signal Routing/Switch','Output gate',[1150 85 1185 135],'Criteria','u2 ~= 0');
blk(name,'Signal Routing/Mux','Results',[1265 77 1270 241],'Inputs','3');
blk(name,'built-in/Outport','Trace',[1320 146 1350 160]);
sub=[name '/Q12'];add_block([src '/Converters/Gated DEF12 Q12'],sub,'Position',[880 85 980 155]);
clear refGuard
blk(sub,'Signal Routing/Mux','States',[445 310 450 355],'Inputs','2');
blk(sub,'built-in/Outport','States after tick',[510 324 540 338],'Port','2');
line72(sub,'States','States after tick',1);
for i=1:2
    axis=char('X'+i-1);a=['Axis_' axis];z=['Response ' axis];
    assignin(ws,['dhatQ12' axis],lut(:,i)');assignin(ws,['tap' axis],p.tap_q24(:,i)');
    assignin(ws,['gRq' axis],cfg.gamma_rise_q12(i));assignin(ws,['gFq' axis],cfg.gamma_fall_q12(i));
    assignin(ws,['giRq' axis],cfg.ginv_rise_q12(i));assignin(ws,['giFq' axis],cfg.ginv_fall_q12(i));
    blk(name,'Lookup Tables/1-D Lookup Table',z,[200 123+55*i 300 155+55*i], ...
        'BreakpointsForDimension1','0:799','Table',['tap' axis],'ExtrapMethod','Clip');
    line72(name,'Inputs',z,1);line72(name,z,'Coefficients',i);
    carry([sub '/' a],cfg.glitch_q12(i));line72(sub,a,'States',i,2);
end
line72(name,'Coefficients','Product',1);line72(name,'Previous frame','Product',2);
line72(name,'Product','Half',1);line72(name,'Half','Divide',1);line72(name,'Divide','Correction',1);
line72(name,'Inputs','Subtract',1,2);line72(name,'Correction','Subtract',2);line72(name,'Subtract','To LSB',1);
line72(name,'To LSB','Q12',1);line72(name,'Active','Q12',2);
line72(name,'Q12','Store last code',1);line72(name,'End tick','Store last code',2);
line72(name,'Previous frame','Store last code',3);line72(name,'Store last code','Previous frame',1);
line72(name,'Q12','Mute',1);line72(name,'Q12','Output gate',1);
line72(name,'Active','Output gate',2);line72(name,'Mute','Output gate',3);
line72(name,'Correction','Results',1);line72(name,'Output gate','Results',2);line72(name,'Q12','Results',3,2);
line72(name,'Results','Trace',1);
file=fullfile(folder,[name '.slx']);save_system(name,file);clear guard
load_system(file);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
% 冷加载后只回放未补偿命令。期望的码、内部状态、补偿量均不接入模型。
allBlocks=find_system(name,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(allBlocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
r=readmatrix(fullfile(folder,'drive72_active.txt'),'FileType','text');
idx=r(:,1)+1;t=(0:31999)';x=zeros(numel(t),2);x(idx,:)=r(:,2:3);
in=Simulink.SimulationInput(name);o=sim(in.setExternalInput([t mod(t,3200) x]));
y=o.yout;assert(isequal(size(y),[32000 6]));
err=sum(y(idx,:)~=r(:,4:9),1);off=mod(t,3200)>=800;
disp(err);assert(~any(err) && ~any(y(off,3:4),'all'));
for i=0:9
    anchor=i*3200+800;
    assert(all(y(anchor+(1:2400),5:6)==y(anchor,5:6),'all'));
end
out=struct('ticks',numel(t),'active',numel(idx),'off',nnz(off),'errors_by_column',err,'state_hold_errors',0);
fid=fopen(fullfile(folder,'timing72_native.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(out));clear g
disp('NATIVE72_PASS');
end

function carry(p,glitch)
% 记录前一码所属64码段。关断时清除段历史，误差反馈两级状态仍按第71号保持。
delete_line(p,'UEff/1','Res/2');
blk(p,'Math Operations/Gain','Scale64',[880 545 930 575],'Gain','1/64');
blk(p,'Math Operations/Rounding Function','Segment',[970 545 1020 575],'Operator','floor');
blk(p,'Sources/Constant','Zero segment',[940 685 975 710],'Value','0');
blk(p,'Signal Routing/Switch','Reset segment',[1045 630 1080 695],'Criteria','u2 ~= 0');
blk(p,'Discrete/Unit Delay','Last segment',[1120 640 1160 680],'SampleTime','1');
blk(p,'Math Operations/Sum','Segment delta',[1185 540 1210 580],'Inputs','+-');
blk(p,'Math Operations/Sign','Carry sign',[1260 540 1300 580]);
blk(p,'Math Operations/Gain','Carry Q12',[1340 540 1390 580],'Gain',num2str(glitch));
blk(p,'Math Operations/Sum','With carry',[1540 495 1570 535],'Inputs','++');
blk(p,'built-in/Outport','After',[1690 420 1720 434],'Port','2');
line72(p,'SatQ','Scale64',1);line72(p,'Scale64','Segment',1);line72(p,'Segment','Reset segment',1);
line72(p,'Drive','Reset segment',2);line72(p,'Zero segment','Reset segment',3);
line72(p,'Reset segment','Last segment',1);line72(p,'Segment','Segment delta',1);
line72(p,'Last segment','Segment delta',2);line72(p,'Segment delta','Carry sign',1);
line72(p,'Carry sign','Carry Q12',1);line72(p,'Carry Q12','With carry',2);
line72(p,'UEff','With carry',1);line72(p,'With carry','Res',2);line72(p,'Hold_z1','After',1);
end

function blk(p,kind,label,pos,varargin)
% 新模块只使用标准库算子与原生端口。
if ~startsWith(kind,'built-in/'),kind=['simulink/' kind];end
add_block(kind,[p '/' label],'Position',pos,varargin{:});
end
function line72(p,a,b,j,i)
if nargin<5,i=1;end
add_line(p,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end
