#Requires -Version 5.1
<#
  In-place replacement of Page 6 (Fig6_Architecture) in TCASII_v4_en_figures.vsdx
  following the top-level + 3-panel zoom-in layout of new_arc.png,
  populated strictly with v4_en 10x256 DSP-Packed BG-Sparse Core (u_dut) modules.
  Pages 1-5 and 7 are left completely untouched.
#>

$ErrorActionPreference = 'Stop'
$MM_PER_IN = 25.4
$times = [char]0x00D7

$vsdx       = "d:\visio\vla_tcas2\agt\v4_en\visio\TCASII_v4_en_figures.vsdx"
$figPdf     = "d:\visio\vla_tcas2\agt\v4_en\figures\fig6_architecture.pdf"
$figPng     = "d:\visio\vla_tcas2\agt\v4_en\figures\fig6_architecture.png"
$prevPng    = "d:\visio\vla_tcas2\agt\v4_en\visio\previews\Fig6_Architecture.png"
$mergedPdf  = "d:\visio\vla_tcas2\agt\v4_en\visio\TCASII_v4_en_figures.pdf"

$W_MM = 204.0
$H_MM = 186.0

function To-In([double]$mm) { return $mm / $MM_PER_IN }
function Y-Vis([double]$yMm) { return To-In ($H_MM - $yMm) }
function RGB([string]$hex) {
    $h = $hex.TrimStart('#')
    return "RGB($([Convert]::ToInt32($h.Substring(0,2),16)),$([Convert]::ToInt32($h.Substring(2,2),16)),$([Convert]::ToInt32($h.Substring(4,2),16)))"
}
function Cell($s, [string]$n, [string]$f) { $s.CellsU($n).FormulaU = $f }

function Style-Txt($s, [double]$pt=8.0, [string]$col="#1A222D", [bool]$bold=$false, [string]$ha="center", [string]$va="middle") {
    Cell $s "Char.Font"  'FONT("Arial")'
    Cell $s "Char.Size"  "$pt pt"
    Cell $s "Char.Color" (RGB $col)
    Cell $s "Char.Style" $(if($bold){"1"}else{"0"})
    $hm = @{left=0;center=1;right=2}; $vm = @{top=0;middle=1;bottom=2}
    Cell $s "Para.HorzAlign" "$($hm[$ha])"
    Cell $s "VerticalAlign"  "$($vm[$va])"
}

function Box($p, [double]$x, [double]$y, [double]$w, [double]$h,
    [string]$txt="", [string]$fill="#FFFFFF", [string]$stroke="#1F2937",
    [double]$sw=1.0, [int]$pat=1, [double]$rnd=0.0, [double]$pt=8.0,
    [string]$tc="#1A222D", [bool]$bold=$false, [string]$ha="center", [string]$va="middle", [double]$pad=0.7) {
    $s = $p.DrawRectangle((To-In $x), (Y-Vis ($y+$h)), (To-In ($x+$w)), (Y-Vis $y))
    if ($fill -eq "none") { Cell $s "FillPattern" "0" } else { Cell $s "FillPattern" "1"; Cell $s "FillForegnd" (RGB $fill) }
    if ($stroke -eq "none" -or $sw -le 0) { Cell $s "LinePattern" "0" } else {
        Cell $s "LinePattern" "$pat"; Cell $s "LineColor" (RGB $stroke); Cell $s "LineWeight" "$sw pt"
    }
    if ($rnd -gt 0) { Cell $s "Rounding" "$([math]::Round((To-In $rnd),5)) in" }
    $pi = [math]::Round((To-In $pad),5)
    Cell $s "LeftMargin" "$pi in"; Cell $s "RightMargin" "$pi in"
    Cell $s "TopMargin"  "$pi in"; Cell $s "BottomMargin" "$pi in"
    if ($txt -ne "") { $s.Text = $txt; Style-Txt $s $pt $tc $bold $ha $va }
    return $s
}

function Txt($p, [double]$x, [double]$y, [double]$w, [double]$h, [string]$txt,
    [double]$pt=8.0, [string]$col="#1A222D", [bool]$bold=$false, [string]$ha="center", [string]$va="middle", [double]$ang=0) {
    $s = Box $p $x $y $w $h -txt $txt -fill "none" -stroke "none" -sw 0 -pt $pt -tc $col -bold $bold -ha $ha -va $va -pad 0.1
    if ($ang -ne 0) { Cell $s "Angle" "$ang deg" }
    return $s
}

