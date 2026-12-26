
foreach(cn list("va_xtor_bus_capture_v2" "va_2217_bus_capture_v2")
  let((r cv)
    r = errset(ahdlUpdateViewInfo("mypipe_tb_sch" cn "veriloga") t)
    printf("AHDL_UPDATE %s -> %L\n" cn r)
    ; also create a clean spectre view (copy of symbol) so OSSHNL treats it cleanly as a leaf stop-view with ahdl_include!
    cv = dbOpenCellViewByType("mypipe_tb_sch" cn "symbol" nil "r")
    when(cv
      dbCopyCellView(cv "mypipe_tb_sch" cn "spectre" nil nil t)
      dbClose(cv)
      printf("SPECTRE_STOP_VIEW %s created\n" cn)
    )
  )
)
exit()
