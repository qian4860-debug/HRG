classdef fixed95_math < handle
% 生成原生标量块或计算 MATLAB 整数参考，记录饱和次数及中间量。
% Integer expression emitter. No operator below is called by Simulink at runtime.
% Empty graph evaluates signed integer words (exact double storage, max 48 bits).
% Product */ always paired with nearest-integer projection. Shifts are dyadic.
properties
    g
    seq=0
    peak=0
    satCount=0
end
methods
    function o=fixed95_math(g), o.g=g; end
    function b=graph(o),b=~isempty(o.g);end
    function n=tag(o,stem),o.seq=o.seq+1;n=sprintf('%s_%03d',stem,o.seq);end
    function a=src(o,x)
        if ischar(x),a=x;else,a=o.g.constant(o.tag('K'),x);end
    end
    function x=check(o,x)
        p=max(abs(x),[],'all'); assert(all(isfinite(x),'all')&&p<2^47,'Accumulator exceeded 48 bits');
        o.peak=max(o.peak,p);
    end
    function y=add(o,a,b)
        if o.graph(),y=o.g.sum(o.tag('Plus'),'++',o.src(a),o.src(b));else,y=o.check(a+b);end
    end
    function y=sub(o,a,b)
        if o.graph(),y=o.g.sum(o.tag('Minus'),'+-',o.src(a),o.src(b));else,y=o.check(a-b);end
    end
    function y=mul(o,a,b)
        if o.graph()
            if isnumeric(a),y=o.g.gain(o.tag('Kmul'),o.src(b),a);
            elseif isnumeric(b),y=o.g.gain(o.tag('Kmul'),o.src(a),b);
            else,y=o.g.prod(o.tag('Multiply'),a,b);end
        else,y=o.check(a.*b);end
    end
    function y=shift(o,x,k)
        if k~=0,x=o.mul(x,2^-k);end
        if o.graph(),y=o.g.op('Rounding',o.tag('Round'),{x},'Operator','round');else,y=o.check(round(x));end
    end
    function y=div(o,a,b)
        if o.graph()
            q=o.g.op('Product',o.tag('Quot'),{o.src(a),o.src(b)},'Inputs','*/');
            y=o.shift(q,0);
        else
            assert(all(b~=0,'all'));y=o.check(round(a./b));
        end
    end
    function y=clip(o,x,lo,hi)
        if o.graph(),y=o.g.op('Saturate',o.tag('Limit'),{x},'LowerLimit',num2str(lo,17),'UpperLimit',num2str(hi,17));
        else,y=min(hi,max(lo,x));end
    end
    function y=i24(o,x)
        if ~o.graph(),o.satCount=o.satCount+nnz(x< -2^23|x>=2^23);end
        y=o.clip(x,-2^23,2^23-1);
    end
    function y=ge(o,a,b)
        if o.graph()
            flag=o.g.op('RelationalOperator',o.tag('GE'),{o.src(a),o.src(b)},'Operator','>=');
            y=o.g.op('DataTypeConversion',o.tag('Bit'),{flag},'OutDataTypeStr','double');
        else,y=double(a>=b);end
    end
    function y=sel(o,flag,x,z)
        if o.graph(),y=o.g.op('Switch',o.tag('Select'),{o.src(x),o.src(flag),o.src(z)},'Criteria','u2 ~= 0');
        else,y=flag.*x+(1-flag).*z;end
    end
    function y=absInt(o,x)
        if o.graph(),y=o.g.op('Abs',o.tag('Magnitude'),{x});else,y=abs(x);end
    end
end
end
