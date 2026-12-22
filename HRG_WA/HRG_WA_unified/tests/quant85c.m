function quant85c(cache,indices,ids)
% #85C 最差对的量化消融，单独缓存，不保存或修改 #85B 原图。
% 每次只改两轴量化步长及码值换算。饱和电压、静态 INL 电压、模拟 RC、
% 原有 Q24 路径、误差反馈、跨段毛刺门限及电压、随机扰动和解调参数均保留。
% 另取一组固定但不同的共同随机数，检查低速双向斜率的种子敏感性。
if nargin<2,indices=1:8;end
if nargin<3,ids=[31 33];end
if ~isfolder(cache),mkdir(cache);end
root=fileparts(fileparts(which('case85b')));
m='WA85B_TDM_Mux';
assert(~bdIsLoaded(m),'请先关闭 WA85B_TDM_Mux，以免影响在编辑的模型。');
load_system(fullfile(root,'final',[m '.slx']));
done=onCleanup(@()close_system(m,0));
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A gain lag valid');
for k=indices
    for i=ids
        start=tic;
        [p,seed]=case85c(i);
        if k==4,seed=seed+101;end
        if ismember(k,[5 6 7]),p.adcRms=0;end
        if ismember(k,[5 6 8]),p.thermalRMS=0;end
        in=input85(m,p,3);
        in=in.setModelParameter('SimulationMode','accelerator');
        for j=1:4
            in=in.setBlockParameter([m '/Condition/Source' src{j}],'Seed',num2str(seed+j));
        end
        for id='XY'
            if ismember(k,[1 3 6])
                a=[m '/Acquisition/ADC' id '/'];
                in=in.setBlockParameter([a 'ToLSB'],'Gain','2^19');
                in=in.setBlockParameter([a 'ToVolts'],'Gain','2^-19');
                in=in.setBlockParameter([a 'Codes'],'LowerLimit','-2^19');
                in=in.setBlockParameter([a 'Codes'],'UpperLimit','16*(2^15-1)');
            end
            if ismember(k,[2 3 6])
                d=[m '/Drive/DAC' lower(id) '/'];
                in=in.setBlockParameter([d 'Scale'],'Gain','2^-8');
                in=in.setBlockParameter([d 'Code'],'LowerLimit','-2^15');
                in=in.setBlockParameter([d 'Code'],'UpperLimit','16*(2^11-1)');
                in=in.setBlockParameter([d 'Ideal'],'Gain','2^8');
                in=in.setBlockParameter([d 'Fullscale'],'Gain','2^-15');
                in=in.setBlockParameter([d 'Segments'],'Gain','2^-10');
            end
        end
        y=sim(in);v=y.yout;
        assert(v.numElements==numel(keys));
        r=struct;
        for j=1:numel(keys)
            q=v.getElement(j);data=double(q.Values.Data(:));
            assert(numel(data)==p.frames+1 && all(isfinite(data)));
            r.(keys{j})=data;
        end
        r.t=(0:p.frames)'/1700;
        save(fullfile(cache,sprintf('Q%d_m3_%02d.mat',k,i)),'p','r','seed','k','i');
        fprintf('Quant85C %d %d %.2fs\n',k,i,toc(start));
    end
end
end
