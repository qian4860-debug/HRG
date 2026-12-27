# B9 配置契约：202610acc `3channels_newspi` 新版本 SPI

## 1. 采用的上游栈

B9 不再使用本项目早先自写的 16-bit `{RW, 8-bit ADDR, DATA}` 帧，也不使用
`spi_original` 旧版。`rtl/core/spi_202610acc_new/` 原样引入
`anqi@192.168.1.3:/mnt/data/anqi/202610acc/3channels_newspi/src/` 下的：

- `spiReg/spiRegSlave.v`：**2026-11-11 新版本**，带 `readOutByteCnt[3:0]`、
  `readOutData[111:0]`、MSB 对齐 readout frame 修正；
- `spiReg/rwRegPG2.v`：3×112-byte 寄存器文件；
- `fifo/asyncFifo.v`、`fifoTPRAM.v`、`wCtlr.v`、`rCtrl.v`：异步 FIFO CDC 依赖。

来源路径、修改时间、SHA-256 与新版相对旧版的差异逐项记在
[`rtl/core/spi_202610acc_new/README.md`](../rtl/core/spi_202610acc_new/README.md)。
这些源码未作功能修改；`adc_cfg_spi_top.v` 是实例化它们并映射 ADC 配置的项目胶合层。

## 2. 协议（本轮 B9 配置为 burstMode=0、RWMixEn=0）

- 每个 CS 帧 2 字节（16 SCLK）：首字节 `{RW, ADDR[6:0]}`（RW=1 读、0 写），
  第二字节为写数据或读回数据；与上游 `SPIRegPG2_tb_utils.svh` 的 `spiWrite/spiRead`
  相同。SCLK 上升沿从机采 MOSI，下降沿更新 MISO；主控上升沿后采样 MISO。
- 三个 112-byte 页：0x00–0x6F。写 0x70 的低2位选页（上游 `exRegFile[0]`），
  读/写 0x71–0x7F 为上游定义的直接 RO 窗口；0xF0 是上游新版的 readout 指令。
- 写路径：`SPIRegSlave.rwFifoWEn/rwFifoWData ({1'b0,ins[6:0],data})`
  → 以 `nSck=~spi_sclk` 为写时钟的 `AsyncFifo` → `sysClk=adc_clk` 域
  `RWRegPG2.regFile[page][addr]`。读回通过 `rwRegAddr→rwRegData` 组合返回。
- **不是多字节原子事务**：新版本通过异步 FIFO 逐字节落入寄存器文件；一次写多字节
  时中间状态可被 adc_clk 看到，需要原子切换的系统级寄存器应另外采用安全写入协议。
  旧 0xFF Shadow Transfer/7-bit 别名规则已随旧自写 SPI 一并移除。
- SPI 写入需等 CDC/FIFO 提交后才在 `cfg_bus`/读回可见。上游实现 FIFO 深度16；
  B9 固定非 burst、普通单字节读写的常用路径。VCS 压力 TB 每次写后等待并验证
  `cfg_bus`，1000 次随机相位/SCLK 周期 8000 字节写与1000次读回全部通过。
- `rwRegPG2` 的 `intWEn` 内部写口在复位后由 B9 小 FSM 使用，将 Pin-Strap 默认值
  逐字节写入 page0 地址1…8（约24个 adc_clk）；此间主机不应发起 SPI 写。之后 SPI
  成为唯一真实配置源。

## 3. Page0 ADC 数字外围配置（0x01–0x08）

