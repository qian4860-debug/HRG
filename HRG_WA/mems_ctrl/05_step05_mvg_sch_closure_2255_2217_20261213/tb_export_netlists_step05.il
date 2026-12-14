;;; tb_export_netlists_step05.il -- B14-Hardened Headless OA Spectre Netlist Exporter (Step-05)
;;; Exports fresh OA-synchronized Spectre netlists for mypipe2255_v1/Top and/or mypipe2217_b1/Top
;;; via proven OCEAN createNetlist under document/tb/tb_run.sh (B1).
;;;
;;; B14-hardened: immediately copies produced netlist into EXPORT_DIR/input.scs so consecutive
;;; 2255 and 2217 exports NEVER overwrite each other!
;;;
;;; env: EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR=/tmp/gate_s05/nl_2255

let(( lib cell outDir nlPath )
  lib    = getShellEnvVar("EXPORT_LIB")
  cell   = getShellEnvVar("EXPORT_CELL")
  outDir = getShellEnvVar("EXPORT_DIR")
  unless(lib    lib    = "mypipe2255_v1")
  unless(cell   cell   = "Top")
  unless(outDir outDir = "/tmp/gate_s05/nl_out")

  printf("\n=== tb_export_netlists_step05 lib=%s cell=%s dir=%s ===\n" lib cell outDir)
  simulator('spectre)
  design(lib cell "schematic")
  resultsDir(outDir)
  nlPath = createNetlist(?recreateAll t ?display nil)
  when(nlPath
    let((dst)
      dst = strcat(outDir "/input.scs")
      system(sprintf(nil "mkdir -p %s && cp -f %s %s" outDir nlPath dst))
      nlPath = dst))
  printf("EXPORT_NETLIST_PATH=%L\n" nlPath)
  printf("EXPORT_STEP05_DONE\n"))
exit
