function report=compare84b_direction(project,cache,dest)
% 第84号旧数据的离线策略筛查。只允许已满窗的方向候选进入三条对照，各标签限统计。
% 用过两个分组挑选策略，原留出组仅是对照，不再作为新方法的独立验证。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1,project=fileparts(root);end
if nargin<2,cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,dest=fullfile(here,'direction84b_compare.json');end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
addpath(fullfile(u,'Parameter'),fullfile(u,'readout'),fullfile(u,'tests'),fullfile(u,'fixtures'),fullfile(root,'readout'));
p=wa84_params();p.dirPolicy=0;
report.scope='Screening on previously used #83 data. Neither split is new validation.';
report.netWindow=425;report.netThreshold=272;report.meanWindow=204;report.meanFloor_mrad_s=.002;report.consecutive=2;
for group=1:2
    if group==1,ids=[1:12 25:36];field='development';else,ids=[13:24 37:48];field='oldHoldout';end
    totals=zeros(3,6);
    for row=ids
        for lag=[0 20]
            for k={'clean','pulse','step','phase'}
                s=add84_common(case83_pair(project,cache,row,k{1},lag));
                o=run84_case(s,p,'matlab');
                % dirPolicy=0 返回满窗且已标定的候选。再次门控 ready 不改变候选。
                [~,d,blank]=direction84b(o.directionPublished,o.ready,o.calibrated,...
                    o.edge,o.code,o.rate80,o.rate480);
                q=o.directionPublished.*~blank;
                hist=[zeros(425,1);q(1:end-425)];
                methods={q.*(q==hist),q.*(q.*movsum(q,[424 0])>=272),d};
                t=(0:numel(q)-1)';post=t>=3400;v=sign(s.rateTrue);
                moving=v~=0 & post;idle=v==0 & post & s.pol~=0;still=post & s.pol==0;
                for j=1:3
                    x=methods{j};
                    totals(j,:)=totals(j,:)+[nnz(x.*v>0 & post),nnz(moving),nnz(x.*v<0 & post),...
                        nnz(still & x~=0),nnz(idle & x~=0),nnz(idle)];
                end
            end
        end
    end
    names={'original','net','netMeanAndConfirm'};
    for j=1:3
        a=totals(j,:);
        report.(field).(names{j})=struct('correct',a(1),'moving',a(2),'correctFraction',a(1)/a(2),...
            'reversed',a(3),'staticBad',a(4),'afterStop',a(5),'idleFrames',a(6));
    end
    disp(totals)
end
if ~isempty(dest)
    f=fopen(dest,'w');assert(f>=0);done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
