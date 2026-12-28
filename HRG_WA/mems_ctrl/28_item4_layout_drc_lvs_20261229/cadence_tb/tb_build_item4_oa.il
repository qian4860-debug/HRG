;; ============================================================================
;; Item 4 Cadence Visual TB Builder: Physical Layout & Calibre DRC/LVS Overview
;;   Generates visual schematic `mypipe_tb_sch/tb_item4_layout_calibre_vis`
;;   documenting the real OA layouts (`mypipe_lay_v1`, `mypipe_dig_v1`,
;;   `mypipe_io_v1`, `mypipe_fp_v1`) and official DBH Calibre 6M_27K DRC/LVS.
;; ============================================================================
procedure(item4_build_layout_visual_tb(tbLib)
  let((cv errWarn)
    unless(ddGetObj(tbLib) dbCreateLib(tbLib))
    cv = dbOpenCellViewByType(tbLib "tb_item4_layout_calibre_vis" "schematic" "schematic" "w")
    schCreateNoteLabel(cv list(0.0 7.0)
      "Item 4: DBH 1830an18ba Real Foundry Layouts + Mentor Calibre 2020.3 DRC/LVS (1830AN18BA_CAL_6M_31000)"
      "lowerLeft" "R0" "stick" 0.13 "normalLabel")
    schCreateNoteLabel(cv list(0.0 6.3)
      "OA Layout Libs (isolated): mypipe_lay_v1 (PIN4_LADDER_6SEG_LAY, DITHER_CAP_ARRAY_15U_LAY) | mypipe_dig_v1 | mypipe_io_v1 | mypipe_fp_v1"
      "lowerLeft" "R0" "stick" 0.08 "normalLabel")
    foreach(spec list(
      list("PIN4_LADDER_6SEG_LAY_6M27K"      0.5 5.0 5.0 5.0)
      list("DITHER_CAP_ARRAY_15U_LAY_6M27K"  0.5 4.2 5.0 4.2)
      list("PIPE_ADC_DIG_TOP_2255_GDS"       0.5 3.4 5.0 3.4)
      list("PIPE_ADC_DIG_TOP_2217_GDS"       0.5 2.6 5.0 2.6)
      list("FULLCHIP_2217_ESD_IO_RING_FP"    0.5 1.8 5.0 1.8)
    )
      let((lbl x1 y1 x2 y2 w)
        lbl = nth(0 spec) x1 = nth(1 spec) y1 = nth(2 spec) x2 = nth(3 spec) y2 = nth(4 spec)
        w = schCreateWire(cv "draw" "full" list(list(x1 y1) list(x2 y2)) 0.0625 0.0625 0.0)
        schCreateWireLabel(cv car(w) list(0.5*(x1+x2) y1+0.08) lbl "centerCenter" "R0" "stick" 0.06 nil)
      )
    )
    errWarn = schCheck(cv)
    dbSave(cv)
    dbClose(cv)
    printf("[ITEM4-OA-TB] tb_item4_layout_calibre_vis schCheck=(%L)\n" errWarn)
  )
)
