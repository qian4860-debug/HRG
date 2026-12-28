# `pipe_adc_dig_top` SPI Register Map & Pin-Strap Specification (`0x00–0x7F`)

- **Protocol**: 4-wire Mode-0 16-bit SPI (`CPOL=0, CPHA=0`), frame `{RW_N, ADDR[6:0], DATA[7:0]}` (`RW_N=0` write, `RW_N=1` read), compliant with ADI `AN-877` & `LTC2185`.
- **CDC & Atomicity**: All writes (`0x01–0x4F`) target `spi_sclk`-domain shadow registers with zero effect on live ADC operation. Writing `0x7F = 8'h01` toggles a single-bit handshake through a 3-FF synchronizer into `adc_clk`, committing the **entire** configuration atomically on one `adc_clk` edge.
- **Pin-Strap Defaults**: Sampled on reset / `sw_rst` (`0x00[7]=1`) from 4-level window comparator outputs `mode_pin[1:0]`, `lvds_pin[1:0]`, `dith_pin`, `rand_pin`:
  - `mode_pin`: `00` Offset/DCS-OFF, `01` Offset/DCS-ON, `10` 2'sComp/DCS-ON, `11` 2'sComp/DCS-OFF.
  - `lvds_pin`: `00` Full CMOS, `01` Demux CMOS (`DA/DB` + `Fs/2`), `10` LP-LVDS (`1.75 mA`), `11` Std-LVDS (`3.5 mA`).
  - `dith_pin = 1`: sets `DITH_EN=1`, `DITH_TPDF=1`, **`DITH_SUB_EN=1`** (`REG_DITHER = 8'h43`), guaranteeing analog dither is always matched with digital subtraction.

| Addr | Name | R/W | Reset (2255 / 2217) | Bit Fields |
|---|---|---|---|---|
| `0x00` | `REG_RESET_ID` | R/W | `0x05` / `0x07` | `[7]` Soft Reset (W, SC); `[6]` Clear Diagnostics (`BUBBLE`/`DONE_MISS`/`OF_STICKY`, W, SC); `[3:0]` Chip ID RO (`5`=2255, `7`=2217) |
| `0x01` | `REG_PWR_CTRL` | R/W | `0x00` | `[1:0]` `PWROFF` (`00` Normal, `10` Nap, `11` Sleep); `[2]` `GYRO_WIN_MODE`; `[3]` `LOW_LAT_EN` (3-cycle HRG_WA TDM bypass) |
| `0x02` | `REG_CLK_DCS` | R/W | pin | `[0]` `DCS_EN`; `[2:1]` `CLKPHASE` (`00`=0°, `01`=90°, `10`=180°, `11`=270°); `[3]` `CLKINV`; `[7:4]` `DCO_DLY[3:0]` |
| `0x03` | `REG_OUT_MODE` | R/W | pin | `[1:0]` `OUTMODE`; `[2]` `OUTOFF`; `[3]` `TERMON`; `[6:4]` `ILVDS[2:0]`; `[7]` `DDR_EN` |
| `0x04` | `REG_DATA_FMT` | R/W | pin | `[0]` `TWOSCOMP`; `[1]` `RAND_EN`; `[2]` `ABP_EN`; `[5:3]` `OUTTEST[2:0]`; `[6]` `GRAY_EN`; `[7]` `OF_MASK` |
| `0x05` | `REG_DITHER` | R/W | pin (`0x42`) | `[0]` `DITH_EN`; `[1]` `DITH_TPDF`; `[2]` `DITH_DWA_EN`; `[3]` `DITH_PN_G_EN`; `[5:4]` `DITH_AMP[1:0]`; `[6]` `DITH_SUB_EN` |
| `0x06` | `REG_CAL_CTRL` | R/W | `0x80` | `[0]` `CAL_BG_EN`; `[1]` `CAL_FREEZE`; `[2]` `CAL_LUT_EN`; `[3]` `CAL_GEAR_FAST`; `[7:4]` `MU_SHIFT[3:0]` (`k_eff = 8 + MU_SHIFT` in `8..23`) |
| `0x07–0x08` | `REG_USER_PAT` | R/W | `0xA55A` | 16-bit BIST custom pattern (`0x07` LSB, `0x08` MSB) |
| `0x10–0x12` | `W_S1_INIT` | R/W | `0x045300` / `0x06A5E8` | 24-bit signed `Q16.8` Stage-1 weight (`1107.0` for 2255, `1701.90625` for 2217) |
| `0x13–0x14` | `D_OS` | R/W | `0x22A0` / `0x0000` | 16-bit signed `Q12.4` DC offset trim (`+554.0` LSB for 2255 center align, `0.0` for 2217) |
| `0x15–0x16` | `ALPHA_INIT` | R/W | `0x4000` | 16-bit signed `Q2.14` initial dither subtraction gain (`1.0 = 0x4000`) |
| `0x17` | `CAL_LOAD_MASK` | R/W | `0x00` | `[0]` reload `W_S1` from `0x10..0x12` on `0x7F`; `[1]` reload `ALPHA` from `0x15..0x16` on `0x7F` |
| `0x18–0x25` | `W_SAR_TRIM[0..13]` | R/W | `0x00` | 14 × 8-bit signed `Q4.4` fine delta-trim added to each SAR bit nominal weight |
| `0x30–0x4F` | `LUT_S1[0..15]` | R/W | `0x000` | 16 × 12-bit signed `Q4.8` Stage-1 capacitor-mismatch trim table (2 bytes/entry, applied in B1 when `CAL_LUT_EN=1`) |
| `0x50–0x57` | `REG_STAT_RO` | RO | live | `0x50–51`: `DONE_MISS_CNT`; `0x52–53`: `BUBBLE_ERR_CNT`; `0x54`: `{OF_STICKY, CAL_CONV, DCS_LOCK, LOW_LAT_ACT, FSM[1:0], 2'b0}`; `0x55–56`: `ALPHA_LIVE[15:0]`; `0x57`: `W_S1_LIVE[23:16]` |
| `0x7F` | `REG_TRANSFER` | W(SC) | `0x00` | Write `0x01` to trigger single-cycle atomic shadow → active CDC commit |
