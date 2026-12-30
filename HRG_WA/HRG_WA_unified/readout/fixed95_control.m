function fixed95_control(m,p)
% 只替换新整机内帧控制器的内容，父级连线由建图入口恢复。
% Replace only the contents of the scalar frame controller. Inputs and
% outputs keep physical units. Integer tensor and CORDIC use guard bits.
assert(startsWith(m,'WA95_'));
s=[m '/Carrier/ColdStartup_PRL'];Simulink.SubSystem.deleteContents(s);
g=plant83Graph(s);control95_kernel(g,p);g.finish();
end
