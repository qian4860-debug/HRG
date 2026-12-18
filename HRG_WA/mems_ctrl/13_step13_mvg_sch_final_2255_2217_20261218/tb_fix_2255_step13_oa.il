;; tb_fix_2255_step13_oa.il -- Step-13 MVG-Sch Signoff OA Repair (Base Step-07/R7-R8 + Back-Annotation Ledger)
;;
;; IMPORTANT OA BACK-ANNOTATION NOTICE (Round-14 Audit, 2026-12-18):
;;   Steps 08-13 run with APPLY_OA=0 EXPORT_NL=0 by default, so mypipe2255_v1 OA on disk remains
;;   frozen at Step-07 (with items 1-6 below already applied). Before final MVG-Sch / layout handoff,
;;   back-annotate the following validated in-memory/external fixes into mypipe2255_v1 OA:
;;     [IN THIS .IL] R7-1 ADC1/RES1 2.0 kohm/seg, R7-4 SHA sizing, R8-3 AMP4 C78/C79,
;;                   R8-4 CMFB M352 L=550n m=1, R8-5 AMPLIFIER1 sizing, R8-2 ENCODE code-13 fix.
;;     [SCHEMATIC BACK-ANNOTATION AFTER 34/34 PASS]:
;;       (A) INPUT_SH: M169/M168/M422 -> 1p8v L=180n on _CLK_BP + M169P/M168P/M422P on CLK_BP (R11-1a).
;;       (B) INPUT_SH: Winning R14 input switch (R13-1b 1p8v M113/M450 TG or Step-11 5p0v BOOTSTRAP
;;                     with M114/M472 isolated-well body tie C3_MINUS/C4_MINUS).
;;       (C) CLK_BUF:  Replace with CLK_BUF_NOV3 (CB12_DLY_0P45N + matched TG/INV, R13-1b/R14 winner).
;;       (D) CMFB:     Wire _CLK port to _CLK_BP + add local CM12_TG/INV1/INV2/INV4 conditioners (R13-2).
;;       (E) Reference: Import BANBA_SUB1V_REF_180_V8 (ckt_bandgap_sub1v_180_v8.scs, r_ctat_l=37.340u, r_tap_k=0.91583).
;;       (F) Backend:  Import SAR11_FULL_180_V6 (ckt_sar11_full_180_v6.scs, R13-3 FF+SS PASS) + CLK_GEN_NONOV_180_V3.
;;     [DO NOT APPLY]: Legacy R13-1a (DAC1 32x TG removing BOOTSTRAP1, STAGE1 M732P/729P/730P + CLK_TP,
;;                     trans_s2_2 2x) was REVERTED after server A/B (vD=12.40b vs as_delivered=9.21b).
;;
;;   1. R7-1 (Idempotent): Rescale ADC1 (32 res) & RES1 (16 res) ladder to 2.0 kohm/seg (I_ADC1 = 31.25 uA)
;;   2. R7-4 (Idempotent): SHA PM (~65 deg) & RTI Noise (~38.8 uVrms < 40 uVrms):
;;        M171/M420 l=350n m=24, M170/M178 l=220n m=8, M180/M240 l=700n m=24, R90/R137 400 ohm
;;   3. R8-3 (AMP4 PM: 57.91 -> ~66 deg, zero penalty on SHA PM!):
;;        AMP4/C78 & C79 (cap_mim_m3m4_1f): l=8.5u w=8.5u -> l=11.5u w=11.5u (+1.53x AMP4 C_dom)
;;   4. R8-4 (S1-2b SC CMFB VO_cm: 0.9369 -> ~0.898 V, zero penalty on SHA RTI!):
;;        CMFB/M352 (top diode on IREF, independent of M348 mirror): l=350n m=2 -> l=550n m=1
;;   5. R8-5 (S1-3a AMPLIFIER1 PM: 53.21 -> ~65 deg, fu ~ 128 MHz >= 100 MHz):
;;        AMPLIFIER1/M749 & M746 l=350n m=9, M743 l=350n m=52, M710 & M700 l=220n m=12, M708 & M679 l=240n m=18
;;   6. R8-2 (S1-3b Missing Code 13 — ENCODE Static Full-CMOS AOI22 PMOS Tree Fix!):
;;        Rewires ENCODE/M5,M6,M7,M8 from (!A1&!B2)|(!B1&!A2) (2 Hi-Z states!) to exact AOI22
;;        (!A1|!A2)&(!B1|!B2): Top M7(A1)||M5(A2) P!->M7_S, Bottom M6(B1)||M8(B2) M7_S->M12_D (0 Hi-Z!).
;;   7. B13 CHECK_ALL=1: schCheck + dbSave across BOTH mypipe2255_v1 & mypipe2255_v1_DLIB (0 OSSHNL-109!).
;;
;; SAFETY: Strictly refuses to touch golden mypipe2255 / LTC2255 / mypipe2217 / LTC2217!
;; Env: FIX_LIB=mypipe2255_v1 DRY_RUN=0|1 CHECK_ALL=1

