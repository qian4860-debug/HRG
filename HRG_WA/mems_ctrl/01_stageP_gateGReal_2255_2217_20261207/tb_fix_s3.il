;;; tb_fix_s3.il (v2) -- Scalpel S3: 5V Lmin clamp + D2 resistor rescale + M119 W/L fix.
;;;
;;; Fixes google_md/10 defects:
;;;   1. Fixes all 9 missing-parenthesis SKILL syntax bugs in tbResTarget / tbApplyRes
;;;      (when(equal(cname "SHA") ...) and when(member(inm ...) ...)).
;;;   2. Clamps all *_5p0v devices with L < 0.50 um -> l="500n" (string with unit!).
;;;   3. Rescales core degeneration / load resistors (D2 / Trap-2):
;;;        2255 SHA/{R70,R68,R67,R71,R90,R137}  -> 50 ohm  (segW=10u, segL=1.0u, m=2)
;;;        2255 AMPLIFIER1/{R236,R226}          -> 40 ohm  (segW=12.5u, segL=1.0u, m=2)
;;;        2255 AMPLIFIER1/{R244,R245,R246,R247}-> 80 ohm  (segW=12.5u, segL=1.0u, m=1)
;;;        2217 AMP4/{R219,R771}                -> 160 ohm (MODE=B1) or 110 ohm (MODE=B2)
;;;   4. Fixes newly discovered W/L-swapped switch INPUT_SH/M119
;;;      (W=350n, L=10.1u -> fw=w="10.1u", l="500n", ad=as=4.848e-12, pd=ps=2.116e-5).
;;;   5. Saves with dbSave(cv) without destructive schCheck(cv).
;;;
;;; env: FIX_LIB=mypipe2255_v1 [FIX_DLIB=mypipe2255_v1_DLIB] [MODE=B1] [DRY_RUN=1]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

procedure( tbS3SI(v)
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

procedure( tbS3Cells(ln)
  let((l acc)
    acc = nil
    l = ddGetObj(ln)
    when(l
      foreach(c l~>cells
        acc = cons(c~>name acc)))
    reverse(acc)))

procedure( tbResTargetV2(cname inm mode2217)
  let((rv)
    rv = nil
    when(equal(cname "SHA")
      when(member(inm list("R70" "R68" "R67" "R71" "R90" "R137"))
        rv = "50"))
    when(equal(cname "AMPLIFIER1")
      when(member(inm list("R236" "R226"))
        rv = "40")
      when(member(inm list("R244" "R245" "R246" "R247"))
        rv = "80"))
    when(equal(cname "AMP4")
      when(member(inm list("R219" "R771"))
        rv = if(equal(mode2217 "B2") "110" "160")))
    rv))

procedure( tbApplyResV2(inst rv)
  cond(
    (equal(rv "50")
      tbSet(inst "segW" "10u")
      tbSet(inst "segL" "1.0u")
      tbSet(inst "m" "2"))
    (equal(rv "40")
      tbSet(inst "segW" "12.5u")
      tbSet(inst "segL" "1.0u")
      tbSet(inst "m" "2"))
    (equal(rv "80")
      tbSet(inst "segW" "12.5u")
      tbSet(inst "segL" "1.0u")
      tbSet(inst "m" "1"))
    (equal(rv "160")
      tbSet(inst "segW" "6.25u")
      tbSet(inst "segL" "1.0u")
      tbSet(inst "m" "1"))
    (equal(rv "110")
      tbSet(inst "segW" "9.09u")
      tbSet(inst "segL" "1.0u")
      tbSet(inst "m" "1"))))

let(( lib dlib dry mode2217 nL nR nWL openMode )
  lib      = getShellEnvVar("FIX_LIB")
  dlib     = getShellEnvVar("FIX_DLIB")
  dry      = getShellEnvVar("DRY_RUN")
  mode2217 = getShellEnvVar("MODE")
  unless(dry dry = "1")
  unless(mode2217 mode2217 = "B1")

  if( not(lib) then
    printf("ERROR: set FIX_LIB\n")
  else
    progn(
      nL = 0
      nR = 0
      nWL = 0
      openMode = "a"
      when(equal(dry "1") openMode = "r")
      printf("\n=== tb_fix_s3(v2) lib=%s dlib=%s MODE=%s DRY_RUN=%s ===\n"
             lib dlib mode2217 dry)

      foreach(curLib list(lib dlib)
        when(curLib
          foreach(cn tbS3Cells(curLib)
            let(( cv inames i0 inm inst mn lv rv nloc )
              nloc = 0
              cv = dbOpenCellViewByType(curLib cn "schematic" "schematic" openMode)
              when(cv
                inames = nil
                foreach(i0 cv~>instances
                  inames = cons(i0~>name inames))
                foreach(inm inames
                  inst = dbGetInstByName(cv inm)
                  when(inst && inst~>master
                    mn = inst~>master~>cellName

                    ;; 1. Fix INPUT_SH/M119 swapped W/L (350n / 10.1u -> 10.1u / 500n)
                    when(equal(cn "INPUT_SH") && equal(inm "M119")
                      nloc = nloc + 1
                      nWL = nWL + 1
                      unless(equal(dry "1")
                        tbSet(inst "fw" "10.1u")
                        tbSet(inst "w"  "10.1u")
                        tbSet(inst "l"  "500n")
                        tbSet(inst "ad" 4.848e-12)
                        tbSet(inst "as" 4.848e-12)
                        tbSet(inst "pd" 2.116e-5)
                        tbSet(inst "ps" 2.116e-5)))

                    ;; 2. Clamp *_5p0v L < 0.50 um -> "500n"
                    when(rexMatchp("_5p0v$" mn)
                      lv = tbS3SI(inst~>l)
                      when(lv && lv < (0.50e-6 - 1e-12)
                        nloc = nloc + 1
                        nL = nL + 1
                        unless(equal(dry "1")
                          tbSet(inst "l" "500n"))))

                    ;; 3. Core degeneration / load resistors (D2)
                    when(equal(mn "res_pp1_hsr_1k")
                      rv = tbResTargetV2(cn inm mode2217)
                      when(rv
                        nloc = nloc + 1
                        nR = nR + 1
                        unless(equal(dry "1")
                          tbApplyResV2(inst rv))))))
                when(nloc > 0
                  printf("  S3 %-18s %-24s fixed=%L\n" curLib cn nloc))
                unless(equal(dry "1")
                  when(nloc > 0 dbSave(cv)))
                dbClose(cv))))))

      printf("S3 SUMMARY lmin_clamped=%L res_rescaled=%L wl_fixed=%L DRY_RUN=%s\n"
             nL nR nWL dry)))

  printf("FIX_S3_DONE\n"))
exit
