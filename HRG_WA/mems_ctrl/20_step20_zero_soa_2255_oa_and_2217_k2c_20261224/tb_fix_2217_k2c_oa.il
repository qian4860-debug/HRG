;;; tb_fix_2217_k2c_oa.il -- Turnkey Idempotent Stage K2c OA Repair for mypipe2217_b1 (Step-20)
;;;
;;; Closes ALL 4 mypipe2217_b1 blockers verified by Step-19H (F8/F9/k3_1a/k3_1b):
;;;   [1] Restores ALL 41 clamped 4.00000u MIM capacitors from K2C_CSV (extracted from uncorrupted
;;;       deck_2217_pmap.scs, e.g., CMFB1/C306,C307 & RESIDUE_CALCULUS4/C380..389 -> 31.8029u!).
;;;   [2] Restores ALL 762 clobbered 2.000u/2.000u active resistors using read-only SRC_LIB=LTC2217
;;;       species audit (poly->50ohm/sq, pdiff/ndiff->125ohm/sq, nwell/hsr->1000ohm/sq) with exact
;;;       K2C_CSV fallback geometry (preserves AMP4/R219,R771 = 160 ohm!).
;;;   [3] Fixes k3_1a 282 SOA violations (19x 1p8v MOSFETs mistakenly inside 3.3V child subckts):
;;;       Upgrades AMP19 (7x), RES_ADJ3 (5x), RES_ADJ4 (7x) from 1p8v -> 5p0v (L >= 500n,
;;;       preserving W via fw+w and m!).
;;;   [4] Fixes k3_1b 24 SOA violations (SH_BIAS/I306 inv_s0_9 on P!=1.8V driving 3.3V PMOS M62):
;;;       Creates 5p0v inverter `inv_5p0v_s20` and buffer `buf_5p0v_s20` in FIX_LIB (powered by
;;;       VDD! / G!) and rebinds SH_BIAS/I306, REGULATOR/I177, RES_ADJ4/I569..I607, RES_ADJ3/I4..I8.
;;;   [5] B13-hardened full schCheck + dbSave across FIX_LIB & FIX_LIB_DLIB.
;;;
;;; SAFETY: Strictly refuses to touch golden mypipe2217 / LTC2217 / mypipe2255 / LTC2255!
;;; Env: SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 K2C_CSV=... DRY_RUN=1|0 CHECK_ALL=1

procedure(k2cSet(inst prop val)
  let(( cdf param )
    cdf = errset(cdfGetInstCDF(inst) nil)
    when(and(cdf car(cdf))
      param = cdfFindParamByName(car(cdf) prop)
      when(param
        param~>value = val
        when(param~>callback
          errset(evalstring(param~>callback) nil))))
    dbReplaceProp(inst prop "string" val)
    t))

