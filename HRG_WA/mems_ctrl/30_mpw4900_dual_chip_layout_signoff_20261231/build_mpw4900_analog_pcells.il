;; ============================================================================
;; Step 30 Part B: Procedural Real DBH 1830an18ba Foundry PCell Analog Layouts
;;   Isolated OA library: `mypipe_mpw4900_ana` (ZERO touch to 8 golden OA libs!)
;;   Builds ALL 9 precision matched analog silicon sub-blocks for BOTH chips:
;;     Shared (2217 & 2255):
;;       1) PIN4_LADDER_6SEG_LAY      : 8x res_pp1_hsr_1k (2ux20u) 4-level strap divider
;;       2) DITHER_CAP_ARRAY_15U_LAY  : 15+15 cap_mim_1f (4ux4u) DWA differential dither DAC
;;       3) DCS_RC_FILT_ARRAY_LAY     : 4x res_pp1_hsr_1k + 2x cap_mim_1f (10ux10u) diff RC
;;       4) OTA_DIFF_PAIR_5V_ISO_LAY  : 4x pch_svt_iso_5p0v (0.6u/10u x4) A-B-B-A DNW diff pair
;;     mypipe2217_b1 (16-bit / 105 MSPS) core arrays:
;;       5) BANBA_BJT_RES_2217_LAY    : 3x3 common-centroid pnp_v_5v_4x4 (1:8) + 6x res_pp1_hsr_1k
;;       6) SAR13_CDAC_2217_LAY       : 14+14 cap_mim_1f (7.5ux7.5u) diff SAR13 CDAC
;;       7) STAGE1_MDAC_CAP_2217_LAY  : 16+16 cap_mim_1f (10ux10u) quad-centroid P-N-N-P MDAC
;;     mypipe2255_v1 (14-bit / 125 MSPS) core arrays:
;;       8) SAR11_CDAC_2255_LAY       : 12+12+2 cap_mim_1f (4.785ux4.785u) split-bridge SAR11 CDAC
;;       9) STAGE1_ISH_CAP_2255_LAY   : 10+10 cap_mim_1f (10ux10u) G1=4.000 (8+2) ISH/S1 array
;; ============================================================================

procedure(mpw_init_lib(libName)
  unless(ddGetObj(libName)
    dbCreateLib(libName)
  )
  techBindTechFile(ddGetObj(libName) "1830an18ba")
)

;; Helper: place a DRC-safe single cut via (0.26x0.26) with >=0.80x0.80 metal landing pads
procedure(mpw_via_pad(cv x y viaLayer botMet topMet)
  dbCreateRect(cv list(botMet   "drawing") list(list(x-0.40 y-0.40) list(x+0.40 y+0.40)))
  dbCreateRect(cv list(viaLayer "drawing") list(list(x-0.13 y-0.13) list(x+0.13 y+0.13)))
  dbCreateRect(cv list(topMet   "drawing") list(list(x-0.40 y-0.40) list(x+0.40 y+0.40)))
)

;; Helper: place a DRC-safe via WITHOUT overwriting existing tight botMet (only draws topMet pad)
procedure(mpw_via_top_only(cv x y viaLayer topMet)
  dbCreateRect(cv list(viaLayer "drawing") list(list(x-0.13 y-0.13) list(x+0.13 y+0.13)))
  dbCreateRect(cv list(topMet   "drawing") list(list(x-0.40 y-0.40) list(x+0.40 y+0.40)))
)

;; Helper: stacked M1->M4 via pillar at (x, y) with 0.80x0.80 pads on every metal (minArea>=0.64um2)
procedure(mpw_via_m1_to_m4(cv x y)
  mpw_via_pad(cv x y "VIA1" "MET1" "MET2")
  mpw_via_pad(cv x y "VIA2" "MET2" "MET3")
  mpw_via_pad(cv x y "VIA3" "MET3" "MET4")
)

