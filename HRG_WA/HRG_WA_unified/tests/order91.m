function T=order91(dest,root,cache)
% 第91号独立消融。固定 #90 的初始 B 未校、A 和双 TX 已校场景，只改帧序选择位。
% 第二对打开物理电极反转，验证观测链能检出真正的序列变化。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<3,cache=tempname;end
if ~isfolder(cache),mkdir(cache);end
if ~isfolder(dest),mkdir(dest);end
orig=Simulink.fileGenControl('getConfig');
restore=onCleanup(@()Simulink.fileGenControl('setConfig','config',orig));
Simulink.fileGenControl('set','CacheFolder',cache,'CodeGenFolder',cache,'createDir',true);
m='WA90_87Opt_Swap';assert(~bdIsLoaded(m));
load_system(fullfile(root,'final',[m '.slx']));closeM=onCleanup(@()close_system(m,0));
fit=jsondecode(fileread(fullfile(root,'tests','fit90.json')));
z=calibrate90_two_temp("elec",fullfile(root,'tests','cal89.csv'));
p=params87(7,2);p.tempC=25;p.betaDeg=22.5;p.omega=1e-5;p.E0=1;p.seedOffset=9703;
p.cross=1;p.binary=0;p.equal=0;p.predict=0;p.onlineSwap=1;
p.driftG=0;p.driftFc=0;p.driftT0=.5;p.phiTrim=fit(2).phiTrim;p.dynEq=0;
p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;
p.alphaA=z.alphaA;p.betaA=z.betaA;p.repole=z.repole;p.txA=z.txA;p.txB=z.txB;
p.alphaB=1;p.betaB=-z.repole;
ports=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 rHatRe rHatIm');
k=0:3;hi=floor(k/2);lo=mod(k,2);c0=abs(hi-lo);c1=double(k>=1 & k<=2);
assert(isequal(c0,c1));rows={};
for role=0:1
    p.role=role;p.frames=4250;
    if role
        % 对称端互换时 I/Q 可能完全不变，使用 #87 的物理电极非对称样件作阳性见证。
        q=params87(1,2);p.ex=q.ex;p.ey=q.ey;p.frames=48;
    end
    A=zeros(p.frames+1,30,2);
    for b=0:1
        p.order0312=b;
        y=sim(input90(m,p,2));v=y.yout;assert(v.numElements==numel(ports));
        for j=1:30
            A(:,j,b+1)=double(v.getElement(j).Values.Data(:));
        end
    end
    assert(all(isfinite(A(:))));
    delta=abs(A(:,:,1)-A(:,:,2));
    for j=1:30
        rows{end+1}=struct('role',role,'seedOffset',p.seedOffset,'omega_urad_s',10,...
            'samples',p.frames+1,'chainMask',string(sprintf('C%d%d%d%d',c0)),...
            'role0132',string(sprintf('R%d%d%d%d',role*hi)),...
            'role0312',string(sprintf('R%d%d%d%d',role*lo)),...
            'port',string(ports{j}),'neq',nnz(delta(:,j)),'maxAbs',max(delta(:,j))); %#ok<AGROW>
    end
    fprintf('role=%d n=%d neq=%d max=%g\n',role,size(A,1),nnz(delta),max(delta(:)));
    if role==0
        assert(~any(delta(:)),'角色锁定时两种电子链序列应完全一致');
    else
        assert(any(any(delta(:,1:4)>0)),'阳性对照应检出角色换向的变化');
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'order91.csv'));
end
