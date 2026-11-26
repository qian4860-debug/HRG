function report=adc55_validate(project,folder)
% 用原始逐拍 MATLAB 独立对拍含噪声/抖动的整个 ADC 和 DAC 码流。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
rows={};
for bits=[12 16]
    c=adc55_config(bits,28.125,-.3,"both",2,project,.24);
    K=adc55_frame_kernel(c);stream=adc55_stream(c);
    [fast,stats,codes]=adc55_fast_run(c,K,stream,true);
    [~,trace,~,mon,reference]=five_reference(c,true);
    nf=size(reference,1);drive=trace(:,2)==1;drive(end)=false;
    aa=mon(logical(mon(:,2)),7:8)/c.adcStep;dd=trace(drive,7:8)/c.dacStep;
    assert(size(dd,1)==nf*c.n && isequal(size(reference),size(fast)));
    ac=nnz(aa~=codes.adc);dc=nnz(dd~=codes.dac);
    delta=max(abs(fast-reference),[],1);
    % 反算注入成分，取相同种子分别在两路对齐原模型每个已连通的物理拍。
    ix=mon(:,1)+1;
    expected=stream(ix,1:2)*c.p.adc_noise_rms+stream(ix,3:4)*(c.adcStep*c.p.adc_dither_lsb_rms);
    inputDiff=max(abs((mon(:,5:6)-mon(:,3:4))-expected),[],'all');
    assert(inputDiff<1e-14);
    fprintf('%d bits mismatched ADC=%d, DAC=%d; angular max %.4g\n',bits,ac,dc,delta(9));
    rows{end+1}=struct('adc_bits',bits,'frames',nf,'adc_channel_samples',numel(aa), ...
        'dac_channel_samples',numel(dd),'adc_mismatches',ac,'dac_mismatches',dc, ...
        'max_candidate_column_differences',delta,'injected_voltage_check_V',inputDiff, ...
        'max_peak_delta_V',abs(max(abs(mon(:,5:6)),[],'all')-stats.peak_V)); %#ok<AGROW>
end
report=struct('parity',[rows{:}]);
file=fullfile(folder,'kernel_validation.json');
fid=fopen(file,'w','n','UTF-8');assert(fid>=0);closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
assert(all([report.parity.adc_mismatches]==0) && all([report.parity.dac_mismatches]==0));
assert(all(arrayfun(@(r) max(r.max_candidate_column_differences)<1e-7,report.parity)));
end
