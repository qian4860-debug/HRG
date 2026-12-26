function stats=dac93_review(dest)
% Review frozen #93 DAC evidence without regenerating the external waveform cache.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
T=readtable(fullfile(dest,'dac93_traces.csv'),'TextType','string');
P=readtable(fullfile(dest,'dac93_pairs.csv'),'TextType','string');
A=readtable(fullfile(dest,'dac93_overload.csv'));
assert(height(T)==16 && height(P)==8 && height(A)==6);
assert(all(T.clips==0) && all(T.recon<1e-8) && all(T.peakReqLsb<32766));
assert(all(T.peakCumLsb(T.variant=="carry")<=.500001));
assert(all(A.endCarryLsb==max(0,A.overLsb.*A.activeTicks)) && all(A.firstReopenLsb==round(A.endCarryLsb)));
for i=1:height(P)
    b=P.beta(i); seed=P.seed(i);
    z=T(T.beta==b & T.unit==P.unit(i) & T.variant==P.variant(i),:);
    z=sortrows(z,'omega'); assert(isequal(z.omega,[-10;10]) && all(z.seed==seed));
    assert(any(b==[5.625 53.4375]) && seed==63001+(b==53.4375) && any(P.unit(i)==[50 100]));
    s=5*diff([z.nav z.navLin z.mech z.mechLin z.mechQ z.mechU],1,1);
    d=s(1)-s(2); mech=s(3)-s(4); direct=.5*(s(5)-s(4)+s(3)-s(6));
    assert(max(abs([P.errPct(i) P.linPct(i) P.changePct(i) P.mechChangePct(i) ...
        P.directPct(i) P.controlPct(i) P.readoutPct(i)]-...
        [s(1)-100 s(2)-100 d mech direct mech-direct d-mech]))<1e-8);
end
rms0=@(x)sqrt(mean(x.^2));
rows={};
for variant=["round","carry"]
    a=T(T.variant==variant,:);b=P(P.variant==variant,:);
    assert(height(unique(b(:,{'unit','beta'})))==4);
    rows{end+1}=struct('variant',variant,'peakCumLsb',max(a.peakCumLsb),...
        'reconMax',max(a.recon),'sampleLsb',rms0(a.rmsLsb),'fundLsb',rms0(a.rmsFundLsb),...
        'oddFundLsb',rms0(b.oddFundLsb),'errPct',rms0(b.errPct),'linearPct',rms0(b.linPct),...
        'changePct',rms0(b.changePct),'directPct',rms0(b.directPct),...
        'controlPct',rms0(b.controlPct),'readoutPct',rms0(b.readoutPct)); %#ok<AGROW>
end
stats=struct2table([rows{:}]);
end
