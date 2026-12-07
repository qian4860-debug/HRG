`timescale 1ns/1ps
// 五电极整机回归。MATLAB仅提供系数和初态，ADC由26状态SV模型实时产生。
// 原10位/14位接口在此实例改成16位/12位。更新换算比例，不回放方向真值。
module tb_drive72;
    reg clk=0, reset_n=0, adc_overrange=0;
    reg signed [15:0] adc_x=0,adc_y=0;
    reg [190:0] config_bus=0;
    reg [1023:0] det=0,drv=0;
    reg signed [63:0] coeff[0:37];
    wire drive,sense,valid,pub,lost,clip,angle_ok;
    wire signed [11:0] dx,dy;
    hrg_five_digital #(.TDM(1),.ADC_BITS(16),.DAC_BITS(12),.USE_DEF12(1)) dut(
        .clk(clk),.reset_n(reset_n),.adc_x(adc_x),.adc_y(adc_y),.adc_overrange(adc_overrange),
        .detect_matrix(det),.drive_matrix(drv),.minimum_energy(coeff[32]),.minimum_linearity(coeff[33]),
        .intrinsic_damping(coeff[34]),.agc_gain(coeff[35]),.quadrature_gain(coeff[36]),.angle_scale(coeff[37]),
        .seed_ticks(32'd0),.seed_command(256'd0),.def12_config(config_bus),
        .drive_on(drive),.sense_on(sense),.sample_valid(valid),.dac_x(dx),.dac_y(dy),.dac_clip(clip),
        .published(pub),.tracking_lost(lost),.angle_valid(angle_ok),.angle(),.ix(),.iy(),.qx(),.qy());
    hrg_five_analog_plant #(.N(26)) plant();
    integer i,j,fh,fo,x,y,rx,ry,cx,cy,tick,sl,events,adc_bad,dac_bad;
    logic on_d,on_s,ov;
    logic signed [31:0] last_x,last_y;
    // 配置时钟与工作时钟共用。保留复位期间的表写入，运行期写口关闭。
    task automatic load_table(input string path,input bit bank,input integer count);
        integer f,k,a,b;
        begin
            f=$fopen(path,"r"); if(!f) $fatal(1,"No table");
            for(k=0;k<count;k=k+1) begin
                if($fscanf(f,"%d %d",a,b)!=2) $fatal(1,"Bad table");
                config_bus[190:160]={1'b1,1'b0,bank,k[11:0],a[15:0]}; #1 clk=1; #1 clk=0;
                config_bus[190:160]={1'b1,1'b1,bank,k[11:0],b[15:0]}; #1 clk=1; #1 clk=0;
            end
            config_bus[190:160]=0;$fclose(f);
        end
    endtask
    initial begin
        plant.read_model("tdm_shared.plant");
        plant.dac_step=1.0/4096.0;plant.adc_step=2.0/65536.0;
        plant.adc_min=-1.0;plant.adc_max=1.0-plant.adc_step;
        fh=$fopen("tdm_shared.cfg","r");
        for(i=0;i<38;i=i+1) if($fscanf(fh,"%d",coeff[i])!=1) $fatal(1,"Bad config");
        $fclose(fh);
        for(i=0;i<16;i=i+1) begin det[64*i+:64]=coeff[i];drv[64*i+:64]=coeff[16+i];end
        fh=$fopen("dynamic.txt","r");
        for(i=0;i<10;i=i+1) begin
            if($fscanf(fh,"%d",j)!=1) $fatal(1,"Bad gain");
            config_bus[16*i+:16]=j[15:0];
        end
        $fclose(fh);
        load_table("rtl_lut_q12.txt",0,4096);
        load_table("taps.txt",1,800);
        fo=$fopen("rtl_trace.txt","w");if(!fo) $fatal(1,"No output");
        #1 reset_n=1; #1;
        events=0;adc_bad=0;dac_bad=0;
        for(tick=0;tick<32000;tick=tick+1) begin
            sl=tick%3200; on_d=drive;on_s=sense;
            if(drive!==(sl<800) || sense!==(sl>=1200 && sl<2800) ||
               valid!==(sl>=2000 && sl<2800)) $fatal(1,"Slot timing");
            plant.acquire(valid,x,y,ov);adc_x=x;adc_y=y;adc_overrange=ov;
            if(ov) adc_bad=adc_bad+1;
            #1;
            rx=dut.raw_x;ry=dut.raw_y;
            cx=dut.g_def12.drive.corr_x;cy=dut.g_def12.drive.corr_y;
            last_x=dut.g_def12.drive.ef.z1_x;last_y=dut.g_def12.drive.ef.z1_y;
            #1 clk=1; #1;
            if($isunknown({dx,dy,lost,clip,pub,angle_ok}) || lost) $fatal(1,"Invalid output at %d",tick);
            if(pub && angle_ok) events=events+1;
            if(clip) dac_bad=dac_bad+1;
            if(!on_d && ({dx,dy,clip}!==25'd0 || last_x!==dut.g_def12.drive.ef.z1_x ||
               last_y!==dut.g_def12.drive.ef.z1_y)) $fatal(1,"Off-state mismatch");
            if(on_d) $fdisplay(fo,"%0d %0d %0d %0d %0d %0d %0d %0d %0d",tick,rx,ry,cx,cy,
                $signed(dx),$signed(dy),dut.g_def12.drive.ef.z1_x,dut.g_def12.drive.ef.z1_y);
            plant.advance(on_d,on_s,$signed(dx),$signed(dy));
            clk=0;#1;
        end
        $fclose(fo);
        if(events<7 || adc_bad || dac_bad) $fatal(1,"events=%d adc=%d dac=%d",events,adc_bad,dac_bad);
        $display("DRIVE72_PASS events=%0d ticks=%0d",events,tick);
        $finish;
    end
endmodule
