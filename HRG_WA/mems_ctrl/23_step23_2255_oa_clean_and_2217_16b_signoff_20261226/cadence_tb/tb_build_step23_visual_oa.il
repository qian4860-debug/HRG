
; Step-23 Visual Cadence OA Signoff Testbench Builder (mypipe_tb_sch)
; Zero golden-lib edits; builds Top_Signoff symbol (2255), 2 VA observer symbols+CDF, and 6 visual OA TB schematics.
procedure(s23TbSnap(x) round(x * 16.0) / 16.0)

procedure(s23TbWireTerm(cv inst termName netName)
  let((mTerm pinFig bBox cx cy pt x0 y0 ibox icx icy dx dy x1 y1 w)
    mTerm = dbFindTermByName(inst~>master termName)
    when(mTerm && mTerm~>pins
      pinFig = car(mTerm~>pins)~>fig
      bBox = pinFig~>bBox
      cx = (caar(bBox) + caadr(bBox)) / 2.0
      cy = (cadar(bBox) + cadadr(bBox)) / 2.0
      pt = dbTransformPoint(list(cx cy) inst~>transform)
      x0 = car(pt)
      y0 = cadr(pt)
      ibox = inst~>bBox
      icx = (caar(ibox) + caadr(ibox)) / 2.0
      icy = (cadar(ibox) + cadadr(ibox)) / 2.0
      dx = x0 - icx
      dy = y0 - icy
      if(abs(dx) >= abs(dy) then
        if(dx >= 0.0 then x1 = s23TbSnap(x0 + 0.25) else x1 = s23TbSnap(x0 - 0.25))
        y1 = y0
      else
        x1 = x0
        if(dy >= 0.0 then y1 = s23TbSnap(y0 + 0.25) else y1 = s23TbSnap(y0 - 0.25))
      )
      w = schCreateWire(cv "draw" "full" list(list(x0 y0) list(x1 y1)) 0.0625 0.0625 0.0)
      when(w
        schCreateWireLabel(cv car(w) list((x0+x1)/2.0 (y0+y1)/2.0) netName "centerCenter" "R0" "stick" 0.05 nil)
      )
    )
  )
)

procedure(s23TbMakeSym(libName cellName pinList)
  let((cv symPin nLeft nRight h i pName px py x0 x1 y0 y1)
    cv = dbOpenCellViewByType(libName cellName "symbol" "schematicSymbol" "w")
    symPin = dbOpenCellViewByType("basic" "sympin" "symbol" nil "r")
    nLeft = (length(pinList) + 1) / 2
    nRight = length(pinList) - nLeft
    h = max(nLeft nRight) * 0.375 + 0.5
    when(h < 0.75 h = 0.75)
    x0 = 0.0 x1 = 2.5 y0 = 0.0 y1 = h
    schCreateSymbolShape(cv "rectangle" "outline" list(list(x0 y0) list(x1 y1)))
    schCreateSymbolLabel(cv list(1.25 y1+0.15) "instance label" "[@instanceName]" "lowerCenter" "R0" "stick" 0.0625 "normalLabel")
    schCreateSymbolLabel(cv list(1.25 y0-0.15) "logical label" cellName "upperCenter" "R0" "stick" 0.0625 "normalLabel")
    i = 0
    foreach(pName pinList
      if(i < nLeft then
        px = x0 - 0.25
        py = s23TbSnap(y1 - 0.25 - i * 0.375)
        schCreateSymbolShape(cv "line" "solid" list(list(px py) list(x0 py)))
        schCreateSymbolPin(cv symPin pName "inputOutput" list(px py) "R0")
        schCreateSymbolLabel(cv list(x0+0.0625 py) "pin label" pName "centerLeft" "R0" "stick" 0.05 "normalLabel")
      else
        px = x1 + 0.25
        py = s23TbSnap(y1 - 0.25 - (i - nLeft) * 0.375)
        schCreateSymbolShape(cv "line" "solid" list(list(x1 py) list(px py)))
        schCreateSymbolPin(cv symPin pName "inputOutput" list(px py) "R0")
        schCreateSymbolLabel(cv list(x1-0.0625 py) "pin label" pName "centerRight" "R0" "stick" 0.05 "normalLabel")
      )
      i = i + 1
    )
    dbSave(cv)
    dbClose(cv)
    dbClose(symPin)
  )
)

