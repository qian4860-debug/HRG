;;; tb_export_2217_power_map.il -- Read-only OA exporter for mypipe2217 power nets.
;;;
;;; Replaces the destructive regex `--fix-power` in tb_deck.py (which shorted
;;; 2,787 degree>=2 internal nodes in mypipe2217!).
;;;
;;; Strictly READ-ONLY ("r" mode, ZERO writes to any OA library):
;;;   Walks every schematic in SCAN_LIB (mypipe2217) and SCAN_DLIB (mypipe2217_DLIB),
;;;   finds every instance of *_ALIB/{P, VDD, GND, G}, records the exact schematic
;;;   net name connected to its pin, and exports a JSON lookup table:
;;;       { "cells": { "SH_BIAS": { "net61": "VDD!", "net58": "VDD!", ... }, ... } }
;;;   tb_deck.py --power-map consumes this JSON for 100% exact, 0-misshort repair.
;;;
;;; env: [SCAN_LIB=mypipe2217] [SCAN_DLIB=mypipe2217_DLIB]
;;;      [OUT_JSON=/tmp/gate0/power_map_2217.json]

procedure( tbPmCells(ln)
  let((l acc)
    acc = nil
    l = ddGetObj(ln)
    when(l
      foreach(c l~>cells
        acc = cons(c~>name acc)))
    reverse(acc)))

procedure( tbPmRail(symName)
  cond(
    (equal(symName "P")   "P!")
    (equal(symName "VDD") "VDD!")
    (equal(symName "GND") "G!")
    (equal(symName "G")   "G!")
    (t nil)))

let(( scanLib scanDlib outJson fp firstCell nCells nMaps )
  scanLib  = getShellEnvVar("SCAN_LIB")
  scanDlib = getShellEnvVar("SCAN_DLIB")
  outJson  = getShellEnvVar("OUT_JSON")
  unless(scanLib  scanLib  = "mypipe2217")
  unless(scanDlib scanDlib = "mypipe2217_DLIB")
  unless(outJson  outJson  = "/tmp/gate0/power_map_2217.json")

  printf("\n=== tb_export_2217_power_map (READ-ONLY) lib=%s dlib=%s out=%s ===\n"
         scanLib scanDlib outJson)

  fp = outfile(outJson "w")
  if( not(fp) then
    printf("ERROR: cannot open OUT_JSON=%s for writing\n" outJson)
  else
    progn(
      fprintf(fp "{\n")
      fprintf(fp "  \"scan_lib\": \"%s\",\n" scanLib)
      fprintf(fp "  \"scan_dlib\": \"%s\",\n" scanDlib)
      fprintf(fp "  \"cells\": {\n")
      firstCell = t
      nCells = 0
      nMaps = 0

      foreach(curLib list(scanLib scanDlib)
        when(curLib
          foreach(cn tbPmCells(curLib)
            let(( cv pairs inst mlib mcell rail it nname firstPair )
              cv = dbOpenCellViewByType(curLib cn "schematic" "schematic" "r")
              when(cv
                pairs = nil
                foreach(inst cv~>instances
                  when(inst~>master
                    mlib = inst~>master~>libName
                    mcell = inst~>master~>cellName
                    when(rexMatchp("_ALIB$" mlib)
                      rail = tbPmRail(mcell)
                      when(rail
                        foreach(it inst~>instTerms
                          when(it~>net
                            nname = it~>net~>name
                            when(and(nname not(equal(nname rail)))
                              unless(assoc(nname pairs)
                                pairs = cons(list(nname rail) pairs)))))))))
                dbClose(cv)

                when(pairs
                  unless(firstCell fprintf(fp ",\n"))
                  firstCell = nil
                  nCells = nCells + 1
                  fprintf(fp "    \"%s\": {" cn)
                  firstPair = t
                  foreach(pr reverse(pairs)
                    unless(firstPair fprintf(fp ", "))
                    firstPair = nil
                    nMaps = nMaps + 1
                    fprintf(fp "\"%s\": \"%s\"" car(pr) cadr(pr)))
                  fprintf(fp "}")))))))

      fprintf(fp "\n  }\n")
      fprintf(fp "}\n")
      close(fp)
      printf("POWER_MAP SUMMARY cells_with_maps=%L net_mappings=%L out=%s\n"
             nCells nMaps outJson)))

  printf("POWER_MAP_DONE\n"))
exit
