function wl82_layout(m)
% 把旧分层模型的 In1、Out1 替换为物理名称。按层排线，避免多路反馈从计算块上穿过。
iq={'Ix','Iy','Qx','Qy'}; inv=[iq {'Energy','Quad','Diff','Cross','Elliptic','Phase'}];
forces={'FxI','FyI','FxQ','FyQ'};
cmd={'EnergyCmd','QuadCmd','PllCmd'};
heads={'Rate','Acceleration','Temp','Virtual'};
named('Environment',{},heads);
named('Mechanical_Head',[{'ForceX','ForceY'} heads(1:3)],{'PosX','PosY','VelX','VelY'});
named('Capacitive_CV_PGA_AA',{'PosX','PosY','DriveVx','DriveVy'},{'AfeX','AfeY'});
named('ADC_Clock_Conversion',{'AfeX','AfeY','VelX','VelY'},{'AdcX','AdcY','Overload'});
named('NCO_IQ_CIC_FIR',{'AdcX','AdcY','LoPhase'},iq);
named('NCO',{'CorrectionHz'},{'LoPhase'});
named('DAC_Driver_Force',[forces {'LoPhase'}],{'ForceX','ForceY','DriveVx','DriveVy','DacVx','DacVy'});
for node={'PI_PIR_Startup','Discrete_PI_AntiWindup','Controller'}
    named(node{1},[inv {'Virtual'}],[forces {'CorrectionHz'} cmd]);
end
for node={'Algorithms_Kalman_RLS_FRP','Algorithms'}
    names=[inv {'Angle','Speed','Valid','Rim','RawRate','RateBias','KfUpdates','KfRejects','CalUpdates',...
        'FrpUpdates','Coverage','Confidence','FrpAlpha','ValidCount','InvalidCount','CalAlpha'}];
    named(node{1},[iq {'Temp','Virtual','Permit'} cmd {'Overload'}],names);
end
sub=find_system(m,'FollowLinks','off','LookUnderMasks','none','BlockType','SubSystem');
for n=numel(sub):-1:1
    if strcmp(get_param(sub{n},'LinkStatus'),'none') && numel(find_system(sub{n},'SearchDepth',1,'Type','Block'))>5
        Simulink.BlockDiagram.arrangeSystem(sub{n},'FullLayout','true');
        set_param(sub{n},'ZoomFactor','FitSystem');
    end
end
Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');set_param(m,'ZoomFactor','FitSystem');
    function named(node,inputs,outputs)
        path=[m '/' node];if getSimulinkBlockHandle(path)<0,return;end
        for pair={'Inport',inputs;'Outport',outputs}'
            group=find_system(path,'SearchDepth',1,'BlockType',pair{1});
            for j=1:numel(group)
                i=str2double(get_param(group{j},'Port'));
                if i<=numel(pair{2}),label=pair{2}{i};else,label=sprintf('Diag_%02d',i);end
                if strcmp(pair{1},'Inport'),label=['in_' label];else,label=['out_' label];end
                if getSimulinkBlockHandle([path '/' label])<0,set_param(group{j},'Name',label);end
            end
        end
    end
end
