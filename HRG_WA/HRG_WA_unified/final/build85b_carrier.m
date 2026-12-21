function build85b_carrier(u,modes)
% 在冻结的85号载波图副本内接入标量导频通道，四路校正值同时送控制和读出。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,u=root;end
if nargin<2,modes=1:3;end
keys={'Continuous','TDM_NonMux','TDM_Mux'};
p=carrier85_params();
for j=modes
    src=['WA85_' keys{j}];m=['WA85B_' keys{j}];
    assert(~bdIsLoaded(m) && ~bdIsLoaded(src));
    load_system(fullfile(u,'final',[src '.slx']));
    save_system(src,fullfile(root,'final',[m '.slx']));
    c=onCleanup(@()close_system(m,0));
    g=plant83Graph(m);g.sub('CV_Pilot',@cv86_pilot,p);
    pins={'ix','iy','qx','qy'};names={'cvGain','cvLag','cvValid'};
    set_param([m '/CV_Pilot'],'Position',[1850 230 2050 560]);
    for k=1:4
        old=['Demod/' num2str(k)];sink=['ColdStartup_PRL/' num2str(k)];
        delete_line(m,old,sink);delete_line(m,old,[pins{k} '/1']);
        g.wire(['CV_Pilot/' num2str(k)],'ColdStartup_PRL',k);
        g.wire(['CV_Pilot/' num2str(k)],pins{k});
    end
    g.link('CV_Pilot','Demod/1','Demod/2','Demod/3','Demod/4','Witness/5');
    for k=1:3
        g.block('Outport',names{k},'Port',num2str(18+k),'PortDimensions','1');
        g.wire(['CV_Pilot/' num2str(4+k)],names{k});
    end
    set_param([m '/ColdStartup_PRL'],'Position',[1820 805 2040 1110]);
    h=get_param([m '/CV_Pilot'],'PortHandles');outs=[pins names];
    for k=1:7
        pos=get_param(h.Outport(k),'Position');
        set_param([m '/' outs{k}],'Position',[pos(1)+116 pos(2)-7 pos(1)+152 pos(2)+7]);
    end
    for k={'E','s3','az','phi2','lead'}
        ph=get_param([m '/' k{1}],'PortHandles');from=get_param(get_param(ph.Inport,'Line'),'SrcPortHandle');
        pos=get_param(from,'Position');set_param([m '/' k{1}],'Position',[pos(1)-172 pos(2)-7 pos(1)-136 pos(2)+7]);
    end
    Simulink.BlockDiagram.routeLine(find_system(m,'SearchDepth',1,'FindAll','on','Type','Line'));
    set_param(m,'ZoomFactor','FitSystem');set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));clear c
end
end
