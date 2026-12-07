# Forensic Audit of MEMS_md Execution Artifacts (mypipe2217 / mypipe2255 / tb_pipe180)
# Checks:
#   1. Real Spectre netlists (netlist_2255_top.scs & netlist_2217_top.scs):
#      - 5V thick-oxide MOS with illegal L < 0.50 um!
#      - Floating B/ISO/SUB terminals (netN auto-nets with degree=1)!
#      - Wrongly tied B/ISO/SUB (e.g., ISO or SUB shorted to swinging source net or GND!)
#      - Exact power rail mapping per subckt (P vs VDD vs VDD1! vs VDD2! vs LVDD* vs SH_VH)
#      - MIM capacitors wiped to 1.00 pF default (l=31.8029u, w=31.8029u) & m>1 (1pF/m bug!)
#   2. Recursive multi-hop cross-cell oxygen-tier conflicts (catching wrapper blind spots like S_H_AMP -> SH_CMFB & AMP4/AMP5!)
#   3. Real res_pp1_hsr_1k instances in core analog blocks (SHA, AMP4, AMP5, AMP18, AMPLIFIER1, SH_BIAS, BANDGAP, REF_BUF)
#   4. Comparison of aud*_parts.csv against real Spectre netlists
#
# Date: 2026-12-07

$ErrorActionPreference = 'Stop'

