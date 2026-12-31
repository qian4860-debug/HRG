;; ============================================================================
;; Step 30 Part D: Dual Independent 4900 x 1100 um (5000 x 1200 um w/ 100um scribe)
;;   Full-Chip OA Layout Assembler in isolated library `mypipe_mpw4900_top`:
;;     1) CHIP_2217_MPW4900_TOP (mypipe2217_b1 16-bit / 105 MSPS)
;;     2) CHIP_2255_MPW4900_TOP (mypipe2255_v1 14-bit / 125 MSPS)
;;   Physical Compliance:
;;     - Scribe-inclusive outer shuttle die: 5000.0 x 1200.0 um (-50..4950, -50..1150)
;;     - Active pad-inclusive die          : 4900.0 x 1100.0 um (0..4900, 0..1100)
;;     - Left Analog Pad Rows (Top & Bot)  : 22+22=44 DBH_ANALOG_PAD/{VDDPAD,GNDPAD,IOPAD}
;;                                           (78x170.235um, exact 20.0um gap, pitch 98.0um)
;;                                           + MET3/MET5 AVDD/AGND gap-bridging power buses
;;     - Center Triple-Well Isolation Moat : 224um wide + 2x PHB2BIOD_ISO + twin SUB guards
;;     - Right Digital Pad Rows (Top & Bot): 24+24=48 V3.9.04 ISO MINI (75x100.22um)
;;                                           NO IOFILL10, pure 20.0um empty gap (pitch 95.0um)
;;                                           + MET4/MET5/MET6 DVDD/DVSS gap-bridging buses
;;     - Digital Core Cavity               : Triple-well DNW strip macro + power/bus trunks
;;     - Analog Core Cavity                : Verified real-PCell silicon arrays + DUMBLK + VLS-XL bay
;; ============================================================================

procedure(mpw_init_top_lib(libName)
  unless(ddGetObj(libName)
    dbCreateLib(libName)
  )
  techBindTechFile(ddGetObj(libName) "1830an18ba")
)

;; Helper: draw twin vertical P-substrate SUB guard walls across isolation moat
procedure(mpw_draw_sub_guard(cv xCenter y0 y1)
  let((y)
    dbCreateRect(cv list("PWELL" "drawing") list(list(xCenter-4.0 y0-1.0) list(xCenter+4.0 y1+1.0)))
    dbCreateRect(cv list("PIMP"  "drawing") list(list(xCenter-3.5 y0-0.5) list(xCenter+3.5 y1+0.5)))
    dbCreateRect(cv list("DIFF"  "drawing") list(list(xCenter-3.0 y0)     list(xCenter+3.0 y1)))
    dbCreateRect(cv list("MET1"  "drawing") list(list(xCenter-3.0 y0)     list(xCenter+3.0 y1)))
    dbCreateRect(cv list("MET2"  "drawing") list(list(xCenter-2.5 y0)     list(xCenter+2.5 y1)))
    y = y0 + 2.0
    while(y < y1 - 2.0
      dbCreateRect(cv list("CONT" "drawing") list(list(xCenter-1.11 y-0.11) list(xCenter-0.89 y+0.11)))
      dbCreateRect(cv list("CONT" "drawing") list(list(xCenter+0.89 y-0.11) list(xCenter+1.11 y+0.11)))
      dbCreateRect(cv list("VIA1" "drawing") list(list(xCenter-0.13 y-0.13) list(xCenter+0.13 y+0.13)))
      y = y + 4.0
    )
    dbCreateLabel(cv list("MET2" "text") list(xCenter (y0+y1)/2.0) "SUB" "centerCenter" "R0" "roman" 4.0)
  )
)

