;;; tb_fix_cap_from_s_v3.il -- Scalpel S2 (v3): restore MIM sizes WITHOUT m-division bug.
;;;
;;; Root cause fixed (google_md/13 F3):
;;;   In LTC2255_ALIB/{pipcap, nmoscap, pmoscap}, `s` is PER-UNIT area (um^2), NOT
;;;   the total area of `m` parallel units! Dividing `DENS * s` by `m` shrunk all 34
;;;   m>1 capacitors by m-fold:
;;;     - PIPELINED_ADC_STAGE1/{C45,C49} (m=4): 895 fF -> 223.7 fF (MDAC gain 4 -> 16!)
;;;     - 17 bypass/DAC/bootstrap caps pushed below DBH DRC minimum 4.0 um!
;;;
;;; v3 rules:
;;;   1. When capacitance comes from ALIB per-unit area `s`:
;;;        C_one = DENS * area_um2   (DO NOT divide by m!)
;;;        C_tot = C_one * m
;;;   2. ONLY divide by m when falling back to an explicit lumped `c` property.
;;;   3. Clamp side >= 4.00000 um (DBH cap_mim_m3m4_1f DRC min) and flag CLAMP_4U in CSV.
;;;   4. Preserve guard rail rejecting SRC_LIB matching "^mypipe" unless ALLOW_MIGRATED_SRC=1.
;;;
;;; env: SRC_LIB=LTC2255 FIX_LIB=mypipe2255_v1 [DRY_RUN=1]
;;;      [OUT_CSV=/tmp/gate_m/cap_audit_v3_2255_v1.csv] [ALLOW_MIGRATED_SRC=0]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbSI3(v)
  let((r mul s)
    r = nil
    cond(
      (numberp(v)
        r = float(v))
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

procedure( tbAreaUm2v3(v)
  let((txt r)
    r = nil
    cond(
      (numberp(v)
        r = float(v))
      (stringp(v)
        txt = lowerCase(v)
        when(rexMatchp("u$" txt)
          txt = substring(txt 1 (strlen(txt) - 1)))
        r = atof(txt)))
    r))

procedure( tbGetProp3(inst pname)
  let((v cdf p)
    v = nil
    when(inst
      v = cond(
        (equal(pname "s") inst~>s)
        (equal(pname "c") inst~>c)
        (equal(pname "m") inst~>m)
        (t nil))
      unless(v
        cdf = errset(cdfGetInstCDF(inst))
        when(cdf && car(cdf)
          foreach(p car(cdf)~>parameters
            when(equal(p~>name pname)
              when(p~>value v = p~>value))))))
    v))

procedure( tbCellsList3(ln)
  let((l acc)
    acc = nil
    l = ddGetObj(ln)
    when(l
      foreach(c l~>cells
        acc = cons(c~>name acc)))
    reverse(acc)))

procedure( tbMimSide3(cone ca cf)
  let((disc)
    disc = 16.0 * cf * cf + 4.0 * ca * cone
    (sqrt(disc) - 4.0 * cf) / (2.0 * ca)))

let(( CA CF DENS MIN_SIDE src dst dry allowMig outCsv fp
      nCell nCap nFixed nClamp nMiss mode )
  CA       = 981.35e-6
  CF       = 116.96e-12
  DENS     = 1.1e-15
  MIN_SIDE = 4.0e-6

  src      = getShellEnvVar("SRC_LIB")
  dst      = getShellEnvVar("FIX_LIB")
  dry      = getShellEnvVar("DRY_RUN")
  allowMig = getShellEnvVar("ALLOW_MIGRATED_SRC")
  outCsv   = getShellEnvVar("OUT_CSV")

  unless(dry dry = "1")
  unless(allowMig allowMig = "0")

  if( not(and(src dst)) then
    printf("ERROR: set SRC_LIB (e.g. LTC2255) and FIX_LIB (e.g. mypipe2255_v1)\n")
  else
    if( and(rexMatchp("^mypipe" src) not(equal(allowMig "1"))) then
      printf("ERROR: REFUSING SRC_LIB=%s (migrated lib caps are wiped to 1pF)!\n" src)
      printf("       Use SRC_LIB=LTC2255 or LTC2217 (or set ALLOW_MIGRATED_SRC=1).\n")
    else
      progn(
        unless(outCsv
          outCsv = sprintf(nil "/tmp/gate_m/cap_audit_v3_%s.csv" dst))
        fp = outfile(outCsv "w")
        when(fp
          fprintf(fp "cell,inst,src_master,src_s,src_c,m,mode,C_one_fF,C_tot_fF,side_um,status\n"))

        nCell  = 0
        nCap   = 0
        nFixed = 0
        nClamp = 0
        nMiss  = 0
        mode   = "a"
        when(equal(dry "1") mode = "r")
        printf("\n=== tb_fix_cap_from_s_v3 src=%s dst=%s DRY_RUN=%s ===\n" src dst dry)

        foreach(cn tbCellsList3(dst)
          let(( dcv scv inames i0 inm inst oi smas rawS rawC rawM
                mval cone ctot side sideS srcMode status nloc )
            dcv = dbOpenCellViewByType(dst cn "schematic" "schematic" mode)
            when(dcv
              scv = dbOpenCellViewByType(src cn "schematic" "schematic" "r")
              inames = nil
              foreach(i0 dcv~>instances
                inames = cons(i0~>name inames))
              nloc = 0
              foreach(inm inames
                inst = dbGetInstByName(dcv inm)
                when(inst && inst~>master
                  when(equal(inst~>master~>cellName "cap_mim_m3m4_1f")
                    nCap = nCap + 1
                    oi = nil
                    when(scv oi = dbGetInstByName(scv inm))
                    smas = if(oi && oi~>master oi~>master~>cellName "MISSING")
                    rawS = tbGetProp3(oi "s")
                    rawC = tbGetProp3(oi "c")
                    rawM = tbGetProp3(oi "m")
                    unless(rawM rawM = tbGetProp3(inst "m"))
                    mval = tbSI3(rawM)
                    unless(mval && mval > 0.0 mval = 1.0)

                    cone = nil
                    srcMode = "NONE"
                    when(rawS
                      let((aum2)
                        aum2 = tbAreaUm2v3(rawS)
                        when(aum2 && aum2 > 0.0
                          ;; CRITICAL v3 FIX: `s` is PER-UNIT area, DO NOT divide by m!
                          cone = DENS * aum2
                          srcMode = "PER_UNIT_S")))
                    unless(cone
                      when(rawC
                        let((cv2)
                          cv2 = tbSI3(rawC)
                          when(cv2 && cv2 > 0.0
                            cone = cv2 / mval
                            srcMode = "LUMPED_C"))))

                    if( cone && cone > 0.0 then
                      progn(
                        side = tbMimSide3(cone CA CF)
                        status = "OK"
                        when(side < MIN_SIDE
                          side = MIN_SIDE
                          status = "CLAMP_4U"
                          nClamp = nClamp + 1)
                        ctot = (CA * side * side + 4.0 * CF * side) * mval
                        sideS = sprintf(nil "%.5fu" (side * 1e6))
                        nloc = nloc + 1
                        unless(equal(dry "1")
                          tbSet(inst "fw" sideS)
                          tbSet(inst "w"  sideS)
                          tbSet(inst "l"  sideS))
                        when(fp
                          fprintf(fp "%s,%s,%s,%L,%L,%.3g,%s,%.3f,%.3f,%.4f,%s\n"
                                  cn inm smas rawS rawC mval srcMode
                                  (cone * 1e15) (ctot * 1e15) (side * 1e6) status)))
                    else
                      progn(
                        nMiss = nMiss + 1
                        status = "MISS"
                        printf("  MISS %s/%s (src=%s rawS=%L rawC=%L)\n"
                               cn inm smas rawS rawC)
                        when(fp
                          fprintf(fp "%s,%s,%s,%L,%L,%.3g,NONE,0,0,0,%s\n"
                                  cn inm smas rawS rawC mval status)))))))
              nFixed = nFixed + nloc
              when(nloc > 0
                printf("  CAP3 %-16s %-24s restored=%L\n" dst cn nloc))
              unless(equal(dry "1")
                when(nloc > 0 dbSave(dcv)))
              when(scv dbClose(scv))
              dbClose(dcv)
              nCell = nCell + 1)))

        when(fp close(fp))
        printf("CAP3 SUMMARY src=%s dst=%s cells=%L caps=%L restored=%L clamped4u=%L missing=%L csv=%s DRY_RUN=%s\n"
               src dst nCell nCap nFixed nClamp nMiss outCsv dry))))

  printf("FIX_CAP_V3_DONE\n"))
exit