function Analyze-Netlist {
    param([string]$Tag, [string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path)
    # Join Spectre line continuations
    $joined = [regex]::Replace($raw, "\\\r?\n\s*", " ")
    $lines = $joined -split "\r?\n"

    $curSub = 'TOP'
    $subMos = @{}          # subckt -> list of mos info
    $subRails = @{}        # subckt:oxide -> HashSet of rails
    $subNetCount = @{}     # subckt -> hashtable net -> degree
    $subInsts = @{}        # subckt -> list of child subckt names

    $mosTotal = 0; $n18 = 0; $p18 = 0; $n50 = 0; $p50 = 0
    $v50Llt05 = 0; $v50Llist = @{}
    $v18Llt018 = 0
    $mosAutoNetTail = 0; $mosAutoNetSubs = @{}
    $mosIsoEqSub = 0; $mosIsoEqS = 0; $mosSubNotGnd = 0; $mosSubEqSNotGnd = 0
    $capTotal = 0; $capExact1pF = 0; $capMgt1 = 0; $capExact1pFBySub = @{}
    $resTotal = 0
    $subPorts = @{}
    $globalLines = @()
    $subHasVdd = @{}; $subHasGnd = @{}; $subHasMos = @{}
    $subDlibMosCount = @{}; $subDlibDefaultCount = @{}
    $vddTokens = @('VDD','P','VDD1!','VDD2!','P!','LVDD1','LVDD2','LVDD3','LVDD4','SH_VH','AVDD','DVDD')
    $gndTokens = @('0','GND','G','G!','GND1!','AVSS','DVSS')
    $dlibNameRe = [regex]'^(inv|nand|nor|and|or|xor|xnor|buf|dff|lat|mux|trans|tie|clkbuf|tbuf|aoi|oai)[A-Za-z0-9_]*$'
    $w10Re = [regex]'width=\(10u\)'
    $l180Re = [regex]'length=180n\b'
    $staleAdAsRe = [regex]'ad=4\.8p\s+as=4\.8p\s+pd=20\.96u\s+ps=20\.96u'
    $mosStaleAdAs = 0
    $sampleSnippets = [ordered]@{}
    $wantSamples = @('SH_BIAS','AMP4','inv_s0_1','SHA','inv_s1_1','PIPELINED_ADC_STAGE1')

    $mosRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+(nch_svt_iso_1p8v|pch_svt_iso_1p8v|nch_svt_iso_5p0v|pch_svt_iso_5p0v)\s+(.*)$'
    $capRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+cap_mim_m3m4_1f\s+(.*)$'
    $resRe = [regex]'^(\S+)\s+\(([^)]+)\)\s+res_pp1_hsr_1k\S*\s+(.*)$'
    $lenRe = [regex]'length=([0-9\.eE+-]+)([unpm]?)'
    $mRe   = [regex]'m=\((\d+)\)'
    $railSet = @('VDD','P','GND','G','G!','VDD1!','VDD2!','P!','GND1!','LVDD1','LVDD2','LVDD3','LVDD4','SH_VH','0')
    $gndSet  = @('0','GND','G','G!','GND1!')

    # First pass: collect net degrees per subckt + parse devices
    foreach ($line in $lines) {
        $ln = $line.Trim()
        if ($ln.StartsWith('global ')) { $globalLines += $ln; continue }
        if ($ln.StartsWith('subckt ')) {
            $toks = $ln -split '\s+'
            $curSub = $toks[1]
            $subPorts[$curSub] = if ($toks.Length -gt 2) { $toks[2..($toks.Length-1)] } else { @() }
            if (-not $subNetCount.ContainsKey($curSub)) { $subNetCount[$curSub] = @{} }
            foreach ($pt in $subPorts[$curSub]) {
                $subNetCount[$curSub][$pt] = ($subNetCount[$curSub][$pt] + 1)
            }
            continue
        }
        if ($ln.StartsWith('ends ')) { $curSub = 'TOP'; continue }
        if ($ln -eq '' -or $ln.StartsWith('//') -or $ln.StartsWith('include ') -or $ln.StartsWith('simulator')) { continue }

        # Count net occurrences in any device/subckt call with (...)
        $pm = [regex]::Match($ln, '^\S+\s+\(([^)]+)\)')
        if ($pm.Success) {
            if (-not $subNetCount.ContainsKey($curSub)) { $subNetCount[$curSub] = @{} }
            $nc = $subNetCount[$curSub]
            foreach ($nn in ($pm.Groups[1].Value.Trim() -split '\s+')) {
                $nc[$nn] = ($nc[$nn] + 1)
                if ($vddTokens -contains $nn) { $subHasVdd[$curSub] = $true }
                if ($gndTokens -contains $nn) { $subHasGnd[$curSub] = $true }
            }
        }

        $mm = $mosRe.Match($ln)
        if ($mm.Success) {
            $mosTotal++
            $subHasMos[$curSub] = $true
            $inst = $mm.Groups[1].Value
            $nets = ($mm.Groups[2].Value.Trim() -split '\s+')
            $dev  = $mm.Groups[3].Value
            $rest = $mm.Groups[4].Value
            if ($wantSamples -contains $curSub) {
                if (-not $sampleSnippets.Contains($curSub)) { $sampleSnippets[$curSub] = @() }
                if ($sampleSnippets[$curSub].Count -lt 3) { $sampleSnippets[$curSub] += $ln }
            }
            if ($staleAdAsRe.IsMatch($rest)) { $mosStaleAdAs++ }
            if ($dlibNameRe.IsMatch($curSub)) {
                $subDlibMosCount[$curSub] = ($subDlibMosCount[$curSub] + 1)
                if ($w10Re.IsMatch($rest) -and $l180Re.IsMatch($rest)) {
                    $subDlibDefaultCount[$curSub] = ($subDlibDefaultCount[$curSub] + 1)
                }
            }
            $is50 = $dev.EndsWith('5p0v')
            $isN  = $dev.StartsWith('nch')
            if ($is50 -and $isN) { $n50++ } elseif ($is50) { $p50++ } elseif ($isN) { $n18++ } else { $p18++ }

            $lm = $lenRe.Match($rest)
            if ($lm.Success) {
                $v = [double]$lm.Groups[1].Value
                switch ($lm.Groups[2].Value) { 'u' { $v *= 1e-6 } 'n' { $v *= 1e-9 } 'p' { $v *= 1e-12 } 'm' { $v *= 1e-3 } }
                if ($is50 -and $v -lt 0.49e-6) {
                    $v50Llt05++
                    $v50Llist[$curSub] = ($v50Llist[$curSub] + 1)
                }
                if ((-not $is50) -and $v -lt 0.179e-6) { $v18Llt018++ }
            }

            # Pin order for nch_svt_iso_*: D G S B ISO SUB (6 pins)
            # Pin order for pch_svt_iso_*: D G S B SUB (5 pins)
            $sNet = if ($nets.Length -ge 3) { $nets[2] } else { '' }
            $bNet = if ($nets.Length -ge 4) { $nets[3] } else { '' }
            $tail = if ($nets.Length -ge 4) { $nets[3..($nets.Length-1)] } else { @() }
            $hasAuto = $false
            foreach ($tn in $tail) {
                if ($tn -match '^net\d+$') { $hasAuto = $true }
            }
            if ($hasAuto) {
                $mosAutoNetTail++
                $mosAutoNetSubs[$curSub] = ($mosAutoNetSubs[$curSub] + 1)
            }
            if ($isN -and $nets.Length -ge 6) {
                $isoNet = $nets[4]; $subNet = $nets[5]
                if ($isoNet -eq $subNet) { $mosIsoEqSub++ }
                if ($isoNet -eq $sNet)   { $mosIsoEqS++ }
                if ($gndSet -notcontains $subNet) { $mosSubNotGnd++ }
                if (($subNet -eq $sNet) -and ($gndSet -notcontains $sNet)) { $mosSubEqSNotGnd++ }
            } elseif ((-not $isN) -and $nets.Length -ge 5) {
                $subNet = $nets[4]
                if ($gndSet -notcontains $subNet) { $mosSubNotGnd++ }
                if (($subNet -eq $sNet) -and ($gndSet -notcontains $sNet)) { $mosSubEqSNotGnd++ }
            }

            $rkey = "$curSub|$($dev.Substring($dev.Length-4))"
            if (-not $subRails.ContainsKey($rkey)) { $subRails[$rkey] = @{} }
            foreach ($nn in $nets) {
                if ($railSet -contains $nn) { $subRails[$rkey][$nn] = $true }
            }
            continue
        }

        $cm = $capRe.Match($ln)
        if ($cm.Success) {
            $capTotal++
            $rest = $cm.Groups[3].Value
            if ($rest.Contains('l=31.8029u') -and $rest.Contains('w=31.8029u')) {
                $capExact1pF++
                $capExact1pFBySub[$curSub] = ($capExact1pFBySub[$curSub] + 1)
            }
            $mval = $mRe.Match($rest)
            if ($mval.Success -and ([int]$mval.Groups[1].Value -gt 1)) { $capMgt1++ }
            continue
        }

        if ($resRe.IsMatch($ln)) { $resTotal++ }
    }

    # Count degree-1 auto-nets (TRUE floating nodes!) inside MOS B/ISO/SUB
    $trueFloatNodes = 0
    $trueFloatSubs = @{}
    foreach ($sk in $subNetCount.Keys) {
        $nc = $subNetCount[$sk]
        foreach ($nk in $nc.Keys) {
            if (($nk -match '^net\d+$') -and ($nc[$nk] -eq 1)) {
                $trueFloatNodes++
                $trueFloatSubs[$sk] = ($trueFloatSubs[$sk] + 1)
            }
        }
    }

    # Extract key analog subckt supply rails
    $keyPrefixes = @('SHA|','INPUT_SH|','AMPLIFIER1|','AMP1|','AMP2|','AMP3|','AMP4|','AMP5|','AMP6|','AMP7|','AMP18|','AMP19|','SH_AMP|','SH_BIAS|','SH_CMFB|','S_H_AMP|','BANDGAP|','REF_BUF|','FLEXIBLE_REFERENCE|','REFERENCE_CIRCUIT|','VCMFB1|','CMFB|','FIRST_PIPELINED','SECOND_PIPELINED','DAC1|','RESIDUE_CALCULUS1|','RANGE_SELECT|','DIFF_AMP|','BIAS1|','BIAS2|','BOOTSTRAP|','BOOTSTRAP1|','SCK_BOOTSTRAP|','HCK_BOOTSTRAP|','VBIAS_CELL|','VBIAS_8|','STAND_BY_CIRCUIT|','CHARGE_PUMP_2|','COMP_4|')
    $keyRailSummary = [ordered]@{}
    foreach ($rk in ($subRails.Keys | Sort-Object)) {
        $match = $false
        foreach ($kp in $keyPrefixes) { if ($rk.StartsWith($kp)) { $match = $true; break } }
        if ($match) {
            $keyRailSummary[$rk] = (($subRails[$rk].Keys | Sort-Object) -join ',')
        }
    }

    # Compute power/ground rail disconnection stats across MOS subckts
    $mosSubs = @($subHasMos.Keys | Sort-Object)
    $noVddSubs = @($mosSubs | Where-Object { -not $subHasVdd.ContainsKey($_) })
    $noGndSubs = @($mosSubs | Where-Object { -not $subHasGnd.ContainsKey($_) })
    $noBothSubs = @($mosSubs | Where-Object { (-not $subHasVdd.ContainsKey($_)) -and (-not $subHasGnd.ContainsKey($_)) })
    $dlibTotalSubs = $subDlibMosCount.Count
    $dlibAllDefSubs = 0
    $dlibTotalMos = 0; $dlibDefMos = 0
    foreach ($dk in $subDlibMosCount.Keys) {
        $totm = [int]$subDlibMosCount[$dk]
        $defm = [int]$subDlibDefaultCount[$dk]
        $dlibTotalMos += $totm; $dlibDefMos += $defm
        if ($totm -gt 0 -and $totm -eq $defm) { $dlibAllDefSubs++ }
    }

    return [ordered]@{
        tag = $Tag
        subckts_total = $subPorts.Count
        mos_subckts_total = $mosSubs.Count
        global_lines = $globalLines
        mos_subckts_missing_vdd = $noVddSubs.Count
        mos_subckts_missing_vdd_pct = [math]::Round(100.0 * $noVddSubs.Count / [math]::Max(1, $mosSubs.Count), 1)
        mos_subckts_missing_gnd = $noGndSubs.Count
        mos_subckts_missing_gnd_pct = [math]::Round(100.0 * $noGndSubs.Count / [math]::Max(1, $mosSubs.Count), 1)
        mos_subckts_missing_both_vdd_gnd = $noBothSubs.Count
        mos_subckts_missing_both_pct = [math]::Round(100.0 * $noBothSubs.Count / [math]::Max(1, $mosSubs.Count), 1)
        dlib_subckts_total = $dlibTotalSubs
        dlib_subckts_100pct_default_10u_180n = $dlibAllDefSubs
        dlib_mos_total = $dlibTotalMos
        dlib_mos_default_10u_180n = $dlibDefMos
        mos_stale_default_ad_as_4p8p = $mosStaleAdAs
        mos_stale_default_ad_as_pct = [math]::Round(100.0 * $mosStaleAdAs / [math]::Max(1, $mosTotal), 1)
        mos_total = $mosTotal
        n18 = $n18; p18 = $p18; n50 = $n50; p50 = $p50
        v50_L_lt_0p5um = $v50Llt05
        v50_L_lt_0p5um_pct = [math]::Round(100.0 * $v50Llt05 / [math]::Max(1, $n50 + $p50), 1)
        v50_L_lt_0p5um_subckts = $v50Llist.Count
        v50_L_lt_0p5um_top = ($v50Llist.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 | ForEach-Object { "$($_.Key)=$($_.Value)" })
        mos_with_auto_net_on_B_ISO_SUB = $mosAutoNetTail
        true_degree1_floating_auto_nets = $trueFloatNodes
        true_degree1_floating_subckts = $trueFloatSubs.Count
        true_degree1_floating_top = ($trueFloatSubs.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 10 | ForEach-Object { "$($_.Key)=$($_.Value)" })
        nmos_ISO_shorted_to_SUB = $mosIsoEqSub
        nmos_ISO_shorted_to_S = $mosIsoEqS
        mos_SUB_not_tied_to_GND = $mosSubNotGnd
        mos_SUB_tied_to_swinging_S = $mosSubEqSNotGnd
        cap_total = $capTotal
        cap_wiped_to_exact_1pF_31p8029u = $capExact1pF
        cap_wiped_1pF_pct = [math]::Round(100.0 * $capExact1pF / [math]::Max(1, $capTotal), 1)
        cap_m_gt_1_affected_by_1pF_div_m = $capMgt1
        cap_1pF_top_subckts = ($capExact1pFBySub.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 | ForEach-Object { "$($_.Key)=$($_.Value)" })
        res_total = $resTotal
        key_subckt_rails = $keyRailSummary
        sample_netlist_snippets = $sampleSnippets
    }
}

function Analyze-RecursiveOxide {
    param([string]$Tag, [string]$CellsCsv, [string]$PartsCsv)
    $cells = Import-Csv -LiteralPath $CellsCsv
    $parts = Import-Csv -LiteralPath $PartsCsv

    $direct18 = @{}; $direct50 = @{}
    foreach ($c in $cells) {
        $direct18[$c.cell] = ([int]$c.n18 -gt 0)
        $direct50[$c.cell] = ([int]$c.n50 -gt 0)
    }
    $adj = @{}
    foreach ($p in $parts) {
        if ($p.role -eq 'sub') {
            if (-not $adj.ContainsKey($p.cell)) { $adj[$p.cell] = @() }
            if ($adj[$p.cell] -notcontains $p.p2) { $adj[$p.cell] += $p.p2 }
        }
    }
    # Transitive closure: which cells contain BOTH 1.8V and 5.0V descendants (including zero-MOS wrappers like S_H_AMP!)
    $rec18 = @{}; $rec50 = @{}
    foreach ($k in $direct18.Keys) { $rec18[$k] = $direct18[$k]; $rec50[$k] = $direct50[$k] }
    for ($iter = 0; $iter -lt 12; $iter++) {
        foreach ($par in $adj.Keys) {
            foreach ($ch in $adj[$par]) {
                if ($rec18[$ch]) { $rec18[$par] = $true }
                if ($rec50[$ch]) { $rec50[$par] = $true }
            }
        }
    }
    # Find zero-MOS wrapper cells that mix 1.8V and 5.0V children (MISSED by 1-hop tb_audit_report.py!)
    $missedWrappers = @()
    foreach ($c in $cells) {
        $cn = $c.cell
        if (([int]$c.n18 -eq 0) -and ([int]$c.n50 -eq 0) -and $rec18[$cn] -and $rec50[$cn]) {
            $chInfo = @()
            if ($adj.ContainsKey($cn)) {
                foreach ($ch in $adj[$cn]) {
                    $ox = if ($rec18[$ch] -and $rec50[$ch]) { 'MIX' } elseif ($rec50[$ch]) { '5V' } elseif ($rec18[$ch]) { '1.8V' } else { 'NONE' }
                    if ($ox -ne 'NONE') { $chInfo += "${ch}(${ox})" }
                }
            }
            $missedWrappers += "$cn -> [$($chInfo -join ', ')]"
        }
    }
    # Also find non-wrapper parents whose direct child is a wrapper carrying opposite oxide!
    $missedIndirect = @()
    foreach ($par in $adj.Keys) {
        $p18 = $direct18[$par]; $p50 = $direct50[$par]
        if (-not ($p18 -xor $p50)) { continue }
        foreach ($ch in $adj[$par]) {
            if ($direct18[$ch] -or $direct50[$ch]) { continue } # already seen by 1-hop
            if ($p50 -and $rec18[$ch]) { $missedIndirect += "$par(5V) -> $ch(wrapper w/ 1.8V)" }
            if ($p18 -and $rec50[$ch]) { $missedIndirect += "$par(1.8V) -> $ch(wrapper w/ 5V)" }
        }
    }

    # Check exact resistor values in key core analog blocks from parts CSV
    $coreCells = @('SHA','AMP3','AMP4','AMP5','AMP6','AMPLIFIER1','AMP18','SH_BIAS','BANDGAP','REF_BUF','DIFF_AMP','BIAS1','BIAS2','CMFB','RANGE_SELECT')
    $coreRes = @()
    foreach ($p in $parts) {
        if ($p.role -eq 'res' -and ($coreCells -contains $p.cell)) {
            $sw = $p.p1.Trim('"'); $sl = $p.p2.Trim('"'); $sm = $p.p3.Trim('"')
            if ($sw -match '^([0-9\.]+)([unpm]?)$') { $w = [double]$Matches[1] * $(switch($Matches[2]){'u'{1e-6}'n'{1e-9}'m'{1e-3}default{1.0}}) } else { continue }
            if ($sl -match '^([0-9\.]+)([unpm]?)$') { $l = [double]$Matches[1] * $(switch($Matches[2]){'u'{1e-6}'n'{1e-9}'m'{1e-3}default{1.0}}) } else { continue }
            $m = if ($sm -match '^[0-9\.]+$') { [double]$sm } else { 1.0 }
            $rtot = 1000.0 * ($l / $w) / $m
            $coreRes += [ordered]@{ cell=$p.cell; inst=$p.inst; w=$sw; l=$sl; m=$m; R_tot_ohm=[math]::Round($rtot, 1) }
        }
    }

    # Exact MIM total capacitance audit (proving 100.0% wiped to ~1.00 pF!)
    $CA = 981.35e-6; $CF = 116.96e-12
    $mimTotal = 0; $mimExact1pF_m1 = 0; $mimMgt1 = 0; $mimIn1pFBand = 0
    $minCtot = 1e9; $maxCtot = 0.0
    $cellCtotReal = @{}; $cellCtotBuggyNoM = @{}
    foreach ($p in $parts) {
        if ($p.role -eq 'mim') {
            $sw = $p.p1.Trim('"'); $sl = $p.p2.Trim('"'); $sm = $p.p3.Trim('"')
            if ($sw -match '^([0-9\.eE+-]+)([unpm]?)$') { $w = [double]$Matches[1] * $(switch($Matches[2]){'u'{1e-6}'n'{1e-9}'m'{1e-3}default{1.0}}) } else { continue }
            if ($sl -match '^([0-9\.eE+-]+)([unpm]?)$') { $l = [double]$Matches[1] * $(switch($Matches[2]){'u'{1e-6}'n'{1e-9}'m'{1e-3}default{1.0}}) } else { continue }
            $m = if ($sm -match '^[0-9\.]+$') { [double]$sm } else { 1.0 }
            $cOne = $CA * $w * $l + 2.0 * $CF * ($w + $l)
            $cTot = $cOne * $m
            $mimTotal++
            if ($m -gt 1.0) { $mimMgt1++ } else { if ($sw -eq '31.8029u' -and $sl -eq '31.8029u') { $mimExact1pF_m1++ } }
            if ($cTot -ge 0.95e-12 -and $cTot -le 1.15e-12) { $mimIn1pFBand++ }
            if ($cTot -lt $minCtot) { $minCtot = $cTot }
            if ($cTot -gt $maxCtot) { $maxCtot = $cTot }
            $cellCtotReal[$p.cell] = ($cellCtotReal[$p.cell] + $cTot)
            $cellCtotBuggyNoM[$p.cell] = ($cellCtotBuggyNoM[$p.cell] + $cOne)
        }
    }
    $mimCellCompare = @()
    foreach ($kv in ($cellCtotReal.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8)) {
        $mimCellCompare += [ordered]@{
            cell = $kv.Key
            C_tot_real_pF = [math]::Round($kv.Value * 1e12, 2)
            C_tot_report_bug_no_m_pF = [math]::Round($cellCtotBuggyNoM[$kv.Key] * 1e12, 2)
        }
    }

    return [ordered]@{
        tag = $Tag
        missed_zero_mos_wrappers_mixing_oxides = $missedWrappers
        missed_indirect_parent_to_wrapper_conflicts = $missedIndirect
        mim_audit = [ordered]@{
            total_mim_instances = $mimTotal
            exact_31p8029u_m1_count = $mimExact1pF_m1
            m_gt_1_count = $mimMgt1
            C_tot_in_0p95_to_1p15_pF_count = $mimIn1pFBand
            C_tot_in_1pF_band_pct = [math]::Round(100.0 * $mimIn1pFBand / [math]::Max(1, $mimTotal), 2)
            min_C_tot_pF = [math]::Round($minCtot * 1e12, 4)
            max_C_tot_pF = [math]::Round($maxCtot * 1e12, 4)
            top_cells_real_vs_report_bug = $mimCellCompare
        }
        core_analog_res_count = $coreRes.Count
        core_analog_res_sample = ($coreRes | Sort-Object { $_.cell }, { $_.R_tot_ohm } | Select-Object -First 50)
    }
}

$res = [ordered]@{
    generated_at = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    netlist_2255 = Analyze-Netlist 'mypipe2255' 'G:\HRG_WA\MEMS_md\document\mypipe2255_project\document\netlist_2255_top.scs'
    netlist_2217 = Analyze-Netlist 'mypipe2217' 'G:\HRG_WA\MEMS_md\document\mypipe2217_project\document\netlist_2217_top.scs'
    recursive_2255 = Analyze-RecursiveOxide 'mypipe2255' 'G:\HRG_WA\MEMS_md\document\tb\results\aud2255_cells.csv' 'G:\HRG_WA\MEMS_md\document\tb\results\aud2255_parts.csv'
    recursive_2217 = Analyze-RecursiveOxide 'mypipe2217' 'G:\HRG_WA\MEMS_md\document\tb\results\aud2217_cells.csv' 'G:\HRG_WA\MEMS_md\document\tb\results\aud2217_parts.csv'
}

$outJson = 'G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261207\mems_md_forensic_audit.json'
$jsonStr = $res | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($outJson, $jsonStr, [System.Text.UTF8Encoding]::new($false))

Write-Output "=== SAVED: $outJson ==="
foreach ($k in @('netlist_2255','netlist_2217')) {
    $d = $res[$k]
    Write-Output "`n[$($d.tag)] subckts=$($d.subckts_total) (MOS_subs=$($d.mos_subckts_total)) | MOS=$($d.mos_total) (1.8V=$($d.n18+$d.p18), 5V=$($d.n50+$d.p50))"
    Write-Output "  GLOBAL lines: $($d.global_lines -join ' ; ')"
    Write-Output "  POWER/GND DISCONNECTION: NO_VDD=$($d.mos_subckts_missing_vdd)/$($d.mos_subckts_total) ($($d.mos_subckts_missing_vdd_pct)%) | NO_GND=$($d.mos_subckts_missing_gnd)/$($d.mos_subckts_total) ($($d.mos_subckts_missing_gnd_pct)%) | NO_BOTH=$($d.mos_subckts_missing_both_vdd_gnd)/$($d.mos_subckts_total) ($($d.mos_subckts_missing_both_pct)%)"
    Write-Output "  DLIB default 10u/180n: $($d.dlib_subckts_100pct_default_10u_180n)/$($d.dlib_subckts_total) subckts ($($d.dlib_mos_default_10u_180n)/$($d.dlib_mos_total) MOS)"
    Write-Output "  STALE DEFAULT AD/AS (4.8p/20.96u): $($d.mos_stale_default_ad_as_4p8p)/$($d.mos_total) ($($d.mos_stale_default_ad_as_pct)%)"
    Write-Output "  5V MOS w/ ILLEGAL L<0.50um: $($d.v50_L_lt_0p5um)/$($d.n50+$d.p50) ($($d.v50_L_lt_0p5um_pct)%) across $($d.v50_L_lt_0p5um_subckts) subckts"
    Write-Output "  MOS w/ auto-net on B/ISO/SUB: $($d.mos_with_auto_net_on_B_ISO_SUB)/$($d.mos_total) | TRUE degree-1 floating nodes: $($d.true_degree1_floating_auto_nets) across $($d.true_degree1_floating_subckts) subckts"
}
foreach ($rk in @('recursive_2255','recursive_2217')) {
    $m = $res[$rk].mim_audit
    Write-Output "`n[$($res[$rk].tag) MIM WIPE PROOF] total=$($m.total_mim_instances) | C_tot in [0.95,1.15]pF=$($m.C_tot_in_0p95_to_1p15_pF_count) ($($m.C_tot_in_1pF_band_pct)%) | range=[$($m.min_C_tot_pF), $($m.max_C_tot_pF)] pF | m1_31.8u=$($m.exact_31p8029u_m1_count), m>1=$($m.m_gt_1_count)"
    foreach ($c in $m.top_cells_real_vs_report_bug) {
        Write-Output "    $($c.cell): real=$($c.C_tot_real_pF) pF vs REPORT(no *m)=$($c.C_tot_report_bug_no_m_pF) pF"
    }
}
Write-Output "`n[RECURSIVE OXIDE BLIND SPOTS]"
Write-Output "  2255 missed wrappers: $($res.recursive_2255.missed_zero_mos_wrappers_mixing_oxides -join ' ; ')"
Write-Output "  2255 missed indirect: $($res.recursive_2255.missed_indirect_parent_to_wrapper_conflicts -join ' ; ')"
Write-Output "  2217 missed wrappers: $($res.recursive_2217.missed_zero_mos_wrappers_mixing_oxides -join ' ; ')"
Write-Output "  2217 missed indirect: $($res.recursive_2217.missed_indirect_parent_to_wrapper_conflicts -join ' ; ')"
