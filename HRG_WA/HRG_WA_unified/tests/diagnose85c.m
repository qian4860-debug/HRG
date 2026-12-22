function [W,Q]=diagnose85c(cache,dest,qcache)
% #85C 只读 #85B 旧系数。归因不拟合，不把机械状态、温度和输入角速度接入估计器。
% cache 由 sweep85b(cache,m,[10:12 15:17 31:33],false) 生成，m=1:3。
% qcache 由 quant85c(qcache) 生成。两类 .mat 仅作临时交换，结果落为 CSV。
if nargin<3,qcache=fullfile(cache,'quant85c');end
if ~isfolder(dest),mkdir(dest);end
ref=fileparts(which('case85b'));
fit=jsondecode(fileread(fullfile(ref,'fit85b.json')));
previous=readtable(fullfile(ref,'motion85b.csv'));
starts=[.50 .75 1 1.25 1.50];
windows=struct([]);quant=struct([]);
for m=1:3
    for c=[11 16 32]
        for idx=1:3
            a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,c+idx-2)));
            [p,seed]=case85b(c+idx-2);
            assert(a.mode==m && a.seed==seed && a.p.omega==p.omega);
            paths(:,:,idx)=measure(a,fit(m).coeff,starts); %#ok<AGROW>
        end
        for j=1:numel(starts)
            v=squeeze(paths(j,:,:))';
            w=decompose(v([1 3],:));
            w.zero_urad_s=v(2,4);
            w.evenMinusZero_urad_s=(v(1,4)+v(3,4))/2-v(2,4);
            w.mode=m;w.center=c;w.start_s=starts(j);
            windows=[windows;w]; %#ok<AGROW>
            if starts(j)==1
                row=previous(previous.mode==m & previous.center==c,:);
                assert(height(row)==1 && abs(abs(w.net_pct)-row.diffError_pct)<1e-6);
                assert(abs(w.zero_urad_s-row.zero)<1e-6);
            end
        end
    end
end
W=struct2table(windows);
W=movevars(W,{'mode','center','start_s'},'Before',1);
writetable(W,fullfile(dest,'mechanism85c.csv'));
% 量化对照只评分最差双向对，原始条件从同一批缓存读取，不混入其他角度。
for k=0:8
    clips=0;
    for j=1:2
        i=29+2*j;
        if k==0
            a=load(fullfile(cache,sprintf('m3_%02d.mat',i)));
        else
            a=load(fullfile(qcache,sprintf('Q%d_m3_%02d.mat',k,i)));
            assert(a.k==k && a.i==i);
        end
        assert(a.p.omega==1e-5*(i-32) && a.seed==89700+101*(k==4));
        V(j,:)=measure(a,fit(3).coeff,1); %#ok<AGROW>
        clips=clips+sum(a.r.clips);
    end
    w=decompose(V);
    w.variant=k;w.seed=a.seed;
    w.adcBits=16+4*ismember(k,[1 3 6]);w.dacBits=12+4*ismember(k,[2 3 6]);
    w.adcRms_uV=1e6*a.p.adcRms;w.thermalRMS=a.p.thermalRMS;w.clips=clips;
    quant=[quant;w]; %#ok<AGROW>
end
Q=struct2table(quant);
Q=movevars(Q,{'variant','seed','adcBits','dacBits','adcRms_uV','thermalRMS','clips'},'Before',1);
writetable(Q,fullfile(dest,'quantization85c.csv'));
disp(W(W.start_s==1,{'mode','center','mech_pct','raw_pct','physical_pct','net_pct','evenMinusZero_urad_s'}));
disp(Q(:,{'variant','mech_pct','raw_pct','net_pct','clips'}));
end

function V=measure(a,k,starts)
r=a.r;p=a.p;
assert(abs(r.t(end)-2)<eps && numel(r.t)==3401);
% 仅评分。表头两个速度已归一化，按 #85 的统一口径计算四倍驻波角。
truth=-unwrap(atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2))/(4*p.B);
raw=-unwrap(r.az)/(4*p.B);
[corrected,~,F]=bias85b(r.az,r.s3,r.phi2,r.gain,k);
[physical,base]=bias85b(r.az,r.s3,r.phi2,r.gain);
h=min(1,max(-1,r.s3));
den=2*p.B*max(.2,sqrt(max(0,1-h.^2)));
split=pi*p.splitHz*h.*cos(r.az-2*p.modalAxis)./den;
damping=-p.dampingHalfDiff*sin(r.az-2*p.dampingAxis)./den;
assert(max(abs(base-split-damping))<1e-12);
% 分组把全部交叉项只计一次。每项均是施加“减去该偏置”后的有符号贡献。
res=F.*k(:)';
parts=[split damping res(:,1) sum(res(:,[2 3]),2) sum(res(:,[4 7 8]),2) ...
       sum(res(:,[6 9 10 11]),2) sum(res(:,[5 12]),2)];
angles=[truth raw physical corrected -cumsum(parts,1)/1700];
V=zeros(numel(starts),size(angles,2));
for j=1:numel(starts)
    ok=r.t>starts(j);
    t=r.t(ok);d=t-mean(t);x=angles(ok,:);
    V(j,:)=1e6*(d'*(x-mean(x,1)))/(d'*d);
end
end

function w=decompose(v)
% 对称 ±10 µrad/s。各阶段的有符号相对误差用 %，增量用百分点 pp。
s=100*(v(2,:)-v(1,:))/20;
w=struct('mech_pct',s(1)-100,'readout_pp',s(2)-s(1),'raw_pct',s(2)-100,...
    'split_pp',s(5),'damping_pp',s(6),'physical_pct',s(3)-100,...
    's3_pp',s(7),'phase_pp',s(8),'gain_pp',s(9),'azimuth_pp',s(10),...
    'phaseStep_pp',s(11),'residual_pp',s(4)-s(3),'net_pct',s(4)-100);
assert(abs(s(3)-s(2)-sum(s(5:6)))<1e-6 && abs(s(4)-s(3)-sum(s(7:end)))<1e-6);
end
