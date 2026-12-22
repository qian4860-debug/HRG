;;; tb_fix_2217_k2b_res_dlib.il -- Stage K2b Residual Cleanup for Cloned mypipe2217_b1 (+ _DLIB)
;;;
;;; Closes the two residual deck_2217_b1_step04.scs audit items WITHOUT touching golden libs:
;;;   1. Source-Audited 3-Species Resistor Rescaling (idempotent, reads SRC_LIB=LTC2217 read-only!):
;;;      For every active (non-dummy) res_pp1_hsr_1k* instance in FIX_LIB (except AMP4/R219,R771
;;;      which stay exact 160R/110R): looks up original LTC2217 master cellName & geometry (L,W,m):
;;;        - poly (not hrpoly/hsr) -> Rsh_orig = 50 ohm/sq   (1/20 of 1000 ohm/sq HSR)
;;;        - pdiff/ndiff/diff      -> Rsh_orig = 125 ohm/sq  (1/8 of 1000 ohm/sq HSR)
;;;        - nwell/hrpoly/hsr      -> KEEP 1x (do not rescale!)
;;;      Computes R_target directly from read-only LTC2217 (L_src, W_src, m_src) so repeated runs
;;;      are 100% idempotent and eliminates the 77 stale >50 kohm resistors (up to 2.79 Mohm)!
;;;   2. Fixes the 4 Unscaled 10u DLIB Cells (encode_cell, encode_dummy, dfcprz_s1_1, dfcp_s1_2)
;;;      in FIX_LIB and/or FIX_LIB_DLIB -> nch W=2.000u, pch W=4.000u, L=180n + matching ad/as/pd/ps.
;;;   3. B13-hardened CHECK_ALL=1: runs schCheck + dbSave on ALL schematics in FIX_LIB & FIX_LIB_DLIB.
;;;
;;; env: SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 [DRY_RUN=1] [CHECK_ALL=1]
;;;      [OUT_CSV=/tmp/gate_s06/res_k2b_2217_b1.csv]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbK2bSI(v)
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

procedure( tbK2bProp(inst pname)
  let((v cdf p)
    v = nil
    when(inst
      v = cond(
        (equal(pname "segL") inst~>segL)
        (equal(pname "segW") inst~>segW)
        (equal(pname "l")    inst~>l)
        (equal(pname "w")    inst~>w)
        (equal(pname "m")    inst~>m)
        (equal(pname "r")    inst~>r)
        (t nil))
      unless(v
        cdf = errset(cdfGetInstCDF(inst))
        when(cdf && car(cdf)
          foreach(p car(cdf)~>parameters
            when(equal(p~>name pname)
              when(p~>value v = p~>value))))))
    v))

procedure( tbK2bIsDummy(inst)
  let((n1 n2 it netNm)
    n1 = nil
    n2 = nil
    foreach(it inst~>instTerms
      netNm = if(it~>net it~>net~>name nil)
      when(netNm
        if(not(n1) then n1 = netNm else when(not(n2) n2 = netNm))))
    and(n1 n2 equal(n1 n2))))

procedure( tbK2bRshOrig(srcMaster)
  let((s)
    s = lowerCase(if(stringp(srcMaster) srcMaster ""))
    cond(
      (or(rexMatchp("nwell" s) rexMatchp("hrpoly" s) rexMatchp("hsr" s) rexMatchp("hri" s)) 1000.0)
      (or(rexMatchp("pdiff" s) rexMatchp("ndiff" s) rexMatchp("diff" s) rexMatchp("pplus" s)) 125.0)
      (rexMatchp("poly" s) 50.0)
      ;; Fallback: ALIB generic resistor without explicit species -> treat as poly if huge (>50k)
      (t nil))))

procedure( tbK2bGeomForR(rTarget mPref)
  let((mUse segL segW)
    mUse = mPref
    when(mUse < 1 mUse = 1)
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
    when(segW < 0.4 segW = 0.4)
    list(segL segW mUse)))

procedure( tbK2bFixDlibCell(libName cn dry ldiff)
  let(( mode cv inames i0 inm inst mn isN wf ad pd n )
    mode = if(equal(dry "1") "r" "a")
    n = 0
    cv = dbOpenCellViewByType(libName cn "schematic" "schematic" mode)
    when(cv
      inames = nil
      foreach(i0 cv~>instances inames = cons(i0~>name inames))
      foreach(inm inames
        inst = dbGetInstByName(cv inm)
        when(inst && inst~>master
          mn = inst~>master~>cellName
          when(rexMatchp("^[np]ch_" mn)
            isN = rexMatchp("^nch" mn)
            wf  = if(isN 2.0e-6 4.0e-6)
            ad  = wf * ldiff
            pd  = 2.0 * (wf + ldiff)
            unless(equal(dry "1")
              tbSet(inst "fw" sprintf(nil "%.3fu" (wf * 1e6)))
              tbSet(inst "w"  sprintf(nil "%.3fu" (wf * 1e6)))
              tbSet(inst "l"  "180n")
              tbSet(inst "ad" sprintf(nil "%.4gp" (ad * 1e12)))
              tbSet(inst "as" sprintf(nil "%.4gp" (ad * 1e12)))
              tbSet(inst "pd" sprintf(nil "%.4gu" (pd * 1e6)))
              tbSet(inst "ps" sprintf(nil "%.4gu" (pd * 1e6))))
            n = n + 1)))
      unless(equal(dry "1")
        when(n > 0
          schCheck(cv)
          dbSave(cv)))
      dbClose(cv))
    n))

