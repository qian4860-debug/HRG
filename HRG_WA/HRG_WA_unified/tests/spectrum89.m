function R=spectrum89(dest)
% 离线复核。联合辨识保留两音，单音法使用 6800 Hz 作为训练，只能用 23800 Hz 公平比较。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
L=readtable(fullfile(dest,'probe89_spectrum.csv'),'TextType','string');rows={};
for id=[13 19 20 36 37 38]
    [p,name]=case89(id,0);key="elec";if p.skewB~=0,key="skew";end
    for hz=[6800 23800]
        q=exp(-2i*pi*hz/p.fs);a=exp(-2*pi*20000/p.fs);
        target=(1-a)*q^(5+p.align)/(1-a*q);
        for ch='AB'
            v=L(L.key==key & L.temp==25 & L.Hz==hz & L.channel==ch,:);
            assert(height(v)==1 && v.holdout==1);
            eq=(p.(['alpha' ch])+q*p.(['beta' ch]))/(1-q*p.repole);
            res=complex(v.realH,v.imagH)*eq*q^p.(['fix' ch])/target;
            train=double(ismember(id,[36 37 38]) && hz==6800);
            rows{end+1}=struct('id',id,'name',string(name),'channel',string(ch),'Hz',hz,...
                'train',train,'error_ppm',1e6*abs(res-1),'phase_urad',1e6*angle(res)); %#ok<AGROW>
        end
    end
end
R=struct2table([rows{:}]);writetable(R,fullfile(dest,'spectrum89.csv'));
end
