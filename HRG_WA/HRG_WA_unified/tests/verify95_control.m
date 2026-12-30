function result=verify95_control(dest)
% 检查九路整数输出并按 32 位容器保存含保护位的测试字。
p=case93(200,50,1,0);m='WA95_Fixed_Control';load_system(m);cl=onCleanup(@()close_system(m,0));
k=(0:4095)';a=2*pi*k/503;b=2*pi*k/233;
mag=1+.004*sin(k*.007);mag(1:128)=linspace(0,1,128);
x=mag.*[cos(a).*cos(b) sin(a).*cos(b) cos(a).*sin(b) sin(a).*sin(b)];
x=round(x*2^22)/2^22;
[y,q]=control95_kernel([],p,x);u=fixed95_sim(m,1700,x);
assert(isequal(u,y),'Controller word mismatch');
result=struct('frames',size(x,1),'words',numel(u),'mismatch',nnz(y~=u),'peak',q.peak,'satCount',q.satCount);
f=fopen(fullfile(dest,'control95.json'),'w');fprintf(f,'%s\n',jsonencode(result));fclose(f);
% Keep all exact low bits. Guarded angles use 32-bit sign extension.
v=[x y].*2.^[22 22 22 22 24 24 24 24 22 22 24 24 24];assert(all(v==round(v),'all'));
writetable(array2table(v,'VariableNames',{'Ix','Iy','Qx','Qy','cmdIx','cmdIy','cmdQx','cmdQy','E','S3','angle4','phase2','lead'}),fullfile(dest,'control95.csv'));
f=fopen(fullfile(dest,'control95.hex'),'wt');guard=onCleanup(@()fclose(f));
fprintf(f,[repmat('%08X',1,13) '\n'],mod(v',2^32));
disp(result);
end
