function p=afeConvPara()
% 第83号。单位采用 V、A、s、Hz。除采样制式和位宽外均为行为假设，可用独立测量替代。
% 模型将每个设置单独写入块参数，无时变配置线。前端序列使用与第80号相同的800拍载波时基。
p.fs=5440000; p.Ts=1/p.fs; p.spanADC=2; p.bitsADC=16; p.latency=5;
p.Rcv=1e6; p.fcv=20000; p.rail=1.5;
p.temperature=25; p.tempco=0.002; % 输入等效跨阻随温度线性变化，等效反馈电容固定
p.gainTrim=1; % 接在前端输出的每轴实数增益，可分别实例化以进行失配测试
p.driveEnd=800; p.bleedEnd=1200; p.validStart=2000; p.readEnd=2800; p.frame=3200;
p.R=16; p.cicQ=24; p.iirCutoff=40000;
p.spanDAC=1; p.bitsDAC=12; p.tauRC=20e-9; p.majorGlitchV=35e-6;
p.inlLSB=0.25; % 满量程归一化三次项，无校准表，不替代第71号P4静态曲线
end
