function out=replay66_mechanics(c,K,command,closedPhase,bits)
% 固定一次真实闭环的量化前双路命令，分别按14/16位重新施加到同一机械状态方程。
% 每条回放均从原始状态开始。指令次序、上下限和物理拍完全相同，无需重跑控制器。
assert(ismember(bits,[14 16]) && size(command,2)==2);
nf=numel(closedPhase);assert(size(command,1)==nf*c.n && nf==6800);
dt=c.frame*c.Ts;t=(0:nf-1)'*dt;
steps=c.dacStep*2.^(bits-[14 16]);
phase=zeros(nf,2);
for route=1:2
    x=c.x0;step=steps(route);
    for j=1:nf
        window=(j-1)*c.n+(1:c.n);
        volts=max(c.dacMin,min(c.dacMax,round(command(window,:)/step)*step));
        state=K.base*x+K.input*reshape(volts',[],1);
        iq=K.motion*state;
        % 同原机机械观测口的 Stokes 四倍角，两个分量均使用实际响应的 I/Q。
        i=iq(1:2);q=iq(3:4);energy=i.^2+q.^2;
        phase(j,route)=atan2(2*(i(1)*i(2)+q(1)*q(2)),energy(1)-energy(2));
        x=K.advance*state;
    end
end
matched=1+(bits==16);difference=phase(:,matched)-closedPhase(:);
matchedError=max(abs(atan2(sin(difference),cos(difference))));
assert(matchedError<1e-11,'原步长回放的机械角与在线闭环机械角不符。');
late=5101:6800;meanRate=zeros(1,2);
% 将机械驻波四倍角增量换算为机体等效角。此处有意直接读取物理态，未扣频差。
body=-(unwrap(phase,[],1)-phase(1,:))/(4*c.B);
for route=1:2
    [speed,ready]=timing59_rates(t,body(:,route),true(nf,1),dt,.48);
    assert(all(ready(late)));meanRate(route)=mean(speed(late));
end
out=struct('command_source_bits',bits,'replay_dac_bits',[14 16], ...
    'steps_V',steps,'matched_max_mechanical_phase_error_rad',matchedError, ...
    'last_second_mean_mechanical_480_mrad_s',meanRate, ...
    'final_relative_mechanical_body_angle_mrad',1000*body(end,:), ...
    'max_paired_relative_mechanical_body_difference_mrad',1000*max(abs(body(:,2)-body(:,1))));
end
