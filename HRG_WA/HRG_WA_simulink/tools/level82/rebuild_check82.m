function results=rebuild_check82(root,folder)
% 逐一从各版入口构造标量模型，验证输出宽度与历史脚本所读列数。请在临时副本运行。
prev=path;restore=onCleanup(@()path(prev));
addpath(root);
for sub={'layered','literature_v7','literature_v8_research','literature_zotero_research','identifiability_v9'}
    addpath(fullfile(root,sub{1}));
end
if ~isfolder(folder),mkdir(folder);end
results=struct;
for whichCase={'v2','v7','v8env','v8','zotero','v9','bias','v5env'}
 key=whichCase{1};m='';
 try
    output='tap_navigation';width=4;duration='.0001';
    switch key
     case 'v2'
        c=wl_config(2);m=wl_build(c,false);
     case 'v7'
        c=w7_config();m=w7_build(c,false);
     case 'v8env'
        c=w8_config();c.noiseEnable=false;m=w8_build(c,'envelope',false);
        duration='.01';output='tap_iq';
     case 'v8'
        c=w8_config();m=w8_build(c,'carrier',false);
     case 'zotero'
        source=fullfile(root,'literature_v8_research','models','hrg_wa_v8_carrier_2.slx');
        load_system(source);
        c=getVariable(get_param('hrg_wa_v8_carrier_2','ModelWorkspace'),'v8_saved_configuration');
        close_system('hrg_wa_v8_carrier_2',0);m=wz_build(c,false);
     case 'v9'
        p=w9_setup();m=w9_build_envelope(p,inv(p.sense_matrix),1,p.envelope_step_s,false);
        duration='.01';output='tap_truth';width=2;
     case 'bias'
        p=w9_setup();m=w9_build_bias(p,'reference',p.reference_bias_v,1e-6,false);
        output='tap_q';width=2;
     case 'v5env'
        c=wl_config(5);m=wl_build_envelope(c);duration='.01';
    end
    b=find_system(m,'Type','Block');feval(m,[],[],[],'compile');
    stop=onCleanup(@()feval(m,[],[],[],'term'));
    for k=1:numel(b)
        w=get_param(b{k},'CompiledPortWidths');assert(all([w.Inport(:);w.Outport(:)]==1),b{k});
    end
    clear stop
    o=wl82_sim(m,'StopTime',duration);d=o.get(output);
    assert(size(d.Data,2)==width,'列数与预期不符 %s',output);
    results.(key)=struct('passed',true,'log',output,'width',width,'samples',numel(d.Time));
    disp([key ' PASS']);
 catch err
    clear stop
    results.(key)=struct('passed',false,'message',getReport(err,'extended','hyperlinks','off'));disp([key ' FAIL']);
 end
 if ~isempty(m)&&bdIsLoaded(m),close_system(m,0);end
 f=fopen(fullfile(folder,'rebuild.json'),'w','n','UTF-8');
 fprintf(f,'%s\n',jsonencode(results,'PrettyPrint',true));fclose(f);
end
assert(all(structfun(@(e)e.passed,results)),'有构建项未通过');
end
