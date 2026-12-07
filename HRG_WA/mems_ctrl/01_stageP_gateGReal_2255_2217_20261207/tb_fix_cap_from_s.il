;;; tb_fix_cap_from_s.il (v2) -- Scalpel S2: rebuild every MIM from original LTC source area.
;;;
;;; Fixes google_md/10 P0-3 defects:
;;;   1. Guard rail: rejects SRC_LIB matching "^mypipe" unless ALLOW_MIGRATED_SRC=1,
;;;      preventing accidental reads from already-wiped mypipe2255/mypipe2217!
;;;      MUST run with SRC_LIB=LTC2255 (or LTC2217).
;;;   2. tbSI() now handles BOTH numbers (float/fixnum) and strings (fixing m=nil bug).
;;;   3. Prioritizes ALIB/pipcap area property `s` (C_orig = 1.1 fF/um^2 * s[um^2])
;;;      over stale `c`, with safe CDF fallback via errset.
;;;   4. Exact square perimeter equation: Ca*s^2 + 4*Cf*s = C_one = C_orig / m.
;;;   5. Writes unit-suffixed strings ("%.5fu") so DBH MIM CDF accepts them.
;;;   6. Dumps full per-capacitor audit CSV to OUT_CSV for Gate G-Real review.
;;;
;;; env: SRC_LIB=LTC2255 FIX_LIB=mypipe2255_v1 [DRY_RUN=1]
;;;      [OUT_CSV=/tmp/gate0/cap_audit_2255_v1.csv] [ALLOW_MIGRATED_SRC=0]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbSI2(v)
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

;; ALIB pipcap `s`: trailing "u" denotes square micro-metres, not a 1e-6 factor
procedure( tbAreaUm2(v)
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

procedure( tbGetInstProp(inst pname)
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

procedure( tbCellsList(ln)
  let((l acc)
    acc = nil
    l = ddGetObj(ln)
    when(l
      foreach(c l~>cells
        acc = cons(c~>name acc)))
    reverse(acc)))

procedure( tbMimSide(cone ca cf)
  let((disc)
    disc = 16.0 * cf * cf + 4.0 * ca * cone
    (sqrt(disc) - 4.0 * cf) / (2.0 * ca)))

let(( CA CF DENS src dst dry allowMig outCsv fp
      nCell nCap nFixed nMiss mode )
  CA   = 981.35e-6
  CF   = 116.96e-12
  DENS = 1.1e-15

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
          outCsv = sprintf(nil "/tmp/gate0/cap_audit_%s.csv" dst))
        fp = outfile(outCsv "w")
        when(fp
          fprintf(fp "cell,inst,src_master,src_s,src_c,m,C_orig_fF,C_one_fF,side_um,status\n"))

        nCell = 0
        nCap = 0
        nFixed = 0
        nMiss = 0
        mode = "a"
        when(equal(dry "1") mode = "r")
        printf("\n=== tb_fix_cap_from_s(v2) src=%s dst=%s DRY_RUN=%s ===\n" src dst dry)

        foreach(cn tbCellsList(dst)
          let(( dcv scv inames i0 inm inst oi smas rawS rawC rawM
                corig mval cone side sideS nloc status )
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
                    rawS = tbGetInstProp(oi "s")
                    rawC = tbGetInstProp(oi "c")
                    rawM = tbGetInstProp(oi "m")
                    ;; Fallback to dst m if src m absent
                    unless(rawM rawM = tbGetInstProp(inst "m"))
                    mval = tbSI2(rawM)
                    unless(mval && mval > 0.0 mval = 1.0)

                    ;; Prioritize ALIB pipcap area `s` over explicit `c`
                    corig = nil
                    when(rawS
                      let((aum2)
                        aum2 = tbAreaUm2(rawS)
                        when(aum2 && aum2 > 0.0
                          corig = DENS * aum2)))
                    unless(corig
                      when(rawC
                        let((cv2)
                          cv2 = tbSI2(rawC)
                          when(cv2 && cv2 > 0.0
                            corig = cv2))))

                    if( corig && corig > 0.0 then
                      progn(
                        cone = corig / mval
                        side = tbMimSide(cone CA CF)
                        sideS = sprintf(nil "%.5fu" (side * 1e6))
                        status = "OK"
                        nloc = nloc + 1
                        unless(equal(dry "1")
                          tbSet(inst "fw" sideS)
                          tbSet(inst "w"  sideS)
                          tbSet(inst "l"  sideS))
                        when(fp
                          fprintf(fp "%s,%s,%s,%L,%L,%.3g,%.3f,%.3f,%.4f,%s\n"
                                  cn inm smas rawS rawC mval
                                  (corig * 1e15) (cone * 1e15) (side * 1e6) status)))
                    else
                      progn(
                        nMiss = nMiss + 1
                        status = "MISS"
                        printf("  MISS %s/%s (src=%s rawS=%L rawC=%L)\n"
                               cn inm smas rawS rawC)
                        when(fp
                          fprintf(fp "%s,%s,%s,%L,%L,%.3g,0,0,0,%s\n"
                                  cn inm smas rawS rawC mval status)))))))
              nFixed = nFixed + nloc
              when(nloc > 0
                printf("  CAP %-16s %-24s restored=%L\n" dst cn nloc))
              unless(equal(dry "1")
                when(nloc > 0 dbSave(dcv)))
              when(scv dbClose(scv))
              dbClose(dcv)
              nCell = nCell + 1)))

        when(fp close(fp))
        printf("CAP SUMMARY src=%s dst=%s cells=%L caps=%L restored=%L missing=%L csv=%s DRY_RUN=%s\n"
               src dst nCell nCap nFixed nMiss outCsv dry))))

  printf("FIX_CAP_DONE\n"))
exit
