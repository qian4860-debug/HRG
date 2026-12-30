function [T,word,age]=shape96(value,valid)
% 温度系数限定变化率的独立整数参考。失测超过 425 帧后向 25 摄氏度退回。
value=value(:);valid=valid(:);n=numel(value);k=(1:n)';
age=min(426,k-cummax(k.*(valid>=.5)));word=zeros(n,1);state=0;
for j=1:n
    if valid(j)>=.5
        target=round(min(61,max(-66,value(j)-25))*65536);
    elseif age(j)>425
        target=0;
    else
        target=state;
    end
    state=state+min(4096,max(-4096,target-state));word(j)=state;
end
assert(max(abs(word))<2^23);T=25+word/65536;
end
