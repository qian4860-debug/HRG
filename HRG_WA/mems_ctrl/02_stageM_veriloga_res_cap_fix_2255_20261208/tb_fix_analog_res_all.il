;;; tb_fix_analog_res_all.il -- Global 3-species resistor + BANDGAP Q100 + SHA/R66 OA fixer.
;;;
;;; Root causes fixed (google_md/13 F1, F2, F4):
;;;   1. SHA/R66 missed by tb_fix_s3.il (had 440.2 ohm vs twin R67=50 ohm) -> set to 50 ohm.
;;;   2. Six W/L-swapped res_pdiff resistors (segL=1.30u segW=52.50u = 24.76 ohm short!):
;;;      - FLEXIBLE_REFERENCE/{R28,R29,R30,R31} -> unswap & rescale to ~5.05 kohm (segL=6.56u segW=1.30u)
;;;      - DIFF_AMP/{R27,R32}                   -> unswap & rescale to ~5.05 kohm (segL=6.56u segW=1.30u)
;;;   3. BANDGAP/Q100 collapsed to m=1 (= Q300 m=1, dVbe=0 mV!):
;;;      - Restore Q100 m=8 (Q300 m=1) so dVbe = VT*ln(8) = 53.75 mV,
;;;      - Rescale BANDGAP res_pdiff by /8 (1000 -> 125 ohm/sq) and set 1.8V VCM=0.90V divider
;;;        (R57=1.80 kohm, R53=0.35 kohm if VCM_1P8_TUNE=1).
;;;   4. Rescale ALL remaining active res_poly (/20) and res_pdiff (/8) across:
;;;      AMP1, AMP3, AMP4, AMP6, BIAS1, BIAS2, CMFB, DIFF_AMP, FLEXIBLE_REFERENCE,
;;;      BANDGAP, RANGE_SELECT, PAD_AIN_P, PAD_AIN_N, ADC1, ADC2, RES1, RES2.
;;;      (BYPASS/{R11,R12} originated from res_nwell ~1000 ohm/sq -> KEEP 1x!
;;;       SHA & AMPLIFIER1 already targeted to 50 / 40 / 80 ohm -> keep exact targets!)
;;;
;;; env: FIX_LIB=mypipe2255_v1 [DRY_RUN=1] [VCM_1P8_TUNE=1]
;;;      [OUT_CSV=/tmp/gate_m/res_fix_2255_v1.csv]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbResSI(v)
  let((r mul s)
    r = nil
    cond(
      (numberp(v) r = float(v))
      (stringp(v)
        s = lowerCase(v)
        mul = 1.0
        cond(
          (rexMatchp("meg$" s) mul = 1e6   r = atof(substring(s 1 (strlen(s) - 3))))
          (rexMatchp("f$"   s) mul = 1e-15 r = atof(substring(s 1 (strlen(s) - 1))))
          (rexMatchp("p$"   s) mul = 1e-12 r = atof(substring(s 1 (strlen(s) - 1))))
          (rexMatchp("n$"   s) mul = 1e-9  r = atof(substring(s 1 (strlen(s) - 1))))
          (rexMatchp("u$"   s) mul = 1e-6  r = atof(substring(s 1 (strlen(s) - 1))))
          (rexMatchp("m$"   s) mul = 1e-3  r = atof(substring(s 1 (strlen(s) - 1))))
          (rexMatchp("k$"   s) mul = 1e3   r = atof(substring(s 1 (strlen(s) - 1))))
          (t                   r = atof(s)))
        when(r r = r * mul)))
    r))

procedure( tbResIsDummy(inst)
  let((n1 n2 it netNm)
    n1 = nil
    n2 = nil
    foreach(it inst~>instTerms
      netNm = if(it~>net it~>net~>name nil)
      when(netNm
        if(not(n1) then n1 = netNm else when(not(n2) n2 = netNm))))
    and(n1 n2 equal(n1 n2))))

procedure( tbResApply(inst segLu segWu mInt dry)
  let((lStr wStr mStr)
    lStr = sprintf(nil "%.3fu" segLu)
    wStr = sprintf(nil "%.3fu" segWu)
    mStr = sprintf(nil "%d" mInt)
    unless(equal(dry "1")
      tbSet(inst "segL" lStr)
      tbSet(inst "segW" wStr)
      tbSet(inst "l"    lStr)
      tbSet(inst "w"    wStr)
      tbSet(inst "m"    mStr))
    list(lStr wStr mStr)))

