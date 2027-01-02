function [T,word,age,sat,peak]=shape97(value,valid,stepQ16)
% #97 双速热限率执行器 Q16 整数参考（与 shape97_graph 逐拍比特一致）。
% AP 通道采用 4096 (1/16 C/frame)，EQ 通道采用 32768 (1/2 C/frame = 120 帧)以在首次角锁前完成收敛。
% 失测超过 425 帧后平滑回退至 25 C；同步输出 Q16 饱和标志与绝对峰值字。
if nargin<3,stepQ16=32768;end
value=double(value(:)); valid=double(valid(:)); n=numel(value);
age=zeros(n,1); word=zeros(n,1); sat=zeros(n,1); peak=zeros(n,1);
state=0; a=0;
for j=1:n
    if valid(j)>=0.5
        a=0;
    else
        a=min(426,a+1);
    end
    age(j)=a;
    off=value(j)-25;
    clipped=(valid(j)>=0.5) && (off<-66 || off>61);
    safe=min(61,max(-66,off));
    if valid(j)>=0.5
        target=round(safe*65536);
    elseif a>425
        target=0;
    else
        target=state;
    end
    delta=target-state;
    state=state+min(stepQ16,max(-stepQ16,delta));
    over24=(state<-2^23 || state>=2^23);
    state=min(2^23-1,max(-2^23,state));
    word(j)=state;
    sat(j)=double(clipped || over24);
    peak(j)=abs(state);
end
T=25+word/65536;
end