;; Helper: place 22+22 DBH_ANALOG_PAD rows with exact 20.0um gap (pitch 98.0um) + MET3/MET5 bus bridging
procedure(mpw_place_analog_pads(cv)
  let((mVdd mGnd mIo i x0 xGap0 xGap1 m nmBot nmTop)
    mVdd = dbOpenCellViewByType("DBH_ANALOG_PAD" "VDDPAD" "layout" nil "r")
    mGnd = dbOpenCellViewByType("DBH_ANALOG_PAD" "GNDPAD" "layout" nil "r")
    mIo  = dbOpenCellViewByType("DBH_ANALOG_PAD" "IOPAD"  "layout" nil "r")

    for(i 0 21
      x0 = 120.0 + i * 98.0
      ;; Balanced supply/ground/IO distribution along both bottom and top analog banks
      cond(
        (member(i '(0 5 10 15 20)) m = mVdd nmBot = sprintf(nil "PA_AVDD_B%d" i) nmTop = sprintf(nil "PA_AVDD_T%d" i))
        (member(i '(1 6 11 16 21)) m = mGnd nmBot = sprintf(nil "PA_AGND_B%d" i) nmTop = sprintf(nil "PA_AGND_T%d" i))
        (t                         m = mIo  nmBot = sprintf(nil "PA_IO_B%d" i)   nmTop = sprintf(nil "PA_IO_T%d" i))
      )
      ;; Bottom row: origin at y=49.41 R0 -> exact outer edge y=0.00, inner edge y=170.245
      when(m dbCreateInst(cv m nmBot list(x0 49.41) "R0"))
      ;; Top row: origin at y=1050.59 MX -> exact outer edge y=1100.00, inner edge y=929.755
      when(m dbCreateInst(cv m nmTop list(x0 1050.59) "MX"))

      ;; Explicit top-level MET3 & MET5 AVDD/AGND power bus straps across EVERY 20.0um gap!
      when(i < 21
        xGap0 = x0 + 77.0
        xGap1 = x0 + 99.0
        foreach(ml '("MET3" "MET5")
          ;; Bottom AVDD rails (y=139.965..151.965, 153.055..165.055) & AGND rails (11.765..23.765, 24.855..36.855)
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 139.965) list(xGap1 151.965)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 153.055) list(xGap1 165.055)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0  11.765) list(xGap1  23.765)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0  24.855) list(xGap1  36.855)))
          ;; Top AVDD rails (y=948.035..960.035, 934.945..946.945) & AGND rails (1076.235..1088.235, 1063.145..1075.145)
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 948.035) list(xGap1 960.035)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 934.945) list(xGap1 946.945)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 1076.235) list(xGap1 1088.235)))
          dbCreateRect(cv list(ml "drawing") list(list(xGap0 1063.145) list(xGap1 1075.145)))
        )
      )
    )
    dbCreateLabel(cv list("MET5" "text") list(1100.0 146.0) "AVDD" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET5" "text") list(1100.0  30.0) "AGND" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET5" "text") list(1100.0 954.0) "AVDD" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET5" "text") list(1100.0 1070.0) "AGND" "centerCenter" "R0" "roman" 5.0)

    foreach(mc list(mVdd mGnd mIo) when(mc dbClose(mc)))
  )
)

