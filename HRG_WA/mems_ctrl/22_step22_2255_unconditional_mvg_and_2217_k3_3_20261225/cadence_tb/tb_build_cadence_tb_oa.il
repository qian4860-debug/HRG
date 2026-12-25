;;; tb_build_cadence_tb_oa.il -- Visual Cadence Virtuoso OA Testbench & Verilog-A Library Builder (Step-22)
;;;
;;; Modeled after techrevzwb/pipeline/Pipelined_ADC/Testbench_* and max640/MAX640_hhnec_tb:
;;; Builds a complete, visually readable, wire-routed Cadence OA testbench library (`mypipe_tb_sch`)
;;; so engineers can open EVERY Step-22 testbench directly in Virtuoso Schematic Editor and inspect
;;; all DUT connections, stimuli, reference bypass networks, QFN-32 PDN, loads, probes, and Verilog-A
;;; models with ZERO ambiguity!
;;;
;;; Strictly READ-ONLY on golden/DUT libraries (`mypipe2255_v1`, `mypipe2217_b1`, `LTC2255`, `LTC2217`).
;;; Writes ONLY to CADENCE_TB_LIB (default: `mypipe_tb_sch`).
;;;
;;; Creates inside CADENCE_TB_LIB:
;;;   [A] 6 Compiled Verilog-A OA Cells (veriloga + grid-snapped symbol + Spectre CDF):
;;;       va_clk_stim_v4, va_sar11_backend_v3, va_xtor_bus_capture_v2,
;;;       va_adc_capture_v3, va_cmfb_ideal_v4, va_hrg_piezo_afe_src_v3
;;;   [B] 5 Spectre Stop-View Symbols + CDF (for transistor subcircuits, Pelgrom unit & visual taps):
;;;       SAR11_FULL_180_V9, BANBA_SUB1V_REF_180_V9, CLK_GEN_NONOV_180_V4, PELGROM_VOS_UNIT, ctb_node_tap
;;;   [C] 3 Real Descendable Hierarchical Schematic + Symbol Blocks (Shift+E inspectable!):
;;;       PKG_RAIL_180, LTC2255_FIG9_REF_BYP, BYPASS_R18_2_180
;;;   [D] 11 Complete Visually-Wired Virtuoso OA Schematic Testbenches (schCheck + dbSave):
;;;       Track 1 (mypipe2255_v1, 7 TBs):
;;;         1. tb_2255_t22_1d_s3_1_ideal_top   (Full-Xtor Ideal-Rail Top FFT + SAR11_V9 + M_WPD=0.28u)
;;;         2. tb_2255_t22_1b_s3_2_qfn32_top   (Full-Xtor QFN-32 PDN + BYPASS + SAR11_V9)
;;;         3. tb_2255_t22_1c_s2_1b_nyq_top    (Near-Nyquist 4.8025MHz Hybrid-14b, va_clk_stim_v4 tr=80p!)
;;;         4. tb_2255_t22_4_pelgrom_mc200     (F7 Subckt PELGROM_VOS_UNIT Local-Mismatch + Process MC200)
;;;         5. tb_2255_s1_3a_amp1_ol_ac        (AMPLIFIER1 Open-Loop AC/STB Verification)
;;;         6. tb_2255_s1_1_banba_v9           (BANBA_V9 + Fig.9 Bypass + S22-1 Sleep-Gated Load Replica)
;;;         7. tb_2255_s1_4_sar11_v9           (Standalone SAR11_FULL_180_V9 33-Step Ramp, S22-3 C_done_dmp)
;;;       Track 2 (mypipe2217_b1, 4 TBs):
;;;         8. tb_2217_k22_1a_bg_reg_3p3v      (BANDGAP 4-code Trim + High-Z REGULATOR 100M)
;;;         9. tb_2217_k22_1b_sh_bias_3p3v     (SH_BIAS + SH_CMFB 3.3V Bias Verification)
;;;        10. tb_2217_k22_1d_core_opamps_mirror (AMP18/13/12/16 Mirror-Matched IBNI1:IBNI2 + 100M High-Z AC)
;;;        11. tb_2217_k22_2b_amp4_amp5_hiz    (AMP4 1.5m/0.95/1.65 + AMP5 0.80/0.55/1.10/1.00 100M High-Z AC)
;;;
;;; Env vars:
;;;   CADENCE_TB_LIB   (default: "mypipe_tb_sch")
;;;   CADENCE_TB_PATH  (default: "/mnt/data/anqi/aq_pipeline/mypipe/mypipe_tb_sch")
;;;   CADENCE_VA_DIR   (default: "./cadence_tb/veriloga")
;;;   DUT_2255_LIB     (default: "mypipe2255_v1")
;;;   DUT_2217_LIB     (default: "mypipe2217_b1")
;;;   DRY_RUN          ("1" = dry check only; "0" = build all OA views)
;;;
;;; Run via: bash document/tb/tb_run.sh cadence_tb/tb_build_cadence_tb_oa.il BUILD_CADENCE_TB_DONE 1200 log.txt

;; ============================================================================
;; 1. Low-Level Pure-Database Utilities (Zero GUI dependency, IC618 hardened)
;; ============================================================================

procedure(ctbSnap(val)
  0.0625 * round(val / 0.0625))

procedure(ctbSetCdfAlias(inst aliasList valStr)
  let(( cdf found p nm )
    found = nil
    cdf = errset(cdfGetInstCDF(inst) nil)
    when(and(cdf car(cdf))
      foreach(nm aliasList
        unless(found
          p = cdfFindParamByName(car(cdf) nm)
          when(p
            found = nm
            errset(p~>value = valStr nil)
            when(p~>callback
              errset(evalstring(p~>callback) nil))
            errset(dbReplaceProp(inst nm "string" valStr) nil)))))
    unless(found
      when(aliasList
        errset(dbReplaceProp(inst car(aliasList) "string" valStr) nil)))
    found))

procedure(ctbMaster(lib cell)
  let(( mas )
    mas = dbOpenCellViewByType(lib cell "symbol" "schematicSymbol" "r")
    unless(mas
      mas = dbOpenCellViewByType(lib cell "symbol" "" "r"))
    unless(mas
      printf("  [CTB-WARN] Master symbol not found: %s/%s\n" lib cell))
    mas))

procedure(ctbOpenSchWipe(lib cell)
  let(( cv )
    cv = dbOpenCellViewByType(lib cell "schematic" "schematic" "w")
    unless(cv
      cv = dbOpenCellViewByType(lib cell "schematic" "schematic" "a")
      when(cv
        foreach(sh cv~>shapes     errset(dbDeleteObject(sh) nil))
        foreach(in cv~>instances  errset(dbDeleteObject(in) nil))
        foreach(tm cv~>terminals  errset(dbDeleteObject(tm) nil))
        foreach(nt cv~>nets       errset(dbDeleteObject(nt) nil))))
    cv))

procedure(ctbNote(cv x y textStr @optional (height 0.09375))
  errset(
    schCreateNoteLabel(cv list(ctbSnap(x) ctbSnap(y)) textStr "lowerLeft" "R0" "stick" height "normalLabel")
    nil)
  t)

procedure(ctbInstTermPt(inst termName)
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
          pt = list(ctbSnap(0.5*(caar(bb)+caadr(bb)))
                    ctbSnap(0.5*(cadar(bb)+cadadr(bb)))))))
    pt))

procedure(ctbOutwardDelta(inst pt stubLen)
  let(( bb x0 y0 x1 y1 px py dx dy just )
    bb = dbTransformBBox(inst~>master~>bBox inst~>transform)
    x0 = caar(bb)  y0 = cadar(bb)
    x1 = caadr(bb) y1 = cadadr(bb)
    px = car(pt)   py = cadr(pt)
    cond(
      (px <= x0 + 0.125  dx = -stubLen  dy = 0.0       just = "lowerRight")
      (px >= x1 - 0.125  dx =  stubLen  dy = 0.0       just = "lowerLeft")
      (py >= y1 - 0.125  dx = 0.0       dy =  stubLen  just = "lowerCenter")
      (py <= y0 + 0.125  dx = 0.0       dy = -stubLen  just = "upperCenter")
      (t                 dx =  stubLen  dy = 0.0       just = "lowerLeft"))
    list(dx dy just)))

procedure(ctbWireStub(cv inst termName netName @optional (stubLen 0.375))
  let(( pt info dx dy just x0 y0 x1 y1 wList wId lx ly )
    pt = ctbInstTermPt(inst termName)
    if( pt then
      progn(
        info = ctbOutwardDelta(inst pt stubLen)
        dx   = nth(0 info)
        dy   = nth(1 info)
        just = nth(2 info)
        x0   = car(pt)
        y0   = cadr(pt)
        x1   = ctbSnap(x0 + dx)
        y1   = ctbSnap(y0 + dy)
        wList = schCreateWire(cv "draw" "full" list(list(x0 y0) list(x1 y1)) 0.0625 0.0625 0.0)
        when(wList
          wId = car(wList)
          lx  = ctbSnap(0.5*(x0 + x1))
          ly  = ctbSnap(0.5*(y0 + y1))
          schCreateWireLabel(cv wId list(lx ly) netName just "R0" "stick" 0.0625 nil))
        t)
    else
      progn(
        printf("  [CTB-WARN] Terminal %s not found on %s (%s/%s)\n"
               termName inst~>name inst~>master~>libName inst~>master~>cellName)
        nil))))

procedure(ctbWirePairs(cv inst pairs @optional (stubLen 0.375))
  let(( nOk pr )
    nOk = 0
    foreach(pr pairs
      when(ctbWireStub(cv inst car(pr) cadr(pr) stubLen)
        nOk = nOk + 1))
    nOk))

procedure(ctbPlace(cv lib cell name x y @optional (orient "R0"))
  let(( mas inst )
    inst = nil
    mas = ctbMaster(lib cell)
    when(mas
      inst = dbCreateInst(cv mas name list(ctbSnap(x) ctbSnap(y)) orient))
    inst))

procedure(ctbPlaceGndAt(cv name pt)
  let(( gx gy gInst gPt )
    gx = car(pt)
    gy = ctbSnap(cadr(pt) - 0.375)
    gInst = ctbPlace(cv "analogLib" "gnd" name gx gy "R0")
    when(gInst
      gPt = ctbInstTermPt(gInst "gnd!")
      unless(gPt gPt = ctbInstTermPt(gInst "gnd"))
      when(gPt
        schCreateWire(cv "draw" "full" list(pt gPt) 0.0625 0.0625 0.0)))
    gInst))

procedure(ctbWire2Pin(cv inst netP netM @optional (stubLen 0.3125))
  let(( mas tP tM ptM )
    mas = inst~>master
    tP = if(dbFindTermByName(mas "PLUS") "PLUS"
            if(dbFindTermByName(mas "plus") "plus"
               car(mas~>terminals)~>name))
    tM = if(dbFindTermByName(mas "MINUS") "MINUS"
            if(dbFindTermByName(mas "minus") "minus"
               cadr(mas~>terminals)~>name))
    when(tP
      ctbWireStub(cv inst tP netP stubLen))
    when(tM
      if( equal(netM "gnd!") then
        progn(
          ptM = ctbInstTermPt(inst tM)
          when(ptM
            ctbPlaceGndAt(cv strcat("G_" inst~>name) ptM)))
      else
        ctbWireStub(cv inst tM netM stubLen)))
    t))

