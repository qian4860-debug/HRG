# 配置寄存器与 16-bit SPI 实施契约

## 1. 帧与原子更新

- 16 个 SCLK：`{RW, ADDR[6:0], DATA[7:0]}`；`RW=1` 读，`RW=0` 写。
- 16-bit 帧仅含 7-bit 地址，因此线上地址范围 0x00–0x7F。计划中的逻辑
  `0xFF REG_TRANSFER` 使用 7-bit 别名 **0x7F**；写 data=0x01 触发整批快照提交。
- `REG_TRANSFER` 读回 0；RO 状态 0x50–0x57 通过双触发器同步后由 MISO 返回。
- CS 上升沿清移位计数/移位寄存器/MISO（同步系统的异步协议复位）；没有空闲 SCLK
  边沿也不影响下一帧。
- SPI 域写 `shadow[0:255]`；提交时把整组 `shadow` 在同一 SCLK 域复制到 `snap`，
  翻转 `req_tog`；adc_clk 域同步 2 级，检测到变化后一拍内 `active<=snap` 并回
  `ack_tog`。SPI 域用 2 级同步 ack，ack 回来前忽略新的 transfer。`snap` 在整次
  握手中稳定，所以多 bit 数据总线只在源稳定窗口被采样（stable-data MCP）。
- 验证：`tb_spi_cdc_stress.sv` 1000 次随机相位/周期，写入后未 transfer 的 active
  扰动=0，提交时中间混合码=0，readback=1000/1000，最终 PASS。

## 2. 可写寄存器（shadow 复位默认由 Pin-Strap 决定）

| 地址 | 名称 | 位域 |
|---|---|---|
| 0x01 | PWR_CTRL | [1:0] PWROFF；[2] GYRO_WIN_MODE；[3] LOW_LAT_EN（仅保留） |
| 0x02 | CLK_DCS | [0] DCS_EN（MODE level1/2 默认 1）；[2:1] CLKPHASE；[3] CLKINV；[7:4] DCO_DLY |
| 0x03 | OUT_MODE | [1:0] OUTMODE 00 FullCMOS/01 Demux/10 LP-LVDS/11 Std-LVDS；[2] OUTOFF；[3] TERMON；[6:4] ILVDS；[7] DDR_EN |
| 0x04 | DATA_FMT | [0] TWOSCOMP；[1] RAND_EN；[2] ABP_EN；[5:3] OUTTEST；[6] GRAY_EN；[7] OF_MASK |
| 0x05 | DITHER | [0] DITH_EN；[1] DITH_TPDF；[2] DITH_DWA_EN；[5:4] DITH_AMP；[6] DITH_SUB_EN；bit3 保留 |
| 0x06 | CAL_CTRL | [0] CAL_BG_EN；[1] CAL_FREEZE；[2] CAL_LUT_EN；[3] CAL_GEAR_FAST；[7:4] MU_SHIFT（RTL 钳 4…15） |
| 0x07 | USER_PAT_L | 用户码[7:0]，复位 0x5A |
| 0x08 | USER_PAT_H | 用户码[15:8]，复位 0xA5 |

## 3. 只读

| 地址 | 内容 |
|---|---|
| 0x00 | [3:0] CHIP ID：2255=4'h5，2217=4'h7；[7:4]=0 |
| 0x50–0x51 | DONE_MISS_CNT 小端 |
| 0x52–0x53 | BUBBLE_ERR_CNT 小端 |
| 0x54 | {OF_STICKY[7], CAL_CONVERGED[6], DCS_LOCKED[5], 0[4], FSM_STATE[3:2], 2'b00} |
| 0x55–0x57 | 预留，读 0 |

0x10–0x4F 的计划权值/LUT 区在 `shadow/active[0:255]` 中保留但当前 B3 自动校准只
更新 alpha_q16 与 W1_q16；顶层 B1 的 LUT_S1 端口 tie 0，没有前台拟合写回引擎。

## 4. Pin-Strap 默认（与 LTC2255/2217 手册一致性）

- MODE level 0: Offset Binary + DCS Off；1: Offset Binary + DCS On；2: 2's Complement
  + DCS On；3: 2's Complement + DCS Off。
- LVDS level 0/1/2/3 分别 Full-Rate CMOS / 1:2 Demux CMOS / LP-LVDS / Standard LVDS。
- DITH 高使能，内部默认 TPDF；RAND 高使能，默认 `D[N−1:1] ^= D0`。
- SHDN/OE: SHDN=0/OE=0 Normal；OE=1 仅输出 Hi-Z；SHDN=1/OE=0 Nap（BG 保）；
  SHDN=1/OE=1 Sleep（BG 关）。SPI PWROFF=10/11 可覆盖成 Nap/Sleep。

## 5. 维护调试口

`dbg_we/dbg_addr/dbg_wdata` 与 adc_clk 同步，直接写 `active` 字节；`dbg_addr=0xFF`
被忽略。该口用于向量加载，不经过 shadow/CDC。SPI 是独立可用的真实串行配置路径。