procedure(tbSet(inst prop val)
  let(( cdf param )
    cdf = cdfGetInstCDF(inst)
    when(cdf
      param = cdfFindParamByName(cdf prop)
      when(param
        param~>value = val
        when(param~>callback
          errset(evalstring(param~>callback) nil))))
    dbReplaceProp(inst prop "string" val)
    t))

procedure(tbStep07CheckLib(libName)
  let(( libObj nChk cv )
    nChk = 0
    libObj = ddGetObj(libName)
    when(libObj
      foreach(cell libObj~>cells
        when(ddGetObj(libName cell~>name "schematic")
          cv = dbOpenCellViewByType(libName cell~>name "schematic" "schematic" "a")
          when(cv
            errset(schCheck(cv) nil)
            dbSave(cv)
            dbClose(cv)
            nChk = nChk + 1))))
    nChk))

procedure(tbStep07RescaleLadder(libName cellName mode dry segL segW)
  let(( cv nRes )
    nRes = 0
    cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" mode)
    when(cv
      foreach(inst cv~>instances
        let(( cn )
          cn = inst~>cellName
          when(and(cn rexMatchp("res_pp1_hsr_1k" cn))
            unless(equal(dry "1")
              tbSet(inst "segL" segL)
              tbSet(inst "segW" segW)
              tbSet(inst "l"    segL)
              tbSet(inst "w"    segW)
              tbSet(inst "m"    "1"))
            nRes = nRes + 1)))
      unless(equal(dry "1")
        schCheck(cv)
        dbSave(cv))
      dbClose(cv))
    printf("  %s/%s ladder resistors -> segL=%s segW=%s m=1 (count=%d)\n"
           libName cellName segL segW nRes)
    nRes))

procedure(tbStep07StubWire(cv pt netName dx dy)
  let(( x0 y0 x1 y1 wList wId )
    x0 = car(pt)
    y0 = cadr(pt)
    x1 = x0 + dx
    y1 = y0 + dy
    wList = schCreateWire(cv "draw" "full" list(list(x0 y0) list(x1 y1)) 0.0625 0.0625 0.0)
    when(wList
      wId = car(wList)
      schCreateWireLabel(cv wId list(0.5*(x0+x1) 0.5*(y0+y1)) netName "centerCenter" "R0" "stick" 0.0625 nil))
    t))

procedure(tbStep07InstTermPt(inst termName)
  let(( master term pin fig bb pt )
    pt = nil
    master = inst~>master
    when(master
      term = dbFindTermByName(master termName)
      when(and(term term~>pins)
        pin = car(term~>pins)
        fig = pin~>fig
        when(fig
          bb = dbTransformBBox(fig~>bBox inst~>transform)
          pt = list(0.5*(caar(bb)+caadr(bb)) 0.5*(cadar(bb)+cadadr(bb))))))
    pt))

