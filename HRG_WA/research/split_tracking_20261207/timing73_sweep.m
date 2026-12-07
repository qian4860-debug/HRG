function timing73_sweep(project,folder,workers,blocks)
% 第73号。保持第72号的末码补偿、机电反馈及ADC，唯一额外通道为量化I/Q计算的有符号S3。
% 第0组为独立静止标定。1..6组各对应一个面板的一组三种子，覆盖全部频差和镜像输入。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
    blocks (1,:) double {mustBeInteger,mustBeInRange(blocks,0,6)}=0:6
end
t0=tic;research=fullfile(project,'research');
prior=fullfile(research,'dac_dyn_rtl_20261207');
memory=fullfile(research,'dac_memory_20261207');
addpath(prior,memory,'-end');
proto=jsondecode(fileread(fullfile(folder,'timing73_protocol.json')));
addpath(fullfile(research,'dac_inl_cal_20261207'), ...
        fullfile(research,'zero_angle_attribution_20261201'), ...
        fullfile(research,'bp_nsd_drive_20261203'), ...
        fullfile(research,'adc_robustness_20261123'), ...
        fullfile(research,'matched_direction_windows_20261130'),'-end');

prot71=jsondecode(fileread(fullfile(prior,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));


s12=s65;s12.frames=proto.frames;
seed=reshape(proto.calibration.seed,1,[]);
% 构造0.25 uV P4独立静态标定表与动态标定参数
lsb12=2^-12;
[profiles70,~,~]=dac70_build_profiles_and_cal(prot70,lsb12);
p4True=profiles70.P4_unseen_segmented_1p0;
codes=(-2048:2047)';
inWin=(codes>=-512) & (codes<=512);
denseMask=inWin | (mod(codes,32)==0) | (codes==-2048) | (codes==2047);
rngS=RandStream('mt19937ar','Seed',prot71.physical_dac_model.static_bench_seed);
obsIdx=find(denseMask);
obsMeas=p4True(obsIdx,:)+(prot71.physical_dac_model.static_bench_noise_uV*1e-6/lsb12)*randn(rngS,numel(obsIdx),2);
dhatFloat=zeros(size(p4True));
for ch=1:2
    dhatFloat(:,ch)=interp1(codes(obsIdx),obsMeas(:,ch),codes,'linear');
end
dhatQ12=round(dhatFloat*4096);

if workers>0 && isempty(gcp('nocreate'))
    parpool('Threads',workers);
end

% 状态转移矩阵仅与角速率和模态频差有关。初角只改变初态，每个初角均核实其矩阵。
pm=prot71.physical_dac_model;
[cRef,K0]=timing65_setup(project,s12,25.3125,.05,0,seed);
Ts=cRef.Ts;
tauR=pm.tau_rise_ns(:)'*1e-9;tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR));gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6;blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2));gFh=gFTrue.*(1+eNom(3:4));



bench=jsondecode(fileread(fullfile(memory,'timing72_probe1.json')));
q=make_tr_qcfg(cRef,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue);
taps=bench.tap_q24;
% 先构建名义三速率核及上下频差核。观测端的时间偏差标定保持不变。
freqs=[50 45 55 44 56];speeds=[0 .01 -.01];bank=K0;
for i=1:5
    for j=1:3
        if (i==1 && j==1) || (i>3 && j>1),continue;end
        cf=timing56_config(project,16,25.3125,speeds(j),s65.offset_16(:)',seed,freqs(i)/1000);
        K=adc55_frame_kernel(cf);K.adcDetect=cRef.detect*cRef.timingIQ;
        if i<=3,ix=3*(i-1)+j;else,ix=6+i;end
        bank(ix)=K;
    end
end
fprintf('Kernel bank ready: %.1f s.\n',toc(t0));
panels=proto.panels;
for block=blocks
    if block==0
        panel=0;si=1;angles=proto.calibration.angles_deg(:)';seed=proto.calibration.seed(:)';
        nf=proto.calibration.frames;levels=proto.calibration.split_mHz(:)';pols=0;
    else
        panel=1+(block>3)+(block>4);si=block-[0 3 4]*double((1:3)'==panel);
        cfg=panels(panel);angles=cfg.angles_deg(:)';seeds=reshape(cfg.seeds,[],3);
        seed=seeds(si,:);nf=proto.frames;levels=proto.split_after_mHz(:)';pols=proto.polarities(:)';
    end
    c=cRef;c.duration=nf/1700;c.p.noise_seed=seed(1);c.p.adc_dither_seeds=seed(2:3)';
    c.p.dac_bits=12;c.dacStep=2^-12;c.p.adc_bits=16;c.adcStep=2/2^16;c.adcMin=-1;c.adcMax=1-c.adcStep;
    c.p.adc_noise_rms=20e-6;c.p.adc_dither_lsb_rms=0;
    inputs=[];starts=[];seqs=[];
    for beta=angles
        for split=levels
            % 各初角取相同的硬件参数，标定组从指定静态频差直接起振。
            startHz=.05;if block==0,startHz=split/1000;end
            base=timing56_config(project,16,beta,0,s65.offset_16(:)',seed,startHz);
            if block~=0 || split==50
                assert(isequal(base.Ad,c.Ad) && isequal(base.Bd,c.Bd) && isequal(base.pickoff,c.pickoff));
            end
            assert(isequal(base.drive,c.drive) && isequal(base.detect,c.detect) && isequal(base.startCommand,c.startCommand));
            for pol=pols
                if block==0
                    id=[10 1 11];seq=ones(nf,1)*id(levels==split);
                else
                    % 只在指定帧切换状态推进核，不重置机械、DAC历史、角度或控制器。
                    seq=ones(nf,1);seg=prot71.transient_recovery.segments;
                    for k=1:numel(seg)
                        v=seg(k).truth_mrad_s*pol;
                        seq(round(seg(k).start_s*1700)+1:round(seg(k).end_s*1700))=find(speeds==v);
                    end
                    step=round(proto.split_step_s*1700);
                    seq(step+1:end)=seq(step+1:end)+3*(find(freqs==split)-1);
                end
                inputs(end+1,:)=[beta split pol];starts(:,end+1)=base.x0;seqs(:,end+1)=seq; %#ok<AGROW>
            end
        end
    end
    stream=adc55_stream(c);nc=size(inputs,1);
    records=cell(nc,1);trace=zeros(nf,2,nc);
    fprintf('Block %d: %d records, %.1f s.\n',block,nc,toc(t0));
    parfor (j=1:nc,workers)
        cc=c;cc.x0=starts(:,j);
        [f,st,~,s3]=adc55_fast_run(cc,bank,stream,false,seqs(:,j),false,@(v,h)dac72_memory(v,h,q,taps));
        assert(isequal(size(f),[nf 10]) && all(isfinite(s3)) && max(abs(s3))<=1);
        valid=all(f(:,[5:8 10])==1,2);trace(:,:,j)=[f(:,4) s3];
        records{j}=struct('angle',inputs(j,1),'split',inputs(j,2),'polarity',inputs(j,3), ...
             'valid',nnz(valid),'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
    end
    clear stream
    prefix=fullfile(folder,sprintf('timing73_b%d',block));
    fid=fopen([prefix '.bin'],'w','ieee-le');assert(fid>=0);closer=onCleanup(@()fclose(fid));
    assert(fwrite(fid,trace,'double')==numel(trace));clear closer
    data=struct('block',block,'panel',panel,'seed_index',si,'seed',seed,'frames',nf,'B',c.B, ...
       'weights',c.splitCalibration(:,2),'D',cal62.D,'Z',cal62.Z,'rows',[records{:}]);
    write_json([prefix '.json'],data);
    fprintf('Block %d complete %.1f s.\n',block,toc(t0));
end
end

function write_json(path,data)
% 先写临时文件，全部关闭后再替换，避免将部分结果带入复算。
tmp=tempname(fileparts(path));fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(data));clear guard
[ok,msg]=movefile(tmp,path,'f');assert(ok,msg);
end

function qcfg=make_tr_qcfg(c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue)
z4096=zeros(4096,2);
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',z4096,'dhat_q12',z4096,'cal_en',false,'dyn_en',false,'glitch_cal_en',false, ...
    'gamma_rise_q12',[0 0],'gamma_fall_q12',[0 0],'ginv_rise_q12',[0 0],'ginv_fall_q12',[0 0], ...
    'glitch_q12',[0 0],'phys_settling_en',false,'phys_glitch_en',false,'phys_leakage_en',false, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue,'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
    qcfg.delta_true=p4True;qcfg.dhat_q12=dhatQ12;qcfg.cal_en=true;
    qcfg.dyn_en=true;qcfg.glitch_cal_en=true;
    qcfg.gamma_rise_q12=round(gRh*4096);qcfg.gamma_fall_q12=round(gFh*4096);
    qcfg.ginv_rise_q12=round((gRh./(1-gRh))*4096);qcfg.ginv_fall_q12=round((gFh./(1-gFh))*4096);
    qcfg.glitch_q12=round((glVTrue.*(1+glErr)/(2^-12))*4096);
    qcfg.phys_settling_en=true;qcfg.phys_glitch_en=true;qcfg.phys_leakage_en=true;
end
