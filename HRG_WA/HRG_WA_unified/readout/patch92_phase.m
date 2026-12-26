function patch92_phase(guard)
% 仅修改已嵌入 #92 整机的 86B 副本。工作区 v92_center 的单位为 mHz。
% 单步频率范围 ±850 Hz。先逐拍解缠，再作 425 帧滑动相位和。
% 旧版先对整窗取主值，导致 |w|>2000 mHz 的宽温双倍相位混叠。
s=[guard '/Phase_425'];
assert(strcmp(get_param([s '/start'],'DelayLength'),'425'));
set_param([s '/start'],'DelayLength','1');
delete_line(s,'principal/1','to_mHz/1');
g=plant83Graph(s);
g.op('Delay','ExpiredStep',{'principal'},'DelayLength','425','InitialCondition','0');
g.block('UnitDelay','PreviousWindow','SampleTime','-1','InitialCondition','0');
g.sum('Append','++','PreviousWindow','principal');
g.sum('Window425','+-','Append','ExpiredStep');
g.wire('Window425','PreviousWindow');g.wire('Window425','to_mHz');
g.finish();

% 局部坐标 f_local=50+(f_phys-v92_center)。S3 使用新标定的局部残差。
% 只有几何漂移项需要恢复物理频差，其余通道仍在原有的 ±6 mHz 局部门内。
s=[guard '/Compare'];
delete_line(s,'previousClean/1','geometry_drift/1');
g=plant83Graph(s);
g.block('Constant','CenterOffset','Value','v92_center-50');
g.sum('PhysicalSplit','++','previousClean','CenterOffset');
g.wire('PhysicalSplit','geometry_drift');
g.finish();
end