procedure(tbStep07FixEncode(libName mode dry)
  let(( cv m3 m5 m6 m7 m8 pMaster dName gName sName bName subName bb maxX yBase
        specs entry nm xPos yPos inst netMap k pt resChk nFix )
    nFix = 0
    cv = dbOpenCellViewByType(libName "ENCODE" "schematic" "schematic" mode)
    when(cv
      m3 = dbGetInstByName(cv "M3")
      m5 = dbGetInstByName(cv "M5")
      m6 = dbGetInstByName(cv "M6")
      m7 = dbGetInstByName(cv "M7")
      m8 = dbGetInstByName(cv "M8")
      if( and(m3 m5 m6 m7 m8) then
        ;; Discover exact terminal names dynamically from M3 (D=M12_D, G=C, S=P!, B=P!, SUB=G!)
        dName = nil  gName = nil  sName = nil  bName = nil  subName = nil
        foreach(it m3~>instTerms
          let(( tn nn )
            tn = it~>name
            nn = if(it~>net it~>net~>name "")
            cond(
              (or(equal(tn "D") equal(tn "d") equal(nn "M12_D"))  dName = tn)
              (or(equal(tn "G") equal(tn "g") equal(nn "C"))      gName = tn)
              (or(equal(tn "S") equal(tn "s"))                    sName = tn)
              (or(equal(tn "B") equal(tn "b") equal(tn "NW") equal(tn "nw")) bName = tn)
              (t                                                  subName = tn))))
        printf("  ENCODE/M3 terminal discovery: D=%L G=%L S=%L B=%L SUB=%L\n" dName gName sName bName subName)
        if( and(dName gName sName) then
          unless(equal(dry "1")
            pMaster = m3~>master
            bb = cv~>bBox
            maxX = if(bb caadr(bb) 5.0)
            yBase = if(bb cadar(bb) 0.0)
            ;; Delete old M5..M8 and any local wire/label shapes on dangling net M5_D
            let(( oldNet )
              oldNet = dbFindNetByName(cv "M5_D")
              when(oldNet
                foreach(f oldNet~>figs
                  when(f dbDeleteObject(f)))))
            foreach(oldInst list(m5 m6 m7 m8)
              dbDeleteObject(oldInst))
            ;; Place clean AOI22 M5,M7 (top parallel: P! -> M7_S) & M6,M8 (bot parallel: M7_S -> M12_D)
            specs = list(
              list("M5" maxX+2.0 yBase+2.0 list(list(dName "M7_S")  list(gName "A2") list(sName "P!")))
              list("M7" maxX+4.0 yBase+2.0 list(list(dName "M7_S")  list(gName "A1") list(sName "P!")))
              list("M6" maxX+2.0 yBase+0.0 list(list(dName "M12_D") list(gName "B1") list(sName "M7_S")))
              list("M8" maxX+4.0 yBase+0.0 list(list(dName "M12_D") list(gName "B2") list(sName "M7_S")))
            )
            foreach(entry specs
              nm = nth(0 entry)
              xPos = nth(1 entry)
              yPos = nth(2 entry)
              netMap = nth(3 entry)
              when(bName   netMap = append(netMap list(list(bName "P!"))))
              when(subName netMap = append(netMap list(list(subName "G!"))))
              inst = dbCreateInst(cv pMaster nm list(xPos yPos) "R0")
              tbSet(inst "l" "350.00n")
              tbSet(inst "w" "800.0n")
              tbSet(inst "m" "1")
              foreach(k netMap
                pt = tbStep07InstTermPt(inst car(k))
                when(pt
                  tbStep07StubWire(cv pt cadr(k) 0.25 0.0)))
              nFix = nFix + 1)
            resChk = errset(schCheck(cv) nil)
            printf("  ENCODE AOI22 OA rewire complete (nFix=%d, schCheck=%L)\n" nFix resChk)
            dbSave(cv))
          when(equal(dry "1")
            nFix = 4
            printf("  ENCODE AOI22 DRY_RUN: would rewire M5,M6,M7,M8 -> 0 Hi-Z full-CMOS AOI22\n"))
        else
          printf("  WARN: ENCODE/M3 terminal discovery incomplete; deck guard will enforce AOI22!\n"))
      else
        printf("  WARN: ENCODE missing M3/M5..M8 in %s!\n" libName))
      dbClose(cv))
    nFix))

