;;; tb_fix_2217_k3_2_oa.il -- Turnkey Idempotent Stage K2c-Completion & K3-2 OA Patch for mypipe2217_b1
;;;
;;; Closes the exact OA gap caught by Step-20 Round-21 audit of `log_oa_2217_k2c_step20.txt`:
;;;   - Step-20 BATCH 4 wrote caps=41, res=762, mos_5v=19 into mypipe2217_b1 OA,
;;;     but did NOT yet create `inv_5p0v_s20` / `buf_5p0v_s20` in OA or rebind the 15 3.3V gate instances!
;;;
;;; What this idempotent script does in `FIX_LIB=mypipe2217_b1` (refuses golden libs!):
;;;   [1] Creates `inv_5p0v_s20` (schematic + symbol) by copying `inv_s0_3` from FIX_LIB_DLIB or FIX_LIB,
;;;       upgrading ALL MOSFETs to 5p0v (pch/nch_svt_iso_5p0v, l=500n, fw=w=4.0u/2.0u), and re-tying
;;;       internal power net `P!` -> `VDD!` (3.3V domain!).
;;;   [2] Creates `buf_5p0v_s20` (schematic + symbol) by copying `buf_s0_1` from FIX_LIB_DLIB or FIX_LIB,
;;;       upgrading ALL MOSFETs to 5p0v (l=500n, fw=w=4.0u/2.0u), and re-tying `P!` -> `VDD!`.
;;;   [3] Rebinds ALL 15 3.3V-domain gate instances in `mypipe2217_b1` OA:
;;;       - SH_BIAS   : I306                             -> inv_5p0v_s20 (pin-exact I/ZN!)
;;;       - REGULATOR : I177                             -> inv_5p0v_s20 (pin-exact I/ZN!)
;;;       - RES_ADJ4  : I569,I570,I571,I572,I573,I574,I575,I607 -> inv_5p0v_s20 (pin-exact I/ZN!)
;;;       - RES_ADJ3  : I4,I5,I6,I7,I8                   -> buf_5p0v_s20 (pin-exact I/Z!)
;;;   [4] Runs B13-hardened schCheck + dbSave on all modified cells & FIX_LIB!
;;;
;;; Env: FIX_LIB=mypipe2217_b1 DRY_RUN=1|0 CHECK_ALL=1

