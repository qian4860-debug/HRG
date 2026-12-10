`timescale 1ns/1ps
// 第76号面向 FPGA/ASIC 上板收敛的多拍串行 FSM 分时五电极数字核 (hrg_five_tdm_core.v)。
// 设计目标与硬件约束：
//   1. 保留历史冻结基准 hrg_five_digital.v 不动，本模块专用于 TDM=1, ADC16, DAC12, USE_DEF12=1；
//   2. 充分利用帧尾 396 个空闲时钟 (slot 2804..3199)，将原单拍 64 位组合逻辑彻底重构为多拍串行状态机：
//      - 1 个 40x40 共享 Q24 乘法器（对称四舍五入，与 hrg_five_math.vh mulq 逐比特一致）；
//      - 1 个 44 拍串行恢复开方器（与 sqrtq 逐比特一致）；
//      - 1 个 25 拍串行 CORDIC 引擎（复用完成 atan2q 与 sincosq，逐比特一致）；
//      - 1 个 25 拍串行恢复除法器（|p0|,|p1|<=pnorm，与 divq 逐比特一致）；
//      - 4 个 32x26 前段调制/解调共享乘法器（drive 窗 0..799 与 sense 窗 2005..2804 时分复用）；
//      - 同步 BRAM 预读跨帧末码响应表 tx/ty[0:799]（零 LUTRAM，零延迟偏移）。
//   3. 内建首因闭环群时延相位率前馈 PRL（prl_en=1, k_lead_q24 = round(1369.97/6400 * 2^24) = 3591294，
//      1 阶纯移位 IIR alpha=1/64 零额外乘法器）；prl_en=0 时与 hrg_five_digital.v 逐拍 0 比特差！
module hrg_five_tdm_core #(
    parameter integer ADC_BITS    = 16,
    parameter integer DAC_BITS    = 12,
    parameter integer ADC_LATENCY = 5
) (
    input  wire                        clk,
    input  wire                        reset_n,
    input  wire signed [ADC_BITS-1:0]  adc_x,
    input  wire signed [ADC_BITS-1:0]  adc_y,
    input  wire                        adc_overrange,
    // Q24 标定矩阵与控制参数（按行展开，接口与 hrg_five_digital 完全兼容）
    input  wire [1023:0]               detect_matrix,
    input  wire [1023:0]               drive_matrix,
    input  wire signed [63:0]          minimum_energy,
    input  wire signed [63:0]          minimum_linearity,
    input  wire signed [63:0]          intrinsic_damping,
    input  wire signed [63:0]          agc_gain,
    input  wire signed [63:0]          quadrature_gain,
    input  wire signed [63:0]          angle_scale,
    input  wire [31:0]                 seed_ticks,
    input  wire [255:0]                seed_command,
    input  wire [190:0]                def12_config,
    // 第76号首因闭环群时延相位率前馈 (PRL) 配置
    input  wire                        prl_en,
    input  wire signed [31:0]          k_lead_q24,
    // 物理开关与 DAC 输出
    output wire                        drive_on,
    output wire                        sense_on,
    output wire                        sample_valid,
    output wire signed [DAC_BITS-1:0]  dac_x,
    output wire signed [DAC_BITS-1:0]  dac_y,
    output wire                        dac_clip,
    // 逐帧发布与观测量输出
    output reg                         published,
    output reg                         angle_valid,
    output reg                         tracking_lost,
    output reg  signed [63:0]          angle,
    output reg  signed [63:0]          ix,
    output reg  signed [63:0]          iy,
    output reg  signed [63:0]          qx,
    output reg  signed [63:0]          qy,
    // 诊断输出（供整机 xsim 0 差核对）
    output wire signed [31:0]          dbg_raw_x,
    output wire signed [31:0]          dbg_raw_y,
    output wire signed [31:0]          dbg_corr_x,
    output wire signed [31:0]          dbg_corr_y,
    output wire signed [31:0]          dbg_z1_x,
    output wire signed [31:0]          dbg_z1_y,
    output reg  signed [31:0]          dbg_phi_lead_q24,
    output wire signed [31:0]          dph2_filt_q24
);
    localparam integer SAMPLES     = 800;
    localparam integer FRAME       = 3200;
    localparam integer SENSE_START = 1200;
    localparam integer VALID_START = 2000;
    localparam integer VALID_END   = 2800;
    localparam integer FIFO_DEPTH  = (ADC_LATENCY > 0) ? ADC_LATENCY : 1;

    localparam signed [39:0] UNITY_Q24   = 40'sd16777216;
    localparam signed [39:0] PI_Q24      = 40'sd52707179;
    localparam signed [39:0] TWOPI_Q24   = 40'sd105414357;
    localparam signed [39:0] CORDIC_K    = 40'sd10188014;
    localparam signed [39:0] RECIP_25    = 40'sh028f5c28f6; // ceil(2^38 / 25), (|ai|>>4)*RECIP_25>>38 == |ai|/400 (|ai|<2^38 零差)

    // =========================================================================
    // 1. 1/4 周期 800 点载波 ROM 与 CORDIC 角度 ROM（与 hrg_five_math.vh 逐比特一致）
    // =========================================================================
    function signed [25:0] quarter_sine26;
        input [7:0] index;
        begin
            case (index)
                8'd0: quarter_sine26 = 26'sd0;         8'd1: quarter_sine26 = 26'sd131767;
                8'd2: quarter_sine26 = 26'sd263525;    8'd3: quarter_sine26 = 26'sd395267;
                8'd4: quarter_sine26 = 26'sd526985;    8'd5: quarter_sine26 = 26'sd658670;
                8'd6: quarter_sine26 = 26'sd790315;    8'd7: quarter_sine26 = 26'sd921911;
                8'd8: quarter_sine26 = 26'sd1053450;   8'd9: quarter_sine26 = 26'sd1184924;
                8'd10: quarter_sine26 = 26'sd1316325;  8'd11: quarter_sine26 = 26'sd1447645;
                8'd12: quarter_sine26 = 26'sd1578875;  8'd13: quarter_sine26 = 26'sd1710009;
                8'd14: quarter_sine26 = 26'sd1841036;  8'd15: quarter_sine26 = 26'sd1971950;
                8'd16: quarter_sine26 = 26'sd2102743;  8'd17: quarter_sine26 = 26'sd2233405;
                8'd18: quarter_sine26 = 26'sd2363930;  8'd19: quarter_sine26 = 26'sd2494310;
                8'd20: quarter_sine26 = 26'sd2624535;  8'd21: quarter_sine26 = 26'sd2754598;
                8'd22: quarter_sine26 = 26'sd2884492;  8'd23: quarter_sine26 = 26'sd3014207;
                8'd24: quarter_sine26 = 26'sd3143737;  8'd25: quarter_sine26 = 26'sd3273072;
                8'd26: quarter_sine26 = 26'sd3402206;  8'd27: quarter_sine26 = 26'sd3531130;
                8'd28: quarter_sine26 = 26'sd3659836;  8'd29: quarter_sine26 = 26'sd3788317;
                8'd30: quarter_sine26 = 26'sd3916563;  8'd31: quarter_sine26 = 26'sd4044568;
                8'd32: quarter_sine26 = 26'sd4172324;  8'd33: quarter_sine26 = 26'sd4299822;
                8'd34: quarter_sine26 = 26'sd4427055;  8'd35: quarter_sine26 = 26'sd4554015;
                8'd36: quarter_sine26 = 26'sd4680694;  8'd37: quarter_sine26 = 26'sd4807084;
                8'd38: quarter_sine26 = 26'sd4933178;  8'd39: quarter_sine26 = 26'sd5058967;
                8'd40: quarter_sine26 = 26'sd5184445;  8'd41: quarter_sine26 = 26'sd5309602;
                8'd42: quarter_sine26 = 26'sd5434432;  8'd43: quarter_sine26 = 26'sd5558927;
                8'd44: quarter_sine26 = 26'sd5683079;  8'd45: quarter_sine26 = 26'sd5806881;
                8'd46: quarter_sine26 = 26'sd5930324;  8'd47: quarter_sine26 = 26'sd6053401;
                8'd48: quarter_sine26 = 26'sd6176105;  8'd49: quarter_sine26 = 26'sd6298428;
                8'd50: quarter_sine26 = 26'sd6420363;  8'd51: quarter_sine26 = 26'sd6541901;
                8'd52: quarter_sine26 = 26'sd6663036;  8'd53: quarter_sine26 = 26'sd6783760;
                8'd54: quarter_sine26 = 26'sd6904065;  8'd55: quarter_sine26 = 26'sd7023945;
                8'd56: quarter_sine26 = 26'sd7143391;  8'd57: quarter_sine26 = 26'sd7262397;
                8'd58: quarter_sine26 = 26'sd7380954;  8'd59: quarter_sine26 = 26'sd7499057;
                8'd60: quarter_sine26 = 26'sd7616697;  8'd61: quarter_sine26 = 26'sd7733867;
                8'd62: quarter_sine26 = 26'sd7850560;  8'd63: quarter_sine26 = 26'sd7966768;
                8'd64: quarter_sine26 = 26'sd8082485;  8'd65: quarter_sine26 = 26'sd8197704;
                8'd66: quarter_sine26 = 26'sd8312417;  8'd67: quarter_sine26 = 26'sd8426617;
                8'd68: quarter_sine26 = 26'sd8540298;  8'd69: quarter_sine26 = 26'sd8653451;
                8'd70: quarter_sine26 = 26'sd8766071;  8'd71: quarter_sine26 = 26'sd8878150;
                8'd72: quarter_sine26 = 26'sd8989682;  8'd73: quarter_sine26 = 26'sd9100659;
                8'd74: quarter_sine26 = 26'sd9211074;  8'd75: quarter_sine26 = 26'sd9320922;
                8'd76: quarter_sine26 = 26'sd9430194;  8'd77: quarter_sine26 = 26'sd9538885;
                8'd78: quarter_sine26 = 26'sd9646987;  8'd79: quarter_sine26 = 26'sd9754495;
                8'd80: quarter_sine26 = 26'sd9861400;  8'd81: quarter_sine26 = 26'sd9967697;
                8'd82: quarter_sine26 = 26'sd10073380; 8'd83: quarter_sine26 = 26'sd10178441;
                8'd84: quarter_sine26 = 26'sd10282874; 8'd85: quarter_sine26 = 26'sd10386673;
                8'd86: quarter_sine26 = 26'sd10489831; 8'd87: quarter_sine26 = 26'sd10592342;
                8'd88: quarter_sine26 = 26'sd10694200; 8'd89: quarter_sine26 = 26'sd10795398;
                8'd90: quarter_sine26 = 26'sd10895930; 8'd91: quarter_sine26 = 26'sd10995790;
                8'd92: quarter_sine26 = 26'sd11094972; 8'd93: quarter_sine26 = 26'sd11193469;
                8'd94: quarter_sine26 = 26'sd11291276; 8'd95: quarter_sine26 = 26'sd11388387;
                8'd96: quarter_sine26 = 26'sd11484795; 8'd97: quarter_sine26 = 26'sd11580494;
                8'd98: quarter_sine26 = 26'sd11675479; 8'd99: quarter_sine26 = 26'sd11769744;
                8'd100: quarter_sine26 = 26'sd11863283; 8'd101: quarter_sine26 = 26'sd11956090;
                8'd102: quarter_sine26 = 26'sd12048160; 8'd103: quarter_sine26 = 26'sd12139486;
                8'd104: quarter_sine26 = 26'sd12230064; 8'd105: quarter_sine26 = 26'sd12319887;
                8'd106: quarter_sine26 = 26'sd12408951; 8'd107: quarter_sine26 = 26'sd12497248;
                8'd108: quarter_sine26 = 26'sd12584775; 8'd109: quarter_sine26 = 26'sd12671526;
                8'd110: quarter_sine26 = 26'sd12757495; 8'd111: quarter_sine26 = 26'sd12842677;
                8'd112: quarter_sine26 = 26'sd12927067; 8'd113: quarter_sine26 = 26'sd13010660;
                8'd114: quarter_sine26 = 26'sd13093450; 8'd115: quarter_sine26 = 26'sd13175432;
                8'd116: quarter_sine26 = 26'sd13256601; 8'd117: quarter_sine26 = 26'sd13336953;
                8'd118: quarter_sine26 = 26'sd13416482; 8'd119: quarter_sine26 = 26'sd13495184;
                8'd120: quarter_sine26 = 26'sd13573053; 8'd121: quarter_sine26 = 26'sd13650085;
                8'd122: quarter_sine26 = 26'sd13726275; 8'd123: quarter_sine26 = 26'sd13801618;
                8'd124: quarter_sine26 = 26'sd13876109; 8'd125: quarter_sine26 = 26'sd13949745;
                8'd126: quarter_sine26 = 26'sd14022521; 8'd127: quarter_sine26 = 26'sd14094431;
                8'd128: quarter_sine26 = 26'sd14165472; 8'd129: quarter_sine26 = 26'sd14235639;
                8'd130: quarter_sine26 = 26'sd14304928; 8'd131: quarter_sine26 = 26'sd14373335;
                8'd132: quarter_sine26 = 26'sd14440855; 8'd133: quarter_sine26 = 26'sd14507484;
                8'd134: quarter_sine26 = 26'sd14573219; 8'd135: quarter_sine26 = 26'sd14638054;
                8'd136: quarter_sine26 = 26'sd14701986; 8'd137: quarter_sine26 = 26'sd14765012;
                8'd138: quarter_sine26 = 26'sd14827127; 8'd139: quarter_sine26 = 26'sd14888327;
                8'd140: quarter_sine26 = 26'sd14948609; 8'd141: quarter_sine26 = 26'sd15007969;
                8'd142: quarter_sine26 = 26'sd15066403; 8'd143: quarter_sine26 = 26'sd15123907;
                8'd144: quarter_sine26 = 26'sd15180479; 8'd145: quarter_sine26 = 26'sd15236114;
                8'd146: quarter_sine26 = 26'sd15290810; 8'd147: quarter_sine26 = 26'sd15344562;
                8'd148: quarter_sine26 = 26'sd15397368; 8'd149: quarter_sine26 = 26'sd15449224;
                8'd150: quarter_sine26 = 26'sd15500126; 8'd151: quarter_sine26 = 26'sd15550073;
                8'd152: quarter_sine26 = 26'sd15599061; 8'd153: quarter_sine26 = 26'sd15647086;
                8'd154: quarter_sine26 = 26'sd15694147; 8'd155: quarter_sine26 = 26'sd15740239;
                8'd156: quarter_sine26 = 26'sd15785360; 8'd157: quarter_sine26 = 26'sd15829507;
                8'd158: quarter_sine26 = 26'sd15872678; 8'd159: quarter_sine26 = 26'sd15914870;
                8'd160: quarter_sine26 = 26'sd15956081; 8'd161: quarter_sine26 = 26'sd15996307;
                8'd162: quarter_sine26 = 26'sd16035546; 8'd163: quarter_sine26 = 26'sd16073796;
                8'd164: quarter_sine26 = 26'sd16111055; 8'd165: quarter_sine26 = 26'sd16147319;
                8'd166: quarter_sine26 = 26'sd16182588; 8'd167: quarter_sine26 = 26'sd16216859;
                8'd168: quarter_sine26 = 26'sd16250129; 8'd169: quarter_sine26 = 26'sd16282397;
                8'd170: quarter_sine26 = 26'sd16313660; 8'd171: quarter_sine26 = 26'sd16343917;
                8'd172: quarter_sine26 = 26'sd16373166; 8'd173: quarter_sine26 = 26'sd16401405;
                8'd174: quarter_sine26 = 26'sd16428633; 8'd175: quarter_sine26 = 26'sd16454846;
                8'd176: quarter_sine26 = 26'sd16480045; 8'd177: quarter_sine26 = 26'sd16504228;
                8'd178: quarter_sine26 = 26'sd16527392; 8'd179: quarter_sine26 = 26'sd16549537;
                8'd180: quarter_sine26 = 26'sd16570661; 8'd181: quarter_sine26 = 26'sd16590762;
                8'd182: quarter_sine26 = 26'sd16609841; 8'd183: quarter_sine26 = 26'sd16627895;
                8'd184: quarter_sine26 = 26'sd16644923; 8'd185: quarter_sine26 = 26'sd16660924;
                8'd186: quarter_sine26 = 26'sd16675898; 8'd187: quarter_sine26 = 26'sd16689843;
                8'd188: quarter_sine26 = 26'sd16702758; 8'd189: quarter_sine26 = 26'sd16714643;
                8'd190: quarter_sine26 = 26'sd16725497; 8'd191: quarter_sine26 = 26'sd16735320;
                8'd192: quarter_sine26 = 26'sd16744110; 8'd193: quarter_sine26 = 26'sd16751867;
                8'd194: quarter_sine26 = 26'sd16758591; 8'd195: quarter_sine26 = 26'sd16764281;
                8'd196: quarter_sine26 = 26'sd16768937; 8'd197: quarter_sine26 = 26'sd16772559;
                8'd198: quarter_sine26 = 26'sd16775146; 8'd199: quarter_sine26 = 26'sd16776699;
                8'd200: quarter_sine26 = 26'sd16777216;
                default: quarter_sine26 = 26'sd0;
            endcase
        end
    endfunction

    function signed [25:0] carrier_sine26;
        input [9:0] ph_in;
        begin
            if      (ph_in < 10'd200) carrier_sine26 =  quarter_sine26(ph_in[7:0]);
            else if (ph_in < 10'd400) carrier_sine26 =  quarter_sine26(10'd400 - ph_in);
            else if (ph_in < 10'd600) carrier_sine26 = -quarter_sine26(ph_in - 10'd400);
            else                      carrier_sine26 = -quarter_sine26(10'd800 - ph_in);
        end
    endfunction

    function signed [39:0] cordic_ang;
        input [4:0] idx;
        begin
            case (idx)
                5'd0:  cordic_ang = 40'sd13176795; 5'd1:  cordic_ang = 40'sd7778716;
                5'd2:  cordic_ang = 40'sd4110060;  5'd3:  cordic_ang = 40'sd2086331;
                5'd4:  cordic_ang = 40'sd1047214;  5'd5:  cordic_ang = 40'sd524117;
                5'd6:  cordic_ang = 40'sd262123;   5'd7:  cordic_ang = 40'sd131069;
                5'd8:  cordic_ang = 40'sd65536;    5'd9:  cordic_ang = 40'sd32768;
                5'd10: cordic_ang = 40'sd16384;    5'd11: cordic_ang = 40'sd8192;
                5'd12: cordic_ang = 40'sd4096;     5'd13: cordic_ang = 40'sd2048;
                5'd14: cordic_ang = 40'sd1024;     5'd15: cordic_ang = 40'sd512;
                5'd16: cordic_ang = 40'sd256;      5'd17: cordic_ang = 40'sd128;
                5'd18: cordic_ang = 40'sd64;       5'd19: cordic_ang = 40'sd32;
                5'd20: cordic_ang = 40'sd16;       5'd21: cordic_ang = 40'sd8;
                5'd22: cordic_ang = 40'sd4;        5'd23: cordic_ang = 40'sd2;
                5'd24: cordic_ang = 40'sd1;
                default: cordic_ang = 40'sd0;
            endcase
        end
    endfunction

    // =========================================================================
    // 2. 时序槽、ADC 管道与时分共享前段调制/解调 (仅 4 个 32x26 乘法器)
    // =========================================================================
    reg [11:0] slot;
    reg [9:0]  phase;
    reg [31:0] seed_left, warm;
    reg signed [ADC_BITS-1:0] adc_pipe_x [0:FIFO_DEPTH-1];
    reg signed [ADC_BITS-1:0] adc_pipe_y [0:FIFO_DEPTH-1];
    reg        clip_pipe [0:FIFO_DEPTH-1];
    reg signed [39:0] command [0:3];
    reg signed [47:0] accum   [0:3];
    reg        seen, lost, clipped, first_tick;
    reg signed [39:0] previous_azimuth, prev_phi2, dph2_filt;
    assign dph2_filt_q24 = dph2_filt[31:0];
    reg signed [63:0] angle_hold;
    integer    k;

    assign drive_on     = reset_n && (slot < SAMPLES);
    assign sense_on     = reset_n && (slot >= SENSE_START) && (slot < VALID_END);
    assign sample_valid = sense_on && (slot >= VALID_START);

    wire [11:0] next_slot   = (slot == FRAME - 1) ? 12'd0 : (slot + 12'd1);
    wire [11:0] source_slot = (slot >= ADC_LATENCY) ? (slot - ADC_LATENCY) : (slot + FRAME - ADC_LATENCY);
    wire [9:0]  source_phase= (phase >= ADC_LATENCY) ? (phase - ADC_LATENCY) : (phase + 10'd800 - ADC_LATENCY);
    wire        source_ready= (warm == ADC_LATENCY);

    wire signed [ADC_BITS-1:0] valid_adc_x = sample_valid ? adc_x : {ADC_BITS{1'b0}};
    wire signed [ADC_BITS-1:0] valid_adc_y = sample_valid ? adc_y : {ADC_BITS{1'b0}};
    wire signed [31:0] rx_code_x = (ADC_LATENCY == 0) ? {{(32-ADC_BITS){valid_adc_x[ADC_BITS-1]}}, valid_adc_x}
                                                      : {{(32-ADC_BITS){adc_pipe_x[FIFO_DEPTH-1][ADC_BITS-1]}}, adc_pipe_x[FIFO_DEPTH-1]};
    wire signed [31:0] rx_code_y = (ADC_LATENCY == 0) ? {{(32-ADC_BITS){valid_adc_y[ADC_BITS-1]}}, valid_adc_y}
                                                      : {{(32-ADC_BITS){adc_pipe_y[FIFO_DEPTH-1][ADC_BITS-1]}}, adc_pipe_y[FIFO_DEPTH-1]};
    wire               rx_clip   = (ADC_LATENCY == 0) ? (sample_valid && adc_overrange) : clip_pipe[FIFO_DEPTH-1];
    wire signed [31:0] received_x = rx_code_x <<< (25 - ADC_BITS);
    wire signed [31:0] received_y = rx_code_y <<< (25 - ADC_BITS);

    wire [9:0] ph_cos = (phase < 10'd600) ? (phase + 10'd200) : (phase - 10'd600);
    wire [9:0] sph_cos= (source_phase < 10'd600) ? (source_phase + 10'd200) : (source_phase - 10'd600);
    wire signed [25:0] cosine_w = carrier_sine26(ph_cos);
    wire signed [25:0] sine_w   = carrier_sine26(phase);
    wire signed [25:0] scos_w   = carrier_sine26(sph_cos);
    wire signed [25:0] ssin_w   = carrier_sine26(source_phase);

    wire seed_active = first_tick ? (seed_ticks != 32'd0) : (seed_left != 32'd0);
    wire signed [31:0] cx = seed_active ? seed_command[31:0]    : command[0][31:0];
    wire signed [31:0] cy = seed_active ? seed_command[95:64]   : command[1][31:0];
    wire signed [31:0] sx = seed_active ? seed_command[159:128] : command[2][31:0];
    wire signed [31:0] sy = seed_active ? seed_command[223:192] : command[3][31:0];

    // 4 个前段 32x26 乘法器在驱动窗 (slot<800) 与检测窗 (slot>=800) 时分复用
    wire signed [31:0] fe_a0 = drive_on ? cx : received_x;
    wire signed [25:0] fe_b0 = drive_on ? cosine_w : scos_w;
    wire signed [31:0] fe_a1 = drive_on ? sx : received_y;
    wire signed [25:0] fe_b1 = drive_on ? sine_w : scos_w;
    wire signed [31:0] fe_a2 = drive_on ? cy : received_x;
    wire signed [25:0] fe_b2 = drive_on ? cosine_w : ssin_w;
    wire signed [31:0] fe_a3 = drive_on ? sy : received_y;
    wire signed [25:0] fe_b3 = drive_on ? sine_w : ssin_w;

    function signed [31:0] rnd_q24_58;
        input signed [57:0] p;
        begin
            if (p < 0) rnd_q24_58 = -(((-p) + 58'sd8388608) >>> 24);
            else       rnd_q24_58 =  (( p  + 58'sd8388608) >>> 24);
        end
    endfunction

    wire signed [31:0] fe_q0 = rnd_q24_58(fe_a0 * fe_b0);
    wire signed [31:0] fe_q1 = rnd_q24_58(fe_a1 * fe_b1);
    wire signed [31:0] fe_q2 = rnd_q24_58(fe_a2 * fe_b2);
    wire signed [31:0] fe_q3 = rnd_q24_58(fe_a3 * fe_b3);

    wire signed [32:0] raw_x_ext = {{1{fe_q0[31]}}, fe_q0} + {{1{fe_q1[31]}}, fe_q1};
    wire signed [32:0] raw_y_ext = {{1{fe_q2[31]}}, fe_q2} + {{1{fe_q3[31]}}, fe_q3};
    assign dbg_raw_x = raw_x_ext[31:0];
    assign dbg_raw_y = raw_y_ext[31:0];

    // =========================================================================
    // 3. 同步 BRAM 预读跨帧末码响应 + Q12 D-EF12 驱动输出级
    // =========================================================================
    wire        def_we  = !reset_n && def12_config[190];
    wire        def_ch  = def12_config[189];
    wire        def_tbl = def12_config[188];
    wire [11:0] def_adr = def12_config[187:176];
    wire signed [15:0] def_dat = def12_config[175:160];

    (* ram_style = "block" *) reg signed [15:0] tx_mem [0:799];
    (* ram_style = "block" *) reg signed [15:0] ty_mem [0:799];
    reg signed [15:0] tx_dout, ty_dout;

    // 第80号 DRC-0 改造：RAMB18 读地址与写使能均脱离异步复位网络（FDRE 同步计数 + 同步复位采样的写允许），
    // 消除 Vivado REQP-1840 异步复位直驱 RAMB18 控制端告警，首帧 prev_code=0、第 1 帧起逐拍 0 比特一致。
    reg        rst_n_bram_sync = 1'b0;
    reg [11:0] bram_slot_q     = 12'd0;
    wire [11:0] bram_next_slot = (bram_slot_q == FRAME - 1) ? 12'd0 : (bram_slot_q + 12'd1);
    always @(posedge clk) begin
        rst_n_bram_sync <= reset_n;
        if (!reset_n) bram_slot_q <= 12'd0;
        else          bram_slot_q <= bram_next_slot;
    end
    wire [9:0] tap_raddr = (bram_next_slot < 12'd800) ? bram_next_slot[9:0] : 10'd0;
    wire       tap_we    = !rst_n_bram_sync && def12_config[190] && def_tbl && (def_adr < 12'd800);

    always @(posedge clk) begin
        if (tap_we) begin
            if (def_ch) ty_mem[def_adr[9:0]] <= def_dat;
            else        tx_mem[def_adr[9:0]] <= def_dat;
        end
        tx_dout <= tx_mem[tap_raddr];
        ty_dout <= ty_mem[tap_raddr];
    end

    reg signed [11:0] prev_code_x, prev_code_y;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            prev_code_x <= 12'sd0;
            prev_code_y <= 12'sd0;
        end else if (slot == 12'd800) begin
            prev_code_x <= dac_x;
            prev_code_y <= dac_y;
        end
    end

    wire signed [27:0] tap_mx = prev_code_x * tx_dout;
    wire signed [27:0] tap_my = prev_code_y * ty_dout;
    wire signed [31:0] corr_x = ($signed(tap_mx) + 32'sd2048) >>> 12;
    wire signed [31:0] corr_y = ($signed(tap_my) + 32'sd2048) >>> 12;
    assign dbg_corr_x = corr_x;
    assign dbg_corr_y = corr_y;

    function signed [31:0] lim_q24;
        input signed [32:0] v;
        begin
            if      (v < -33'sd8388608) lim_q24 = -32'sd8388608;
            else if (v >  33'sd8384512) lim_q24 =  32'sd8384512;
            else                        lim_q24 = v[31:0];
        end
    endfunction

    wire signed [31:0] lim_rx = lim_q24(raw_x_ext);
    wire signed [31:0] lim_ry = lim_q24(raw_y_ext);
    wire signed [31:0] vx_q24 = lim_rx - corr_x;
    wire signed [31:0] vy_q24 = lim_ry - corr_y;
    reg raw_clip_r;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) raw_clip_r <= 1'b0;
        else raw_clip_r <= drive_on && ((raw_x_ext != {{1{lim_rx[31]}}, lim_rx}) ||
                                        (raw_y_ext != {{1{lim_ry[31]}}, lim_ry}));
    end
    wire ef_clip;
    assign dac_clip = raw_clip_r || ef_clip;

    hrg_dac_def12_q12 u_ef (
        .clk(clk), .reset_n(reset_n), .drive_on(drive_on),
        .raw_x_q24(vx_q24), .raw_y_q24(vy_q24),
        .cal_en(1'b1), .dyn_en(1'b1), .glitch_cal_en(1'b1),
        .gamma_rise_x_q12(def12_config[15:0]),    .gamma_rise_y_q12(def12_config[31:16]),
        .gamma_fall_x_q12(def12_config[47:32]),   .gamma_fall_y_q12(def12_config[63:48]),
        .ginv_rise_x_q12(def12_config[79:64]),    .ginv_rise_y_q12(def12_config[95:80]),
        .ginv_fall_x_q12(def12_config[111:96]),   .ginv_fall_y_q12(def12_config[127:112]),
        .glitch_x_q12(def12_config[143:128]),     .glitch_y_q12(def12_config[159:144]),
        .lut_we(def_we && !def_tbl), .lut_ch(def_ch), .lut_addr(def_adr), .lut_wdata(def_dat),
        .dac_x(dac_x), .dac_y(dac_y), .dac_clip(ef_clip),
        .dbg_z1_x(dbg_z1_x), .dbg_z1_y(dbg_z1_y)
    );

    // =========================================================================
    // 4. 帧尾 396 拍多周期串行控制状态机（单共享 40x40 乘法器 + 串行开方/CORDIC/除法）
    // =========================================================================
    // 关键门控：前段 4 个乘法器在 drive_on 期间输出调制波，仅在非驱动且有效检测窗内送入解调累加器！
    wire               demod_en = !drive_on && (source_slot >= VALID_START) && (source_slot < VALID_END);
    wire signed [31:0] dm_q0    = demod_en ? fe_q0 : 32'sd0;
    wire signed [31:0] dm_q1    = demod_en ? fe_q1 : 32'sd0;
    wire signed [31:0] dm_q2    = demod_en ? fe_q2 : 32'sd0;
    wire signed [31:0] dm_q3    = demod_en ? fe_q3 : 32'sd0;
    wire signed [47:0] ai0 = (source_slot == 12'd0 ? 48'sd0 : accum[0]) + {{16{dm_q0[31]}}, dm_q0};
    wire signed [47:0] ai1 = (source_slot == 12'd0 ? 48'sd0 : accum[1]) + {{16{dm_q1[31]}}, dm_q1};
    wire signed [47:0] aq0 = (source_slot == 12'd0 ? 48'sd0 : accum[2]) + {{16{dm_q2[31]}}, dm_q2};
    wire signed [47:0] aq1 = (source_slot == 12'd0 ? 48'sd0 : accum[3]) + {{16{dm_q3[31]}}, dm_q3};
    wire               frame_clipped_w = (source_slot != 12'd0 && clipped) || rx_clip;

    localparam [5:0]
        C_IDLE      = 6'd0,
        C_DIV400    = 6'd1,  // 4 拍: ai0..aq1 / 400 (精确倒数乘法)
        C_DET_MAT   = 6'd2,  // 16 拍: detect_matrix 4x4 -> e0..e3
        C_STOKES    = 6'd3,  // 10 拍: e0^2,e1^2,e2^2,e3^2,e0*e2,e1*e3,e0*e1,e2*e3,sn^2,sm^2
        C_LIN_CHK   = 6'd4,  // 1 拍: mulq(minimum_linearity, energy) + 启动 sqrt(sn^2+sm^2)
        C_SQRT_RUN  = 6'd5,  // 44 拍串行开方 (3 次复用)
        C_VALID_DEC = 6'd6,  // 1 拍: 有效性门禁判定，通过则启动 CORDIC atan2(iq_cross, ii-qq)
        C_CRD_RUN   = 6'd7,  // 25 拍串行 CORDIC (atan2/sincos 3~4 次复用)
        C_PRL_UPD   = 6'd8,  // 2 拍: 更新 PRL IIR + mulq(dph2_filt, k_lead_q24)
        C_PROJ      = 6'd9,  // 10 拍: p0..p3 与 p0^2, p1^2 -> 启动 sqrt(pnorm)
        C_DIV_RUN   = 6'd10, // 25 拍串行恢复除法 (p0/pnorm, p1/pnorm)
        C_FORCE     = 6'd11, // 13 拍: amp_force, f0, f1, g0, g1, fc0..fs1
        C_DRV_MAT   = 6'd12, // 16 拍: drive_matrix 4x4 -> command[0..3]
        C_ANG_UPD   = 6'd13; // 1 拍: mulq(delta, angle_scale) -> angle_hold + publish

    reg [5:0]  cst;
    reg [4:0]  cidx;
    reg        lat_clip;
    reg signed [47:0] lat_a [0:3];
    reg signed [39:0] s_in  [0:3];
    reg signed [39:0] ev    [0:3];
    reg signed [39:0] mac_acc;
    reg signed [39:0] r_e0sq, r_e1sq, r_e2sq, r_e3sq, r_e0e2, r_e1e3, r_e0e1, r_e2e3;
    reg signed [39:0] r_ii, r_qq, r_iqc, r_en, r_sn, r_sm, r_sqsum, r_minlin;
    reg signed [39:0] r_phi, r_phi_cmd, r_cp, r_sp, r_cpc, r_spc;
    reg signed [39:0] r_p0, r_p1, r_p2, r_p3, r_pnorm, r_sqen;
    reg signed [39:0] r_u0, r_u1, r_amp, r_f0, r_f1, r_g0, r_g1;
    reg signed [39:0] fv [0:3]; // fc0, fc1, fs0, fs1
    reg signed [39:0] r_delta;

    // 共享串行开方器 (44 拍, 逐比特复现 hrg_five_math.vh sqrtq)
    reg [1:0]  sq_tag; // 0: lin_norm, 1: pnorm, 2: sqrt(energy)
    reg [87:0] sq_rem, sq_root, sq_trial;
    reg [5:0]  sq_cnt;

    // 共享串行 CORDIC 引擎 (25 拍, 逐比特复现 atan2q 与 sincosq)
    reg [1:0]  crd_tag; // 0: atan2(phi2), 1: sincos(phi), 2: sincos(phi_cmd), 3: atan2(azimuth)
    reg        crd_rot; // 0: vector(atan2), 1: rotate(sincos)
    reg signed [55:0] crd_x, crd_y;
    reg signed [39:0] crd_z;
    reg [4:0]  crd_cnt;

    // 共享串行 25 拍恢复除法器 (逐比特复现 divq(p0/p1, pnorm))
    reg        dv_tag; // 0: p0/pnorm, 1: p1/pnorm
    reg        dv_neg;
    reg [63:0] dv_rem, dv_den;
    reg [31:0] dv_q;
    reg [4:0]  dv_cnt;

    // 读取 1024 位矩阵第 m 项低 40 位（有符号 Q24 系数）
    function signed [39:0] get_mat40;
        input [1023:0] mat;
        input [3:0]    idx;
        begin
            get_mat40 = mat[64*idx +: 40];
        end
    endfunction

    // 唯一共享 40x40 有符号乘法器
    reg  signed [39:0] sm_a, sm_b;
    wire signed [79:0] sm_p = sm_a * sm_b;
    wire signed [39:0] sm_q24 = (sm_p < 0) ? -(((-sm_p) + 80'sd8388608) >>> 24)
                                           :  (( sm_p  + 80'sd8388608) >>> 24);

    reg signed [47:0] abs_ai_c;
    always @(*) begin
        sm_a = 40'sd0; sm_b = 40'sd0;
        abs_ai_c = lat_a[cidx[1:0]][47] ? (-lat_a[cidx[1:0]]) : lat_a[cidx[1:0]];
        case (cst)
            C_DIV400: begin
                sm_a = {5'd0, abs_ai_c[38:4]};
                sm_b = RECIP_25;
            end
            C_DET_MAT: begin
                sm_a = get_mat40(detect_matrix, cidx[3:0]);
                sm_b = s_in[cidx[1:0]];
            end
            C_STOKES: begin
                case (cidx)
                    5'd0: begin sm_a = ev[0]; sm_b = ev[0]; end
                    5'd1: begin sm_a = ev[1]; sm_b = ev[1]; end
                    5'd2: begin sm_a = ev[2]; sm_b = ev[2]; end
                    5'd3: begin sm_a = ev[3]; sm_b = ev[3]; end
                    5'd4: begin sm_a = ev[0]; sm_b = ev[2]; end
                    5'd5: begin sm_a = ev[1]; sm_b = ev[3]; end
                    5'd6: begin sm_a = ev[0]; sm_b = ev[1]; end
                    5'd7: begin sm_a = ev[2]; sm_b = ev[3]; end
                    5'd8: begin sm_a = r_sn;  sm_b = r_sn;  end
                    default: begin sm_a = r_sm; sm_b = r_sm; end
                endcase
            end
            C_LIN_CHK: begin
                sm_a = minimum_linearity[39:0];
                sm_b = r_en;
            end
            C_PRL_UPD: begin
                sm_a = dph2_filt;
                sm_b = {{8{k_lead_q24[31]}}, k_lead_q24};
            end
            C_PROJ: begin
                case (cidx)
                    5'd0: begin sm_a = ev[0]; sm_b = r_cp; end
                    5'd1: begin sm_a = ev[2]; sm_b = r_sp; end
                    5'd2: begin sm_a = ev[1]; sm_b = r_cp; end
                    5'd3: begin sm_a = ev[3]; sm_b = r_sp; end
                    5'd4: begin sm_a = ev[2]; sm_b = r_cp; end
                    5'd5: begin sm_a = ev[0]; sm_b = r_sp; end
                    5'd6: begin sm_a = ev[3]; sm_b = r_cp; end
                    5'd7: begin sm_a = ev[1]; sm_b = r_sp; end
                    5'd8: begin sm_a = r_p0;  sm_b = r_p0; end
                    default: begin sm_a = r_p1; sm_b = r_p1; end
                endcase
            end
            C_FORCE: begin
                case (cidx)
                    5'd0:  begin sm_a = agc_gain[39:0];        sm_b = UNITY_Q24 - r_sqen; end
                    5'd1:  begin sm_a = r_amp;                 sm_b = r_u0; end
                    5'd2:  begin sm_a = r_amp;                 sm_b = r_u1; end
                    5'd3:  begin sm_a = quadrature_gain[39:0]; sm_b = r_p2; end
                    5'd4:  begin sm_a = quadrature_gain[39:0]; sm_b = r_p3; end
                    5'd5:  begin sm_a = r_g0;                  sm_b = r_cpc; end
                    5'd6:  begin sm_a = r_f0;                  sm_b = r_spc; end
                    5'd7:  begin sm_a = r_g1;                  sm_b = r_cpc; end
                    5'd8:  begin sm_a = r_f1;                  sm_b = r_spc; end
                    5'd9:  begin sm_a = r_g0;                  sm_b = r_spc; end
                    5'd10: begin sm_a = r_f0;                  sm_b = r_cpc; end
                    5'd11: begin sm_a = r_g1;                  sm_b = r_spc; end
                    default: begin sm_a = r_f1;                sm_b = r_cpc; end
                endcase
            end
            C_DRV_MAT: begin
                sm_a = get_mat40(drive_matrix, cidx[3:0]);
                sm_b = fv[cidx[1:0]];
            end
            C_ANG_UPD: begin
                sm_a = r_delta;
                sm_b = angle_scale[39:0];
            end
            default: begin sm_a = 40'sd0; sm_b = 40'sd0; end
        endcase
    end

    // 临时组合变量
    reg [87:0] sq_sum_c;
    reg [63:0] dv_rem_sh_c;
    reg signed [55:0] cx_n, cy_n;
    reg signed [39:0] cz_n, dph2_c, ang_del_c, div_mag_c, lead_c;
    reg [39:0] q400_c;
    reg signed [39:0] mac_next_c;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            slot <= 12'd0; phase <= 10'd0; warm <= 32'd0;
            seed_left <= 32'd0; first_tick <= 1'b1;
            seen <= 1'b0; lost <= 1'b0; clipped <= 1'b0;
            published <= 1'b0; angle_valid <= 1'b0; tracking_lost <= 1'b0;
            angle <= 64'sd0; angle_hold <= 64'sd0; previous_azimuth <= 40'sd0;
            prev_phi2 <= 40'sd0; dph2_filt <= 40'sd0; dbg_phi_lead_q24 <= 32'sd0;
            ix <= 64'sd0; iy <= 64'sd0; qx <= 64'sd0; qy <= 64'sd0;
            cst <= C_IDLE; cidx <= 5'd0;
            for (k = 0; k < FIFO_DEPTH; k = k + 1) begin
                adc_pipe_x[k] <= {ADC_BITS{1'b0}};
                adc_pipe_y[k] <= {ADC_BITS{1'b0}};
                clip_pipe[k]  <= 1'b0;
            end
            for (k = 0; k < 4; k = k + 1) begin
                command[k] <= 40'sd0; accum[k] <= 48'sd0;
                lat_a[k]   <= 48'sd0; s_in[k]  <= 40'sd0; ev[k] <= 40'sd0; fv[k] <= 40'sd0;
            end
        end else begin
            // 常规槽计数器与 ADC 延迟管道
            slot       <= next_slot;
            phase      <= (phase == 10'd799) ? 10'd0 : (phase + 10'd1);
            first_tick <= 1'b0;
            if (seed_active) seed_left <= (first_tick ? seed_ticks : seed_left) - 32'd1;
            if (warm < ADC_LATENCY) warm <= warm + 32'd1;
            adc_pipe_x[0] <= valid_adc_x;
            adc_pipe_y[0] <= valid_adc_y;
            clip_pipe[0]  <= sample_valid && adc_overrange;
            for (k = 1; k < FIFO_DEPTH; k = k + 1) begin
                adc_pipe_x[k] <= adc_pipe_x[k-1];
                adc_pipe_y[k] <= adc_pipe_y[k-1];
                clip_pipe[k]  <= clip_pipe[k-1];
            end

            published     <= 1'b0;
            tracking_lost <= lost;

            if (source_ready) begin
                accum[0] <= ai0; accum[1] <= ai1; accum[2] <= aq0; accum[3] <= aq1;
                clipped  <= frame_clipped_w;
                if (source_slot == VALID_END - 1) begin
                    lat_a[0] <= ai0; lat_a[1] <= ai1; lat_a[2] <= aq0; lat_a[3] <= aq1;
                    lat_clip <= frame_clipped_w;
                    cst      <= C_DIV400;
                    cidx     <= 5'd0;
                end
            end

            // 帧尾多周期串行控制状态机
            case (cst)
                C_IDLE: ;

                C_DIV400: begin
                    q400_c = sm_p[77:38];
                    s_in[cidx[1:0]] <= lat_a[cidx[1:0]][47] ? (-$signed(q400_c)) : $signed(q400_c);
                    if (cidx == 5'd3) begin
                        cidx    <= 5'd0;
                        mac_acc <= 40'sd0;
                        cst     <= C_DET_MAT;
                    end else begin
                        cidx <= cidx + 5'd1;
                    end
                end

                C_DET_MAT: begin
                    mac_next_c = ((cidx[1:0] == 2'd0) ? 40'sd0 : mac_acc) + sm_q24;
                    mac_acc    <= mac_next_c;
                    if (cidx[1:0] == 2'd3) ev[cidx[3:2]] <= mac_next_c;
                    if (cidx == 5'd15) begin
                        cidx <= 5'd0;
                        cst  <= C_STOKES;
                    end else begin
                        cidx <= cidx + 5'd1;
                    end
                end

                C_STOKES: begin
                    case (cidx)
                        5'd0: r_e0sq <= sm_q24;
                        5'd1: r_e1sq <= sm_q24;
                        5'd2: r_e2sq <= sm_q24;
                        5'd3: begin
                            r_e3sq <= sm_q24;
                            r_ii   <= r_e0sq + r_e1sq;
                            r_qq   <= r_e2sq + sm_q24;
                            r_en   <= r_e0sq + r_e1sq + r_e2sq + sm_q24;
                            r_sn   <= r_e0sq + r_e2sq - r_e1sq - sm_q24;
                        end
                        5'd4: r_e0e2 <= sm_q24;
                        5'd5: begin
                            r_e1e3 <= sm_q24;
                            r_iqc  <= (r_e0e2 + sm_q24) <<< 1;
                        end
                        5'd6: r_e0e1 <= sm_q24;
                        5'd7: begin
                            r_e2e3 <= sm_q24;
                            r_sm   <= (r_e0e1 + sm_q24) <<< 1;
                        end
                        5'd8: r_sqsum <= sm_q24;
                        5'd9: begin
                            r_sqsum <= r_sqsum + sm_q24;
                            cst     <= C_LIN_CHK;
                        end
                        default: ;
                    endcase
                    if (cidx < 5'd9) cidx <= cidx + 5'd1;
                end

                C_LIN_CHK: begin
                    r_minlin <= sm_q24;
                    sq_rem   <= {24'd0, r_sqsum, 24'd0};
                    sq_root  <= 88'd0;
                    sq_trial <= 88'd1 << 86;
                    sq_cnt   <= 6'd44;
                    sq_tag   <= 2'd0;
                    cst      <= C_SQRT_RUN;
                end

                C_SQRT_RUN: begin
                    sq_sum_c = sq_root + sq_trial;
                    if (sq_rem >= sq_sum_c) begin
                        sq_rem  <= sq_rem - sq_sum_c;
                        sq_root <= (sq_root >> 1) + sq_trial;
                    end else begin
                        sq_root <= sq_root >> 1;
                    end
                    sq_trial <= sq_trial >> 2;
                    if (sq_cnt == 6'd1) begin
                        // 计算最终根值
                        if (sq_rem >= sq_sum_c) sq_sum_c = (sq_root >> 1) + sq_trial;
                        else                    sq_sum_c = (sq_root >> 1);
                        if (sq_tag == 2'd0) begin
                            r_sqsum <= sq_sum_c[39:0]; // lin_norm
                            cst     <= C_VALID_DEC;
                        end else if (sq_tag == 2'd1) begin
                            r_pnorm  <= (sq_sum_c[39:0] < 40'sd1) ? 40'sd1 : sq_sum_c[39:0];
                            // 立即启动 sqrt(energy)
                            sq_rem   <= {24'd0, r_en, 24'd0};
                            sq_root  <= 88'd0;
                            sq_trial <= 88'd1 << 86;
                            sq_cnt   <= 6'd44;
                            sq_tag   <= 2'd2;
                        end else begin
                            r_sqen  <= sq_sum_c[39:0];
                            // 启动 divq(p0, pnorm)
                            div_mag_c = r_p0[39] ? (-r_p0) : r_p0;
                            dv_neg  <= r_p0[39];
                            dv_den  <= {24'd0, r_pnorm};
                            if (div_mag_c >= r_pnorm) begin
                                dv_rem <= {24'd0, div_mag_c - r_pnorm};
                                dv_q   <= 32'd1;
                            end else begin
                                dv_rem <= {24'd0, div_mag_c};
                                dv_q   <= 32'd0;
                            end
                            dv_cnt  <= 5'd24;
                            dv_tag  <= 1'b0;
                            cst     <= C_DIV_RUN;
                        end
                    end else begin
                        sq_cnt <= sq_cnt - 6'd1;
                    end
                end

                C_VALID_DEC: begin
                    if (!lat_clip && !lost && (r_en >= minimum_energy[39:0]) && (r_sqsum >= r_minlin)) begin
                        ix <= {{24{ev[0][39]}}, ev[0]};
                        iy <= {{24{ev[1][39]}}, ev[1]};
                        qx <= {{24{ev[2][39]}}, ev[2]};
                        qy <= {{24{ev[3][39]}}, ev[3]};
                        // 启动 CORDIC atan2(iq_cross, ii - qq)
                        if ((r_ii - r_qq) < 40'sd0) begin
                            crd_x <= -(({{16{r_ii[39]}}, r_ii} - {{16{r_qq[39]}}, r_qq}) <<< 12);
                            crd_y <= -({{16{r_iqc[39]}}, r_iqc} <<< 12);
                            crd_z <= (r_iqc < 40'sd0) ? (-PI_Q24) : PI_Q24;
                        end else begin
                            crd_x <= (({{16{r_ii[39]}}, r_ii} - {{16{r_qq[39]}}, r_qq}) <<< 12);
                            crd_y <= ({{16{r_iqc[39]}}, r_iqc} <<< 12);
                            crd_z <= 40'sd0;
                        end
                        crd_rot <= 1'b0;
                        crd_cnt <= 5'd0;
                        crd_tag <= 2'd0;
                        cst     <= C_CRD_RUN;
                    end else begin
                        command[0] <= 40'sd0; command[1] <= 40'sd0;
                        command[2] <= 40'sd0; command[3] <= 40'sd0;
                        lost <= lost || seen;
                        angle_valid <= 1'b0;
                        cst  <= C_IDLE;
                    end
                end

                C_CRD_RUN: begin
                    if (!crd_rot) begin
                        // 向量模式 atan2q
                        if (crd_y > 56'sd0) begin
                            cx_n = crd_x + (crd_y >>> crd_cnt);
                            cy_n = crd_y - (crd_x >>> crd_cnt);
                            cz_n = crd_z + cordic_ang(crd_cnt);
                        end else if (crd_y < 56'sd0) begin
                            cx_n = crd_x - (crd_y >>> crd_cnt);
                            cy_n = crd_y + (crd_x >>> crd_cnt);
                            cz_n = crd_z - cordic_ang(crd_cnt);
                        end else begin
                            cx_n = crd_x; cy_n = crd_y; cz_n = crd_z;
                        end
                    end else begin
                        // 旋转模式 sincosq
                        if (crd_z >= 40'sd0) begin
                            cx_n = crd_x - (crd_y >>> crd_cnt);
                            cy_n = crd_y + (crd_x >>> crd_cnt);
                            cz_n = crd_z - cordic_ang(crd_cnt);
                        end else begin
                            cx_n = crd_x + (crd_y >>> crd_cnt);
                            cy_n = crd_y - (crd_x >>> crd_cnt);
                            cz_n = crd_z + cordic_ang(crd_cnt);
                        end
                    end
                    crd_x <= cx_n; crd_y <= cy_n; crd_z <= cz_n;
                    if (crd_cnt == 5'd24) begin
                        if (crd_tag == 2'd0) begin
                            // atan2(phi2) 完成：r_phi = cz_n / 2 (与 Verilog 有符号 /2 向零截断完全一致)
                            r_phi <= (cz_n < 40'sd0) ? -((-cz_n) >>> 1) : (cz_n >>> 1);
                            // 更新 PRL 1 阶位移 IIR (alpha = 1/64)
                            if (seen) begin
                                dph2_c = cz_n - prev_phi2;
                                if (dph2_c >  PI_Q24) dph2_c = dph2_c - TWOPI_Q24;
                                if (dph2_c < -PI_Q24) dph2_c = dph2_c + TWOPI_Q24;
                                dph2_filt <= dph2_filt + ((dph2_c - dph2_filt) >>> 6);
                            end
                            prev_phi2 <= cz_n;
                            cst       <= C_PRL_UPD;
                        end else if (crd_tag == 2'd1) begin
                            r_cp <= cx_n[39:0]; r_sp <= cy_n[39:0];
                            if (prl_en) begin
                                // 额外旋转一次 sincos(phi_cmd)
                                crd_x   <= {{16{CORDIC_K[39]}}, CORDIC_K};
                                crd_y   <= 56'sd0;
                                crd_z   <= r_phi_cmd;
                                crd_rot <= 1'b1;
                                crd_cnt <= 5'd0;
                                crd_tag <= 2'd2;
                            end else begin
                                r_cpc <= cx_n[39:0]; r_spc <= cy_n[39:0];
                                cidx  <= 5'd0;
                                cst   <= C_PROJ;
                            end
                        end else if (crd_tag == 2'd2) begin
                            r_cpc <= cx_n[39:0]; r_spc <= cy_n[39:0];
                            cidx  <= 5'd0;
                            cst   <= C_PROJ;
                        end else begin
                            // crd_tag == 2'd3: atan2(azimuth) 完成
                            ang_del_c = cz_n - previous_azimuth;
                            if (ang_del_c >  PI_Q24) ang_del_c = ang_del_c - TWOPI_Q24;
                            if (ang_del_c < -PI_Q24) ang_del_c = ang_del_c + TWOPI_Q24;
                            r_delta          <= ang_del_c;
                            previous_azimuth <= cz_n;
                            cst              <= C_ANG_UPD;
                        end
                    end else begin
                        crd_cnt <= crd_cnt + 5'd1;
                    end
                end

                C_PRL_UPD: begin
                    lead_c           = prl_en ? sm_q24 : 40'sd0;
                    dbg_phi_lead_q24 <= lead_c[31:0];
                    r_phi_cmd        <= r_phi + lead_c;
                    // 启动 sincos(r_phi)
                    crd_x   <= {{16{CORDIC_K[39]}}, CORDIC_K};
                    crd_y   <= 56'sd0;
                    crd_z   <= r_phi;
                    crd_rot <= 1'b1;
                    crd_cnt <= 5'd0;
                    crd_tag <= 2'd1;
                    cst     <= C_CRD_RUN;
                end

                C_PROJ: begin
                    case (cidx)
                        5'd0: r_p0 <= sm_q24;
                        5'd1: r_p0 <= r_p0 + sm_q24;
                        5'd2: r_p1 <= sm_q24;
                        5'd3: r_p1 <= r_p1 + sm_q24;
                        5'd4: r_p2 <= sm_q24;
                        5'd5: r_p2 <= r_p2 - sm_q24;
                        5'd6: r_p3 <= sm_q24;
                        5'd7: r_p3 <= r_p3 - sm_q24;
                        5'd8: r_sqsum <= sm_q24;
                        5'd9: begin
                            // 启动 sqrt(p0^2 + p1^2)
                            sq_rem   <= {24'd0, r_sqsum + sm_q24, 24'd0};
                            sq_root  <= 88'd0;
                            sq_trial <= 88'd1 << 86;
                            sq_cnt   <= 6'd44;
                            sq_tag   <= 2'd1;
                            cst      <= C_SQRT_RUN;
                        end
                        default: ;
                    endcase
                    if (cidx < 5'd9) cidx <= cidx + 5'd1;
                end

                C_DIV_RUN: begin
                    dv_rem_sh_c = {dv_rem[62:0], 1'b0};
                    if (dv_rem_sh_c >= dv_den) begin
                        dv_rem <= dv_rem_sh_c - dv_den;
                        dv_q   <= {dv_q[30:0], 1'b1};
                    end else begin
                        dv_rem <= dv_rem_sh_c;
                        dv_q   <= {dv_q[30:0], 1'b0};
                    end
                    if (dv_cnt == 5'd1) begin
                        if (dv_rem_sh_c >= dv_den) div_mag_c = {8'd0, dv_q[30:0], 1'b1};
                        else                       div_mag_c = {8'd0, dv_q[30:0], 1'b0};
                        if (!dv_tag) begin
                            r_u0      <= dv_neg ? (-div_mag_c) : div_mag_c;
                            div_mag_c = r_p1[39] ? (-r_p1) : r_p1;
                            dv_neg    <= r_p1[39];
                            if (div_mag_c >= r_pnorm) begin
                                dv_rem <= {24'd0, div_mag_c - r_pnorm};
                                dv_q   <= 32'd1;
                            end else begin
                                dv_rem <= {24'd0, div_mag_c};
                                dv_q   <= 32'd0;
                            end
                            dv_cnt <= 5'd24;
                            dv_tag <= 1'b1;
                        end else begin
                            r_u1 <= dv_neg ? (-div_mag_c) : div_mag_c;
                            cidx <= 5'd0;
                            cst  <= C_FORCE;
                        end
                    end else begin
                        dv_cnt <= dv_cnt - 5'd1;
                    end
                end

                C_FORCE: begin
                    case (cidx)
                        5'd0:  r_amp <= -(intrinsic_damping[39:0] + sm_q24);
                        5'd1:  r_f0  <= sm_q24;
                        5'd2:  r_f1  <= sm_q24;
                        5'd3:  r_g0  <= -sm_q24;
                        5'd4:  r_g1  <= -sm_q24;
                        5'd5:  fv[0] <= sm_q24;
                        5'd6:  fv[0] <= fv[0] - sm_q24;
                        5'd7:  fv[1] <= sm_q24;
                        5'd8:  fv[1] <= fv[1] - sm_q24;
                        5'd9:  fv[2] <= sm_q24;
                        5'd10: fv[2] <= fv[2] + sm_q24;
                        5'd11: fv[3] <= sm_q24;
                        5'd12: begin
                            fv[3]   <= fv[3] + sm_q24;
                            cidx    <= 5'd0;
                            mac_acc <= 40'sd0;
                            cst     <= C_DRV_MAT;
                        end
                        default: ;
                    endcase
                    if (cidx < 5'd12) cidx <= cidx + 5'd1;
                end

                C_DRV_MAT: begin
                    mac_next_c = ((cidx[1:0] == 2'd0) ? 40'sd0 : mac_acc) + sm_q24;
                    mac_acc    <= mac_next_c;
                    if (cidx[1:0] == 2'd3) command[cidx[3:2]] <= mac_next_c;
                    if (cidx == 5'd15) begin
                        // 启动 CORDIC atan2(stokes_m, stokes_n)
                        if (r_sn < 40'sd0) begin
                            crd_x <= -({{16{r_sn[39]}}, r_sn} <<< 12);
                            crd_y <= -({{16{r_sm[39]}}, r_sm} <<< 12);
                            crd_z <= (r_sm < 40'sd0) ? (-PI_Q24) : PI_Q24;
                        end else begin
                            crd_x <= ({{16{r_sn[39]}}, r_sn} <<< 12);
                            crd_y <= ({{16{r_sm[39]}}, r_sm} <<< 12);
                            crd_z <= 40'sd0;
                        end
                        crd_rot <= 1'b0;
                        crd_cnt <= 5'd0;
                        crd_tag <= 2'd3;
                        cst     <= C_CRD_RUN;
                    end else begin
                        cidx <= cidx + 5'd1;
                    end
                end

                C_ANG_UPD: begin
                    if (seen) begin
                        angle_hold <= angle_hold - {{24{sm_q24[39]}}, sm_q24};
                        angle      <= angle_hold - {{24{sm_q24[39]}}, sm_q24};
                    end else begin
                        angle      <= angle_hold;
                    end
                    seen        <= 1'b1;
                    angle_valid <= !lost;
                    published   <= 1'b1;
                    cst         <= C_IDLE;
                end

                default: cst <= C_IDLE;
            endcase
        end
    end
endmodule
