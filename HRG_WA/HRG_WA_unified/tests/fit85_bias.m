function f=fit85_bias(project,cache,dest,reuse)
% 仅用独立的静止载波运行标定本次起振方向附近的剩余漂移，不读取运动扫参的零点。
% 估计时间一次、二次及双相角纹波。系数限定同一安装、同一启动激励及0.5..2秒。
% 该局部拟合用于反证原标定不能直接迁移，不能作为全角域的通用标定。
if nargin<4,reuse=false;end
if ~isfolder(cache),mkdir(cache);end
root=fileparts(fileparts(mfilename('fullpath')));
names={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux'};
p=carrier85_params();p.frames=3400;p.omega=0;
for m=1:3
    if reuse
        q=load(fullfile(cache,sprintf('cal85_mode%d.mat',m)));r=q.r;assert(q.p.omega==0);
    else
    name=names{m};assert(~bdIsLoaded(name));load_system(fullfile(root,'final',[name '.slx']));
    done=onCleanup(@()close_system(name,0));
    in=input85(name,p,m);in=in.setModelParameter('SimulationMode','accelerator');
    for key={'ThermalX','ThermalY','NoiseX','NoiseY'}
        k=find(strcmp(key,{'ThermalX','ThermalY','NoiseX','NoiseY'}));
        in=in.setBlockParameter([name '/Condition/Source' key{1}],'Seed',num2str(86500+k));
    end
    r=frames85(sim(in),p.frames);
    save(fullfile(cache,sprintf('cal85_mode%d.mat',m)),'r','p');
    clear done
    end
    % 在已知标称50 mHz的独立静止试验上校准S3增益，避免不同采集链沿用旧的绝对响应。
    s=nav85_inputs(r,project);z=s.az;
    nominal=[ones(size(z)) cos(z) sin(z) cos(2*z) sin(2*z)]*s.cal.s3(:,2);
    ok=r.t>=1;ratio=median(nominal(find(ok)+1)./(-r.s3(ok)));
    s.s3=s.s3*ratio;o=run84c_case(s);
    t=[0;r.t];idx=t>=.5;X=[t t.^2 cos(s.phi2) sin(s.phi2) ones(size(t))];
    a=X(idx,:)\o.corrAng(idx);
    f(m)=struct('mode',m,'fit',[a(1:4)' ratio],'condition',cond(X(idx,:)),...
        'rms_urad',1e6*sqrt(mean((X(idx,:)*a-o.corrAng(idx)).^2)),...
        'motion_rad_s',p.omega,'first_s',.5,'last_s',2,'seeds',86501:86504); %#ok<AGROW>
end
fid=fopen(dest,'w','n','UTF-8');assert(fid>=0);fprintf(fid,'%s\n',jsonencode(f,'PrettyPrint',true));fclose(fid);
end