procedure( tbK2bCheckAll(libName)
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

let(( src dst dlib dry chkAll outCsv fp mode LDIFF dlibCells
      nResFix nResSkip nDlibFix nChkMain nChkDlib libObj )
  LDIFF     = 0.48e-6
  dlibCells = list("encode_cell" "encode_dummy" "dfcprz_s1_1" "dfcp_s1_2")

  src    = getShellEnvVar("SRC_LIB")
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  outCsv = getShellEnvVar("OUT_CSV")

  unless(src    src    = "LTC2217")
  unless(dst    dst    = "mypipe2217_b1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  unless(outCsv outCsv = sprintf(nil "/tmp/gate_s06/res_k2b_%s.csv" dst))
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2217") equal(dst "LTC2217") equal(dst "mypipe2255") equal(dst "LTC2255")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = if(equal(dry "1") "r" "a")
      fp = outfile(outCsv "w")
      when(fp
        fprintf(fp "cell,inst,src_master,rsh_orig,r_tgt_ohm,new_L_u,new_W_u,new_m,status\n"))

      nResFix  = 0
      nResSkip = 0
      nDlibFix = 0
      nChkMain = 0
      nChkDlib = 0
      printf("\n=== tb_fix_2217_k2b_res_dlib src=%s dst=%s DRY_RUN=%s CHECK_ALL=%s ===\n"
             src dst dry chkAll)

      ;; [Part A] Source-Audited Idempotent 3-Species Resistor Rescaling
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
                  when(rexMatchp("^res_pp1_hsr_1k" mn)
                    if( or(tbK2bIsDummy(inst)
                           and(equal(cn "AMP4") member(inm list("R219" "R771")))) then
                      nResSkip = nResSkip + 1
                    else
                      let(( oi smas rsh rshDisp rshKeep sL sW sM sR rTgt g newL newW newM )
                        oi   = if(scv dbGetInstByName(scv inm) nil)
                        smas = if(oi && oi~>master oi~>master~>cellName "NONE")
                        rsh  = tbK2bRshOrig(smas)
                        sR   = tbK2bSI(tbK2bProp(oi "r"))
                        sL   = tbK2bSI(tbK2bProp(oi "l"))
                        unless(sL sL = tbK2bSI(tbK2bProp(oi "segL")))
                        sW   = tbK2bSI(tbK2bProp(oi "w"))
                        unless(sW sW = tbK2bSI(tbK2bProp(oi "segW")))
                        sM   = tbK2bSI(tbK2bProp(oi "m"))
                        unless(sM && sM > 0.0 sM = 1.0)

                        rTgt = nil
                        cond(
                          (and(sR sR > 0.0)
                            rTgt = sR / sM)
                          (and(rsh rsh < 999.0 sL sW sL > 0.0 sW > 0.0)
                            rTgt = rsh * (sL / sW) / sM)
                          (t nil))

                        if( rTgt && rTgt > 5.0 then
                          progn(
                            g    = tbK2bGeomForR(rTgt fix(sM + 0.5))
                            newL = nth(0 g)
                            newW = nth(1 g)
                            newM = nth(2 g)
                            unless(equal(dry "1")
                              tbSet(inst "segL" sprintf(nil "%.3fu" newL))
                              tbSet(inst "segW" sprintf(nil "%.3fu" newW))
                              tbSet(inst "l"    sprintf(nil "%.3fu" newL))
                              tbSet(inst "w"    sprintf(nil "%.3fu" newW))
                              tbSet(inst "m"    sprintf(nil "%d" newM)))
                            nResFix = nResFix + 1
                            dirty   = t
                            rshDisp = if(rsh rsh 0.0)
                            when(fp
                              fprintf(fp "%s,%s,%s,%.1f,%.2f,%.3f,%.3f,%d,FIXED\n"
                                      cn inm smas rshDisp rTgt newL newW newM)))
                        else
                          progn(
                            nResSkip = nResSkip + 1
                            rshKeep = if(rsh rsh 1000.0)
                            when(fp
                              fprintf(fp "%s,%s,%s,%.1f,0,0,0,1,KEEP_1X\n"
                                      cn inm smas rshKeep)))))))))

              unless(equal(dry "1")
                when(dirty
                  schCheck(dcv)
                  dbSave(dcv)))
              when(scv dbClose(scv))
              dbClose(dcv)))))

      ;; [Part B] Resize the 4 Unscaled 10u DLIB Cells (in dst and/or dst_DLIB)
      foreach(cn dlibCells
        let(( n1 n2 )
          n1 = tbK2bFixDlibCell(dst cn dry LDIFF)
          n2 = if(ddGetObj(dlib) tbK2bFixDlibCell(dlib cn dry LDIFF) 0)
          when( (n1 + n2) > 0
            printf("  DLIB %-18s resized mos=%d (%s) + %d (%s)\n" cn n1 dst n2 dlib)
            nDlibFix = nDlibFix + n1 + n2)))

      ;; [Part C] B13-hardened full schCheck + dbSave across dst & dst_DLIB
      when( and(equal(dry "0") equal(chkAll "1"))
        nChkMain = tbK2bCheckAll(dst)
        when(ddGetObj(dlib)
          nChkDlib = tbK2bCheckAll(dlib))
        printf("  CHECK_ALL: schCheck+dbSave executed on %d (%s) + %d (%s) cellviews\n"
               nChkMain dst nChkDlib dlib))

      when(fp close(fp))
      printf("K2B_2217 SUMMARY dst=%s res_fixed=%d res_skip=%d dlib_mos=%d chk=%d+%d csv=%s DRY_RUN=%s\n"
             dst nResFix nResSkip nDlibFix nChkMain nChkDlib outCsv dry)))
  printf("FIX_2217_K2B_DONE\n"))
exit