function Line($p, [double]$x1, [double]$y1, [double]$x2, [double]$y2,
    [string]$col="#1F2937", [double]$sw=1.0, [int]$pat=1, [int]$ba=0, [int]$ea=0, [int]$asz=2) {
    $s = $p.DrawLine((To-In $x1), (Y-Vis $y1), (To-In $x2), (Y-Vis $y2))
    Cell $s "LineColor" (RGB $col); Cell $s "LineWeight" "$sw pt"; Cell $s "LinePattern" "$pat"
    if ($ba -gt 0) { Cell $s "BeginArrow" "$ba"; Cell $s "BeginArrowSize" "$asz" }
    if ($ea -gt 0) { Cell $s "EndArrow" "$ea"; Cell $s "EndArrowSize" "$asz" }
    return $s
}

function Poly($p, [double[]]$mm, [string]$col="#1F2937", [double]$sw=1.0, [int]$pat=1, [int]$ea=0, [int]$asz=2) {
    [double[]]$xy = New-Object 'double[]' $mm.Length
    for ($i=0; $i -lt $mm.Length; $i+=2) { $xy[$i]=To-In $mm[$i]; $xy[$i+1]=Y-Vis $mm[$i+1] }
    $s = $p.DrawPolyline($xy, 8)
    Cell $s "LineColor" (RGB $col); Cell $s "LineWeight" "$sw pt"; Cell $s "LinePattern" "$pat"; Cell $s "FillPattern" "0"
    if ($ea -gt 0) { Cell $s "EndArrow" "$ea"; Cell $s "EndArrowSize" "$asz" }
    return $s
}

function Dot($p, [double]$cx, [double]$cy, [double]$r=0.95, [string]$fill="#1F2937", [string]$stroke="none", [double]$sw=0, [string]$txt="", [double]$pt=7.5) {
    $s = $p.DrawOval((To-In ($cx-$r)), (Y-Vis ($cy+$r)), (To-In ($cx+$r)), (Y-Vis ($cy-$r)))
    Cell $s "FillPattern" "1"; Cell $s "FillForegnd" (RGB $fill)
    if ($stroke -eq "none" -or $sw -le 0) { Cell $s "LinePattern" "0" } else { Cell $s "LinePattern" "1"; Cell $s "LineColor" (RGB $stroke); Cell $s "LineWeight" "$sw pt" }
    if ($txt -ne "") { $s.Text = $txt; Style-Txt $s $pt "#1A222D" $true "center" "middle" }
    return $s
}

function IOPad($p, [double]$cx, [double]$cy, [double]$sz=4.6) {
    $x = $cx - $sz/2; $y = $cy - $sz/2
    Box $p $x $y $sz $sz -fill "#FFFFFF" -stroke "#1F2937" -sw 1.0 | Out-Null
    Line $p $x $y ($x+$sz) ($y+$sz) -col "#1F2937" -sw 0.75 | Out-Null
    Line $p ($x+$sz) $y $x ($y+$sz) -col "#1F2937" -sw 0.75 | Out-Null
}

function BusSlash($p, [double]$cx, [double]$cy, [double]$d=1.3) {
    Line $p ($cx-$d) ($cy-$d) ($cx+$d) ($cy+$d) -col "#1F2937" -sw 0.85 | Out-Null
}

function MuxTrap($p, [double]$x, [double]$y, [double]$w, [double]$h, [string]$fill="#D8E2EC") {
    # Vertical trapezoid wider on left, narrower on right (standard 2:1 / N:1 MUX)
    $t = $h * 0.22
    [double[]]$pts = @(
        (To-In $x), (Y-Vis $y),
        (To-In ($x+$w)), (Y-Vis ($y+$t)),
        (To-In ($x+$w)), (Y-Vis ($y+$h-$t)),
        (To-In $x), (Y-Vis ($y+$h)),
        (To-In $x), (Y-Vis $y)
    )
    $s = $p.DrawPolyline($pts, 0)
    Cell $s "FillPattern" "1"; Cell $s "FillForegnd" (RGB $fill)
    Cell $s "LinePattern" "1"; Cell $s "LineColor" (RGB "#1F2937"); Cell $s "LineWeight" "0.9 pt"
    return $s
}

