function [out,c]=wl_acceptance_sim(c)
% 仅在仿真结束后按旧评分器列号读取已分离的标量记录。
% Unsaved isolated model; old accepted .slx and user edits are never overwritten.
c.name='hrg_wa_acceptance_runtime';c.observers=false;c.spectra=false;
c.maxLogPoints=max(c.maxLogPoints,ceil(c.duration*c.fsPlant)+1);
wl_build(c,false);cleanup=onCleanup(@()close_system(c.name,0)); %#ok<NASGU>
% X、Y 独立抽取限幅前电压，不能只测第一路。
for i=1:2
 tap('Capacitive_CV_PGA_AA',sprintf('PGA_Finite_Bandwidth %02d/1',i),sprintf('afe_request__%02d',i));
 tap('DAC_Driver_Force',sprintf('Driver_Slew %02d/1',i),sprintf('driver_request__%02d',i));
end
tap('NCO','Phase/1','nco_phase');
c=wl_setup(c);out=wl82_sim(c.name,'StopTime',num2str(c.duration,17));
 function tap(subsystem,source,label)
  parent=[c.name '/' subsystem];name=['tap_accept_' label];
  add_block('simulink/Sinks/To Workspace',[parent '/' name], ...
   'VariableName',name,'SaveFormat','Timeseries','MaxDataPoints',num2str(c.maxLogPoints));
  add_line(parent,source,[name '/1'],'autorouting','on');
 end
end
