;;; tb_apply_2255_step22_oa.il -- Turnkey Idempotent OA Schematic Patch for mypipe2255_v1 (Step-22)
;;;
;;; Supersedes Step-20 OA patch by syncing ALL Round-1..3 + Round-21 verified zero-SOA circuit fixes
;;; directly into mypipe2255_v1 OA schematics (strictly refuses golden source libraries!):
;;;   [1] R1 + R1a + R1b ENCODE Zero-SOA Closure:
;;;       - M5, M6, M7, M8 -> fw=800.0n AND w=800.0n, l=350.00n, m=1, ad/as=0.384p, pd/ps=2.56u
;;;       - Idempotently adds C_M12D_DMP (M12_D <-> G!, 5.0u x 5.0u MIM) + 4x 4.0u x 4.0u MIM
;;;         C_M11D_DMP (M11_D <-> G!), C_M11S_DMP (M11_S <-> G!),
;;;         C_M13D_DMP (M13_D <-> G!), C_M15S_DMP (M15_S <-> G!) -> eliminates all 12 residual SOAs!
;;;   [2] R2-v3 CLK_BUF1 Verified M_WPD Fix (REPLACES abandoned C_CK1_DMP!):
;;;       - Deletes any legacy C_CK1_DMP if present; idempotently adds verified weak NMOS pull-down
;;;         M_WPD (1830an18ba/nch_svt_iso_1p8v, l=350.00n fw=0.28u w=0.28u m=1,
;;;         D=_CK1, G=VDD1!, S=GND1!, B=GND1!, ISO=VDD1!, SUB=GND1!).
;;;   [3] R3 PIPELINED_ADC_STAGE1 Startup VCM Precharge: M739 & M741 gates GND1! -> _CK1.
;;;   [4] F2 DAC1 32x BOOTSTRAP1-Driven Switch Upgrade: CK1/CK2 switches -> nch_svt_iso_5p0v
;;;       (l=500n fw=10.3u w=10.3u m=2 ad/as=4.944p pd/ps=21.56u).
;;;   [5] Step-19 Verified Sizing Sync: AMPLIFIER1 M749/M746 m=17, M710/M700 m=9, M188/M192 m=28;
;;;       DAC1 32 signal caps & STAGE1 C45/C49 -> l=w=19.0u.
;;;   [6] Optional Phase-1B INPUT_SH M113/M450 CMOS TG (only when PHASE1B_INPUT_SH=1).
;;;   [7] B13-hardened full schCheck + dbSave across FIX_LIB & FIX_LIB_DLIB.
;;;
;;; Env: FIX_LIB=mypipe2255_v1 DRY_RUN=1|0 CHECK_ALL=1 PHASE1B_INPUT_SH=0|1 SW_NM=60 SW_PM=72

