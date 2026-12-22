function p=params87(code,mode)
% 同一五电极表头。增益与压电系数为相对值，Ron 为欧姆，qinj 单位 C。
% 0 镜像，1 失配，2 只交换电子链，3 只反转角色，4 全切换未均衡，5 三角窗，6 条件互易。
% 7 单独电子失配，8 相同失配并交换均衡，9 软件阴性，10 非对称寄生，11 顺序消融。
assert(ismember(mode,1:3) && ismember(code,0:11));
p=carrier85_params();p.omega=0;p.betaDeg=22.5;p.E0=1;p.tempRate=0;p.frames=340;
p.prl=.25+.25*(mode==1);
p.gA=1;p.gB=1;p.dA=1;p.dB=1;p.pa=20000;p.pb=20000;p.tc=0;
p.ex=[1 1];p.ey=[1 1];p.cx=[1 1];p.cy=[1 1];p.ron=[10 10];p.qinj=0;
p.cross=double(ismember(code,[2 4 5 6 8 10 11]));
p.role=double(mode~=3 && ismember(code,[3 4 5 6 10 11]));
p.equal=double(ismember(code,[5 6 8 10 11]));p.binary=double(code==11);p.label=double(code==9);
p.refX=1;p.refY=1;p.taper=1;p.stopSwap=1e9;
if code~=0
    p.gA=1.04;p.gB=.96;p.dA=1.04;p.dB=.96;p.tc=.0005;
    p.pa=18500;p.pb=21500;
    if ~ismember(code,[7 8])
        p.ex=[1.03 .99];p.ey=[.97 1.01];
    end
end
if code==10
    p.cx=[1.02 .99];p.cy=[.98 1.01];p.qinj=1e-12;p.ron=[11 9];
end
% 仅第6组显式要求外部先验。由隔离标定台的轴向驱检幅比和角色比估计，绝不接收运动真值。
if code==6
    [p.refX,p.refY]=reciprocal87(mode);
end
end
