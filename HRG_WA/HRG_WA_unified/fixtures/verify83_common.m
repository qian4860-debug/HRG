function report=verify83_common(project,cache,outfile)
% 只核验反例本身，独立于主试验统计。所列差分不作为分类器输入。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,outfile=fullfile(fileparts(mfilename('fullpath')),'common83_evidence.json');end
report=struct('experiment',83,'scope','supplemental common-mode stress only',...
    'row',4,'angle_deg',10.6,'motion_mrad_s',0,'df0_base_mHz',200,...
    'carrier_Hz',6800,'adc_seed',830101,'phase_seed',830199,...
    'pulse_edges_ticks_0based',[5312 5737;12537 12962],'arrival_delay_frames',[0 1 20]);
tick=(0:20399)';p=case83_pair(project,cache,4,'pulse',0);
a=case83_pair(project,cache,4,'phase',0);
tags={'refStrobe','refSeq','refT0','refT1','refValidIn','sourceStatus','fRef'};
for i=1:2
    sgn=i*2-3;
    for delay=report.arrival_delay_frames
        b=case83_common(project,cache,sgn,delay);
        ref=case83_pair(project,cache,4,'pulse',delay);
        for k=1:numel(tags)
            tag=tags{k};assert(isequal(b.(tag),ref.(tag)));
        end
    end
    assert(isequal(b.splitTrue_mHz,a.splitTrue_mHz));
    assert(isequal(b.df0True_mHz-200,sgn*(p.splitTrue_mHz-a.splitTrue_mHz)/2));
    d=[b.az-p.az b.s3-p.s3 b.phi2-p.phi2];
    assert(all(d(tick<5312,:)==0,'all'));
    d(:,[1 3])=atan2(sin(d(:,[1 3])),cos(d(:,[1 3])));
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(typecast([b.az;b.s3;b.phi2;b.df0True_mHz;b.splitTrue_mHz],'int8'));
    digest=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
    r(i)=struct('first_df0_change_mHz',.75*sgn,'reset_df0_change_mHz',-.75*sgn,...
        'first_rms_vs_pulse_az_s3_phi2',sqrt(mean(d(tick>=5312 & tick<5737,:).^2,1)),...
        'second_rms_vs_pulse_az_s3_phi2',sqrt(mean(d(tick>=12537 & tick<12962,:).^2,1)),...
        'sha256_az_s3_phi2_df0_split',digest); %#ok<AGROW>
end
report.clips=0;report.invalid_frames=0;report.reference_mismatches=0;report.cases=r;
if ~isempty(outfile)
    fd=fopen(outfile,'w','n','UTF-8');assert(fd>=0);
    done=onCleanup(@()fclose(fd)); %#ok<NASGU>
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
fprintf('Common mode: verified both signs against the pulse arm.\n');
end
