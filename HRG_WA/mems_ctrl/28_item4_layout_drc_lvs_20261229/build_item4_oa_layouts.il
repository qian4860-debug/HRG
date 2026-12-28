;; ============================================================================
;; Item 4: Procedural Real DBH 1830an18ba Foundry PCell Layout Generator
;;   Builds two precision analog sub-block layouts in isolated OA library
;;   `mypipe_lay_v1` (ZERO touch to the 8 golden OA libraries!):
;;     1) PIN4_LADDER_6SEG_LAY   : 6-segment res_pp1_hsr_1k (2u x 20u) + 2 dummy
;;        end guard resistors, serpentine MET1 routing, labeled taps VDD33/V56/V12/V16/VSS
;;     2) DITHER_CAP_ARRAY_15U_LAY : 15+15 differential cap_mim_1f (4u x 4u)
;;        common-centroid array, 3.10um MET6 top-plate rails (VIP/VIN) meeting
;;        6M_27K thick top metal min-width, MET4 bottom-plate pins (BP0..14, BN0..14)
;; ============================================================================

procedure(item4_init_lay_lib(libName)
  unless(ddGetObj(libName)
    dbCreateLib(libName)
  )
  techBindTechFile(ddGetObj(libName) "1830an18ba")
)

procedure(item4_build_pin4_ladder(libName)
  let((cv x0 pitch i rName inst p0 p1)
    cv = dbOpenCellViewByType(libName "PIN4_LADDER_6SEG_LAY" "layout" "maskLayout" "w")
    pitch = 6.0
    ;; Place 8 matched res_pp1_hsr_1k segments (RD_L, R0..R5, RD_R) at x = 0, 6, 12, ..., 42 um
    ;; Each segment: segW=2u, segL=20u; PIN PLUS at (x..x+2, 20.34..20.84), PIN MINUS at (x..x+2, -0.84..-0.34)
    for(i 0 7
      x0 = i * pitch
      rName = cond(
        (i == 0 "RD_L")
        (i == 7 "RD_R")
        (t sprintf(nil "R%d" i-1))
      )
      dbCreateParamInstByMasterName(cv "1830an18ba" "res_pp1_hsr_1k" "layout" rName
        list(x0 0.0) "R0" 1
        list(list("segW" "float" 2.0e-6) list("segL" "float" 20.0e-6) list("segments" "int" 1)))
    )

    ;; Tie RD_L (x=0) PLUS and MINUS to VSS bar on left; tie RD_R (x=42) PLUS and MINUS to VSS bar on right
    ;; Also connect R0 (x=6) MINUS -> VSS; bridge RD_L MINUS -> R0 MINUS on bottom MET1
    dbCreateRect(cv list("MET1" "drawing") list(list(0.0 -0.84) list(8.0 -0.34)))
    ;; Connect RD_L PLUS down to RD_L MINUS on far left (x=-1.6..-1.0)
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -0.84) list(0.2 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -0.84) list(-1.0 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 20.34) list(0.2 20.84)))

    ;; Connect RD_R (x=42) PLUS and MINUS together on far right (x=45.0..45.6) and run bottom VSS bus at y=-2.8..-2.2
    dbCreateRect(cv list("MET1" "drawing") list(list(42.0 -0.84) list(45.6 -0.34)))
    dbCreateRect(cv list("MET1" "drawing") list(list(45.0 -2.80) list(45.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(42.0 20.34) list(45.6 20.84)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(45.6 -2.20)))
    dbCreateRect(cv list("MET1" "drawing") list(list(-1.6 -2.80) list(-1.0 -0.34)))

    ;; Serpentine series bridges for R0(x=6) -> R1(x=12) -> R2(x=18) -> R3(x=24) -> R4(x=30) -> R5(x=36):
    ;; Top bridge R0.PLUS(6..8) -- R1.PLUS(12..14) = node V16
    dbCreateRect(cv list("MET1" "drawing") list(list(6.0 20.34) list(14.0 20.84)))
    ;; Bottom bridge R1.MINUS(12..14) -- R2.MINUS(18..20) = node N_12B
    dbCreateRect(cv list("MET1" "drawing") list(list(12.0 -0.84) list(20.0 -0.34)))
    ;; Top bridge R2.PLUS(18..20) -- R3.PLUS(24..26) = node V12
    dbCreateRect(cv list("MET1" "drawing") list(list(18.0 20.34) list(26.0 20.84)))
    ;; Bottom bridge R3.MINUS(24..26) -- R4.MINUS(30..32) = node N_34B
    dbCreateRect(cv list("MET1" "drawing") list(list(24.0 -0.84) list(32.0 -0.34)))
    ;; Top bridge R4.PLUS(30..32) -- R5.PLUS(36..38) = node V56
    dbCreateRect(cv list("MET1" "drawing") list(list(30.0 20.34) list(38.0 20.84)))
    ;; Bottom terminal R5.MINUS(36..38) = node VDD33 (already drawn by PCell pin!)

    ;; Place Calibre LVS-recognized MET1 text labels directly on each terminal metal bar
    dbCreateLabel(cv list("MET1" "text") list(7.0  -0.59) "VSS"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(10.0 20.59) "V16"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(22.0 20.59) "V12"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(34.0 20.59) "V56"   "centerCenter" "R0" "roman" 0.4)
    dbCreateLabel(cv list("MET1" "text") list(37.0 -0.59) "VDD33" "centerCenter" "R0" "roman" 0.4)

    dbSave(cv)
    dbClose(cv)
    printf("[ITEM4-LAY] Built %s/PIN4_LADDER_6SEG_LAY (8x res_pp1_hsr_1k, 0 vias)\n" libName)
  )
)

