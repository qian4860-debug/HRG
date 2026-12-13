function cfg=wa_pack(p)
% 兼容旧配置入口，只返回经核验的具名参数。模型工作区由 wa_values 分字段初始化。
wa_validate_parameters(p);
cfg=p;
end
