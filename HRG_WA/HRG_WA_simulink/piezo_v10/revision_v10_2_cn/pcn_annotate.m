function pcn_annotate(mdl)
% 在SLX中写入可见中文注释和模块Description；不改信号连线/数值参数。
% 英文路径用于保持脚本稳定，中文阅读说明放在画布及属性中。
physical={'Mechanical_Head','Drive_Electronics','Piezo_Sensor_Port','Charge_Amplifier','Analog_Front_End'};
text={sprintf('机械表头｜二维二阶模态\n状态1:2为运动电荷r[C]，3:4为电荷速度[C/s]。\n刚度、阻尼可有不同主轴；角速度经科里奥利项耦合。\n输入是当前联合12维状态和DAC电压，不是独立机械力接口。'),...
 sprintf('驱动电子学｜双通道一阶带宽\n状态5:6为驱动器电压[V]。DAC输入为两路采样电压[V]。\n通道时间常数driver_tau及drive_matrix描述不一致与串扰。'),...
 sprintf('压电传感端口｜互易机电加载\n状态7:8为节点电压[V]。Cs、G0、Rs及运动电荷电流共同作用。\n端口电压回作用机械运动；不可把加载衰减率再次加到本征阻尼。'),...
 sprintf('电荷放大器｜积分及泄放\n状态9:10为输出电压[V]。Cf决定电荷/电压增益，Rf提供直流泄放。\n输出还需经过AFE，不能直接当作理想运动电荷。'),...
 sprintf('模拟前端AFE｜带宽及通道耦合\n状态11:12为ADC前电压[V]。afe_bw为Hz，内部乘2π换成角频率。\n检测矩阵包含两通道幅值不一致与串扰。')};
% 每条信号只表示一个物理量，局部标签的作用域仅限所在子系统。
for k=1:numel(physical)
    path=[mdl '/' physical{k}];
    if getSimulinkBlockHandle(path)>0
        set_param(path,'Description',text{k});
        note(path,[text{k} newline '每个增益仅取一个离散系数，各状态独立保存并在同一采样时刻更新。'],[35 -139]);
    end
end
if contains(mdl,'modules')
    note(mdl,sprintf('压电全角陀螺模块库\n每个物理量独立接线，所有模块使用同一次联合离散化结果。'),[435 70]);return
end
note(mdl,sprintf('压电全角陀螺 / 双通道\n表头与电路 → 两路 AFE → 独立 ADC 与截幅标志 → 窗口解调与控制 → 两路 DAC。\n模型为合成参数。局部标签只传各自对应的单一物理量。'),[160 -20]);
end
function note(path,txt,pos)
a=Simulink.Annotation(path,txt);a.Position=pos;a.FontSize=11;
end
