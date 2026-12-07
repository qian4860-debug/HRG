# Forensic Audit Round 2 of MEMS_md Execution Artifacts (REPORT_A1_execution_20261207)
# Verifies:
#   1. deck_dc.scs & dc.log: Line-1 Spectre Title-Comment trap -> 0 A dead-chip false green light!
#   2. tb_deck.py --fix-power on netlist_2217_top.scs: how many degree>=2 internal netNNN sources get SHORTED to VDD!/G!!
#   3. tb_deck.py WHITELIST collision check across all subckts + missing BOOTSTRAP floating switches!
#   4. tb_fix_cap_from_s.il SRC_LIB=mypipe2255 & tbSI(oi~>m) bug: check exact m distribution of all 109 caps!
#   5. deck_dc.scs real checks: ad/as update verification, remaining 5p0v L<0.50um, remaining Trap-1/Trap-2, cap values!
#   6. tb_netlist_audit.py G2 per-file vs per-subckt bug & missing subckt-port edges!
#   7. tb_fix_s3.il syntax bug & partial 42/160 BOOTSTRAP1-only execution proof!
#
# Date: 2026-12-07 (Round 2)

$ErrorActionPreference = 'Stop'

# 1. Inspect deck_dc.scs and dc.log
$deckPath = 'G:\HRG_WA\MEMS_md\document\tb\results\gate0\deck_dc.scs'
$dcLogPath = 'G:\HRG_WA\MEMS_md\document\tb\results\gate0\dc.log'
$deckLines = [System.IO.File]::ReadAllLines($deckPath)
$dcLogRaw = [System.IO.File]::ReadAllText($dcLogPath)

$line1 = $deckLines[0]
$simLangLineIdx = -1
for ($i = 0; $i -lt [math]::Min(30, $deckLines.Length); $i++) {
    if ($deckLines[$i] -match '^\s*simulator\s+lang=spectre') { $simLangLineIdx = $i + 1; break }
}
$globalBeforeSimLang = ($line1 -match '^\s*global\b')
$onlyOneConnMatch = [regex]::Match($dcLogRaw, 'Only one connection to the following (\d+) nodes:([\s\S]*?)Further occurrences')
$maxIMatch = [regex]::Match($dcLogRaw, 'I:\s+I\(([^)]+)\)\s*=\s*([0-9\.eE+-]+\s*\S*)')
$convMatch = [regex]::Match($dcLogRaw, 'Convergence achieved in (\d+) iterations')
$dd1Warnings = ([regex]::Matches($dcLogRaw, 'dd1:int_c')).Count

# Check actual ad/as and cap and 5p0v and res in deck_dc.scs
$deckJoined = [regex]::Replace([System.IO.File]::ReadAllText($deckPath), "\\\r?\n\s*", " ")
$dLines = $deckJoined -split "\r?\n"
$mosRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+(nch_svt_iso_1p8v|pch_svt_iso_1p8v|nch_svt_iso_5p0v|pch_svt_iso_5p0v)\s+(.*)$'
$capRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+cap_mim_m3m4_1f\s+(.*)$'
$resRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+res_pp1_hsr_1k\S*\s+(.*)$'

$curSub = 'TOP'
$dMos = 0; $dMos50 = 0; $dMos50Lt05 = 0; $dAdMatchesFormula = 0; $dAdStale4p8OnNon10u = 0
$dWhitelistHits = @()
$whitelist = @('M450','M188','M189','M421','M1288','M1149','M1211')
$dCaps = 0; $dCapsIn1pF = 0
$dWlSwapped = @()
$dKeyRes = @()
$CA = 981.35e-6; $CF = 116.96e-12

