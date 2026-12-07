function timing73_native(folder)
% 第73号原生I/Q观测支路。每步为一帧，输入仅含四倍角(rad)及有符号S3。
% 输出为保持频差(mHz)、可用标志、待积分的静止偏置(rad/s)。真值只用于模型外评分。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
m='hrg_split73_native';file=fullfile(folder,[m '.slx']);
assert(~bdIsLoaded(m));load_system('simulink');new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399', ...
    'SaveOutput','on','OutputSaveName','yout','SaveFormat','Array','ReturnWorkspaceOutputs','on', ...
    'Description','每步 1/1700 秒。输入 [四倍角, S3]。输出 [保持频差, 可用, 静止偏置]。用 timing73_native 构建并核验。');
cal=jsondecode(fileread(fullfile(folder,'timing73_fit.json')));
ws=get_param(m,'ModelWorkspace');assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'nom',cal.s3(:,2)');assignin(ws,'slope',(cal.s3(:,3)-cal.s3(:,1))'/12);
assignin(ws,'b0',cal.bias(:,2)');assignin(ws,'b1',(cal.bias(:,3)-cal.bias(:,1))'/12);
assignin(ws,'b2',(cal.bias(:,3)+cal.bias(:,1)-2*cal.bias(:,2))'/72);
% 原生三角函数生成五项角度基，谐波阶次以四倍角为基准。
node('Samples','built-in/Inport',[25 145 55 159],{},'PortDimensions','2','SampleTime','1','Interpolate','off');
node('Split','Signal Routing/Demux',[85 90 90 225],{'Samples'},'Outputs','2');
node('One','Sources/Constant',[205 55 235 80],{},'Value','1','SampleTime','1');
node('Twice','Math Operations/Gain',[145 260 185 290],{'Split'},'Gain','2');
labels={'Cos A','Sin A','Cos 2A','Sin 2A'};
for k=1:4
    z='Split';if k>2,z='Twice';end
    node(labels{k},'Math Operations/Trigonometric Function',[220 45+k*60 265 75+k*60],{z},'Operator',lower(labels{k}(1:3)));
end
node('Basis','Signal Routing/Mux',[315 65 320 300],[{'One'} labels],'Inputs','5');
for tag={'nom','slope','b0','b1','b2'}
    key=tag{1};y=80+100*find(strcmp(key,{'nom','slope','b0','b1','b2'}));
    node(key,'Math Operations/Gain',[390 y 460 y+40],{'Basis'},'Gain',key,'Multiplication','Matrix(K*u)');
end
% 408帧因果滑窗。先替换危险分母，再做除法，避免盲角产生无穷值。
node('Residual','Math Operations/Sum',[500 130 530 165],{'Split/2','nom'},'Inputs','+-');
fir='Discrete/Discrete FIR Filter';cmp='Logic and Bit Operations/Compare To Constant';
node('Count',fir,[585 30 660 65],{'One'},'Coefficients','ones(1,408)');
node('Numerator',fir,[585 130 660 165],{'Residual'},'Coefficients','ones(1,408)');
node('Denominator',fir,[585 280 660 315],{'slope'},'Coefficients','ones(1,408)');
node('Warm',cmp,[735 30 805 65],{'Count'},'relop','>=','const','408');
node('Magnitude','Math Operations/Abs',[695 330 735 360],{'Denominator'});
node('Observable',cmp,[770 330 875 360],{'Magnitude'},'relop','>=','const','408*minS');
node('Safe divisor','Signal Routing/Switch',[920 270 960 330],{'Denominator','Observable','One'},'Criteria','u2 ~= 0');
node('Delta','Math Operations/Product',[1000 135 1030 180],{'Numerator','Safe divisor'},'Inputs','*/');
node('Estimate','Math Operations/Bias',[1070 140 1125 175],{'Delta'},'Bias','50');
node('Distance','Math Operations/Abs',[1055 210 1100 240],{'Delta'});
node('In range',cmp,[1140 210 1200 240],{'Distance'},'relop','<=','const','6');
node('Trusted','Logic and Bit Operations/Logical Operator',[1240 65 1285 130],{'Warm','Observable','In range'},'Operator','AND','Inputs','3');
% 仅积分端可沿用历史值。发布端在异常后重新积累完整816帧。
cast='Signal Attributes/Data Type Conversion';
node('Good',cast,[1320 40 1375 75],{'Trusted'},'OutDataTypeStr','double');
node('History',fir,[1420 40 1495 75],{'Good'},'Coefficients','ones(1,816)');
node('Ready',cmp,[1540 40 1605 75],{'History'},'relop','>=','const','816');
node('Flag',cast,[1650 40 1705 75],{'Ready'},'OutDataTypeStr','double');
node('Hold','Signal Routing/Switch',[1355 160 1395 220],{'Estimate','Trusted',''},'Criteria','u2 ~= 0');
node('Previous','Discrete/Unit Delay',[1450 235 1510 270],{'Hold'},'InitialCondition','50','SampleTime','1');
add_line(m,'Previous/1','Hold/3','autorouting','on');
% 三点插值写成霍纳形式，输入为保持频差相对50 mHz的偏移。
node('Offset','Math Operations/Bias',[1440 315 1495 350],{'Hold'},'Bias','-50');
node('Quadratic','Math Operations/Product',[1505 565 1540 600],{'b2','Offset'});
node('Linear','Math Operations/Sum',[1570 475 1605 515],{'b1','Quadratic'},'Inputs','++');
node('Scale','Math Operations/Product',[1650 460 1685 495],{'Linear','Offset'});
node('Bias rate','Math Operations/Sum',[1720 365 1755 405],{'b0','Scale'},'Inputs','++');
node('Results','Signal Routing/Mux',[1800 80 1805 355],{'Hold','Flag','Bias rate'},'Inputs','3');
node('Trace','built-in/Outport',[1850 209 1880 223],{'Results'});
save_system(m,file);clear guard
load_system(file);guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
% 各条独立冷启动，含降频、名义、升频、盲角和留出角的正反向、静止记录。
cases=[1 1;1 5;1 7;4 7;4 16;5 9;6 17];t=(0:20399)';err=zeros(size(cases,1),3);eligible=zeros(size(cases,1),1);
for k=1:size(cases,1)
    fp=fopen(fullfile(folder,sprintf('timing73_b%d.bin',cases(k,1))),'r','ieee-le');assert(fp>=0);
    g=onCleanup(@()fclose(fp));assert(fseek(fp,(cases(k,2)-1)*20400*16,'bof')==0);
    x=fread(fp,[20400 2],'double');clear g
    [f,ok,b]=split73_estimate(x(:,1),x(:,2),cal);
    in=Simulink.SimulationInput(m);o=sim(in.setExternalInput([t x]));y=o.yout;
    assert(isequal(size(y),[20400 3]));err(k,:)=max(abs(y-[f ok b]),[],1);
    eligible(k)=sum(y(8501:end,2));disp([cases(k,:) err(k,:) eligible(k)]);
end
assert(all(err(:,1)<1e-9 & err(:,2)==0 & err(:,3)<1e-12) && eligible(4)==0);
out=struct('block_row',cases,'frames',numel(t)*size(cases,1),'max_abs_errors',err,'eligible_post_step',eligible);
fid=fopen(fullfile(folder,'timing73_native.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(out));clear g
disp('NATIVE73_PASS');

    function node(name,lib,pos,inputs,varargin)
        % 只使用标准库元件。没有端口号时取源模块的第一个端口。
        if ~startsWith(lib,'built-in/'),lib=['simulink/' lib];end
        add_block(lib,[m '/' name],'Position',pos,varargin{:});
        for j=1:numel(inputs)
            a=inputs{j};if isempty(a),continue;end
            if ~contains(a,'/'),a=[a '/1'];end
            add_line(m,a,[name '/' num2str(j)],'autorouting','on');
        end
    end
end