| 地址 | 名称 | 位域 |
|---|---|---|
| 0x01 | PWR_CTRL | [1:0] PWROFF；[2] GYRO_WIN_MODE；[3] LOW_LAT_EN（仅保留） |
| 0x02 | CLK_DCS | [0] DCS_EN（MODE level1/2 默认1）；[2:1] CLKPHASE；[3] CLKINV；[7:4] DCO_DLY |
| 0x03 | OUT_MODE | [1:0] OUTMODE 00 FullCMOS/01 Demux/10 LP-LVDS/11 Std-LVDS；[2] OUTOFF；[3] TERMON；[6:4] ILVDS；[7] DDR_EN |
| 0x04 | DATA_FMT | [0] TWOSCOMP；[1] RAND_EN；[2] ABP_EN；[5:3] OUTTEST；[6] GRAY_EN；[7] OF_MASK |
| 0x05 | DITHER | [0] DITH_EN；[1] DITH_TPDF；[2] DITH_DWA_EN；[5:4] DITH_AMP；[6] DITH_SUB_EN；bit3 保留 |
| 0x06 | CAL_CTRL | [0] CAL_BG_EN；[1] CAL_FREEZE；[2] CAL_LUT_EN；[3] CAL_GEAR_FAST；[7:4] MU_SHIFT（RTL 钳4…15） |
| 0x07 | USER_PAT_L | 用户码[7:0]，Pin 默认复位0x5A |
| 0x08 | USER_PAT_H | 用户码[15:8]，Pin 默认复位0xA5 |

Page0 其余字节、Page1、Page2 是上游 3×112-byte 可读写寄存器文件（本轮未映射更多
ADC 功能；0x10–0x4F 权值/LUT 在线写回仍未实现）。B3 自动校准只更新 `alpha_q16`
与 `W1_q16`，B1 LUT_S1 端口顶层 tie 0。

## 4. 新版本直接 RO 窗口

上游 `SPIRegSlave` 把读地址 0x71–0x7F 直接映射到 `roRegData[119:0]` 的字节0…14。
B9 赋值：

| 读地址 | `roRegData` 字节 | 内容 |
|---|---:|---|
| 0x71–0x72 | 0,1 | DONE_MISS_CNT 小端 |
| 0x73–0x74 | 2,3 | BUBBLE_ERR_CNT 小端 |
| 0x75 | 4 | {OF_STICKY, CAL_CONVERGED, DCS_LOCKED, 0, FSM_STATE[1:0], 2'b00} |
| 0x76 | 5 | CHIP_ID：2255=0x05，2217=0x07 |
| 0x77–0x7F | 6…14 | 0 |

旧版的 0x00 复位 ID 与0x50–0x57 RO 地址不再使用。新版本 `0x70` 读是 readout 数据
帧（B9 暂 tie `readOutData=0`, `readOutByteCnt=14`）；上游原版 `tb_spi_frame.v`
（原样引入）用 14/11/8 byte验证其 MSB-aligned 修正。B9 没在本轮启用 burstMode=1。

## 5. Pin-Strap 默认与调试口

- MODE level 0: Offset Binary + DCS Off；1: Offset Binary + DCS On；2: 2's Complement
  + DCS On；3: 2's Complement + DCS Off。
- LVDS level 0/1/2/3 分别 Full-Rate CMOS / 1:2 Demux CMOS / LP-LVDS / Standard LVDS。
- DITH 高使能，默认 TPDF；RAND 高使能，默认 `D[N−1:1] ^= D0`。
- SHDN/OE: SHDN=0/OE=0 Normal；OE=1 仅输出 Hi-Z；SHDN=1/OE=0 Nap（BG保）；
  SHDN=1/OE=1 Sleep。SPI PWROFF=10/11 覆盖 Nap/Sleep。

`dbg_we/dbg_addr/dbg_wdata` 是向量测试专用并行维护口：写地址0x01–0x08 的镜像
`dbg_bank`，并置粘滞 `dbg_override`，使 `cfg_bus` 走该覆盖而不是 SPI page0。
它不经过新 SPI；一旦置位直到复位都不回到 SPI 配置。`dbg_addr=0xFF` 不再有特殊
含义。真实芯片/SPI 回归中 `dbg_we=0`，配置全部来自202610acc新版寄存器文件。
