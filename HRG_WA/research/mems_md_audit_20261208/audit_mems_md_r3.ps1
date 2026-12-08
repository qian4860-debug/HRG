$ErrorActionPreference = 'Stop'
$tbDir   = 'G:\HRG_WA\MEMS_md\tb'
$deck255 = Join-Path $tbDir 'results\gate_greal\deck_2255v1_dc_greal.scs'
$capCsv  = Join-Path $tbDir 'results\gate_greal\cap_audit_2255_v1.csv'
$outDir  = 'G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261208'
$scratch = 'C:\Users\Administrator\.gemini\antigravity\brain\95d55ab1-a1b2-4861-9b66-b3bf05b7c4e3\scratch'
New-Item -ItemType Directory -Force -Path $outDir  | Out-Null
New-Item -ItemType Directory -Force -Path $scratch | Out-Null

function Parse-SI([string]$s) {
    if (-not $s) { return [double]::NaN }
    $t = $s.Trim().Trim('(',')')
    if ($t -match '^\(([0-9eE\.\+\-]+)\)\*\(([0-9eE\.\+\-]+)\)\*\(([0-9eE\.\+\-]+)\)$') {
        return ([double]$Matches[1]) * ([double]$Matches[2]) * ([double]$Matches[3])
    }
    if ($t -match '^([0-9eE\.\+\-]+)(meg|f|p|n|u|m|k|g)?$') {
        $v = [double]$Matches[1]
        $u = $Matches[2]
        switch ($u) {
            'f'   { return $v * 1e-15 }
            'p'   { return $v * 1e-12 }
            'n'   { return $v * 1e-9  }
            'u'   { return $v * 1e-6  }
            'm'   { return $v * 1e-3  }
            'k'   { return $v * 1e3   }
            'meg' { return $v * 1e6   }
            'g'   { return $v * 1e9   }
            default { return $v }
        }
    }
    return [double]::NaN
}

