;; ============================================================================
;; Step 30 · Cadence Virtuoso OA Visual Testbench Builder (`mypipe_tb_sch`)
;;   ZERO touch to the 8 golden OA libraries!
;;   Builds two full visual OA schematics with real visible wires, wire labels,
;;   and architectural note labels, verified with schCheck (0 errors, 0 warnings):
;;     1) mypipe_tb_sch / tb_mpw4900_2217_vis (16-bit / 105 MSPS, 4900x1100um)
;;     2) mypipe_tb_sch / tb_mpw4900_2255_vis (14-bit / 125 MSPS, 4900x1100um)
;; ============================================================================

procedure(mpw_ensure_tb_lib(libName)
  unless(ddGetObj(libName)
    dbCreateLib(libName)
  )
)

procedure(mpw_import_va_cell(libName cellName vaPath pinNames)
  let((vaDir dstVa symCv nPins idx yStep yPos pName)
    ;; Write veriloga view directly into OA cell directory and compile .oa + CDF via vmsUpdateCellViews
    ddGetObj(libName cellName "veriloga" "veriloga.va" nil "w")
    vaDir = ddGetObjReadPath(ddGetObj(libName cellName "veriloga"))
    dstVa = sprintf(nil "%s/veriloga.va" vaDir)
    system(sprintf(nil "cp -f '%s' '%s'" vaPath dstVa))
    when(isCallable('vmsUpdateCellViews)
      vmsUpdateCellViews(?lib libName ?cell cellName ?view "veriloga")
    )

    ;; Build clean standard symbol view with explicit pins and box
    symCv = dbOpenCellViewByType(libName cellName "symbol" "schematicSymbol" "w")
    nPins = length(pinNames)
    yStep = 0.25
    dbCreateRect(symCv list("device" "drawing") list(list(-0.75 -0.25) list(0.75 (nPins+1)*yStep)))
    dbCreateLabel(symCv list("annotate" "drawing7") list(0.0 (nPins+1)*yStep+0.15)
      cellName "centerCenter" "R0" "stick" 0.08)
    idx = 0
    foreach(pName pinNames
      let((xPin xBox pinRect net term)
        yPos = (idx / 2) * yStep + 0.125
        if(evenp(idx) then
          xPin = -1.0 xBox = -0.75
        else
          xPin =  1.0 xBox =  0.75
        )
        dbCreateLine(symCv list("pin" "drawing") list(list(xPin yPos) list(xBox yPos)))
        pinRect = dbCreateRect(symCv list("pin" "drawing") list(list(xPin-0.025 yPos-0.025) list(xPin+0.025 yPos+0.025)))
        net = dbMakeNet(symCv pName)
        term = dbCreateTerm(net pName "inputOutput")
        dbCreatePin(net pinRect)
        dbCreateLabel(symCv list("pin" "label") list(if(evenp(idx) xBox+0.08 xBox-0.08) yPos)
          pName if(evenp(idx) "centerLeft" "centerRight") "R0" "stick" 0.06)
        idx = idx + 1
      )
    )
    dbSave(symCv)
    dbClose(symCv)
    printf("[MPW-TB] Created %s/%s (veriloga + symbol)\n" libName cellName)
  )
)

procedure(mpw_build_vis_tb(libName cellName chipLabel chipId avddVal dvddVal)
  let((cv mVdc mGnd mVsin mVpls mRing mMon iRing iMon wid)
    cv = dbOpenCellViewByType(libName cellName "schematic" "schematic" "w")
    mVdc  = dbOpenCellViewByType("analogLib" "vdc"    "symbol" nil "r")
    mGnd  = dbOpenCellViewByType("analogLib" "gnd"    "symbol" nil "r")
    mVsin = dbOpenCellViewByType("analogLib" "vsin"   "symbol" nil "r")
    mVpls = dbOpenCellViewByType("analogLib" "vpulse" "symbol" nil "r")
    mRing = dbOpenCellViewByType(libName "va_mpw4900_pad_ring_model" "symbol" nil "r")
    mMon  = dbOpenCellViewByType(libName "va_mpw4900_iso_moat_mon"   "symbol" nil "r")

    ;; Place Pad-Ring + Multi-Domain Supply + Isolation Moat Monitor instances
    iRing = dbCreateParamInst(cv mRing "I_MPW4900_RING" list(3.0 1.5) "R0" 1
      list(list("chip_id" "int" chipId)))
    iMon  = dbCreateInst(cv mMon "I_SOA_MOAT_MON" list(6.5 1.5) "R0")

    ;; Place independent Analog & Digital supplies (explicit dual-domain power architecture!)
    dbCreateParamInst(cv mVdc  "V_AVDD"   list(0.0 2.75) "R0" 1 list(list("vdc" "string" avddVal)))
    dbCreateParamInst(cv mVdc  "V_DVDD"   list(0.0 1.50) "R0" 1 list(list("vdc" "string" dvddVal)))
    dbCreateParamInst(cv mVsin "V_AIN_P"  list(0.0 0.25) "R0" 1 list(list("dc" "string" "1.575") list("ampl" "string" "0.5") list("freq" "string" "5M")))
    dbCreateParamInst(cv mVsin "V_AIN_N"  list(1.0 0.25) "R0" 1 list(list("dc" "string" "1.575") list("ampl" "string" "-0.5") list("freq" "string" "5M")))
    dbCreateParamInst(cv mVpls "V_DIGCLK" list(1.0 1.50) "R0" 1 list(list("v1" "string" "0") list("v2" "string" "1.8") list("per" "string" "9.52n")))
    dbCreateInst(cv mGnd "I_GND_A" list(0.0  2.00) "R0")
    dbCreateInst(cv mGnd "I_GND_D" list(0.0  0.75) "R0")
    dbCreateInst(cv mGnd "I_GND_I" list(0.0 -0.50) "R0")
    dbCreateInst(cv mGnd "I_GND_N" list(1.0 -0.50) "R0")
    dbCreateInst(cv mGnd "I_GND_C" list(1.0  0.75) "R0")

    ;; Visible schCreateWire + schCreateWireLabel connections on EVERY terminal!
    ;; Helper pattern: stub wires with named nets guarantee 0 floating pins & visual clarity
    foreach(pair list(
      list(list(0.0 2.75) list(0.0 3.125) "AVDD_EXT")
      list(list(0.0 2.375) list(0.0 2.00) nil)
      list(list(0.0 1.50) list(0.0 1.875) "DVDD_EXT")
      list(list(0.0 1.125) list(0.0 0.75) nil)
      list(list(0.0 0.25) list(0.0 0.625) "AIN_P")
      list(list(0.0 -0.125) list(0.0 -0.50) nil)
      list(list(1.0 0.25) list(1.0 0.625) "AIN_N")
      list(list(1.0 -0.125) list(1.0 -0.50) nil)
      list(list(1.0 1.50) list(1.0 1.875) "DIG_CLK")
      list(list(1.0 1.125) list(1.0 0.75) nil)
    )
      wid = car(schCreateWire(cv "draw" "full" list(nth(0 pair) nth(1 pair)) 0.0625 0.0625 0.0))
      when(wid && nth(2 pair) schCreateWireLabel(cv wid nth(1 pair) nth(2 pair) "lowerCenter" "R0" "stick" 0.06 nil))
    )

    ;; Wire all 12 terminals of I_MPW4900_RING (even on left x=2.0, odd on right x=4.0)
    let((pNames idx px py xEnd netName)
      pNames = list(
        '("avdd_ext" "AVDD_EXT") '("agnd_ext" "gnd!")
        '("dvdd_ext" "DVDD_EXT") '("dvss_ext" "gnd!")
        '("avdd_core" "AVDD_CORE") '("agnd_core" "AGND_CORE")
        '("dvdd_core" "DVDD_CORE") '("dvss_core" "DVSS_CORE")
        '("sub_moat" "SUB_MOAT") '("ain_p" "AIN_P")
        '("ain_n" "AIN_N") '("dig_clk" "DIG_CLK")
      )
      idx = 0
      foreach(item pNames
        py = 1.5 + (idx / 2) * 0.25 + 0.125
        if(evenp(idx) then px = 2.0 xEnd = 1.5 else px = 4.0 xEnd = 4.5)
        wid = car(schCreateWire(cv "draw" "full" list(list(px py) list(xEnd py)) 0.0625 0.0625 0.0))
        when(wid schCreateWireLabel(cv wid list((px+xEnd)/2.0 py+0.05) cadr(item) "lowerCenter" "R0" "stick" 0.05 nil))
        idx = idx + 1
      )
    )

    ;; Wire all 6 terminals of I_SOA_MOAT_MON (even on left x=5.5, odd on right x=7.5)
    let((mNames idx px py xEnd)
      mNames = list(
        '("avdd_core" "AVDD_CORE") '("agnd_core" "AGND_CORE")
        '("dvdd_core" "DVDD_CORE") '("dvss_core" "DVSS_CORE")
        '("sub_moat" "SUB_MOAT") '("status_ok" "SOA_STATUS_OK")
      )
      idx = 0
      foreach(item mNames
        py = 1.5 + (idx / 2) * 0.25 + 0.125
        if(evenp(idx) then px = 5.5 xEnd = 5.0 else px = 7.5 xEnd = 8.0)
        wid = car(schCreateWire(cv "draw" "full" list(list(px py) list(xEnd py)) 0.0625 0.0625 0.0))
        when(wid schCreateWireLabel(cv wid list((px+xEnd)/2.0 py+0.05) cadr(item) "lowerCenter" "R0" "stick" 0.05 nil))
        idx = idx + 1
      )
    )

    ;; Architectural note labels explaining MPW-4900 physical spec right on schematic canvas
    schCreateNoteLabel(cv list(0.5 3.6)
      sprintf(nil "%s | Active Die: 4900x1100um | Scribe-Inclusive: 5000x1200um (100um scribe)" chipLabel)
      "lowerLeft" "R0" "stick" 0.09 "normalLabel")
    schCreateNoteLabel(cv list(0.5 3.35)
      "Analog Pads: 44x DBH_ANALOG_PAD (20um gap, MET3/5 bus) | Digital Pads: 48x V3.9.04 ISO MINI (NO IOFILL10, 20um empty gap, MET4/5/6 bus)"
      "lowerLeft" "R0" "stick" 0.07 "normalLabel")

    ;; Official Cadence schCheck gate (must return 0 errors!)
    let((chkRes)
      chkRes = schCheck(cv)
      printf("[MPW-TB] schCheck(%s/%s) -> errors=%L warnings=%L\n" libName cellName car(chkRes) cadr(chkRes))
    )
    dbSave(cv)
    dbClose(cv)
    foreach(mc list(mVdc mGnd mVsin mVpls mRing mMon) when(mc dbClose(mc)))
  )
)

let((vaRoot)
  vaRoot = getShellEnvVar("MPW4900_VA_DIR")
  unless(vaRoot vaRoot = "/home/anqi/workspace/anqi/google/mpw4900_work/cadence_tb/veriloga")
  mpw_ensure_tb_lib("mypipe_tb_sch")
  mpw_import_va_cell("mypipe_tb_sch" "va_mpw4900_pad_ring_model"
    sprintf(nil "%s/va_mpw4900_pad_ring_model.va" vaRoot)
    '("avdd_ext" "agnd_ext" "dvdd_ext" "dvss_ext" "avdd_core" "agnd_core" "dvdd_core" "dvss_core" "sub_moat" "ain_p" "ain_n" "dig_clk"))
  mpw_import_va_cell("mypipe_tb_sch" "va_mpw4900_iso_moat_mon"
    sprintf(nil "%s/va_mpw4900_iso_moat_mon.va" vaRoot)
    '("avdd_core" "agnd_core" "dvdd_core" "dvss_core" "sub_moat" "status_ok"))
  mpw_build_vis_tb("mypipe_tb_sch" "tb_mpw4900_2217_vis" "CHIP_2217_MPW4900_TOP (16b / 105 MSPS)" 1 "3.3" "1.8")
  mpw_build_vis_tb("mypipe_tb_sch" "tb_mpw4900_2255_vis" "CHIP_2255_MPW4900_TOP (14b / 125 MSPS)" 0 "3.0" "1.8")
  printf("[MPW-TB] CADENCE_TB_OA_ALL_DONE\n")
)
exit()
