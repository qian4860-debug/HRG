function afe83_layout(m)
% 三种载波总图共用布局。上排表头和读出自左向右，下排驱动闭环自右向左。
% 只调整图形属性和正交线位置，保持所有信号和端口序号。
place('Piezo5E_Plant',575,110,250,440);
place('Acquisition',975,110,190,170);
place('PRL_demod',1355,110,205,205);
place('WaveAngle',1790,110,165,185);
place('Timing',175,342,180,300);
place('Modulate_DAC',620,696,210,294,'left');
place('Energy_Quadrature',1120,690,228,252,'left');

h=ports('Piezo5E_Plant');
names={'Rate_rad_s','Split_Hz','Temp_C','Shared','NoiseX','NoiseY'};
k=[3 4 5 6 10 11];
for j=1:numel(k),place(names{j},430,cy(h.Inport(k(j)))-12,76,24);end
for j=5:8
    n=['Monitor' num2str(j)];
    place(n,908,cy(h.Outport(j))-10,20,20);
    set_param([m '/' n],'ShowName','off');
end
tap('Piezo5E_Plant',{'x','y'},[3 4],910);
tap('Acquisition',{'clipX','clipY'},[3 4],1250);
tap('Energy_Quadrature',{'E','Q'},[5 6],970,'left');
tap('WaveAngle',{'beta_mod_rad'},1,2040);
place('adcX_V',1230,32,36,16);place('adcY_V',1290,65,36,16);
place('dacX_V',465,685,36,16,'left');place('dacY_V',380,795,36,16,'left');
place('valid',470,600,36,16);
for j=1:4
    names={'Ix','Iy','Qx','Qy'};
    place(names{j},1760+(j-1)*75,380,36,16);
end
% 源端主干由 Simulink 按正交连接重排，分支及原有端点由模型保持。
lines=find_system(m,'SearchDepth',1,'FindAll','on','Type','Line');
Simulink.BlockDiagram.routeLine(lines);
set_param(m,'ZoomFactor','FitSystem');
    function place(n,x,y,w,d,dir)
        if nargin<6,dir='right';end
        set_param([m '/' n],'Orientation',dir,'Position',[x y x+w y+d]);
    end
    function h=ports(n),h=get_param([m '/' n],'PortHandles');end
    function y=cy(k),p=get_param(k,'Position');y=p(2);end
    function tap(from,outs,idx,x,dir)
        if nargin<5,dir='right';end
        src=ports(from);
        for i=1:numel(idx),place(outs{i},x,cy(src.Outport(idx(i)))-8,36,16,dir);end
    end
end
