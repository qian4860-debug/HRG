function in=wa_carrier_input(p,acc,fx,fy)
% 生成一次载波计算的模型工作区标量覆盖，不向基础工作区写数组。
% acc、fx、fy 为常值独立激励，分别表示角加速度和单位质量 X/Y 受力。
if nargin<2, acc=0; end
if nargin<3, fx=0; end
if nargin<4, fy=0; end
m='hrg_wa_carrier';
if ~bdIsLoaded(m), load_system(fullfile(fileparts(mfilename('fullpath')),[m '.slx'])); end
in=Simulink.SimulationInput(m);
v=wa_carrier_values(p,acc,fx,fy);
names=fieldnames(v);
for k=1:numel(names)
    name=names{k};
    in=in.setVariable(name,v.(name),'Workspace',m);
end
in=in.setModelParameter('StopTime',num2str(p.duration,17),'FixedStep',num2str(p.fullStep,17));
end
