;;; tb_fix_2255_step06_oa.il -- Step-06 Final MVG-Sch Closure OA Tuning for mypipe2255_v1 (+ _DLIB)
;;;
;;; Applies Round-7 -> Step-06 physical fixes (R7-1, R7-4, R7-5) while keeping golden libs untouched:
;;;   1. R7-1 (Side B): ADC1 (32 res) & RES1 (16 res) ladder segments rescaled from
;;;      segL=1.000u segW=2.500u (400 ohm, R_ADC1=3.20 kohm, I_ADC1=156.25 uA) ->
;;;      segL=2.000u segW=1.000u (2.00 kohm, R_ADC1=16.0 kohm, I_ADC1=31.25 uA, 5x lower load,
;;;      tau = 31 ps << 45 ns!). Paired with Banba v4 Monticelli Class-AB buffers (>3.8 mA)!
;;;   2. R7-4 (SHA PM 46.25 -> ~65 deg, PVT >= 56 deg, RTI 41.53 -> ~34-36 uVrms):
;;;      - M170/M178 (PMOS cascode): l=220n, m=8 (2.4x lower C_gs/C_sb, same W/L=36.4, AMP4 PM up!)
;;;      - M171/M420 (input pair):   l=350n, m=24 (25% less folding-node C_db, fu ~ 93 MHz >= 80 MHz)
;;;      - M180/M240 (NMOS load):    l=700n, m=24 (lower gm_load noise + higher ro)
;;;      - R90/R137  (source degen): segL=4.000u segW=5.000u m=2 (400 ohm, V_drop=57.6 mV @ 144 uA,
;;;                                  3.8x M180/M240 thermal noise power reduction!)
;;;   3. R7-5 (AMPLIFIER1 PM 37.71 -> ~67 deg, A0 >= 105 dB, fu ~ 124 MHz >= 100 MHz):
;;;      - M710/M700 (Stage-2 diff): l=220n, m=16 (2.78x lower C_gs2 -> fp2: 113 -> 280+ MHz!)
;;;      - M708/M679 (NMOS cascode): l=240n, m=18 (2.2x lower cascode cap, same W/L=75)
;;;      - M749/M746 (Stage-1 diff): l=350n, m=12 (balances fu ~ 124 MHz >= 100 MHz!)
;;;   4. B13-hardened CHECK_ALL=1: schCheck + dbSave on EVERY cellview in mypipe2255_v1 & _DLIB.
;;;
;;; env: FIX_LIB=mypipe2255_v1 [DRY_RUN=1] [CHECK_ALL=1]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbStep06CheckLib(libName)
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

procedure( tbStep06RescaleLadder(libName cellName mode dry segL segW)
  let(( cv inst mn nRes )
    nRes = 0
    cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" mode)
    when(cv
      foreach(inst cv~>instances
        when(inst && inst~>master
          mn = inst~>master~>cellName
          when(rexMatchp("^res_pp1_hsr_1k" mn)
            unless(equal(dry "1")
              tbSet(inst "segL" segL)
              tbSet(inst "segW" segW)
              tbSet(inst "l"    segL)
              tbSet(inst "w"    segW)
              tbSet(inst "m"    "1"))
            nRes = nRes + 1)))
      unless(equal(dry "1")
        schCheck(cv)
        dbSave(cv))
      dbClose(cv))
    printf("  %s/%s ladder resistors rescaled -> segL=%s segW=%s m=1 (count=%d)\n"
           libName cellName segL segW nRes)
    nRes))

let(( dst dlib dry chkAll mode cv inst nMosFix nResFix nChkMain nChkDlib )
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
      nMosFix  = 0
      nResFix  = 0
      nChkMain = 0
      nChkDlib = 0
      printf("\n=== tb_fix_2255_step06_oa lib=%s DRY_RUN=%s CHECK_ALL=%s ===\n" dst dry chkAll)

      ;; [1] R7-1 (Side B): Rescale ADC1 (32 res) & RES1 (16 res) ladder to 2.0 kohm/seg (I_ADC1 = 31.25 uA!)
      nResFix = nResFix + tbStep06RescaleLadder(dst "ADC1" mode dry "2.000u" "1.000u")
      nResFix = nResFix + tbStep06RescaleLadder(dst "RES1" mode dry "2.000u" "1.000u")

      ;; [2] R7-4: SHA PM (~65 deg, PVT >= 56 deg) & RTI Noise (< 37 uVrms) Closure
      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaMosSpec shaResSpec entry inm newL newM newW )
          shaMosSpec = list(
            list("M171" "350n" "24")
            list("M420" "350n" "24")
            list("M170" "220n" "8")
            list("M178" "220n" "8")
            list("M180" "700n" "24")
            list("M240" "700n" "24")
          )
          foreach(entry shaMosSpec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  SHA/%-6s -> l=%s m=%s\n" inm newL newM)
              nMosFix = nMosFix + 1))

          shaResSpec = list(
            list("R90"  "4.000u" "5.000u" "2")
            list("R137" "4.000u" "5.000u" "2")
          )
          foreach(entry shaResSpec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newW = nth(2 entry)
            newM = nth(3 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "segL" newL)
                tbSet(inst "segW" newW)
                tbSet(inst "l"    newL)
                tbSet(inst "w"    newW)
                tbSet(inst "m"    newM))
              printf("  SHA/%-6s -> segL=%s segW=%s m=%s (400 ohm degen)\n" inm newL newW newM)
              nResFix = nResFix + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [3] R7-5: AMPLIFIER1 PM (37.71 -> ~67 deg, A0 >= 105 dB, fu ~ 124 MHz >= 100 MHz)
      cv = dbOpenCellViewByType(dst "AMPLIFIER1" "schematic" "schematic" mode)
      when(cv
        let(( amp1Spec entry inm newL newM )
          amp1Spec = list(
            list("M710" "220n" "16")
            list("M700" "220n" "16")
            list("M708" "240n" "18")
            list("M679" "240n" "18")
            list("M749" "350n" "12")
            list("M746" "350n" "12")
          )
          foreach(entry amp1Spec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  AMPLIFIER1/%-6s -> l=%s m=%s\n" inm newL newM)
              nMosFix = nMosFix + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [4] B13-hardened full schCheck + dbSave across dst & dst_DLIB
      when( and(equal(dry "0") equal(chkAll "1"))
        nChkMain = tbStep06CheckLib(dst)
        when(ddGetObj(dlib)
          nChkDlib = tbStep06CheckLib(dlib))
        printf("  CHECK_ALL: schCheck+dbSave executed on %d (%s) + %d (%s) cellviews\n"
               nChkMain dst nChkDlib dlib))

      printf("STEP06_OA SUMMARY lib=%s mos_edits=%d res_edits=%d chk_main=%d chk_dlib=%d DRY_RUN=%s\n"
             dst nMosFix nResFix nChkMain nChkDlib dry)))
  printf("FIX_2255_STEP06_DONE\n"))
exit