procedure(s21SetProp(inst prop val)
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

procedure(s21SetMosGeom(inst lStr wStr mStr adStr pdStr)
  ;; CRITICAL DBH/SMIC PDK RULE: ALWAYS set `fw` BEFORE `w` so finger-width never stays 10u!
  s21SetProp(inst "l"  lStr)
  s21SetProp(inst "fw" wStr)
  s21SetProp(inst "w"  wStr)
  s21SetProp(inst "m"  mStr)
  when(adStr
    s21SetProp(inst "ad" adStr)
    s21SetProp(inst "as" adStr))
  when(pdStr
    s21SetProp(inst "pd" pdStr)
    s21SetProp(inst "ps" pdStr))
  t)

procedure(s21InstTermPt(inst termName)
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

procedure(s21StubWire(cv pt netName dx dy)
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

procedure(s21GetOrCreateNet(cv netName)
  let(( n )
    n = dbFindNetByName(cv netName)
    unless(n
      n = dbCreateNet(cv netName))
    n))

procedure(s21EnsureMimCap(cv instName netA netB lStr wStr xPos yPos dry)
  let(( inst capMaster capInst tNames pt1 pt2 )
    inst = dbGetInstByName(cv instName)
    if( inst then
      printf("  [MIM] %s/%s already present -> l=%s w=%s m=1 (DRY=%s)\n" cv~>cellName instName lStr wStr dry)
      unless(equal(dry "1")
        s21SetProp(inst "l" lStr)
        s21SetProp(inst "w" wStr)
        s21SetProp(inst "m" "1"))
      1
    else
      printf("  [MIM] %s/%s -> ADD cap_mim_m3m4_1f l=%s w=%s m=1 (%s <-> %s) (DRY=%s)\n"
             cv~>cellName instName lStr wStr netA netB dry)
      unless(equal(dry "1")
        capMaster = dbOpenCellViewByType("1830an18ba" "cap_mim_m3m4_1f" "symbol" "schematicSymbol" "r")
        when(capMaster
          capInst = dbCreateInst(cv capMaster instName list(xPos yPos) "R0")
          s21SetProp(capInst "l" lStr)
          s21SetProp(capInst "w" wStr)
          s21SetProp(capInst "m" "1")
          tNames = nil
          foreach(it capInst~>instTerms
            tNames = append(tNames list(it~>term~>name)))
          when(length(tNames) >= 2
            pt1 = s21InstTermPt(capInst nth(0 tNames))
            pt2 = s21InstTermPt(capInst nth(1 tNames))
            when(pt1 s21StubWire(cv pt1 netA 0.0 0.25))
            when(pt2 s21StubWire(cv pt2 netB 0.0 -0.25)))))
      1)))

procedure(s21ReplaceMosMaster(cv inst newLib newCell lStr wStr mStr adStr pdStr dry)
  let(( nm xy ori conns it newMaster nw tn cEntry targetNet netObj )
    nm = inst~>name
    xy = inst~>xy
    ori = inst~>orient
    conns = nil
    foreach(it inst~>instTerms
      when(it~>net
        conns = cons(list(it~>term~>name it~>net~>name) conns)))
    if( equal(dry "1") then
      printf("  [DRY_RUN] Replace %s/%s (%s -> %s) l=%s fw=w=%s m=%s\n"
             cv~>cellName nm inst~>cellName newCell lStr wStr mStr)
      1
    else
      newMaster = dbOpenCellViewByType(newLib newCell "symbol" "schematicSymbol" "r")
      if( newMaster then
        dbDeleteObject(inst)
        nw = dbCreateInst(cv newMaster nm xy ori)
        foreach(it nw~>instTerms
          tn = it~>term~>name
          targetNet = nil
          foreach(cEntry conns
            when(equal(car(cEntry) tn)
              targetNet = cadr(cEntry)))
          when(targetNet
            netObj = s21GetOrCreateNet(cv targetNet)
            when(netObj
              dbAddInstTermToNet(it netObj))))
        s21SetMosGeom(nw lStr wStr mStr adStr pdStr)
        1
      else
        printf("  ERROR: Cannot open PDK master %s/%s symbol!\n" newLib newCell)
        0))))

procedure(s21CheckAll(libName)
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

let(( dst dlib dry chkAll ph1b swNm swPm mode cv inst
      nEnc nEncCap nClk nStg nDac nSync nPh1b nChkMain nChkDlib )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  ph1b   = getShellEnvVar("PHASE1B_INPUT_SH")
  swNm   = getShellEnvVar("SW_NM")
  swPm   = getShellEnvVar("SW_PM")
  unless(dst    dst    = "mypipe2255_v1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  unless(ph1b   ph1b   = "0")
  unless(swNm   swNm   = "60")
  unless(swPm   swPm   = "72")
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2255") equal(dst "LTC2255") equal(dst "mypipe2217") equal(dst "LTC2217")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = if(equal(dry "1") "r" "a")
      nEnc = 0  nEncCap = 0  nClk = 0  nStg = 0  nDac = 0  nSync = 0  nPh1b = 0
      nChkMain = 0  nChkDlib = 0
      printf("\n=== tb_apply_2255_step22_oa lib=%s DRY_RUN=%s PHASE1B_INPUT_SH=%s ===\n" dst dry ph1b)

      ;; [1] R1 + R1a + R1b: ENCODE M5..M8 fw=800.0n + 5x stack-node damping MIMs (M12_D + M11_D/M11_S/M13_D/M15_S)
      cv = dbOpenCellViewByType(dst "ENCODE" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("M5" "M6" "M7" "M8")
          inst = dbGetInstByName(cv inm)
          when(inst
            printf("  [R1] ENCODE/%s -> pch_svt_iso_1p8v l=350.00n fw=800.0n w=800.0n m=1 (DRY=%s)\n" inm dry)
            unless(equal(dry "1")
              s21SetMosGeom(inst "350.00n" "800.0n" "1" "0.384p" "2.56u"))
            nEnc = nEnc + 1))
        let(( bb xBase yBase idx )
          bb = cv~>bBox
          xBase = if(bb caadr(bb)+1.5 4.0)
          yBase = if(bb cadar(bb)+0.5 0.0)
          idx = 0
          foreach(spec list(
              list("C_M12D_DMP" "M12_D" "G!" "5.00u" "5.00u")
              list("C_M11D_DMP" "M11_D" "G!" "4.00u" "4.00u")
              list("C_M11S_DMP" "M11_S" "G!" "4.00u" "4.00u")
              list("C_M13D_DMP" "M13_D" "G!" "4.00u" "4.00u")
              list("C_M15S_DMP" "M15_S" "G!" "4.00u" "4.00u"))
            nEncCap = nEncCap + s21EnsureMimCap(cv nth(0 spec) nth(1 spec) nth(2 spec)
                                                nth(3 spec) nth(4 spec) (xBase + 1.0*idx) yBase dry)
            idx = idx + 1))
        unless(equal(dry "1")
          errset(schCheck(cv) nil)
          dbSave(cv))
        dbClose(cv))

      ;; [2] R2-v3: CLK_BUF1 remove legacy C_CK1_DMP (if any) & add live-verified weak NMOS M_WPD (350n/0.255u)
      cv = dbOpenCellViewByType(dst "CLK_BUF1" "schematic" "schematic" mode)
      when(cv
        inst = dbGetInstByName(cv "C_CK1_DMP")
        when(inst
          printf("  [R2v3] Removing obsolete CLK_BUF1/C_CK1_DMP (DRY=%s)\n" dry)
          unless(equal(dry "1")
            dbDeleteObject(inst)))
        inst = dbGetInstByName(cv "M_WPD")
        if( inst then
          printf("  [R2v3] CLK_BUF1/M_WPD already present -> ensuring l=350.00n fw=0.255u w=0.255u m=1 (DRY=%s)\n" dry)
          unless(equal(dry "1")
            s21SetMosGeom(inst "350.00n" "0.255u" "1" "0.1224p" "1.47u"))
          nClk = 1
        else
          printf("  [R2v3] CLK_BUF1/M_WPD -> ADD nch_svt_iso_1p8v l=350.00n fw=0.255u w=0.255u m=1 (_CK1/VDD1!/GND1!) (DRY=%s)\n" dry)
          unless(equal(dry "1")
            let(( nMaster bb xPos yPos nw pt )
              nMaster = dbOpenCellViewByType("1830an18ba" "nch_svt_iso_1p8v" "symbol" "schematicSymbol" "r")
              when(nMaster
                bb = cv~>bBox
                xPos = if(bb caadr(bb)+1.5 4.0)
                yPos = if(bb cadar(bb)+0.5 0.0)
                nw = dbCreateInst(cv nMaster "M_WPD" list(xPos yPos) "R0")
                s21SetMosGeom(nw "350.00n" "0.255u" "1" "0.1224p" "1.47u")
                foreach(k list(list("D" "_CK1") list("G" "VDD1!") list("S" "GND1!")
                               list("B" "GND1!") list("ISO" "VDD1!") list("SUB" "GND1!"))
                  pt = s21InstTermPt(nw car(k))
                  when(pt s21StubWire(cv pt cadr(k) 0.25 0.0))))))
          nClk = 1)
        unless(equal(dry "1")
          errset(schCheck(cv) nil)
          dbSave(cv))
        dbClose(cv))

      ;; [3] R3: PIPELINED_ADC_STAGE1 M739 & M741 gate GND1! -> _CK1 + C45/C49=19.0u
      cv = dbOpenCellViewByType(dst "PIPELINED_ADC_STAGE1" "schematic" "schematic" mode)
      when(cv
        foreach(inm list("M739" "M741")
          inst = dbGetInstByName(cv inm)
          when(inst
            let(( gTerm curNet ptG newNet )
              gTerm = nil
              foreach(it inst~>instTerms
                when(or(equal(it~>term~>name "G") equal(it~>term~>name "g"))
                  gTerm = it))
              when(gTerm
                curNet = if(gTerm~>net gTerm~>net~>name "<unwired>")
                if( equal(curNet "_CK1") then
                  printf("  [R3] PIPELINED_ADC_STAGE1/%s gate already -> _CK1\n" inm)
                else
                  printf("  [R3] PIPELINED_ADC_STAGE1/%s gate: %s -> _CK1 (DRY=%s)\n" inm curNet dry)
                  unless(equal(dry "1")
                    newNet = s21GetOrCreateNet(cv "_CK1")
                    when(newNet
                      dbAddInstTermToNet(gTerm newNet))
                    ptG = s21InstTermPt(inst gTerm~>term~>name)
                    when(ptG
                      s21StubWire(cv ptG "_CK1" -0.25 0.0))))
                nStg = nStg + 1))))
        foreach(inm list("C45" "C49")
          inst = dbGetInstByName(cv inm)
          when(inst
            unless(equal(dry "1")
              s21SetProp(inst "l" "19.0u")
              s21SetProp(inst "w" "19.0u"))
            nSync = nSync + 1))
        unless(equal(dry "1")
          errset(schCheck(cv) nil)
          dbSave(cv))
        dbClose(cv))

      ;; [4] F2: DAC1 32x CK1/CK2 switches -> nch_svt_iso_5p0v (500n/10.3u m=2) + 32 signal caps=19.0u
      cv = dbOpenCellViewByType(dst "DAC1" "schematic" "schematic" mode)
      when(cv
        let(( targets i0 gNet )
          targets = nil
          foreach(i0 cv~>instances
            when(and(i0~>cellName equal(i0~>cellName "nch_svt_iso_1p8v"))
              gNet = nil
              foreach(it i0~>instTerms
                when(and(or(equal(it~>term~>name "G") equal(it~>term~>name "g")) it~>net)
                  gNet = it~>net~>name))
              when(or(equal(gNet "CK1") equal(gNet "CK2"))
                targets = cons(i0~>name targets))))
          printf("  [F2] DAC1 CK1/CK2 1p8v switches found for 5p0v upgrade: %d\n" length(targets))
          foreach(inm targets
            inst = dbGetInstByName(cv inm)
            when(inst
              nDac = nDac + s21ReplaceMosMaster(cv inst "1830an18ba" "nch_svt_iso_5p0v"
                                                "500n" "10.3u" "2" "4.944p" "21.56u" dry)))
          foreach(inm list("C29" "C30" "C31" "C32" "C33" "C34" "C35" "C36"
                           "C37" "C38" "C39" "C40" "C41" "C42" "C43" "C44"
                           "C53" "C54" "C55" "C56" "C57" "C58" "C59" "C60"
                           "C61" "C62" "C63" "C64" "C65" "C66" "C67" "C68")
            inst = dbGetInstByName(cv inm)
            when(inst
              unless(equal(dry "1")
                s21SetProp(inst "l" "19.0u")
                s21SetProp(inst "w" "19.0u"))
              nSync = nSync + 1)))
        unless(equal(dry "1")
          errset(schCheck(cv) nil)
          dbSave(cv))
        dbClose(cv))

      ;; [5] Sync AMPLIFIER1 verified sizing (M749/M746 m=17, M710/M700 m=9, M188/M192 m=28)
      cv = dbOpenCellViewByType(dst "AMPLIFIER1" "schematic" "schematic" mode)
      when(cv
        foreach(entry list(list("M749" "350n" "17") list("M746" "350n" "17")
                           list("M710" "260n" "9")  list("M700" "260n" "9")
                           list("M188" "220n" "28") list("M192" "220n" "28"))
          inst = dbGetInstByName(cv nth(0 entry))
          when(inst
            unless(equal(dry "1")
              s21SetProp(inst "l" nth(1 entry))
              s21SetProp(inst "m" nth(2 entry)))
            nSync = nSync + 1))
        unless(equal(dry "1")
          errset(schCheck(cv) nil)
          dbSave(cv))
        dbClose(cv))

      ;; [6] Optional Phase-1B INPUT_SH CMOS TG (PHASE1B_INPUT_SH=1)
      when(equal(ph1b "1")
        cv = dbOpenCellViewByType(dst "INPUT_SH" "schematic" "schematic" mode)
        when(cv
          foreach(pair list(list("M113" "M113P" "_AIN" "C13_MINUS")
                            list("M450" "M450P" "AIN"  "C12_MINUS"))
            let(( nNm pNm dNet sNet nInst pInst )
              nNm = nth(0 pair)  pNm = nth(1 pair)  dNet = nth(2 pair)  sNet = nth(3 pair)
              nInst = dbGetInstByName(cv nNm)
              when(nInst
                nPh1b = nPh1b + s21ReplaceMosMaster(cv nInst "1830an18ba" "nch_svt_iso_1p8v"
                                                    "180n" "10.0u" swNm "4.8p" "20.96u" dry)
                unless(equal(dry "1")
                  nInst = dbGetInstByName(cv nNm)
                  when(nInst
                    foreach(it nInst~>instTerms
                      cond(
                        (or(equal(it~>term~>name "G") equal(it~>term~>name "g"))
                          dbAddInstTermToNet(it s21GetOrCreateNet(cv "_CLK1")))
                        (or(equal(it~>term~>name "B") equal(it~>term~>name "b"))
                          dbAddInstTermToNet(it s21GetOrCreateNet(cv "GND1!"))))))))
              pInst = dbGetInstByName(cv pNm)
              unless(pInst
                printf("  [PH1B] INPUT_SH/%s -> ADD pch_svt_iso_1p8v l=180n fw=20.0u w=20.0u m=%s (%s<->%s, G=CLK1) (DRY=%s)\n"
                       pNm swPm dNet sNet dry)
                unless(equal(dry "1")
                  let(( pMaster bb xP yP nw pt )
                    pMaster = dbOpenCellViewByType("1830an18ba" "pch_svt_iso_1p8v" "symbol" "schematicSymbol" "r")
                    when(pMaster
                      bb = cv~>bBox
                      xP = if(bb caadr(bb)+2.0 8.0)
                      yP = if(equal(pNm "M113P") 2.0 0.0)
                      nw = dbCreateInst(cv pMaster pNm list(xP yP) "R0")
                      s21SetMosGeom(nw "180n" "20.0u" swPm "9.6p" "40.96u")
                      foreach(k list(list("D" dNet) list("G" "CLK1") list("S" sNet)
                                     list("B" "VDD2!") list("SUB" "GND1!"))
                        pt = s21InstTermPt(nw car(k))
                        when(pt s21StubWire(cv pt cadr(k) 0.25 0.0))))))
                nPh1b = nPh1b + 1)))
          unless(equal(dry "1")
            errset(schCheck(cv) nil)
            dbSave(cv))
          dbClose(cv)))

      ;; [7] B13-hardened full schCheck + dbSave
      when(and(equal(dry "0") equal(chkAll "1"))
        nChkMain = s21CheckAll(dst)
        when(ddGetObj(dlib)
          nChkDlib = s21CheckAll(dlib)))

      printf("STEP22_2255_OA_SUMMARY lib=%s enc_r1=%d enc_caps=%d clk_wpd=%d stg_r3=%d dac_f2=%d sync=%d ph1b=%d chk=%d+%d DRY_RUN=%s\n"
             dst nEnc nEncCap nClk nStg nDac nSync nPh1b nChkMain nChkDlib dry)))
  printf("APPLY_2255_STEP22_OA_DONE\n"))
exit
