function out=probe81(project,folder)
% 新脉冲组配对诊断。对照 3 使用仿真频差构造无相位噪声的区间均值，仅供归因。
% 此对照保留区间时延，不能作为可部署算法，也不改变原生模型或默认参数。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project), project=fileparts(fileparts(here)); end
if nargin<2 || isempty(folder), folder=here; end
m=jsondecode(fileread(fullfile(folder,'smoke81_pulse.json')));
g=m.grid_runs;
df=46.5+0.25*(repelem(g(:,2),diff([g(:,1);m.frames]))-1);
acc=[0;cumsum(df)];
order={'nominal','iq_only','offline_no_phase_noise','prefer_iq'};
out=struct('bin_sha256',m.bin_sha256,'release',version('-release'), ...
    'note','Same 12 development tracks, no refit. Third arm is offline attribution only.');
for mode=1:numel(order)
    rows=cell(1,12);
    for row=1:12
        s=smoke81_case(project,folder,row,0);
        switch mode
            case 2
                s.refStrobe(:)=0; s.sourceStatus(:)=0;
            case 3
                idx=find(s.refStrobe);
                avg=(acc(s.refT1(idx)+1)-acc(s.refT0(idx)+1))/425;
                s.fRef(idx(1):end)=repelem(avg,diff([idx;m.frames+1]));
            case 4
                % 候选使用在线 I/Q 门限，读取的仍是有噪声区间参考。
                s.cal.preferIQ=1;
        end
        y=run81(s); post=y(:,24)>=3400; moving=s.rateTrue~=0; sign_true=sign(s.rateTrue);
        err=y(:,5)-s.angleTrue;
        gap=find(y(:,20),1)-1; if isempty(gap), gap=-1; end
        rows{row}=struct('row',row,'angle_deg',s.angle,'polarity',s.pol,...
            'motion',nnz(moving),'hits',nnz(moving & y(:,22)==sign_true),...
            'opposite',nnz(moving & y(:,22)==-sign_true),'static',nnz(post & s.pol==0),...
            'false_direction',nnz(post & s.pol==0 & y(:,19)),...
            'ready',nnz(post & y(:,2)),'angle_valid',nnz(post & y(:,18)),...
            'first_gap',gap,'post_isolated',nnz(post&y(:,7)),'post_ref_use',nnz(post&y(:,14)),...
            'post_abs_end_urad',abs(err(end)-err(3401))*1e6);
    end
    z=[rows{:}]; v.tracks=z;
    for k=1:2
        if k==1, a=z([1:3 7:9]); key='near_zero'; else, a=z([4:6 10:12]); key='away'; end
        v.(key)=struct('motion',sum([a.motion]),'hits',sum([a.hits]),'opposite',sum([a.opposite]),...
            'static',sum([a.static]),'false_direction',sum([a.false_direction]),...
            'ready',sum([a.ready]),'angle_valid',sum([a.angle_valid]),...
            'isolated',sum([a.post_isolated]),'ref_use',sum([a.post_ref_use]));
        fprintf('%s %s %s\n',order{mode},key,jsonencode(v.(key)));
    end
    out.(order{mode})=v;
end
assert(out.nominal.near_zero.hits+out.nominal.away.hits==43607);
f=fopen(fullfile(folder,'probe81.json'),'w','n','UTF-8'); assert(f>0);
c=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(out,'PrettyPrint',true));
end
