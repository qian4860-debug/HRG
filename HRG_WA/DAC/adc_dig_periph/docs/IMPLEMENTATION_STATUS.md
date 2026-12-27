# 门禁执行记录（2026-12-27）

本文件只记录本轮实际执行过的门禁。环境：Windows 本机 MATLAB 25.1.0.2943329
R2025a；服务器 `anqi@192.168.1.3` 的 Synopsys VCS O-2018.09-SP2
（`g++-4.8/gcc-4.8`）与 DC L-2016.03-SP1，标准单元库
`DBH_1830AN18BA_HD1P8V_ISO_SS_1P62V_125C.db`。

## 2026-12-27 变更：B9 SPI 改用 202610acc `3channels_newspi` 新版本

按用户后续指示 “SPI采用202610acc中的新版本”，B9 已替换为此前自写的旧 SPI 协议：
`rtl/core/spi_202610acc_new/` 原样引入2026-11-11 `spiRegSlave.v`（`readOutByteCnt[3:0]`、
`readOutData[111:0]` MSB对齐修正）与 `rwRegPG2.v`、`AsyncFifo/FIFO_TPRAM/WCtrl/RCtrl`；
`adc_cfg_spi_top.v` 直接实例化 `SPIRegSlave`+`RWRegPG2`。原版上游 SHA-256/差异及新协议
见 [REGISTER_MAP.md](REGISTER_MAP.md) 和 `rtl/core/spi_202610acc_new/README.md`。

- 新 SPI 为 burstMode=0 两字节帧 `{RW,ADDR[6:0]}+data/dummy`、三页112-byte寄存器、
  0x70页选、0x71–0x7F直接 RO；写经异步 FIFO 到 sysClk 寄存器文件，读回来自同一文件。
  旧的 16-bit 7-bit地址/0xFF shadow原子transfer不再存在；新版本是逐字节提交，不能声称
  多字节原子切换。Pin-Strap默认由B9上电小FSM通过 `RWRegPG2.intWEn` 装入 page0 字节1…8。
- `results/rtl/vcs_202610acc_newspi/summary.txt`：vectors 12/12 **219,264 样本0误**
  仍通过（debug overlay路径）；新SPI压力 `SPI_202610ACC_NEW trials=1000 bytes=8000
  reads=1000 boot_err=0 transient_err=0 write_err=0 read_err=0 page_err=0`；
  上游原版 `tb_spi_frame` N=3/2/1 readoutByteCnt=14/11/8 的 **pass=33 fail=0**；
  RX/B8/B7 回归仍全PASS。共5个VCS测试平台，均用 `rtl/tb/run_vcs_all.sh`
  的202610acc VCS参数。
- 新的RO窗口：0x71–0x72 DONE_MISS、0x73–0x74 BUBBLE、0x75状态、0x76 CHIP_ID、
  0x77–0x7F 0；旧0x00 ID/0x50–0x57 RO地址停用。`LOW_LAT_EN`、LUT写回等其它未完成项
  不因SPI更换而改变。
- 新版SPI的DC复综合（同步更新 `results/rtl/dc_2255_8p0ns`、`dc_2255_8p5ns`）：
  8.0 ns 关键路径8.02 ns、**WNS −0.39 ns / TNS −7.22 ns / 31条违例**、面积386,328.86 μm²、
  leaf17603/FF3711；8.5 ns 关键路径8.19 ns、**WNS/TNS0、hold0、无违例**、面积383,303.87 μm²、
  leaf17360/FF3711。`u_b9` 260.5k μm²（68%），其中 `RWRegPG2` 243.2k μm²（63.4%）
  为新版三页寄存器文件+异步FIFO带来的面积。8.0/8.5 报告均为包含 vendored SPI 源文件的
  完整综合，无 unresolved reference。下文的旧QoR表是SPI替换前的历史记录，最终口径以本段为准。

## 2026-12-27 复跑确认：沿用 `202610acc` 的 VCS 调用方法