procedure(s23TbSetVaCdf(libName cellName termList paramDefs)
  let((dd cdf)
    dd = ddGetObj(libName cellName)
    cdf = cdfGetBaseCellCDF(dd)
    when(!cdf cdf = cdfCreateBaseCellCDF(dd))
    ; clear existing params safely? update or create
    foreach(pd paramDefs
      let((pnm pval p)
        pnm = car(pd) pval = cadr(pd)
        p = cdfFindParamByName(cdf pnm)
        if(p then
          p~>defValue = pval
        else
          cdfCreateParam(cdf ?name pnm ?type "string" ?defValue pval ?prompt pnm ?parseAsNumber "no" ?parseAsCEL "yes")
        )
      )
    )
    cdf~>simInfo = list(nil
      'spectre list(nil
        'modelParamExprList nil
        'optParamExprList nil
        'otherParameters nil
        'instParameters mapcar('car paramDefs)
        'termOrder termList
        'componentName cellName
        'netlistProcedure nil
      )
    )
    cdfSaveCDF(cdf)
  )
)

; Helpers to place analogLib primitives with real wires
procedure(s23PlaceVdc(cv name netP netM dcVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "vdc" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "vdc" "string" dcVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceVsin(cv name netP netM dcVal ampVal freqVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "vsin" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "vdc" "string" dcVal)
    dbReplaceProp(inst "ampl" "string" ampVal)
    dbReplaceProp(inst "freq" "string" freqVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceVpulse(cv name netP netM v0 v1 tr tf pw per x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "vpulse" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "v1" "string" v0)
    dbReplaceProp(inst "v2" "string" v1)
    dbReplaceProp(inst "tr" "string" tr)
    dbReplaceProp(inst "tf" "string" tf)
    dbReplaceProp(inst "pw" "string" pw)
    dbReplaceProp(inst "per" "string" per)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceIdc(cv name netP netM dcVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "idc" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "idc" "string" dcVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceRes(cv name netP netM rVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "res" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "r" "string" rVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceCap(cv name netP netM cVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "cap" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "c" "string" cVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceInd(cv name netP netM lVal x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "ind" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    dbReplaceProp(inst "l" "string" lVal)
    s23TbWireTerm(cv inst "PLUS" netP)
    s23TbWireTerm(cv inst "MINUS" netM)
    dbClose(m)
  )
)
procedure(s23PlaceGnd(cv name x y)
  let((m inst)
    m = dbOpenCellViewByType("analogLib" "gnd" "symbol" nil "r")
    inst = dbCreateInst(cv m name list(x y) "R0")
    s23TbWireTerm(cv inst "gnd!" "gnd!")
    dbClose(m)
  )
)

; === STEP A: Build missing Top_Signoff symbol in mypipe2255_v1 + 2 VA observer symbols+CDF in mypipe_tb_sch ===
let((cv2255 t2255 va2255Terms va2217Terms)
  cv2255 = dbOpenCellViewByType("mypipe2255_v1" "Top_Signoff" "schematic" nil "r")
  t2255 = mapcar(lambda((tm) tm~>name) cv2255~>terminals)
  dbClose(cv2255)
  s23TbMakeSym("mypipe2255_v1" "Top_Signoff" t2255)
  printf("CREATED SYMBOL mypipe2255_v1/Top_Signoff (%d pins)\n" length(t2255))

  va2255Terms = list("clk1" "ain_p" "ain_n" "vres_p" "vres_n" "d13" "d12" "d11" "d10" "b11" "b10" "b9" "b8" "b7" "b6" "b5" "b4" "b3" "b2" "b1" "b0" "done" "aux_node" "gnd")
  s23TbMakeSym("mypipe_tb_sch" "va_xtor_bus_capture_v2" va2255Terms)
  s23TbSetVaCdf("mypipe_tb_sch" "va_xtor_bus_capture_v2" va2255Terms list(list("out_file" "\"adc2255_tb.csv\"") list("v_th" "0.900") list("skip_first" "24")))
  printf("CREATED VA SYMBOL+CDF mypipe_tb_sch/va_xtor_bus_capture_v2\n")

  va2217Terms = list("clk_s" "pre_rst" "ainp" "ainn" "s1p" "s1n" "t1" "t2" "t3" "t4" "t5" "t6" "t7" "t8" "t9" "t10" "t11" "t12" "t13" "t14" "t15" "b13" "b12" "b11" "b10" "b9" "b8" "b7" "b6" "b5" "b4" "b3" "b2" "b1" "b0" "done_in" "gnd")
  s23TbMakeSym("mypipe_tb_sch" "va_2217_bus_capture_v2" va2217Terms)
  s23TbSetVaCdf("mypipe_tb_sch" "va_2217_bus_capture_v2" va2217Terms list(list("out_file" "\"adc2217_tb.csv\"") list("t_start" "600e-9")))
  printf("CREATED VA SYMBOL+CDF mypipe_tb_sch/va_2217_bus_capture_v2\n")
)

; === STEP B: Build 3 Visual OA Testbenches for mypipe2255_v1/Top_Signoff ===
procedure(s23Build2255Tb(cellName mode noteTxt)
  let((cv mDut dut mObs obs tlist chk)
    cv = dbOpenCellViewByType("mypipe_tb_sch" cellName "schematic" "schematic" "w")
    schCreateNoteLabel(cv list(0.0 16.0) noteTxt "lowerLeft" "R0" "stick" 0.125 "normalLabel")
    s23PlaceGnd(cv "I_GND" -8.0 -10.0)
    ; Power supplies (1.8V analog/digital/P!)
    if(mode == "qfn32" then
      s23PlaceVdc(cv "V_VDD2_EXT" "VDD2_EXT" "gnd!" "1.8" -8.0 10.0)
      s23PlaceInd(cv "L_BOND_V2"  "VDD2_EXT" "VDD2_MID" "0.125n" -6.0 10.0)
      s23PlaceRes(cv "R_BOND_V2"  "VDD2_MID" "VDD2!" "0.025" -4.0 10.0)
      s23PlaceCap(cv "C_DEC_V2"   "VDD2!" "GND1!" "10n" -2.0 10.0)
      s23PlaceVdc(cv "V_VDD1_EXT" "VDD1_EXT" "gnd!" "1.8" -8.0 7.5)
      s23PlaceInd(cv "L_BOND_V1"  "VDD1_EXT" "VDD1_MID" "0.125n" -6.0 7.5)
      s23PlaceRes(cv "R_BOND_V1"  "VDD1_MID" "VDD1!" "0.025" -4.0 7.5)
      s23PlaceCap(cv "C_DEC_V1"   "VDD1!" "GND1!" "10n" -2.0 7.5)
      s23PlaceVdc(cv "V_P_EXT"    "P!" "gnd!" "1.8" -8.0 5.0)
      s23PlaceVdc(cv "V_GND1"     "GND1!" "gnd!" "0" -6.0 5.0)
      s23PlaceVdc(cv "V_G"        "G!" "gnd!" "0" -4.0 5.0)
    else
      s23PlaceVdc(cv "V_VDD2" "VDD2!" "gnd!" "1.8" -8.0 10.0)
      s23PlaceVdc(cv "V_VDD1" "VDD1!" "gnd!" "1.8" -6.0 10.0)
      s23PlaceVdc(cv "V_P"    "P!"    "gnd!" "1.8" -4.0 10.0)
      s23PlaceVdc(cv "V_GND1" "GND1!" "gnd!" "0"   -8.0 7.5)
      s23PlaceVdc(cv "V_G"    "G!"    "gnd!" "0"   -6.0 7.5)
    )
    ; Clock & Reset
    s23PlaceVpulse(cv "V_CLK" "CLK_IN" "gnd!" "0" "1.8" "200p" "200p" "45.95588n" "91.91176n" -8.0 2.5)
    s23PlaceVdc(cv "V_RSTN"  "RST_N"  "gnd!" "1.8" -6.0 2.5)
    s23PlaceVdc(cv "V_EN"    "EN"     "gnd!" "1.8" -4.0 2.5)
    s23PlaceVdc(cv "V_EN1"   "EN1"    "gnd!" "1.8" -2.0 2.5)
    s23PlaceVdc(cv "V_REFEN" "REF_EN" "gnd!" "1.8" -8.0 0.0)
    s23PlaceVdc(cv "V_ADJEN" "ADJ_EN" "gnd!" "0"   -6.0 0.0)
    s23PlaceVdc(cv "V_VH5"   "VH5"    "GND1!" "0.9" -4.0 0.0)
    ; Input stimulus
    if(mode == "imd3" then
      s23PlaceVsin(cv "V_AINP1" "AIN_M" "gnd!" "0.9" "0.110" "1.2325M" -8.0 -3.0)
      s23PlaceVsin(cv "V_AINP2" "AIN"   "AIN_M" "0"  "0.110" "1.3175M" -6.0 -3.0)
      s23PlaceVsin(cv "V_AINN1" "_AIN_M" "gnd!" "0.9" "-0.110" "1.2325M" -8.0 -5.5)
      s23PlaceVsin(cv "V_AINN2" "_AIN"  "_AIN_M" "0"  "-0.110" "1.3175M" -6.0 -5.5)
    else
      s23PlaceVsin(cv "V_AINP" "AIN"  "gnd!" "0.9" "0.220"  "1.2325M" -8.0 -3.0)
      s23PlaceVsin(cv "V_AINN" "_AIN" "gnd!" "0.9" "-0.220" "1.2325M" -6.0 -3.0)
    )
    ; Bias currents + ADJ pins
    s23PlaceIdc(cv "I_IREF"  "VDD2!" "IREF"  "12.5u" -4.0 -3.0)
    s23PlaceIdc(cv "I_IREF1" "VDD2!" "IREF1" "18.0u" -2.0 -3.0)
    s23PlaceIdc(cv "I_IREF2" "VDD2!" "IREF2" "32.0u" -4.0 -5.5)
    s23PlaceIdc(cv "I_IREF3" "VDD2!" "IREF3" "10.0u" -2.0 -5.5)
    s23PlaceIdc(cv "I_IB1"   "VDD2!" "IB1"   "15.0u" -8.0 -8.0)
    s23PlaceIdc(cv "I_IB2"   "VDD2!" "IB2"   "15.0u" -6.0 -8.0)
    s23PlaceIdc(cv "I_IB3"   "VDD2!" "IB3"   "15.0u" -4.0 -8.0)
    s23PlaceIdc(cv "I_IB4"   "VDD2!" "IB4"   "15.0u" -2.0 -8.0)
    s23PlaceIdc(cv "I_IB5"   "VDD2!" "IB5"   "15.0u"  0.0 -8.0)
    let((k)
      k = 0
      foreach(ap list("ADJ5" "ADJ6" "ADJ7" "ADJ8" "ADJ9" "ADJ10" "ADJ11" "ADJ12" "ADJ13" "ADJ14" "ADJ15" "ADJ16" "ADJ17")
        s23PlaceVdc(cv strcat("V_" ap) ap "gnd!" "0" 2.0 + k*1.8 -10.0)
        k = k + 1
      )
    )
    ; Instantiate PURE-OA DUT: mypipe2255_v1/Top_Signoff
    mDut = dbOpenCellViewByType("mypipe2255_v1" "Top_Signoff" "symbol" nil "r")
    dut = dbCreateInst(cv mDut "X_DUT_2255" list(4.0 0.0) "R0")
    foreach(tm mDut~>terminals
      s23TbWireTerm(cv dut tm~>name tm~>name)
    )
    dbClose(mDut)
    ; Instantiate Passive VA Bus Observer
    mObs = dbOpenCellViewByType("mypipe_tb_sch" "va_xtor_bus_capture_v2" "symbol" nil "r")
    obs = dbCreateInst(cv mObs "X_OBS_2255" list(12.0 0.0) "R0")
    dbReplaceProp(obs "out_file" "string" strcat("\"" cellName ".csv\""))
    foreach(pr list(
      list("clk1" "CLK1") list("ain_p" "AIN") list("ain_n" "_AIN")
      list("vres_p" "S1_VOP") list("vres_n" "S1_VON")
      list("d13" "D13") list("d12" "D12") list("d11" "D11_A") list("d10" "D10_A")
      list("b11" "B11") list("b10" "B10") list("b9" "B9") list("b8" "B8")
      list("b7" "B7") list("b6" "B6") list("b5" "B5") list("b4" "B4")
      list("b3" "B3") list("b2" "B2") list("b1" "B1") list("b0" "B0")
      list("done" "DONE_OUT") list("aux_node" "RZ") list("gnd" "gnd!")
    )
      s23TbWireTerm(cv obs car(pr) cadr(pr))
    )
    dbClose(mObs)
    chk = schCheck(cv)
    dbSave(cv)
    printf("VISUAL_TB %s schCheck=%L\n" cellName chk)
    dbClose(cv)
  )
)

s23Build2255Tb("tb_2255_oa_clean_core"  "core"  "Step-23 Pure-OA mypipe2255_v1/Top_Signoff Core 1.23MHz 10.88Msps Signoff TB (SINAD=70.82dB / 11.47b / 0 SOA)")
s23Build2255Tb("tb_2255_oa_clean_qfn32" "qfn32" "Step-23 Pure-OA mypipe2255_v1/Top_Signoff QFN-32 4-Bondwire PDN Signoff TB (SINAD=70.94dB / 11.49b / SFDR=81.0dBc / 0 SOA)")
s23Build2255Tb("tb_2255_oa_clean_imd3"  "imd3"  "Step-23 Pure-OA mypipe2255_v1/Top_Signoff Two-Tone IMD3 Signoff TB (1.2325+1.3175MHz -> IMD3=89.82dBc / 0 SOA)")

; === STEP C: Build 3 Visual OA Testbenches for mypipe2217_b1/Top_Signoff ===
procedure(s23Build2217Tb(cellName mode noteTxt)
  let((cv mDut dut mObs obs chk)
    cv = dbOpenCellViewByType("mypipe_tb_sch" cellName "schematic" "schematic" "w")
    schCreateNoteLabel(cv list(0.0 16.0) noteTxt "lowerLeft" "R0" "stick" 0.125 "normalLabel")
    s23PlaceGnd(cv "I_GND" -8.0 -10.0)
    ; Dual-domain supplies (3.3V frontend + 1.8V SAR core)
    s23PlaceVdc(cv "V_VDD33"  "VDD33"  "gnd!" "3.3" -8.0 10.0)
    s23PlaceVdc(cv "V_LVDD18" "LVDD18" "gnd!" "1.8" -6.0 10.0)
    s23PlaceVdc(cv "V_VSS"    "VSS"    "gnd!" "0"   -4.0 10.0)
    if(mode == "shdn" then
      s23PlaceVdc(cv "V_ENB" "ENB"    "gnd!" "3.3" -8.0 7.0)
      s23PlaceVdc(cv "V_CLK" "CLK_IN" "gnd!" "0"   -6.0 7.0)
      s23PlaceVdc(cv "V_AINP" "AINP"  "gnd!" "1.575" -8.0 4.0)
      s23PlaceVdc(cv "V_AINN" "AINN"  "gnd!" "1.575" -6.0 4.0)
    else
      s23PlaceVdc(cv "V_ENB" "ENB" "gnd!" "0" -8.0 7.0)
      s23PlaceVpulse(cv "V_CLK" "CLK_IN" "gnd!" "0" "3.3" "200p" "200p" "19.8n" "40n" -6.0 7.0)
      if(mode == "imd3" then
        s23PlaceVsin(cv "V_AINP1" "AINP_M" "gnd!"  "1.575" "0.30625"  "5.078125M" -8.0 4.0)
        s23PlaceVsin(cv "V_AINP2" "AINP"   "AINP_M" "0"    "0.30625"  "5.859375M" -6.0 4.0)
        s23PlaceVsin(cv "V_AINN1" "AINN_M" "gnd!"  "1.575" "-0.30625" "5.078125M" -8.0 1.5)
        s23PlaceVsin(cv "V_AINN2" "AINN"   "AINN_M" "0"    "-0.30625" "5.859375M" -6.0 1.5)
      else
        s23PlaceVsin(cv "V_AINP" "AINP" "gnd!" "1.575" "0.6125"  "5.078125M" -8.0 4.0)
        s23PlaceVsin(cv "V_AINN" "AINN" "gnd!" "1.575" "-0.6125" "5.078125M" -6.0 4.0)
      )
    )
    ; LTC2217.pdf Page 17 standard external MLCC decoupling (2.2uF diff + 1.0uF to GND, 20 mOhm ESR)
    s23PlaceRes(cv "R_ed3"   "REFH_3V"  "ND3"   "0.020" -8.0 -2.0)
    s23PlaceCap(cv "C_ed3"   "ND3"      "REFL_3V" "2.2u" -6.0 -2.0)
    s23PlaceRes(cv "R_erh3"  "REFH_3V"  "NRH3"  "0.020" -4.0 -2.0)
    s23PlaceCap(cv "C_erh3"  "NRH3"     "VSS"   "1.0u"  -2.0 -2.0)
    s23PlaceRes(cv "R_ecm3"  "VCM_3V"   "NCM3"  "0.020" -8.0 -4.5)
    s23PlaceCap(cv "C_ecm3"  "NCM3"     "VSS"   "1.0u"  -6.0 -4.5)
    s23PlaceRes(cv "R_erl3"  "REFL_3V"  "NRL3"  "0.020" -4.0 -4.5)
    s23PlaceCap(cv "C_erl3"  "NRL3"     "VSS"   "1.0u"  -2.0 -4.5)
    s23PlaceRes(cv "R_ed18"  "REFH_1V8" "ND18"  "0.020" -8.0 -7.0)
    s23PlaceCap(cv "C_ed18"  "ND18"     "REFL_1V8" "2.2u" -6.0 -7.0)
    s23PlaceRes(cv "R_erh18" "REFH_1V8" "NRH18" "0.020" -4.0 -7.0)
    s23PlaceCap(cv "C_erh18" "NRH18"    "VSS"   "1.0u"  -2.0 -7.0)
    s23PlaceRes(cv "R_ecm18" "VCM_1V8"  "NCM18" "0.020" -4.0 -9.5)
    s23PlaceCap(cv "C_ecm18" "NCM18"    "VSS"   "1.0u"  -2.0 -9.5)
    s23PlaceRes(cv "R_erl18" "REFL_1V8" "NRL18" "0.020"  0.0 -9.5)
    s23PlaceCap(cv "C_erl18" "NRL18"    "VSS"   "1.0u"   2.0 -9.5)

    ; Instantiate PURE-OA DUT: mypipe2217_b1/Top_Signoff (47 pins)
    mDut = dbOpenCellViewByType("mypipe2217_b1" "Top_Signoff" "symbol" nil "r")
    dut = dbCreateInst(cv mDut "X_DUT_2217" list(5.0 0.0) "R0")
    foreach(tm mDut~>terminals
      s23TbWireTerm(cv dut tm~>name tm~>name)
    )
    dbClose(mDut)

    ; Instantiate Passive VA 16-bit Bus Observer
    mObs = dbOpenCellViewByType("mypipe_tb_sch" "va_2217_bus_capture_v2" "symbol" nil "r")
    obs = dbCreateInst(cv mObs "X_OBS_2217" list(14.0 0.0) "R0")
    dbReplaceProp(obs "out_file" "string" strcat("\"" cellName ".csv\""))
    foreach(pr list(
      list("clk_s" "CLK_SAR") list("pre_rst" "PRE_RST") list("ainp" "AINP") list("ainn" "AINN")
      list("s1p" "S1_VOP") list("s1n" "S1_VON")
      list("t1" "T1") list("t2" "T2") list("t3" "T3") list("t4" "T4") list("t5" "T5")
      list("t6" "T6") list("t7" "T7") list("t8" "T8") list("t9" "T9") list("t10" "T10")
      list("t11" "T11") list("t12" "T12") list("t13" "T13") list("t14" "T14") list("t15" "T15")
      list("b13" "B13") list("b12" "B12") list("b11" "B11") list("b10" "B10") list("b9" "B9")
      list("b8" "B8") list("b7" "B7") list("b6" "B6") list("b5" "B5") list("b4" "B4")
      list("b3" "B3") list("b2" "B2") list("b1" "B1") list("b0" "B0")
      list("done_in" "DONE_OUT") list("gnd" "VSS")
    )
      s23TbWireTerm(cv obs car(pr) cadr(pr))
    )
    dbClose(mObs)
    chk = schCheck(cv)
    dbSave(cv)
    printf("VISUAL_TB %s schCheck=%L\n" cellName chk)
    dbClose(cv)
  )
)

s23Build2217Tb("tb_2217_oa_clean_5m_16b"   "5m"   "Step-23 Pure-OA mypipe2217_b1/Top_Signoff 16-bit SHA-less 5.08MHz -1dBFS 25Msps Signoff TB (LTC2217.pdf Page-17 2.2uF MLCC)")
s23Build2217Tb("tb_2217_oa_clean_imd3_16b" "imd3" "Step-23 Pure-OA mypipe2217_b1/Top_Signoff 16-bit Two-Tone IMD3 Signoff TB (5.078+5.859MHz, -7dBFS each)")
s23Build2217Tb("tb_2217_oa_clean_shdn_ref" "shdn" "Step-23 Pure-OA mypipe2217_b1/Top_Signoff Shutdown & Dual-Domain Reference TC/Rout Signoff TB")

printf("STEP23_VISUAL_TB_BUILD_DONE\n")
exit()
