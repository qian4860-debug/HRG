function D=develop93_direction(cache92,project,dest)
% #92 留出集在 #93 中仅用于开发。输入根目录须含普通与 ef 两套 #92 原生轨迹缓存。
if nargin<2,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<3,dest=fileparts(mfilename('fullpath'));end
rows={};
for ef=[0 1]
    base=cache92;if ef,base=fullfile(cache92,'ef');end
    for n=[200 256]
        for unit=[50 100]
            ft=frozen92(n,unit);
            for id=49:96
                x=trace92(base,n,unit,id);b=x.b;t=x.r.t;
                o=replay92(x.r,project,ft,x.p,b.phase,'clean');
                [d,v]=direction93(o.rate80,o.rate480,o.ready,o.angleValid,o.blank);
                gate=o.ready==1 & o.angleValid==1 & o.blank==0 & abs(o.rate80)<1000 & abs(o.rate480)<1000;
                assert(all(v==double(d~=0)) && ~any(d(~gate)));
                k=(0:numel(t)-1)';first=find(gate,1)-1;
                assert(~isempty(first) && all(gate(first+1:end)));
                I=t>1.2 & t<=2.2;E=t>1 & t<=2;assert(nnz(I)==1700 && nnz(E)==1700);
                z=sign(b.omega);old=o.motion;lost=I & old~=z & z~=0;
                % 首次关门后必须连续 475 拍，第 476 拍才可能发布。
                cold=lost & k>=first & k<first+475;
                late=lost & k>=first+475;
                assert(nnz(cold)+nnz(late)==nnz(lost));
                rows{end+1}=struct('ef',ef,'n',n,'unit',unit,'id',id,'beta',b.beta,...
                    'omega',b.omega,'ramp',b.rate,'readyFrame',first,...
                    'lost92',nnz(lost),'cold92',nnz(cold),'afterCold92',nnz(late),...
                    'before2300',nnz(lost & k<2300),'hit92',nnz(I & old==z & z~=0),...
                    'false92',nnz(I & old~=0 & z==0),'reverse92',nnz(I & old*z<0),...
                    'hit93',nnz(I & d==z & z~=0),'false93',nnz(I & d~=0 & z==0),...
                    'reverse93',nnz(I & d*z<0),'earlyHit92',nnz(E & old==z & z~=0),...
                    'earlyFalse92',nnz(E & old~=0 & z==0),'earlyReverse92',nnz(E & old*z<0),...
                    'earlyHit93',nnz(E & d==z & z~=0),'earlyFalse93',nnz(E & d~=0 & z==0),...
                    'earlyReverse93',nnz(E & d*z<0)); %#ok<AGROW>
            end
            fprintf('Direction replay #%d n%d %d mHz\n',ef,n,unit)
        end
    end
end
D=struct2table([rows{:}]);assert(height(D)==384);
writetable(D,fullfile(dest,'direction93_development.csv'));
end
