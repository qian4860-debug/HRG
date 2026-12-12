function out=smoke81_score(project,folder)
% 对 12 条机电开发轨迹做五种到达延迟重放。真值与评分只在估计器外使用。
% 计分从 2 秒起。正负运动按全窗分母计算，拒发或待定不记作成功。
if nargin<1 || isempty(project), project=fileparts(fileparts(fileparts(mfilename('fullpath')))); end
if nargin<2 || isempty(folder), folder=fileparts(mfilename('fullpath')); end
m=jsondecode(fileread(fullfile(folder,'smoke81_pulse.json')));
out=struct('scope','development / 12 physical tracks / readout only / no holdout',...
    'matlab',version('-release'),'bin_sha256',m.bin_sha256,'delays',[0 1 2 17 20]);
for j=1:numel(out.delays)
    group=cell(12,1);
    for row=1:12
        s=smoke81_case(project,folder,row,out.delays(j));
        [~,ok,~,~,corr,~,iso,~,~,~,~,~,~,refUse,age,accepted,~,av,dv,gap,ang,d]=...
            split81_estimate(s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,...
            s.refStrobe,s.refSeq,s.refT0,s.refT1,s.sourceStatus,s.cal);
        assert(nnz(accepted)==47 && all(age(accepted)==s.delay));
        assert(~any(refUse & (age<0 | age>444 | iso)) && all((d~=0)==dv));
        assert(~any(gap & av) && all(diff(double(gap))>=0));
        tick=(0:numel(d)-1)'; post=tick>=2*s.hz; y=sign(s.rateTrue); mv=y~=0;
        err=corr-s.angleTrue; err=(err-err(2*s.hz+1))*1e6;
        a=find(av,1); assert(~isempty(a));
        ep=(ang-s.angleTrue+s.angleTrue(a))*1e6;
        e=NaN; if av(end), e=ep(end); end
        group{row}=struct('row',row,'angle_deg',s.angle,'pol',s.pol,'delay',s.delay,...
            'first_ready',a-1,'blocked',nnz(post&~ok),'isolated',nnz(post&iso),...
            'post',nnz(post),'angle_valid',nnz(post&av),'end_valid',av(end),...
            'motion',nnz(mv),'hit',nnz(mv&(d==y)),'reverse',nnz(mv&(d==-y)),...
            'static',nnz(post&(s.pol==0)),'static_bad',nnz(post&(s.pol==0)&dv),...
            'internal_end_urad',err(end),'internal_peak_urad',max(abs(err(post))),...
            'published_end_urad',e,'published_peak_urad',max(abs(ep(av))));
    end
    a=vertcat(group{:});
    if j==1, out.tracks=a; else, out.tracks(:,j)=a; end
    z=struct('delay',out.delays(j),'motion',sum([a.motion]),'hit',sum([a.hit]),...
        'reverse',sum([a.reverse]),'static',sum([a.static]),'static_bad',sum([a.static_bad]),...
        'blocked',sum([a.blocked]),'post',sum([a.post]),'angle_valid',sum([a.angle_valid]),...
        'end_valid_tracks',sum([a.end_valid]),'max_internal_urad',max([a.internal_peak_urad]),...
        'max_published_urad',max([a.published_peak_urad]));
    assert(z.motion==74800 && z.static==68000 && z.post==204000);
    out.summary(j)=z;
    disp(jsonencode(z));
end
f=fopen(fullfile(folder,'smoke81_score.json'),'w','n','UTF-8'); assert(f>=0);
done=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(out,'PrettyPrint',true));
end
