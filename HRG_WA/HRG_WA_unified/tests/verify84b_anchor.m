function report=verify84b_anchor(project,outfile)
% 第84号第二阶段纯合成验收。先写入三条好报文，再注入一段参考偏移，观察恢复首包。
% 校核接收、允许、融合与锚点四个状态，不把来源码 -1 当作恢复包一定被隔离。
% 第二项仅验证 0..60 mHz 的无迹张量坐标与标定域门控，不推断域外的导航精度。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2,outfile=fullfile(here,'anchor84b.json');end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for d={'Parameter','readout','fixtures','tests'}
    f=fullfile(root,d{1});if isfolder(f),addpath(f);end
end
cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
c=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
cal.zThr=c.D(2);cal.dThr=c.Z(2,1);
p=wa84b_params();report.release=version('-release');report.inertiaMode=p.useInertia;
report.kind='Synthetic constant body, reference-only fault, no MAT cache';
report.anchor_mHz=[49.25 50 50.75];report.delta_mHz=[-2.25 -1.5 -1 1 1.5 2.25];
report.beta_deg=[10.6 55.6 19.125];report.delay_frames=[0 20];
report.common_present=[false true];report.length_packets=[2 3 5];
for b=1:numel(report.length_packets)
    width=report.length_packets(b);
    agg=struct('length',width,'cases',0,'badPackets',0,'badPermitted',0,...
        'badFused',0,'secondBlocked',0,'firstCleanBlocked',0,'anchorChanges',0,...
        'weakAbstentions',0,'anomalyAtEntry',0,'recovered',0);
    for beta=report.beta_deg
        for f0=report.anchor_mHz
            for lag=report.delay_frames
                for measured=report.common_present
                    [s,packet]=staticTrack(p,cal,beta,f0,lag,width+7);
                    if measured,s=add84_common(s,struct('origin',p.origin));end
                    bad=packet(4:3+width);back=packet(4+width);
                    held=bad(1):back-1;
                    for offset=report.delta_mHz
                        s.fRef(held)=f0+offset;
                        o=run84b_case(s,p,'matlab');
                        assert(all(o.accepted(packet))&&all(o.allowed(packet(1:3))));
                        assert(o.edge(bad(1))&&o.edge(back)&&nnz(o.edge)==2);
                        assert(o.deltaRef(bad(1))==offset&&o.deltaRef(back)==-offset);
                        assert(~any(o.deltaRef(bad(2:end)))&&all(o.independent(packet(2:end))==measured));
                        weak=beta~=19.125;
                        assert(o.weak(bad(1))==weak);
                        expected=-double(~weak||measured);
                        assert(o.code(bad(1))==expected && o.code(back)==expected);
                        agg.cases=agg.cases+1;agg.badPackets=agg.badPackets+width;
                        agg.badPermitted=agg.badPermitted+nnz(o.allowed(bad));
                        agg.badFused=agg.badFused+nnz(o.refUse(bad));
                        agg.secondBlocked=agg.secondBlocked+~o.allowed(bad(2));
                        agg.firstCleanBlocked=agg.firstCleanBlocked+~o.allowed(back);
                        agg.recovered=agg.recovered+(o.restored(back)&&o.allowed(back)&&o.refUse(back));
                        agg.anchorChanges=agg.anchorChanges+nnz(o.cleanAnchor(held)~=f0);
                        agg.weakAbstentions=agg.weakAbstentions+(expected==0);
                        agg.anomalyAtEntry=agg.anomalyAtEntry+(expected==-1);
                        assert(~any(o.allowed(held)|o.refUse(held)) && all(o.allowed(back:end)));
                        assert(o.cleanAnchor(back)==f0 && nnz(o.restored)==1);
                        if width==2 && beta==10.6 && f0==50 && lag==0 && measured && offset==1.5
                            % 固定复现第32份评审的 50 → 51.5 → 51.5 → 50 序列。
                            idx=packet(3:6);
                            report.example=struct('value',s.fRef(idx),'deltaRaw',o.deltaRef(idx),...
                                'code',o.code(idx),'clean',o.cleanAnchor(idx),'allow',o.allowed(idx),...
                                'refUse',o.refUse(idx),'restored',o.restored(idx));
                        end
                    end
                end
            end
        end
    end
    assert(agg.badPermitted==0 && agg.badFused==0 && agg.anchorChanges==0);
    assert(agg.secondBlocked==agg.cases && agg.recovered==agg.cases && agg.firstCleanBlocked==0);
    report.persistent(b)=agg;
end
% 对缓慢回落补测。第二包只回到距锚点 0.5 mHz，低于触发阈值且仍高于恢复底限。
% 第三包已回到锚点，即使没有新边沿也允许恢复。
report.slowReturnChecks=0;
for beta=report.beta_deg
    for measured=report.common_present
        for polarity=[-1 1]
            [s,packet]=staticTrack(p,cal,beta,50,20,9);
            if measured,s=add84_common(s,struct('origin',p.origin));end
            s.fRef(packet(4):packet(5)-1)=50+polarity;
            s.fRef(packet(5):packet(6)-1)=50+.5*polarity;
            o=run84b_case(s,p,'matlab');
            assert(o.edge(packet(4))&&~any(o.edge(packet(5:6))));
            assert(~any(o.allowed(packet(4):packet(6)-1))&&all(o.cleanAnchor==50));
            assert(o.restored(packet(6))&&o.allowed(packet(6))&&o.refUse(packet(6)));
            report.slowReturnChecks=report.slowReturnChecks+1;
        end
    end
