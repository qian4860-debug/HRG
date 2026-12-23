function R=verify89_probe()
% 双支路复投影、驱动和量化标志逐快拍检查，单独覆盖削顶。
dest=fileparts(mfilename('fullpath'));a=afeConvPara();cfg=probe89_config("skew",25);
m='WA89_Probe';load_system(fullfile(fileparts(dest),'final',[m '.slx']));
guard=onCleanup(@()close_system(m,0));
n=(0:3*a.frame-1)';gate=double(mod(n,a.frame)<a.driveEnd);cmd=.38*cos(2*pi*n/800+.27);
rows={};old=rng;done=onCleanup(@()rng(old));rng(89333);
for hz=[3400 6800 18700 23800 49300 5100]
    ph=2*pi*hz/a.fs*n+.31;current=(.66+.7*(hz==5100))*cos(ph)/a.Rcv;
    noise=11e-6*randn(numel(n),4);
    y=scalar86_replay(m,{current,ph,noise(:,1),noise(:,2),cmd,noise(:,3),noise(:,4)},a.fs);
    ref=zeros(numel(n),16);assert(isequal(size(y),size(ref)));
    for j=1:2
        [cv,v,c]=probe89_path(current,noise(:,j),cfg.f(j),cfg.g(j),cfg.delay(j),0);
        h=reshape(cumsum(reshape(v.*exp(-1i*ph),a.frame,[]),1),[],1)*2/a.frame;
        ref(:,5*(j-1)+(1:5))=[cv v double(c) real(h) imag(h)];
        tx=cfg.tx(j)*dac85d_gated(cmd,gate,[],a);u=round((tx+noise(:,2+j))*32768);
        val=min(32767,max(-32768,u));ref(:,10+3*(j-1)+(1:3))=[tx val/32768 double(val~=u)];
    end
    for k=1:16
        v=abs(ref(:,k)-y(:,k));
        rows{end+1}=struct('Hz',hz,'port',k,'n',numel(n),'maxAbs',max(v),...
            'discrete',double(ismember(k,[2 3 7 8 12 13 15 16])),'nonzero',nnz(y(:,k))); %#ok<AGROW>
    end
end
R=struct2table([rows{:}]);writetable(R,fullfile(dest,'probe89_ports.csv'));
assert(max(R.maxAbs)<1e-10 && max(R.maxAbs(R.discrete==1))==0);
assert(all(R.nonzero(R.Hz==5100 & ismember(R.port,[3 8]))>0));
end
