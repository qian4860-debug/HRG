function P = dac93_score(cache, dest)
% #93. Compare 16-bit gated rounding, gated residue carry and no rounding.
% Uses native carrier probes collected by dac93_probe. Offline attribution only.
% State witnesses, injected motion and split never feed the controller.
if nargin<2, dest=fileparts(mfilename('fullpath')); end
Z={}; G={};
for unit=[50 100]
    fit=frozen92(200,unit);
    for first=[49 73]
        for variant=["round","carry"]
            for j=1:2
                id=first+2*(j-1);
                q=load(fullfile(cache,sprintf('%s_%d_%d.mat',variant,unit,id)));
                z=load(fullfile(cache,sprintf('linear_%d_%d.mat',unit,id)));
                p=q.p; b=q.b; r=q.r;
                assert(isequal(q.p,z.p)&&isequal(q.b,z.b)&&b.omega==(2*j-3)*10);
                fit.split=p.splitCal;
                assert(isequal(z.a.LSBx,z.a.Codex)&&isequal(z.a.LSBy,z.a.Codey));
                assert(any(z.a.Codex(:)~=round(z.a.Codex(:)))&&any(z.a.Codey(:)~=round(z.a.Codey(:))));
                % Active drive samples only. Off-gate samples verified as zero in SLX.
                [k,err,u]=terms(q.a,z.a);
                ea=excite(err,p); ua=excite(u,p);
                xx=states(r); x0=states(z.r);
                recon=max(abs(xx-x0-ea-ua),[],'all');
                assert(recon<1e-8,'Plant reconstruction failed: %.9g',recon);
                assert(k.clip==0 && k.peakRequest<32766);
                if variant=="carry", assert(k.peakCum<.500001); end
                % Error Fourier phasor in drive-active window. Window i leads state i+1.
                I=r.t>1.2 & r.t<=2.2;
                w=r.t(I); w=w-mean(w);
                slope=@(v) 1e6*(w'*v(I))/(w'*w);
                speed=@(s) slope(mech_angle(s,p.B));
                nav=@(s) slope(bias92(s,b.phase,fit));
                f=struct('unit',unit,'beta',b.beta,'seed',b.seed,'variant',variant,...
                    'omega',b.omega,'peakReqLsb',k.peakRequest,'peakCumLsb',k.peakCum,...
                    'recon',recon,'clips',k.clip,'rmsLsb',k.rms,'rmsFundLsb',k.fund,...
                    'mech',speed(xx),'mechLin',speed(x0),'mechQ',speed(x0+ea),...
                    'mechU',speed(x0+ua),'nav',nav(r),'navLin',nav(z.r));
                Z{end+1}=f; %#ok<AGROW>
                % Shapley order average of applying q-error and change of input.
                direct=.5*((f.mechQ-f.mechLin)+(f.mech-f.mechU));
                dspeed(j,:)=[f.nav f.navLin f.mech f.mechLin direct]; %#ok<AGROW>
                hz{j}=k.harmonic; %#ok<AGROW>
            end
            % Signed percent of a 20 urad/s speed step, no absolute values until reporting.
            odd=100*(dspeed(2,:)-dspeed(1,:))/20;
            delta=odd(1)-odd(2); dm=odd(3)-odd(4);
            h=.5*(hz{2}-hz{1});
            P0=struct('unit',unit,'beta',b.beta,'seed',b.seed,'variant',variant,...
                'oddFundLsb',sqrt(mean(abs(h).^2,'all')),...
                'errPct',odd(1)-100,'linPct',odd(2)-100,'changePct',delta,...
                'mechChangePct',dm,'directPct',odd(5),'controlPct',dm-odd(5),...
                'readoutPct',delta-dm);
            G{end+1}=P0; %#ok<AGROW>
            fprintf('%s %d %.4g: nav %.3f%% base %.3f%% difference %.3f = %.3f + %.3f + %.3f pp\n',...
                variant,unit,b.beta,P0.errPct,P0.linPct,delta,P0.directPct,P0.controlPct,P0.readoutPct);
        end
    end
end
T=struct2table([Z{:}]);P=struct2table([G{:}]);
writetable(T,fullfile(dest,'dac93_traces.csv'));
writetable(P,fullfile(dest,'dac93_pairs.csv'));
writetable(overload(),fullfile(dest,'dac93_overload.csv'));
end

