
let((lib cv mimM errCnt)
  lib = "mypipe2255_v1"
  mimM = dbOpenCellViewByType("1830an18ba" "cap_mim_m3m4_1f" "symbol" nil "r")

  procedure(addWiredMimCap(cv name netA netB lStr wStr x y)
    let((old inst term pinFig pt ptEnd wId midPt)
      old = dbFindAnyInstByName(cv name)
      when(old
        ; also remove nearby stub wires/labels if any? just place at fresh clean coordinates or delete inst
        dbDeleteObject(old)
      )
      inst = dbCreateInst(cv mimM name list(x y) "R0")
      dbReplaceProp(inst "l" "string" lStr)
      dbReplaceProp(inst "w" "string" wStr)
      dbReplaceProp(inst "fw" "string" wStr)
      dbReplaceProp(inst "m" "string" "1")
      foreach(term inst~>master~>terminals
        pinFig = car(term~>pins)~>fig
        when(pinFig
          pt = dbTransformPoint(centerBox(pinFig~>bBox) inst~>transform)
          let((netNm dx dy)
            netNm = if(or(term~>name == "PLUS" term~>name == "TOP" term~>name == "P" term~>name == "t1") netA netB)
            dx = 0.5
            dy = 0.0
            ptEnd = list(car(pt)+dx cadr(pt)+dy)
            wId = car(schCreateWire(cv "draw" "full" list(pt ptEnd) 0.0625 0.0625 0.0))
            midPt = list(car(pt)+0.25 cadr(pt)+0.05)
            when(wId schCreateWireLabel(cv wId midPt netNm "centerCenter" "R0" "stick" 0.0625 nil))
            printf("  WIRED %s.%s -> %s at %L\n" name term~>name netNm pt)
          )
        )
      )
    )
  )

  ; 1. CLK_BUF1: remove old floating C_CK1_DMP, place properly wired C_CK1_DMP (_CK1/GND1!) and C_M238D_DMP (M238_D/GND1!)
  cv = dbOpenCellViewByType(lib "CLK_BUF1" "schematic" nil "a")
  addWiredMimCap(cv "C_CK1_DMP"   "_CK1"   "GND1!" "6.0u" "6.0u" 14.0 -6.0)
  addWiredMimCap(cv "C_M238D_DMP" "M238_D" "GND1!" "6.0u" "6.0u" 17.0 -6.0)
  errCnt = schCheck(cv)
  dbSave(cv)
  printf("OA_WIRED CLK_BUF1 schCheck=%L\n" errCnt)
  dbClose(cv)

  ; 2. ENC1_2ND: delete floating C_DMP_476..479 (unconnected net08..net014) and wire cleanly 4u x 4u to M476_D..M479_D & GND1!
  cv = dbOpenCellViewByType(lib "ENC1_2ND" "schematic" nil "a")
  addWiredMimCap(cv "C_DMP_476" "M476_D" "GND1!" "4.0u" "4.0u" 20.0 -8.0)
  addWiredMimCap(cv "C_DMP_477" "M477_D" "GND1!" "4.0u" "4.0u" 23.0 -8.0)
  addWiredMimCap(cv "C_DMP_478" "M478_D" "GND1!" "4.0u" "4.0u" 26.0 -8.0)
  addWiredMimCap(cv "C_DMP_479" "M479_D" "GND1!" "4.0u" "4.0u" 29.0 -8.0)
  errCnt = schCheck(cv)
  dbSave(cv)
  printf("OA_WIRED ENC1_2ND schCheck=%L\n" errCnt)
  dbClose(cv)

  dbClose(mimM)
  printf("OA_WIRED_ALL_DONE\n")
)
exit()
