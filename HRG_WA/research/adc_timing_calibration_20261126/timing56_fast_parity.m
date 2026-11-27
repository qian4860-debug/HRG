function report=timing56_fast_parity(project,folder,method,reference,fastDir)
% 在16位、Y晚半拍的校准闭环下，对负、零、正低速逐码核查整个加速模型。
% 对第一个量化分界，使用原逐拍模型的内部探针，并从加速模型实际保存的码流重放量化前电压。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    method (1,:) char=fileparts(mfilename('fullpath'))
    reference (1,:) char=method
    fastDir (1,:) char=fullfile(project,'research','adc_robustness_20261123')
end
addpath(fastDir,fullfile(project,'research','three_angle_observation_20261115'));addpath(method,reference);
base=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
w=base.modes(strcmp({base.modes.mode},'tdm_shared')).calibration_rad_s;
rates=[-.3 0 .3]; micro=[]; grouped=[]; rows={};
for j=1:numel(rates)
    c=timing56_config(project,16,28.125,rates(j),[0 8]);
    cap=timing56_reference_capture(16,[0 c.Ts/2],560071);
    frozen=timing56_estimate(cap); assert(frozen.ok);
    K=adc55_frame_kernel(c); K.adcDetect=c.detect*timing56_rotation(c.w,frozen.delay_s);
    stream=adc55_stream(c);
    [a,stats,code]=adc55_fast_run(c,K,stream,true);
    cslow=c;cslow.detect=K.adcDetect;
    [~,trace,~,mon,b,probe]=five_reference(cslow,true);
    adcTicks=mon(mon(:,2)==1,1);
    dacTicks=find(trace(:,2))-1; dacTicks=dacTicks(dacTicks<(size(b,1)*c.frame));
    slowADC=mon(mon(:,2)==1,7:8)/c.adcStep;slowDAC=trace(dacTicks+1,7:8)/c.dacStep;
    assert(isequal(size(slowADC),size(code.adc)) && isequal(size(slowDAC),size(code.dac)));
    adcDiff=slowADC~=code.adc;dacDiff=slowDAC~=code.dac;
    % 首个不一致按实际时钟排序，并登记通道、两侧量化前电压及其距最近半LSB的有符号差。
    first=struct('device','none');
    ia=find(any(adcDiff,2),1);id=find(any(dacDiff,2),1);
    if ~isempty(ia) && (isempty(id) || adcTicks(ia)<dacTicks(id))
        ch=find(adcDiff(ia,:),1); tick=adcTicks(ia);
        z=replay(c,K,code,stream,tick,'adc',ch);
        first=origin('adc',ch,tick,c.Ts,c.adcStep,probe(tick+1,4+ch),z,slowADC(ia,ch),code.adc(ia,ch));
    elseif ~isempty(id)
        ch=find(dacDiff(id,:),1); tick=dacTicks(id);
        z=replay(c,K,code,stream,tick,'dac',ch);
        first=origin('dac',ch,tick,c.Ts,c.dacStep,probe(tick+1,2+ch),z,slowDAC(id,ch),code.dac(id,ch));
    end
    assert(isequal(a(:,[1 5:8 10]),b(:,[1 5:8 10])) && all(a(:,8)==1));
    assert(stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0);
    grouped(j,:)=score(c,a,w);micro(j,:)=score(c,b,w); %#ok<AGROW>
    rows{j}=struct('truth_mrad_s',rates(j),'adc_codes',numel(slowADC),'dac_codes',numel(slowDAC),...
        'adc_mismatch_XY',sum(adcDiff),'dac_mismatch_XY',sum(dacDiff),...
        'max_adc_delta_LSB',max(abs(slowADC-code.adc),[],'all'),...
        'max_dac_delta_LSB',max(abs(slowDAC-code.dac),[],'all'),'matched_frame_flags',size(a,1),...
        'first',first,'fast_rate_mrad_s',grouped(j,:),'per_tick_rate_mrad_s',micro(j,:));
    fprintf('%+.1f: %d ADC and %d DAC differences. Late rate: %.12g / %.12g mrad/s\n',...
        rates(j),nnz(adcDiff),nnz(dacDiff),grouped(j,2),micro(j,2));
    clear probe trace mon
