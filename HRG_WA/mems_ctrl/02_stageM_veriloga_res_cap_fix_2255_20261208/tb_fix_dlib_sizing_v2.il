;;; tb_fix_dlib_sizing_v2.il -- Clean OA-side DLIB transistor sizer.
;;;
;;; Fixes two bugs in server tb_fix_dlib_sizing.il:
;;;   1. Balanced all 6 missing closing parens on tbSet(...) calls.
;;;   2. Fixed inverted isN logic: now nch W=2.0u, pch W=4.0u (Wp/Wn = 2:1), L=180n,
;;;      and updates ad/as/pd/ps from Wf (Ldiff=0.48u) so G6 stays 0.
;;;
;;; env: FIX_DLIB=mypipe2255_v1_DLIB [DRY_RUN=1]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

let((dlib dry ldiff names nm mode cv inames i0 inm inst mn isN wf ad pd nCell nMos n)
  dlib  = getShellEnvVar("FIX_DLIB")
  dry   = getShellEnvVar("DRY_RUN")
  ldiff = 0.48e-6
  unless(dry dry = "1")

  if( not(dlib) then
    printf("ERROR: set FIX_DLIB (e.g. mypipe2255_v1_DLIB)\n")
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      names = nil
      when(ddGetObj(dlib)
        foreach(c ddGetObj(dlib)~>cells
          names = cons(c~>name names)))
      names = reverse(names)
      nCell = 0
      nMos  = 0
      printf("\n=== tb_fix_dlib_sizing_v2 %s DRY_RUN=%s cells=%L ===\n"
             dlib dry length(names))

      foreach(nm names
        cv = dbOpenCellViewByType(dlib nm "schematic" "schematic" mode)
        when(cv
          inames = nil
          foreach(i0 cv~>instances
            inames = cons(i0~>name inames))
          n = 0
          foreach(inm inames
            inst = dbGetInstByName(cv inm)
            when(inst && inst~>master
              mn = inst~>master~>cellName
              when(rexMatchp("^[np]ch_" mn)
                isN = rexMatchp("^nch" mn)
                ;; FIXED: nch = 2.0u, pch = 4.0u (Wp/Wn = 2:1)
                wf = if(isN 2.0e-6 4.0e-6)
                ad = wf * ldiff
                pd = 2.0 * (wf + ldiff)
                unless(equal(dry "1")
                  tbSet(inst "fw" sprintf(nil "%.3fu" (wf * 1e6)))
                  tbSet(inst "w"  sprintf(nil "%.3fu" (wf * 1e6)))
                  tbSet(inst "l"  "180n")
                  tbSet(inst "ad" sprintf(nil "%.4gp" (ad * 1e12)))
                  tbSet(inst "as" sprintf(nil "%.4gp" (ad * 1e12)))
                  tbSet(inst "pd" sprintf(nil "%.4gu" (pd * 1e6)))
                  tbSet(inst "ps" sprintf(nil "%.4gu" (pd * 1e6))))
                n = n + 1)))
          when(n > 0
            printf("  DLIB %-22s sized=%L\n" nm n)
            nCell = nCell + 1
            nMos  = nMos + n)
          unless(equal(dry "1")
            when(n > 0 dbSave(cv)))
          dbClose(cv)))
      printf("DLIB_V2 SUMMARY lib=%s cells=%L mos_sized=%L DRY_RUN=%s\n"
             dlib nCell nMos dry)))
  printf("FIX_DLIB_V2_DONE\n"))
exit