procedure(k32Set(inst prop val)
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

procedure(k32SetMosGeom(inst lStr wStr mStr adStr pdStr)
  ;; CRITICAL DBH PDK RULE: set `fw` BEFORE `w`!
  k32Set(inst "l"  lStr)
  k32Set(inst "fw" wStr)
  k32Set(inst "w"  wStr)
  k32Set(inst "m"  mStr)
  k32Set(inst "ad" adStr)
  k32Set(inst "as" adStr)
  k32Set(inst "pd" pdStr)
  k32Set(inst "ps" pdStr)
  t)

procedure(k32FindSrcLib(mainLib dlib cellName)
  cond(
    (ddGetObj(dlib cellName "schematic") dlib)
    (ddGetObj(mainLib cellName "schematic") mainLib)
    (t nil)))

procedure(k32Create5vGateCell(dstLib srcLib srcCell newCell dry)
  let(( ok srcSch srcSym cv shapes s it targets i0 cn newCellMos wStr adStr pdStr nm xy ori conns newM nw netObj )
    ok = 0
    if( equal(dry "1") then
      printf("  [K3-2-GATE DRY] Copy %s/%s -> %s/%s (upgrade 1p8v->5p0v, retie P!->VDD!)\n"
             srcLib srcCell dstLib newCell)
      1
    else
      ;; Copy schematic & symbol views cleanly (preserves exact pin names I/ZN or I/Z!)
      srcSch = dbOpenCellViewByType(srcLib srcCell "schematic" "schematic" "r")
      srcSym = dbOpenCellViewByType(srcLib srcCell "symbol"    "schematicSymbol" "r")
      when(and(srcSch srcSym)
        dbCopyCellView(srcSch dstLib newCell "schematic" nil nil t)
        dbCopyCellView(srcSym dstLib newCell "symbol"    nil nil t)
        dbClose(srcSch)
        dbClose(srcSym)
        cv = dbOpenCellViewByType(dstLib newCell "schematic" "schematic" "a")
        when(cv
          ;; (a) Retie any schematic wire label "P!" -> "VDD!" AND replace ALIB/basic "P" power symbols -> mypipe2217_ALIB/VDD!
          ;; CRITICAL PRE-FLIGHT FIX: inv_s0_3 & buf_s0_1 use mypipe2217_ALIB/P power symbols; if not swapped to
          ;; mypipe2217_ALIB/VDD before schCheck(cv), schCheck silently reverts the power wire back to P! (1.8V)!
          foreach(s cv~>shapes
            when(and(equal(s~>objType "label") equal(s~>theLabel "P!"))
              s~>theLabel = "VDD!"))
          let(( pwrTargets pnm pInst pXy pOri vddMas newP vddNet )
            pwrTargets = nil
            foreach(i0 cv~>instances
              when(or(equal(i0~>cellName "P") equal(i0~>cellName "P!") equal(i0~>cellName "vdd"))
                pwrTargets = cons(i0~>name pwrTargets)))
            vddMas = dbOpenCellViewByType("mypipe2217_ALIB" "VDD" "symbol" "schematicSymbol" "r")
            unless(vddMas
              vddMas = dbOpenCellViewByType("LTC2217_ALIB" "VDD" "symbol" "schematicSymbol" "r"))
            foreach(pnm pwrTargets
              pInst = dbGetInstByName(cv pnm)
              when(pInst
                pXy  = pInst~>xy
                pOri = pInst~>orient
                if( vddMas then
                  progn(
                    dbDeleteObject(pInst)
                    newP = dbCreateInst(cv vddMas pnm pXy pOri)
                    vddNet = dbFindNetByName(cv "VDD!")
                    unless(vddNet vddNet = dbCreateNet(cv "VDD!"))
                    foreach(it newP~>instTerms
                      dbAddInstTermToNet(it vddNet)))
                else
                  foreach(it pInst~>instTerms
                    when(and(it~>net equal(it~>net~>name "P!"))
                      vddNet = dbFindNetByName(cv "VDD!")
                      unless(vddNet vddNet = dbCreateNet(cv "VDD!"))
                      dbAddInstTermToNet(it vddNet))))))
            when(vddMas dbClose(vddMas)))
          ;; (b) Upgrade every 1p8v MOSFET -> 5p0v AND remap any terminal net "P!" -> "VDD!"
          targets = nil
          foreach(i0 cv~>instances
            cn = i0~>cellName
            when(or(equal(cn "nch_svt_iso_1p8v") equal(cn "pch_svt_iso_1p8v")
                    equal(cn "nch_svt_iso_5p0v") equal(cn "pch_svt_iso_5p0v"))
              targets = cons(i0~>name targets)))
          foreach(nm targets
            let(( inst )
              inst = dbGetInstByName(cv nm)
              when(inst
                cn = inst~>cellName
                newCellMos = if(rexMatchp("^pch_" cn) "pch_svt_iso_5p0v" "nch_svt_iso_5p0v")
                wStr  = if(rexMatchp("^pch_" cn) "4.00u" "2.00u")
                adStr = if(rexMatchp("^pch_" cn) "1.92p" "0.96p")
                pdStr = if(rexMatchp("^pch_" cn) "8.96u" "4.96u")
                xy = inst~>xy
                ori = inst~>orient
                conns = nil
                foreach(it inst~>instTerms
                  when(it~>net
                    let(( nn )
                      nn = it~>net~>name
                      when(equal(nn "P!") nn = "VDD!")
                      conns = cons(list(it~>term~>name nn) conns))))
                newM = dbOpenCellViewByType("1830an18ba" newCellMos "symbol" "schematicSymbol" "r")
                when(newM
                  dbDeleteObject(inst)
                  nw = dbCreateInst(cv newM nm xy ori)
                  foreach(it nw~>instTerms
                    let(( tn cEntry tNet )
                      tn = it~>term~>name
                      tNet = nil
                      foreach(cEntry conns
                        when(equal(car(cEntry) tn) tNet = cadr(cEntry)))
                      when(tNet
                        netObj = dbFindNetByName(cv tNet)
                        unless(netObj netObj = dbCreateNet(cv tNet))
                        when(netObj dbAddInstTermToNet(it netObj)))))
                  k32SetMosGeom(nw "500n" wStr "1" adStr pdStr)))))
          errset(schCheck(cv) nil)
          dbSave(cv)
          ;; Audit printout of final internal nets inside created 5p0v gate
          printf("  [K3-2-GATE CREATED] %s/%s mos_nets:" dstLib newCell)
          foreach(i0 cv~>instances
            printf(" %s(%s:[" i0~>name i0~>cellName)
            foreach(it i0~>instTerms
              printf("%s=%s," it~>term~>name if(it~>net it~>net~>name "NC")))
            printf("])"))
          printf("\n")
          dbClose(cv)
          ok = 1))
      ok)))

procedure(k32RebindCellInsts(dstLib cellName instList newMasterCell mode dry)
  let(( cv inm inst newSym nReb )
    nReb = 0
    cv = dbOpenCellViewByType(dstLib cellName "schematic" "schematic" mode)
    when(cv
      newSym = if(equal(dry "1") nil dbOpenCellViewByType(dstLib newMasterCell "symbol" "schematicSymbol" "r"))
      foreach(inm instList
        inst = dbGetInstByName(cv inm)
        when(inst
          if( equal(inst~>cellName newMasterCell) then
            printf("  [K3-2-REBIND] %s/%s already -> %s\n" cellName inm newMasterCell)
            nReb = nReb + 1
          else
            printf("  [K3-2-REBIND] %s/%s: %s -> %s (DRY=%s)\n" cellName inm inst~>cellName newMasterCell dry)
            unless(equal(dry "1")
              when(newSym
                let(( nm xy ori conns it nw netObj )
                  nm = inst~>name
                  xy = inst~>xy
                  ori = inst~>orient
                  conns = nil
                  foreach(it inst~>instTerms
                    when(it~>net
                      conns = cons(list(it~>term~>name it~>net~>name) conns)))
                  dbDeleteObject(inst)
                  nw = dbCreateInst(cv newSym nm xy ori)
                  foreach(it nw~>instTerms
                    let(( tn cEntry tNet )
                      tn = it~>term~>name
                      tNet = nil
                      foreach(cEntry conns
                        when(equal(car(cEntry) tn) tNet = cadr(cEntry)))
                      when(tNet
                        netObj = dbFindNetByName(cv tNet)
                        unless(netObj netObj = dbCreateNet(cv tNet))
                        when(netObj dbAddInstTermToNet(it netObj))))))))
            nReb = nReb + 1)))
      unless(equal(dry "1")
        when(newSym dbClose(newSym))
        errset(schCheck(cv) nil)
        dbSave(cv))
      dbClose(cv))
    nReb))

procedure(k32CheckAll(libName)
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

let(( dst dlib dry chkAll mode srcInv srcBuf nCreated nReb nChkMain nChkDlib )
  dst    = getShellEnvVar("FIX_LIB")
  dry    = getShellEnvVar("DRY_RUN")
  chkAll = getShellEnvVar("CHECK_ALL")
  unless(dst    dst    = "mypipe2217_b1")
  unless(dry    dry    = "1")
  unless(chkAll chkAll = "1")
  dlib = strcat(dst "_DLIB")

  if( or(equal(dst "mypipe2217") equal(dst "LTC2217") equal(dst "mypipe2255") equal(dst "LTC2255")) then
    printf("ERROR: REFUSING to modify golden source library %s!\n" dst)
  else
    progn(
      mode = if(equal(dry "1") "r" "a")
      nCreated = 0  nReb = 0  nChkMain = 0  nChkDlib = 0
      printf("\n=== tb_fix_2217_k3_2_oa lib=%s dlib=%s DRY_RUN=%s ===\n" dst dlib dry)

      ;; [1] Create inv_5p0v_s20 & buf_5p0v_s20 in FIX_LIB
      srcInv = k32FindSrcLib(dst dlib "inv_s0_3")
      srcBuf = k32FindSrcLib(dst dlib "buf_s0_1")
      if( srcInv then
        nCreated = nCreated + k32Create5vGateCell(dst srcInv "inv_s0_3" "inv_5p0v_s20" dry)
      else
        printf("  ERROR: Could not locate inv_s0_3 in %s or %s!\n" dst dlib))
      if( srcBuf then
        nCreated = nCreated + k32Create5vGateCell(dst srcBuf "buf_s0_1" "buf_5p0v_s20" dry)
      else
        printf("  ERROR: Could not locate buf_s0_1 in %s or %s!\n" dst dlib))

      ;; [2] Rebind all 15 3.3V-domain gate instances across SH_BIAS, REGULATOR, RES_ADJ4, RES_ADJ3
      nReb = nReb + k32RebindCellInsts(dst "SH_BIAS"   list("I306") "inv_5p0v_s20" mode dry)
      nReb = nReb + k32RebindCellInsts(dst "REGULATOR" list("I177") "inv_5p0v_s20" mode dry)
      nReb = nReb + k32RebindCellInsts(dst "RES_ADJ4"
                      list("I569" "I570" "I571" "I572" "I573" "I574" "I575" "I607") "inv_5p0v_s20" mode dry)
      nReb = nReb + k32RebindCellInsts(dst "RES_ADJ3"
                      list("I4" "I5" "I6" "I7" "I8") "buf_5p0v_s20" mode dry)

      ;; [3] B13-hardened full schCheck + dbSave
      when(and(equal(dry "0") equal(chkAll "1"))
        nChkMain = k32CheckAll(dst)
        when(ddGetObj(dlib)
          nChkDlib = k32CheckAll(dlib)))

      printf("K3_2_2217_OA_SUMMARY lib=%s created_cells=%d rebound_15=%d chk=%d+%d DRY_RUN=%s\n"
             dst nCreated nReb nChkMain nChkDlib dry)))
  printf("FIX_2217_K3_2_OA_DONE\n"))
exit
