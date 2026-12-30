function run95_pipe(cache,part)
% 按编号分批运行非理想转换器、动态与全温工况，原始缓存置于工程外。
% #95 B,D. Part 1:4 blind and differential, 5:6 dynamic, 7:8 thermal.
if nargin<2,part=1:8;end
m='WA95_MypipeCIC_M2_N200';load_system(m);cl=onCleanup(@()close_system(m,0));
if ~isfolder(cache),mkdir(cache);end
for k=part
    assert(ismember(k,1:8));chip=2217;unit=50+50*mod(k-1,2);
    if k<=4
        if k>2,chip=2255;end
        for g=[1 6 7 8 9]
            for j=-1:1
                [p,b]=case93(200,unit,g,j);run(p,b,chip,2,sprintf('B%d_g%d_j%d',k,g,j));
            end
        end
    elseif k<=6
        for g=11:12
            for dm=[0 2]
                [p,b]=case93(200,unit,g,1);run(p,b,chip,dm,sprintf('B%d_g%d_dm%d',k,g,dm));
            end
        end
    else
        for slope=[-20 -10 10 20]
            [p,b]=case93(200,50,1,0);p.Q=30000-6000*(k==8);
            p.tempC=-40+125*(slope<0);p.tempRate=slope;b.rate=slope;
            p.frames=round(125/abs(slope)*1700);
            run(p,b,chip,2,sprintf('D%d_T%d',k,slope));
        end
    end
end
    function run(p,b,chip,dm,name)
        path=fullfile(cache,[name '.mat']);
        if isfile(path)
            x=load(path,'p','b','chip','dm');assert(isequaln(x.p,p)&&isequaln(x.b,b)&&x.chip==chip&&x.dm==dm);
            return
        end
        tm=tic;[r,mp]=capture94(sim(input95_pipe(m,p,b,chip,dm)),p.frames);
        tmp=[path '.tmp.mat'];save(tmp,'r','mp','p','b','chip','dm');movefile(tmp,path);
        fprintf('%s %d frames in %.1fs\n',name,p.frames,toc(tm));
    end
end
