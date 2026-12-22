;;; tb_verify_oa_after_reorg.il -- Read-only OA integrity verifier after aq_pipeline reorg (Phase R1 / R2)
;;; Opens all golden + active Top schematics in read-only mode ("r") and verifies:
;;;   1) Every required library is visible through cds.lib
;;;   2) Top schematics open cleanly with 0 missing/unbound instance masters
;;; SAFETY: Strictly read-only ("r"); never saves or modifies any cellview.

procedure(tbVerifyTopCell(libName cellName)
  let(( libObj cv nInst nUnbound )
    libObj = ddGetObj(libName)
    if( !libObj then
      printf("  [FAIL] LIB_MISSING: %s\n" libName)
      nil
    else
      cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" "r")
      if( !cv then
        printf("  [FAIL] CELL_OPEN_FAILED: %s/%s/schematic\n" libName cellName)
        nil
      else
        nInst = 0
        nUnbound = 0
        foreach(inst cv~>instances
          nInst = nInst + 1
          unless(inst~>master
            nUnbound = nUnbound + 1
            printf("    [UNBOUND] %s/%s inst=%s masterLib=%L masterCell=%L\n"
                   libName cellName inst~>name inst~>libName inst~>cellName)))
        dbClose(cv)
        if( nUnbound == 0 then
          printf("  [PASS] %s/%s/schematic: instances=%d unbound=0\n" libName cellName nInst)
          t
        else
          printf("  [FAIL] %s/%s/schematic: instances=%d unbound=%d\n" libName cellName nInst nUnbound)
          nil)))))

let(( targets item okAll ok )
  printf("\n=== tb_verify_oa_after_reorg (READ-ONLY OA CHECK) ===\n")
  targets = list(
    list("LTC2255"       "Top")
    list("LTC2217"       "Top")
    list("mypipe2255"    "Top")
    list("mypipe2255_v1" "Top")
    list("mypipe2217"    "Top")
    list("mypipe2217_b1" "Top")
  )
  okAll = t
  foreach(item targets
    ok = tbVerifyTopCell(nth(0 item) nth(1 item))
    unless(ok okAll = nil))
  if( okAll then
    printf("REORG_OA_VERIFY_SUMMARY: ALL_PASS (6/6)\n")
  else
    printf("REORG_OA_VERIFY_SUMMARY: FAIL (see lines above)\n"))
  printf("VERIFY_OA_REORG_DONE\n"))
exit