按用户新指示再次核对 `/mnt/data/anqi/202610acc/1channel/IC/vcs/Makefile` 的编译参数，
`rtl/tb/run_vcs_all.sh` 已补齐为同款：`-cpp g++-4.8 -cc gcc-4.8 -LDFLAGS
-Wl,--no-as-needed -full64 -notice -debug_acc+all -j8 -timescale=1ns/1ps -sverilog
-rdynamic -fgp +vcs+lic+wait`，并在 `VERDI_HOME` 存在时加 Verdi
`novas.tab/pli.a`。在 `anqi@192.168.1.3` 上通过
`/home/anqi/workspace/anqi/dsh/env.sh` 加载 VCS/Verdi 环境后，对四个 TB 全新编译并重跑，
结果仍为：

- `vectors`：12/12 PASS，219,264 样本 0 误码；
- `spi_cdc`：1000 trials、0 torn/value/readback 错误；
- `rx_loopback`：65,536×4 穷举 0 误，PN9/PN23 回环与注错计数通过；
- `b8_b7_directed`：Nap/Wake/DCS/Gyro/clear 与 B7 全模式通过。

工作目录：`/home/anqi/workspace/aq_pipeline/adc_dig_periph_build/work_vcs_202610acc_method/`；
日志归档：`results/rtl/vcs_202610acc_method/summary.txt`。VCS 二进制与许可证均正常，
本次不是复用旧结果，而是 `VCS_RC=0 / SIM_RC=0 / overall exit=0` 的重新编译仿真。

## M0–M5

运行命令与日志：`results/m0_oa_replay.json`、`m1_dither.json`、`m2_lms.json`、
`m3_emi.json`、`m4_interface.json`、`matlab_summary.json`、`vectors/regression/manifest.json`。

1. M0：`all_pass=true`。2255 主文件固定/浮点 SINAD 70.8050/70.8050 dB，SFDR
   79.6776/79.6776 dBc，最大码差0.0000 LSB；2217 主文件 SINAD 79.9356/79.9356 dB，
   SFDR 87.8955/87.8955 dBc，最大码差0.00075 LSB。最终RNE整数化后的差异见根 README 第4.6条。
2. M1：主门禁通过：−25 dBFS TPDF amp3 SFDR 提升8.3594 dB（阈值≥8），SNDR变化
   +0.0216 dB（噪底未升）。−20/−1 dBFS提升6.81/4.92 dB，不宣称全电平≥8。
   该实验刻意外置于**理想16-bit RNE量化器+真实B2码序列**，`dwa_ok=true`（thermometer
   计数/指针步进），但无模拟电容失配，故DWA对SFDR与TPDF相同是预期的，不作模拟收益结论。
3. M2：`gates` 全true；alpha0.75/0.90/1.10 →1.000000；W1 ±1.5%→最坏0.00189 LSB；
   联合后台残余RMS 6.018→0.0149 LSB（52.12 dB功率降低），foreground/frozen不降。
   这是残余误差域与系数更新域数据，不是完整电路后仿。
4. M3：4×65536穷举编解码0误码；中轨 imbalance 14→2 (7×)；
   −40 dBFS surrogate最大杂散抑制 ABP23.76 dB/RAND66.11 dB/组合46.09 dB；
   −1 dBFS为7.55/21.20/32.64 dB。−40 dBFS全正弦峰值同向不平衡仅13→4 (3.25×)。
   一阶unit-current模型没有封装RLC，不把其66 dB当作LTC实测/手册10–15 dB的证明。
5. M4：B4 RNE/OF/格式、B6 PN9=511与PN23=8,388,607 bit period、并行对齐、
   B7 Demux/LVDS控制、B8 startup/Nap/Wake/DCS/Gyro clear、B9 16/16 pin-strap通过。
   其中B8复位从WAKE开始，M4记录“active at call12，输出状态为WAKE的拍数11”，
   从释放Nap到active的总采样调用为5(含进入WAKE那一拍)，实际WAKE输出状态4拍。