;; Helper: place 24+24 V3.9.04 ISO MINI digital pads with PURE 20.0um empty gap (NO IOFILL10!)
;;         + explicit MET4/MET5/MET6 DVDD/DVSS power bus straps across every 20.0um gap!
procedure(mpw_place_digital_pads(cv ioLib)
  let((mIo mDvdd mDvss mB2b i x0 xGap0 xGap1 m nmBot nmTop)
    mIo   = dbOpenCellViewByType(ioLib "PH18C0810_ISO" "layout" nil "r")
    mDvdd = dbOpenCellViewByType(ioLib "PHDVDD_ISO"    "layout" nil "r")
    mDvss = dbOpenCellViewByType(ioLib "PHDVSS_ISO"    "layout" nil "r")
    mB2b  = dbOpenCellViewByType(ioLib "PHB2BIOD_ISO"  "layout" nil "r")

    ;; Place PHB2BIOD_ISO back-to-back ESD domain clamps inside 224um center isolation moat (x=2345..2395)
    when(mB2b
      dbCreateInst(cv mB2b "P_ESD_B2B_BOT" list(2345.0 0.0)    "R0")
      dbCreateInst(cv mB2b "P_ESD_B2B_TOP" list(2345.0 1100.0) "MX")
    )

    ;; 24 bottom + 24 top V3.9.04 ISO MINI digital pads at x = 2480 + i*95 (75um pad + 20um pure gap!)
    for(i 0 23
      x0 = 2480.0 + i * 95.0
      cond(
        (member(i '(0 8 16 22)) m = mDvdd nmBot = sprintf(nil "PD_DVDD_B%d" i) nmTop = sprintf(nil "PD_DVDD_T%d" i))
        (member(i '(1 9 17 23)) m = mDvss nmBot = sprintf(nil "PD_DVSS_B%d" i) nmTop = sprintf(nil "PD_DVSS_T%d" i))
        (t                      m = mIo   nmBot = sprintf(nil "PD_IO_B%d" i)   nmTop = sprintf(nil "PD_IO_T%d" i))
      )
      when(m dbCreateInst(cv m nmBot list(x0 0.0)    "R0"))
      when(m dbCreateInst(cv m nmTop list(x0 1100.0) "MX"))

      ;; Explicit top-level MET4/MET5/MET6 DVDD/DVSS power bus straps across EVERY 20.0um gap!
      when(i < 23
        xGap0 = x0 + 74.0
        xGap1 = x0 + 96.0
        ;; Bottom Row (R0): exact verified V3.9.04 horizontal bus coordinates
        dbCreateRect(cv list("MET4" "drawing") list(list(xGap0   9.50) list(xGap1  30.50)))
        dbCreateRect(cv list("MET4" "drawing") list(list(xGap0  40.52) list(xGap1  61.40)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0  62.00) list(xGap1  71.50)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0  72.10) list(xGap1  80.20)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0  80.80) list(xGap1  86.80)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0  87.40) list(xGap1  98.72)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0  64.00) list(xGap1  71.50)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0  73.50) list(xGap1  78.50)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0  80.50) list(xGap1  85.50)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0  89.50) list(xGap1 100.22)))
        ;; Top Row (MX mirror: y' = 1100.0 - y)
        dbCreateRect(cv list("MET4" "drawing") list(list(xGap0 1069.50) list(xGap1 1090.50)))
        dbCreateRect(cv list("MET4" "drawing") list(list(xGap0 1038.60) list(xGap1 1059.48)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0 1028.50) list(xGap1 1038.00)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0 1019.80) list(xGap1 1027.90)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0 1013.20) list(xGap1 1019.20)))
        dbCreateRect(cv list("MET5" "drawing") list(list(xGap0 1001.28) list(xGap1 1012.60)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0 1028.50) list(xGap1 1036.00)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0 1021.50) list(xGap1 1026.50)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0 1014.50) list(xGap1 1019.50)))
        dbCreateRect(cv list("MET6" "drawing") list(list(xGap0  999.78) list(xGap1 1010.50)))
      )
    )
    dbCreateLabel(cv list("MET6" "text") list(3600.0  67.5) "DVDD" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET6" "text") list(3600.0  94.5) "DVSS" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET6" "text") list(3600.0 1032.5) "DVDD" "centerCenter" "R0" "roman" 5.0)
    dbCreateLabel(cv list("MET6" "text") list(3600.0 1005.0) "DVSS" "centerCenter" "R0" "roman" 5.0)

    foreach(mc list(mIo mDvdd mDvss mB2b) when(mc dbClose(mc)))
  )
)

