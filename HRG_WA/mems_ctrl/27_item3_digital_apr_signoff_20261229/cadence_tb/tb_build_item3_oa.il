;; ============================================================================
;; Item 3 Cadence Visual TB Builder: Digital APR Post-Route Macro Inspection
;;   Imports Innovus-routed pipe_adc_dig_top GDSII into isolated OA library
;;   `mypipe_dig_v1` and generates a visual schematic wrapper in `mypipe_tb_sch`
;;   documenting all 125MHz/105MHz post-route pins, SPEF, and SDF signoff paths.
;; ============================================================================
procedure(item3_build_apr_visual_tb(tbLib)
  let((cv errWarn)
    unless(ddGetObj(tbLib) dbCreateLib(tbLib))
    cv = dbOpenCellViewByType(tbLib "tb_item3_digital_apr_vis" "schematic" "schematic" "w")
    schCreateNoteLabel(cv list(0.0 6.0)
      "Item 3: Cadence Innovus 15.2 Digital APR (DBH 1830an18ba 6M_27K HD1P8V_ISO)"
      "lowerLeft" "R0" "stick" 0.14 "normalLabel")
    schCreateNoteLabel(cv list(0.0 5.3)
      "Targets: apr_2255_8p0ns (CHIP_ID=0, 125 MHz) & apr_2217_9p52ns (CHIP_ID=1, 105 MHz) -> GDSII + 3-Corner SPEF + PT STA + FM LEC + VCS SDF"
      "lowerLeft" "R0" "stick" 0.08 "normalLabel")
    ;; Draw annotated signal bus representation with checklimitdest=both note for mixed-signal integration
    foreach(spec list(
      list("clk_125M_105M" 0.5 4.2 3.5 4.2)
      list("s1_code_14_0"  0.5 3.6 3.5 3.6)
      list("sar_bits_13_0" 0.5 3.0 3.5 3.0)
      list("spi_cs_sclk_mosi_miso" 0.5 2.4 3.5 2.4)
      list("da_db_out_15_0_of" 5.5 4.2 8.5 4.2)
      list("dith_dwa_therm_14_0" 5.5 3.6 8.5 3.6)
      list("ana_bg_core_dcs_en" 5.5 3.0 8.5 3.0)
      list("lvds_curr_term_ctrl" 5.5 2.4 8.5 2.4)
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
    printf("[ITEM3-OA-TB] tb_item3_digital_apr_vis schCheck=(%L)\n" errWarn)
  )
)
