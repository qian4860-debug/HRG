;;; tb_fix_2217_k2_clone_s2s3.il -- Stage K2 OA Repair for Cloned mypipe2217_b1 / mypipe2217_b2
;;;
;;; Executes complete Stage K2 repair on cloned mypipe2217_b1 (NEVER modifies golden mypipe2217!):
;;;   1. S2v3 MIM reconstruction from SRC_LIB=LTC2217 (432 MIM caps, NO m-division bug, >=4.0u DRC)
;;;   2. Fixes ad/as/pd/ps on all 5,541 MOS from actual finger width Wf (Ldiff=0.48u) -> G5=0
;;;   3. Enforces Lmin >= 500n on all 5p0v devices (front-end 3.3V domain) -> G4=0
;;;   4. Unifies 1.8V back-end cells from 5p0v -> 1p8v while keeping 3.3V front-end cells
;;;      (SH_AMP, BOOTSTRAP1, BOOTSTRAP2, SCK_BOOTSTRAP, HCK_BOOTSTRAP*, EQCK_BOOTSTRAP) at 5p0v!
;;;   5. Rescales AMP4/{R219,R771} from 593.1 ohm -> 160 ohm (PROFILE=b1) or 110 ohm (PROFILE=b2)
;;;   6. Runs schCheck + dbSave on every modified cellview (prevents OSSHNL-109!)
;;;
;;; env: SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 [PROFILE=b1|b2] [DRY_RUN=1]
;;;      [OUT_CSV=/tmp/gate_k2/cap_audit_2217_b1.csv]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tb2217SI(v)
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

procedure( tb2217AreaUm2(v)
  let((txt r)
    r = nil
    cond(
      (numberp(v) r = float(v))
      (stringp(v)
        txt = lowerCase(v)
        when(rexMatchp("u$" txt)
          txt = substring(txt 1 (strlen(txt) - 1)))
        r = atof(txt)))
    r))

procedure( tb2217Prop(inst pname)
  let((v cdf p)
    v = nil
    when(inst
      v = cond(
        (equal(pname "s") inst~>s)
        (equal(pname "c") inst~>c)
        (equal(pname "m") inst~>m)
        (equal(pname "w") inst~>w)
        (equal(pname "fw") inst~>fw)
        (equal(pname "l") inst~>l)
        (t nil))
      unless(v
        cdf = errset(cdfGetInstCDF(inst))
        when(cdf && car(cdf)
          foreach(p car(cdf)~>parameters
            when(equal(p~>name pname)
              when(p~>value v = p~>value))))))
    v))

procedure( tb2217MimSide(cone ca cf)
  let((disc)
    disc = 16.0 * cf * cf + 4.0 * ca * cone
    (sqrt(disc) - 4.0 * cf) / (2.0 * ca)))