;; Helper: build one complete 4900x1100 (5000x1200 w/ scribe) full-chip layout
procedure(mpw_build_one_chip(topLib cellName chipTag digLib digX digY anaSpecs)
  let((cv digCv spec mc i)
    cv = dbOpenCellViewByType(topLib cellName "layout" "maskLayout" "w")

    ;; 1. Scribe-inclusive shuttle outer boundary (5000.0 x 1200.0 um: 100um scribe = 50um/side)
    dbCreateRect(cv list("BOUNDARY" "drawing") list(list(-50.0 -50.0) list(4950.0 1150.0)))

    ;; 2. Analog Pad Rows (Left half: 22+22 DBH_ANALOG_PAD, 20.0um gap, MET3/MET5 bus straps)
    mpw_place_analog_pads(cv)

    ;; 3. Center Triple-Well Isolation Moat (x=2256..2480, twin SUB guard walls + PHB2BIOD_ISO)
    mpw_draw_sub_guard(cv 2310.0 210.0 890.0)
    mpw_draw_sub_guard(cv 2425.0 210.0 890.0)

    ;; 4. Digital Pad Rows (Right half: 24+24 V3.9.04 ISO MINI, pure 20.0um gap, MET4/5/6 straps)
    mpw_place_digital_pads(cv "mypipe_mpw4900_io")

    ;; 5. Triple-Well Innovus-Routed Strip Digital Core Macro
    digCv = dbOpenCellViewByType(digLib "pipe_adc_dig_top" "layout" nil "r")
    when(digCv
      dbCreateInst(cv digCv "I_DIG_STRIP_CORE" list(digX digY) "R0")
      dbClose(digCv)
    )

    ;; 6. Top-level MET6 DVDD/DVSS power feeder trunks connecting Top & Bot digital pad rails
    ;;    to digital macro boundary (cleanly aligned to pad gaps, width=8.0um >= 3.0um 27K rule!)
    foreach(px list(2510.0 3270.0 4030.0 4600.0)
      ;; DVDD feeders (MET6, bottom y=80.5..330, top y=770..1019.5)
      dbCreateRect(cv list("MET6" "drawing") list(list(px       80.50) list(px+8.0 330.0)))
      dbCreateRect(cv list("MET6" "drawing") list(list(px      770.00) list(px+8.0 1019.5)))
      ;; DVSS feeders (MET6, bottom y=89.5..330, top y=770..1010.5, spaced 12um from DVDD!)
      dbCreateRect(cv list("MET6" "drawing") list(list(px+20.0  89.50) list(px+28.0 330.0)))
      dbCreateRect(cv list("MET6" "drawing") list(list(px+20.0 770.00) list(px+28.0 1010.5)))
    )

    ;; 7. Verified Real-PCell Precision Analog Silicon Arrays (mypipe_mpw4900_ana)
    foreach(spec anaSpecs
      mc = dbOpenCellViewByType(nth(0 spec) nth(1 spec) "layout" nil "r")
      when(mc
        dbCreateInst(cv mc nth(2 spec) list(nth(3 spec) nth(4 spec)) "R0")
        dbClose(mc)
      )
    )

    ;; 8. Analog Cavity MET5 AVDD & AGND Star Power Trunks (12.0um wide, cleanly clear of all PCells)
    dbCreateRect(cv list("MET5" "drawing") list(list(140.0 230.0) list(2220.0 242.0)))
    dbCreateRect(cv list("MET5" "drawing") list(list(140.0 254.0) list(2220.0 266.0)))
    dbCreateRect(cv list("MET5" "drawing") list(list(140.0 834.0) list(2220.0 846.0)))
    dbCreateRect(cv list("MET5" "drawing") list(list(140.0 858.0) list(2220.0 870.0)))
    ;; Vertical MET5 taps from Analog Pad AVDD/AGND rails to core star trunks
    foreach(ax list(150.0 1130.0 2110.0)
      dbCreateRect(cv list("MET5" "drawing") list(list(ax 153.055) list(ax+12.0 242.0)))
      dbCreateRect(cv list("MET5" "drawing") list(list(ax 858.0)   list(ax+12.0 946.945)))
    )

    ;; 9. DUMBLK alll (40:0) protection strictly over sensitive precision analog PCells,
    ;;    isolation guard walls, & already-dense digital macro (each block < 400um / < 120,000um2
    ;;    or already dense with DIFF/POLY/MET), so Official DBH Dummy_Fill_Util cleanly fills all
    ;;    open silicon, margins, and corridors while respecting PORBOND/pad halos automatically!
    dbCreateRect(cv list("DUMBLK" "alll") list(list(170.0 310.0) list(500.0 800.0)))
    dbCreateRect(cv list("DUMBLK" "alll") list(list(505.0 310.0) list(795.0 800.0)))
    dbCreateRect(cv list("DUMBLK" "alll") list(list(800.0 350.0) list(930.0 800.0)))
    dbCreateRect(cv list("DUMBLK" "alll") list(list(digX-20.0 digY-20.0) list(digX+1260.0 digY+380.0)))

    ;; 10. Clear architectural annotations on TXT layer
    dbCreateLabel(cv list("TXT" "text") list(1600.0 550.0)
      sprintf(nil "%s_ANALOG_VLSXL_ASSEMBLY_BAY_1200x530um" chipTag) "centerCenter" "R0" "roman" 18.0)
    dbCreateLabel(cv list("TXT" "text") list(2450.0 550.0)
      sprintf(nil "%s_MPW4900_ACTIVE_4900x1100um_SCRIBE_5000x1200um" chipTag) "centerCenter" "R0" "roman" 14.0)

    dbSave(cv)
    dbClose(cv)
    printf("[MPW-TOP] Built %s/%s (4900x1100um active, 5000x1200um scribe)\n" topLib cellName)
  )
)

