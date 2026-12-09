;;; tb_export_netlists_step04.il -- Clean Headless OA Spectre Netlist Exporter (Step 04)
;;; Exports fresh OA-synchronized Spectre netlists for mypipe2255_v1/Top and/or mypipe2217_b1/Top
;;; via proven OCEAN createNetlist (works reliably under tb_run.sh!).
;;;
;;; env: EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR=/tmp/nl_step04_2255

let(( lib cell outDir nlPath )
  lib    = getShellEnvVar("EXPORT_LIB")
  cell   = getShellEnvVar("EXPORT_CELL")
  outDir = getShellEnvVar("EXPORT_DIR")
  unless(lib    lib    = "mypipe2255_v1")
  unless(cell   cell   = "Top")
  unless(outDir outDir = "/tmp/nl_step04_out")

  printf("\n=== tb_export_netlists_step04 lib=%s cell=%s dir=%s ===\n" lib cell outDir)
  simulator('spectre)
  design(lib cell "schematic")
  resultsDir(outDir)
  nlPath = createNetlist(?recreateAll t ?display nil)
  printf("EXPORT_NETLIST_PATH=%L\n" nlPath)
  printf("EXPORT_STEP04_DONE\n"))
exit
