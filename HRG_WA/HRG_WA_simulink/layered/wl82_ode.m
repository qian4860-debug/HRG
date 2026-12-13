function v=wl82_ode(u,c)
% 仅用于编译遗留模型的中间拓扑。最终 SLX 内对应 10 个标量输入和 4 个标量输出。
[a,b,d,e]=wa_plant_rhs(u(1),u(2),u(3),u(4),u(5),u(6),u(7),u(8),u(9),u(10),c.head);
v=[a;b;d;e];
end
