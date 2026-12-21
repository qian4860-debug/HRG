function v=pilot86cm_code(header)
% 29 级幅度及交替符号。只用独立采样脉冲更新本地期望码。
i=cumsum(double(header(:)));v=(.07+.004*mod(11*i,29)).*(2*mod(i,2)-1);
end
