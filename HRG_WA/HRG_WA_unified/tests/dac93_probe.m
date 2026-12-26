function dac93_probe(cache,variants)
% Run from the unified tree, with its normal test paths. No change saved to any SLX.
% 24 native runs. Only the active ticks of the two scalar drive monitor pairs are cached.
if nargin < 2, variants = ["round","carry","linear"]; end
if ~isfolder(cache), mkdir(cache); end
for variant = variants
    m = 'WA91_M2_N200';
    if variant == "carry", m = 'WA92_EF_N200'; end
    assert(~bdIsLoaded(m),'Close the original model before adding temporary probes.');
    load_system(which([m '.slx']));
    closer = onCleanup(@()close_system(m,0));
    for ch = 'xy'
        d = [m '/Drive/DAC' ch];
        if variant == "linear"
            delete_line(d,'LSB/1','Nearest/1');
            delete_line(d,'Nearest/1','Code/1');
            delete_block([d '/Nearest']);
            add_line(d,'LSB/1','Code/1','autorouting','on');
        end
        for name = ["LSB","Code"]
            logname = ['dac93' char(name) ch];
            add_block('simulink/Sinks/To Workspace',[d '/' logname],...
                'VariableName',logname,'SaveFormat','Array','MaxDataPoints','inf');
            add_line(d,[char(name) '/1'],[logname '/1'],'autorouting','on');
        end
    end
    for unit = [50 100]
        for id = [49 51 73 75]
            [p,~,b] = case92(200,unit,id);
            p.seedOffset = 63001 + (id>60); b.seed = p.seedOffset;
            assert(p.tempC==25 && p.tempRate==0 && abs(b.omega)==10 && p.frames==3740);
            tic;
            out = sim(input91(m,p,2));
            r = capture91(out,p.frames);
            a = struct;
            for ch = 'xy'
                for name = ["LSB","Code"]
                    x = out.get(['dac93' char(name) ch]);
                    assert(numel(x)==1+p.frame*p.frames && all(isfinite(x(:))));
                    x = reshape(x(1:end-1),p.frame,p.frames);
                    assert(all(x(201:end,:)==0,'all'));
                    a.([char(name) ch]) = x(1:200,:);
                end
            end
            save(fullfile(cache,sprintf('%s_%d_%d.mat',variant,unit,id)),'a','p','r','b','-v6');
            fprintf('%s F%d #%d beta %.4f target max %.1f duration %.2f s\n',...
                variant,unit,id,b.beta,max(abs(a.LSBx(:))),toc);
            clear out x a
        end
    end
    clear closer
end
end
