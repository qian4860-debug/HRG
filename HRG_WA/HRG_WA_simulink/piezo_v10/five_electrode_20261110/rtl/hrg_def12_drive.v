`timescale 1ns/1ps
// 第72号整机输出接口。slot为沿前时隙，0..799驱动，800锁存上拍的有符号末码。
// cfg[159:0]从低到高依次为双轴gamma升、gamma降、逆升、逆降、毛刺，各对X在低16位。
// cfg[190:160]={写使能,轴,表号,地址[11:0],数据[15:0]}。表0为静态INL，表1为Q24残留响应。
// 运行前保持reset_n=0并完整写入两轴静态表和800拍响应表。写零响应可旁路跨窗校正。
module hrg_def12_drive(
    input clk,reset_n,drive_on,
    input [11:0] slot,
    input signed [63:0] raw_x,raw_y,
    input [190:0] cfg,
    output signed [11:0] dac_x,dac_y,
    output clip
);
    wire we=!reset_n && cfg[190];
    wire ch=cfg[189],table_sel=cfg[188];
    wire [11:0] addr=cfg[187:176];
    wire signed [15:0] data=cfg[175:160];
    reg signed [15:0] tx [0:799];
    reg signed [15:0] ty [0:799];
    reg signed [11:0] px,py;
    always @(posedge clk) begin
        if (we && table_sel && addr<800) begin
            if(ch) ty[addr[9:0]]<=data;
            else tx[addr[9:0]]<=data;
        end
    end
    // 关断首拍采样的是上一沿锁存的末码，保持至下一帧结束。复位清除历史。
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin px<=0; py<=0; end
        else if (slot==800) begin px<=dac_x; py<=dac_y; end
    end
    wire [9:0] idx=slot<800 ? slot[9:0] : 10'd0;
    wire signed [27:0] mx=px*$signed(tx[idx]);
    wire signed [27:0] my=py*$signed(ty[idx]);
    wire signed [31:0] corr_x=($signed(mx)+32'sd2048) >>> 12;
    wire signed [31:0] corr_y=($signed(my)+32'sd2048) >>> 12;
    // 先在64位域拦截越轨，再缩窄到Q24，保护状态寄存器并保留当拍越轨标志。
    function signed [31:0] limit;
        input signed [63:0] v;
        begin
            if (v < -64'sd8388608) limit=-32'sd8388608;
            else if(v > 64'sd8384512) limit=32'sd8384512;
            else limit=v[31:0];
        end
    endfunction
    wire signed [31:0] vx=limit(raw_x)-corr_x;
    wire signed [31:0] vy=limit(raw_y)-corr_y;
    reg raw_clip;
    always @(posedge clk or negedge reset_n)
        if(!reset_n) raw_clip<=0;
        else raw_clip<=drive_on && (raw_x!=limit(raw_x) || raw_y!=limit(raw_y));
    wire qclip;
    assign clip=raw_clip || qclip;
    hrg_dac_def12_q12 ef(
        .clk(clk),.reset_n(reset_n),.drive_on(drive_on),.raw_x_q24(vx),.raw_y_q24(vy),
        .cal_en(1'b1),.dyn_en(1'b1),.glitch_cal_en(1'b1),
        .gamma_rise_x_q12(cfg[15:0]),.gamma_rise_y_q12(cfg[31:16]),
        .gamma_fall_x_q12(cfg[47:32]),.gamma_fall_y_q12(cfg[63:48]),
        .ginv_rise_x_q12(cfg[79:64]),.ginv_rise_y_q12(cfg[95:80]),
        .ginv_fall_x_q12(cfg[111:96]),.ginv_fall_y_q12(cfg[127:112]),
        .glitch_x_q12(cfg[143:128]),.glitch_y_q12(cfg[159:144]),
        .lut_we(we && !table_sel),.lut_ch(ch),.lut_addr(addr),.lut_wdata(data),
        .dac_x(dac_x),.dac_y(dac_y),.dac_clip(qclip),.dbg_z1_x(),.dbg_z1_y());
endmodule
