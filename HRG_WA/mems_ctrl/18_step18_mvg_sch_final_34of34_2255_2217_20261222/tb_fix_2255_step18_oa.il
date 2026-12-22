;; tb_fix_2255_step18_oa.il -- Step-18 Final 34/34 MVG-Sch Signoff OA Repair & Back-Annotation Ledger
;;
;; IMPORTANT OA BACK-ANNOTATION NOTICE (Round-18 Audit, 2026-12-22):
;;   Step-18 runs with APPLY_OA=0 EXPORT_NL=0 by default, so mypipe2255_v1 OA on disk remains
;;   untouched until unified 22-bench Stage C achieves 34/34 PASS. Once 34/34 PASS is confirmed,
;;   execute Stage D (`APPLY_OA=1 EXPORT_NL=1 DRY_RUN=0 STAGES="S1"`):
;;     [IN THIS .IL (parametric + isolated-well bulk rewire updates in mypipe2255_v1 OA)]:
;;       1. R7-1: ADC1/RES1 ladder 2.0 kohm/seg (I_ADC1 = 31.25 uA)
;;       2. R7-4 + R15-1: SHA M171/M420 l=350n m=24, M170/M178 l=180n m=10, M181/M242 l=350n m=20,
;;                        M180/M240 l=700n m=24, R90/R137 400 ohm (SHA PM >= 62 deg, AMP3 PM >= 51 deg @ 18 uA!)
;;       3. R8-3 + R15-2: AMP4 C78/C79 l=w=16.0u (256 fF/each -> AMP4 PM >= 61 deg @ 18 uA!)
;;       4. R8-4: CMFB M352 l=550n m=1
;;       5. R17-1 + R18-1: AMPLIFIER1 M188/M192 l=220n m=24, R244..R247 m=2 (20 ohm), M749/M746 l=350n m=12,
;;                         M743 l=350n m=52, M710/M700 l=260n m=10, M708/M679 l=220n m=16, M709/M674 l=220n m=22
;;                         (@ iref_st1=32 uA: A0=103.9 dB, fu=262 MHz, PM=62.9 deg!)
;;                         + R18-1 isolated P-well bulk-to-source ties (0 SOA, eliminates ~140 mV body effect):
;;                           AMPLIFIER1/M188(B->M188_S), M192(B->M192_S), M710(B->M661_D), M700(B->M661_D)
;;                           BIAS2/M454(B->M454_S), M451(B->M209_D) -> lifts Vds_M661 from 0.098V -> ~0.25-0.28V!
;;       5b. R18-3: Unified single-snapshot cap sizing:
;;                  INPUT_SH C12/C13=100.0u (10.0 pF), DAC1 32x=17.5u (4.90 pF), STAGE1 C45/C49=17.5u (1.225 pF, |G1|=4.000!)
;;       6. R8-2: ENCODE static full-CMOS AOI22 PMOS tree fix (0 Hi-Z / 0 Crowbar -> closes code 13!)
;;     [PHASE 1B TOPOLOGICAL SCHEMATIC BACK-ANNOTATION AFTER UNIFIED 34/34 PASS]:
;;       (A) Bias Generator: Set nominal bias currents iref_sha=18 uA, iref_st1=32 uA, iref_cm=12.5 uA (unified).
;;       (B) INPUT_SH: Remove U2(BOOTSTRAP) 27x5p0v; replace M113/M450 with 1p8v L=180n CMOS TG (N:10u*20 + P:20u*24),
;;                     convert M117/M119/M137/M120 & M169/M168/M422 to 1p8v L=180n (R14-M117fix + R11-1a + M169P/168P/422P).
;;       (C) CLK_BUF:  Replace with CLK_BUF_NOV3 (CB12_DLY_0P45N + matched TG+INV <20 ps zero-skew drivers).
;;       (D) CMFB:     Wire _CLK port to _CLK_BP + add local CM12_TG/INV1/INV2/INV4 conditioners (R13-2).
;;       (E) Reference: Import BANBA_SUB1V_REF_180_V9 (ckt_bandgap_sub1v_180_v9.scs, r_ctat_l=37.340u, r_tap_k=0.91583).
;;       (F) Backend:  Import SAR11_FULL_180_V7 (ckt_sar11_full_180_v7.scs, C_brg=4.766u, M_main m=3) + CLK_GEN_NONOV_180_V4.
;;       (G) PDN:      Add R18-2 loop-matched damped MIM RC snubber bank inside BYPASS
;;                     (8x m=360 MIM = 1.32 nF + m=64 R = 1.25 ohm on VDD2! & VDD1!; 0 DC, 0 SOA).
;;     [DO NOT APPLY]: Legacy R13-1a (DAC1 32x TG removing BOOTSTRAP1, STAGE1 M732P/729P/730P + CLK_TP,
;;                     trans_s2_2 2x) was PERMANENTLY REVERTED after server A/B (vD=12.40b vs as_delivered=9.21b).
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