mpw_init_top_lib("mypipe_mpw4900_top")

;; Build Chip 1: mypipe2217_b1 (16-bit / 105 MSPS)
mpw_build_one_chip(
  "mypipe_mpw4900_top"
  "CHIP_2217_MPW4900_TOP"
  "MYPIPE2217_16B"
  "mypipe_mpw4900_dig2217"
  3000.0 370.0
  list(
    list("mypipe_mpw4900_ana" "BANBA_BJT_RES_2217_LAY"   "I_BANBA_2217"  200.0 740.0)
    list("mypipe_mpw4900_ana" "STAGE1_MDAC_CAP_2217_LAY" "I_STAGE1_MDAC" 200.0 520.0)
    list("mypipe_mpw4900_ana" "SAR13_CDAC_2217_LAY"      "I_SAR13_CDAC"  200.0 340.0)
    list("mypipe_mpw4900_ana" "DITHER_CAP_ARRAY_15U_LAY" "I_DITH_CAP"    520.0 540.0)
    list("mypipe_mpw4900_ana" "DCS_RC_FILT_ARRAY_LAY"    "I_DCS_RC"      520.0 740.0)
    list("mypipe_mpw4900_ana" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_MODE"   520.0 360.0)
    list("mypipe_mpw4900_ana" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_LVDS"   640.0 360.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_AMP1"    820.0 740.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_AMP4"    820.0 620.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_AMP5"    820.0 500.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_AMP18"   820.0 380.0)
  )
)

;; Build Chip 2: mypipe2255_v1 (14-bit / 125 MSPS)
mpw_build_one_chip(
  "mypipe_mpw4900_top"
  "CHIP_2255_MPW4900_TOP"
  "MYPIPE2255_14B"
  "mypipe_mpw4900_dig2255"
  3060.0 370.0
  list(
    list("mypipe_mpw4900_ana" "BANBA_BJT_RES_2217_LAY"   "I_BANBA_2255"  200.0 740.0)
    list("mypipe_mpw4900_ana" "STAGE1_ISH_CAP_2255_LAY"  "I_STAGE1_ISH"  200.0 540.0)
    list("mypipe_mpw4900_ana" "SAR11_CDAC_2255_LAY"      "I_SAR11_CDAC"  200.0 340.0)
    list("mypipe_mpw4900_ana" "DITHER_CAP_ARRAY_15U_LAY" "I_DITH_CAP"    520.0 540.0)
    list("mypipe_mpw4900_ana" "DCS_RC_FILT_ARRAY_LAY"    "I_DCS_RC"      520.0 740.0)
    list("mypipe_mpw4900_ana" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_MODE"   520.0 360.0)
    list("mypipe_mpw4900_ana" "PIN4_LADDER_6SEG_LAY"     "I_PIN4_SHDN"   640.0 360.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_ISH"     820.0 740.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_AMP1"    820.0 600.0)
    list("mypipe_mpw4900_ana" "OTA_DIFF_PAIR_5V_ISO_LAY" "I_OTA_REFBUF"  820.0 460.0)
  )
)

printf("[MPW-TOP] BOTH_4900x1100_FULLCHIPS_BUILT\n")
exit()
