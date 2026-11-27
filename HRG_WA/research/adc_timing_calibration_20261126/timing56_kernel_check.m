function report=timing56_kernel_check(project,folder,referenceDir)
% 对拍物理取样的正负时刻，并验证理想零相移保持量化前后全部信号及有效码。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    referenceDir (1,:) char=fileparts(mfilename('fullpath'))
end
legacy=fullfile(project,'research','adc_aperture_20261123');
addpath(fullfile(project,'research','adc_robustness_20261123'),legacy,referenceDir);
addpath(fileparts(mfilename('fullpath')));
rows={};
for bits=[12,16]
    speed=.3; beta=28.125;
    [c,nominal]=timing56_config(project,bits,beta,speed,[1 -1]);
    z=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,...
        'adc_span',2,'fs',16/c.Ts,'allow_adc_underclock',true);
    fine=three_mode_split_config('tdm_shared',speed/1000,.05,beta,c.duration,bits,z);
    half=aperture_config(project,bits,beta,speed,[0 4]);
    calc=timing56_config(project,bits,beta,speed,[0 8]);
    halfResidual=norm(half.pickoff-calc.pickoff,'fro')/norm(half.pickoff,'fro');
    % 从起始命令构造第一个实际驱动窗并传播到检测窗。随后由当前拍的前一状态
    % 分别正向走17或15个细步，避免测试参照也使用右除重建负延迟。
    K=adc55_frame_kernel(c);raw=K.drive*reshape(c.startCommand,2,2)';
    u=min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep));
    x=K.base*c.x0+K.input*reshape(u',[],1);E17=fine.As^17;E15=fine.As^15;
    maxDiff=zeros(1,2);peak=zeros(1,2);
    for k=2:c.validEnd-c.senseStart
        now=c.As*x;
        probe=[nominal(1,:)*E17*x,nominal(2,:)*E15*x];
        maxDiff=max(maxDiff,abs((c.pickoff*now)'-probe));peak=max(peak,abs(probe));
        x=now;
    end
    % 两种代码路径共享同一真实波形。理想零旋转必须保留所有已发布 I/Q 派生量和码字。
    zero=timing56_config(project,bits,beta,speed,[0 0]);zero.duration=.006;
    stream=adc55_stream(zero);K0=adc55_frame_kernel(zero);
    [ref,s0,code0]=adc55_fast_run(zero,K0,stream,true);
    K0.adcDetect=zero.detect*timing56_rotation(zero.w,[0 0]);
    [a,s1,code1]=adc55_fast_run(zero,K0,stream,true);
    assert(halfResidual<1e-12 && all(peak>1e-6) && max(maxDiff)<1e-12);
    assert(isequal(a,ref) && isequal(s0,s1) && isequal(code0,code1));
    rows{end+1}=struct('bits',bits,'matched_half_tick_pickoff_relative',halfResidual,...
        'compared_physical_slots',k-1,'max_physical_voltage_difference_V',maxDiff,...
        'probe_peak_V',peak,'identity_frames',size(a,1),'identity_adc_channel_codes',numel(code0.adc),...
        'identity_dac_channel_codes',numel(code0.dac),'identical',true); %#ok<AGROW>
end
report=struct('scope','direct-forward 17/15 fine steps; old positive half-tick map; ideal R(0) integer codes','rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing56_kernel_check.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
