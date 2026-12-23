function cal=probe89(dest)
% #89 合成隔离台架。先运行 probe89，再用 cal89.csv 设定闭环。
% 每音起始丢弃 3200 拍，另取 640000 拍。没有机械量、当前环路相位或运动标签。
if ~isfolder(dest),mkdir(dest);end
keep=rng;guard=onCleanup(@()rng(keep));
a=afeConvPara();train=1700*[2 3 6 11 17 29];blind=[6800 23800];
assert(isempty(intersect(train,blind)));
rows={};details={};spectrum={};score={};
for key=["sym" "pole" "elec" "skew"]
    for temp=[25 -40 85]
        seed=89000+numel(rows);rng(seed,'twister');
        c=probe89_config(key,temp);
        for j=1:2
            [H,clips]=sweep(c,j,[train blind],0,.66,1,a);
            [tx,txClips]=readback(c.tx(j),c.sigma,a);
            r=probe89_fit(train,H(1:end-2),blind,H(end-1:end),a.fs,clips+txClips,true);
            ch=char('A'+j-1);
            details{end+1}=struct2table(merge(key,temp,ch,seed,r)); %#ok<AGROW>
            f=[train blind]';
            meta=repmat(table(key,temp,string(ch),'VariableNames',{'key','temp','channel'}),numel(f),1);
            spectrum{end+1}=[meta table(f,ismember(f,blind),real(H(:)),imag(H(:)),...
                'VariableNames',{'Hz','holdout','realH','imagH'})]; %#ok<AGROW>
            % 真值只进入事后评分文件，不能用于系数估计或修正。
            score{end+1}=table(key,temp,string(ch),1e6*(r.fc/c.f(j)-1),...
                1e6*(r.g/c.g(j)-1),r.delay-c.delay(j),1e6*(tx/c.tx(j)-1),...
                'VariableNames',{'key','temp','channel','fc_ppm','g_ppm','delay_err','tx_ppm'}); %#ok<AGROW>
            if j==1,A=r;dA=tx;else,B=r;dB=tx;end
        end
        rows{end+1}=table(key,temp,A.fc,B.fc,A.g,B.g,A.delay,B.delay,dA,dB,double(A.ok && B.ok),...
            'VariableNames',{'key','temp','fcA','fcB','gA','gB','delayA','delayB','dA','dB','ok'}); %#ok<AGROW>
    end
end
cal=vertcat(rows{:});writetable(cal,fullfile(dest,'cal89.csv'));
writetable(vertcat(details{:}),fullfile(dest,'probe89_fit.csv'));
writetable(vertcat(spectrum{:}),fullfile(dest,'probe89_spectrum.csv'));
writetable(vertcat(score{:}),fullfile(dest,'probe89_score.csv'));
disp(cal);
controls(dest,train,blind,a);
assert(all(cal.ok==1),'部分标定未通过，禁止加载故障行。');
end

function s=merge(key,temp,ch,seed,r)
s=r;s.key=key;s.temp=temp;s.channel=string(ch);s.seed=seed;
end

function [H,clips]=sweep(c,j,hz,extra,amp,sourceGain,a)
% 各音在电流参考平面独立注入，x 是已知电流乘以标称跨阻。
% addNoise 在量化前叠加高斯读出噪声和独立三角抖动，避免相干采样固化量化误差。
N=200*a.frame;M=a.frame;
assert(all(abs(round(hz*N/a.fs)-hz*N/a.fs)<1e-8));
n=(0:N+M-1)';H=zeros(size(hz));clips=0;
for k=1:numel(hz)
    phase=2*pi*hz(k)/a.fs*n+.31;
    x=amp*cos(phase);
    [~,y,hit]=probe89_path(sourceGain*x/a.Rcv,addNoise(N+M,c.sigma),c.f(j),c.g(j),c.delay(j),extra);
    clips=clips+nnz(hit);b=exp(1i*phase(M+1:end));
    H(k)=(b'*y(M+1:end))/(b'*x(M+1:end));
end
end

function v=addNoise(n,sigma)
v=sigma*randn(n,1)+(rand(n,1)-rand(n,1))/32768;
end

function [tx,clips]=readback(gain,sigma,a)
% 独立单位增益、同相时钟的 16 位电压表读回增益级之后的驱动电压。
% 参考电压来自独立复算的 #85D 标称 DEF12 模型，含 RC、INL 和大进位毛刺。
n=(0:a.frame*200-1)';cmd=.38*cos(2*pi*n/800+.27);
gate=double(mod(n,a.frame)<a.driveEnd);
physical=gain*dac85d_gated(cmd,gate,[],a);
word=round((physical+addNoise(numel(n),sigma))*32768);
code=min(32767,max(-32768,word));clips=nnz(code~=word);
ref=dac85d_gated(cmd,gate,[],a);
tx=(ref'*(code/32768))/(ref'*ref);
end

function controls(dest,train,blind,a)
c=probe89_config("skew",25);cases=["repeat" "one" "near" "second" "clip" "sourceFlag" "sourceHidden"];
rows={};
for k=1:numel(cases)
    seed=89200+k;rng(seed,'twister');
    hz=train;extra=0;amp=.66;source=1;trusted=true;
    switch cases(k)
        case "one",hz=train(1);
        case "near",hz=[6630 6970 7140];
        case "second",extra=96000;
        case "clip",amp=1.32;
        case "sourceFlag",source=1.01;trusted=false;
        case "sourceHidden",source=1.01;
    end
    [H,clips]=sweep(c,1,[hz blind],extra,amp,source,a);
    r=probe89_fit(hz,H(1:end-2),blind,H(end-1:end),a.fs,clips,trusted);
    r.test=cases(k);r.seed=seed;r.g_error_ppm=1e6*(r.g/c.g(1)-1);
    rows{end+1}=struct2table(r); %#ok<AGROW>
end
R=vertcat(rows{:});disp(R);writetable(R,fullfile(dest,'probe89_controls.csv'));
% 未报告的同源增益漂移与真实接收增益等价，即使盲频复验也无法分离。
assert(isequal(R.ok,logical([1 0 0 0 0 0 1]')) && R.g_error_ppm(end)>9900);
end