procedure(ctbVdc(cv name x y netP netM dcVal @optional (acMag nil))
  let(( inst )
    inst = ctbPlace(cv "analogLib" "vdc" name x y "R0")
    when(inst
      ctbSetCdfAlias(inst list("vdc") dcVal)
      when(acMag
        ctbSetCdfAlias(inst list("acm" "mag") acMag))
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbVsin(cv name x y netP netM dcVal vaVal freqVal)
  let(( inst )
    inst = ctbPlace(cv "analogLib" "vsin" name x y "R0")
    when(inst
      ctbSetCdfAlias(inst list("vdc") dcVal)
      ctbSetCdfAlias(inst list("vo" "sinedc") dcVal)
      ctbSetCdfAlias(inst list("va" "ampl") vaVal)
      ctbSetCdfAlias(inst list("freq") freqVal)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbVpulse(cv name x y netP netM v1 v2 td tr tf pw per)
  let(( inst )
    inst = ctbPlace(cv "analogLib" "vpulse" name x y "R0")
    when(inst
      ctbSetCdfAlias(inst list("v1" "val0") v1)
      ctbSetCdfAlias(inst list("v2" "val1") v2)
      ctbSetCdfAlias(inst list("td" "delay") td)
      ctbSetCdfAlias(inst list("tr" "rise") tr)
      ctbSetCdfAlias(inst list("tf" "fall") tf)
      ctbSetCdfAlias(inst list("pw" "width") pw)
      ctbSetCdfAlias(inst list("per" "period") per)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbIdc(cv name x y netP netM dcVal)
  let(( inst )
    inst = ctbPlace(cv "analogLib" "idc" name x y "R0")
    unless(inst
      inst = ctbPlace(cv "analogLib" "isource" name x y "R0"))
    when(inst
      ctbSetCdfAlias(inst list("idc" "dc") dcVal)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbRes(cv name x y netP netM rVal @optional (orient "R0"))
  let(( inst )
    inst = ctbPlace(cv "analogLib" "res" name x y orient)
    when(inst
      ctbSetCdfAlias(inst list("r") rVal)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbCap(cv name x y netP netM cVal @optional (orient "R0"))
  let(( inst )
    inst = ctbPlace(cv "analogLib" "cap" name x y orient)
    when(inst
      ctbSetCdfAlias(inst list("c") cVal)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbInd(cv name x y netP netM lVal @optional (orient "R0"))
  let(( inst )
    inst = ctbPlace(cv "analogLib" "ind" name x y orient)
    when(inst
      ctbSetCdfAlias(inst list("l") lVal)
      ctbWire2Pin(cv inst netP netM))
    inst))

procedure(ctbVcvs(cv name x y outP outM inP inM gainVal)
  let(( inst )
    inst = ctbPlace(cv "analogLib" "vcvs" name x y "R0")
    when(inst
      ctbSetCdfAlias(inst list("egain" "gain") gainVal)
      ctbWirePairs(cv inst list(
        list("PLUS" outP) list("MINUS" outM)
        list("NC+"  inP)  list("NC-"   inM))))
    inst))

procedure(ctbTap(cv tbLib name x y netName targetDesc)
  let(( inst )
    inst = ctbPlace(cv tbLib "ctb_node_tap" name x y "R0")
    when(inst
      ctbSetCdfAlias(inst list("tapTarget") targetDesc)
      ctbWireStub(cv inst "TAP" netName 0.3125))
    inst))

procedure(ctbSchPin(cv x y pinName dir)
  let(( pCell pMas net pInst pt )
    pCell = cond(
      (equal(dir "input")  "ipin")
      (equal(dir "output") "opin")
      (t                   "iopin"))
    pMas = ctbMaster("basic" pCell)
    if( pMas then
      progn(
        pInst = schCreatePin(cv pMas pinName dir nil list(ctbSnap(x) ctbSnap(y)) "R0")
        when(pInst
          pt = list(ctbSnap(x) ctbSnap(y))
          schCreateWire(cv "draw" "full" list(pt list(ctbSnap(x + 0.25) ctbSnap(y))) 0.0625 0.0625 0.0))
        pInst)
    else
      progn(
        net = dbFindNetByName(cv pinName)
        unless(net net = dbCreateNet(cv pinName))
        errset(dbCreateTerm(net pinName dir) nil)
        errset(dbCreatePin(net nil) nil)
        net))))

procedure(ctbFinishSch(cv lib cell)
  let(( res nErr nWarn )
    res = errset(schCheck(cv) nil)
    nErr = 0  nWarn = 0
    when(and(res listp(car(res)) length(car(res)) >= 2)
      nErr  = nth(0 car(res))
      nWarn = nth(1 car(res)))
    dbSave(cv)
    dbClose(cv)
    printf("  [CTB-SCH] Saved %s/%s/schematic (schCheck err=%L warn=%L)\n" lib cell nErr nWarn)
    list(nErr nWarn)))

;; ============================================================================
;; 2. Grid-Snapped Symbol + Spectre Stop-View + CDF Builder (Zero GUI!)
;; ============================================================================

procedure(ctbBuildSymbolAndCdf(lib cell leftPins rightPins botPins titleTag paramDefs termOrder makeSpectreView)
  let(( cv nL nR nB h w y i pr pName pDir bx pinBox net term pinObj
        scv cellId cdf pDef pNames simInfo )
    nL = length(leftPins)
    nR = length(rightPins)
    nB = length(botPins)
    h  = ctbSnap(max(1.0 (max(nL nR) * 0.25 + 0.50)))
    w  = ctbSnap(max(2.50 (nB * 0.625 + 1.00)))

    cv = dbOpenCellViewByType(lib cell "symbol" "schematicSymbol" "w")
    when(cv
      dbCreateRect(cv list("device" "drawing") list(list(0.25 0.0) list(w - 0.25 h)))
      dbCreateRect(cv list("instance" "drawing") list(list(0.0 -0.25) list(w h + 0.25)))
      dbCreateLabel(cv list("device" "label") list(ctbSnap(0.5*w) ctbSnap(h + 0.125))
                    titleTag "lowerCenter" "R0" "stick" 0.09375)
      dbCreateLabel(cv list("annotate" "drawing7") list(ctbSnap(0.5*w) ctbSnap(h - 0.1875))
                    "[@instanceName]" "upperCenter" "R0" "stick" 0.0625)

      i = 0
      foreach(pr leftPins
        pName = car(pr)  pDir = cadr(pr)
        y = ctbSnap(h - 0.375 - i * 0.25)
        dbCreateLine(cv list("device" "drawing") list(list(0.0 y) list(0.25 y)))
        pinBox = dbCreateRect(cv list("pin" "drawing") list(list(-0.025 y - 0.025) list(0.025 y + 0.025)))
        net  = dbCreateNet(cv pName)
        term = dbCreateTerm(net pName pDir)
        pinObj = dbCreatePin(net pinBox)
        dbCreateLabel(cv list("pin" "label") list(0.3125 y) pName "centerLeft" "R0" "stick" 0.0625)
        i = i + 1)

      i = 0
      foreach(pr rightPins
        pName = car(pr)  pDir = cadr(pr)
        y = ctbSnap(h - 0.375 - i * 0.25)
        dbCreateLine(cv list("device" "drawing") list(list(w - 0.25 y) list(w y)))
        pinBox = dbCreateRect(cv list("pin" "drawing") list(list(w - 0.025 y - 0.025) list(w + 0.025 y + 0.025)))
        net  = dbCreateNet(cv pName)
        term = dbCreateTerm(net pName pDir)
        pinObj = dbCreatePin(net pinBox)
        dbCreateLabel(cv list("pin" "label") list(w - 0.3125 y) pName "centerRight" "R0" "stick" 0.0625)
        i = i + 1)

      i = 0
      foreach(pr botPins
        pName = car(pr)  pDir = cadr(pr)
        bx = ctbSnap(0.625 + i * 0.625)
        dbCreateLine(cv list("device" "drawing") list(list(bx 0.0) list(bx -0.25)))
        pinBox = dbCreateRect(cv list("pin" "drawing") list(list(bx - 0.025 -0.275) list(bx + 0.025 -0.225)))
        net  = dbCreateNet(cv pName)
        term = dbCreateTerm(net pName pDir)
        pinObj = dbCreatePin(net pinBox)
        dbCreateLabel(cv list("pin" "label") list(bx 0.0625) pName "lowerCenter" "R0" "stick" 0.05)
        i = i + 1)

      dbSave(cv)
      dbClose(cv))

    when(makeSpectreView
      scv = dbOpenCellViewByType(lib cell "spectre" "schematicSymbol" "w")
      when(scv
        foreach(pr append(append(leftPins rightPins) botPins)
          pName = car(pr)  pDir = cadr(pr)
          net = dbCreateNet(scv pName)
          dbCreateTerm(net pName pDir))
        dbSave(scv)
        dbClose(scv)))

    cellId = ddGetObj(lib cell)
    when(cellId
      cdf = cdfGetBaseCellCDF(cellId)
      unless(cdf
        cdf = cdfCreateBaseCellCDF(cellId))
      when(cdf
        pNames = nil
        foreach(pDef paramDefs
          let(( pn pt pd pp existing )
            pn = nth(0 pDef)  pt = nth(1 pDef)  pd = nth(2 pDef)  pp = nth(3 pDef)
            pNames = append(pNames list(pn))
            existing = cdfFindParamByName(cdf pn)
            unless(existing
              errset(
                cdfCreateParam(cdf
                  ?name pn ?type pt ?defValue pd ?prompt pp ?parseAsCEL "yes")
                nil))))
        when(termOrder
          unless(cdf~>simInfo
            cdf~>simInfo = list(nil))
          simInfo = list(nil
            'modelName ""
            'netlistProcedure nil
            'instParameters pNames
            'termOrder termOrder
            'componentName cell)
          errset(cdf~>simInfo->spectre = simInfo nil))
        errset(cdfSaveCDF(cdf) nil)))

    printf("  [CTB-SYM] Built %s/%s (symbol%s + CDF params=%d pins=%d)\n"
           lib cell (if makeSpectreView "+spectre" "") length(paramDefs) length(termOrder))
    t))

procedure(ctbImportVerilogACell(tbLib tbPath vaDir cellName leftPins rightPins botPins paramDefs termOrder)
  let(( srcVa dstDir dstVa tagFile fp )
    srcVa   = strcat(vaDir "/" cellName ".va")
    dstDir  = strcat(tbPath "/" cellName "/veriloga")
    dstVa   = strcat(dstDir "/veriloga.va")
    tagFile = strcat(dstDir "/master.tag")
    system(sprintf(nil "mkdir -p '%s' && cp -f '%s' '%s'" dstDir srcVa dstVa))
    fp = outfile(tagFile "w")
    when(fp
      fprintf(fp "-- Master.tag File, Rev:1.0\nveriloga.va\n")
      close(fp))
    ;; Pure-headless IC618 registration: skip vmsUpdateCellViews (triggers blocking schHDL GUI dialog in -nograph!)
    ;; Also create a clean `spectre` stop-view (makeSpectreView=t) so OSS netlister emits exact subckt/VA instance
    ;; lines seamlessly with `ctb_va_includes.scs` in BOTH ADE L GUI and headless `ocean -nograph`!
    errset(ahdlUpdateViewInfo(tbLib cellName "veriloga") nil)
    ctbBuildSymbolAndCdf(tbLib cellName leftPins rightPins botPins
                         strcat(cellName " (VA)") paramDefs termOrder t)
    t))

;; ============================================================================
;; 3. Build Reusable Hierarchical Schematics (PKG_RAIL_180, FIG9_BYP, BYPASS)
;; ============================================================================

procedure(ctbBuildHierarchicalBlocks(tbLib)
  ;; 3.1 PKG_RAIL_180
  ctbBuildSymbolAndCdf(
    tbLib "PKG_RAIL_180"
    list(list("EXT" "inputOutput"))
    list(list("INT" "inputOutput"))
    list(list("VSS" "inputOutput"))
    "PKG_RAIL_180"
    list(
      list("l_bond" "string" "1.0n" "Bondwire L (H)")
      list("r_bond" "string" "0.10" "Bondwire R (Ohm)")
      list("c_pad"  "string" "2.0p" "Pad C (F)"))
    list("EXT" "INT" "VSS")
    nil)
  let(( cv )
    cv = ctbOpenSchWipe(tbLib "PKG_RAIL_180")
    when(cv
      ctbNote(cv 0.0 3.0 "PKG_RAIL_180: QFN-32 Pin Bondwire RLC Model (pPar: l_bond, r_bond, c_pad)")
      ctbSchPin(cv 0.0 1.5 "EXT" "inputOutput")
      ctbInd(cv "L_BOND" 1.5 1.5 "EXT" "N_MID" "pPar(\"l_bond\")" "R90")
      ctbRes(cv "R_BOND" 3.25 1.5 "N_MID" "INT" "pPar(\"r_bond\")" "R90")
      ctbCap(cv "C_PAD"  5.0 1.0 "INT" "VSS" "pPar(\"c_pad\")" "R0")
      ctbSchPin(cv 6.25 1.5 "INT" "inputOutput")
      ctbSchPin(cv 5.0 -0.5 "VSS" "inputOutput")
      ctbFinishSch(cv tbLib "PKG_RAIL_180")))

  ;; 3.2 LTC2255_FIG9_REF_BYP
  ctbBuildSymbolAndCdf(
    tbLib "LTC2255_FIG9_REF_BYP"
    list(list("REFH" "inputOutput") list("REFL" "inputOutput") list("VCM" "inputOutput"))
    nil
    list(list("VSS" "inputOutput"))
    "LTC2255_FIG9_BYP"
    nil
    list("REFH" "REFL" "VCM" "VSS")
    nil)
  let(( cv )
    cv = ctbOpenSchWipe(tbLib "LTC2255_FIG9_REF_BYP")
    when(cv
      ctbNote(cv 0.0 9.5 "LTC2255.pdf Figure 9 (p.10/15/18) Reference Bypass Network (0402 MLCC ESR + ESL + 50 Ohm Damping)")
      ctbSchPin(cv -1.0 8.0 "REFH" "inputOutput")
      ctbSchPin(cv -1.0 6.0 "REFL" "inputOutput")
      ctbSchPin(cv -1.0 4.0 "VCM"  "inputOutput")
      ctbSchPin(cv -1.0 2.0 "VSS"  "inputOutput")
      ctbNote(cv 0.5 8.6 "Branch 1: REFH-REFL 0.1uF (ESL=0.5nH//50R, ESR=30mR)")
      ctbInd(cv "L_F9_RD1"  1.0 8.0 "REFH"    "F9_RD1_A" "0.5n"  "R90")
      ctbRes(cv "R_DMP_RD1" 1.0 7.25 "REFH"   "F9_RD1_A" "50"    "R90")
      ctbRes(cv "R_F9_RD1"  3.0 8.0 "F9_RD1_A" "F9_RD1_B" "0.030" "R90")
      ctbCap(cv "C_F9_RD1"  5.0 8.0 "F9_RD1_B" "REFL"     "0.1u"  "R90")
      ctbNote(cv 0.5 6.4 "Branch 2: REFH-REFL 2.2uF (ESL=0.8nH//50R, ESR=50mR)")
      ctbInd(cv "L_F9_RD2"  1.0 5.8 "REFH"    "F9_RD2_A" "0.8n"  "R90")
      ctbRes(cv "R_DMP_RD2" 1.0 5.05 "REFH"   "F9_RD2_A" "50"    "R90")
      ctbRes(cv "R_F9_RD2"  3.0 5.8 "F9_RD2_A" "F9_RD2_B" "0.050" "R90")
      ctbCap(cv "C_F9_RD2"  5.0 5.8 "F9_RD2_B" "REFL"     "2.2u"  "R90")
      ctbNote(cv 0.5 4.2 "Branch 3: REFH-VSS 1.0uF (ESL=0.5nH//50R, ESR=30mR)")
      ctbInd(cv "L_F9_RH"   1.0 3.6 "REFH"    "F9_RH_A"  "0.5n"  "R90")
      ctbRes(cv "R_DMP_RH"  1.0 2.85 "REFH"   "F9_RH_A"  "50"    "R90")
      ctbRes(cv "R_F9_RH"   3.0 3.6 "F9_RH_A" "F9_RH_B"  "0.030" "R90")
      ctbCap(cv "C_F9_RH"   5.0 3.6 "F9_RH_B" "VSS"      "1.0u"  "R90")
      ctbNote(cv 0.5 2.0 "Branch 4: REFL-VSS 1.0uF (ESL=0.5nH//50R, ESR=30mR)")
      ctbInd(cv "L_F9_RL"   1.0 1.4 "REFL"    "F9_RL_A"  "0.5n"  "R90")
      ctbRes(cv "R_DMP_RL"  1.0 0.65 "REFL"   "F9_RL_A"  "50"    "R90")
      ctbRes(cv "R_F9_RL"   3.0 1.4 "F9_RL_A" "F9_RL_B"  "0.030" "R90")
      ctbCap(cv "C_F9_RL"   5.0 1.4 "F9_RL_B" "VSS"      "1.0u"  "R90")
      ctbNote(cv 0.5 -0.2 "Branch 5: VCM-VSS 2.2uF (ESL=0.5nH//50R, ESR=30mR)")
      ctbInd(cv "L_F9_CM"   1.0 -0.8 "VCM"    "F9_CM_A"  "0.5n"  "R90")
      ctbRes(cv "R_DMP_CM"  1.0 -1.55 "VCM"   "F9_CM_A"  "50"    "R90")
      ctbRes(cv "R_F9_CM"   3.0 -0.8 "F9_CM_A" "F9_CM_B" "0.030" "R90")
      ctbCap(cv "C_F9_CM"   5.0 -0.8 "F9_CM_B" "VSS"     "2.2u"  "R90")
      ctbFinishSch(cv tbLib "LTC2255_FIG9_REF_BYP")))

  ;; 3.3 BYPASS_R18_2_180
  ctbBuildSymbolAndCdf(
    tbLib "BYPASS_R18_2_180"
    list(list("VDD2" "inputOutput") list("VDD1" "inputOutput"))
    nil
    list(list("GND1" "inputOutput"))
    "BYPASS_R18_2"
    nil
    list("VDD2" "VDD1" "GND1")
    nil)
  let(( cv )
    cv = ctbOpenSchWipe(tbLib "BYPASS_R18_2_180")
    when(cv
      ctbNote(cv 0.0 4.5 "BYPASS_R18_2_180: QFN-32 On-Die Damped Decoupling (1.32 nF @ 1.25 Ohm -> Zaa/Zad/Zgnd -7..-9 dB)")
      ctbSchPin(cv -1.0 3.0 "VDD2" "inputOutput")
      ctbSchPin(cv -1.0 1.5 "VDD1" "inputOutput")
      ctbSchPin(cv -1.0 0.0 "GND1" "inputOutput")
      ctbRes(cv "R_BYP_A" 1.5 3.0 "VDD2" "N_BYP_A" "1.25" "R90")
      ctbCap(cv "C_BYP_A" 3.5 3.0 "N_BYP_A" "GND1" "1.32n" "R90")
      ctbRes(cv "R_BYP_D" 1.5 1.5 "VDD1" "N_BYP_D" "1.25" "R90")
      ctbCap(cv "C_BYP_D" 3.5 1.5 "N_BYP_D" "GND1" "1.32n" "R90")
      ctbRes(cv "R_BYP_X" 1.5 0.0 "VDD2" "N_BYP_X" "2.50" "R90")
      ctbCap(cv "C_BYP_X" 3.5 0.0 "N_BYP_X" "VDD1" "330p" "R90")
      ctbFinishSch(cv tbLib "BYPASS_R18_2_180")))
  t)

;; ============================================================================
;; 4. Shared 2255 Bias / ADJ / Stage-1 Wiring Helper
;; ============================================================================

procedure(ctbWire2255CommonBiases(cv)
  ctbNote(cv -9.5 12.0 "=== SUPPLIES, ENABLES & BIAS CURRENTS ===")
  ctbVdc(cv "V_EN"    -9.0 8.5 "EN"     "gnd!" "1.800")
  ctbVdc(cv "V_EN1"   -7.5 8.5 "EN1"    "gnd!" "1.800")
  ctbVdc(cv "V_REFEN" -6.0 8.5 "REF_EN" "gnd!" "1.800")
  ctbVdc(cv "V_ADJEN" -4.5 8.5 "ADJ_EN" "gnd!" "0")
  ctbVdc(cv "V_VH5"   -3.0 8.5 "VH5"    "GND1!" "0.900")
  ctbIdc(cv "I_IREF"  -9.0 6.5 "VDD2!" "IREF"  "12.500u")
  ctbIdc(cv "I_IREF1" -7.5 6.5 "VDD2!" "IREF1" "18.000u")
  ctbIdc(cv "I_IREF2" -6.0 6.5 "VDD2!" "IREF2" "32.000u")
  ctbIdc(cv "I_IREF3" -4.5 6.5 "VDD2!" "IREF3" "10.000u")
  ctbIdc(cv "I_IB1"   -9.0 4.5 "VDD2!" "IB1"   "15.0u")
  ctbIdc(cv "I_IB2"   -7.5 4.5 "VDD2!" "IB2"   "15.0u")
  ctbIdc(cv "I_IB3"   -6.0 4.5 "VDD2!" "IB3"   "15.0u")
  ctbIdc(cv "I_IB4"   -4.5 4.5 "VDD2!" "IB4"   "15.0u")
  ctbIdc(cv "I_IB5"   -3.0 4.5 "VDD2!" "IB5"   "15.0u")
  ctbVdc(cv "V_ADJ_LO" -9.0 2.5 "ADJ_LO" "gnd!" "0")
  t)

procedure(ctbWire2255IshAndStage1(cv dut2255 xIsh yIsh xS1 yS1)
  let(( xish xs1 )
    xish = ctbPlace(cv dut2255 "INPUT_SH" "X_ISH" xIsh yIsh "R0")
    when(xish
      ctbWirePairs(cv xish list(
        list("ADJ5" "ADJ_LO") list("ADJ6" "ADJ_LO") list("ADJ7" "ADJ_LO")
        list("ADJ8" "ADJ_LO") list("ADJ9" "ADJ_LO") list("ADJ10" "ADJ_LO")
        list("ADJ11" "ADJ_LO") list("ADJ567_EN" "ADJ_EN")
        list("AIN" "AIN") list("_AIN" "_AIN")
        list("CLK" "CLK") list("_CLK" "_CLK")
        list("EN" "EN") list("IREF" "IREF") list("IREF1" "IREF1")
        list("VCM" "VCM") list("VIN" "VCM")
        list("VO_N" "SH_VON") list("VO_P" "SH_VOP"))))

    xs1 = ctbPlace(cv dut2255 "PIPELINED_ADC_STAGE1" "X_S1" xS1 yS1 "R0")
    when(xs1
      ctbWirePairs(cv xs1 list(
        list("ADJ10" "ADJ_LO") list("ADJ11" "ADJ_LO") list("ADJ12" "ADJ_LO")
        list("ADJ13" "ADJ_LO") list("ADJ14" "ADJ_LO") list("ADJ15" "ADJ_LO")
        list("ADJ16" "ADJ_LO") list("ADJ17" "ADJ_LO")
        list("CLK" "CLK") list("CLK1" "CLK1") list("CLK2" "CLK2")
        list("_CLK1" "_CLK1") list("_CLK2" "_CLK2")
        list("EN" "EN") list("EN1" "EN1")
        list("IB1" "IB1") list("IB2" "IB2") list("IB3" "IB3")
        list("IB4" "IB4") list("IB5" "IB5")
        list("INN" "SH_VON") list("INP" "SH_VOP")
        list("IREF1" "IREF3") list("IREF2" "IREF2")
        list("Q1" "Q1") list("Q2" "Q2") list("Q3" "Q3") list("Q4" "Q4") list("Q5" "Q5")
        list("Q6" "Q6") list("Q7" "Q7") list("Q8" "Q8") list("Q9" "Q9") list("Q10" "Q10")
        list("Q11" "Q11") list("Q12" "Q12") list("Q13" "Q13") list("Q14" "Q14") list("Q15" "Q15")
        list("REFH" "REFH") list("REFL" "REFL") list("RZ" "RZ")
        list("VCM" "VCM") list("VH7" "VH7_FLOAT") list("VIN" "VH5")
        list("VO_N" "S1_VON") list("VO_P" "S1_VOP")
        list("_Y1" "D10_A") list("_Y2" "D11_A") list("_Y3" "D12") list("_Y4" "D13"))))
    t))

;; ============================================================================
;; 5. Build Track-1 (mypipe2255_v1) 7 Visual OA Schematic Testbenches
;; ============================================================================

procedure(ctbBuild2255Testbenches(tbLib dut2255)
  ;; --- TB 1: tb_2255_t22_1d_s3_1_ideal_top ---
  let(( cv xcg xref xfig xsar xobs )
    cv = ctbOpenSchWipe(tbLib "tb_2255_t22_1d_s3_1_ideal_top")
    when(cv
      ctbNote(cv -9.5 13.5 "STEP-22 TRACK-1 TB1: tb_2255_t22_1d_s3_1_ideal_top (Core Full-Xtor Top FFT, Ideal 1.8V Rails)")
      ctbNote(cv -9.5 13.0 "Fixes Active: SAR11_FULL_180_V9 (SL7_DFF_OUT 25fF + SL7_DFF_S 9fF + 3xSL7_DLY + 7.2pF), ENCODE 5xMIM, CLK_BUF1 M_WPD=0.255u, DAC1 32x5p0v")
      ctbNote(cv -9.5 12.5 "Step-21 Baseline: 11.71b / 80.64dB / 9.561mW / 0 SOA | Launch: ocean/ocn_run_2255_t22_1d.ocn")
      ctbVdc(cv "V_VDD2" -9.0 10.5 "VDD2!" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1" -7.5 10.5 "VDD1!" "gnd!" "1.800")
      ctbVdc(cv "V_P"    -6.0 10.5 "P!"    "gnd!" "1.800")
      ctbVdc(cv "V_GND1" -4.5 10.5 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_G"    -3.0 10.5 "G!"    "gnd!" "0")
      ctbWire2255CommonBiases(cv)
      ctbNote(cv -9.5 1.0 "=== CLOCK, RESET & DIFFERENTIAL SINE INPUT (fin=1.19 MHz, fs=10.88 MSPS) ===")
      ctbVpulse(cv "V_CLKIN" -9.0 -0.5 "CLK_IN" "gnd!" "0" "1.800" "0" "200p" "200p" "45.95588235n" "91.91176471n")
      ctbVpulse(cv "V_RSTN"  -7.0 -0.5 "RST_N"  "gnd!" "0" "1.800" "183.8235294n" "1n" "1n" "1" "2")
      ctbVsin(cv   "V_AINP"  -5.0 -0.5 "AIN"    "gnd!" "0.900" "0.220" "1.19e6")
      ctbVsin(cv   "V_AINN"  -3.0 -0.5 "_AIN"   "gnd!" "0.900" "-0.220" "1.19e6")

      ctbNote(cv 0.0 12.0 "=== CLOCK GEN + BANBA_V9 + LTC2255 FIG.9 REF BYPASS ===")
      xcg = ctbPlace(cv tbLib "CLK_GEN_NONOV_180_V4" "X_CG" 0.5 8.5 "R0")
      when(xcg
        ctbWirePairs(cv xcg list(
          list("CLK_IN" "CLK_IN") list("RST_N" "RST_N")
          list("CLK" "CLK") list("_CLK" "_CLK") list("CLK1" "CLK1") list("_CLK1" "_CLK1")
          list("CLK2" "CLK2") list("_CLK2" "_CLK2") list("RZ" "RZ")
          list("VDD1!" "VDD1!") list("GND1!" "GND1!"))))

      xref = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF" 5.5 9.0 "R0")
      when(xref
        ctbSetCdfAlias(xref list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xref list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xref list(
          list("EN" "REF_EN") list("VCM" "VCM") list("REFH" "REFH") list("REFL" "REFL")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))

      xfig = ctbPlace(cv tbLib "LTC2255_FIG9_REF_BYP" "X_FIG9" 10.5 9.0 "R0")
      when(xfig
        ctbWirePairs(cv xfig list(
          list("REFH" "REFH") list("REFL" "REFL") list("VCM" "VCM") list("VSS" "GND1!"))))

      ctbNote(cv 0.0 6.0 "=== MAIN SIGNAL PATH: INPUT_SH -> PIPELINED_ADC_STAGE1 -> SAR11_FULL_180_V9 -> VA BUS CAPTURE ===")
      ctbWire2255IshAndStage1(cv dut2255 1.0 2.0 8.0 0.5)

      xsar = ctbPlace(cv tbLib "SAR11_FULL_180_V9" "X_SAR" 16.5 1.0 "R0")
      when(xsar
        ctbWirePairs(cv xsar list(
          list("CLK_SAMP" "CLK1") list("VIN_P" "S1_VOP") list("VIN_N" "S1_VON")
          list("REFH" "REFH") list("REFL" "REFL")
          list("B11" "B11") list("B10" "B10") list("B9" "B9") list("B8" "B8")
          list("B7" "B7") list("B6" "B6") list("B5" "B5") list("B4" "B4")
          list("B3" "B3") list("B2" "B2") list("B1" "B1") list("B0" "B0")
          list("DONE_OUT" "DONE_OUT")
          list("VDD2!" "VDD2!") list("VDD1!" "VDD1!") list("GND1!" "GND1!"))))

      xobs = ctbPlace(cv tbLib "va_xtor_bus_capture_v2" "X_OBS" 22.5 0.5 "R0")
      when(xobs
        ctbSetCdfAlias(xobs list("out_file") "t22_1d_s3_1_cadence_tb.csv")
        ctbSetCdfAlias(xobs list("v_th") "0.900")
        ctbSetCdfAlias(xobs list("skip_first") "48")
        ctbWirePairs(cv xobs list(
          list("clk_strobe" "CLK1") list("inp" "AIN") list("inn" "_AIN")
          list("vres_p" "S1_VOP") list("vres_n" "S1_VON")
          list("d3" "D13") list("d2" "D12") list("d1" "D11_A") list("d0" "D10_A")
          list("b11" "B11") list("b10" "B10") list("b9" "B9") list("b8" "B8")
          list("b7" "B7") list("b6" "B6") list("b5" "B5") list("b4" "B4")
          list("b3" "B3") list("b2" "B2") list("b1" "B1") list("b0" "B0")
          list("done_in" "DONE_OUT") list("aux_in" "RZ") list("gnd" "gnd!"))))

      ctbFinishSch(cv tbLib "tb_2255_t22_1d_s3_1_ideal_top")))

  ;; --- TB 2: tb_2255_t22_1b_s3_2_qfn32_top ---
  let(( cv xpga xpgd xpgg xbyp xcg xref xfig xsar xobs )
    cv = ctbOpenSchWipe(tbLib "tb_2255_t22_1b_s3_2_qfn32_top")
    when(cv
      ctbNote(cv -9.5 14.5 "STEP-22 TRACK-1 TB2: tb_2255_t22_1b_s3_2_qfn32_top (LTC2255 QFN-32 Bondwire PDN + Damped BYPASS + SAR11_V9)")
      ctbNote(cv -9.5 14.0 "PDN: VDD2 (1.0nH/0.10R/2pF), VDD1 (2.0nH/0.20R/1pF), Exposed-Paddle GND1 (0.375nH/0.0375R/4pF) + BYPASS_R18_2")
      ctbNote(cv -9.5 13.5 "Step-21 Baseline: 11.54b / 78.88dB / 12.195mW / 0 SOA | Shift+E on X_PKG_* / X_BYP / X_FIG9 to inspect RLC!")
      ctbVdc(cv "V_VDD2_EXT" -9.0 11.5 "VDD2_EXT" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1_EXT" -9.0 9.75 "VDD1_EXT" "gnd!" "1.800")
      ctbVdc(cv "V_GND1_EXT" -9.0 8.00 "GND1_EXT" "gnd!" "0")
      ctbVdc(cv "V_P"        -3.5 11.5 "P!"       "gnd!" "1.800")
      ctbVdc(cv "V_G"        -3.5 9.75 "G!"       "gnd!" "0")

      xpga = ctbPlace(cv tbLib "PKG_RAIL_180" "X_PKG_A" -6.5 11.25 "R0")
      when(xpga
        ctbSetCdfAlias(xpga list("l_bond") "1.0n")
        ctbSetCdfAlias(xpga list("r_bond") "0.10")
        ctbSetCdfAlias(xpga list("c_pad")  "2.0p")
        ctbWirePairs(cv xpga list(list("EXT" "VDD2_EXT") list("INT" "VDD2!") list("VSS" "gnd!"))))

      xpgd = ctbPlace(cv tbLib "PKG_RAIL_180" "X_PKG_D" -6.5 9.50 "R0")
      when(xpgd
        ctbSetCdfAlias(xpgd list("l_bond") "2.0n")
        ctbSetCdfAlias(xpgd list("r_bond") "0.20")
        ctbSetCdfAlias(xpgd list("c_pad")  "1.0p")
        ctbWirePairs(cv xpgd list(list("EXT" "VDD1_EXT") list("INT" "VDD1!") list("VSS" "gnd!"))))

      xpgg = ctbPlace(cv tbLib "PKG_RAIL_180" "X_PKG_G" -6.5 7.75 "R0")
      when(xpgg
        ctbSetCdfAlias(xpgg list("l_bond") "0.375n")
        ctbSetCdfAlias(xpgg list("r_bond") "0.0375")
        ctbSetCdfAlias(xpgg list("c_pad")  "4.0p")
        ctbWirePairs(cv xpgg list(list("EXT" "GND1_EXT") list("INT" "GND1!") list("VSS" "gnd!"))))

      xbyp = ctbPlace(cv tbLib "BYPASS_R18_2_180" "X_BYP" -2.0 8.50 "R0")
      when(xbyp
        ctbWirePairs(cv xbyp list(list("VDD2" "VDD2!") list("VDD1" "VDD1!") list("GND1" "GND1!"))))

      ctbVdc(cv "V_EN"    -9.0 5.5 "EN"     "gnd!"  "1.800")
      ctbVdc(cv "V_EN1"   -7.5 5.5 "EN1"    "gnd!"  "1.800")
      ctbVdc(cv "V_REFEN" -6.0 5.5 "REF_EN" "gnd!"  "1.800")
      ctbVdc(cv "V_ADJEN" -4.5 5.5 "ADJ_EN" "gnd!"  "0")
      ctbVdc(cv "V_VH5"   -3.0 5.5 "VH5"    "GND1!" "0.900")
      ctbVdc(cv "V_ADJ_LO" -1.5 5.5 "ADJ_LO" "gnd!" "0")
      ctbIdc(cv "I_IREF"  -9.0 3.5 "VDD2!" "IREF"  "12.500u")
      ctbIdc(cv "I_IREF1" -7.5 3.5 "VDD2!" "IREF1" "18.000u")
      ctbIdc(cv "I_IREF2" -6.0 3.5 "VDD2!" "IREF2" "32.000u")
      ctbIdc(cv "I_IREF3" -4.5 3.5 "VDD2!" "IREF3" "10.000u")
      ctbIdc(cv "I_IB1"   -9.0 1.5 "VDD2!" "IB1"   "15.0u")
      ctbIdc(cv "I_IB2"   -7.5 1.5 "VDD2!" "IB2"   "15.0u")
      ctbIdc(cv "I_IB3"   -6.0 1.5 "VDD2!" "IB3"   "15.0u")
      ctbIdc(cv "I_IB4"   -4.5 1.5 "VDD2!" "IB4"   "15.0u")
      ctbIdc(cv "I_IB5"   -3.0 1.5 "VDD2!" "IB5"   "15.0u")
      ctbVpulse(cv "V_CLKIN" -9.0 -1.0 "CLK_IN" "gnd!" "0" "1.800" "0" "200p" "200p" "45.95588235n" "91.91176471n")
      ctbVpulse(cv "V_RSTN"  -7.0 -1.0 "RST_N"  "gnd!" "0" "1.800" "183.8235294n" "1n" "1n" "1" "2")
      ctbVsin(cv   "V_AINP"  -5.0 -1.0 "AIN"    "gnd!" "0.900" "0.220" "1.19e6")
      ctbVsin(cv   "V_AINN"  -3.0 -1.0 "_AIN"   "gnd!" "0.900" "-0.220" "1.19e6")

      xcg = ctbPlace(cv tbLib "CLK_GEN_NONOV_180_V4" "X_CG" 1.5 9.0 "R0")
      when(xcg
        ctbWirePairs(cv xcg list(
          list("CLK_IN" "CLK_IN") list("RST_N" "RST_N")
          list("CLK" "CLK") list("_CLK" "_CLK") list("CLK1" "CLK1") list("_CLK1" "_CLK1")
          list("CLK2" "CLK2") list("_CLK2" "_CLK2") list("RZ" "RZ")
          list("VDD1!" "VDD1!") list("GND1!" "GND1!"))))

      xref = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF" 6.5 9.5 "R0")
      when(xref
        ctbSetCdfAlias(xref list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xref list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xref list(
          list("EN" "REF_EN") list("VCM" "VCM") list("REFH" "REFH") list("REFL" "REFL")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))

      xfig = ctbPlace(cv tbLib "LTC2255_FIG9_REF_BYP" "X_FIG9" 11.5 9.5 "R0")
      when(xfig
        ctbWirePairs(cv xfig list(
          list("REFH" "REFH") list("REFL" "REFL") list("VCM" "VCM") list("VSS" "GND1!"))))

      ctbWire2255IshAndStage1(cv dut2255 1.5 2.0 8.5 0.5)

      xsar = ctbPlace(cv tbLib "SAR11_FULL_180_V9" "X_SAR" 17.0 1.0 "R0")
      when(xsar
        ctbWirePairs(cv xsar list(
          list("CLK_SAMP" "CLK1") list("VIN_P" "S1_VOP") list("VIN_N" "S1_VON")
          list("REFH" "REFH") list("REFL" "REFL")
          list("B11" "B11") list("B10" "B10") list("B9" "B9") list("B8" "B8")
          list("B7" "B7") list("B6" "B6") list("B5" "B5") list("B4" "B4")
          list("B3" "B3") list("B2" "B2") list("B1" "B1") list("B0" "B0")
          list("DONE_OUT" "DONE_OUT")
          list("VDD2!" "VDD2!") list("VDD1!" "VDD1!") list("GND1!" "GND1!"))))

      xobs = ctbPlace(cv tbLib "va_xtor_bus_capture_v2" "X_OBS" 23.0 0.5 "R0")
      when(xobs
        ctbSetCdfAlias(xobs list("out_file") "t22_1b_s3_2_cadence_tb.csv")
        ctbSetCdfAlias(xobs list("v_th") "0.900")
        ctbSetCdfAlias(xobs list("skip_first") "48")
        ctbWirePairs(cv xobs list(
          list("clk_strobe" "CLK1") list("inp" "AIN") list("inn" "_AIN")
          list("vres_p" "S1_VOP") list("vres_n" "S1_VON")
          list("d3" "D13") list("d2" "D12") list("d1" "D11_A") list("d0" "D10_A")
          list("b11" "B11") list("b10" "B10") list("b9" "B9") list("b8" "B8")
          list("b7" "B7") list("b6" "B6") list("b5" "B5") list("b4" "B4")
          list("b3" "B3") list("b2" "B2") list("b1" "B1") list("b0" "B0")
          list("done_in" "DONE_OUT") list("aux_in" "RZ") list("gnd" "gnd!"))))

      ctbFinishSch(cv tbLib "tb_2255_t22_1b_s3_2_qfn32_top")))

  ;; --- TB 3: tb_2255_t22_1c_s2_1b_nyq_top (S21-B3b: tr=80p preserved -> 12.28b/0 SOA!) ---
  let(( cv xstim xref xfig xsarva xcapsh )
    cv = ctbOpenSchWipe(tbLib "tb_2255_t22_1c_s2_1b_nyq_top")
    when(cv
      ctbNote(cv -9.5 13.5 "STEP-22 TRACK-1 TB3: tb_2255_t22_1c_s2_1b_nyq_top (Near-Nyquist 4.8025 MHz Hybrid-14b, 0 SOA / 12.28b)")
      ctbNote(cv -9.5 13.0 "S21-B3b Permanent Fix: va_clk_stim_v4 tr=80p preserved (200p dropped ENOB to 11.27b!) + V_CLK_PRE 1n + _aux2.csv")
      ctbVdc(cv "V_VDD2" -9.0 10.5 "VDD2!" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1" -7.5 10.5 "VDD1!" "gnd!" "1.800")
      ctbVdc(cv "V_P"    -6.0 10.5 "P!"    "gnd!" "1.800")
      ctbVdc(cv "V_GND1" -4.5 10.5 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_G"    -3.0 10.5 "G!"    "gnd!" "0")
      ctbWire2255CommonBiases(cv)

      xstim = ctbPlace(cv tbLib "va_clk_stim_v4" "X_STIM" -8.5 -2.0 "R0")
      when(xstim
        ctbSetCdfAlias(xstim list("fs") "10.88e6")
        ctbSetCdfAlias(xstim list("vdd") "1.800")
        ctbSetCdfAlias(xstim list("vcm") "0.900")
        ctbSetCdfAlias(xstim list("clk_mode") "1")
        ctbSetCdfAlias(xstim list("v_amp") "0.44")
        ctbSetCdfAlias(xstim list("fin") "4.8025e6")
        ctbSetCdfAlias(xstim list("tr") "80p")
        ctbWirePairs(cv xstim list(
          list("clk" "CLK") list("clk_b" "_CLK") list("clk1" "CLK1") list("clk1_b" "_CLK1")
          list("clk2" "CLK2") list("clk2_b" "_CLK2") list("rz" "RZ") list("win_rst" "WIN_RST")
          list("inp" "AIN") list("inn" "_AIN") list("gnd" "gnd!"))))

      ctbVpulse(cv "V_CLK_PRE" -3.5 -1.0 "CLK_PRE" "gnd!" "0" "1.800" "0.60n" "1n" "1n" "43.27588235n" "91.91176471n")

      xref = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF" 3.5 9.0 "R0")
      when(xref
        ctbSetCdfAlias(xref list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xref list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xref list(
          list("EN" "REF_EN") list("VCM" "VCM") list("REFH" "REFH") list("REFL" "REFL")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))

      xfig = ctbPlace(cv tbLib "LTC2255_FIG9_REF_BYP" "X_FIG9" 8.5 9.0 "R0")
      when(xfig
        ctbWirePairs(cv xfig list(
          list("REFH" "REFH") list("REFL" "REFL") list("VCM" "VCM") list("VSS" "gnd!"))))

      ctbWire2255IshAndStage1(cv dut2255 1.0 2.0 8.0 0.5)

      xsarva = ctbPlace(cv tbLib "va_sar11_backend_v3" "X_SAR11" 16.5 3.5 "R0")
      when(xsarva
        ctbSetCdfAlias(xsarva list("out_file") "t22_1c_s2_1b_cadence_tb.csv")
        ctbSetCdfAlias(xsarva list("vfs_diff") "1.0")
        ctbSetCdfAlias(xsarva list("c_load_se") "1.25p")
        ctbSetCdfAlias(xsarva list("sigma_v") "57.5u")
        ctbSetCdfAlias(xsarva list("s1_gain") "4.0")
        ctbSetCdfAlias(xsarva list("s1_pol") "1.0")
        ctbSetCdfAlias(xsarva list("skip_first") "48")
        ctbWirePairs(cv xsarva list(
          list("clk_amp" "CLK1") list("vop" "S1_VOP") list("von" "S1_VON")
          list("d3" "D13") list("d2" "D12") list("d1" "D11_A") list("d0" "D10_A")
          list("gnd" "gnd!"))))

      xcapsh = ctbPlace(cv tbLib "va_adc_capture_v3" "X_CAP_SH" 16.5 -1.5 "R0")
      when(xcapsh
        ctbSetCdfAlias(xcapsh list("out_file") "t22_1c_s2_1b_cadence_tb_aux2.csv")
        ctbSetCdfAlias(xcapsh list("v_th") "0.900")
        ctbSetCdfAlias(xcapsh list("trig_dir") "-1")
        ctbSetCdfAlias(xcapsh list("pair_rise_fall") "1")
        ctbSetCdfAlias(xcapsh list("skip_first") "48")
        ctbWirePairs(cv xcapsh list(
          list("clk_strobe" "CLK_PRE") list("inp" "AIN") list("inn" "_AIN")
          list("vres_p" "SH_VOP") list("vres_n" "SH_VON")
          list("d3" "D13") list("d2" "D12") list("d1" "D11_A") list("d0" "D10_A")
          list("aux_in" "gnd!") list("gnd" "gnd!"))))

      ctbFinishSch(cv tbLib "tb_2255_t22_1c_s2_1b_nyq_top")))

  ;; --- TB 4: tb_2255_t22_4_pelgrom_mc200 (Uses real PELGROM_VOS_UNIT subckt symbols!) ---
  let(( cv xmissha xsha xcmsha xmisa1 xa1 xcma1 xref )
    cv = ctbOpenSchWipe(tbLib "tb_2255_t22_4_pelgrom_mc200")
    when(cv
      ctbNote(cv -6.0 13.5 "STEP-22 TRACK-1 TB4: tb_2255_t22_4_pelgrom_mc200 (F7 CLOSED: Subckt PELGROM_VOS_UNIT + DBH Process MC200)")
      ctbNote(cv -6.0 13.0 "Verified Step-21: SHA sigma=0.688mV, AMP1 sigma=0.502mV, CMP sigma=2.674mV, VCM_proc sigma=5.0mV (0 SOA)")
      ctbVdc(cv "V_VDD2" -5.5 11.0 "VDD2!" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1" -4.0 11.0 "VDD1!" "gnd!" "1.800")
      ctbVdc(cv "V_P"    -2.5 11.0 "P!"    "gnd!" "1.800")
      ctbVdc(cv "V_GND1" -1.0 11.0 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_G"     0.5 11.0 "G!"    "gnd!" "0")
      ctbVdc(cv "V_LO"    2.0 11.0 "D_LO"  "gnd!" "0")
      ctbVdc(cv "V_HI"    3.5 11.0 "D_HI"  "gnd!" "1.800")
      ctbVdc(cv "V_VCM"   5.0 11.0 "VCM_9" "gnd!" "0.900")

      ctbNote(cv -5.5 9.2 "=== ROW 1: SHA Pelgrom Local-Mismatch Offset (X_MIS_SHA: PELGROM_VOS_UNIT sigma=0.70m) ===")
      ctbIdc(cv "I_SHA_REF" -5.0 7.5 "VDD2!" "SHA_IREF" "18.0u")
      ctbInd(cv "L_SHA_FBP" -3.2 8.25 "SHA_VON" "SHA_VIP" "1G" "R90")
      ctbInd(cv "L_SHA_FBN" -3.2 7.00 "SHA_VOP" "SHA_VIN" "1G" "R90")
      xmissha = ctbPlace(cv tbLib "PELGROM_VOS_UNIT" "X_MIS_SHA" -1.0 7.75 "R0")
      when(xmissha
        ctbSetCdfAlias(xmissha list("sigma") "0.70m")
        ctbWirePairs(cv xmissha list(list("P" "SHA_VIP_MIS") list("N" "SHA_VIP"))))
      xsha = ctbPlace(cv dut2255 "SHA" "X_SHA" 3.0 7.0 "R0")
      when(xsha
        ctbWirePairs(cv xsha list(
          list("ADJ10" "D_LO") list("ADJ11" "D_LO") list("IREF" "SHA_IREF")
          list("VCMFB" "SHA_VCMFB") list("VI_N" "SHA_VIN") list("VI_P" "SHA_VIP_MIS")
          list("VO_N" "SHA_VON") list("VO_P" "SHA_VOP") list("_EN" "D_LO"))))
      ctbCap(cv "C_SHA_LP" 8.0 8.0 "SHA_VOP" "gnd!" "2.0p")
      ctbCap(cv "C_SHA_LN" 8.0 6.5 "SHA_VON" "gnd!" "2.0p")
      xcmsha = ctbPlace(cv tbLib "va_cmfb_ideal_v4" "X_CMFB_SHA" 10.5 7.0 "R0")
      when(xcmsha
        ctbSetCdfAlias(xcmsha list("vcm_ref") "0.900")
        ctbSetCdfAlias(xcmsha list("v_nom")   "0.550")
        ctbSetCdfAlias(xcmsha list("a_cm")    "2.0")
        ctbWirePairs(cv xcmsha list(
          list("vop" "SHA_VOP") list("von" "SHA_VON") list("vcmfb" "SHA_VCMFB") list("gnd" "gnd!"))))

      ctbNote(cv -5.5 4.8 "=== ROW 2: AMPLIFIER1 Pelgrom Local-Mismatch Offset (X_MIS_A1: PELGROM_VOS_UNIT sigma=0.50m) ===")
      ctbIdc(cv "I_A1_REF" -5.0 3.0 "VDD2!" "A1_IREF" "32.0u")
      ctbInd(cv "L_A1_FBP" -3.2 3.75 "A1_VON" "A1_VIP" "1G" "R90")
      ctbInd(cv "L_A1_FBN" -3.2 2.50 "A1_VOP" "A1_VIN" "1G" "R90")
      xmisa1 = ctbPlace(cv tbLib "PELGROM_VOS_UNIT" "X_MIS_A1" -1.0 3.25 "R0")
      when(xmisa1
        ctbSetCdfAlias(xmisa1 list("sigma") "0.50m")
        ctbWirePairs(cv xmisa1 list(list("P" "A1_VIP_MIS") list("N" "A1_VIP"))))
      xa1 = ctbPlace(cv dut2255 "AMPLIFIER1" "X_AMP1_MC" 3.0 2.0 "R0")
      when(xa1
        ctbWirePairs(cv xa1 list(
          list("ADJ10" "D_LO") list("ADJ11" "D_LO") list("ADJ12" "D_LO") list("ADJ13" "D_LO")
          list("ADJ14" "D_LO") list("ADJ15" "D_LO") list("ADJ16" "D_LO") list("ADJ17" "D_LO")
          list("CLK" "D_LO") list("EN" "D_HI") list("EN1" "D_HI")
          list("IREF" "A1_IREF") list("VIN" "VCM_9")
          list("VI_N" "A1_VIN") list("VI_P" "A1_VIP_MIS")
          list("VO_N" "A1_VON") list("VO_P" "A1_VOP"))))
      ctbCap(cv "C_A1_LP" 8.0 3.5 "A1_VOP" "gnd!" "2.0p")
      ctbCap(cv "C_A1_LN" 8.0 2.0 "A1_VON" "gnd!" "2.0p")
      xcma1 = ctbPlace(cv tbLib "va_cmfb_ideal_v4" "X_CMFB_A1MC" 10.5 2.5 "R0")
      when(xcma1
        ctbSetCdfAlias(xcma1 list("vcm_ref") "0.900")
        ctbSetCdfAlias(xcma1 list("v_nom")   "0.580")
        ctbSetCdfAlias(xcma1 list("a_cm")    "3.0")
        ctbWirePairs(cv xcma1 list(
          list("vop" "A1_VOP") list("von" "A1_VON") list("vcmfb" "A1MC_CMFB_TAP") list("gnd" "gnd!"))))
      ctbTap(cv tbLib "X_TAP_A1MC" 14.25 3.0 "A1MC_CMFB_TAP" "X_AMP1_MC.U2_VCMFB")

      ctbNote(cv -5.5 -0.2 "=== ROW 3: BANBA_V9 DBH PDK 90-Param Process MC200 (VCM_BG, REFH_BG, REFL_BG) ===")
      xref = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF_MC" 3.0 -2.25 "R0")
      when(xref
        ctbSetCdfAlias(xref list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xref list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xref list(
          list("EN" "D_HI") list("VCM" "VCM_BG") list("REFH" "REFH_BG") list("REFL" "REFL_BG")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))

      ctbFinishSch(cv tbLib "tb_2255_t22_4_pelgrom_mc200")))

  ;; --- TB 5: tb_2255_s1_3a_amp1_ol_ac ---
  let(( cv xa1 xcm )
    cv = ctbOpenSchWipe(tbLib "tb_2255_s1_3a_amp1_ol_ac")
    when(cv
      ctbNote(cv -5.5 8.5 "STEP-22 TRACK-1 TB5: tb_2255_s1_3a_amp1_ol_ac (AMPLIFIER1 Open-Loop AC/DC @ IREF=32u)")
      ctbNote(cv -5.5 8.0 "5-Corner PVT Verified: A0 102.35-104.59 dB, PM 58.98-61.59 deg, 0 SOA")
      ctbVdc(cv "V_VDD2" -5.0 6.0 "VDD2!" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1" -3.5 6.0 "VDD1!" "gnd!" "1.800")
      ctbVdc(cv "V_P"    -2.0 6.0 "P!"    "gnd!" "1.800")
      ctbVdc(cv "V_GND1" -0.5 6.0 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_G"     1.0 6.0 "G!"    "gnd!" "0")
      ctbVdc(cv "V_LO"    2.5 6.0 "D_LO"  "gnd!" "0")
      ctbVdc(cv "V_HI"    4.0 6.0 "D_HI"  "gnd!" "1.800")
      ctbVdc(cv "V_VCM"   5.5 6.0 "VCM_9" "gnd!" "0.900")
      ctbIdc(cv "I_A1_REF" -5.0 3.0 "VDD2!" "A1_IREF" "32.0u")
      ctbVdc(cv "V_AC_P"   -2.5 3.5 "A1_VIP" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_AC_N"   -2.5 1.5 "A1_VIN" "gnd!" "0.900" "-0.5")
      xa1 = ctbPlace(cv dut2255 "AMPLIFIER1" "X_AMP1" 1.5 1.5 "R0")
      when(xa1
        ctbWirePairs(cv xa1 list(
          list("ADJ10" "D_LO") list("ADJ11" "D_LO") list("ADJ12" "D_LO") list("ADJ13" "D_LO")
          list("ADJ14" "D_LO") list("ADJ15" "D_LO") list("ADJ16" "D_LO") list("ADJ17" "D_LO")
          list("CLK" "D_LO") list("EN" "D_HI") list("EN1" "D_HI")
          list("IREF" "A1_IREF") list("VIN" "VCM_9")
          list("VI_N" "A1_VIN") list("VI_P" "A1_VIP")
          list("VO_N" "A1_VON") list("VO_P" "A1_VOP"))))
      ctbCap(cv "C_LP" 7.0 3.5 "A1_VOP" "gnd!" "2.0p")
      ctbCap(cv "C_LN" 7.0 1.5 "A1_VON" "gnd!" "2.0p")
      xcm = ctbPlace(cv tbLib "va_cmfb_ideal_v4" "X_CMFB_A1" 9.5 2.0 "R0")
      when(xcm
        ctbSetCdfAlias(xcm list("vcm_ref") "0.900")
        ctbSetCdfAlias(xcm list("v_nom")   "0.580")
        ctbSetCdfAlias(xcm list("a_cm")    "3.0")
        ctbWirePairs(cv xcm list(
          list("vop" "A1_VOP") list("von" "A1_VON") list("vcmfb" "A1_CMFB_TAP") list("gnd" "gnd!"))))
      ctbTap(cv tbLib "X_TAP_A1" 13.5 2.5 "A1_CMFB_TAP" "X_AMP1.U2_VCMFB")
      ctbFinishSch(cv tbLib "tb_2255_s1_3a_amp1_ol_ac")))

  ;; --- TB 6 (NEW!): tb_2255_s1_1_banba_v9 (Visualizes S22-1 Sleep-Gated Load Closure!) ---
  let(( cv xref xfig xrefld xfigld )
    cv = ctbOpenSchWipe(tbLib "tb_2255_s1_1_banba_v9")
    when(cv
      ctbNote(cv -5.5 11.5 "STEP-22 TRACK-1 TB6: tb_2255_s1_1_banba_v9 (BANBA_V9 + Fig.9 Bypass + S22-1 Sleep-Gated Load)")
      ctbNote(cv -5.5 11.0 "S22-1 Fix: During EN=0 sleep (dc_en0), I_LD_H/CM/L are gated to 0A (active=200u) -> eliminates 13 -2.267V SOAs!")
      ctbVdc(cv "V_VDD2" -5.0 9.0 "VDD2!" "gnd!" "1.800" "1.0")
      ctbVdc(cv "V_GND1" -3.5 9.0 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_EN"   -2.0 9.0 "EN"    "gnd!" "1.800")

      ctbNote(cv -5.5 7.2 "=== ROW 1: Nominal Unloaded BANBA_V9 + LTC2255 Fig.9 Bypass (PSRR / Temp / VDD Sweep) ===")
      xref = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF" -2.0 4.8 "R0")
      when(xref
        ctbSetCdfAlias(xref list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xref list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xref list(
          list("EN" "EN") list("VCM" "VCM") list("REFH" "REFH") list("REFL" "REFL")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))
      xfig = ctbPlace(cv tbLib "LTC2255_FIG9_REF_BYP" "X_FIG9" 3.5 4.8 "R0")
      when(xfig
        ctbWirePairs(cv xfig list(
          list("REFH" "REFH") list("REFL" "REFL") list("VCM" "VCM") list("VSS" "GND1!"))))

      ctbNote(cv -5.5 2.5 "=== ROW 2: Loaded Class-AB Replica (16k ADC Ladder + 200uA Sleep-Gated Loads: S22-1) ===")
      xrefld = ctbPlace(cv tbLib "BANBA_SUB1V_REF_180_V9" "X_REF_LD" -2.0 0.0 "R0")
      when(xrefld
        ctbSetCdfAlias(xrefld list("r_ctat_l") "37.340u")
        ctbSetCdfAlias(xrefld list("r_tap_k")  "0.91583")
        ctbWirePairs(cv xrefld list(
          list("EN" "EN") list("VCM" "VCM_LD") list("REFH" "REFH_LD") list("REFL" "REFL_LD")
          list("VDD2!" "VDD2!") list("GND1!" "GND1!"))))
      ctbRes(cv "R_LD_ADC" 3.2 1.2 "REFH_LD" "REFL_LD" "16k"  "R0")
      ctbIdc(cv "I_LD_H"   5.0 1.8 "REFH_LD" "gnd!"    "200u")
      ctbIdc(cv "I_LD_CM"  6.5 1.0 "VCM_LD"  "gnd!"    "200u")
      ctbIdc(cv "I_LD_L"   8.0 0.2 "gnd!"    "REFL_LD" "200u")
      xfigld = ctbPlace(cv tbLib "LTC2255_FIG9_REF_BYP" "X_FIG9_LD" 10.5 0.0 "R0")
      when(xfigld
        ctbWirePairs(cv xfigld list(
          list("REFH" "REFH_LD") list("REFL" "REFL_LD") list("VCM" "VCM_LD") list("VSS" "GND1!"))))

      ctbFinishSch(cv tbLib "tb_2255_s1_1_banba_v9")))

  ;; --- TB 7 (NEW!): tb_2255_s1_4_sar11_v9 (Visualizes S22-3 SAR11_V9 C_done_dmp 32fF 0-SOA Closure!) ---
  let(( cv xstim xsar xobs )
    cv = ctbOpenSchWipe(tbLib "tb_2255_s1_4_sar11_v9")
    when(cv
      ctbNote(cv -6.5 10.5 "STEP-22 TRACK-1 TB7: tb_2255_s1_4_sar11_v9 (Standalone 100% Transistor SAR11_FULL_180_V9 33-Step Ramp)")
      ctbNote(cv -6.5 10.0 "S22-3 Fix: C_done_dmp (DONE_LAT->GND1! 4u*4u m=2 ~32fF) eliminates all 26 +5.9mV SL7_DFF_R kick SOAs!")
      ctbVdc(cv "V_VDD2" -6.0 8.0 "VDD2!" "gnd!" "1.800")
      ctbVdc(cv "V_VDD1" -4.5 8.0 "VDD1!" "gnd!" "1.800")
      ctbVdc(cv "V_GND1" -3.0 8.0 "GND1!" "gnd!" "0")
      ctbVdc(cv "V_REFH" -1.5 8.0 "REFH"  "gnd!" "1.150")
      ctbVdc(cv "V_REFL"  0.0 8.0 "REFL"  "gnd!" "0.650")

      xstim = ctbPlace(cv tbLib "va_clk_stim_v4" "X_STIM" -5.5 2.5 "R0")
      when(xstim
        ctbSetCdfAlias(xstim list("fs") "10.88e6")
        ctbSetCdfAlias(xstim list("vdd") "1.800")
        ctbSetCdfAlias(xstim list("vcm") "0.900")
        ctbSetCdfAlias(xstim list("clk_mode") "1")
        ctbSetCdfAlias(xstim list("stim_mode") "1")
        ctbSetCdfAlias(xstim list("v_amp") "0.44")
        ctbSetCdfAlias(xstim list("tr") "80p")
        ctbWirePairs(cv xstim list(
          list("clk" "CLK") list("clk_b" "_CLK") list("clk1" "CLK1") list("clk1_b" "_CLK1")
          list("clk2" "CLK2") list("clk2_b" "_CLK2") list("rz" "RZ") list("win_rst" "WIN_RST")
          list("inp" "VIN_P") list("inn" "VIN_N") list("gnd" "gnd!"))))

      xsar = ctbPlace(cv tbLib "SAR11_FULL_180_V9" "X_SAR" 1.5 2.0 "R0")
      when(xsar
        ctbWirePairs(cv xsar list(
          list("CLK_SAMP" "CLK1") list("VIN_P" "VIN_P") list("VIN_N" "VIN_N")
          list("REFH" "REFH") list("REFL" "REFL")
          list("B11" "B11") list("B10" "B10") list("B9" "B9") list("B8" "B8")
          list("B7" "B7") list("B6" "B6") list("B5" "B5") list("B4" "B4")
          list("B3" "B3") list("B2" "B2") list("B1" "B1") list("B0" "B0")
          list("DONE_OUT" "DONE_OUT")
          list("VDD2!" "VDD2!") list("VDD1!" "VDD1!") list("GND1!" "GND1!"))))

      xobs = ctbPlace(cv tbLib "va_xtor_bus_capture_v2" "X_OBS" 8.5 1.5 "R0")
      when(xobs
        ctbSetCdfAlias(xobs list("out_file") "s1_4_sar11_v9_cadence_tb.csv")
        ctbSetCdfAlias(xobs list("v_th") "0.900")
        ctbSetCdfAlias(xobs list("skip_first") "4")
        ctbWirePairs(cv xobs list(
          list("clk_strobe" "CLK1") list("inp" "VIN_P") list("inn" "VIN_N")
          list("vres_p" "VIN_P") list("vres_n" "VIN_N")
          list("d3" "GND1!") list("d2" "GND1!") list("d1" "GND1!") list("d0" "GND1!")
          list("b11" "B11") list("b10" "B10") list("b9" "B9") list("b8" "B8")
          list("b7" "B7") list("b6" "B6") list("b5" "B5") list("b4" "B4")
          list("b3" "B3") list("b2" "B2") list("b1" "B1") list("b0" "B0")
          list("done_in" "DONE_OUT") list("aux_in" "CLK1") list("gnd" "gnd!"))))

      ctbFinishSch(cv tbLib "tb_2255_s1_4_sar11_v9")))
  t)

;; ============================================================================
;; 6. Build Track-2 (mypipe2217_b1) 4 Visual OA Schematic Testbenches (Stage K3-3)
;; ============================================================================

procedure(ctbBuild2217Testbenches(tbLib dut2217)
  ;; --- TB 8: tb_2217_k22_1a_bg_reg_3p3v ---
  let(( cv xbg xreg specs idx sp )
    cv = ctbOpenSchWipe(tbLib "tb_2217_k22_1a_bg_reg_3p3v")
    when(cv
      ctbNote(cv -5.5 13.5 "STEP-22 TRACK-2 TB8: tb_2217_k22_1a_bg_reg_3p3v (BANDGAP 4-Code Trim + High-Z REGULATOR @ 3.30V)")
      ctbNote(cv -5.5 13.0 "Verified Step-21 PASS: 0 SOA, RG_VO=2.716V, X_REG.net43=1.202V (R_PROBE_RG=100M High-Z)")
      ctbVdc(cv "V_VDD"  -5.0 11.0 "VDD!"  "gnd!" "3.300")
      ctbVdc(cv "V_P"    -3.5 11.0 "P!"    "gnd!" "1.800")
      ctbVdc(cv "V_G"    -2.0 11.0 "G!"    "gnd!" "0")
      ctbVdc(cv "V_HI"   -0.5 11.0 "D_HI"  "gnd!" "3.300")
      ctbVdc(cv "V_LO"    1.0 11.0 "D_LO"  "gnd!" "0")
      ctbVdc(cv "V_B_EN"  2.5 11.0 "BG_EN" "gnd!" "3.300")
      ctbVdc(cv "V_B_EB"  4.0 11.0 "BG_EB" "gnd!" "0")
      ctbVdc(cv "V_B_BN"  5.5 11.0 "BG_BN" "gnd!" "0.900")

      ctbNote(cv -5.5 9.2 "=== 4 PARALLEL BANDGAP TRIM CORNERS (LTC2217 VREF Target = 1.25 V) ===")
      specs = list(
        list("X_BG_T0" "D_LO" "D_LO" "D_LO" "D_LO" "D_LO" "BG0_VREF1" "BG0_VREF2")
        list("X_BG_T1" "D_LO" "D_LO" "D_LO" "D_HI" "D_LO" "BG1_VREF1" "BG1_VREF2")
        list("X_BG_T2" "D_LO" "D_LO" "D_LO" "D_LO" "D_HI" "BG2_VREF1" "BG2_VREF2")
        list("X_BG_T3" "D_HI" "D_HI" "D_HI" "D_HI" "D_HI" "BG3_VREF1" "BG3_VREF2"))
      idx = 0
      foreach(sp specs
        xbg = ctbPlace(cv dut2217 "BANDGAP" nth(0 sp) (-4.5 + idx * 5.0) 5.5 "R0")
        when(xbg
          ctbWirePairs(cv xbg list(
            list("ADJ0" nth(1 sp)) list("ADJ1" nth(2 sp)) list("ADJ2" nth(3 sp))
            list("ADJ3" nth(4 sp)) list("ADJ4" nth(5 sp))
            list("EN" "BG_EN") list("VBNI" "BG_BN") list("_EN" "BG_EB")
            list("VREF1" nth(6 sp)) list("VREF2" nth(7 sp)))))
        idx = idx + 1)

      ctbNote(cv -5.5 3.2 "=== REGULATOR (R_PROBE_RG = 100M High-Z; Internal X_REG.net43 Locks to 1.202V) ===")
      ctbVdc(cv "V_R_BN"  -5.0 1.0 "RG_BN"  "gnd!" "0.950")
      ctbVdc(cv "V_R_BP"  -3.5 1.0 "RG_BP"  "gnd!" "2.250")
      ctbVdc(cv "V_R_VI"  -2.0 1.0 "RG_VI"  "gnd!" "1.200")
      ctbVdc(cv "V_R_SEL" -0.5 1.0 "RG_SEL" "gnd!" "0")
      ctbVdc(cv "V_R_PU"   1.0 1.0 "RG_PU"  "gnd!" "3.300")
      xreg = ctbPlace(cv dut2217 "REGULATOR" "X_REG" 4.0 0.0 "R0")
      when(xreg
        ctbWirePairs(cv xreg list(
          list("ADJ0" "D_LO") list("ADJ1" "D_LO") list("ADJ2" "D_LO") list("ADJ3" "D_LO")
          list("ADJ4" "D_LO") list("ADJ5" "D_LO") list("ADJ6" "D_LO")
          list("VBNI" "RG_BN") list("VBPI" "RG_BP") list("VI" "RG_VI")
          list("VO" "RG_VO") list("VO_SEL" "RG_SEL") list("_PU" "RG_PU"))))
      ctbRes(cv "R_PROBE_RG" 9.5 1.0 "RG_VO" "gnd!" "100M")
      ctbFinishSch(cv tbLib "tb_2217_k22_1a_bg_reg_3p3v")))

  ;; --- TB 9: tb_2217_k22_1b_sh_bias_3p3v ---
  let(( cv xshb xshc )
    cv = ctbOpenSchWipe(tbLib "tb_2217_k22_1b_sh_bias_3p3v")
    when(cv
      ctbNote(cv -5.5 8.5 "STEP-22 TRACK-2 TB9: tb_2217_k22_1b_sh_bias_3p3v (3.3V SH_BIAS + SH_CMFB after ALIB/VDD OA Fix)")
      ctbNote(cv -5.5 8.0 "Expected Pass: 0 SOA, V(IBNI2)=1.564V, VBNO1=0.708V, VBPO2=2.494V")
      ctbVdc(cv "V_VDD" -5.0 6.0 "VDD!"    "gnd!" "3.300")
      ctbVdc(cv "V_P"   -3.5 6.0 "P!"      "gnd!" "1.800")
      ctbVdc(cv "V_G"   -2.0 6.0 "G!"      "gnd!" "0")
      ctbVdc(cv "V_BEN" -0.5 6.0 "BIAS_EN" "gnd!" "3.300")
      ctbVdc(cv "V_EB"   1.0 6.0 "_EN"     "gnd!" "0")
      ctbIdc(cv "I_IB1" -5.0 3.0 "VDD!" "IBNI1" "100u")
      ctbIdc(cv "I_IB2" -3.0 3.0 "VDD!" "IBNI2" "25u")

      xshb = ctbPlace(cv dut2217 "SH_BIAS" "X_SHB" 0.5 2.0 "R0")
      when(xshb
        ctbWirePairs(cv xshb list(
          list("BIAS_EN" "BIAS_EN") list("IBNI1" "IBNI1") list("IBNI2" "IBNI2")
          list("VBNO1" "VBNO1") list("VBNO2" "VBNO2") list("VBPO1" "VBPO1") list("VBPO2" "VBPO2")
          list("V_OUT" "SHB_VOUT") list("_EN" "_EN"))))

      ctbVdc(cv "V_DUM" 6.5 4.0 "DUMMY_IN" "gnd!" "1.575")
      ctbVdc(cv "V_VCM" 6.5 2.0 "VCM_REF"  "gnd!" "1.575")
      xshc = ctbPlace(cv dut2217 "SH_CMFB" "X_SHC" 10.0 2.0 "R0")
      when(xshc
        ctbWirePairs(cv xshc list(
          list("DUMMY_IN" "DUMMY_IN") list("VBNI1" "IBNI1") list("VBNI4" "VBNO1")
          list("VCM" "VCM_REF") list("VCMFB" "VCMFB_OUT") list("_EN" "_EN"))))
      ctbFinishSch(cv tbLib "tb_2217_k22_1b_sh_bias_3p3v")))

  ;; --- TB 10: tb_2217_k22_1d_core_opamps_mirror (Stage K3-3 FIXED Mirror-Matched IBNI1:IBNI2!) ---
  let(( cv x18 x13 x12 x16 )
    cv = ctbOpenSchWipe(tbLib "tb_2217_k22_1d_core_opamps_mirror")
    when(cv
      ctbNote(cv -6.5 20.5 "STEP-22 TRACK-2 TB10: tb_2217_k22_1d_core_opamps_mirror (Stage K3-3 Mirror-Matched IBNI1:IBNI2 + 100M High-Z)")
      ctbNote(cv -6.5 20.0 "LIVE-VERIFIED 0-SOA Biases: AMP18=17u/190u, AMP13=100u/20u, AMP12=25u/80u, AMP16=45u/VBNI2=0.62V/30u")
      ctbVdc(cv "V_VDD"    -6.0 18.0 "VDD!"      "gnd!" "1.800")
      ctbVdc(cv "V_P"      -4.5 18.0 "P!"        "gnd!" "1.800")
      ctbVdc(cv "V_G"      -3.0 18.0 "G!"        "gnd!" "0")
      ctbVdc(cv "V_LOW"    -1.5 18.0 "CLK_0"     "gnd!" "0")
      ctbVdc(cv "V_VCM"     0.0 18.0 "VCM_9"     "gnd!" "0.900")
      ctbVdc(cv "V_NOM_CM"  1.5 18.0 "VNOM_1P15" "gnd!" "1.150")

      ;; Row 1: AMP18 (AMP_BIAS1: IBNI1=17u, IBNI2=190u -> ~73.5 dB / PM_mdac ~50 deg / 0 SOA!)
      ctbNote(cv -6.0 16.0 "=== ROW 1: AMP18 (Stage-1 MDAC, IBNI1=17u, IBNI2=190u, CL=5.0pF, beta=1/8, 0 SOA) ===")
      ctbIdc(cv "I_18_1" -6.0 14.5 "VDD!" "A18_IB1" "17u")
      ctbIdc(cv "I_18_2" -4.5 14.5 "VDD!" "A18_IB2" "190u")
      ctbVdc(cv "V_18_P" -2.5 14.5 "A18_VIP" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_18_N" -1.0 14.5 "A18_VIN" "gnd!" "0.900" "-0.5")
      x18 = ctbPlace(cv dut2217 "AMP18" "X_AMP18" 2.0 13.0 "R0")
      when(x18
        ctbWirePairs(cv x18 list(
          list("CLK" "CLK_0") list("IBNI1" "A18_IB1") list("IBNI2" "A18_IB2")
          list("VI_N" "A18_VIN") list("VI_P" "A18_VIP") list("VO_N" "A18_VON") list("VO_P" "A18_VOP")
          list("V_CM" "VCM_9") list("_CLK" "CLK_0") list("_EN1" "CLK_0") list("_EN2" "CLK_0"))))
      ctbCap(cv  "C_18_P"  6.5 14.8 "A18_VOP" "gnd!" "5.0p")
      ctbCap(cv  "C_18_N"  6.5 13.0 "A18_VON" "gnd!" "5.0p")
      ctbRes(cv  "R_18_CP" 8.5 14.8 "A18_VOP" "A18_CMS" "100M" "R90")
      ctbRes(cv  "R_18_CN" 8.5 13.4 "A18_VON" "A18_CMS" "100M" "R90")
      ctbVcvs(cv "E_18_CM" 11.0 14.0 "A18_CMD" "VNOM_1P15" "A18_CMS" "VCM_9" "40.0")
      ctbInd(cv  "L_18_CM" 13.5 14.2 "A18_CMD" "A18_CMFB_TAP" "1G" "R90")
      ctbCap(cv  "C_18_CM" 15.5 13.5 "A18_CMFB_TAP" "gnd!" "10u")
      ctbTap(cv tbLib "X_TAP_A18" 17.5 14.0 "A18_CMFB_TAP" "X_AMP18.net69")

      ;; Row 2: AMP13 (VBIAS_3: IBNI1=100u, IBNI2=20u -> ~68 dB / 0 SOA!)
      ctbNote(cv -6.0 11.0 "=== ROW 2: AMP13 (Stage-2 MDAC, IBNI1=100u, IBNI2=20u, CL=2.5pF, beta=1/4, 0 SOA) ===")
      ctbIdc(cv "I_13_1" -6.0 9.5 "VDD!" "A13_IB1" "100u")
      ctbIdc(cv "I_13_2" -4.5 9.5 "VDD!" "A13_IB2" "20u")
      ctbVdc(cv "V_13_P" -2.5 9.5 "A13_VIP" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_13_N" -1.0 9.5 "A13_VIN" "gnd!" "0.900" "-0.5")
      x13 = ctbPlace(cv dut2217 "AMP13" "X_AMP13" 2.0 8.0 "R0")
      when(x13
        ctbWirePairs(cv x13 list(
          list("CLK" "CLK_0") list("IBNI1" "A13_IB1") list("IBNI2" "A13_IB2")
          list("VI_N" "A13_VIN") list("VI_P" "A13_VIP") list("VO_N" "A13_VON") list("VO_P" "A13_VOP")
          list("V_CM" "VCM_9") list("_CLK" "CLK_0") list("_EN" "CLK_0"))))
      ctbCap(cv  "C_13_P"  6.5 9.8 "A13_VOP" "gnd!" "2.5p")
      ctbCap(cv  "C_13_N"  6.5 8.0 "A13_VON" "gnd!" "2.5p")
      ctbRes(cv  "R_13_CP" 8.5 9.8 "A13_VOP" "A13_CMS" "100M" "R90")
      ctbRes(cv  "R_13_CN" 8.5 8.4 "A13_VON" "A13_CMS" "100M" "R90")
      ctbVcvs(cv "E_13_CM" 11.0 9.0 "A13_CMD" "VNOM_1P15" "A13_CMS" "VCM_9" "40.0")
      ctbInd(cv  "L_13_CM" 13.5 9.2 "A13_CMD" "A13_CMFB_TAP" "1G" "R90")
      ctbCap(cv  "C_13_CM" 15.5 8.5 "A13_CMFB_TAP" "gnd!" "10u")
      ctbTap(cv tbLib "X_TAP_A13" 17.5 9.0 "A13_CMFB_TAP" "X_AMP13.net101")

      ;; Row 3: AMP12 (VBIAS_2: IBNI1=25u, IBNI2=80u -> ~74.7 dB / 0 SOA!)
      ctbNote(cv -6.0 6.0 "=== ROW 3: AMP12 (Stage-3 MDAC, IBNI1=25u, IBNI2=80u, CL=1.5pF, beta=1/4, 0 SOA) ===")
      ctbIdc(cv "I_12_1" -6.0 4.5 "VDD!" "A12_IB1" "25u")
      ctbIdc(cv "I_12_2" -4.5 4.5 "VDD!" "A12_IB2" "80u")
      ctbVdc(cv "V_12_I" -3.5 2.8 "A12_IIN" "gnd!" "0")
      ctbVdc(cv "V_12_P" -2.5 4.5 "A12_VIP" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_12_N" -1.0 4.5 "A12_VIN" "gnd!" "0.900" "-0.5")
      x12 = ctbPlace(cv dut2217 "AMP12" "X_AMP12" 2.0 3.0 "R0")
      when(x12
        ctbWirePairs(cv x12 list(
          list("CLK1" "CLK_0") list("IBNI1" "A12_IB1") list("IBNI2" "A12_IB2")
          list("IIN" "A12_IIN") list("VCM" "VCM_9")
          list("VI_N" "A12_VIN") list("VI_P" "A12_VIP") list("VO_N" "A12_VON") list("VO_P" "A12_VOP")
          list("_CLK1" "CLK_0"))))
      ctbCap(cv  "C_12_P"  6.5 4.8 "A12_VOP" "gnd!" "1.5p")
      ctbCap(cv  "C_12_N"  6.5 3.0 "A12_VON" "gnd!" "1.5p")
      ctbRes(cv  "R_12_CP" 8.5 4.8 "A12_VOP" "A12_CMS" "100M" "R90")
      ctbRes(cv  "R_12_CN" 8.5 3.4 "A12_VON" "A12_CMS" "100M" "R90")
      ctbVcvs(cv "E_12_CM" 11.0 4.0 "A12_CMD" "VNOM_1P15" "A12_CMS" "VCM_9" "40.0")
      ctbInd(cv  "L_12_CM" 13.5 4.2 "A12_CMD" "A12_CMFB_TAP" "1G" "R90")
      ctbCap(cv  "C_12_CM" 15.5 3.5 "A12_CMFB_TAP" "gnd!" "10u")
      ctbTap(cv tbLib "X_TAP_A12" 17.5 4.0 "A12_CMFB_TAP" "X_AMP12.net124")

      ;; Row 4: AMP16 (VBIAS_4: IBNI1 is voltage bias VBNI2! -> I_16_0=45u, V_16_1=0.62V, I_16_2=30u -> 0 SOA!)
      ctbNote(cv -6.0 1.0 "=== ROW 4: AMP16 (Stage-4 MDAC, IBNI0=45u, VBNI2=0.62V, IBNI2=30u, CL=1.0pF, 0 SOA) ===")
      ctbIdc(cv "I_16_0" -6.0 -0.5 "VDD!" "A16_IB0" "45u")
      ctbVdc(cv "V_16_1" -4.5 -0.5 "A16_IB1" "gnd!" "0.620")
      ctbIdc(cv "I_16_2" -3.5 -2.2 "VDD!" "A16_IB2" "30u")
      ctbVdc(cv "V_16_P" -2.5 -0.5 "A16_VIP" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_16_N" -1.0 -0.5 "A16_VIN" "gnd!" "0.900" "-0.5")
      x16 = ctbPlace(cv dut2217 "AMP16" "X_AMP16" 2.0 -2.0 "R0")
      when(x16
        ctbWirePairs(cv x16 list(
          list("CLK" "CLK_0") list("IBNI0" "A16_IB0") list("IBNI1" "A16_IB1") list("IBNI2" "A16_IB2")
          list("VI_N" "A16_VIN") list("VI_P" "A16_VIP") list("VO_N" "A16_VON") list("VO_P" "A16_VOP")
          list("V_CM" "VCM_9") list("_CLK" "CLK_0"))))
      ctbCap(cv  "C_16_P"  6.5 -0.2 "A16_VOP" "gnd!" "1.0p")
      ctbCap(cv  "C_16_N"  6.5 -2.0 "A16_VON" "gnd!" "1.0p")
      ctbRes(cv  "R_16_CP" 8.5 -0.2 "A16_VOP" "A16_CMS" "100M" "R90")
      ctbRes(cv  "R_16_CN" 8.5 -1.6 "A16_VON" "A16_CMS" "100M" "R90")
      ctbVcvs(cv "E_16_CM" 11.0 -1.0 "A16_CMD" "VNOM_1P15" "A16_CMS" "VCM_9" "40.0")
      ctbInd(cv  "L_16_CM" 13.5 -0.8 "A16_CMD" "A16_CMFB_TAP" "1G" "R90")
      ctbCap(cv  "C_16_CM" 15.5 -1.5 "A16_CMFB_TAP" "gnd!" "10u")
      ctbTap(cv tbLib "X_TAP_A16" 17.5 -1.0 "A16_CMFB_TAP" "X_AMP16.net104")

      ctbFinishSch(cv tbLib "tb_2217_k22_1d_core_opamps_mirror")))

  ;; --- TB 11: tb_2217_k22_2b_amp4_amp5_hiz (Restored k20_1c Biases + 100M High-Z!) ---
  let(( cv xa4 xa5 )
    cv = ctbOpenSchWipe(tbLib "tb_2217_k22_2b_amp4_amp5_hiz")
    when(cv
      ctbNote(cv -6.0 11.5 "STEP-22 TRACK-2 TB11: tb_2217_k22_2b_amp4_amp5_hiz (Restored k20_1c Biases + 100M High-Z CM-Sense)")
      ctbNote(cv -6.0 11.0 "Fixed Typos: AMP4 I=1.5m / 0.95 / 1.65 (was 200u); AMP5 VBN1=0.80 VBN2=0.55 VBP1=1.10 VBP2=1.00 (was swapped!)")
      ctbVdc(cv "V_VDD" -5.5 9.2 "VDD!" "gnd!" "1.800")
      ctbVdc(cv "V_P"   -4.0 9.2 "P!"   "gnd!" "1.800")
      ctbVdc(cv "V_G"   -2.5 9.2 "G!"   "gnd!" "0")

      ctbNote(cv -5.5 7.5 "=== ROW 1: AMP4 (S/H Preamp, IBNI=1.5m, VBNI1=0.95V, VBNI2=1.65V, CL=1.0pF -> +12.6 dB) ===")
      ctbIdc(cv "I_A4_IB" -5.5 5.8 "VDD!"   "A4_IB"  "1.5m")
      ctbVdc(cv "V_A4_B1" -4.0 5.8 "A4_B1"  "gnd!"   "0.950")
      ctbVdc(cv "V_A4_B2" -2.5 5.8 "A4_B2"  "gnd!"   "1.650")
      ctbVdc(cv "V_A4_EB" -1.0 5.8 "A4_EB"  "gnd!"   "0")
      ctbVdc(cv "V_A4_IP"  0.5 5.8 "A4_VIP" "gnd!"   "0.900" "0.5")
      ctbVdc(cv "V_A4_IN"  2.0 5.8 "A4_VIN" "gnd!"   "0.900" "-0.5")
      xa4 = ctbPlace(cv dut2217 "AMP4" "X_AMP4" 5.0 4.8 "R0")
      when(xa4
        ctbWirePairs(cv xa4 list(
          list("IBNI" "A4_IB") list("VBNI1" "A4_B1") list("VBNI2" "A4_B2")
          list("VI_N" "A4_VIN") list("VI_P" "A4_VIP")
          list("VO_N" "A4_VON") list("VO_P" "A4_VOP") list("_EN" "A4_EB"))))
      ctbCap(cv "C_A4_P" 9.5 6.0 "A4_VOP" "gnd!" "1.0p")
      ctbCap(cv "C_A4_N" 9.5 4.5 "A4_VON" "gnd!" "1.0p")

      ctbNote(cv -5.5 3.0 "=== ROW 2: AMP5 (S/H Main OTA, 0.80/0.55/1.10/1.00V + DC-Closed/AC-Open L=1G/C=100 -> 78.9 dB / PM 64 deg / 0 SOA) ===")
      ctbVdc(cv "V_A5_BN1" -5.5 1.2 "A5_BN1"  "gnd!" "0.800")
      ctbVdc(cv "V_A5_BN2" -4.0 1.2 "A5_BN2"  "gnd!" "0.550")
      ctbVdc(cv "V_A5_BP1" -2.5 1.2 "A5_BP1"  "gnd!" "1.100")
      ctbVdc(cv "V_A5_BP2" -1.0 1.2 "A5_BP2"  "gnd!" "1.000")
      ctbVdc(cv "V_A5_VIN"  0.5 1.2 "A5_VREF" "gnd!" "0.900")
      ctbVdc(cv "V_A5_IP"   0.5 -2.5 "A5_VIP_AC" "gnd!" "0.900" "0.5")
      ctbVdc(cv "V_A5_IN"   0.5 -4.5 "A5_VIN_AC" "gnd!" "0.900" "-0.5")
      ctbCap(cv "C_A5_ACP"  2.5 -2.5 "A5_VIP_AC" "A5_VIP" "100" "R90")
      ctbCap(cv "C_A5_ACN"  2.5 -4.5 "A5_VIN_AC" "A5_VIN" "100" "R90")
      ctbInd(cv "L_A5_FBP"  4.5 -2.5 "A5_VON" "A5_VIP" "1G" "R90")
      ctbInd(cv "L_A5_FBN"  4.5 -4.5 "A5_VOP" "A5_VIN" "1G" "R90")
      ctbVdc(cv "V_A5_NOM" -4.0 -1.2 "A5_NOM" "gnd!" "0.650")
      ctbVdc(cv "V_A5_VCM" -2.5 -1.2 "A5_VCM" "gnd!" "0.900")
      xa5 = ctbPlace(cv dut2217 "AMP5" "X_AMP5" 5.0 -0.5 "R0")
      when(xa5
        ctbWirePairs(cv xa5 list(
          list("VBNI1" "A5_BN1") list("VBNI2" "A5_BN2") list("VBPI1" "A5_BP1") list("VBPI2" "A5_BP2")
          list("VCMFB" "A5_CMFB") list("VI_N" "A5_VIN") list("VI_P" "A5_VIP")
          list("VO_N" "A5_VON") list("VO_P" "A5_VOP") list("V_IN" "A5_VREF"))))
      ctbCap(cv  "C_A5_P"  9.5  1.2 "A5_VOP" "gnd!" "4.0p")
      ctbCap(cv  "C_A5_N"  9.5 -0.6 "A5_VON" "gnd!" "4.0p")
      ctbRes(cv  "R_A5_CP" 11.5  1.2 "A5_VOP" "A5_CMS" "100M" "R90")
      ctbRes(cv  "R_A5_CN" 11.5 -0.2 "A5_VON" "A5_CMS" "100M" "R90")
      ctbVcvs(cv "E_A5_CM" 14.0  0.4 "A5_CMD" "A5_NOM" "A5_CMS" "A5_VCM" "40.0")
      ctbInd(cv  "L_A5_CM" 16.5  0.6 "A5_CMD" "A5_CMFB" "1G" "R90")
      ctbCap(cv  "C_A5_CM" 18.5 -0.2 "A5_CMFB" "gnd!" "10u")

      ctbFinishSch(cv tbLib "tb_2217_k22_2b_amp4_amp5_hiz")))
  t)

;; ============================================================================
;; 7. Top-Level Driver (Refuses Golden/DUT Libraries!)
;; ============================================================================

let(( tbLib tbPath vaDir dut2255 dut2217 dry libObj blocked )
  tbLib   = getShellEnvVar("CADENCE_TB_LIB")
  tbPath  = getShellEnvVar("CADENCE_TB_PATH")
  vaDir   = getShellEnvVar("CADENCE_VA_DIR")
  dut2255 = getShellEnvVar("DUT_2255_LIB")
  dut2217 = getShellEnvVar("DUT_2217_LIB")
  dry     = getShellEnvVar("DRY_RUN")
  unless(tbLib   tbLib   = "mypipe_tb_sch")
  unless(tbPath  tbPath  = strcat("/mnt/data/anqi/aq_pipeline/mypipe/" tbLib))
  unless(vaDir   vaDir   = "./cadence_tb/veriloga")
  unless(dut2255 dut2255 = "mypipe2255_v1")
  unless(dut2217 dut2217 = "mypipe2217_b1")
  unless(dry     dry     = "1")

  blocked = list("mypipe2255" "mypipe2255_v1" "mypipe2255_ALIB" "mypipe2255_DLIB"
                 "mypipe2217" "mypipe2217_b1" "mypipe2217_ALIB" "mypipe2217_DLIB"
                 "LTC2255" "LTC2217" "1830an18ba" "analogLib" "basic")

  printf("\n=== tb_build_cadence_tb_oa.il (Step-22) lib=%s path=%s vaDir=%s DRY_RUN=%s ===\n"
         tbLib tbPath vaDir dry)

  if( member(tbLib blocked) then
    printf("ERROR: REFUSING to write testbenches into protected DUT/golden library %s!\n" tbLib)
  else
    if( equal(dry "1") then
      progn(
        printf("[DRY_RUN=1] Would create/update OA testbench library %s at %s:\n" tbLib tbPath)
        printf("  - 6 Verilog-A cells (veriloga + symbol + CDF)\n")
        printf("  - 5 Spectre stop-view symbols + CDF (SAR11_V9, BANBA_V9, CLK_GEN_V4, PELGROM_VOS_UNIT, ctb_node_tap)\n")
        printf("  - 3 Hierarchical descendable schematics (PKG_RAIL_180, LTC2255_FIG9_REF_BYP, BYPASS_R18_2_180)\n")
        printf("  - 11 Visual OA schematic testbenches (7x 2255 + 4x 2217)\n")
        printf("  Zero OA writes performed in DRY_RUN=1.\n"))
    else
      progn(
        unless(isDir(tbPath) createDir(tbPath))
        libObj = ddGetObj(tbLib)
        unless(libObj
          errset(ddCreateLib(tbPath tbLib) nil)
          libObj = ddGetObj(tbLib))
        if( libObj then
          progn(
            printf("[CTB] Opened/created OA library %s (%s)\n" tbLib tbPath)

            ;; [A] Import all 6 Verilog-A cells
            ctbImportVerilogACell(tbLib tbPath vaDir "va_clk_stim_v4"
              nil
              list(list("clk" "output") list("clk_b" "output") list("clk1" "output") list("clk1_b" "output")
                   list("clk2" "output") list("clk2_b" "output") list("rz" "output") list("win_rst" "output")
                   list("inp" "output") list("inn" "output"))
              list(list("gnd" "inputOutput"))
              list(list("fs" "string" "10.88e6" "Sampling freq") list("vdd" "string" "1.8" "VDD")
                   list("vcm" "string" "0.9" "VCM") list("clk_mode" "string" "1" "Clock mode")
                   list("v_amp" "string" "0.44" "Diff amplitude") list("fin" "string" "4.8025e6" "Input freq")
                   list("tr" "string" "80p" "Rise/fall") list("rz_init_cyc" "string" "2" "RZ cycles")
                   list("stim_mode" "string" "0" "Stimulus mode"))
              list("clk" "clk_b" "clk1" "clk1_b" "clk2" "clk2_b" "rz" "win_rst" "inp" "inn" "gnd"))

            ctbImportVerilogACell(tbLib tbPath vaDir "va_sar11_backend_v3"
              list(list("clk_amp" "input") list("vop" "inputOutput") list("von" "inputOutput")
                   list("d3" "input") list("d2" "input") list("d1" "input") list("d0" "input"))
              nil
              list(list("gnd" "inputOutput"))
              list(list("out_file" "string" "hybrid14.csv" "CSV path") list("vfs_diff" "string" "1.0" "VFS diff")
                   list("c_load_se" "string" "1.25p" "Load C") list("sigma_v" "string" "57.5u" "Noise sigma")
                   list("s1_gain" "string" "4.0" "Stage1 gain") list("s1_pol" "string" "1.0" "Stage1 polarity")
                   list("v_th" "string" "0.9" "Logic thresh") list("s1_mid" "string" "8" "Mid code")
                   list("skip_first" "string" "48" "Skip samples"))
              list("clk_amp" "vop" "von" "d3" "d2" "d1" "d0" "gnd"))

            ctbImportVerilogACell(tbLib tbPath vaDir "va_xtor_bus_capture_v2"
              list(list("clk_strobe" "input") list("inp" "input") list("inn" "input")
                   list("vres_p" "input") list("vres_n" "input")
                   list("d3" "input") list("d2" "input") list("d1" "input") list("d0" "input")
                   list("done_in" "input") list("aux_in" "input"))
              list(list("b11" "input") list("b10" "input") list("b9" "input") list("b8" "input")
                   list("b7" "input") list("b6" "input") list("b5" "input") list("b4" "input")
                   list("b3" "input") list("b2" "input") list("b1" "input") list("b0" "input"))
              list(list("gnd" "inputOutput"))
              list(list("out_file" "string" "xtor_bus.csv" "CSV path")
                   list("v_th" "string" "0.9" "Logic thresh")
                   list("skip_first" "string" "48" "Skip samples"))
              list("clk_strobe" "inp" "inn" "vres_p" "vres_n" "d3" "d2" "d1" "d0"
                   "b11" "b10" "b9" "b8" "b7" "b6" "b5" "b4" "b3" "b2" "b1" "b0"
                   "done_in" "aux_in" "gnd"))

            ctbImportVerilogACell(tbLib tbPath vaDir "va_adc_capture_v3"
              list(list("clk_strobe" "input") list("inp" "input") list("inn" "input")
                   list("vres_p" "input") list("vres_n" "input")
                   list("d3" "input") list("d2" "input") list("d1" "input") list("d0" "input")
                   list("aux_in" "input"))
              nil
              list(list("gnd" "inputOutput"))
              list(list("out_file" "string" "stage1_cap.csv" "CSV path")
                   list("v_th" "string" "0.9" "Logic thresh")
                   list("trig_dir" "string" "-1" "Trigger dir")
                   list("pair_rise_fall" "string" "1" "Pair rise/fall")
                   list("skip_first" "string" "48" "Skip samples"))
              list("clk_strobe" "inp" "inn" "vres_p" "vres_n" "d3" "d2" "d1" "d0" "aux_in" "gnd"))

            ctbImportVerilogACell(tbLib tbPath vaDir "va_cmfb_ideal_v4"
              list(list("vop" "input") list("von" "input"))
              list(list("vcmfb" "output"))
              list(list("gnd" "inputOutput"))
              list(list("vcm_ref" "string" "0.900" "VCM target") list("v_nom" "string" "0.550" "Nominal VCMFB")
                   list("v_span" "string" "0.450" "Clamp span") list("a_cm" "string" "2.0" "CM gain")
                   list("pol" "string" "1.0" "Polarity") list("f_pole" "string" "5e6" "Pole freq"))
              list("vop" "von" "vcmfb" "gnd"))

            ctbImportVerilogACell(tbLib tbPath vaDir "va_hrg_piezo_afe_src_v3"
              nil
              list(list("inp" "output") list("inn" "output") list("win_sense" "output"))
              list(list("gnd" "inputOutput"))
              list(list("fs" "string" "10.88e6" "Fs") list("vcm" "string" "0.900" "VCM")
                   list("vdd" "string" "1.800" "VDD") list("f_hrg" "string" "6.8e3" "HRG freq")
                   list("v_drive" "string" "0.450" "Drive V") list("v_sense" "string" "0.050" "Sense V"))
              list("inp" "inn" "win_sense" "gnd"))

            ;; [B] 5 Spectre stop-view symbols + CDF
            ctbBuildSymbolAndCdf(tbLib "SAR11_FULL_180_V9"
              list(list("CLK_SAMP" "input") list("VIN_P" "input") list("VIN_N" "input")
                   list("REFH" "input") list("REFL" "input"))
              list(list("B11" "output") list("B10" "output") list("B9" "output") list("B8" "output")
                   list("B7" "output") list("B6" "output") list("B5" "output") list("B4" "output")
                   list("B3" "output") list("B2" "output") list("B1" "output") list("B0" "output")
                   list("DONE_OUT" "output"))
              list(list("VDD2!" "inputOutput") list("VDD1!" "inputOutput") list("GND1!" "inputOutput"))
              "SAR11_V9 (C_done+3xDLY)"
              nil
              list("CLK_SAMP" "VIN_P" "VIN_N" "REFH" "REFL"
                   "B11" "B10" "B9" "B8" "B7" "B6" "B5" "B4" "B3" "B2" "B1" "B0"
                   "DONE_OUT" "VDD2!" "VDD1!" "GND1!")
              t)

            ctbBuildSymbolAndCdf(tbLib "BANBA_SUB1V_REF_180_V9"
              list(list("EN" "input"))
              list(list("VCM" "output") list("REFH" "output") list("REFL" "output"))
              list(list("VDD2!" "inputOutput") list("GND1!" "inputOutput"))
              "BANBA_V9_REF"
              list(list("r_ctat_l" "string" "37.340u" "CTAT R len")
                   list("r_tap_k"  "string" "0.91583" "Tap ratio"))
              list("EN" "VCM" "REFH" "REFL" "VDD2!" "GND1!")
              t)

            ctbBuildSymbolAndCdf(tbLib "CLK_GEN_NONOV_180_V4"
              list(list("CLK_IN" "input") list("RST_N" "input"))
              list(list("CLK" "output") list("_CLK" "output") list("CLK1" "output") list("_CLK1" "output")
                   list("CLK2" "output") list("_CLK2" "output") list("RZ" "output"))
              list(list("VDD1!" "inputOutput") list("GND1!" "inputOutput"))
              "CLK_GEN_V4"
              nil
              list("CLK_IN" "RST_N" "CLK" "_CLK" "CLK1" "_CLK1" "CLK2" "_CLK2" "RZ" "VDD1!" "GND1!")
              t)

            ctbBuildSymbolAndCdf(tbLib "PELGROM_VOS_UNIT"
              list(list("N" "inputOutput"))
              list(list("P" "inputOutput"))
              nil
              "PELGROM_VOS (sigma=[@sigma])"
              list(list("sigma" "string" "1m" "Pelgrom 1-sigma Vos (V)"))
              list("P" "N")
              t)

            ctbBuildSymbolAndCdf(tbLib "ctb_node_tap"
              list(list("TAP" "inputOutput"))
              nil
              nil
              "TAP: [@tapTarget]"
              list(list("tapTarget" "string" "X_DUT.net" "Internal node tapped by ctb_tap_*.scs"))
              list("TAP")
              t)

            ;; [C] 3 Real Descendable Hierarchical Schematic + Symbol Blocks
            ctbBuildHierarchicalBlocks(tbLib)

            ;; [D] 11 Complete Visually-Wired OA Schematic Testbenches
            ctbBuild2255Testbenches(tbLib dut2255)
            ctbBuild2217Testbenches(tbLib dut2217)

            printf("[CTB-SUMMARY] Library %s ready: 6 VA + 5 SubcktSym + 3 HierSch + 11 Visual TB Schematics.\n" tbLib))
        else
          printf("ERROR: Failed to create/open OA library %s at %s!\n" tbLib tbPath)))))
  printf("BUILD_CADENCE_TB_DONE\n"))
exit
