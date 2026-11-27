function report=verify_timing56_reference(folder)
% 用有符号采样偏移校验独立参考估计，并用故障记录验证拒发路径。
% 旋转方向另外使用任意正交系数组成的独立波形验证，评分真值仅用于本函数。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
fs=5440000; w=2*pi*6800; samples=(0:799)'*(w/fs);
offsets=[0 0;1 -1;-1 1;2 2;-2 -2;0 8;-8 0];
rows={}; faults={}; sources={};
for bits=[12,16]
    for j=1:size(offsets,1)
        delay=offsets(j,:)/(16*fs);
        cap=timing56_reference_capture(bits,delay,30411+j); cal=timing56_estimate(cap);
        assert(cal.ok && max(abs(cal.delay_s-delay))<1e-9);
        % 分别模拟每路任意 I/Q 相位，采样后仍按名义参考解调。
        I=[.41,-.15]; Q=[.06,.32]; actual=samples+w*delay;
        raw=I.*cos(actual)+Q.*sin(actual); ref=[cos(samples),sin(samples)];
        iq=reshape(2*raw'*ref/size(raw,1),4,1);
        corrected=timing56_rotation(w,cal.delay_s)*iq;
        residual=max(abs(corrected-[I,Q]'));
        assert(residual<2e-5 && norm(timing56_rotation(w,[0,0])-eye(4))==0);
        rows{end+1}=struct('bits',bits,'offset_sixteenths',offsets(j,:),...
            'truth_s',delay,'estimated_s',cal.delay_s,'max_iq_error',residual,...
            'spread_s',cal.spread_s,'residual_max_V',cal.residual_max_V); %#ok<AGROW>
    end
    cap=timing56_reference_capture(bits,[0,0],43572);
    scenarios={'reference_unlocked','reference_clipped','weak_reference','excess_residual',...
        'inconsistent_blocks','delay_out_of_range','invalid_capture'};
    for j=1:numel(scenarios)
        test=cap; expected=scenarios{j};
        switch expected
            case 'reference_unlocked',test.reference_locked=false;
            case 'reference_clipped',test.codes(300,2,4)=2^(bits-1)-1;
            case 'weak_reference',test.codes(:,2,:)=0;
            case 'excess_residual'
                n=(0:size(test.codes,1)-1)';
                test.codes(:,2,3)=test.codes(:,2,3)+round(.03*cos(2*n*w/fs)/(2/2^bits));
            case 'inconsistent_blocks',test.phase_rad(4,2)=test.phase_rad(4,2)+w*10e-9;
            case 'delay_out_of_range',test.phase_rad(:,1)=test.phase_rad(:,1)+w*250e-9;
            case 'invalid_capture',test.codes=test.codes(:,:,1:7);
        end
        cal=timing56_estimate(test);
        assert(~cal.ok && strcmp(cal.reason,expected) && all(isnan(cal.delay_s)));
        faults{end+1}=struct('bits',bits,'fault',expected,'ok',cal.ok,'reason',cal.reason); %#ok<AGROW>
    end
    % 两组物理解释给出同一参考相位。稳定源路径误差在有锁标志时能通过质量门。
    cap.phase_rad=cap.phase_rad-w*22e-9;
    cal=timing56_estimate(cap); assert(cal.ok && all(abs(cal.delay_s-22e-9)<1e-9));
    sources{end+1}=struct('bits',bits,'true_aperture_s',[0,0],...
        'unreported_source_phase_equivalent_s',22e-9,'estimated_s',cal.delay_s,'accepted',cal.ok); %#ok<AGROW>
end
report=struct('scope','synthetic coherent pilot applied at ADC pins with known source phase and common epoch',...
    'sample_rate_Hz',fs,'pilot_Hz',w/(2*pi),'adc_span_Vpp',2,'samples_per_block',3200,...
    'blocks',8,'pilot_amplitudes_V',[.62,.53],'reference_noise_RMS_V',100e-6,...
    'signed_trials',[rows{:}],'rejected_faults',[faults{:}],'unobservable_source_offset',[sources{:}]);
fid=fopen(fullfile(folder,'timing56_reference_verification.json'),'w','n','UTF-8'); assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
fprintf('REFERENCE: %d signed, %d faults, %d coherent source offsets.\n',numel(rows),numel(faults),numel(sources));
end
