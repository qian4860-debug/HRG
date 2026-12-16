;;; tb_export_netlists_step12.il -- B14 + B19 Hardened Headless OA Spectre Netlist Exporter (Step-12)
;;; Exports fresh OA-synchronized Spectre netlists for mypipe2255_v1/Top and mypipe2217_b1/Top
;;; via proven OCEAN createNetlist under document/tb/tb_run.sh (B1).
;;;
;;; B19-HARDENED (Round-7 Fix for OSSHNL-158 silent 2217 export failure!):
;;;   In Step-05, OCEAN wrote incremental ihnl/cds* into the shared ${MYPIPE_ROOT}/simulation/Top/
;;;   directory; after 2255 exported, 2217 crashed with ERROR (OSSHNL-158) on ihnl/cds300 and
;;;   printed EXPORT_NETLIST_PATH=nil!
;;;   Step-12 isolates each library's netlisting directory via envSetVal("asimenv.startup"
;;;   "projectDir" 'string projDir) AND pre-cleans projDir/Top/spectre/schematic/netlist BEFORE
;;;   simulator('spectre), guaranteeing 100% isolated, non-colliding netlist exports for BOTH
;;;   mypipe2255_v1 and mypipe2217_b1!
;;;
;;; env: EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR=/tmp/gate_s06/nl_2255

let(( lib cell outDir projDir nlPath )
  lib    = getShellEnvVar("EXPORT_LIB")
  cell   = getShellEnvVar("EXPORT_CELL")
  outDir = getShellEnvVar("EXPORT_DIR")
  unless(lib    lib    = "mypipe2255_v1")
  unless(cell   cell   = "Top")
  unless(outDir outDir = "/tmp/gate_s06/nl_out")
  projDir = strcat(outDir "/simproj_" lib)

  printf("\n=== tb_export_netlists_step12 lib=%s cell=%s dir=%s proj=%s ===\n"
         lib cell outDir projDir)
  system(sprintf(nil "rm -rf %s && mkdir -p %s %s" projDir outDir projDir))
  envSetVal("asimenv.startup" "projectDir" 'string projDir)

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
  unless(nlPath
    printf("ERROR: B19_EXPORT_FAILED lib=%s cell=%s nlPath=nil\n" lib cell))
  printf("EXPORT_STEP12_DONE\n"))
exit
