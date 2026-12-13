> Codex 文档归档副本｜原路径：[HRG_WA_simulink/README.md](<../../../HRG_WA_simulink/README.md>)
> 来源提交：`a45f8c906436`；源 SHA256：`2ec0cd590ac5a2de96b043e515f5f8cee660821b0f363a9143b6ef2d0f56f801`。历史结论须结合版本阅读。

# 全角 HRG 模型入口

2026-12-13 更新，使用 MATLAB / Simulink R2025a 验证。先看 [包络闭环图](<../../../HRG_WA_simulink/envelope_diagram.png>)，再打开 [主模型](<../../../HRG_WA_simulink/hrg_wa_envelope.slx>)。信号由表头经检测、观测量计算送往导航。能量和正交控制沿下方两条支路返回驱动，PLL 经本振积分回到检测与驱动端。四路实数 I/Q、各环路状态及反馈力都可单独追踪。

![全角包络主图](<../../../HRG_WA_simulink/envelope_diagram.png>)

## 跑一次闭环

在本目录启动 MATLAB。在其他路径已经打开同名模型时，先保存并关闭它，避免 MATLAB 复用另一个目录中的版本。

```matlab
cd('G:\学习资料\HRG\HRG_WA\HRG_WA_simulink')
startup
p = wa_parameters();
p.duration = 2;
p.omega = 45*pi/180;
[t,theta,rate,E,Q,pll,ok] = wa_simulate(p);
out = sim(wa_sim_input(p));
a = out.yout.getElement(1).Values;
plot(a.Time,a.Data*180/pi,t,theta*180/pi,'--')
legend('Simulink','MATLAB RK4')
open_system('hrg_wa_envelope')
```

`wa_sim_input(p)` 只覆盖本次仿真。要在已打开的包络图上手动运行，使用 `wa_setup(p)` 更新模型工作区。表头参数来自工程配置，均按建模假设处理。若改动固有频率和 Q，同步计算 `p.gamma = pi*p.f0/p.Q`。采样周期默认 1 ms。

| 入口或目录 | 可直接查看的内容 |
|---|---|
| [Heading](<../../../HRG_WA_simulink/Heading>) 和 [sense](<../../../HRG_WA_simulink/sense>) | 四个慢包络积分器、拾振、I/Q 和观测量计算 |
| [drive](<../../../HRG_WA_simulink/drive>) 和 [orthogonal](<../../../HRG_WA_simulink/orthogonal>) | 能量 PI、正交 PI、PLL 和驱动力分配 |
| [Parameter](<../../../HRG_WA_simulink/Parameter>) 和 [final](<../../../HRG_WA_simulink/final>) | 初始状态、参数展开、总图生成器和 Bryan 导航 |
| [载波模型](<../../../HRG_WA_simulink/hrg_wa_carrier.slx>) · [载波图](<../../../HRG_WA_simulink/carrier_diagram.png>) | X/Y 双向动力学、速度与位移积分。用于短时检查 |
| [第 82 号读出](<../../../HRG_WA_simulink/readout/hrg_wa82_readout.slx>) | 11 个输入、27 个输出，含 425 帧参考区间审核 |
| [原工程分析与建模依据](<原工程分析与建模依据.md>) | 原始方程、参考材料与角度约定 |

独立模块由 [同一生成器](<../../../HRG_WA_simulink/final/build_envelope82.m>) 导出，适合单独查看和试验。手动改独立文件不会自动回写总图。需长期保留的改动请同步到生成器，重建会覆盖相应文件。

## 独立输入和输出

下例给三条曲线各传一组绝对值。时间单位为秒，严格递增并覆盖仿真区间。未指定的通道使用常数，转速还可叠加 `p.sineAmp*sin(p.sineW*t)`。原来多列的 `wa_input` 和 `wa_full_input` 已退出主模型接口。

```matlab
p = wa_parameters();
p.duration = .4;
p.profileTime = [0 .033 .126 .315 .4];
p.rateTrace = [-.2 .6 -.1 .8 -.3];  % rad/s
p.tempTrace = [25 25.3 24.8 25 25.1];  % 摄氏度
p.virtualTrace = [0 .3 .1 -.2 .05];   % rad/s
out = sim(wa_sim_input(p));
p = wa_parameters();
p.duration = .02;
carrier = sim(wa_carrier_input(p,0,0,0)); % 角加速度、Fx/m、Fy/m
```

包络 `out.yout` 的 1 至 4 号端口依次为相对机体角、滤波角速率、观测有效标志和主值驻波角。直接用 `out.obsEnergy`、`out.obsQuadrature`、`out.cmd_pll` 分别读能量、正交和频率修正。载波输出依次为 x、y、vx、vy。Dataset 仅在仿真外记录结果。缺测期间导航冻结，恢复时建立相位锚点，缺失转角无法自动补回。

五路载波输入也可以各自使用常数或独立的两列时间曲线，第一列为秒，第二列为该通道的值。以下入口将变速模型写进独立临时目录，原载波文件不变。角速度和角加速度由调用者分别提供，物理试验应保证二者一致。

```matlab
p = wa_parameters();
p.duration = 5000*p.fullStep;
T = p.duration;
file = build_wa_carrier([],p,[0 -7; T 7],14/T,[0 25; T 26],0,0);
load_system(file)
wave = sim('hrg_wa_carrier_wave');
close_system('hrg_wa_carrier_wave',0)
```

[变速载波的独立 RK4 检查](<../../../HRG_WA_simulink/tests/check_wa_carrier_wave.json>)覆盖 5,001 个采样点。全工程记录见 [Codex 文档入口](<../../README.md>) 中的第 82 号。

## 验证和重建

```matlab
report = run_all();                        % 跑已保存主模型，39 项检查
[slx,mat] = quick82_readout(2,1,0);        % 第 81 号波形，报文延迟 1 帧
```

复核原生端口请在未加载这些模型的 MATLAB 会话中运行 `startup; addpath('tests'); check_wa82_ports();`。需要重建主包络、载波和八个独立模块时，在干净会话运行 `run_all(true)`。读出另用 `build82_readout()` 和 `verify82_readout()`。完整工程检查入口为主仓的 `tools/wa82/audit_project.py`。SLX 重新保存可能改变二进制哈希，需要重跑对应验证再更新清单。

[39 项结果](<../../../HRG_WA_simulink/evidence/wa82/validation_results.json>) · [闭环抽样](<../../../HRG_WA_simulink/evidence/wa82/closed_loop_trace.csv>) · [验证曲线](<../../../HRG_WA_simulink/validation_plot.png>) · [载波检查](<../../../HRG_WA_simulink/tests/check_wa_carrier.json>) · [读出对照](<../../../HRG_WA_simulink/readout/evidence/window82.json>) · [分层模型](<../../../HRG_WA_simulink/evidence/wa82/layers.json>)

旧版验收数据保留在原位置。V2 至 V9 有临时拓扑转换步骤，重建需要 Python 3.10 或更高版本，可用环境变量 `WA_PYTHON` 指定解释器。部分旧模型需要 DSP 工具箱。旧评分脚本用 `wl82_sim` 在求解结束后按列恢复日志。V10 和部分研究模型保留带独立标量端口的 Level-2 MATLAB S 函数。工程以压电驱动和检测、数字载波及数字控制为主，电容和静电历史模型仅用于机理对照。这里的数值结果限于仿真，未完成实物、RTL 或硬件资源验收。