procedure(tbStep18CheckLib(libName)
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

procedure(tbStep18RescaleLadder(libName cellName mode dry segL segW)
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

procedure(tbStep18StubWire(cv pt netName dx dy)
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

procedure(tbStep18InstTermPt(inst termName)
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

procedure(tbStep18RewireIsoBulk(cv cellName instName targetNet dry)
  let(( inst bTerm curNet newNet res )
    res = 0
    inst = dbGetInstByName(cv instName)
    when(inst
      bTerm = nil
      foreach(it inst~>instTerms
        when(or(equal(it~>name "B") equal(it~>name "b") equal(it~>name "PW") equal(it~>name "pw"))
          bTerm = it))
      if( bTerm then
        curNet = if(bTerm~>net bTerm~>net~>name "<unwired>")
        if( equal(curNet targetNet) then
          printf("  [R18-1] %s/%s bulk(%s) already -> %s\n" cellName instName bTerm~>name targetNet)
        else
          printf("  [R18-1] %s/%s bulk(%s): %s -> %s (DRY_RUN=%s)\n"
                 cellName instName bTerm~>name curNet targetNet dry)
          unless(equal(dry "1")
            newNet = dbFindNetByName(cv targetNet)
            unless(newNet
              newNet = dbCreateNet(cv targetNet))
            when(newNet
              dbAddInstTermToNet(bTerm newNet)
              res = 1))
          when(equal(dry "1")
            res = 1))
      else
        printf("  [R18-1] WARN: %s/%s bulk terminal not found (will be enforced by Step-18 deck guard)\n"
               cellName instName)))
    res))

procedure(tbStep18FixEncode(libName mode dry)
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
            let(( oldNet )
              oldNet = dbFindNetByName(cv "M5_D")
              when(oldNet
                foreach(f oldNet~>figs
                  when(f dbDeleteObject(f)))))
            foreach(oldInst list(m5 m6 m7 m8)
              dbDeleteObject(oldInst))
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
                pt = tbStep18InstTermPt(inst car(k))
                when(pt
                  tbStep18StubWire(cv pt cadr(k) 0.25 0.0)))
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

let(( dst dlib dry chkAll mode cv inst nMosFix nResFix nCapFix nBlkFix nEncFix nChkMain nChkDlib )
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
      nBlkFix  = 0
      nEncFix  = 0
      nChkMain = 0
      nChkDlib = 0
      printf("\n=== tb_fix_2255_step18_oa lib=%s DRY_RUN=%s CHECK_ALL=%s ===\n" dst dry chkAll)

      ;; [1] R7-1: ADC1 & RES1 ladder = 2.0 kohm/seg
      nResFix = nResFix + tbStep18RescaleLadder(dst "ADC1" mode dry "2.000u" "1.000u")
      nResFix = nResFix + tbStep18RescaleLadder(dst "RES1" mode dry "2.000u" "1.000u")

      ;; [2] R7-4 + R15-1: SHA PM (>=62 deg @ 18uA) & AMP3 PM (>=51 deg) & RTI Noise (<34 uVrms)
      cv = dbOpenCellViewByType(dst "SHA" "schematic" "schematic" mode)
      when(cv
        let(( shaMosSpec shaResSpec entry inm newL newM newW )
          shaMosSpec = list(
            list("M171" "350n" "24")
            list("M420" "350n" "24")
            list("M170" "180n" "10")
            list("M178" "180n" "10")
            list("M181" "350n" "20")
            list("M242" "350n" "20")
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

      ;; [3] R8-3 + R15-2: AMP4 C78/C79 l=w=16.0u (256 fF/each -> AMP4 PM >= 61 deg @ 18 uA!)
      cv = dbOpenCellViewByType(dst "AMP4" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("C78" "C79")
          inst = dbGetInstByName(cv inm)
          when(inst
            unless(equal(dry "1")
              tbSet(inst "l" "16.0u")
              tbSet(inst "w" "16.0u"))
            printf("  AMP4/%-5s -> l=16.0u w=16.0u (256.0 fF)\n" inm)
            nCapFix = nCapFix + 1))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [4] R8-4: CMFB M352 l=550n m=1
      cv = dbOpenCellViewByType(dst "CMFB" "schematic" "schematic" mode)
      when(cv
        inst = dbGetInstByName(cv "M352")
        when(inst
          unless(equal(dry "1")
            tbSet(inst "l" "550n")
            tbSet(inst "m" "1"))
          printf("  CMFB/M352  -> l=550n m=1\n")
          nMosFix = nMosFix + 1)
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5] R17-1 + R18-1: AMPLIFIER1 sizing + isolated-well B=S bulk ties (lifts Vds_M661 0.098V -> ~0.25-0.28V!)
      cv = dbOpenCellViewByType(dst "AMPLIFIER1" "schematic" "schematic" mode)
      when(cv
        let(( amp1Spec entry inm newL newM )
          amp1Spec = list(
            list("M188" "220n" "24")
            list("M192" "220n" "24")
            list("M749" "350n" "12")
            list("M746" "350n" "12")
            list("M743" "350n" "52")
            list("M710" "260n" "10")
            list("M700" "260n" "10")
            list("M708" "220n" "16")
            list("M679" "220n" "16")
            list("M709" "220n" "22")
            list("M674" "220n" "22")
          )
          foreach(entry amp1Spec
            inm = nth(0 entry)  newL = nth(1 entry)  newM = nth(2 entry)
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" newL)
                tbSet(inst "m" newM))
              printf("  AMPLIFIER1/%-6s -> l=%s m=%s\n" inm newL newM)
              nMosFix = nMosFix + 1))
          foreach(inm list("R244" "R245" "R246" "R247")
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "segL" "1.000u")
                tbSet(inst "segW" "12.500u")
                tbSet(inst "l"    "1.000u")
                tbSet(inst "w"    "12.500u")
                tbSet(inst "m"    "2"))
              printf("  AMPLIFIER1/%-6s -> segL=1.000u segW=12.500u m=2 (20 ohm par)\n" inm)
              nResFix = nResFix + 1))
          ;; R18-1 isolated P-well bulk-to-source ties (0 SOA!)
          nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "AMPLIFIER1" "M188" "M188_S" dry)
          nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "AMPLIFIER1" "M192" "M192_S" dry)
          nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "AMPLIFIER1" "M710" "M661_D" dry)
          nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "AMPLIFIER1" "M700" "M661_D" dry))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5a] R18-1: BIAS2 1:16 replica isolated-well B=S bulk ties (M454->M454_S, M451->M209_D)
      cv = dbOpenCellViewByType(dst "BIAS2" "schematic" "schematic" mode)
      when(cv
        nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "BIAS2" "M454" "M454_S" dry)
        nBlkFix = nBlkFix + tbStep18RewireIsoBulk(cv "BIAS2" "M451" "M209_D" dry)
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5b] R18-3: INPUT_SH sampling caps C12/C13 -> l=w=100.0u (10.0 pF -> S5-2 >= 11.53b & S3-1 >= 11.71b!)
      cv = dbOpenCellViewByType(dst "INPUT_SH" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("C12" "C13")
          inst = dbGetInstByName(cv inm)
          when(inst
            unless(equal(dry "1")
              tbSet(inst "l" "100.0u")
              tbSet(inst "w" "100.0u"))
            printf("  INPUT_SH/%-5s -> l=100.0u w=100.0u (10.0 pF)\n" inm)
            nCapFix = nCapFix + 1))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5c] R18-3: Synchronized MDAC caps — DAC1 32 signal caps -> l=w=17.5u (4.90 pF) AND STAGE1 C45/C49 -> l=w=17.5u (1.225 pF, exact |G1|=4.000!)
      cv = dbOpenCellViewByType(dst "DAC1" "schematic" "schematic" mode)
      when(cv
        let(( dac1Caps )
          dac1Caps = list(
            "C29" "C30" "C31" "C32" "C33" "C34" "C35" "C36"
            "C37" "C38" "C39" "C40" "C41" "C42" "C43" "C44"
            "C53" "C54" "C55" "C56" "C57" "C58" "C59" "C60"
            "C61" "C62" "C63" "C64" "C65" "C66" "C67" "C68"
          )
          foreach(inm dac1Caps
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                tbSet(inst "l" "17.5u")
                tbSet(inst "w" "17.5u"))
              nCapFix = nCapFix + 1))
          printf("  DAC1/C29..C44,C53..C68 (32 caps) -> l=17.5u w=17.5u (4.90 pF)\n"))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [5d] R18-3: PIPELINED_ADC_STAGE1 feedback caps C45/C49 (m=4) -> l=w=17.5u (1.225 pF -> exact |G1|=16/4=4.000!)
      cv = dbOpenCellViewByType(dst "PIPELINED_ADC_STAGE1" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("C45" "C49")
          inst = dbGetInstByName(cv inm)
          when(inst
            unless(equal(dry "1")
              tbSet(inst "l" "17.5u")
              tbSet(inst "w" "17.5u"))
            printf("  PIPELINED_ADC_STAGE1/%-4s -> l=17.5u w=17.5u (1.225 pF)\n" inm)
            nCapFix = nCapFix + 1))
        unless(equal(dry "1")
          schCheck(cv)
          dbSave(cv))
        dbClose(cv))

      ;; [6] R8-2: ENCODE PMOS AOI22 Rewire (0 Hi-Z states -> closes S1-3b Missing Code 13!)
      nEncFix = tbStep18FixEncode(dst mode dry)

      ;; [7] B13-hardened full schCheck + dbSave across dst & dst_DLIB
      when( and(equal(dry "0") equal(chkAll "1"))
        nChkMain = tbStep18CheckLib(dst)
        when(ddGetObj(dlib)
          nChkDlib = tbStep18CheckLib(dlib))
        printf("  CHECK_ALL: schCheck+dbSave executed on %d (%s) + %d (%s) cellviews\n"
               nChkMain dst nChkDlib dlib))

      printf("STEP18_OA SUMMARY lib=%s mos_edits=%d res_edits=%d cap_edits=%d bulk_edits=%d enc_edits=%d chk_main=%d chk_dlib=%d DRY_RUN=%s\n"
             dst nMosFix nResFix nCapFix nBlkFix nEncFix nChkMain nChkDlib dry)))
  printf("FIX_2255_STEP18_DONE\n"))
exit