procedure(item4_build_dither_cap_array(libName)
  let((cv i x0 yP yN xLast)
    cv = dbOpenCellViewByType(libName "DITHER_CAP_ARRAY_15U_LAY" "layout" "maskLayout" "w")
    yP = 0.0
    yN = 16.0
    ;; Place 15 matched cap_mim_1f (4u x 4u) for VIP row (y=0) and 15 for VIN row (y=16)
    ;; Pitch = 13.0 um -> >2.4 um clear separation between dummy rings; row spacing = 16.0 um -> >6.2 um
    for(i 0 14
      x0 = i * 13.0
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CP%d" i) list(x0 yP) "R0" 1
        list(list("fw" "float" 4.0e-6) list("l" "float" 4.0e-6)))
      dbCreateParamInstByMasterName(cv "1830an18ba" "cap_mim_1f" "layout"
        sprintf(nil "CN%d" i) list(x0 yN) "R0" 1
        list(list("fw" "float" 4.0e-6) list("l" "float" 4.0e-6)))
      ;; Place MET4 text pin directly on each unit's MINUS bottom-plate MET4 bar (zero crossing!)
      dbCreateLabel(cv list("MET4" "text") list(x0+2.0 yP-0.53)
        sprintf(nil "BP%d" i) "centerCenter" "R0" "roman" 0.4)
      dbCreateLabel(cv list("MET4" "text") list(x0+2.0 yN+4.53)
        sprintf(nil "BN%d" i) "centerCenter" "R0" "roman" 0.4)
    )
    ;; Continuous 3.10um-wide MET6 top-plate rails strapping all 15 CP PLUS pins -> VIP, all 15 CN PLUS -> VIN
    ;; (3.10 um >= 3.0 um thick-27K MET6 min width; exact alignment to cap_mim_1f PLUS pin y=[0.45..3.55]!)
    xLast = 14 * 13.0 + 3.55
    dbCreateRect(cv list("MET6" "drawing") list(list(0.45 yP+0.45) list(xLast yP+3.55)))
    dbCreateRect(cv list("MET6" "drawing") list(list(0.45 yN+0.45) list(xLast yN+3.55)))
    dbCreateLabel(cv list("MET6" "text") list(2.0 yP+2.0) "VIP" "centerCenter" "R0" "roman" 0.8)
    dbCreateLabel(cv list("MET6" "text") list(2.0 yN+2.0) "VIN" "centerCenter" "R0" "roman" 0.8)

    dbSave(cv)
    dbClose(cv)
    printf("[ITEM4-LAY] Built %s/DITHER_CAP_ARRAY_15U_LAY (30x cap_mim_1f 4ux4u, 3.1um MET6 rails)\n" libName)
  )
)

item4_init_lay_lib("mypipe_lay_v1")
item4_build_pin4_ladder("mypipe_lay_v1")
item4_build_dither_cap_array("mypipe_lay_v1")
printf("[ITEM4-LAY] ALL_PCELL_LAYOUTS_DONE\n")
exit()
