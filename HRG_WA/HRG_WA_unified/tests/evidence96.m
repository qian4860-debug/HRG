function evidence96(cache,dest)
% 游程编码覆盖全部轨迹，保留 t=0，左右端均含。独立重建方向发布与有效位时序。
P=plan96(true);names=["old_30000";"old_24000";P.name];rle={};hot={};pole={};ols={};
for k=1:numel(names)
 name=names(k);x=load(fullfile(cache,name+".mat"));t=x.r.t;mp=x.mp;
 d=publish96(x.rate80,x.motion);
 M=double([x.angleValid x.epoch x.motion d x.r.thermalOK mp.pilotValid mp.delayAlarm]);
 edges=[1;find(any(diff(M),2))+1;size(M,1)+1];I=edges(1:end-1);
 run=array2table([I-1 edges(2:end)-2 M(I,:)],'VariableNames',...
  {'first','last','valid','epoch','original','candidate','thermal','pilot','alarm'});
 run.source=repmat(name,numel(I),1);rle{end+1}=run;
 if k<=2 || P.stage(k-2)=="A"
    z=gates96(x);
    i=1+[(338:350) (480:519)];
    w=z(i,{'t','q','fc','ap','thermal','pilot','angle','run','badBand','badQ'});
    w.frame=i'-1;w.source=repmat(name,height(w),1);hot{end+1}=w;
 end
 if k<=2,continue,end
 tag=P.stage(k-2);
 if ismember(tag,["B" "C" "H" "X"])
    if tag=="H" || tag=="X",i=t>5 & t<=6;else,i=t>1.2 & t<=2.2;end
    % OLS 的独立均匀采样充分统计量，减去首角以避免大角相消。
    a=x.angle_corr(i);j=(0:numel(a)-1)';v=a-a(1);
    ols{end+1}=struct('source',name,'n',numel(a),'sumDelta',sum(v),'sumIndexDelta',sum(j.*v));
 end
 if tag=="C"
    i=1+(2886:2909);p=x.p;
    W=table(repmat(name,numel(i),1),i'-1,mp.fitA(i),mp.fitB(i),p.pa+zeros(numel(i),1),...
     p.pb+zeros(numel(i),1),mp.pilotValid(i),'VariableNames',{'source','frame','fitA','fitB','pa','pb','pilot'});
    pole{end+1}=W;
 end
end
writetable(vertcat(rle{:}),fullfile(dest,'runs96.csv'));
writetable(vertcat(hot{:}),fullfile(dest,'hotFrames96.csv'));
writetable(vertcat(pole{:}),fullfile(dest,'poleFrames96.csv'));
writetable(struct2table([ols{:}]),fullfile(dest,'ols96.csv'));
end