end
% 复核单源乘除 1 ULP 舍入。仅报告未修正的比较结果，实际门控由下方端到端断言验证。
h=((0:p.N-1)'+p.N*.5)/p.N; precision=1./(p.sigmaRef^2+(p.dynamicSigma*h).^2);
report.rawBoundaryMisses=[nnz(precision.*44./precision<44) nnz(precision.*56./precision>56)];
% 整数网格与边界两侧独立起机。外侧 1 ULP 仍须禁用，不能用计算容差放宽输入域。
fGrid=sort([0:60 43.999 44.001 55.999 56.001 44-eps(44) 56+eps(56)]);
axesDeg=[0 10.6 22.5 45 55.6 67.5];
peak=0;peakNorm=0;inside=0;outside=0;
for axisDeg=axesDeg
    p.axis4=4*axisDeg*pi/180;
    for split=fGrid
        [s,packet]=staticTrack(p,cal,10.6,split,0,5);
        o=run84b_case(s,p,'matlab');
        tail=packet(1):numel(s.az);
        assert(all(o.accepted(packet)) && all(o.cleanAnchor(tail)==split) && all(o.allowed(tail)));
        assert(~any(o.edge));
        peak=max([peak;abs(o.kc(tail)-split*cosd(4*axisDeg));abs(o.ks(tail)-split*sind(4*axisDeg))]);
        peakNorm=max(peakNorm,max(abs(hypot(o.kc(tail),o.ks(tail))-split)));
        domain=(split>=44 && split<=56);
        assert(all(o.calibrated(tail)==domain));
        if domain
            inside=inside+1; assert(all(o.angleValid(tail(816:end)))&&all(o.refUse(tail)),...
                '域内未发布，频差 %.5f mHz，轴向 %.3f°',split,axisDeg);
        else
            outside=outside+1;
            assert(~any(o.refUse(tail)|o.angleValid(tail)|o.dirValid(tail)));
        end
    end
end
assert(max(peak,peakNorm)<1e-10);
report.range=struct('axis_deg',axesDeg,'split_mHz',fGrid,'cases',inside+outside,...
    'inDomain',inside,'gated',outside,'maxComponentError_mHz',peak,'maxNormError_mHz',peakNorm);
% 缺包后大跳和回落残差 0.6 mHz 的交叉压力测试。恢复首包应立即可用。
p=wa84b_params();report.resumeChecks=0;
for polarity=[-1 1]
    for skip=[false true]
        for tail=[.6 1.5]
            [s,k]=staticTrack(p,cal,10.6,50,20,10);
            if skip,s.refStrobe(k(3))=0;end
            s.fRef(k(4):k(5)-1)=50+1.5*polarity;
            s.fRef(k(5):k(6)-1)=50+tail*polarity;
            s=add84_common(s);
            o=run84b_case(s,p);
            assert(o.pair(k(4))==~skip && ~any(o.allowed(k(4):k(6)-1)));
            assert(all(o.cleanAnchor==50) && o.restored(k(6)) && o.refUse(k(6)));
            report.resumeChecks=report.resumeChecks+1;
        end
    end
end
report.passed=true;
if ~isempty(outfile)
    f=fopen(outfile,'w','n','UTF-8');assert(f>=0);
    done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
fprintf('Anchor trials %d, bad packets %d, range checks %d, max error %.4g mHz\n',...
    sum([report.persistent.cases]),sum([report.persistent.badPackets]),inside+outside,max(peak,peakNorm));
end

function [s,index]=staticTrack(p,cal,beta,f0,lag,count)
% 物理共模固定 200 mHz，参考以外通道均不叠加故障。区间右端点与到达帧分离。
t1=p.origin+p.N*(1:count)';index=t1+lag+1;n=index(end)+100;
x=zeros(n,1);t=(0:n-1)';a=4*beta*pi/180;
s.cal=cal;s.az=x+a;s.rawAng=x;s.fRef=x+f0;s.refValidIn=x+1;s.sourceStatus=x+1;
s.refStrobe=x;s.refSeq=x;s.refT0=x;s.refT1=x;
s.refStrobe(index)=1;s.refSeq(index)=1:count;s.refT0(index)=t1-p.N;s.refT1(index)=t1;
w=f0*cos(a-p.axis4)-2*200;phase=t*(2*pi*w/(1000*p.fs));
s.phi2=atan2(sin(phase),cos(phase));
terms=[1 cos(a) sin(a) cos(2*a) sin(2*a)];
baseline=terms*cal.s3(:,2);slope=terms*(cal.s3(:,3)-cal.s3(:,1))/12;
s.s3=x+baseline+slope*(max(44,min(56,f0))-50);
end
