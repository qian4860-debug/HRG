# Frozen Golden Vector Protocol (`vectors/regression/`)

Each of the 14 regression suites (`v01..v14`) consists of three plain hexadecimal text files generated strictly by `matlab/core/adc_periph_cycle_step.m` (zero floating-point operations in the golden output path) and locked with SHA-256 digests in `vectors/regression/manifest.json`.

## 1. `<name>.cfg.hex` (16-bit SPI Programming Sequence)
- **Line 0**: `N_SPI` (16-bit unsigned count of SPI commands following).
- **Lines `1..N_SPI`**: `{1'b0, ADDR[6:0], DATA[7:0]}` written over real 4-wire Mode-0 SPI; the final command is always `7F01` (`REG_TRANSFER = 0x01`) triggering atomic shadow commit.

## 2. `<name>.in.hex` (32-bit Per-Cycle Input Word)
| Bits | Field | Description |
|---|---|---|
| `[0]` | `in_valid` | Sample valid strobe |
| `[1]` | `sar_done` | Asynchronous SAR completion flag (`0` triggers `done_miss_cnt++`) |
| `[16:2]` | `s1_code[14:0]` | 2255: `[3:0]` 4-bit signed Stage-1; 2217: `[14:0]` 15-bit thermometer code |
| `[30:17]` | `sar_bits[13:0]` | 2255: `[11:0]` 12-bit redundant SAR; 2217: `[13:0]` 14-bit redundant SAR |
| `[31]` | `0` | Reserved |

## 3. `<name>.exp.hex` (64-bit Per-Cycle Expected Observation Word)
| Bits | Field | Description |
|---|---|---|
| `[15:0]` | `out_data[15:0]` | Zero-extended 14b/16b primary output bus |
| `[16]` | `out_of` | Primary overflow flag (after `OF_MASK`) |
| `[32:17]` | `da_data[15:0]` | Port A data (Full CMOS / even samples in Demux CMOS) |
| `[33]` | `da_of` | Port A overflow flag |
| `[49:34]` | `db_data[15:0]` | Port B data (odd samples in Demux CMOS / DDR LVDS) |
| `[50]` | `db_of` | Port B overflow flag |
| `[51]` | `da_oen` | Port A output enable |
| `[52]` | `db_oen` | Port B output enable (`0` / Hi-Z in Full-Rate CMOS) |
| `[53]` | `lvds_mode_en` | LVDS driver macro enable |
| `[56:54]` | `lvds_curr_sel[2:0]` | LVDS current setting (`1`=1.75 mA, `2`=3.5 mA, or SPI `ILVDS`) |
| `[57]` | `lvds_term_on` | Internal 100 Ω LVDS termination enable |
| `[58]` | `ddr_lvds_mode` | 2:1 DDR LVDS mode flag |
| `[59]` | `out_valid` | Output valid flag (`5` cyc 2255, `7` cyc 2217, `3` cyc `LOW_LAT_EN`) |
| `[60]` | `clkout_div2` | Synchronous `Fs/2` clock divider flip-flop output |
| `[61]` | `clkout_is_demux` | IO clock-pad Demux/DDR `Fs/2` select |
| `[62]` | `clkout_pol` | IO clock-pad polarity invert (`CLKINV ^ CLKPHASE[1]`) |
| `[63]` | `clkout_quad_en` | IO clock-pad 90°/270° quadrature tap select (`CLKPHASE[0]`) |
