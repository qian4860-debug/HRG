# SPI 采用 202610acc 新版本（原样引入）

用户指示“SPI采用202610acc中的新版本”，本轮不再使用 `DAC/adc_dig_periph` 早先自写的
16-bit `RW+7-bit ADDR+8-bit DATA` SPI 协议，也不再使用 `spi_original` 的旧版。
B9 现直接实例化 202610acc `3channels_newspi` 新版本 SPI 栈。

上游根：`anqi@192.168.1.3:/mnt/data/anqi/202610acc/3channels_newspi/src/`

| 本目录文件 | 上游路径 | 上游修改时间 (UTC) | SHA-256 |
|---|---|---|---:|
| `spiRegSlave.v` | `spiReg/spiRegSlave.v` | 2026-11-11 14:34 | `a0da995bf059e35d826102255e530971771e50e7244d5fc555ea0a8918a91877` |
| `rwRegPG2.v` | `spiReg/rwRegPG2.v` | 2026-09-01 05:44 | `9e10345a341638ef9bd9cf6f9ab928df1f8fa4d68704740f0a3162d1d3433395` |
| `asyncFifo.v` | `fifo/asyncFifo.v` | 2026-10-09 | `93c4b495f9cc6e72dd4028d7f50b5011e4e8be383ed24d39ec560da86fa6ba8f` |
| `fifoTPRAM.v` | `fifo/fifoTPRAM.v` | 2026-10-09 | `b584609398d4e96df072fab38fe2743aaad06a8db542a9146ad6b95789db40bf` |
| `rCtrl.v` | `fifo/rCtrl.v` | 2026-10-09 | `2634c8b3de12feddb19fb16324b7949589dc09eeb5e395dde290c690b0d767ff` |
| `wCtlr.v` | `fifo/wCtlr.v` | 2026-10-09 | `0855d6a297e758f3865a5437c57ffd6add0cbb9dcf9337e05293becf4b40b28e` |

`spiRegSlave.v` 是相对 `1channel_comp` 旧版（2026-10-09）的新版差异：新增
`readOutByteCnt[3:0]`，`readOutData` 固定为 `[111:0]` MSB 对齐，`readOutIdx=14-curInsByteCnt`，
`readOutByteCnt` 限定读帧返回字节数；`3channels_newspi` 与其同期 `3channels_comp` 的该文件
字节相同。

所有 `.v` 与上游逐字节相同，没有针对本项目修改。上游新 SPI 的协议是：

- `burstMode=0`：2 字节单寄存器帧；首字节 `{RW,ADDR[6:0]}`（RW 高1为读），
  第二字节为写数据/读回数据。3 个 112-byte 页 0x00–0x6F，内部 `0x70` 为页选，
  0x71–0x7F 为只读寄存器；`spiReadCheck`/SPI monitor 的使用方式见
  `SPIRegPG2_tb_utils.svh`。
- `burstMode=1`：写为地址/数据交替，读/写可按 `RWMixEn`；`readOutByteCnt` 用于
  `0xF0` 的 MSB 对齐 112-bit readout frame。本轮 B9 使用 `burstMode=0` 的普通
  `{RW,ADDR7}` 帧，与 `SPIRegPG2_tb_test_basic.svh` 的 `spiWrite/spiRead` 相同；
  `0xF0` 新版本行为由上游 `tb_spi_frame.v` 原测试保留回归。
- 写数据通过 `rwFifoWEn/rwFifoWData` → `RWRegPG2` 内部 `AsyncFifo` → `sysClk`
  的 `regFile[page][addr]`，读返回 `rwRegData` 来自同一 regFile；不再有本项目早先
  自写的 0xFF shadow 原子 transfer，也不再有旧 `{RW,8-bit ADDR,data}` 17-bit/旧
  16-bit 别名规则。

`rwRegPG2.v` 依赖的 `AsyncFifo/FIFO_TPRAM/WCtrl/RCtrl` 一并原样引入。B9 的
`adc_cfg_spi_top` 直接实例化本目录 `SPIRegSlave` + `RWRegPG2`，没有另写替代 SPI。
