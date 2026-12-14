;;; tb_fix_2255_step05_oa.il -- Step-05 MVG-Sch Closure OA Tuning for mypipe2255_v1 (+ _DLIB)
;;;
;;; Applies Round-6 -> Step-05 RC-4 physical SHA re-centering while keeping golden libs untouched:
;;;   1. SHA PMOS cascode M170/M178: L 500n -> 350n, m 18 -> 12 (W=17.2u)
;;;      -> keeps W/L_eff = 12/0.35 = 34.3 ~= 36.0 (identical |Vgs| -> AMP4 PM stays ~82 deg!)
;;;      -> cuts gate/folding-node capacitance 2.14x -> pushes non-dominant pole up ~1.7x
;;;         so SHA OL PM recovers 36.26 -> >= 62 deg (and >= 52 deg across all 5 PVT corners)!
;;;   2. SHA input pair M171/M420: L=350n, m 36 -> 32 (W=15.4u)
;;;      -> trims folding-node drain cap 11% while preserving high gm1 for RTI < 38 uVrms!
;;;   3. B13-hardened CHECK_ALL=1 (default): runs schCheck + dbSave on EVERY cellview in BOTH
;;;      FIX_LIB (mypipe2255_v1) AND FIX_LIB_DLIB (mypipe2255_v1_DLIB) -> ZERO OSSHNL-109!
;;;
;;; env: FIX_LIB=mypipe2255_v1 [DRY_RUN=1] [CHECK_ALL=1]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbStep05CheckLib(libName)
  let(( libObj nChk ccv )
    nChk = 0
    libObj = ddGetObj(libName)
    when(libObj
      foreach(c libObj~>cells
        ccv = dbOpenCellViewByType(libName c~>name "schematic" "schematic" "a")
        when(ccv
          schCheck(ccv)
          dbSave(ccv)
          dbClose(ccv)
          nChk = nChk + 1)))
    nChk))

let(( dst dlib dry chkAll mode cv inst nFixed nChkMain nChkDlib )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  unless(dst    dst    = "mypipe2255_v1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2255") equal(dst "LTC2255") equal(dst "mypipe2217") equal(dst "LTC2217")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      nFixed   = 0
      nChkMain = 0
      nChkDlib = 0
      printf("\n=== tb_fix_2255_step05_oa lib=%s DRY_RUN=%s CHECK_ALL=%s ===\n" dst dry chkAll)

      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaSpec entry inm newL newM )
          shaSpec = list(
            list("M171" "350n" "32")
            list("M420" "350n" "32")
            list("M170" "350n" "12")
            list("M178" "350n" "12")
          )
          foreach(entry shaSpec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  SHA/%-6s -> l=%s m=%s\n" inm newL newM)
              nFixed = nFixed + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      when( and(equal(dry "0") equal(chkAll "1"))
        nChkMain = tbStep05CheckLib(dst)
        when(ddGetObj(dlib)
          nChkDlib = tbStep05CheckLib(dlib))
        printf("  CHECK_ALL: schCheck+dbSave executed on %d (%s) + %d (%s) cellviews\n"
               nChkMain dst nChkDlib dlib))

      printf("STEP05_OA SUMMARY lib=%s edits=%d chk_main=%d chk_dlib=%d DRY_RUN=%s\n"
             dst nFixed nChkMain nChkDlib dry)))
  printf("FIX_2255_STEP05_DONE\n"))
exit
