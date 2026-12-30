function T=check96(cache,dest)
% 验证两独立原生标量模块，所有方向轨迹用显式静默间隔冲洗滑窗。
% 计数和有符号码必须逐字相等，不以浮点容差替代。
P=plan96(true);paths=[string({'old_30000','old_24000'})';P.name];
n=numel(paths);a=cell(n,1);ref=cell(n,1);lens=zeros(n,1);rows={};
for i=1:n
 x=load(fullfile(cache,paths(i)+".mat"));f=x.rate80;b=x.motion;
 [d,v,fast,weak]=publish96(f,b);
 a{i}=[f b;zeros(170,2)];ref{i}=[d v fast weak];lens(i)=numel(f);
 assert(~any(d~=0 & (~x.angleValid|~x.ready|x.blank)));
end
m='WA96_Publish';load_system(m);cl=onCleanup(@()close_system(m,0));
y=fixed95_sim(m,1700,vertcat(a{:}));ptr=0;
for i=1:n
 idx=ptr+(1:lens(i));err=y(idx,:)-ref{i};ptr=ptr+lens(i)+170;
 rows{end+1}=struct('source',paths(i),'frames',lens(i),'differences',nnz(err),'peak',max(abs(err),[],'all'));
end
clear cl
% 连续失测 >425 帧回退，双向满量程，含恢复首拍。
m='WA96_ThermalSlew';load_system(m);cl=onCleanup(@()close_system(m,0));
for k=1:3
 if k<=2
    x=load(fullfile(cache,paths(k)+".mat"));v=x.r.thermalOK;T=x.r.predC;
 else
    v=ones(9000,1);v(1701:3800)=0;v(6900:7324)=0;T=85*ones(size(v));T(3801:end)=-40;
 end
 [A,B,C]=shape96(T,v);y=fixed95_sim(m,1700,[T v]);
 err=y-[A B C];assert(max(abs(diff(B)))<=4096 && all(abs(B)<2^23));
 rows{end+1}=struct('source',"Slew"+k,'frames',numel(T),'differences',nnz(err),'peak',max(abs(err),[],'all'));
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'native96.csv'));assert(all(T.differences==0));
end
