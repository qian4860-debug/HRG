function mypipe_check_digits(d,levels)
% 同时约束浮点重构和定点查表的输入域。实际合法地址可少于 2^bits。
validateattributes(d,{'numeric'},{'2d','real','finite','nonempty','integer'});
assert(size(d,2)==numel(levels) && all(all(double(d)>=0 & double(d)<levels(:)')), ...
    'mypipe:StageAddress','级码列数或自然序号不在该工程的码表范围内。');
end
