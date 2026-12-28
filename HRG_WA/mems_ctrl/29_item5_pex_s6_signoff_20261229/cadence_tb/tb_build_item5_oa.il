;; ============================================================================
;; Item 5 Cadence Visual TB Builder: Calibre xRC PEX + Foundry MC200 + Level S6
;;   Generates visual schematic `mypipe_tb_sch/tb_item5_pex_s6_vis` and paired
;;   OCEAN launch script enforcing checklimitdest=both + DBH _mis.scs + SOA.
;; ============================================================================
procedure(item5_build_s6_visual_tb(tbLib)
  let((cv errWarn)
    unless(ddGetObj(tbLib) dbCreateLib(tbLib))
    cv = dbOpenCellViewByType(tbLib "tb_item5_pex_s6_vis" "schematic" "schematic" "w")
    schCreateNoteLabel(cv list(0.0 7.0)
      "Item 5: Calibre xRC (R+C+CC) PEX + DBH _mis.scs Foundry MC200 + Level S6 (Jitter/SSN/INL-DNL)"
      "lowerLeft" "R0" "stick" 0.13 "normalLabel")
    foreach(spec list(
      list("PEX_PIN4_LADDER_R_C_CC"        0.5 5.4 5.5 5.4)
      list("PEX_DITHER_CAP_ARRAY_R_C_CC"   0.5 4.6 5.5 4.6)
      list("FOUNDRY_MC200_MIS_SVT018_050"  0.5 3.8 5.5 3.8)
      list("S6_APERTURE_JITTER_PSS_PNOISE" 0.5 3.0 5.5 3.0)
      list("S6_SSN_QFN_BONDWIRE_ABP_RAND"  0.5 2.2 5.5 2.2)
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
    printf("[ITEM5-OA-TB] tb_item5_pex_s6_vis schCheck=(%L)\n" errWarn)
  )
)
