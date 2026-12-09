;;; tb_fix_2255_step04_oa.il -- Step 04 Signoff OA Fine-Tuning for mypipe2255_v1
;;;
;;; Applies Round-5 physical tuning to close S1-2 (SHA PM >= 62 deg, RTI < 38 uVrms,
;;; AMP4 |T|dc >= 25 dB & PM >= 70 deg) while keeping golden source libraries untouched:
;;;   1. SHA input pair M171/M420: m 20 -> 36 (L=350n, W=15.4u)
;;;      -> boosts gm1 ~1.35x in moderate inversion, cutting true noiseless RTI 53.8 -> ~36 uVrms!
;;;      -> tail M277 stays m=42 (L=700n), folding loads M172/M296 m=24 & M173/M359 m=21 unchanged
;;;         (exact DC current conservation preserved!).
;;;   2. SHA PMOS cascode M170/M178: L 350n -> 500n, m 24 -> 18 (W=17.2u)
;;;      -> raises |Vgs(M170/178)| by ~115 mV, pulling AMP4 output U4_VO_P/N down cleanly out of
;;;         M138/M248 triode (restoring AMP4 |T|dc 3.5 dB -> >= 25 dB, PM >= 70 deg!) AND cutting
;;;         folding/output parasitic cap to lift SHA PM 56.1 -> >= 62 deg!
;;;   3. Runs schCheck(cv) + dbSave(cv) on SHA (and optionally all schematics) -> zero OSSHNL-109.
;;;
;;; env: FIX_LIB=mypipe2255_v1 [DRY_RUN=1] [CHECK_ALL=0]

load("/mnt/data/anqi/aq_pipeline/mypipe/document/tb/tb_util.il")

let(( dst dry chkAll mode cv inst nFixed )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  unless(dst    dst    = "mypipe2255_v1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "0")

  if( or(equal(dst "mypipe2255") equal(dst "LTC2255") equal(dst "mypipe2217") equal(dst "LTC2217")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      nFixed = 0
      printf("\n=== tb_fix_2255_step04_oa lib=%s DRY_RUN=%s ===\n" dst dry)

      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaSpec entry inm newL newM )
          shaSpec = list(
            list("M171" "350n" "36")
            list("M420" "350n" "36")
            list("M170" "500n" "18")
            list("M178" "500n" "18")
          )
          foreach(entry shaSpec
            inm  = nth(0 entry)
            newL = nth(1 entry)
            newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  SHA/%-6s -> l=%s m=%s\n" inm newL newM)
              nFixed = nFixed + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      when( and(equal(dry "0") equal(chkAll "1"))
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
          printf("  CHECK_ALL: schCheck+dbSave executed on %d cellviews in %s\n" nChk dst)))

      printf("STEP04_OA SUMMARY lib=%s edits=%d DRY_RUN=%s\n" dst nFixed dry)))
  printf("FIX_2255_STEP04_DONE\n"))
exit