foreach ($rawLn in $dLines) {
    $ln = $rawLn.Trim()
    if ($ln.StartsWith('subckt ')) { $curSub = ($ln -split '\s+')[1]; continue }
    if ($ln.StartsWith('ends ')) { $curSub = 'TOP'; continue }

    $mm = $mosRe.Match($ln)
    if ($mm.Success) {
        $dMos++
        $inst = $mm.Groups[1].Value
        $nets = ($mm.Groups[2].Value.Trim() -split '\s+')
        $dev = $mm.Groups[3].Value
        $rest = $mm.Groups[4].Value
        if ($whitelist -contains $inst) {
            $dWhitelistHits += "$curSub/$inst (B=$($nets[3]), S=$($nets[2]))"
        }
        if ($dev.EndsWith('5p0v')) {
            $dMos50++
            $lm = [regex]::Match($rest, 'length=([0-9\.eE+-]+)([unpm]?)')
            if ($lm.Success) {
                $lv = [double]$lm.Groups[1].Value * $(switch($lm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
                if ($lv -lt 0.49e-6) { $dMos50Lt05++ }
            }
        }
        $wm = [regex]::Match($rest, 'width=\(([0-9\.eE+-]+)([unpm]?)\)')
        $am = [regex]::Match($rest, 'ad=([0-9\.eE+-]+)([unpm]?)')
        if ($wm.Success -and $am.Success) {
            $wv = [double]$wm.Groups[1].Value * $(switch($wm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $av = [double]$am.Groups[1].Value * $(switch($am.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $expAd = $wv * 0.48e-6
            if ([math]::Abs($av - $expAd) / [math]::Max(1e-18, $expAd) -lt 0.02) { $dAdMatchesFormula++ }
            if ([math]::Abs($wv - 10e-6) -gt 0.2e-6 -and [math]::Abs($av - 4.8e-12) -lt 1e-14) { $dAdStale4p8OnNon10u++ }
        }
        $lm2 = [regex]::Match($rest, 'length=([0-9\.eE+-]+)([unpm]?)')
        if ($wm.Success -and $lm2.Success) {
            $wv2 = [double]$wm.Groups[1].Value * $(switch($wm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $lv2 = [double]$lm2.Groups[1].Value * $(switch($lm2.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            if ($wv2 -le 0.45e-6 -and $lv2 -ge 5.0e-6) { $dWlSwapped += "$curSub/$inst (W=$($wm.Groups[1].Value)$($wm.Groups[2].Value), L=$($lm2.Groups[1].Value)$($lm2.Groups[2].Value))" }
        }
        continue
    }
    $cm = $capRe.Match($ln)
    if ($cm.Success) {
        $dCaps++
        $rest = $cm.Groups[3].Value
        $lm = [regex]::Match($rest, '\bl=([0-9\.eE+-]+)([unpm]?)')
        $wm = [regex]::Match($rest, '\bw=([0-9\.eE+-]+)([unpm]?)')
        $mm2 = [regex]::Match($rest, '\bm=\((\d+)\)')
        if ($lm.Success -and $wm.Success) {
            $lv = [double]$lm.Groups[1].Value * $(switch($lm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $wv = [double]$wm.Groups[1].Value * $(switch($wm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $mv = if ($mm2.Success) { [double]$mm2.Groups[1].Value } else { 1.0 }
            $ctot = ($CA * $wv * $lv + 2.0 * $CF * ($wv + $lv)) * $mv
            if ($ctot -ge 0.95e-12 -and $ctot -le 1.20e-12) { $dCapsIn1pF++ }
        }
        continue
    }
    $rm = $resRe.Match($ln)
    if ($rm.Success -and ($curSub -eq 'SHA' -or $curSub -eq 'AMPLIFIER1')) {
        $inst = $rm.Groups[1].Value
        $rest = $rm.Groups[3].Value
        $lm = [regex]::Match($rest, 'segL=([0-9\.eE+-]+)([unpm]?)')
        $wm = [regex]::Match($rest, 'segW=([0-9\.eE+-]+)([unpm]?)')
        $mm2 = [regex]::Match($rest, '\bm=(\d+)')
        if ($lm.Success -and $wm.Success) {
            $lv = [double]$lm.Groups[1].Value * $(switch($lm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $wv = [double]$wm.Groups[1].Value * $(switch($wm.Groups[2].Value){'u'{1e-6}'n'{1e-9}'p'{1e-12}'m'{1e-3}default{1.0}})
            $mv = if ($mm2.Success) { [double]$mm2.Groups[1].Value } else { 1.0 }
            $rtot = [math]::Round(1000.0 * ($lv / $wv) / $mv, 1)
            if ($inst -in @('R70','R68','R67','R71','R90','R137','R236','R226','R244','R245','R246','R247')) {
                $dKeyRes += "$curSub/$inst=${rtot}ohm(m=$mv)"
            }
        }
    }
}

# 2. Simulate EXACTLY what tb_deck.py --fix-power does to netlist_2217_top.scs!
# Count how many MOS source nets matching ^net\d+$ have per-subckt degree >= 2 (REAL internal cascode/diff-pair/stacked nodes!) vs degree == 1 (dangling power rails)!
$n2217Path = 'G:\HRG_WA\MEMS_md\document\mypipe2217_project\document\netlist_2217_top.scs'
$n2217Joined = [regex]::Replace([System.IO.File]::ReadAllText($n2217Path), "\\\r?\n\s*", " ")
$n2217Lines = $n2217Joined -split "\r?\n"

$subNetDeg = @{}
$subPorts2217 = @{}
$curSub = 'TOP'
foreach ($rawLn in $n2217Lines) {
    $ln = $rawLn.Trim()
    if ($ln.StartsWith('subckt ')) {
        $toks = $ln -split '\s+'
        $curSub = $toks[1]
        $subNetDeg[$curSub] = @{}
        $subPorts2217[$curSub] = if ($toks.Length -gt 2) { $toks[2..($toks.Length-1)] } else { @() }
        foreach ($pt in $subPorts2217[$curSub]) { $subNetDeg[$curSub][$pt] = ($subNetDeg[$curSub][$pt] + 1) }
        continue
    }
    if ($ln.StartsWith('ends ')) { $curSub = 'TOP'; continue }
    $pm = [regex]::Match($ln, '^\S+\s+\(([^)]+)\)')
    if ($pm.Success) {
        if (-not $subNetDeg.ContainsKey($curSub)) { $subNetDeg[$curSub] = @{} }
        foreach ($nn in ($pm.Groups[1].Value.Trim() -split '\s+')) {
            $subNetDeg[$curSub][$nn] = ($subNetDeg[$curSub][$nn] + 1)
        }
    }
}

$curSub = 'TOP'
$srcAutoDeg1 = 0; $srcAutoDegGe2 = 0
$corruptedBySub = @{}
$corruptedExamples = @()
$wl2217Hits = @()
foreach ($rawLn in $n2217Lines) {
    $ln = $rawLn.Trim()
    if ($ln.StartsWith('subckt ')) { $curSub = ($ln -split '\s+')[1]; continue }
    if ($ln.StartsWith('ends ')) { $curSub = 'TOP'; continue }
    $mm = $mosRe.Match($ln)
    if ($mm.Success) {
        $inst = $mm.Groups[1].Value
        $nets = ($mm.Groups[2].Value.Trim() -split '\s+')
        $dev = $mm.Groups[3].Value
        if ($whitelist -contains $inst) { $wl2217Hits += "$curSub/$inst" }
        if ($nets.Length -ge 3) {
            $sNet = $nets[2]
            if (($whitelist -notcontains $inst) -and ($sNet -match '^net\d+$')) {
                $deg = $subNetDeg[$curSub][$sNet]
                if ($deg -eq 1) {
                    $srcAutoDeg1++
                } else {
                    $srcAutoDegGe2++
                    $corruptedBySub[$curSub] = ($corruptedBySub[$curSub] + 1)
                    if ($corruptedExamples.Count -lt 15 -and ($curSub -in @('SH_BIAS','AMP4','AMP5','BANDGAP','AMP18','SH_CMFB','nand2_s1_1','nor2_s1_1'))) {
                        $corruptedExamples += "$curSub/$inst ($dev): S=$sNet (deg=$deg) SHORTED to $(if($dev.StartsWith('nch')){'G!'}else{'VDD!'})"
                    }
                }
            }
        }
    }
}

# 3. Inspect m distribution of all 109 MIM caps in aud2255_parts.csv to test tb_fix_cap_from_s.il SRC_LIB=mypipe2255 + tbSI(oi~>m) bug!
$parts2255 = Import-Csv 'G:\HRG_WA\MEMS_md\document\tb\results\aud2255_parts.csv'
$mims2255 = @($parts2255 | Where-Object { $_.role -eq 'mim' })
$cDefault4u = $CA * (4e-6 * 4e-6) + 4.0 * $CF * 4e-6  # ~17.573 fF
$mHitsIfDefaultC = @()
$mDist = @{}
foreach ($p in $mims2255) {
    $sm = $p.p3.Trim('"')
    $mv = if ($sm -match '^[0-9\.]+$') { [int][double]$sm } else { 1 }
    $mDist[$mv] = ($mDist[$mv] + 1)
    $ctotIfDef = $mv * $cDefault4u
    if ($ctotIfDef -ge 0.95e-12 -and $ctotIfDef -le 1.20e-12) {
        $mHitsIfDefaultC += "$($p.cell)/$($p.inst) (m=$mv -> Ctot=$([math]::Round($ctotIfDef*1e12,3)) pF)"
    }
}

# Also check if mypipe2255 or mypipe2217 has any subckt instances with m > 1 (to evaluate tb_clone_lib.il property-drop risk)
$subWithMgt1_2255 = @()
$subWithMgt1_2217 = @()
foreach ($ln in ($n2217Lines)) {
    if ($ln -match '^\s*(?!M|R|C|D|Q|V|I)(\S+)\s+\([^)]+\)\s+(\S+)\s+.*\bm=(\d+)' -and [int]$Matches[3] -gt 1) {
        if ($Matches[2] -notmatch '^(nch|pch|cap_|res_|dio_|pnp_)') {
            $subWithMgt1_2217 += "$($Matches[1]) ($($Matches[2]) m=$($Matches[3]))"
        }
    }
}

$out = [ordered]@{
    generated_at = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    finding1_fake_dc_green_light = [ordered]@{
        deck_line1 = $line1
        simulator_lang_line = $simLangLineIdx
        global_on_line1_treated_as_title_comment = $globalBeforeSimLang
        dc_log_only_one_conn_nodes = if ($onlyOneConnMatch.Success) { [int]$onlyOneConnMatch.Groups[1].Value } else { 0 }
        dc_log_max_supply_current = if ($maxIMatch.Success) { "I($($maxIMatch.Groups[1].Value)) = $($maxIMatch.Groups[2].Value)" } else { 'unknown' }
        dc_log_iterations = if ($convMatch.Success) { [int]$convMatch.Groups[1].Value } else { -1 }
        dc_log_dd1_floating_warnings_printed = $dd1Warnings
        deck_mos_total = $dMos
        deck_mos_5p0v_total = $dMos50
        deck_mos_5p0v_L_lt_0p5um = $dMos50Lt05
        deck_ad_matches_0p48u_formula = $dAdMatchesFormula
        deck_ad_stale_4p8p_on_non10u = $dAdStale4p8OnNon10u
        deck_caps_total = $dCaps
        deck_caps_still_1pF = $dCapsIn1pF
        deck_key_degen_resistors_unfixed = $dKeyRes
        deck_whitelist_hits_2255 = $dWhitelistHits
        deck_wl_swapped_mos = $dWlSwapped
    }
    finding2_fix_power_2217_internal_node_shorting = [ordered]@{
        netlist_2217_auto_net_sources_deg1_true_dangling = $srcAutoDeg1
        netlist_2217_auto_net_sources_deg_ge2_INTERNAL_NODES_SHORTED = $srcAutoDegGe2
        affected_subckts_count = $corruptedBySub.Count
        top_corrupted_subckts = ($corruptedBySub.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 15 | ForEach-Object { "$($_.Key)=$($_.Value)" })
        examples = $corruptedExamples
        whitelist_hits_2217 = $wl2217Hits
    }
    finding3_cap_from_s_109_m_distribution_and_17p57fF_test = [ordered]@{
        total_2255_mims = $mims2255.Count
        pdk_default_4u_cap_fF = [math]::Round($cDefault4u * 1e15, 3)
        caps_falling_in_0p95_1p20pF_if_default_17p57fF_not_div_m = $mHitsIfDefaultC
        m_gt_50_caps = @($mims2255 | Where-Object { ([int][double]($_.p3.Trim('"'))) -ge 50 } | ForEach-Object { "$($_.cell)/$($_.inst) m=$($_.p3.Trim('"'))" })
    }
    finding4_tb_clone_subckt_m_gt_1_check = [ordered]@{
        subckt_insts_with_m_gt_1_in_2217 = $subWithMgt1_2217.Count
    }
}

$outDir = 'G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261207_r2'
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$outJson = Join-Path $outDir 'mems_md_r2_forensic_audit.json'
[System.IO.File]::WriteAllText($outJson, ($out | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))

Write-Output "=== SAVED: $outJson ==="
Write-Output "`n[F1: FAKE DC GREEN LIGHT]"
Write-Output "  Line 1 of deck_dc.scs : $line1"
Write-Output "  simulator lang line # : $simLangLineIdx  (global BEFORE simulator lang = $globalBeforeSimLang)"
Write-Output "  dc.log Only-1-conn    : $($out.finding1_fake_dc_green_light.dc_log_only_one_conn_nodes) nodes (VDD2!, VDD1!, P!, GND1!, G!)"
Write-Output "  dc.log max current    : $($out.finding1_fake_dc_green_light.dc_log_max_supply_current) (iterations=$($out.finding1_fake_dc_green_light.dc_log_iterations))"
Write-Output "  deck ad/as fixed      : $dAdMatchesFormula / $dMos (stale 4.8p on non-10u = $dAdStale4p8OnNon10u)"
Write-Output "  deck 5V L<0.5um       : $dMos50Lt05 / $dMos50 | caps ~1pF = $dCapsIn1pF / $dCaps"
Write-Output "  deck key resistors    : $($dKeyRes -join ', ')"
Write-Output "  deck WHITELIST hits   : $($dWhitelistHits -join ', ')"
Write-Output "  deck W/L swapped MOS  : $($dWlSwapped -join ', ')"

Write-Output "`n[F2: --fix-power CORRUPTION IN 2217]"
Write-Output "  True degree-1 dangling auto-net sources (real P0-1) : $srcAutoDeg1"
Write-Output "  INTERNAL degree>=2 netNNN sources SHORTED TO RAIL!! : $srcAutoDegGe2 across $($corruptedBySub.Count) subckts!"
Write-Output "  Top corrupted subckts : $($out.finding2_fix_power_2217_internal_node_shorting.top_corrupted_subckts -join ', ')"
Write-Output "  Examples:"
foreach ($ex in $corruptedExamples) { Write-Output "    - $ex" }

Write-Output "`n[F3: CAP_FROM_S 17.57fF * m HYPOTHESIS TEST]"
Write-Output "  If SRC_LIB=mypipe2255 read stale default ~17.57 fF & tbSI(m) returned nil:"
Write-Output "  Caps in [0.95, 1.20] pF : $($mHitsIfDefaultC.Count) -> $($mHitsIfDefaultC -join ', ')"
Write-Output "  All m>=50 caps in 2255  : $($out.finding3_cap_from_s_109_m_distribution_and_17p57fF_test.m_gt_50_caps -join ', ')"