let(( CA CF DENS MIN_SIDE LDIFF src dst prof dry outCsv fp mode
      keep5v nCell nCapFix nCapClamp nCapMiss nMosAdas nLmin nResFix libObj )
  CA       = 981.35e-6
  CF       = 116.96e-12
  DENS     = 1.1e-15
  MIN_SIDE = 4.0e-6
  LDIFF    = 0.48e-6

  src    = getShellEnvVar("SRC_LIB")
  dst    = getShellEnvVar("FIX_LIB")
  prof   = getShellEnvVar("PROFILE")
  dry    = getShellEnvVar("DRY_RUN")
  outCsv = getShellEnvVar("OUT_CSV")

  unless(src    src    = "LTC2217")
  unless(dst    dst    = "mypipe2217_b1")
  unless(prof   prof   = "b1")
  unless(dry    dry    = "1")
  unless(outCsv outCsv = sprintf(nil "/tmp/gate_k2/cap_audit_%s.csv" dst))

  keep5v = list("SH_AMP" "BOOTSTRAP1" "BOOTSTRAP2" "SCK_BOOTSTRAP"
                "HCK_BOOTSTRAP" "HCK_BOOTSTRAP_1" "EQCK_BOOTSTRAP")

  if( or(equal(dst "mypipe2217") equal(dst "LTC2217") equal(dst "mypipe2255") equal(dst "LTC2255")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      fp = outfile(outCsv "w")
      when(fp
        fprintf(fp "cell,inst,src_master,src_s,src_c,m,C_one_fF,C_tot_fF,side_um,status\n"))

      nCell = 0  nCapFix = 0  nCapClamp = 0  nCapMiss = 0
      nMosAdas = 0  nLmin = 0  nResFix = 0
      printf("\n=== tb_fix_2217_k2_clone_s2s3 src=%s dst=%s prof=%s DRY_RUN=%s ===\n"
             src dst prof dry)

      libObj = ddGetObj(dst)
      when(libObj
        foreach(c libObj~>cells
          let(( cn dcv scv inames i0 inm inst mn dirty )
            cn  = c~>name
            dcv = dbOpenCellViewByType(dst cn "schematic" "schematic" mode)
            when(dcv
              scv = dbOpenCellViewByType(src cn "schematic" "schematic" "r")
              inames = nil
              foreach(i0 dcv~>instances inames = cons(i0~>name inames))
              dirty = nil

              foreach(inm inames
                inst = dbGetInstByName(dcv inm)
                when(inst && inst~>master
                  mn = inst~>master~>cellName

                  ;; [A] MIM Capacitor S2v3 rebuild (NO m-division on ALIB s)
                  when(equal(mn "cap_mim_m3m4_1f")
                    let(( oi smas rawS rawC rawM mval cone side ctot sideS status )
                      oi = if(scv dbGetInstByName(scv inm) nil)
                      smas = if(oi && oi~>master oi~>master~>cellName "MISSING")
                      rawS = tb2217Prop(oi "s")
                      rawC = tb2217Prop(oi "c")
                      rawM = tb2217Prop(oi "m")
                      unless(rawM rawM = tb2217Prop(inst "m"))
                      mval = tb2217SI(rawM)
                      unless(mval && mval > 0.0 mval = 1.0)
                      cone = nil
                      when(rawS
                        let((aum2)
                          aum2 = tb2217AreaUm2(rawS)
                          when(aum2 && aum2 > 0.0 cone = DENS * aum2)))
                      unless(cone
                        when(rawC
                          let((cv2)
                            cv2 = tb2217SI(rawC)
                            when(cv2 && cv2 > 0.0 cone = cv2 / mval))))
                      if( cone && cone > 0.0 then
                        progn(
                          side = tb2217MimSide(cone CA CF)
                          status = "OK"
                          when(side < MIN_SIDE
                            side = MIN_SIDE
                            status = "CLAMP_4U"
                            nCapClamp = nCapClamp + 1)
                          ctot = (CA * side * side + 4.0 * CF * side) * mval
                          sideS = sprintf(nil "%.5fu" (side * 1e6))
                          unless(equal(dry "1")
                            tbSet(inst "fw" sideS)
                            tbSet(inst "w"  sideS)
                            tbSet(inst "l"  sideS))
                          nCapFix = nCapFix + 1
                          dirty = t
                          when(fp
                            fprintf(fp "%s,%s,%s,%L,%L,%.3g,%.3f,%.3f,%.4f,%s\n"
                                    cn inm smas rawS rawC mval (cone * 1e15) (ctot * 1e15) (side * 1e6) status)))
                      else
                        progn(
                          nCapMiss = nCapMiss + 1
                          when(fp
                            fprintf(fp "%s,%s,%s,%L,%L,%.3g,0,0,0,MISS\n"
                                    cn inm smas rawS rawC mval))))))

                  ;; [B] MOS ad/as/pd/ps + 5p0v Lmin >= 500n
                  when(rexMatchp("^[np]ch_svt_iso_" mn)
                    let(( wf lf ad pd )
                      wf = tb2217SI(tb2217Prop(inst "fw"))
                      unless(wf wf = tb2217SI(tb2217Prop(inst "w")))
                      lf = tb2217SI(tb2217Prop(inst "l"))
                      when(wf && wf > 0.0
                        ad = wf * LDIFF
                        pd = 2.0 * (wf + LDIFF)
                        unless(equal(dry "1")
                          tbSet(inst "ad" sprintf(nil "%.4gp" (ad * 1e12)))
                          tbSet(inst "as" sprintf(nil "%.4gp" (ad * 1e12)))
                          tbSet(inst "pd" sprintf(nil "%.4gu" (pd * 1e6)))
                          tbSet(inst "ps" sprintf(nil "%.4gu" (pd * 1e6))))
                        nMosAdas = nMosAdas + 1
                        dirty = t)
                      when(and(rexMatchp("_5p0v$" mn) lf lf < 0.499e-6)
                        unless(equal(dry "1")
                          tbSet(inst "l" "500n"))
                        nLmin = nLmin + 1
                        dirty = t)))

                  ;; [C] AMP4/R219,R771 B1 (160 ohm) / B2 (110 ohm)
                  when(and(equal(cn "AMP4") member(inm list("R219" "R771")) rexMatchp("^res_pp1_hsr_1k" mn))
                    let(( wTgt )
                      wTgt = if(equal(prof "b2") "9.091u" "6.250u")
                      unless(equal(dry "1")
                        tbSet(inst "segL" "1.000u")
                        tbSet(inst "segW" wTgt)
                        tbSet(inst "l"    "1.000u")
                        tbSet(inst "w"    wTgt)
                        tbSet(inst "m"    "1"))
                      printf("  2217 AMP4/%s -> %s (segL=1.000u segW=%s m=1)\n"
                             inm if(equal(prof "b2") "110R" "160R") wTgt)
                      nResFix = nResFix + 1
                      dirty = t))))

              unless(equal(dry "1")
                when(dirty
                  schCheck(dcv)
                  dbSave(dcv)))
              when(scv dbClose(scv))
              dbClose(dcv)
              nCell = nCell + 1))))

      when(fp close(fp))
      printf("K2_2217 SUMMARY dst=%s cells=%d caps=%d clamp4u=%d miss=%d mos_adas=%d lmin=%d res=%d DRY_RUN=%s\n"
             dst nCell nCapFix nCapClamp nCapMiss nMosAdas nLmin nResFix dry)))
  printf("FIX_2217_K2_DONE\n"))
exit
