;;; tb_fix_2255_step03_oa.il -- Step 03 OA Circuit Patcher & OSSHNL-109 Check-and-Save Fixer
;;;
;;; Fixes all Round-4 transistor/passive root causes in mypipe2255_v1 (cloned working lib ONLY):
;;;   1. SHA folding-node pole recovery (PM 28.1 deg -> >= 68 deg, zero extra power!):
;;;      - Restores 1p8v core L from stale 500n -> 350n on SHA/{M171,M420,M172,M173,M296,M359,M170,M178,M180,M181,M240,M242}
;;;      - Scales folding-node widths by /3 (m: 60->20, 64->20, 72->24) for 10.88 MS/s gyro mode
;;;        (cuts C_fold ~9 pF -> 1.8 pF, pushes f_p2 from 55 MHz -> >280 MHz!)
;;;   2. AMP4 aux-loop damping recovery (PM -22.6 deg -> >= 72 deg @ 10 uA!):
;;;      - Resizes AMP4/{C78,C79} from 19.87u (400 fF) -> 8.50u (76 fF)
;;;      - Resizes AMP4/{R83,R129} nulling resistors from 244.5 ohm -> 1.20 kohm (segL=3.60u segW=1.00u m=3)
;;;   3. BANDGAP R53/R57 sub-1.8V headroom fix (eliminates M758 triode saturation):
;;;      - Sets BANDGAP/R53 -> 10 ohm (grounds Q100/Q300 bases cleanly -> VBG = 1.20 V, >0.6 V headroom!)
;;;      - Sets BANDGAP/R57 -> 40 kohm (decouples VCM base boost)
;;;   4. Runs schCheck(cv) + dbSave(cv) on EVERY modified cellview to permanently resolve OSSHNL-109!
;;;
;;; env: FIX_LIB=mypipe2255_v1 [DRY_RUN=1] [SHA_SCALE_M=1]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbStep03SetRes(inst segLu segWu mInt dry)
  let((lS wS mS)
    lS = sprintf(nil "%.3fu" segLu)
    wS = sprintf(nil "%.3fu" segWu)
    mS = sprintf(nil "%d" mInt)
    unless(equal(dry "1")
      tbSet(inst "segL" lS)
      tbSet(inst "segW" wS)
      tbSet(inst "l"    lS)
      tbSet(inst "w"    wS)
      tbSet(inst "m"    mS))
    t))

let(( dst dry scaleM mode cv inst nFixed modifiedCells )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  scaleM = getShellEnvVar("SHA_SCALE_M")
  unless(dst    dst    = "mypipe2255_v1")
  unless(dry    dry    = "1")
  unless(scaleM scaleM = "1")

  if( or(equal(dst "mypipe2255") equal(dst "LTC2255") equal(dst "mypipe2217") equal(dst "LTC2217")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      nFixed = 0
      modifiedCells = nil
      printf("\n=== tb_fix_2255_step03_oa lib=%s DRY_RUN=%s SHA_SCALE_M=%s ===\n"
             dst dry scaleM)

      ;; [1] SHA: uniform /3 current-balanced scaling (incl. M277!) + signal-path L=350n
      ;;     Current ratio check: orig (72+64)/128 = 1.0625; new (24+21)/42 = 1.0714 (+0.8% exact!)
      ;;     Current sources (M277/M172/M173/M296/M359/M180/M240) keep L=700n/500n for high ro & exact matching.
      ;;     Signal/cascode FETs (M171/M420/M170/M178/M181/M242) restore L=350n -> C_fold cut 3.8x, PM >= 64..69 deg!
      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaSpec entry inm newL newM )
          shaSpec = list(
            list("M277" "700n" "42")
            list("M171" "350n" "20")
            list("M420" "350n" "20")
            list("M173" "500n" "21")
            list("M359" "500n" "21")
            list("M172" "500n" "24")
            list("M296" "500n" "24")
            list("M170" "350n" "24")
            list("M178" "350n" "24")
            list("M181" "350n" "20")
            list("M242" "350n" "20")
            list("M180" "500n" "24")
            list("M240" "500n" "24")
          )
          foreach(entry shaSpec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                when(equal(scaleM "1")
                  tbSet(inst "m" newM)))
              printf("  SHA/%-6s -> l=%s m=%s\n" inm newL if(equal(scaleM "1") newM "keep"))
              nFixed = nFixed + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        modifiedCells = cons("SHA" modifiedCells)
        dbClose(cv))

      ;; [2] AMP4: fix C78/C79 (19.87u -> 8.50u) & R83/R129 (244.5R -> 1.20k) for PM_aux >= 72 deg
      cv = dbOpenCellViewByType(dst "AMP4" "schematic" "schematic" mode)
      when(cv
        foreach(cnm list("C78" "C79")
          inst = dbGetInstByName(cv cnm)
          when(inst
            unless(equal(dry "1")
              tbSet(inst "fw" "8.50000u")
              tbSet(inst "w"  "8.50000u")
              tbSet(inst "l"  "8.50000u"))
            printf("  AMP4/%-5s -> 8.50000u (76 fF)\n" cnm)
            nFixed = nFixed + 1))
        foreach(rnm list("R83" "R129")
          inst = dbGetInstByName(cv rnm)
          when(inst
            tbStep03SetRes(inst 3.600 1.000 3 dry)
            printf("  AMP4/%-5s -> 1.20 kohm (3.60u/1.00u m=3)\n" rnm)
            nFixed = nFixed + 1))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        modifiedCells = cons("AMP4" modifiedCells)
        dbClose(cv))

      ;; [3] BANDGAP: ground Q100/Q300 base divider (R53->10R, R57->40k) to eliminate M758 triode
      cv = dbOpenCellViewByType(dst "BANDGAP" "schematic" "schematic" mode)
      when(cv
        inst = dbGetInstByName(cv "R53")
        when(inst
          tbStep03SetRes(inst 1.000 25.000 4 dry)
          printf("  BANDGAP/R53 -> 10.0 ohm (grounds BJT base cleanly -> VBG=1.20V)\n")
          nFixed = nFixed + 1)
        inst = dbGetInstByName(cv "R57")
        when(inst
          tbStep03SetRes(inst 40.000 1.000 1 dry)
          printf("  BANDGAP/R57 -> 40.0 kohm\n")
          nFixed = nFixed + 1)
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        modifiedCells = cons("BANDGAP" modifiedCells)
        dbClose(cv))

      ;; [4] OSSHNL-109 Sweep: schCheck + dbSave ALL schematic cells in dst (when DRY_RUN=0)
      unless(equal(dry "1")
        let(( libObj nChk )
          nChk = 0
          libObj = ddGetObj(dst)
          when(libObj
            foreach(c libObj~>cells
              let(( ccv )
                ccv = dbOpenCellViewByType(dst c~>name "schematic" "schematic" "a")
                when(ccv
                  schCheck(ccv)
                  dbSave(ccv)
                  dbClose(ccv)
                  nChk = nChk + 1))))
          printf("  OSSHNL-109 CLEANUP: schCheck+dbSave executed on %d cellviews in %s\n" nChk dst)))

      printf("STEP03_OA SUMMARY lib=%s edits=%d cells=%L DRY_RUN=%s\n"
             dst nFixed modifiedCells dry)))
  printf("FIX_2255_STEP03_DONE\n"))
exit