# ------------------------------------------------------------------ Backup & Open
$bak = "$vsdx.bak_fig6"
Copy-Item $vsdx $bak -Force

$app = New-Object -ComObject Visio.Application
$app.Visible = $false
$app.AlertResponse = 1
$app.ScreenUpdating = 0

try {
    $doc = $app.Documents.Open($vsdx)
    $p = $doc.Pages.ItemU("Fig6_Architecture")

    # Clear ONLY Page 6
    for ($i = $p.Shapes.Count; $i -ge 1; $i--) {
        $p.Shapes.Item($i).Delete()
    }
    Cell $p.PageSheet "PageWidth"  "$([math]::Round((To-In $W_MM),5)) in"
    Cell $p.PageSheet "PageHeight" "$([math]::Round((To-In $H_MM),5)) in"
    Cell $p.PageSheet "LinePattern" "0"

    # ==================== TOP TITLE ====================
    Txt $p 4 2.5 196 6.2 "u_dut Core Architecture: DSP-Packed BG-Sparse GEMM Accelerator (VC709, 200 MHz, 6-CR)" -pt 9.8 -bold $true | Out-Null

    # ==================== MAIN CHIP BOUNDARY ====================
    Box $p 7 10 190 98 -fill "#FFFFFF" -stroke "#1F2937" -sw 1.4 | Out-Null

    # I/O Pads on boundary
    IOPad $p 7 19.5
    IOPad $p 7 69.5
    IOPad $p 197 98.5

    # --- Top Bar: Resident W4 / KV-INT4 Half-Buffer BRAM ---
    Box $p 14 14 176 11 -fill "#F1F3F6" -stroke "#1F2937" -sw 1.0 -txt "Resident W4 / KV-INT4 Half-Buffer BRAM (128-B Write, 8${times}32 Ch Groups)" -pt 8.8 -bold $true | Out-Null
    Line $p 9.3 19.5 14 19.5 -sw 1.0 -ea 4 -asz 2 | Out-Null

    # --- Left Middle: Tile & Plane Scheduler (Light Green) ---
    Box $p 14 57 22 25 -fill "#EBF5E5" -stroke "#1F2937" -sw 1.0 -txt "Tile &`nPlane`nScheduler`n(Reuse /`nHandshake)" -pt 7.4 -bold $true | Out-Null
    Line $p 9.3 69.5 14 69.5 -sw 1.0 -ea 4 -asz 2 | Out-Null
    # Weight Addr. up to Weight BRAM
    Line $p 25 57 25 25 -sw 0.95 -ea 4 -asz 2 | Out-Null
    Txt $p 26.2 37 22 5 "Weight Addr." -pt 7.4 -ha "left" | Out-Null
    # IA Addr. down to IA BRAM
    Line $p 25 82 25 93 -sw 0.95 -ea 4 -asz 2 | Out-Null
    Txt $p 26.2 84.5 16 7.5 "IA`nAddr." -pt 7.2 -ha "left" | Out-Null

    # --- Mid-Left: 16-K Window Compensated BG Zero Detector (Light Blue) ---
    Box $p 41 57 35 25 -fill "#E4F0F8" -stroke "#1F2937" -sw 1.0 | Out-Null
    Txt $p 42 58.2 33 14 "16-K Window`nCompensated BG`nZero Detector" -pt 7.8 -bold $true | Out-Null
    Box $p 43.5 73.5 30 6.2 -fill "#D0E5F4" -stroke "#1F2937" -sw 0.85 -txt "Ping-Pong Buffer" -pt 7.3 -bold $true | Out-Null
    # Scheduler -> Zero Detector
    Line $p 36 69.5 41 69.5 -sw 0.95 -ea 4 -asz 2 | Out-Null

    # --- Left Bottom: Ping-Pong IA BRAM (Light Gray) ---
    Box $p 14 93 62 11 -fill "#F1F3F6" -stroke "#1F2937" -sw 1.0 -txt "Ping-Pong IA BRAM (128-B Window Write)" -pt 8.2 -bold $true | Out-Null
    # IA BRAM -> Zero Detector
    Line $p 58.5 93 58.5 82 -sw 0.95 -ea 4 -asz 2 | Out-Null
    BusSlash $p 58.5 87.8
    Txt $p 59.5 85.5 16 4.5 "128-B" -pt 7.0 -ha "left" | Out-Null

    # --- Right Center: Stacked 10x256 DSP-Packed PE Array (Warm Yellow, 3 layers) ---
    Txt $p 134 30.5 55 5 "5 Token Pairs ${times} 85 Clusters" -pt 8.0 -bold $true -ha "right" | Out-Null
    Line $p 186.5 35.5 192.5 40.5 -sw 0.85 -pat 2 -ba 4 -ea 4 -asz 1 | Out-Null

    # 3 stacked perspective array planes
    Box $p 87 37 97 46 -fill "#FFF6DA" -stroke "#1F2937" -sw 0.95 | Out-Null
    Box $p 90 40 97 46 -fill "#FFF6DA" -stroke "#1F2937" -sw 0.95 | Out-Null
    Box $p 93 43 97 46 -fill "#FFF4D4" -stroke "#1F2937" -sw 1.05 | Out-Null

    # Weight BRAM -> 3 stacked PE planes (8x32x4b)
    $wXs = @(130, 134, 138)
    $wYs = @(43, 40, 37)
    for ($i=0; $i -lt 3; $i++) {
        Line $p $wXs[$i] 25 $wXs[$i] $wYs[$i] -sw 0.9 -ea 4 -asz 1 | Out-Null
        BusSlash $p $wXs[$i] 31.0 1.1
    }
    Txt $p 140 28.5 24 4.8 "8${times}32${times}4b" -pt 7.4 -ha "left" | Out-Null

    # Zero Detector -> 3 stacked PE planes (Active K / CE Gate / 10x3b)
    $aYs = @(63, 69, 75)
    $aXs = @(87, 90, 93)
    for ($i=0; $i -lt 3; $i++) {
        Line $p 76 $aYs[$i] $aXs[$i] $aYs[$i] -sw 0.9 -ea 4 -asz 1 | Out-Null
        BusSlash $p 80.5 $aYs[$i] 1.0
    }
    Txt $p 76 57.5 15 4.8 "10${times}3b" -pt 7.2 -ha "left" | Out-Null

    # Inside front PE plane: 3x4 grid of 2x3 PE cells + bus lines + dots
    $colXs = @(97.5, 116.5, 135.5, 171.5)
    $rowYs = @(53.0, 65.5, 79.0)
    $peW = 13.5; $peH = 6.8

    # Top horizontal weight bus inside front PE plane
    Line $p 95 47.0 187.5 47.0 -sw 0.85 | Out-Null
    Txt $p 95.5 47.6 15 4.2 "3b / 4b" -pt 6.8 -ha "left" | Out-Null

    # Horizontal activation bus lines
    Line $p 95 62.0 178 62.0 -sw 0.8 | Out-Null
    Line $p 95 75.0 178 75.0 -sw 0.8 | Out-Null

    for ($c=0; $c -lt 4; $c++) {
        $cx = $colXs[$c] + $peW/2
        # Vertical weight drop to top row
        Line $p $cx 47.0 $cx $rowYs[0] -sw 0.8 | Out-Null
        Dot $p $cx 47.0 0.85 | Out-Null
        # Right-side vertical bus connecting rows
        $rx = $colXs[$c] + $peW + 2.2
        Line $p $rx 47.0 $rx ($rowYs[2] + $peH/2) -sw 0.8 | Out-Null
        Dot $p $rx 47.0 0.85 | Out-Null

        for ($r=0; $r -lt 3; $r++) {
            $ry = $rowYs[$r]
            Box $p $colXs[$c] $ry $peW $peH -fill "#FFFFFF" -stroke "#1F2937" -sw 0.9 -txt "2${times}3 PE" -pt 7.3 -bold $true | Out-Null
            Line $p ($colXs[$c]+$peW) ($ry+$peH/2) $rx ($ry+$peH/2) -sw 0.8 | Out-Null
            if ($r -lt 2) { Dot $p $rx ($ry+$peH/2) 0.75 | Out-Null }
        }
        # Vertical ellipsis between row 1 and row 2
        Txt $p $colXs[$c] 72.3 $peW 6.0 ":" -pt 9.0 -bold $true | Out-Null
    }
    # Horizontal ellipsis between col 2 and col 3
    Txt $p 154 66.5 14 5 "..." -pt 10.5 -bold $true | Out-Null
    Txt $p 150 43.2 38 4.2 "+ 10 Fabric Tail Lanes" -pt 6.5 -col "#5A4618" -bold $true -ha "right" | Out-Null

    # --- Right Bottom: ACC16 Snapshot Bank & 64-Lane Row Drain (Light Peach) ---
    Box $p 93 93 97 11 -fill "#FCE3D6" -stroke "#1F2937" -sw 1.0 -txt "ACC16 Snapshot Bank (40,960 FFs) & 64-Lane Row Drain" -pt 8.2 -bold $true | Out-Null
    Line $p 141.5 89 141.5 93 -sw 1.0 -ea 4 -asz 2 | Out-Null
    Line $p 190 98.5 194.7 98.5 -sw 1.0 -ea 4 -asz 2 | Out-Null

    # ==================== ZOOM-IN DASHED CALLOUT LINES ====================
    # Left zoom-in: Zero Detector (41,82)-(76,82) -> Left box (7,114)-(68,114)
    Line $p 41 82 7 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null
    Line $p 76 82 68 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null
    # Center zoom-in: front PE cell (97.5,85.8)-(111,85.8) -> Center box (72,114)-(132,114)
    Line $p 97.5 85.8 72 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null
    Line $p 111.0 85.8 132 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null
    # Right zoom-in: Drain block (118,104)-(145,104) -> Right box (136,114)-(197,114)
    Line $p 126 104 136 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null
    Line $p 188 104 197 114 -col "#374151" -sw 0.85 -pat 2 | Out-Null

    # ==================== BOTTOM 3-PANEL DETAIL BOXES ====================
    $dY = 114; $dH = 54
    # --- 1) Left Detail: 16-K Window BG Zero Detector Detail ---
    Box $p 7 $dY 61 $dH -fill "#FFFFFF" -stroke "#1F2937" -sw 1.05 | Out-Null
    Txt $p 8 ($dY+1.2) 59 8.5 "16-K Window BG Zero`nDetector Detail" -pt 8.2 -bold $true | Out-Null
    Box $p 11 ($dY+11.5) 48 39 -fill "#E4F0F8" -stroke "#1F2937" -sw 0.9 | Out-Null

    # Inside Left Detail: IA Buffer -> Ping/Pong -> Sign-Comp. & Zero Check -> MUX -> Output
    Box $p 14 ($dY+20) 5.5 23 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 10.5 ($dY+28.5) 12.5 6 "IA Buffer" -pt 7.0 -bold $true -ang 90 | Out-Null
    Line $p 9.0 ($dY+31.5) 14 ($dY+31.5) -sw 0.9 -ea 4 -asz 1 | Out-Null

    Box $p 23.5 ($dY+19.5) 5.5 10.5 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 21.2 ($dY+22.5) 10 4.5 "Pong" -pt 6.8 -bold $true -ang 90 | Out-Null
    Box $p 23.5 ($dY+33.0) 5.5 10.5 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 21.2 ($dY+36.0) 10 4.5 "Ping" -pt 6.8 -bold $true -ang 90 | Out-Null
    Line $p 19.5 ($dY+24.7) 23.5 ($dY+24.7) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Line $p 19.5 ($dY+38.2) 23.5 ($dY+38.2) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Box $p 33 ($dY+14.0) 18 8.5 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 -txt "10-Row Zero`nCheck (Z_g,k)" -pt 6.6 -bold $true | Out-Null
    Box $p 33 ($dY+26.0) 15 8.5 -fill "#D0E5F4" -stroke "#1F2937" -sw 0.85 -txt "Sign-Comp.`n2b Digit" -pt 6.5 -bold $true | Out-Null
    Line $p 29 ($dY+24.7) 33 ($dY+29.5) -sw 0.8 -ea 4 -asz 1 | Out-Null
    Line $p 29 ($dY+38.2) 33 ($dY+31.5) -sw 0.8 -ea 4 -asz 1 | Out-Null
    Line $p 40.5 ($dY+26.0) 40.5 ($dY+22.5) -sw 0.8 -ea 4 -asz 1 | Out-Null

    MuxTrap $p 51 ($dY+26) 4.8 14 "#CFDCE8" | Out-Null
    Line $p 48 ($dY+30.2) 51 ($dY+30.2) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Poly $p @(51, ($dY+18.2), 53.4, ($dY+18.2), 53.4, ($dY+28.5)) -sw 0.8 -ea 4 -asz 1 | Out-Null
    # Output arrow
    Line $p 55.8 ($dY+33) 66.5 ($dY+33) -sw 0.95 -ea 4 -asz 2 | Out-Null
    BusSlash $p 61.5 ($dY+33) 1.0
    Txt $p 58.2 ($dY+26.5) 9.5 6.0 "K-Idx`n& CE" -pt 6.3 -bold $true | Out-Null

    # --- 2) Center Detail: 2x3 DSP-Packed PE & ACC16 Detail ---
    Box $p 72 $dY 60 $dH -fill "#FFFFFF" -stroke "#1F2937" -sw 1.05 | Out-Null
    Txt $p 73 ($dY+1.2) 58 8.5 "2${times}3 DSP-Packed PE &`nACC16 Detail" -pt 8.2 -bold $true | Out-Null
    Box $p 77 ($dY+14) 48 34.5 -fill "#FFF4D4" -stroke "#1F2937" -sw 0.9 | Out-Null

    # Port A (u1, u0) & Port B (v2, v1, v0) inputs at top
    Box $p 80 ($dY+17.5) 17 6.5 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 -txt "Port A: u1,u0" -pt 6.6 -bold $true | Out-Null
    Box $p 101 ($dY+17.5) 21 6.5 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 -txt "Port B: v2,v1,v0" -pt 6.6 -bold $true | Out-Null
    Line $p 88.5 ($dY+11.0) 88.5 ($dY+17.5) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Line $p 111.5 ($dY+11.0) 111.5 ($dY+17.5) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Txt $p 89.2 ($dY+10.5) 10 3.8 "2${times}3b" -pt 6.5 -ha "left" | Out-Null
    Txt $p 112.2 ($dY+10.5) 10 3.8 "3${times}4b" -pt 6.5 -ha "left" | Out-Null

    # DSP48E1 multiplier & XOR Sign Restore
    Dot $p 88.5 ($dY+30.5) 3.0 "#FFFFFF" "#1F2937" 0.95 $times 9.0 | Out-Null
    Line $p 88.5 ($dY+24.0) 88.5 ($dY+27.5) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Poly $p @(111.5, ($dY+24.0), 111.5, ($dY+26.5), 96.5, ($dY+26.5), 96.5, ($dY+30.5), 91.5, ($dY+30.5)) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Txt $p 77.5 ($dY+34.0) 22 4.0 "DSP48E1 (25${times}18)" -pt 6.0 -bold $true -ha "left" | Out-Null

    Box $p 99 ($dY+28.0) 15 6.2 -fill "#D9F0E3" -stroke "#1F2937" -sw 0.85 -txt "6${times}6b &`nXOR Sign" -pt 6.1 -bold $true | Out-Null
    Line $p 91.5 ($dY+30.5) 99 ($dY+30.5) -sw 0.85 -ea 4 -asz 1 | Out-Null

    # Adder + Local Signed ACC16
    Dot $p 119.5 ($dY+31.1) 2.8 "#FFFFFF" "#1F2937" 0.95 "+" 9.5 | Out-Null
    Line $p 114 ($dY+31.1) 116.7 ($dY+31.1) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Box $p 85 ($dY+39.5) 31 6.5 -fill "#DDF0F7" -stroke "#1F2937" -sw 0.85 -txt "Local Signed ACC16" -pt 7.0 -bold $true | Out-Null
    Poly $p @(119.5, ($dY+33.9), 119.5, ($dY+42.7), 116.0, ($dY+42.7)) -sw 0.85 -ea 4 -asz 1 | Out-Null
    # Output down from ACC16
    Line $p 100.5 ($dY+46.0) 100.5 ($dY+51.8) -sw 0.9 -ea 4 -asz 2 | Out-Null
    # Side pass-through arrow (matching reference)
    Line $p 122.3 ($dY+31.1) 130.0 ($dY+31.1) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Txt $p 124 ($dY+25.5) 7.5 4.2 "CE" -pt 6.4 -bold $true | Out-Null

    # --- 3) Right Detail: Snapshot Bank & 64-Lane Drain Detail ---
    Box $p 136 $dY 61 $dH -fill "#FFFFFF" -stroke "#1F2937" -sw 1.05 | Out-Null
    Txt $p 137 ($dY+1.2) 59 8.5 "ACC16 Snapshot &`n64-Lane Drain Detail" -pt 8.2 -bold $true | Out-Null
    Box $p 140 ($dY+11.5) 49 39 -fill "#FCE3D6" -stroke "#1F2937" -sw 0.9 | Out-Null

    # Parallel inputs -> 64-Lane Row Mux -> Shadow Snapshot -> Dequantizer -> Output Buffer -> Pad
    MuxTrap $p 144.5 ($dY+15.5) 4.8 31.0 "#E8D5CB" | Out-Null
    Line $p 138 ($dY+21.0) 144.5 ($dY+21.0) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Line $p 138 ($dY+31.0) 144.5 ($dY+31.0) -sw 0.85 -ea 4 -asz 1 | Out-Null
    Line $p 138 ($dY+41.0) 144.5 ($dY+41.0) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Box $p 153.5 ($dY+17.5) 8.2 27.0 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 146.5 ($dY+28.0) 22.2 6.0 "Shadow Latch`n(40,960 FFs)" -pt 6.2 -bold $true -ang 90 | Out-Null
    Line $p 149.3 ($dY+31.0) 153.5 ($dY+31.0) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Box $p 165.5 ($dY+17.5) 8.2 27.0 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 158.5 ($dY+28.0) 22.2 6.0 "Radix-4 &`nDequantizer" -pt 6.3 -bold $true -ang 90 | Out-Null
    Line $p 161.7 ($dY+31.0) 165.5 ($dY+31.0) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Box $p 177.5 ($dY+17.5) 8.2 27.0 -fill "#FFFFFF" -stroke "#1F2937" -sw 0.85 | Out-Null
    Txt $p 170.5 ($dY+28.0) 22.2 6.0 "64-Lane`nOut Buffer" -pt 6.3 -bold $true -ang 90 | Out-Null
    Line $p 173.7 ($dY+31.0) 177.5 ($dY+31.0) -sw 0.85 -ea 4 -asz 1 | Out-Null

    Line $p 185.7 ($dY+31.0) 191.5 ($dY+31.0) -sw 0.9 -ea 4 -asz 1 | Out-Null
    IOPad $p 193.5 ($dY+31.0) 4.2

    # ==================== BOTTOM FEATURE BANNER ====================
    Box $p 7 173 190 9.0 -fill "#EBF3F8" -stroke "#1F2937" -sw 1.0 -txt "Key Features: 2${times}3 Carry-Free DSP48E1 Packing + 16-K BG Skipping + L64 Snapshot & Resident Weight Reuse" -pt 8.3 -bold $true | Out-Null

    # Save VSDX (Pages 1-5 and 7 untouched!)
    $app.ScreenUpdating = 1
    $doc.Save()

    # Export Page 6 borderless PDF & PNG + refreshed merged PDF
    $p.PageSheet.CellsU("LinePattern").FormulaU = "0"
    $p.ResizeToFitContents()
    $doc.ExportAsFixedFormat(1, $figPdf, 1, 1, 6, 6, $false, $false, $false, $false, $false)
    $p.Export($figPng)
    Copy-Item $figPng $prevPng -Force
    $doc.ExportAsFixedFormat(1, $mergedPdf, 1, 0, 1, 7, $false, $false, $false, $false, $false)

    $doc.Saved = $true
    $doc.Close()
    Remove-Item $bak -Force
    Write-Host "Replaced Page 6 cleanly! PDF=$((Get-Item $figPdf).Length) B, PNG=$((Get-Item $figPng).Length) B"
} finally {
    $app.Quit()
    [System.Runtime.Interopservices.Marshal]::ReleaseComObject($app) | Out-Null
}