end
report=struct('scope','16b G8 X/Y = 0/8 sixteenths, calibrated, three independent rate seeds', ...
    'max_threads',maxNumCompThreads,'rows',[rows{:}],'fast',paired(grouped),'per_tick',paired(micro),...
    'max_rate_difference_mrad_s',max(abs(grouped-micro),[],'all'));
fid=fopen(fullfile(folder,'timing56_fast_parity.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end

function f=origin(device,ch,tick,ts,lsb,u,v,a,b)
% 两个相邻码之间的边界由较小码加半 LSB 取得，正负输入约定相同。
boundary=(min(a,b)+.5)*lsb;
assert(round(u/lsb)==a && round(v/lsb)==b && abs(a-b)==1);
f=struct('device',device,'channel',ch,'tick',tick,'time_s',tick*ts,'slow_code',a,'fast_code',b,...
    'slow_voltage_V',u,'fast_voltage_V',v,'boundary_V',boundary,...
    'slow_signed_distance_LSB',(u-boundary)/lsb,'fast_signed_distance_LSB',(v-boundary)/lsb);
end

function v=replay(c,K,code,stream,tick,device,ch)
% 码流已冻结，重建出首个差异之前的同一机电轨迹。避免将参考内部状态代入加速重放。
frame=floor(tick/c.frame);slot=mod(tick,c.frame);
if strcmp(device,'dac')
    cmd=c.startCommand;
    if frame>0
        a=code.adc((frame-1)*c.n+(1:c.n),:)*c.adcStep;
        iq=K.adcDetect*(2/c.n)*reshape(a'*K.sense,[],1);I=iq(1:2);Q=iq(3:4);
        phi=atan2(2*dot(I,Q),dot(I,I)-dot(Q,Q))/2;R=[cos(phi) -sin(phi);sin(phi) cos(phi)];
        principal=[I Q]*R;e=principal(:,1)/max(norm(principal(:,1)),1e-9);
        energy=dot(I,I)+dot(Q,Q);force=c.forceScale*[-c.quad*principal(:,2),-(c.gamma+c.agc*(1-sqrt(energy)))*e]*R';
        cmd=c.drive*force(:);
    end
    raw=K.drive*reshape(cmd,2,2)';v=raw(slot+1,ch);return
end
x=c.x0;
for k=0:frame
    u=code.dac(k*c.n+(1:c.n),:)*c.dacStep;
    state=K.base*x+K.input*reshape(u',[],1);x=K.advance*state;
end
raw=reshape(K.cv*state,2,[])';v=raw(slot-c.senseStart+1,ch);
v=v+c.p.adc_noise_rms*stream(tick+1,ch);
v=v+(c.p.adc_dither_lsb_rms*c.adcStep)*stream(tick+1,2+ch);
end

function rate=score(c,a,w)
% 沿用半开时间窗；保持速率差异独立于时间戳舍入口径。
t=a(:,1)-a(1,1);theta=split_bias_angle(a(:,4),a(:,9),c.frame*c.Ts,w,.05);
windows=[.02 .06;.16 .24];rate=zeros(1,2);
for m=1:2
    keep=t>=windows(m,1)&t<windows(m,2);x=t(keep)-mean(t(keep));
    rate(m)=1000*(x'*theta(keep))/(x'*x);
end
end

function s=paired(v)
% 正负方向和绝对误差同时合格后，仍须通过 ±5% 成对增益门。
g=(v(3,:)-v(1,:))/.6;direction=v(1,:)<0 & v(3,:)>0;
pair=direction & abs(g-1)<=.05 & abs(v(1,:)+.3)<=.25 & abs(v(3,:)-.3)<=.25;
s=struct('gain',g,'direction',direction,'pair_pass',pair,'zero_pass',abs(v(2,:))<=.25);
end
