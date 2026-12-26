function [y,active]=lead91_ref(t,ok,on)
% 与 lead91 同一时基。t 是 1700 Hz 观测温度序列，ok 是热观测有效标志。
assert(isvector(t) && isvector(ok) && numel(t)==numel(ok) && isscalar(on));
y=double(t);active=zeros(size(t));run=0;
for k=1:numel(t)
    if ok(k)>=0.5
        run=min(171,run+1);
    else
        run=0;
    end
    if on>=0.5 && run>=171
        delta=min(2.5,max(-2.5,t(k)-t(k-170)));
        y(k)=min(86,max(-41,t(k)+delta));
        active(k)=1;
    end
end
end