;; Compute DBH-legal (segL_um >= 1.0, segW_um >= 0.4, m >= 1) for target R_ohm (Rsh=1000 ohm/sq)
procedure( tbResGeomForR(rTarget mPref)
  let((mUse segL segW)
    mUse = mPref
    when(mUse < 1 mUse = 1)
    ;; Keep segL >= 1.0u; adjust segW & m cleanly
    if( rTarget >= 2000.0 then
      progn(
        segW = 1.0
        segL = (rTarget * float(mUse) * segW) / 1000.0
        when(segL < 1.0
          segL = 1.0
          segW = (1000.0 * segL) / (rTarget * float(mUse))))
    else
      if( rTarget >= 200.0 then
        progn(
          segW = 2.0
          segL = (rTarget * float(mUse) * segW) / 1000.0
          when(segL < 1.0
            segL = 1.0
            segW = (1000.0 * segL) / (rTarget * float(mUse))))
      else
        progn(
          segL = 1.0
          segW = (1000.0 * segL) / (rTarget * float(mUse))
          when(segW > 20.0
            mUse = fix(ceiling((1000.0 * segL) / (rTarget * 12.5)))
            when(mUse < 1 mUse = 1)
            segW = (1000.0 * segL) / (rTarget * float(mUse))))))
    list(segL segW mUse)))

procedure( tbResCellScale(cn)
  cond(
    ;; res_poly cells -> Rsh ratio 1000/50 = 20.0
    (member(cn list("AMP3" "AMP4" "AMP6" "BIAS1" "BIAS2" "CMFB" "PAD_AIN_P" "PAD_AIN_N")) 20.0)
    ;; Flash ladders & midpoint dividers: scale by 5x (2 kohm/seg, low kickback & low DC power)
    (member(cn list("ADC1" "ADC2" "RES1" "RES2")) 5.0)
    ;; res_pdiff cells -> Rsh ratio 1000/125 = 8.0
    (member(cn list("AMP1" "BANDGAP" "FLEXIBLE_REFERENCE" "RANGE_SELECT")) 8.0)
    ;; DIFF_AMP mixes res_pdiff (R27,R32) and res_poly (R9,R10,R13,R15) -> handled per-instance
    (equal(cn "DIFF_AMP") 20.0)
    ;; Already targeted / res_nwell keep
    (t 1.0)))

