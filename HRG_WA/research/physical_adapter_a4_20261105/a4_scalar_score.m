function compare=a4_scalar_score(mdl,ri)
% 按信号名读取各自的单通道日志。仅在仿真结束后组成离线比对表。
audit=scalar_audit(mdl);
out=sim(mdl);
plant=records(out,'plant',{'Qx','Qy','Vx','Vy','DriveX','DriveY','SenseX','SenseY','AmpX','AmpY','AfeX','AfeY','Omega','Angle'});
adc=records(out,'adc',{'AdcX','AdcY','ClipX','ClipY'});
dac=records(out,'control',{'DacX','DacY'});
diag=records(out,'control',{'Ix','Iy','Qx','Qy','Freq','Energy','Linearity','Valid','Id','First','End','Center','Available',...
    'Saturation','ADCclip','Virtual','Age','DACclip','RawIx','RawIy','RawQx','RawQy','RawValid'});
scale=max(max(abs(ri.x),[],1),1e-15);
compare=struct('audit',audit,'samples',size(ri.x,1),'plant_relative_max',max(abs(plant-ri.x)./scale,[],'all'),...
    'DAC_bit_identical',isequal(dac,ri.u),'ADC_bit_identical',isequal(adc,ri.adc),...
    'diagnostics_NaN_masks',isequal(isnan(diag),isnan(ri.d)));
mask=isfinite(ri.d); assert(isequal(isfinite(diag),mask));
compare.diagnostic_max=max(abs(diag(mask)-ri.d(mask)));
assert(compare.DAC_bit_identical && compare.ADC_bit_identical && compare.diagnostics_NaN_masks);
assert(compare.plant_relative_max<1e-8 && compare.diagnostic_max<1e-8);
end
function data=records(out,tag,labels)
for k=1:numel(labels)
    ts=out.get([tag '_' labels{k}]);
    if k==1, data=zeros(numel(ts.Time),numel(labels)); end
    data(:,k)=ts.Data(:);
end
end

function audit=scalar_audit(m)
% 逐层审查可见端口，诊断与时序输出也必须为单个实数。
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','off','Type','Block');
types=get_param(blocks,'BlockType');
assert(~any(ismember(types,{'Mux','Demux','BusCreator','BusSelector','BusAssignment','Selector','StateSpace','MATLABFcn'})));
feval(m,[],[],[],'compile');
cleanup=onCleanup(@()feval(m,[],[],[],'term')); ports=0;
for j=1:numel(blocks)
    b=blocks{j}; w=get_param(b,'CompiledPortWidths'); q=[w.Inport(:);w.Outport(:)];
    assert(all(q==1),'检测到非标量端口 %s',b); ports=ports+numel(q);
    t=get_param(b,'CompiledPortDataTypes');
    assert(~any(startsWith([t.Inport(:);t.Outport(:)],'Bus:')));
end
audit=struct('blocks',numel(blocks),'scalar_ports',ports,'non_scalar',0);
end
