# ============================================================================
# Item 3: Cadence Innovus 15.2 Full APR Turnkey Flow on DBH 1830an18ba 6M_27K
#   Standard Cell Library : DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10
#   Environment variables :
#     APR_TAG      (e.g. apr_2255_8p0ns / apr_2217_9p52ns)
#     APR_SYN_V    (input DC synthesized netlist .syn.v)
#     APR_SDC      (input DC SDC file)
#     APR_OUT_DIR  (output directory for reports, SPEF, routed.v, pg.v, DEF, GDS)
# ============================================================================
set design_name "pipe_adc_dig_top"
set tag         $env(APR_TAG)
set syn_v       $env(APR_SYN_V)
set sdc_file    $env(APR_SDC)
set out_dir     $env(APR_OUT_DIR)
set rpt_dir     "$out_dir/reports"
file mkdir $out_dir
file mkdir $rpt_dir

set DBH_HOME "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
set lib_dir  "$DBH_HOME/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10"
set gds_dir  "$DBH_HOME/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_G_24Q2_V3.9.10"

set gds_map_file "$lib_dir/LEF/DBH_1830AN18BA_STREAMOUT_CDNS.map"
set gds_std_lib  "$gds_dir/GDS/DBH_1830AN18BA_HD1P8V_ISO.gds"
set lef_files    "$lib_dir/LEF/TF/DBH_1830AN18BA_HD1P8V_6M_27K_TECH.lef $lib_dir/LEF/DBH_1830AN18BA_HD1P8V_ISO.lef"

# Generate MMMC view file dynamically inside out_dir
set mmmc_file "$out_dir/mmmc.view"
set fh [open $mmmc_file "w"]
puts $fh "create_library_set -name lib_ff -timing [list $lib_dir/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_FF_1P98V_M40C.lib]"
puts $fh "create_library_set -name lib_tt -timing [list $lib_dir/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_TT_1P80V_25C.lib]"
puts $fh "create_library_set -name lib_ss -timing [list $lib_dir/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_SS_1P62V_125C.lib]"
puts $fh "create_rc_corner -name rc_ff -cap_table [list $lib_dir/LEF/CAPTBL/DBH_1830AN18BA_6M_27K_MIN.captbl] -T -40"
puts $fh "create_rc_corner -name rc_tt -cap_table [list $lib_dir/LEF/CAPTBL/DBH_1830AN18BA_6M_27K_TYP.captbl] -T 25"
puts $fh "create_rc_corner -name rc_ss -cap_table [list $lib_dir/LEF/CAPTBL/DBH_1830AN18BA_6M_27K_MAX.captbl] -T 125"
puts $fh "create_delay_corner -name dc_ff -library_set lib_ff -rc_corner rc_ff"
puts $fh "create_delay_corner -name dc_tt -library_set lib_tt -rc_corner rc_tt"
puts $fh "create_delay_corner -name dc_ss -library_set lib_ss -rc_corner rc_ss"
puts $fh "set_timing_derate 0.96 -early -clock -net_delay -cell_delay -delay_corner dc_ss"
puts $fh "set_timing_derate 1.04 -late  -clock -net_delay -cell_delay -delay_corner dc_ff"
puts $fh "create_constraint_mode -name cm_func -sdc_files [list $sdc_file]"
puts $fh "create_analysis_view -name view_ff -constraint_mode cm_func -delay_corner dc_ff"
puts $fh "create_analysis_view -name view_tt -constraint_mode cm_func -delay_corner dc_tt"
puts $fh "create_analysis_view -name view_ss -constraint_mode cm_func -delay_corner dc_ss"
puts $fh "set_analysis_view -setup {view_ss view_tt view_ff} -hold {view_ff view_tt view_ss}"
close $fh

# ---- 1. Init Design ----
setDesignMode -process 180
setMultiCpuUsage -localCpu 8
set init_design_uniquify 1
set init_remove_assigns  1
set init_verilog         $syn_v
set init_lef_file        $lef_files
set init_mmmc_file       $mmmc_file
set init_top_cell        $design_name
set init_pwr_net         vdd
set init_gnd_net         vss
init_design

# ---- 2. Floorplan, Pin Placement & Power Grid (MET4/MET5 ring + MET4 stripes + MET1..5 sroute) ----
floorPlan -site CoreSite -r 1.0 0.60 28.0 28.0 28.0 28.0

clearGlobalNets
globalNetConnect vdd -type tiehi -inst *
globalNetConnect vss -type tielo -inst *
globalNetConnect vdd -type pgpin -pin vdd -inst * -override
globalNetConnect vss -type pgpin -pin vss -inst * -override

addRing -skip_via_on_wire_shape Noshape -skip_via_on_pin Standardcell \
    -nets {vss vdd} -type core_rings -follow core \
    -layer {top MET5 bottom MET5 left MET4 right MET4} \
    -width 8.0 -spacing 2.0 -offset 4.0 \
    -stacked_via_bottom_layer MET1 -stacked_via_top_layer MET5

addStripe -nets {vdd vss} -layer MET4 -direction vertical \
    -width 3.0 -spacing 2.0 -set_to_set_distance 90.0 \
    -start_from left -start_offset 35.0 \
    -stacked_via_bottom_layer MET1 -stacked_via_top_layer MET5

sroute -connect { corePin } -layerChangeRange { MET1 MET5 } -allowJogging 1 \
    -blockPinTarget { nearestTarget } -corePinTarget { firstAfterRowEnd } \
    -crossoverViaLayerRange { MET1 MET5 } -allowLayerChange 1 \
    -nets { vdd vss } -targetViaLayerRange { MET1 MET5 }