let(( dst dry vcmTune outCsv fp mode nCells nResFix nSkip nQFix cells )
  dst     = getShellEnvVar("FIX_LIB")
  dry     = getShellEnvVar("DRY_RUN")
  vcmTune = getShellEnvVar("VCM_1P8_TUNE")
  outCsv  = getShellEnvVar("OUT_CSV")

  unless(dst     dst     = "mypipe2255_v1")
  unless(dry     dry     = "1")
  unless(vcmTune vcmTune = "1")
  unless(outCsv  outCsv  = sprintf(nil "/tmp/gate_m/res_fix_%s.csv" dst))

  mode = "a"
  when(equal(dry "1") mode = "r")
  fp = outfile(outCsv "w")
  when(fp
    fprintf(fp "cell,inst,action,old_L_u,old_W_u,old_m,old_R_ohm,new_L_u,new_W_u,new_m,new_R_ohm\n"))

  nCells  = 0
  nResFix = 0
  nSkip   = 0
  nQFix   = 0

  cells = list("SHA" "AMPLIFIER1" "AMP3" "AMP4" "AMP6" "BIAS1" "BIAS2" "CMFB"
               "BANDGAP" "DIFF_AMP" "FLEXIBLE_REFERENCE" "AMP1" "RANGE_SELECT"
               "PAD_AIN_P" "PAD_AIN_N" "ADC1" "ADC2" "RES1" "RES2")

  printf("\n=== tb_fix_analog_res_all lib=%s DRY_RUN=%s VCM_1P8_TUNE=%s ===\n"
         dst dry vcmTune)

  foreach(cn cells
    let(( cv inames i0 inm inst mn nloc )
      cv = dbOpenCellViewByType(dst cn "schematic" "schematic" mode)
      when(cv
        nCells = nCells + 1
        inames = nil
        foreach(i0 cv~>instances inames = cons(i0~>name inames))
        nloc = 0

        foreach(inm inames
          inst = dbGetInstByName(cv inm)
          when(inst && inst~>master
            mn = inst~>master~>cellName

            ;; 1. Fix BANDGAP Q100 emitter area multiplier (m=1 -> m=8)
            when(and(equal(cn "BANDGAP") equal(inm "Q100") rexMatchp("pnp" mn))
              unless(equal(dry "1")
                tbSet(inst "m" "8"))
              nQFix = nQFix + 1
              nloc  = nloc + 1
              printf("  BJT  BANDGAP/Q100 (%s): m 1 -> 8\n" mn)
              when(fp
                fprintf(fp "BANDGAP,Q100,BJT_M8,0,0,1,0,0,0,8,0\n")))

            ;; 2. Fix res_pp1_hsr_1k instances
            when(rexMatchp("^res_pp1_hsr_1k" mn)
              if( tbResIsDummy(inst) then
                nSkip = nSkip + 1
              else
                let(( oldL oldW oldM rOld scale rTgt g newL newW newM rNew act skipIt )
                  oldL = tbResSI(inst~>segL)
                  unless(oldL oldL = tbResSI(inst~>l))
                  oldW = tbResSI(inst~>segW)
                  unless(oldW oldW = tbResSI(inst~>w))
                  oldM = tbResSI(inst~>m)
                  unless(oldM && oldM > 0.0 oldM = 1.0)
                  unless(oldL && oldL > 0.0 oldL = 1.0e-6)
                  unless(oldW && oldW > 0.0 oldW = 1.0e-6)
                  rOld = 1000.0 * (oldL / oldW) / oldM
                  skipIt = nil
                  act = "SCALE"

                  cond(
                    ;; SHA exact 50 ohm degeneration targets (including missed R66!)
                    (and(equal(cn "SHA") member(inm list("R66" "R67" "R70" "R71" "R90" "R137")))
                      rTgt = 50.0
                      newL = 1.0
                      newW = 10.0
                      newM = 2
                      act  = "SHA_50R")

                    ;; AMPLIFIER1 exact targets (already 40/80 ohm, keep exact)
                    (and(equal(cn "AMPLIFIER1") member(inm list("R226" "R236")))
                      rTgt = 40.0
                      newL = 1.0
                      newW = 12.5
                      newM = 2
                      act  = "AMP1_40R")
                    (and(equal(cn "AMPLIFIER1") member(inm list("R244" "R245" "R246" "R247")))
                      rTgt = 80.0
                      newL = 1.0
                      newW = 12.5
                      newM = 1
                      act  = "AMP1_80R")

                    ;; 6 W/L-swapped 52.5u/1.3u res_pdiff bridge & cascode resistors!
                    ;; True unswapped R = 125 * (52.5 / 1.3) = 5048 ohm -> segL=5.048u segW=1.0u m=1
                    (or(and(equal(cn "FLEXIBLE_REFERENCE") member(inm list("R28" "R29" "R30" "R31")))
                        and(equal(cn "DIFF_AMP") member(inm list("R27" "R32"))))
                      rTgt = 5048.0
                      newL = 5.048
                      newW = 1.0
                      newM = 1
                      act  = "UNSWAP_5K05")

                    ;; BANDGAP 1.8V VCM=0.90V divider tuning (when VCM_1P8_TUNE=1)
                    ;; With Q100 m=8, R59=1.795k, R61=R62=8.097k, R57/R53 sets VCM=0.90V zero-TC
                    (and(equal(cn "BANDGAP") equal(inm "R57") equal(vcmTune "1"))
                      rTgt = 1483.0
                      newL = 2.966
                      newW = 2.0
                      newM = 1
                      act  = "BG_VCM_0P9")
                    (and(equal(cn "BANDGAP") equal(inm "R53") equal(vcmTune "1"))
                      rTgt = 311.0
                      newL = 1.244
                      newW = 2.0
                      newM = 2
                      act  = "BG_VCM_0P9")

                    ;; General 3-species sheet-resistance rescaling
                    (t
                      scale = tbResCellScale(cn)
                      if( scale <= 1.01 then
                        skipIt = t
                      else
                        progn(
                          ;; Guard idempotency: only rescale if still near original 1k/sq value
                          ;; Check via R_old > 150 ohm OR explicit PAD_AIN R1/R4 > 80 ohm
                          if( or(rOld > 150.0 and(member(cn list("PAD_AIN_P" "PAD_AIN_N")) rOld > 80.0)) then
                            progn(
                              rTgt = rOld / scale
                              g    = tbResGeomForR(rTgt fix(oldM + 0.5))
                              newL = nth(0 g)
                              newW = nth(1 g)
                              newM = nth(2 g)
                              act  = sprintf(nil "DIV_%.0f" scale))
                          else
                            skipIt = t)))))

                  if( skipIt then
                    nSkip = nSkip + 1
                  else
                    progn(
                      rNew = 1000.0 * (newL / newW) / float(newM)
                      tbResApply(inst newL newW newM dry)
                      nResFix = nResFix + 1
                      nloc    = nloc + 1
                      when(fp
                        fprintf(fp "%s,%s,%s,%.3f,%.3f,%.0f,%.2f,%.3f,%.3f,%d,%.2f\n"
                                cn inm act (oldL * 1e6) (oldW * 1e6) oldM rOld
                                newL newW newM rNew)))))))))

        when(nloc > 0
          printf("  RES  %-22s fixed=%L\n" cn nloc))
        unless(equal(dry "1")
          when(nloc > 0 dbSave(cv)))
        dbClose(cv))))

  when(fp close(fp))
  printf("RES_ALL SUMMARY lib=%s cells=%L res_fixed=%L bjt_fixed=%L skipped=%L csv=%s DRY_RUN=%s\n"
         dst nCells nResFix nQFix nSkip outCsv dry))
printf("FIX_RES_ALL_DONE\n")
exit
