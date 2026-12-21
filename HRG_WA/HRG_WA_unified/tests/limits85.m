function report=limits85(dest,calfile)
% 第85号附加边界。沿用同一ADC和加速度噪声，考察有残余位移的不同起振角、极温、关闭PRL及双频修调。
% 仅取机械幅值判定，量测标定外的失败项原样保留。角度均为物理驻波角。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,dest=fullfile(root,'tests');end
if nargin<2,calfile=fullfile(root,'tests','calibrate85.json');end
d=jsondecode(fileread(calfile));p0=carrier85_params();
names={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux'};k=0;
for mode=1:3
    m=names{mode};load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
    for j=1:7+(mode==1)
        p=p0;
        if j<=4
            b=[0 22.5 45 67.5];p.E0=1e-6;p.betaDeg=b(j);
        elseif j==5
            p.tempC=-40;
        elseif j==6
            p.tempC=85;
        elseif j==7
            p.prl=0;
        else
            p.trim=d.trim;
        end
        in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
        r=frames85(sim(in),p.frames);A=sqrt(r.x.^2+r.y.^2+r.vx.^2+r.vy.^2);
        bad=find(abs(A-1)>.05,1,'last');if isempty(bad),bad=0;end
        if bad+1>p.frames-85,settled=NaN;else,settled=(bad+1)/1700;end
        k=k+1;rec(k)=struct('mode',mode,'caseID',j,'E0',p.E0,'betaDeg',p.betaDeg,'T_C',p.tempC,...
            'prl',p.prl,'trim',p.trim,'settled_ms',settled*1e3,'finalAmplitude',A(end),...
            'observedAmplitude',sqrt(r.E(end)),'peak',max(A),'clips',sum(r.clips),'lead_rad',r.lead(end),...
            'az_rad',r.az(end),'S3',r.s3(end)); %#ok<AGROW>
    end
    clear done
end
report=struct2table(rec);disp(report(:,[1 2 8 9 10 12]));writetable(report,fullfile(dest,'limits85.csv'));
end
