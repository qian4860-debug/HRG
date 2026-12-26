function capture93(cache,n,unit,groups,resume)
if nargin<4,groups=7:12;end
if nargin<5,resume=false;end
m=sprintf('WA93_M2_N%d',n);
load_system(which([m '.slx']));done=onCleanup(@()close_system(m,0));
for g=groups
    if g<=10,levels=[0 0;0 1];rates=-1:1;
    else,levels=[0 0;1 0];rates=1;end
    for k=1:size(levels,1)
        ef=levels(k,1);track=levels(k,2);
        for j=rates
            filename=fullfile(cache,sprintf('dual%d_%d_%d_%d_%d_%d.mat',n,unit,g,ef,track,j));
            if resume && isfile(filename),continue;end
            [p,b]=case93(n,unit,g,j);
            [in,z]=input93(m,p,b,ef,track,"clean");
            [r,a]=probe93(sim(in),p,z);
            save(filename,'p','b','r','a','track','ef');
            fprintf('n%d u%d g%d ef%d track%d j%d max %.3g\n',n,unit,g,ef,track,j,max(a.err));
        end
    end
end
end