let(( dst dlib dry chkAll mode cv inst nMosFix nResFix nCapFix nEncFix nChkMain nChkDlib )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  unless(dst    dst    = "mypipe2255_v1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2255") equal(dst "LTC2255") equal(dst "mypipe2217") equal(dst "LTC2217")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = "a"
      when(equal(dry "1") mode = "r")
      nMosFix  = 0
      nResFix  = 0
      nCapFix  = 0
      nEncFix  = 0
      nChkMain = 0
      nChkDlib = 0
      printf("\n=== tb_fix_2255_step13_oa lib=%s DRY_RUN=%s CHECK_ALL=%s ===\n" dst dry chkAll)

      ;; [1] R7-1 (Idempotent): ADC1 & RES1 ladder = 2.0 kohm/seg
      nResFix = nResFix + tbStep07RescaleLadder(dst "ADC1" mode dry "2.000u" "1.000u")
      nResFix = nResFix + tbStep07RescaleLadder(dst "RES1" mode dry "2.000u" "1.000u")

      ;; [2] R7-4 (Idempotent): SHA PM (~65 deg) & RTI Noise (~38.8 uVrms < 40 uVrms)
      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaMosSpec shaResSpec entry inm newL newM newW )
          shaMosSpec = list(
            list("M171" "350n" "24")
            list("M420" "350n" "24")
            list("M170" "220n" "8")
            list("M178" "220n" "8")
            list("M180" "700n" "24")
            list("M240" "700n" "24")
          )
          foreach(entry shaMosSpec
            inm = nth(0 entry)  newL = nth(1 entry)  newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  SHA/%-6s -> l=%s m=%s\n" inm newL newM)
              nMosFix = nMosFix + 1))
          shaResSpec = list(
            list("R90"  "4.000u" "5.000u" "2")
            list("R137" "4.000u" "5.000u" "2")
          )
          foreach(entry shaResSpec
            inm = nth(0 entry)  newL = nth(1 entry)  newW = nth(2 entry)  newM = nth(3 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "segL" newL)
                tbSet(inst "segW" newW)
                tbSet(inst "l"    newL)
                tbSet(inst "w"    newW)
                tbSet(inst "m"    newM))
              printf("  SHA/%-6s -> segL=%s segW=%s m=%s (400 ohm)\n" inm newL newW newM)
              nResFix = nResFix + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [3] R8-3: AMP4 C78/C79 l=w=8.5u -> 11.5u (AMP4 PM: 57.91 -> ~66 deg, SHA PM untouched!)
      cv = dbOpenCellViewByType(dst "AMP4" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("C78" "C79")
          inst = dbGetInstByName(cv inm)
          when(inst
            unless(equal(dry "1")
              tbSet(inst "l" "11.5u")
              tbSet(inst "w" "11.5u"))
            printf("  AMP4/%-5s -> l=11.5u w=11.5u (132.25 fF)\n" inm)
            nCapFix = nCapFix + 1))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [4] R8-4: CMFB M352 l=350n m=2 -> l=550n m=1 (+41 mV on IREF -> S1-2b VO_cm: 0.9369 -> ~0.898 V!)
      cv = dbOpenCellViewByType(dst "CMFB" "schematic" "schematic" mode)
      when(cv
        inst = dbGetInstByName(cv "M352")
        when(inst
          unless(equal(dry "1")
            tbSet(inst "l" "550n")
            tbSet(inst "m" "1"))
          printf("  CMFB/M352  -> l=550n m=1 (+41 mV on V(IREF) -> VO_cm ~ 0.898 V)\n")
          nMosFix = nMosFix + 1)
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5] R8-5: AMPLIFIER1 PM (53.21 -> ~65 deg, fu ~ 128 MHz >= 100 MHz, A0 >= 105 dB)
      cv = dbOpenCellViewByType(dst "AMPLIFIER1" "schematic" "schematic" mode)
      when(cv
        let(( amp1Spec entry inm newL newM )
          amp1Spec = list(
            list("M749" "350n" "9")
            list("M746" "350n" "9")
            list("M743" "350n" "52")
            list("M710" "220n" "12")
            list("M700" "220n" "12")
            list("M708" "240n" "18")
            list("M679" "240n" "18")
          )
          foreach(entry amp1Spec
            inm = nth(0 entry)  newL = nth(1 entry)  newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  AMPLIFIER1/%-6s -> l=%s m=%s\n" inm newL newM)
              nMosFix = nMosFix + 1)))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [6] R8-2: ENCODE PMOS AOI22 Rewire (0 Hi-Z states -> closes S1-3b Missing Code 13!)
      nEncFix = tbStep07FixEncode(dst mode dry)

      ;; [7] B13-hardened full schCheck + dbSave across dst & dst_DLIB
      when( and(equal(dry "0") equal(chkAll "1"))
        nChkMain = tbStep07CheckLib(dst)
        when(ddGetObj(dlib)
          nChkDlib = tbStep07CheckLib(dlib))
        printf("  CHECK_ALL: schCheck+dbSave executed on %d (%s) + %d (%s) cellviews\n"
               nChkMain dst nChkDlib dlib))

      printf("STEP13_OA SUMMARY lib=%s mos_edits=%d res_edits=%d cap_edits=%d enc_edits=%d chk_main=%d chk_dlib=%d DRY_RUN=%s\n"
             dst nMosFix nResFix nCapFix nEncFix nChkMain nChkDlib dry)))
  printf("FIX_2255_STEP13_DONE\n"))
exit