6. M5：12组冻结，合计219,264样本；SHA-256在 manifest 内。长LMS向量200,000拍。

## RTL/R0–R4 实际仿真

脚本 `rtl/tb/run_vcs_all.sh`，日志 `results/rtl/vcs_final/summary.txt`：

- 顶层 scoreboard 12/12 PASS，219,264样本误差0，所有 valid 时序逐拍吻合。
  两个chip实例分别验证2255 latency5、2217 latency7；scoreboard同时比 data、OF、
  DA/DB data+OF+oen、LVDS mode、电流选择、终端、DDR标志。
- `tb_spi_cdc_stress`：1000 trials PASS；0 torn/0 value/0 readback错误；
  ID、8个RO状态字节、随机shadow readback均通过。
- `tb_rx_loopback_bist`：16-bit码×4模式穷举0误；PN9锁599词后人为注错1次计数器+1、
  lock清；PN23抽检100,000词，ERR0并lock。脚本整体PASS。
- `tb_b8_fsm_b7_if`：Nap/Wake计数、pipeline clear、DCS、Gyro、Hi-Z、DCS off/on、
  B7 Full/Demux/LVDS/DDR/outoff PASS。
- 编译日志无 Error；TB 有意注入错字并改锁，所以 RX 日志里的“errors=1”是负向自检
  结果，`RX_LOOPBACK errors=0`才是最终判据。

## R4 综合/时序：部分达成，未可称125MHz签核

运行目录 `/home/anqi/workspace/aq_pipeline/adc_dig_periph_build/work_dc_2255*`，
证据：`results/rtl/dc_2255_8p0ns/` 与 `dc_2255_8p5ns/` 的 `qor.rpt`、`timing_max.rpt`、
`timing_min.rpt`、`constraint.rpt`、`check_post.rpt`。最终 RTL 经过：
1) 乘加改为移位加/平衡树；2) B1/B2/B3/B4 必要数据宽度缩到32/33-bit，保持全部向量逐位一致。

结果：
- `adc_clk` 8.0 ns（125 MHz），high map effort：critical8.07 ns，slack **−0.44 ns**，
  TNS−8.64 ns；不能用这一约束报告时序通过。
- `adc_clk` 8.5 ns（117.65 MHz）：slack0.00 ns、TNS0、violating paths0，hold违例0；
  area 228,054.94 μm²，leaf cells10959，sequential1736，无 DC latch错误。
- 8ns跑出的面积为231,492.62 μm²，leaf11061。
- DC log 的 max-transition/cap违例仍存在吗？见 `constraint.rpt`；8.5ns报告
  “This design has no violated constraints.” 8ns只用于证明未达标，不用于签核。
- 未执行：Vivado 2025.1 Artix-7 OOC（工具缺失）、布局布线后网表仿真、
  2217参数单独综合、用真实晶体管OA核的Cadence AMS整芯联调、功耗后仿、DFT/MBIST插入。

## 明确的未完成项

- `LOW_LAT_EN` 2–3 拍低延迟旁路未实现（RTL bit 保留）。
- B3 自动化仅 alpha/W1；LUT_S1 输入存在但顶层接0，无前台拟合/16项写回。
- B9高地址权重/LUT区没有完整按计划0x10–0x4F实现可写ADC功能映射；新版 SPI 的
  3×112-byte RW寄存器文件都物理可读写，但仅 page0 地址1…8映射到ADC数字外围配置。
- B7 90°/270°相移与真实Pad/LVDS/DAC/DCS模拟宏未由数字RTL实现（计划也划归模拟宏，
  但整芯物理联调未做）。
- M1未引入OA晶体管失配/比较器失调；M2不是全核心瞬态；M3不是封装IBIS。计划中
  “复现LTC2217手册全部曲线”没有完成，不可把本包数字/行为结果当作硅实测。