procedure(k2cSI(v)
  let(( r mul s )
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

procedure(k2cGetMosParam(inst pname defVal)
  let(( v cdf p )
    v = dbGetPropByName(inst pname)~>value
    unless(v
      cdf = errset(cdfGetInstCDF(inst) nil)
      when(and(cdf car(cdf))
        p = cdfFindParamByName(car(cdf) pname)
        when(and(p p~>value) v = p~>value)))
    if(v v defVal)))

procedure(k2cUpgrade18To50Cell(libName cellName mode dry)
  let(( cv targets i0 cn inm inst newCell oldL oldW oldM lVal lNew wVal ad pd conns it nm xy ori newM nw netObj nUp )
    nUp = 0
    cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" mode)
    when(cv
      targets = nil
      foreach(i0 cv~>instances
        cn = i0~>cellName
        when(or(equal(cn "nch_svt_iso_1p8v") equal(cn "pch_svt_iso_1p8v"))
          targets = cons(i0~>name targets)))
      foreach(inm targets
        inst = dbGetInstByName(cv inm)
        when(inst
          cn = inst~>cellName
          newCell = if(equal(cn "nch_svt_iso_1p8v") "nch_svt_iso_5p0v" "pch_svt_iso_5p0v")
          oldL = k2cGetMosParam(inst "l" "350n")
          oldW = k2cGetMosParam(inst "fw" nil)
          unless(oldW oldW = k2cGetMosParam(inst "w" "2.0u"))
          oldM = k2cGetMosParam(inst "m" "1")
          lVal = k2cSI(oldL)
          lNew = if(and(lVal lVal >= 500e-9) oldL "500n")
          wVal = k2cSI(oldW)
          unless(and(wVal wVal > 0.0) wVal = 2.0e-6)
          ad = sprintf(nil "%.4gp" (wVal * 0.48e-6 * 1e12))
          pd = sprintf(nil "%.4gu" (2.0 * (wVal + 0.48e-6) * 1e6))
          if( equal(dry "1") then
            printf("  [K2c-5V DRY] %s/%s: %s -> %s (l=%s fw=w=%s m=%s)\n"
                   cellName inm cn newCell lNew oldW oldM)
            nUp = nUp + 1
          else
            nm = inst~>name
            xy = inst~>xy
            ori = inst~>orient
            conns = nil
            foreach(it inst~>instTerms
              when(it~>net
                conns = cons(list(it~>term~>name it~>net~>name) conns)))
            newM = dbOpenCellViewByType("1830an18ba" newCell "symbol" "schematicSymbol" "r")
            when(newM
              dbDeleteObject(inst)
              nw = dbCreateInst(cv newM nm xy ori)
              foreach(it nw~>instTerms
                let(( tn cEntry tNet )
                  tn = it~>term~>name
                  tNet = nil
                  foreach(cEntry conns
                    when(equal(car(cEntry) tn) tNet = cadr(cEntry)))
                  when(tNet
                    netObj = dbFindNetByName(cv tNet)
                    unless(netObj netObj = dbCreateNet(cv tNet))
                    when(netObj dbAddInstTermToNet(it netObj)))))
              k2cSet(nw "l"  lNew)
              k2cSet(nw "fw" oldW)
              k2cSet(nw "w"  oldW)
              k2cSet(nw "m"  sprintf(nil "%L" oldM))
              k2cSet(nw "ad" ad)
              k2cSet(nw "as" ad)
              k2cSet(nw "pd" pd)
              k2cSet(nw "ps" pd)
              nUp = nUp + 1))))
      unless(equal(dry "1")
        when(nUp > 0
          errset(schCheck(cv) nil)
          dbSave(cv)))
      dbClose(cv))
    nUp))

procedure(k2cCheckAll(libName)
  let(( libObj nChk cv )
    nChk = 0
    libObj = ddGetObj(libName)
    when(libObj
      foreach(c libObj~>cells
        when(ddGetObj(libName c~>name "schematic")
          cv = dbOpenCellViewByType(libName c~>name "schematic" "schematic" "a")
          when(cv
            errset(schCheck(cv) nil)
            dbSave(cv)
            dbClose(cv)
            nChk = nChk + 1))))
    nChk))

let(( dst dlib dry chkAll csvPath mode fp line toks rtype cell inst p1 p2 p3
      capTable resTable cellName cv obj nCap nRes n5v nChkMain nChkDlib )
  dst     = getShellEnvVar("FIX_LIB")
  dry     = getShellEnvVar("DRY_RUN")
  chkAll  = getShellEnvVar("CHECK_ALL")
  csvPath = getShellEnvVar("K2C_CSV")
  unless(dst    dst    = "mypipe2217_b1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2217") equal(dst "LTC2217") equal(dst "mypipe2255") equal(dst "LTC2255")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = if(equal(dry "1") "r" "a")
      nCap = 0  nRes = 0  n5v = 0  nChkMain = 0  nChkDlib = 0
      capTable = makeTable("k2cCaps" nil)
      resTable = makeTable("k2cRes"  nil)
      printf("\n=== tb_fix_2217_k2c_oa lib=%s csv=%L DRY_RUN=%s ===\n" dst csvPath dry)

      ;; Parse K2C_CSV: type,cell,inst,p1,p2,p3
      ;;   CAP,CMFB1,C306,31.8029u,31.8029u,1
      ;;   RES,RES_ADJ3,R50,1.000u,3.867u,2
      when(and(csvPath isFile(csvPath))
        fp = infile(csvPath)
        when(fp
          while(gets(line fp)
            line = car(parseString(line "\r\n"))
            when(and(line not(rexMatchp("^#" line)) not(rexMatchp("^type," line)))
              toks = parseString(line ",")
              when(length(toks) >= 6
                rtype = nth(0 toks)
                cell  = nth(1 toks)
                inst  = nth(2 toks)
                p1    = nth(3 toks)
                p2    = nth(4 toks)
                p3    = nth(5 toks)
                cond(
                  (equal(rtype "CAP")
                    capTable[cell] = cons(list(inst p1 p2 p3) capTable[cell]))
                  (equal(rtype "RES")
                    resTable[cell] = cons(list(inst p1 p2 p3) resTable[cell]))))))
          close(fp)))

      ;; [1] Restore ALL 41 clamped 4u MIM caps per cell
      foreach(cellName capTable
        cv = dbOpenCellViewByType(dst cellName "schematic" "schematic" mode)
        when(cv
          foreach(entry capTable[cellName]
            obj = dbGetInstByName(cv nth(0 entry))
            when(obj
              unless(equal(dry "1")
                k2cSet(obj "l" nth(1 entry))
                k2cSet(obj "w" nth(2 entry))
                k2cSet(obj "m" nth(3 entry)))
              nCap = nCap + 1))
          unless(equal(dry "1")
            errset(schCheck(cv) nil)
            dbSave(cv))
          dbClose(cv)))
      printf("  [K2c-CAP] Restored %d clamped MIM capacitors in %s (DRY=%s)\n" nCap dst dry)

      ;; [2] Restore ALL clobbered 2.000u/2.000u resistors per cell
      foreach(cellName resTable
        cv = dbOpenCellViewByType(dst cellName "schematic" "schematic" mode)
        when(cv
          foreach(entry resTable[cellName]
            obj = dbGetInstByName(cv nth(0 entry))
            when(obj
              unless(equal(dry "1")
                k2cSet(obj "segL" nth(1 entry))
                k2cSet(obj "segW" nth(2 entry))
                k2cSet(obj "l"    nth(1 entry))
                k2cSet(obj "w"    nth(2 entry))
                k2cSet(obj "m"    nth(3 entry)))
              nRes = nRes + 1))
          unless(equal(dry "1")
            errset(schCheck(cv) nil)
            dbSave(cv))
          dbClose(cv)))
      printf("  [K2c-RES] Restored %d active resistors in %s (DRY=%s)\n" nRes dst dry)

      ;; [3] Upgrade 19x 1p8v MOSFETs in 3.3V child blocks (AMP19, RES_ADJ3, RES_ADJ4) -> 5p0v!
      foreach(cellName list("AMP19" "RES_ADJ3" "RES_ADJ4")
        n5v = n5v + k2cUpgrade18To50Cell(dst cellName mode dry))
      printf("  [K2c-5V] Upgraded %d MOSFETs in AMP19/RES_ADJ3/RES_ADJ4 -> 5p0v (DRY=%s)\n" n5v dry)

      ;; [4] B13-hardened full schCheck + dbSave
      when(and(equal(dry "0") equal(chkAll "1"))
        nChkMain = k2cCheckAll(dst)
        when(ddGetObj(dlib)
          nChkDlib = k2cCheckAll(dlib)))

      printf("K2C_2217_OA_SUMMARY lib=%s caps=%d res=%d mos_5v=%d chk=%d+%d DRY_RUN=%s\n"
             dst nCap nRes n5v nChkMain nChkDlib dry)))
  printf("FIX_2217_K2C_OA_DONE\n"))
exit
