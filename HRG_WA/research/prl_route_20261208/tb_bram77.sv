`timescale 1ns/1ps
// 以原异步核为逐样本独立对照。两套时钟只在本测试台手动推进，无跨时钟硬件假设。
module tb_bram77;
    reg clk=0,slow=0,reset_n=1,drive_on=0,sample_valid=0,cal_en=1,dyn_en=1,glitch_cal_en=1;
    reg signed [31:0] raw_x_q24=0,raw_y_q24=0;
    reg lut_we=0,lut_ch=0;
    reg [11:0] lut_addr;
    reg signed [15:0] lut_wdata;
    wire sample_done,sample_ready;
    wire signed [11:0] x,y,x0,y0;
    wire signed [31:0] zx,zy,zx0,zy0;
    wire clip,clip0;
    wire signed [15:0] gamma_rise_x_q12=403,gamma_fall_x_q12=488,ginv_rise_x_q12=447,ginv_fall_x_q12=554,glitch_x_q12=599;
    wire signed [15:0] gamma_rise_y_q12=532,gamma_fall_y_q12=358,ginv_rise_y_q12=612,ginv_fall_y_q12=392,glitch_y_q12=-493;
    hrg_dac_def12_q12 gold(.clk(slow),.dac_x(x0),.dac_y(y0),.dac_clip(clip0),.dbg_z1_x(zx0),.dbg_z1_y(zy0),.*);
    hrg_dac_def12_bram dut(.dac_x(x),.dac_y(y),.dac_clip(clip),.dbg_z1_x(zx),.dbg_z1_y(zy),.*);
    integer i,j,fd,l,r,count=0,clips=0,active=0,rc,tag,ax,ay,cx,cy,ex,ey,sx,sy;
    reg [31:0] seed=32'h77123456;
    task tick(input bit refedge);
        begin #2;clk=1;slow=refedge;#2;clk=0;slow=0;#2;end
    endtask
    task check_one;
        begin
            if (sample_ready!==1) $fatal(1,"unexpected busy");
            sample_valid=1;tick(0);sample_valid=0;
            if (sample_done!==0 || sample_ready!==0) $fatal(1,"bad issue");
            tick(0);if(sample_done!==0 || sample_ready!==0) $fatal(1,"bad read");
            tick(1);
            if (sample_done!==1 || sample_ready!==1 || ^{x,y,zx,zy,clip}===1'bx ||
                {x,y,zx,zy,clip}!=={x0,y0,zx0,zy0,clip0}) $fatal(1,"mismatch at %d",count);
            count=count+1;clips=clips+clip;active=active+drive_on;
        end
    endtask
    initial begin
        #1;reset_n=0;lut_we=1;
        // 独立装入两路完整4096项标定表。用原始整数文件再次约束前十帧的码和反馈状态。
        fd=$fopen("rtl_lut_q12.txt","r");if(!fd)$fatal(1,"LUT missing");
        for(i=0;i<4096;i=i+1) begin
            if($fscanf(fd,"%d %d",l,r)!=2)$fatal(1,"bad LUT");
            lut_addr=i;lut_ch=0;lut_wdata=l;tick(1);lut_ch=1;lut_wdata=r;tick(1);
        end
        $fclose(fd);lut_we=0;reset_n=1;#2;
        fd=$fopen("drive72_active.txt","r");if(!fd)$fatal(1,"trace missing");
        for(i=0;i<32000;i=i+1) begin
            drive_on=(i%3200)<800;
            if(drive_on) begin
                rc=$fscanf(fd,"%d %d %d %d %d %d %d %d %d",tag,ax,ay,cx,cy,ex,ey,sx,sy);
                if(rc!=9 || tag!=i)$fatal(1,"trace order");
                raw_x_q24=ax-cx;raw_y_q24=ay-cy;
            end
            check_one();
            if(drive_on && ($signed(x)!=ex || $signed(y)!=ey || zx!=sx || zy!=sy)) $fatal(1,"trace mismatch %d",i);
        end
        $fclose(fd);
        // 在两次同步读之间和提交前打断，再验证首拍、随机空窗、满幅削顶及全部模式。
        for(j=1;j<=2;j=j+1) begin
            drive_on=1;sample_valid=1;tick(0);sample_valid=0;if(j==2)tick(0);
            reset_n=0;tick(1);
            if({x,y,zx,zy,clip,sample_done}!==0)$fatal(1,"reset");
            reset_n=1;#1;check_one();
        end
        for(i=0;i<8192;i=i+1) begin
            {cal_en,dyn_en,glitch_cal_en}=i[12:10];
            seed=seed*1664525+1013904223;raw_x_q24=$signed(seed)>>>7;drive_on=seed[4:2]!=0;
            seed=seed*1664525+1013904223;raw_y_q24=$signed(seed)>>>7;
            if(i%31==0) begin tick(0);if(sample_done!==0 || sample_ready!==1)$fatal(1,"idle");end
            check_one();
        end
        if(count!=40194 || clips==0)$fatal(1,"coverage");
        $display("BRAM77_PASS samples=%0d active=%0d clips=%0d aborts=2 modes=8",count,active,clips);
        $finish;
    end
endmodule
