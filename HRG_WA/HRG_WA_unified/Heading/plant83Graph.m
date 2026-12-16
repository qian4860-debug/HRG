classdef plant83Graph < handle
% 原生标量建图工具。对象只在 MATLAB 建图期间存在，不参与求解或信号传输。
properties
    s
    count=0
end
methods
    function g=plant83Graph(s), g.s=s; end
    function n=block(g,src,n,varargin)
        k=g.count;g.count=k+1;
        xy=[40+mod(k,7)*180 60+floor(k/7)*100];d=[78 40];
        if contains(src,'port'),d=[35 14];end
        add_block(['built-in/' src],[g.s '/' n],'Position',[xy xy+d],varargin{:});
    end
    function wire(g,a,b,k)
        if nargin<4,k=1;end
        if ~contains(a,'/'),a=[a '/1'];end
        add_line(g.s,a,[b '/' num2str(k)],'autorouting','off');
    end
    function input(g,names)
        for k=1:numel(names)
            g.block('Inport',names{k},'Port',num2str(k),'PortDimensions','1');
        end
    end
    function output(g,names,src)
        for k=1:numel(names)
            g.block('Outport',names{k},'Port',num2str(k),'PortDimensions','1');
            g.wire(src{k},names{k});
        end
    end
    function n=op(g,src,n,in,varargin)
        g.block(src,n,varargin{:});
        for k=1:numel(in),g.wire(in{k},n,k);end
    end
    function n=constant(g,n,v)
        g.block('Constant',n,'Value',num2str(v,17));
    end
    function n=gain(g,n,x,v)
        g.op('Gain',n,{x},'Gain',num2str(v,17),'Multiplication','Element-wise(K.*u)');
    end
    function n=prod(g,n,varargin)
        g.op('Product',n,varargin,'Inputs',num2str(numel(varargin)));
    end
    function n=sum(g,n,signs,varargin)
        g.op('Sum',n,varargin,'Inputs',signs,'IconShape','rectangular');
    end
    function n=integrate(g,n,v)
        g.block('Integrator',n,'InitialCondition',num2str(v,17));
    end
    function n=delay(g,n,t)
        g.block('UnitDelay',n,'SampleTime',num2str(t,17),'InitialCondition','0');
    end
    function child=sub(g,n,build,varargin)
        g.block('SubSystem',n);child=[g.s '/' n];b=plant83Graph(child);
        build(b,varargin{:});b.finish();g.sizeports(n);
    end
    function sizeports(g,n)
        path=[g.s '/' n]; ph=get_param(path,'PortHandles');
        pos=get_param(path,'Position');d=max([2,numel(ph.Inport),numel(ph.Outport)]);
        set_param(path,'Position',[pos(1:2) pos(1:2)+[190 26*d]]);
    end
    function link(g,n,varargin)
        for k=1:numel(varargin),g.wire(varargin{k},n,k);end
    end
    function tap(g,src,n,D)
        if nargin<4,D=1;end
        g.op('ToWorkspace',['log_' n],{src},'VariableName',n,'SaveFormat','Timeseries',...
            'MaxDataPoints','inf','Decimation',num2str(D));
    end
    function finish(g)
        Simulink.BlockDiagram.arrangeSystem(g.s,'FullLayout','true');
        set_param(g.s,'ZoomFactor','FitSystem');
    end
end
end