# 1. Join logical Spectre lines in deck_2255v1_dc_greal.scs
$rawLines = [System.IO.File]::ReadAllLines($deck255, [System.Text.Encoding]::UTF8)
$logical = New-Object System.Collections.Generic.List[string]
$buf = ''
foreach ($ln in $rawLines) {
    if ($buf.Length -gt 0) {
        $buf = $buf + ' ' + $ln.Trim()
    } else {
        $buf = $ln
    }
    if ($buf.TrimEnd().EndsWith('\')) {
        $buf = $buf.TrimEnd().Substring(0, $buf.TrimEnd().Length - 1).TrimEnd()
    } else {
        $logical.Add($buf)
        $buf = ''
    }
}
if ($buf.Length -gt 0) { $logical.Add($buf) }

$curSub = 'TOP'
$subBlocks = @{}
$resList = New-Object System.Collections.Generic.List[object]
$capDeckList = New-Object System.Collections.Generic.List[object]
$mosList = New-Object System.Collections.Generic.List[object]

foreach ($ln in $logical) {
    $t = $ln.Trim()
    if ($t -match '^subckt\s+(\S+)') {
        $curSub = $Matches[1]
        if (-not $subBlocks.ContainsKey($curSub)) {
            $subBlocks[$curSub] = New-Object System.Collections.Generic.List[string]
        }
        $subBlocks[$curSub].Add($t)
        continue
    }
    if ($t -match '^ends\b') {
        if ($subBlocks.ContainsKey($curSub)) { $subBlocks[$curSub].Add($t) }
        $curSub = 'TOP'
        continue
    }
    if ($subBlocks.ContainsKey($curSub)) { $subBlocks[$curSub].Add($t) }

    # Parse res_pp1_hsr_1k (including res_pp1_hsr_1k_pcell_0 wrapper)
    if ($t -match '^(\S+)\s+\(([^\)]+)\)\s+res_pp1_hsr_1k\S*\b(.*)$' -and $curSub -ne 'res_pp1_hsr_1k_pcell_0') {
        $inst = $Matches[1]
        $nodes = $Matches[2].Trim() -split '\s+'
        $rest = $Matches[3]
        $n1 = if ($nodes.Count -ge 1) { $nodes[0] } else { '' }
        $n2 = if ($nodes.Count -ge 2) { $nodes[1] } else { '' }
        $isDummy = ($n1 -eq $n2)
        $segL = if ($rest -match '\bsegL=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $segW = if ($rest -match '\bsegW=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $mVal = if ($rest -match '\bm=([^\s]+)') { Parse-SI $Matches[1] } else { 1.0 }
        $rVal = if ($rest -match '\br=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $rCurr = if (-not [double]::IsNaN($rVal)) {
            $rVal / $mVal
        } elseif (-not [double]::IsNaN($segL) -and -not [double]::IsNaN($segW) -and $segW -gt 0) {
            1000.0 * ($segL / $segW) / $mVal
        } else { [double]::NaN }
        $rOrig50 = if (-not [double]::IsNaN($rCurr)) { $rCurr / 20.0 } else { [double]::NaN }
        $resList.Add([PSCustomObject]@{
            subckt = $curSub
            inst   = $inst
            n1     = $n1
            n2     = $n2
            dummy  = $isDummy
            segL_u = if (-not [double]::IsNaN($segL)) { [math]::Round($segL * 1e6, 4) } else { $null }
            segW_u = if (-not [double]::IsNaN($segW)) { [math]::Round($segW * 1e6, 4) } else { $null }
            m      = [math]::Round($mVal, 3)
            r_explicit = if (-not [double]::IsNaN($rVal)) { [math]::Round($rVal, 2) } else { $null }
            R_1k_ohm  = [math]::Round($rCurr, 2)
            R_50_ohm  = [math]::Round($rOrig50, 2)
        })
    }

    # Parse cap_mim_m3m4_1f
    if ($t -match '^(\S+)\s+\(([^\)]+)\)\s+cap_mim_m3m4_1f\b(.*)$') {
        $inst = $Matches[1]
        $rest = $Matches[3]
        $lVal = if ($rest -match '\bl=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $wVal = if ($rest -match '\bw=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $mVal = if ($rest -match '\bm=([^\s]+)') { Parse-SI $Matches[1] } else { 1.0 }
        $cOne = 981.35e-6 * $lVal * $wVal + 116.96e-12 * 2.0 * ($lVal + $wVal)
        $capDeckList.Add([PSCustomObject]@{
            subckt = $curSub
            inst   = $inst
            l_u    = [math]::Round($lVal * 1e6, 4)
            w_u    = [math]::Round($wVal * 1e6, 4)
            m      = [math]::Round($mVal, 3)
            c_one_fF = [math]::Round($cOne * 1e15, 2)
            c_tot_fF = [math]::Round($cOne * $mVal * 1e15, 2)
            is_4u  = ([math]::Abs($lVal * 1e6 - 4.0) -lt 0.01 -and [math]::Abs($wVal * 1e6 - 4.0) -lt 0.01)
        })
    }

    # Parse MOS
    if ($t -match '^(\S+)\s+\(([^\)]+)\)\s+((?:n|p)ch_svt_iso_(?:1p8v|5p0v))\b(.*)$') {
        $inst  = $Matches[1]
        $nodes = $Matches[2].Trim() -split '\s+'
        $model = $Matches[3]
        $rest  = $Matches[4]
        $wVal = if ($rest -match '\bw=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $lVal = if ($rest -match '\bl=([^\s]+)') { Parse-SI $Matches[1] } else { [double]::NaN }
        $mVal = if ($rest -match '\bm=([^\s]+)') { Parse-SI $Matches[1] } else { 1.0 }
        $mosList.Add([PSCustomObject]@{
            subckt = $curSub
            inst   = $inst
            model  = $model
            w_u    = [math]::Round($wVal * 1e6, 4)
            l_u    = [math]::Round($lVal * 1e6, 4)
            m      = [math]::Round($mVal, 3)
            w_tot_u = [math]::Round($wVal * $mVal * 1e6, 3)
        })
    }
}

# 2. Dump key remaining subckts to scratch for direct inspection
$wantSubs = @('DIFF_AMP','AMP1','AMP2','AMP5','AMP6','BG_AMP','RANGE_SELECT','DAC1','COMPARATOR','BIAS2','INPUT_SH','BOOTSTRAP','BOOTSTRAP1','Top','PIPELINED_ADC_STAGE2')
$dumpLines = New-Object System.Collections.Generic.List[string]
foreach ($sn in $wantSubs) {
    if ($subBlocks.ContainsKey($sn)) {
        $dumpLines.Add("===== SUBCKT $sn ($($subBlocks[$sn].Count) lines) =====")
        foreach ($sline in $subBlocks[$sn]) { $dumpLines.Add($sline) }
        $dumpLines.Add('')
    } else {
        $dumpLines.Add("===== SUBCKT $sn NOT FOUND =====")
    }
}
[System.IO.File]::WriteAllLines((Join-Path $scratch 'remaining_subckts_2255v1.txt'), $dumpLines, (New-Object System.Text.UTF8Encoding($false)))

# 3. Audit cap_audit_2255_v1.csv for m>1 division bug & <4um DRC violations
$capRows = Import-Csv $capCsv
$CA = 981.35e-6; $CF = 116.96e-12; $DENS = 1.1e-15
$mGt1Bug = New-Object System.Collections.Generic.List[object]
$drcLt4  = New-Object System.Collections.Generic.List[object]
foreach ($r in $capRows) {
    $m = [double]$r.m
    $sRaw = ($r.src_s -replace '"','').Trim()
    $cOrigF = [double]$r.C_orig_fF
    $cOneBug = [double]$r.C_one_fF
    $sideBug = [double]$r.side_um
    $hasS = ($sRaw -ne 'nil' -and $sRaw -ne '')
    # True per-unit C if from ALIB s (per-unit area)
    $cOneTrue = if ($hasS) { $cOrigF } else { $cOneBug }
    $cTotTrue = $cOneTrue * $m
    $disc = 16.0 * $CF * $CF + 4.0 * $CA * ($cOneTrue * 1e-15)
    $sideTrue = ([math]::Sqrt($disc) - 4.0 * $CF) / (2.0 * $CA) * 1e6
    if ($hasS -and $m -gt 1) {
        $mGt1Bug.Add([PSCustomObject]@{
            cell = $r.cell; inst = $r.inst; src_master = $r.src_master; src_s = $sRaw; m = $m
            bug_C_one_fF = $cOneBug; bug_C_tot_fF = [math]::Round($cOneBug * $m, 2); bug_side_um = $sideBug
            true_C_one_fF = [math]::Round($cOneTrue, 2); true_C_tot_fF = [math]::Round($cTotTrue, 2); true_side_um = [math]::Round($sideTrue, 4)
            shrink_factor = $m
        })
    }
    if ($sideBug -gt 0 -and $sideBug -lt 4.0) {
        $drcLt4.Add([PSCustomObject]@{
            cell = $r.cell; inst = $r.inst; m = $m; bug_side_um = $sideBug; true_side_um = [math]::Round($sideTrue, 4)
        })
    }
}

# 4. Aggregate resistor findings by subckt
$activeRes = @($resList | Where-Object { -not $_.dummy })
$dummyRes  = @($resList | Where-Object { $_.dummy })
$resBySub  = @{}
foreach ($grp in ($activeRes | Group-Object subckt)) {
    $resBySub[$grp.Name] = @($grp.Group | ForEach-Object {
        [PSCustomObject]@{
            inst = $_.inst; n1 = $_.n1; n2 = $_.n2; segL_u = $_.segL_u; segW_u = $_.segW_u; m = $_.m
            R_1k_ohm = $_.R_1k_ohm; R_50_ohm = $_.R_50_ohm
        }
    })
}

# 5. Summary JSON
$summary = [PSCustomObject]@{
    generated_at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ssK')
    sources = @{
        deck_2255v1_dc_greal = $deck255
        cap_audit_2255_v1    = $capCsv
    }
    deck_greal_stats = @{
        subckt_count     = $subBlocks.Count
        mos_total        = $mosList.Count
        cap_total        = $capDeckList.Count
        cap_stuck_4u     = @($capDeckList | Where-Object { $_.is_4u }).Count
        res_total        = $resList.Count
        res_active       = $activeRes.Count
        res_dummy_short  = $dummyRes.Count
    }
    cap_m_division_bug = @{
        total_csv_rows       = $capRows.Count
        affected_m_gt_1_rows = $mGt1Bug.Count
        bug_drc_lt_4um_rows  = $drcLt4.Count
        drc_lt_4um_details   = $drcLt4
        stage1_mdac_fb_caps  = @($mGt1Bug | Where-Object { $_.cell -eq 'PIPELINED_ADC_STAGE1' })
        all_affected_rows    = $mGt1Bug
    }
    active_resistors_by_subckt = $resBySub
}

$jsonPath = Join-Path $outDir 'mems_md_r3_forensic_audit.json'
$jsonStr  = $summary | ConvertTo-Json -Depth 8
[System.IO.File]::WriteAllText($jsonPath, $jsonStr.Replace("`r`n","`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))

Write-Output "=== AUDIT R3 COMPLETE ==="
Write-Output ("Deck MOS={0}, CAP={1} (stuck 4u={2}), RES={3} (active={4}, dummy={5})" -f $mosList.Count, $capDeckList.Count, $summary.deck_greal_stats.cap_stuck_4u, $resList.Count, $activeRes.Count, $dummyRes.Count)
Write-Output ("Cap CSV total={0}, m>1 bug affected={1}, bug side<4um={2}" -f $capRows.Count, $mGt1Bug.Count, $drcLt4.Count)
Write-Output "=== ACTIVE RESISTORS PER SUBCKT ==="
foreach ($k in ($resBySub.Keys | Sort-Object)) {
    Write-Output ("--- {0} ({1} active) ---" -f $k, $resBySub[$k].Count)
    foreach ($r in $resBySub[$k]) {
        Write-Output ("  {0,-6} ({1} <-> {2}) L={3}u W={4}u m={5} | R_now(1k)={6} ohm | R_orig(50)={7} ohm" -f $r.inst, $r.n1, $r.n2, $r.segL_u, $r.segW_u, $r.m, $r.R_1k_ohm, $r.R_50_ohm)
    }
}
Write-Output "=== CAP DRC <4u VIOLATIONS ==="
foreach ($d in $drcLt4) {
    Write-Output ("  {0}/{1} m={2}: bug_side={3}um -> true_side={4}um" -f $d.cell, $d.inst, $d.m, $d.bug_side_um, $d.true_side_um)
}
