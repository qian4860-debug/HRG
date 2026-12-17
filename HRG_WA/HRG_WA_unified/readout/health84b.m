function [healthy,reason]=health84b(cm,cv,ct,packet,t1)
% 独立共模观测的因果健康门。频率单位 mHz，时间戳为零基端点帧，packet 为 accepted。
% 只在 packet=1 输出，其他帧两口均为 0。健康位供主判据与上一个有效健康位配对。
% 原因码按优先级为 1 失锁、2 端点错位、3 超量程、4 参考缺包后首包、
% 5 连续五次读数相同或六包双值周期重放、6 持续大幅波动。第一包缺少相邻证据，只做硬检查。
% 波动统计不依赖主参考数值或事后标签。连续三个大差分可来自非整窗共模脉冲。
% 恒定无噪声输入与伪新鲜卡死不可区分。低噪声或偶发异常可通过本门。
n=numel(cm);assert(all(cellfun(@numel,{cv,ct,packet,t1})==n));
healthy=zeros(n,1);reason=zeros(n,1);
prev=0;prev2=0;can2=false;repeat2=0;last=-1;wasOK=false;same=0;activity=0;
for k=reshape(find(packet==1),1,[])
    gap=last>=0 && t1(k)-last~=425;
    fresh=cv(k)==1 && ct(k)==t1(k) && abs(cm(k))<=900;
    contiguous=wasOK && fresh && ~gap;
    if contiguous && can2 && abs(cm(k)-prev2)<=1e-8
        repeat2=min(4,repeat2+1);
    else
        repeat2=0;
    end
    can2=contiguous;
    if contiguous
        d=abs(cm(k)-prev);
        if d<=1e-8,same=min(4,same+1);else,same=0;end
        if d>.08,activity=min(13,activity+3);else,activity=max(0,activity-1);end
    else
        same=0;activity=0;
    end
    if cv(k)~=1,reason(k)=1;
    elseif ct(k)~=t1(k),reason(k)=2;
    elseif ~(abs(cm(k))<=900),reason(k)=3;
    elseif gap,reason(k)=4;
    elseif same>=4 || repeat2>=4,reason(k)=5;
    elseif activity>=10,reason(k)=6;
    else,healthy(k)=1;
    end
    last=t1(k);prev2=prev;prev=cm(k);wasOK=fresh;
end
end