;; ----------------------------------------------------------------------------
;; 1. PIN4_LADDER_6SEG_LAY (Shared)
;; ----------------------------------------------------------------------------
procedure(mpw_build_pin4_ladder(libName)
  let((cv x0 pitch i rName)
    cv = dbOpenCellViewByType(libName "PIN4_LADDER_6SEG_LAY" "layout" "maskLayout" "w")
    pitch = 6.0
    for(i 0 7
      x0 = i * pitch
      rName = cond((i == 0 "RD_L") (i == 7 "RD_R") (t sprintf(nil "R%d" i-1)))
      dbCreateParamInstByMasterName(cv "1830an18ba" "res_pp1_hsr_1k" "layout" rName
        list(x0 0.0) "R0" 1
        list(list("segW" "float" 2.0e-6) list("segL" "float" 20.0e-6) list("segments" "int" 1)))
    )
    dbCreateRect(cv list("MET1" "drawing") list(list(0.0 -0.84) list(8.0 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -0.84) list(0.2 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -0.84) list(-1.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 20.34) list(0.2 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(42.0 -0.84) list(45.6 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(45.0 -2.80) list(45.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(42.0 20.34) list(45.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(45.6 -2.20)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(-1.0 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(6.0 20.34) list(14.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(12.0 -0.84) list(20.0 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(18.0 20.34) list(26.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(24.0 -0.84) list(32.0 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(30.0 20.34) list(38.0 20.84)))
    dbCreateLabel(cv list("MET1" "text") list(7.0  -0.59) "VSS"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(10.0 20.59) "V16"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(22.0 20.59) "V12"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(34.0 20.59) "V56"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(37.0 -0.59) "VDD33" "centerCenter" "R0" "roman" 0.4)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/PIN4_LADDER_6SEG_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 2. DITHER_CAP_ARRAY_15U_LAY (Shared)
;; ----------------------------------------------------------------------------
procedure(mpw_build_dither_cap(libName)
  let((cv i x0 yP yN xLast)
    cv = dbOpenCellViewByType(libName "DITHER_CAP_ARRAY_15U_LAY" "layout" "maskLayout" "w")
    yP = 0.0 yN = 16.0
    for(i 0 14
      x0 = i * 13.0
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CP%d" i) list(x0 yP) "R0" 1
        list(list("fw" "float" 4.0e-6) list("l" "float" 4.0e-6)))
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CN%d" i) list(x0 yN) "R0" 1
        list(list("fw" "float" 4.0e-6) list("l" "float" 4.0e-6)))
      dbCreateLabel(cv list("MET4" "text") list(x0+2.0 yP-0.53) sprintf(nil "BP%d" i) "centerCenter" "R0" "roman" 0.4)
      dbCreateLabel(cv list("MET4" "text") list(x0+2.0 yN+4.53) sprintf(nil "BN%d" i) "centerCenter" "R0" "roman" 0.4)
    )
    xLast = 14 * 13.0 + 3.55
    dbCreateRect(cv list("MET6" "drawing") list(list(0.45 yP+0.45) list(xLast yP+3.55)))
    dbCreateRect(cv list("MET6" "drawing") list(list(0.45 yN+0.45) list(xLast yN+3.55)))
    dbCreateLabel(cv list("MET6" "text") list(2.0 yP+2.0) "VIP" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET6" "text") list(2.0 yN+2.0) "VIN" "centerCenter" "R0" "roman" 0.8)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/DITHER_CAP_ARRAY_15U_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 3. DCS_RC_FILT_ARRAY_LAY (Shared US7432752B1 Analog DCS Matched Diff RC)
;;    4x res_pp1_hsr_1k (2u x 20u: RD_L, RP, RN, RD_R) + 2x cap_mim_1f (10u x 10u: CP, CN)
;;    RP: INP -> FILTP (tied to CP.MINUS via M1->M4); RN: INN -> FILTN (tied to CN.MINUS via M1->M4)
;;    CP.PLUS & CN.PLUS strapped on MET6 -> VSS_CAP; dummies RD_L/RD_R tied to VSS_CAP via M1->M6?
;;    Even cleaner: tie RD_L/RD_R to VSS_DUM (M1) and CP.PLUS/CN.PLUS to VSS_CAP (MET6), or tie both to VSS!
;;    Let's tie CP.PLUS/CN.PLUS -> VSS (MET6), RD_L/RD_R -> VSS_RES (MET1) for zero VIA5 needed!
;; ----------------------------------------------------------------------------
procedure(mpw_build_dcs_rc(libName)
  let((cv i x0 rName)
    cv = dbOpenCellViewByType(libName "DCS_RC_FILT_ARRAY_LAY" "layout" "maskLayout" "w")
    for(i 0 3
      x0 = i * 6.0
      rName = nth(i '("RD_L" "RP" "RN" "RD_R"))
      dbCreateParamInstByMasterName(cv "1830an18ba" "res_pp1_hsr_1k" "layout" rName
        list(x0 0.0) "R0" 1
        list(list("segW" "float" 2.0e-6) list("segL" "float" 20.0e-6) list("segments" "int" 1)))
    )
    ;; Tie dummies RD_L (x=0) & RD_R (x=18) PLUS+MINUS to bottom VSS_DUM rail (y=-2.8..-2.2)
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(21.6 -2.20)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(-1.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -0.84) list(0.4 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 20.34) list(0.4 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(21.0 -2.80) list(21.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(19.6 -0.84) list(21.6 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(19.6 20.34) list(21.6 20.84)))

    ;; Place CP (x=28, y=10) & CN (x=48, y=10) cap_mim_1f (10u x 10u)
    ;; MINUS MET4 frame: CP=(27.11..38.89, 9.11..20.89), CN=(47.11..58.89, 9.11..20.89)
    ;; PLUS MET6: CP=(28.44..37.56, 10.44..19.56), CN=(48.44..57.56, 10.44..19.56)
    dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" "CP" list(28.0 10.0) "R0" 1
      list(list("fw" "float" 10.0e-6) list("l" "float" 10.0e-6)))
    dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" "CN" list(48.0 10.0) "R0" 1
      list(list("fw" "float" 10.0e-6) list("l" "float" 10.0e-6)))

    ;; Connect RP.PLUS (x=6..8, y=20.34..20.84) -> M1->M4 at (7.0, 20.59) -> MET4 to CP.MINUS top bar (x=27.11..38.89, y=20.17..20.89)
    mpw_via_m1_to_m4(cv 7.0 20.59)
    dbCreateRect(cv list("MET4" "drawing") list(list(6.60 20.19) list(28.0 20.89)))

    ;; Connect RN.PLUS (x=12..14, y=20.34..20.84) -> extend M1 up to y=23.5 -> M1->M4 at (13.0, 23.5) -> MET4 over to x=53.0 -> down to CN.MINUS top bar (y=20.17..20.89)
    dbCreateRect(cv list("MET1" "drawing") list(list(12.5 20.34) list(13.5 23.90)))
    mpw_via_m1_to_m4(cv 13.0 23.50)
    dbCreateRect(cv list("MET4" "drawing") list(list(12.60 23.10) list(53.40 23.90)))
    dbCreateRect(cv list("MET4" "drawing") list(list(52.60 20.17) list(53.40 23.90)))

    ;; Strap CP.PLUS & CN.PLUS together on MET6 (4.0 um wide >= 3.0 um thick top metal min width)
    dbCreateRect(cv list("MET6" "drawing") list(list(28.44 13.0) list(57.56 17.0)))

    ;; Terminal labels
    dbCreateLabel(cv list("MET1" "text") list(7.0  -0.59) "INP"     "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(13.0 -0.59) "INN"     "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET4" "text") list(20.0 20.54) "FILTP"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET4" "text") list(30.0 23.50) "FILTN"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET6" "text") list(43.0 15.00) "VSS_CAP" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET1" "text") list(10.0 -2.50) "VSS_DUM" "centerCenter" "R0" "roman" 0.4)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/DCS_RC_FILT_ARRAY_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 4. OTA_DIFF_PAIR_5V_ISO_LAY (Shared 5.0V Triple-Well DNW A-B-B-A Diff Pair)
;;    4x pch_svt_iso_5p0v (l=0.6u, fw=10.0u, fingers=4, drawISO=TRUE, tap=Detached, leftTap=TRUE)
;;    M1A(x=0) & M1B(x=54) = INP / OUTN; M2A(x=18) & M2B(x=36) = INN / OUTP
;;    All 4 Sources -> TAIL (MET2); All 4 ISO -> AVDD (MET1); Outer P-sub bar -> SUB (MET1)
;; ----------------------------------------------------------------------------
procedure(mpw_build_ota_diff_pair(libName)
  let((cv i x0 nm xs)
    cv = dbOpenCellViewByType(libName "OTA_DIFF_PAIR_5V_ISO_LAY" "layout" "maskLayout" "w")
    xs = list(0.0 18.0 36.0 54.0)
    for(i 0 3
      x0 = nth(i xs)
      nm = nth(i '("M1A" "M2A" "M2B" "M1B"))
      dbCreateParamInstByMasterName(cv "1830an18ba" "pch_svt_iso_5p0v" "layout" nm
        list(x0 0.0) "R0" 1
        list(list("l" "float" 0.6e-6) list("fw" "float" 10.0e-6) list("fingers" "float" 4.0)
             list("drawISO" "string" "TRUE") list("tap" "string" "Detached") list("leftTap" "string" "TRUE")))

      ;; Source fingers (MET1 at x0-0.48..-0.06, x0+1.80..2.22, x0+4.08..4.50, y=0..10):
      ;; Drop down to local MET1 bar at y=-1.4..-0.8 (clearance to D at y=0 is 0.80um!)
      dbCreateRect(cv list("MET1" "drawing") list(list(x0-0.48 -1.40) list(x0-0.06 0.20)))
      dbCreateRect(cv list("MET1" "drawing") list(list(x0+1.80 -1.40) list(x0+2.22 0.20)))
      dbCreateRect(cv list("MET1" "drawing") list(list(x0+4.08 -1.40) list(x0+4.50 0.20)))
      dbCreateRect(cv list("MET1" "drawing") list(list(x0-0.48 -1.40) list(x0+4.50 -0.80)))
      mpw_via_pad(cv x0+2.01 -1.10 "VIA1" "MET1" "MET2")

      ;; Gate poly fingers (x0+0..0.6, 1.14..1.74, 2.28..2.88, 3.42..4.02, y=10.22):
      ;; Strap on POLY bar y=10.20..11.20, CONT at (x0+2.01, 10.70), MET1 pad + VIA1 -> MET2
      dbCreateRect(cv list("POLY" "drawing") list(list(x0+0.00 10.20) list(x0+4.02 11.20)))
      dbCreateRect(cv list("CONT" "drawing") list(list(x0+1.90 10.59) list(x0+2.12 10.81)))
      dbCreateRect(cv list("MET1" "drawing") list(list(x0+1.61 10.30) list(x0+2.41 11.10)))
      mpw_via_pad(cv x0+2.01 10.70 "VIA1" "MET1" "MET2")

      ;; Drain fingers (MET1 at x0+0.66..1.08, x0+2.94..3.36, y=0..10):
      ;; Lift both D fingers to MET2 at y=5.0, then connect via MET3 to OUTN (M1A/M1B) or OUTP (M2A/M2B)
      mpw_via_top_only(cv x0+0.87 5.00 "VIA1" "MET2")
      mpw_via_top_only(cv x0+3.15 5.00 "VIA1" "MET2")
      dbCreateRect(cv list("MET2" "drawing") list(list(x0+0.47 4.60) list(x0+3.55 5.40)))
      if(i == 0 || i == 3 then
        ;; OUTN bus at y=3.0 on MET3
        dbCreateRect(cv list("MET2" "drawing") list(list(x0+1.61 2.60) list(x0+2.41 5.40)))
        mpw_via_pad(cv x0+2.01 3.00 "VIA2" "MET2" "MET3")
      else
        ;; OUTP bus at y=7.0 on MET3
        dbCreateRect(cv list("MET2" "drawing") list(list(x0+1.61 4.60) list(x0+2.41 7.40)))
        mpw_via_pad(cv x0+2.01 7.00 "VIA2" "MET2" "MET3")
      )

      ;; Gate bus routing on MET2/MET3: M1A/M1B -> INP (MET3 y=12.4), M2A/M2B -> INN (MET2 y=10.7)
      if(i == 0 || i == 3 then
        dbCreateRect(cv list("MET2" "drawing") list(list(x0+1.61 10.30) list(x0+2.41 12.80)))
        mpw_via_pad(cv x0+2.01 12.40 "VIA2" "MET2" "MET3")
      )

      ;; ISO ring extension down to shared AVDD MET1 rail at y=-3.8..-3.1
      dbCreateRect(cv list("MET1" "drawing") list(list(x0-3.69 -3.80) list(x0-3.19 -2.80)))
      ;; Also tie internal ISO tap (x0-1.32..-0.90, y=0..10) down to y=-3.8..-3.1 on MET1?
      ;; Wait: MET1 at x0-1.32..-0.90 drops straight down clearing S (x0-0.48) by 0.42um!
      dbCreateRect(cv list("MET1" "drawing") list(list(x0-1.32 -3.80) list(x0-0.90 0.20)))
    )

    ;; Horizontal buses strapping all 4 transistors cleanly!
    ;; TAIL (MET2, y=-1.50..-0.70, x=1.61..56.41)
    dbCreateRect(cv list("MET2" "drawing") list(list(1.61 -1.50) list(56.41 -0.70)))
    ;; OUTN (MET3, y=2.60..3.40, x=1.61..56.41)
    dbCreateRect(cv list("MET3" "drawing") list(list(1.61 2.60) list(56.41 3.40)))
    ;; OUTP (MET3, y=6.60..7.40, x=19.61..38.41)
    dbCreateRect(cv list("MET3" "drawing") list(list(19.61 6.60) list(38.41 7.40)))
    ;; INP (MET3, y=12.00..12.80, x=1.61..56.41)
    dbCreateRect(cv list("MET3" "drawing") list(list(1.61 12.00) list(56.41 12.80)))
    ;; INN (MET2, y=10.30..11.10, x=19.61..38.41)
    dbCreateRect(cv list("MET2" "drawing") list(list(19.61 10.30) list(38.41 11.10)))
    ;; AVDD (ISO ring MET1 bus, y=-3.80..-3.10, x=-3.69..53.10)
    dbCreateRect(cv list("MET1" "drawing") list(list(-3.69 -3.80) list(53.10 -3.10)))

    ;; External P-substrate tie bar (SUB) well outside DNW (y=-4.2) at y=-9.5..-7.5
    dbCreateRect(cv list("PWELL" "drawing") list(list(-5.0 -10.5) list(63.0 -6.5)))
    dbCreateRect(cv list("DIFF"  "drawing") list(list(-4.0  -9.5) list(62.0 -7.5)))
    dbCreateRect(cv list("PIMP"  "drawing") list(list(-4.5 -10.0) list(62.5 -7.0)))
    dbCreateRect(cv list("MET1"  "drawing") list(list(-4.0  -9.5) list(62.0 -7.5)))
    for(i 0 15
      let((cx)
        cx = -2.0 + i * 4.0
        dbCreateRect(cv list("CONT" "drawing") list(list(cx-0.11 -8.61) list(cx+0.11 -8.39)))
      )
    )

    ;; Labels
    dbCreateLabel(cv list("MET2" "text") list(29.0 -1.10) "TAIL" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET3" "text") list(29.0  3.00) "OUTN" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET3" "text") list(29.0  7.00) "OUTP" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET3" "text") list(29.0 12.40) "INP"  "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET2" "text") list(29.0 10.70) "INN"  "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET1" "text") list(25.0 -3.45) "AVDD" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET1" "text") list(29.0 -8.50) "SUB"  "centerCenter" "R0" "roman" 0.5)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/OTA_DIFF_PAIR_5V_ISO_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 5. BANBA_BJT_RES_2217_LAY (1:8 Common-Centroid 3x3 PNP + Matched Banba Res Bank)
;;    Left (0..32, 0..32): 3x3 pnp_v_5v_4x4 (center=Q1 1x, outer 8=Q2 8x)
;;    Right (42..72, 0..20): 6x res_pp1_hsr_1k (RD_L, R_CTAT1, R_PTAT, R_CTAT2, R_OUT, RD_R)
;;    Connections:
;;      Q1.E -> VE1 -> R_CTAT1.PLUS (R_CTAT1.MINUS -> GND_SUB)
;;      Q2.E -> VE2 -> R_PTAT.PLUS  (R_PTAT.MINUS -> VPTAT -> R_CTAT2.PLUS, R_CTAT2.MINUS -> GND_SUB)
;;      R_OUT: VBG_OUT -> GND_SUB (precision Banba output scaling branch)
;;      All 9 Collectors + All 9 Bases -> GND_SUB!
;; ----------------------------------------------------------------------------
procedure(mpw_build_banba_core(libName)
  let((cv ix iy x0 y0 qName i rx rName)
    cv = dbOpenCellViewByType(libName "BANBA_BJT_RES_2217_LAY" "layout" "maskLayout" "w")
    ;; 3x3 common-centroid pnp_v_5v_4x4 (pitch 12.0um, each 8.2x8.2)
    for(iy 0 2
      for(ix 0 2
        x0 = ix * 12.0
        y0 = iy * 12.0
        qName = if(ix == 1 && iy == 1 "Q1" sprintf(nil "Q2_%d_%d" ix iy))
        dbCreateInstByMasterName(cv "1830an18ba" "pnp_v_5v_4x4" "layout" qName list(x0 y0) "R0")

        ;; Collector C (MET1 outer bottom y0+0.42..0.92): drop stub at x0+3.8..4.4 to row C-bus y0-1.4..-0.6
        dbCreateRect(cv list("MET1" "drawing") list(list(x0+3.80 y0-1.40) list(x0+4.40 y0+0.72)))

        ;; Base B (U-shaped MET1 solid bottom bar y0+1.26..1.68, x0+1.26..6.94): VIA1 at (x0+4.10, y0+1.47)
        mpw_via_top_only(cv x0+4.10 y0+1.47 "VIA1" "MET2")

        ;; Emitter E (MET1 center 2.1..6.1): VIA1 + MET2 + VIA2 -> MET3 at (x0+4.10, y0+4.10)
        mpw_via_pad(cv x0+4.10 y0+4.10 "VIA1" "MET1" "MET2")
        mpw_via_pad(cv x0+4.10 y0+4.10 "VIA2" "MET2" "MET3")
      )
      ;; Row Collector MET1 bus (y0-1.4..-0.6, x=-2.0..30.0)
      dbCreateRect(cv list("MET1" "drawing") list(list(-2.0 iy*12.0-1.40) list(30.0 iy*12.0-0.60)))
      ;; Row Base MET2 bus (y0+1.07..1.87, x=3.70..34.40)
      dbCreateRect(cv list("MET2" "drawing") list(list(3.70 iy*12.0+1.07) list(34.40 iy*12.0+1.87)))
    )
    ;; Tie 3 Collector MET1 rows on left vertical trunk (x=-2.0..-1.0) + bottom trunk down to y=-3.2..-2.2
    dbCreateRect(cv list("MET1" "drawing") list(list(-2.0 -3.20) list(-1.0 23.40)))
    ;; Tie 3 Base MET2 rows on right vertical trunk (x=33.6..34.4) down to y=-2.7 -> VIA1 -> GND_SUB MET1 trunk!
    dbCreateRect(cv list("MET2" "drawing") list(list(33.60 -3.10) list(34.40 25.87)))
    mpw_via_pad(cv 34.00 -2.70 "VIA1" "MET1" "MET2")
    dbCreateRect(cv list("MET1" "drawing") list(list(-2.0 -3.20) list(76.0 -2.20)))

    ;; Emitter Q2 (outer 8) ring on MET3:
    ;; Bottom row y=4.1 (x=3.7..28.5), Top row y=28.1 (x=3.7..28.5), Left col x=4.1 (y=3.7..28.5), Right col x=28.1 (y=3.7..28.5)
    dbCreateRect(cv list("MET3" "drawing") list(list(3.70  3.70) list(28.50  4.50)))
    dbCreateRect(cv list("MET3" "drawing") list(list(3.70 27.70) list(28.50 28.50)))
    dbCreateRect(cv list("MET3" "drawing") list(list(3.70  3.70) list( 4.50 28.50)))
    dbCreateRect(cv list("MET3" "drawing") list(list(27.70 3.70) list(28.50 28.50)))
    ;; Route Q2.E (VE2) out on MET3 from (28.1, 28.1) to R_PTAT.PLUS at x=55.0 (via M3->M1 drop)
    dbCreateRect(cv list("MET3" "drawing") list(list(27.70 27.70) list(55.40 28.50)))
    dbCreateRect(cv list("MET3" "drawing") list(list(54.60 20.19) list(55.40 28.50)))
    mpw_via_pad(cv 55.00 20.59 "VIA2" "MET2" "MET3")
    mpw_via_pad(cv 55.00 20.59 "VIA1" "MET1" "MET2")

    ;; Route Q1.E (VE1) out on MET4 from center (16.1, 16.1) cleanly OVER the MET3 Q2 ring to R_CTAT1.PLUS at x=49.0!
    mpw_via_pad(cv 16.10 16.10 "VIA3" "MET3" "MET4")
    dbCreateRect(cv list("MET4" "drawing") list(list(15.70 15.70) list(49.40 16.50)))
    dbCreateRect(cv list("MET4" "drawing") list(list(48.60 15.70) list(49.40 21.00)))
    mpw_via_m1_to_m4(cv 49.00 20.59)

    ;; Matched Banba resistor bank at x = 42, 48, 54, 60, 66, 72 (6x res_pp1_hsr_1k 2u x 20u)
    ;; RD_L(42), R_CTAT1(48), R_PTAT(54), R_CTAT2(60), R_OUT(66), RD_R(72)
    for(i 0 5
      rx = 42.0 + i * 6.0
      rName = nth(i '("RD_L" "R_CTAT1" "R_PTAT" "R_CTAT2" "R_OUT" "RD_R"))
      dbCreateParamInstByMasterName(cv "1830an18ba" "res_pp1_hsr_1k" "layout" rName
        list(rx 0.0) "R0" 1
        list(list("segW" "float" 2.0e-6) list("segL" "float" 20.0e-6) list("segments" "int" 1)))
    )
    ;; Tie dummies RD_L(42) & RD_R(72) PLUS+MINUS -> GND_SUB bottom bar (y=-3.2..-2.2)
    dbCreateRect(cv list("MET1" "drawing") list(list(40.4 -3.20) list(41.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(40.4 -0.84) list(42.4 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(40.4 20.34) list(42.4 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(75.0 -3.20) list(75.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(73.6 -0.84) list(75.6 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(73.6 20.34) list(75.6 20.84)))

    ;; Tie R_CTAT1.MINUS(48), R_CTAT2.MINUS(60), R_OUT.MINUS(66) to bottom GND_SUB bar
    dbCreateRect(cv list("MET1" "drawing") list(list(48.5 -3.20) list(49.5 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(60.5 -3.20) list(61.5 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(66.5 -3.20) list(67.5 -0.34)))

    ;; Connect R_PTAT.MINUS(54..56, -0.84..-0.34) -> VPTAT -> R_CTAT2.PLUS(60..62, 20.34..20.84) via MET2 jump
    mpw_via_pad(cv 55.00 -0.59 "VIA1" "MET1" "MET2")
    mpw_via_pad(cv 61.00 20.59 "VIA1" "MET1" "MET2")
    dbCreateRect(cv list("MET2" "drawing") list(list(54.60 -1.00) list(58.40 -0.20)))
    dbCreateRect(cv list("MET2" "drawing") list(list(57.60 -1.00) list(58.40 21.00)))
    dbCreateRect(cv list("MET2" "drawing") list(list(57.60 20.20) list(61.40 21.00)))

    ;; Labels
    dbCreateLabel(cv list("MET1" "text") list(20.0 -2.70) "GND_SUB" "centerCenter" "R0" "roman" 0.6)
    dbCreateLabel(cv list("MET4" "text") list(36.0 16.10) "VE1"     "centerCenter" "R0" "roman" 0.6)
    dbCreateLabel(cv list("MET3" "text") list(42.0 28.10) "VE2"     "centerCenter" "R0" "roman" 0.6)
    dbCreateLabel(cv list("MET2" "text") list(58.0 10.00) "VPTAT"   "centerCenter" "R0" "roman" 0.6)
    dbCreateLabel(cv list("MET1" "text") list(67.0 20.59) "VBG_OUT" "centerCenter" "R0" "roman" 0.5)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/BANBA_BJT_RES_2217_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 6. SAR13_CDAC_2217_LAY (14+14 cap_mim_1f 7.5ux7.5u Diff SAR13 CDAC)
;; ----------------------------------------------------------------------------
procedure(mpw_build_sar13_cdac_2217(libName)
  let((cv i x0 yP yN xLast)
    cv = dbOpenCellViewByType(libName "SAR13_CDAC_2217_LAY" "layout" "maskLayout" "w")
    yP = 0.0 yN = 20.0
    for(i 0 13
      x0 = i * 16.0
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CP%d" i) list(x0 yP) "R0" 1
        list(list("fw" "float" 7.5e-6) list("l" "float" 7.5e-6)))
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CN%d" i) list(x0 yN) "R0" 1
        list(list("fw" "float" 7.5e-6) list("l" "float" 7.5e-6)))
      dbCreateLabel(cv list("MET4" "text") list(x0+3.75 yP-0.53) sprintf(nil "BP%d" i) "centerCenter" "R0" "roman" 0.5)
      dbCreateLabel(cv list("MET4" "text") list(x0+3.75 yN+8.03) sprintf(nil "BN%d" i) "centerCenter" "R0" "roman" 0.5)
    )
    xLast = 13 * 16.0 + 7.06
    dbCreateRect(cv list("MET6" "drawing") list(list(0.44 yP+1.75) list(xLast yP+5.75)))
    dbCreateRect(cv list("MET6" "drawing") list(list(0.44 yN+1.75) list(xLast yN+5.75)))
    dbCreateLabel(cv list("MET6" "text") list(4.0 yP+3.75) "SUM_P" "centerCenter" "R0" "roman" 1.0)
    dbCreateLabel(cv list("MET6" "text") list(4.0 yN+3.75) "SUM_N" "centerCenter" "R0" "roman" 1.0)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/SAR13_CDAC_2217_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 7. STAGE1_MDAC_CAP_2217_LAY (16+16 cap_mim_1f 10ux10u Quad-Centroid P-N-N-P)
;;    4 rows (y = 0 [P0..7], 22 [N0..7], 44 [N8..15], 66 [P8..15]), 8 cols (pitch 20um)
;;    MET6 vertical straps on far left (x=-6..-2 -> SUM_P) and far right (x=156..160 -> SUM_N)
;; ----------------------------------------------------------------------------
procedure(mpw_build_stage1_mdac_2217(libName)
  let((cv r c x0 y0 isP idx nm)
    cv = dbOpenCellViewByType(libName "STAGE1_MDAC_CAP_2217_LAY" "layout" "maskLayout" "w")
    for(r 0 3
      y0 = r * 22.0
      isP = (r == 0 || r == 3)
      for(c 0 7
        x0 = c * 20.0
        idx = if(r == 0 || r == 1 c c+8)
        nm = sprintf(nil "%s%d" if(isP "CP" "CN") idx)
        dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" nm
          list(x0 y0) "R0" 1
          list(list("fw" "float" 10.0e-6) list("l" "float" 10.0e-6)))
        dbCreateLabel(cv list("MET4" "text") list(x0+5.0 y0-0.53)
          sprintf(nil "%s%d" if(isP "SP" "SN") idx) "centerCenter" "R0" "roman" 0.6)
      )
      ;; Row horizontal 4.0um MET6 top-plate rail
      if(isP then
        dbCreateRect(cv list("MET6" "drawing") list(list(-6.0 y0+3.0) list(149.56 y0+7.0)))
      else
        dbCreateRect(cv list("MET6" "drawing") list(list(0.44 y0+3.0) list(160.0  y0+7.0)))
      )
    )
    ;; Vertical MET6 trunk connecting row 0 & row 3 (SUM_P) on left, row 1 & row 2 (SUM_N) on right
    dbCreateRect(cv list("MET6" "drawing") list(list(-6.0  3.0) list(-2.0 73.0)))
    dbCreateRect(cv list("MET6" "drawing") list(list(156.0 25.0) list(160.0 51.0)))
    dbCreateLabel(cv list("MET6" "text") list(-4.0  38.0) "SUM_P" "centerCenter" "R0" "roman" 1.2)
    dbCreateLabel(cv list("MET6" "text") list(158.0 38.0) "SUM_N" "centerCenter" "R0" "roman" 1.2)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/STAGE1_MDAC_CAP_2217_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 8. SAR11_CDAC_2255_LAY (12+12+2 cap_mim_1f 4.785ux4.785u Split-Bridge CDAC)
;;    Cols 0..5 = MSB bank (6 units), Col 6 = Bridge MIM (C_brg=4.785u: PLUS=MSB, MINUS=LSB!),
;;    Cols 7..12 = LSB bank (6 units); exact Step-21/23 OA split-bridge architecture!
;; ----------------------------------------------------------------------------
procedure(mpw_build_sar11_cdac_2255(libName)
  let((cv i x0 yP yN)
    cv = dbOpenCellViewByType(libName "SAR11_CDAC_2255_LAY" "layout" "maskLayout" "w")
    yP = 0.0 yN = 18.0
    for(i 0 12
      x0 = i * 14.0
      let((nmP nmN)
        nmP = cond((i < 6 sprintf(nil "CMP%d" i)) (i == 6 "CB_P") (t sprintf(nil "CLP%d" i-7)))
        nmN = cond((i < 6 sprintf(nil "CMN%d" i)) (i == 6 "CB_N") (t sprintf(nil "CLN%d" i-7)))
        dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" nmP list(x0 yP) "R0" 1
          list(list("fw" "float" 4.785e-6) list("l" "float" 4.785e-6)))
        dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" nmN list(x0 yN) "R0" 1
          list(list("fw" "float" 4.785e-6) list("l" "float" 4.785e-6)))
        unless(i == 6
          let((bitIdx)
            bitIdx = if(i < 6 i i-1)
            dbCreateLabel(cv list("MET4" "text") list(x0+2.39 yP-0.53) sprintf(nil "BP%d" bitIdx) "centerCenter" "R0" "roman" 0.4)
            dbCreateLabel(cv list("MET4" "text") list(x0+2.39 yN+5.31) sprintf(nil "BN%d" bitIdx) "centerCenter" "R0" "roman" 0.4)
          )
        )
      )
    )
    ;; MSB top-plate MET6 bus spans cols 0..6 (includes CB_P.PLUS & CB_N.PLUS!)
    dbCreateRect(cv list("MET6" "drawing") list(list(0.84 yP+0.84) list(6*14.0+3.945 yP+3.945)))
    dbCreateRect(cv list("MET6" "drawing") list(list(0.84 yN+0.84) list(6*14.0+3.945 yN+3.945)))
    ;; LSB top-plate MET6 bus spans cols 7..12 (3.105um wide); bridge CB_P.MINUS (MET4) exposed as BRG_P
    ;; and LSB top-plate exposed as LSB_P (connected cleanly via external SAR11 bridge switch / VIA5!)
    dbCreateRect(cv list("MET6" "drawing") list(list(7*14.0+0.84 yP+0.84) list(12*14.0+3.945 yP+3.945)))
    dbCreateRect(cv list("MET6" "drawing") list(list(7*14.0+0.84 yN+0.84) list(12*14.0+3.945 yN+3.945)))
    dbCreateLabel(cv list("MET6" "text") list(2.4 yP+2.4)       "MSB_P" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET6" "text") list(2.4 yN+2.4)       "MSB_N" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET4" "text") list(6*14.0+2.4 yP-0.53) "BRG_P" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET4" "text") list(6*14.0+2.4 yN+5.31) "BRG_N" "centerCenter" "R0" "roman" 0.5)
    dbCreateLabel(cv list("MET6" "text") list(7*14.0+2.4 yP+2.4) "LSB_P" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET6" "text") list(7*14.0+2.4 yN+2.4) "LSB_N" "centerCenter" "R0" "roman" 0.8)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/SAR11_CDAC_2255_LAY\n" libName)
  )
)

;; ----------------------------------------------------------------------------
;; 9. STAGE1_ISH_CAP_2255_LAY (10+10 cap_mim_1f 10ux10u G1=4.000 [8 CS + 2 CF])
;; ----------------------------------------------------------------------------
procedure(mpw_build_stage1_ish_2255(libName)
  let((cv i x0 yP yN xLast)
    cv = dbOpenCellViewByType(libName "STAGE1_ISH_CAP_2255_LAY" "layout" "maskLayout" "w")
    yP = 0.0 yN = 22.0
    for(i 0 9
      x0 = i * 20.0
      let((nmP nmN pinP pinN)
        if(i < 8 then
          nmP = sprintf(nil "CSP%d" i) nmN = sprintf(nil "CSN%d" i)
          pinP = sprintf(nil "CSP%d" i) pinN = sprintf(nil "CSN%d" i)
        else
          nmP = sprintf(nil "CFP%d" i-8) nmN = sprintf(nil "CFN%d" i-8)
          pinP = sprintf(nil "CFP%d" i-8) pinN = sprintf(nil "CFN%d" i-8)
        )
        dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" nmP list(x0 yP) "R0" 1
          list(list("fw" "float" 10.0e-6) list("l" "float" 10.0e-6)))
        dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout" nmN list(x0 yN) "R0" 1
          list(list("fw" "float" 10.0e-6) list("l" "float" 10.0e-6)))
        dbCreateLabel(cv list("MET4" "text") list(x0+5.0 yP-0.53)  pinP "centerCenter" "R0" "roman" 0.6)
        dbCreateLabel(cv list("MET4" "text") list(x0+5.0 yN+10.53) pinN "centerCenter" "R0" "roman" 0.6)
      )
    )
    xLast = 9 * 20.0 + 9.56
    dbCreateRect(cv list("MET6" "drawing") list(list(0.44 yP+3.0) list(xLast yP+7.0)))
    dbCreateRect(cv list("MET6" "drawing") list(list(0.44 yN+3.0) list(xLast yN+7.0)))
    dbCreateLabel(cv list("MET6" "text") list(5.0 yP+5.0) "SUM_P" "centerCenter" "R0" "roman" 1.0)
    dbCreateLabel(cv list("MET6" "text") list(5.0 yN+5.0) "SUM_N" "centerCenter" "R0" "roman" 1.0)
    dbSave(cv)
    dbClose(cv)
    printf("[MPW-ANA] Built %s/STAGE1_ISH_CAP_2255_LAY\n" libName)
  )
)

mpw_init_lib("mypipe_mpw4900_ana")
mpw_build_pin4_ladder("mypipe_mpw4900_ana")
mpw_build_dither_cap("mypipe_mpw4900_ana")
mpw_build_dcs_rc("mypipe_mpw4900_ana")
mpw_build_ota_diff_pair("mypipe_mpw4900_ana")
mpw_build_banba_core("mypipe_mpw4900_ana")
mpw_build_sar13_cdac_2217("mypipe_mpw4900_ana")
mpw_build_stage1_mdac_2217("mypipe_mpw4900_ana")
mpw_build_sar11_cdac_2255("mypipe_mpw4900_ana")
mpw_build_stage1_ish_2255("mypipe_mpw4900_ana")
printf("[MPW-ANA] ALL_9_ANALOG_PCELL_LAYOUTS_DONE\n")
exit()
