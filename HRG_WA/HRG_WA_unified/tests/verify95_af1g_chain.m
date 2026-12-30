function R=verify95_af1g_chain(dest)
% 核对图内读出模块与逐拍 MATLAB 参考，包括过载段。
% Verify raw decoded ADC logic by copying the actual saved SLX subsystem.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
[p,carrier]=case95_af1g();
m='af1g95_adc_fixture'; assert(~bdIsLoaded(m) && ~bdIsLoaded(carrier));
load_system(which([carrier '.slx'])); keep=onCleanup(@()close_system(carrier,0));
new_system(m); closeModel=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
    'EnableMultiTasking','off','ReturnWorkspaceOutputs','on','SaveTime','off',...
    'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
ws=get_param(m,'ModelWorkspace');
assignin(ws,'af1g95_enabled',1); assignin(ws,'af1g95_pcmScale',2^19);
g=plant83Graph(m); g.input({'signal','noise'});
for n={'signal','noise'}
    set_param([m '/' n{1}],'SampleTime',num2str(p.Ts,17),'Interpolate','off');
end
add_block([carrier '/Acquisition/ADCA'],[m '/Readout']);
g.link('Readout','signal','noise');
a=plant83Graph([m '/Readout']); a.block('Outport','decoded','Port','3');
a.wire('DeltaSigma4/1','decoded');
g.output({'volts','overload','decoded'},{'Readout/1','Readout/2','Readout/3'});
N=27200; k=(0:N-1)'; t=k*p.Ts; tl=t; tl(2:end)=tl(2:end)-.1*p.Ts;
seed=95113; rng(seed,'twister'); noise=randn(N,1);
x=.48*cos(2*pi*k/200+.18);
% Bipolar overload and recovery, placed after the clean 100-cycle test.
x(22001:22100)=1.2; x(22201:22300)=-1.2;
x(23201:25200)=linspace(-.94,.94,2000)';
rows={};
for arm=1:3
    [p,~,tag]=case95_af1g(arm);
    n=noise*p.adcRms; ds=Simulink.SimulationData.Dataset;
    for v={x,n}
        s=v{1}; ds=ds.addElement(timeseries([s;s(end)],[tl;t(end)+p.Ts]));
    end
    in=Simulink.SimulationInput(m); in=in.setExternalInput(ds);
    in=in.setVariable('af1g95_enabled',p.useSigma,'Workspace',m);
    in=in.setVariable('af1g95_pcmScale',2^(max(p.readBits,18)-1),'Workspace',m);
    in=in.setModelParameter('StopTime',num2str(t(end),17));
    y=sim(in); data=y.yout;
    val=double(data.getElement(1).Values.Data(:)); flag=double(data.getElement(2).Values.Data(:));
    raw=8*double(data.getElement(3).Values.Data(:))-.5;
    [ref,clip]=af1g95_reference(x,n,p.readBits);
    [~,~,decoded]=af1g95_reference(x,n,4);
    assert(numel(val)==N&&all(isfinite(val))&&max(abs(ref-val))<1e-12);
    assert(nnz(flag~=clip)==0&&nnz(decoded~=raw)==0&&numel(unique(raw))==16);
    assert(sum(flag(1:20000))==0&&sum(flag)>0);
    idx=201:20200;
    ph=2*pi*k(idx)/200;
    basis=[cos(ph) sin(ph) ones(numel(idx),1)];
    pars=basis\val(idx);
    tone=basis(:,1:2)*pars(1:2); residual=val(idx)-basis*pars;
    expected=.18-2*pi*p.feedbackDelay/200;
    diffPhase=angle(exp(1i*(atan2(-pars(2),pars(1))-expected)));
    rows{end+1}=struct('chain',tag,'samples',N,'seed',seed,'decoded4Levels',numel(unique(raw)),...
        'decoded4Mismatch',nnz(decoded~=raw),'flagMismatch',nnz(flag~=clip),...
        'maxVoltDiff',max(abs(ref-val)),'clipStress',sum(flag),...
        'cleanToneGain',hypot(pars(1),pars(2))/.48,'phaseResidual_mrad',1e3*diffPhase,...
        'widebandToneRatio_dB',20*log10(norm(tone)/norm(residual))); %#ok<AGROW>
end
R=struct2table([rows{:}]); writetable(R,fullfile(dest,'af1g95_chain.csv'));
end