# Spread IO pins cleanly along Left (edge 0, inputs) & Right (edge 2, outputs) die perimeter on MET3
set in_pins  [get_object_name [all_inputs]]
set out_pins [get_object_name [all_outputs]]
editPin -fixOverlap 1 -spreadDirection clockwise -edge 0 -layer 3 -spreadType side -offsetStart 32 -offsetEnd 32 -pin $in_pins
editPin -fixOverlap 1 -spreadDirection clockwise -edge 2 -layer 3 -spreadType side -offsetStart 32 -offsetEnd 32 -pin $out_pins

# ---- 3. Well-Tap (ISO_FILLTIEC -> 0 Calibre LU.c & 0 floating_well ERC!), Placement, Tie & Pre-CTS Opt ----
addWellTap -cell ISO_FILLTIEC -cellInterval 30.0 -prefix WELLTAP -checkerBoard
setTrialRouteMode -maxRouteLayer 5
setPlaceMode -uniformDensity true -maxDensity 0.78
setOptMode -maxLocalDensity 0.75 -fixCap true -fixTran true -fixFanoutLoad true
placeDesign

setTieHiLoMode -maxFanout 8 -maxDistance 60
addTieHiLo -cell {ISO_TIELC ISO_TIEHC} -prefix TIE

setAnalysisMode -analysisType onChipVariation -cppr both
optDesign -preCTS

# ---- 4. Clock Tree Synthesis (CCOpt) + Post-CTS Setup & Hold Opt ----
set_ccopt_property buffer_cells   {ISO_CKNID4C ISO_CKNID6C ISO_CKNID8C ISO_CKNID12C ISO_CKNID16C}
set_ccopt_property inverter_cells {ISO_CKIVD4C ISO_CKIVD6C ISO_CKIVD8C ISO_CKIVD12C ISO_CKIVD16C}
set_ccopt_property max_fanout     20
create_ccopt_clock_tree_spec -file $rpt_dir/ccopt.spec
source $rpt_dir/ccopt.spec
ccopt_design

set_interactive_constraint_modes [all_constraint_modes -active]
set_propagated_clock [all_clocks]
set_interactive_constraint_modes {}

optDesign -postCTS
optDesign -postCTS -hold
report_ccopt_clock_trees -filename $rpt_dir/cts_trees.rpt

# ---- 5. NanoRoute (Max MET5 + Antenna Diode ISO_ANT02C) + Post-Route Opt ----
setNanoRouteMode -routeTopRoutingLayer 5
setNanoRouteMode -drouteFixAntenna true
setNanoRouteMode -routeInsertAntennaDiode true
setNanoRouteMode -routeAntennaCellName "ISO_ANT02C"
setNanoRouteMode -droutePostRouteSwapVia multiCut
routeDesign -globalDetail

setAnalysisMode -analysisType onChipVariation -cppr both
setOptMode -fixCap true -fixTran true -fixFanoutLoad true
setOptMode -fixHoldAllowResizing true -fixHoldAllowSetupTnsDegrade true -holdTargetSlack 0.14

set_interactive_constraint_modes [all_constraint_modes -active]
set_max_transition 0.80 [current_design]
set_interactive_constraint_modes {}

optDesign -postRoute
optDesign -postRoute -drv
optDesign -postRoute -hold
optDesign -postRoute -incr
optDesign -postRoute -hold

# ---- 6. Filler Insertion, Signoff Verification & Physical Streamout ----
addFiller -cell {ISO_FILL64C ISO_FILL32C ISO_FILL16C ISO_FILL08C ISO_FILL04C ISO_FILL02C ISO_FILL01C} -prefix FILLER -fitGap
ecoRoute -fix_drc

verify_drc            -report $rpt_dir/drc.rpt  -limit 1000
verifyConnectivity    -type all -error 1000 -warning 50 -report $rpt_dir/conn.rpt
verifyProcessAntenna  -report $rpt_dir/ant.rpt  -error 1000

timeDesign -postRoute       -pathReports -outDir $rpt_dir/timing_setup
timeDesign -postRoute -hold -pathReports -outDir $rpt_dir/timing_hold
summaryReport -noHtml -outfile $rpt_dir/summary.rpt
report_area > $rpt_dir/area_postroute.rpt

# Extract Post-Route RC (using DBH 6M_27K captbl native engine) & Export 3-Corner SPEF
setExtractRCMode -engine postRoute -effortLevel low
extractRC
rcOut -spef $out_dir/${design_name}.rcss.spef -rc_corner rc_ss
rcOut -spef $out_dir/${design_name}.rctt.spef -rc_corner rc_tt
rcOut -spef $out_dir/${design_name}.rcff.spef -rc_corner rc_ff

# Export Functional & PG Netlists, DEF, and Merged Signoff GDSII!
saveNetlist $out_dir/${design_name}.routed.v
saveNetlist $out_dir/${design_name}.pg.v -includePowerGround -includePhysicalInst
defOut -routing -unit 1000 $out_dir/${design_name}.def
streamOut $out_dir/${design_name}.gds \
    -mapFile $gds_map_file \
    -merge $gds_std_lib \
    -units 1000 -mode ALL -libName DesignLib

saveDesign $out_dir/${design_name}_final.enc
puts "=== INNOVUS_APR_COMPLETE $tag ==="
exit
