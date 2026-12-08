# 从工程原始文件建立短路径临时副本。所有输出保存在新目录，原核与默认顶层不被改写。
param([Parameter(Mandatory=$true)][string]$VivadoBin,[string]$Python="python")
$ErrorActionPreference="Stop"
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$rtl=Join-Path $root 'HRG_WA_simulink/piezo_v10/five_electrode_20261110/rtl'
$work=Join-Path $env:TEMP ('hrg77_'+[guid]::NewGuid().ToString('N').Substring(0,8))
$route=Join-Path $work 'route'
$bram=Join-Path $work 'bram'
New-Item -Path $route,$bram -ItemType Directory | Out-Null
Write-Output $work
foreach($name in 'hrg_dac_def12_q12.v','hrg_def12_drive.v','hrg_five_digital.v','hrg_five_tdm_core.v','hrg_obs_split_q24.v','hrg_five_wa_top.v','hrg_five_math.vh'){
    Copy-Item -LiteralPath (Join-Path $rtl $name) -Destination $route
}
Copy-Item -LiteralPath "$PSScriptRoot/route77.tcl" -Destination $route
Copy-Item -LiteralPath "$PSScriptRoot/hrg_dac_def12_bram.v","$PSScriptRoot/tb_bram77.sv","$PSScriptRoot/bram77.tcl","$rtl/hrg_dac_def12_q12.v","$root/research/dac_memory_20261207/drive72_active.txt","$root/research/dac_dyn_rtl_20261207/rtl_lut_q12.txt" -Destination $bram
# 分别运行已有串行整机布局布线和同步存储候选的逐样本回归与综合。
Push-Location $route
try {
    & "$VivadoBin/vivado.bat" -mode batch -source route77.tcl -tclargs . . *> tool.log
    if($LASTEXITCODE -or !(Select-String 'OOC77_REPORTS_DONE' vivado.log -SimpleMatch -Quiet)){throw 'route failed'}
} finally {Pop-Location}
Push-Location $bram
try {
    & "$VivadoBin/xvlog.bat" -sv hrg_dac_def12_q12.v hrg_dac_def12_bram.v tb_bram77.sv
    if($LASTEXITCODE){throw 'xvlog failed'}
    & "$VivadoBin/xelab.bat" tb_bram77 -s bram77
    if($LASTEXITCODE){throw 'xelab failed'}
    & "$VivadoBin/xsim.bat" bram77 -runall *> test77.log
    if($LASTEXITCODE -or !(Select-String 'BRAM77_PASS' test77.log -SimpleMatch -Quiet)){throw 'xsim failed'}
    & "$VivadoBin/vivado.bat" -mode batch -source bram77.tcl *> tool.log
    if($LASTEXITCODE){throw 'BRAM synthesis failed'}
} finally {Pop-Location}
& $Python -B "$PSScriptRoot/hardware77.py" $route $bram
if($LASTEXITCODE){throw 'hardware summary failed'}
