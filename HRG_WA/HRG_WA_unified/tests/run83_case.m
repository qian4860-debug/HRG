function out=run83_case(s,p,method)
% 离线测试桥。只解包 11 个标量时间序列及静态标定参数，不把评分标签送入计算。
args={s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq,...
    s.refT0,s.refT1,s.sourceStatus,s.cal};
switch method
    case {'native','matlab'}
        fn=@split83_estimate;
        if strcmp(method,'native'), fn=@sim83_readout; end
        names=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid ' ...
            'gapLatched anglePublished directionPublished accepted pair edge code weak ' ...
            'evidence margin refNow precision allowed deltaRef']);
        signals=cell(size(names)); [signals{:}]=fn(args{:},p);
        out=cell2struct(signals,names,2);
    case {'v81_pub','v81_iq','v82'}
        fn=@split81_estimate; if strcmp(method,'v82'), fn=@split82_estimate; end
        args{12}.preferIQ=double(strcmp(method,'v81_iq'));
        [out.held,out.ready,~,~,out.corrAng,~,out.refIso,~,~,~,out.rate80,out.rate480,~,out.refUse,...
            ~,out.accepted,~,out.angleValid,out.dirValid,out.gapLatched,out.anglePublished,...
            out.directionPublished]=fn(args{:});
    otherwise, error('未知对照臂');
end
end