function [s,e,u]=terms(q,z)
n=200; w=(2/n)*exp(-2i*pi*(0:n-1)/n);
e=[q.Codex-q.LSBx;q.Codey-q.LSBy];
u=[q.LSBx-z.LSBx;q.LSBy-z.LSBy];
a=[q.LSBx(:) q.LSBy(:)];codes=[q.Codex(:) q.Codey(:)];
% 3740 input frames, first frame starts at t=0, first endpoint t=1/1700.
I=2041:3740;
v=e(:,I);H=[w*v(1:n,:);w*v(n+1:end,:)];
s=struct('peakRequest',max(abs(a),[],'all'),'peakCum',max(abs(cumsum(codes-a,1)),[],'all'),...
    'clip',nnz(codes<=-32768 | codes>=32767),'harmonic',H,...
    'rms',sqrt(mean(v.^2,'all')),'fund',sqrt(mean(abs(H).^2,'all')));
end

function x=states(r)
x=[r.x r.vx r.y r.vy]';
end

function a=mech_angle(x,B)
% Normalized displacement/speed ellipsoid axes, independent of common phase.
R=x(1,:).^2+x(2,:).^2-x(3,:).^2-x(4,:).^2;
S=2*(x(1,:).*x(3,:)+x(2,:).*x(4,:));
assert(min(hypot(R,S))>.2);
a=-unwrap(atan2(S,R))'/(4*B);
end

function y=excite(input,p)
% M2 has fixed drive electrodes. At fixed speed and T, the two five-state
% discrete KCL kernels plus two DAC RCs are linear. Build the exact one-frame
% impulse responses, including 600 off ticks and the two-axis perturbation
% in plant87_head. Each column starts on tick zero of one frame.
assert(p.tempC==25 && p.tempRate==0 && p.n91==200 && p.frame==800 && ~p.role && ~p.cross);
w=2*pi*p.f0; w1=w+2*pi*p.dfHz; d=pi*p.splitHz;
m=((w1-w)*(w1+w)+d*d)/w;
nn=2*w1*d*cos(2*p.modalAxis)/w; sh=2*w1*d*sin(2*p.modalAxis)/w;
c=2*cos(2*p.dampingAxis)*p.dampingHalfDiff;
s=2*sin(2*p.dampingAxis)*p.dampingHalfDiff;
A=zeros(12);U=zeros(12,2);
for j=1:2
    if j==1
        id='X'; h=1:5;g=6:10; k=m-nn; loss=-c; spin=4*p.B*p.omega-s; trim=p.dA*p.txA;
    else
        id='Y'; h=6:10;g=1:5; k=m+nn; loss=c; spin=-4*p.B*p.omega-s; trim=p.dB*p.txB;
    end
    [~,K]=coeff90(p,2,id); K=K(:,:,1);
    F=zeros(2,12);
    F(:,[h(1:2) g(1:2)])=[-k loss sh spin;-loss -k -spin sh];
    A(h,h)=K(:,1:5);A(h,:)=A(h,:)+K(:,7:8)*F;
    rc=10+j;
    A(h,rc)=K(:,6)*trim*p.area;
    A(rc,rc)=p.decay;
    U(h,j)=K(:,6)*trim*(1-p.area);
    U(rc,j)=1-p.decay;
end
% KCL kernels above use volts. Convert scalar codes to voltage.
D=A^p.frame;V=A^(p.frame-p.n91)*U/65536;
T=zeros(12,2*p.n91);
for i=p.n91:-1:1
    T(:,[i i+p.n91])=V;
    V=A*V;
end
F=T*input; Y=zeros(12,p.frames+1);
for i=1:p.frames, Y(:,i+1)=D*Y(:,i)+F(:,i); end
y=Y([1 2 6 7],:);
end

function t=overload()
% Counterexample only, bypasses the normal +/-0.48 V limiter in software.
% Zero command at reopening is active. Inactive gap always freezes residue.
rows={};
for d=[-.25 0 1/32 .125 1 2]
    active=[true(1,200) false(1,600) true(1,200)];
    goal=[(32767+d)*ones(1,200) zeros(1,800)];
    r=0; y=zeros(1,1000); memory=y;
    for n=1:numel(goal)
        if active(n)
            req=goal(n)+r; y(n)=min(32767,max(-32768,round(req)));
            r=req-y(n);
        end
        memory(n)=r;
    end
    assert(memory(200)==memory(800)&&all(y(201:800)==0));
    rows{end+1}=struct('overLsb',d,'activeTicks',200,'gapTicks',600,...
        'endCarryLsb',memory(200),'firstReopenLsb',y(801),'peakCumLsb',max(abs(memory))); %#ok<AGROW>
end
t=struct2table([rows{:}]);
end
