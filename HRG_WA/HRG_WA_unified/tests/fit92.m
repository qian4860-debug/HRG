function f=fit92(cache,n,unit,dest)
% 拟合只读编号 1 至 48。校准量是零速度和已知双向速率，不使用真实方位/温度评分。
if nargin<4,dest=fileparts(mfilename('fullpath'));end
old=fileparts(which('case91'));
z=jsondecode(fileread(fullfile(old,'fit90.json')));z=apply91(z,n);
ref=jsondecode(fileread(fullfile(old,'fit85.json')));
f=struct('n',n,'center',unit,'base',z(2),'split',0,'gain',1,'weights',zeros(25,3));
B=zeros(48,25);y=zeros(48,1);M=zeros(8,5);v=zeros(8,1);meta=zeros(48,4);
for id=1:48
    x=trace92(cache,n,unit,id);assert(x.b.training==1);
    r=x.r;I=r.t>1.2 & r.t<=2.2;w=r.t(I)-mean(r.t(I));w=w/(w'*w);
    f.split=x.p.splitCal;
    [~,~,a,H]=bias92(r,x.b.phase,f,0);C=cumsum(H)/1700;
    B(id,:)=w'*C(I,:);y(id)=1e6*(w'*a(I));
    meta(id,:)=[id x.b.seed x.b.omega x.b.phase];
    if id<=40 && mod(id,5)==1
        j=(id+4)/5;M(j,:)=mean(H(I,1:5));v(j)=mean(-ref(2).fit(5)*r.s3(I));
    end
end
f.s3Nom=M\v;f.s3Residual=max(abs(v-M*f.s3Nom));
% 静态项分离拟合。温漂用同角静止差，不以热态覆盖静态标定。
i=1:5:40;ii=sort([i+1 i+2]);jj=sort([i+3 i+4]);
D=B(1:40,:);s=y(1:40);f.rank=rank(D);f.cond=cond(D);
assert(f.rank==25 && isfinite(f.cond));
f.weights(1:5,1)=D(i,1:5)\s(i);
f.weights(:,2)=f.weights(:,1);
f.weights(6:15,2)=D(ii,6:15)\(s(ii)-D(ii,:)*f.weights(:,1));
f.weights(:,3)=f.weights(:,2);
f.weights(16:25,3)=D(jj,16:25)\(s(jj)-D(jj,:)*f.weights(:,2));
res=y-B*f.weights;
g=(res(42:2:48,3)-res(41:2:47,3))/80;
f.gain=mean(g);f.byAngle=g;assert(abs(f.gain-1)<.1);
f.trainMax=max(abs(res(1:40,3)))/f.gain;
F=array2table([meta y res res(:,3)/f.gain],'VariableNames',...
    {'id','seed','motion','phase_mrad','base','static','thermal','joint','scaled'});
stamp=sprintf('%d_%d',n,unit);
writetable(F,fullfile(dest,['train92_' stamp '.csv']));
fid=fopen(fullfile(dest,['fit92_' stamp '.json']),'w','n','UTF-8');assert(fid>=0);
close=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(f,'PrettyPrint',true));
fprintf('Fit %s rank%d cond%.2f gain%.7f max%.5f s3%.3g\n',stamp,f.rank,f.cond,f.gain,f.trainMax,f.s3Residual);
end
