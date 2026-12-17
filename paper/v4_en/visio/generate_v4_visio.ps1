#Requires -Version 5.1
<#
  Native Microsoft Visio COM generator for v4_en IEEE TCAS-II Manuscript.
  Generates all 7 figures into a single multi-page editable .vsdx file:
    d:\visio\vla_tcas2\agt\v4_en\visio\TCASII_v4_en_figures.vsdx
  and exports per-page PNG previews + combined PDF for visual verification.
#>

param(
    [string]$OutputDir = "d:\visio\vla_tcas2\agt\v4_en\visio",
    [string]$BaseName  = "TCASII_v4_en_figures",
    [switch]$ShowVisio
)

$ErrorActionPreference = 'Stop'
$MM_PER_IN = 25.4

New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$previewDir = Join-Path $OutputDir "previews"
New-Item -ItemType Directory -Force -Path $previewDir | Out-Null

# ------------------------------------------------------------------ Color Palette
$C = @{
    TealDark    = "#1E7293"
    TealBorder  = "#12485E"
    TealLight   = "#DDF0F7"
    TealMid     = "#2E7491"
    BlueGray    = "#708DA3"
    BlueGrayLt  = "#DCE3EC"
    BlueGrayBd  = "#526A7D"
    SlateGray   = "#9AA5B1"
    GreenBar    = "#5D9B7E"
    GreenLight  = "#D9F0E3"
    GreenBorder = "#357859"
    AmberLight  = "#FDECC8"
    AmberPale   = "#FEF5E1"
    AmberBorder = "#C98A2E"
    GoldLine    = "#D4943A"
    RedBar      = "#C96561"
    RedLight    = "#FADBD5"
    RedBorder   = "#A64642"
    RedLine     = "#B5524F"
    GrayBox     = "#E9EDF2"
    GrayBorder  = "#6C7A89"
    GridLine    = "#DCE2E9"
    AxisDark    = "#222B35"
    TextDark    = "#1A222D"
    TextMuted   = "#4A5666"
    White       = "#FFFFFF"
}

# ------------------------------------------------------------------ Visio Helpers
function To-In([double]$mm) { return $mm / $MM_PER_IN }

function Hex-ToRGB([string]$hex) {
    $h = $hex.TrimStart('#')
    $r = [Convert]::ToInt32($h.Substring(0, 2), 16)
    $g = [Convert]::ToInt32($h.Substring(2, 2), 16)
    $b = [Convert]::ToInt32($h.Substring(4, 2), 16)
    return "RGB($r,$g,$b)"
}

function Set-Cell($shape, [string]$cell, [string]$formula) {
    $shape.CellsU($cell).FormulaU = $formula
}

function Init-Page($doc, [int]$index, [string]$name, [double]$wMm, [double]$hMm) {
    if ($index -eq 1) {
        $p = $doc.Pages.Item(1)
    } else {
        $p = $doc.Pages.Add()
    }
    $p.NameU = $name
    $p.Name  = $name
    Set-Cell $p.PageSheet "PageWidth"  ("$([math]::Round((To-In $wMm), 5)) in")
    Set-Cell $p.PageSheet "PageHeight" ("$([math]::Round((To-In $hMm), 5)) in")
    Set-Cell $p.PageSheet "PageLeftMargin" "0 in"
    Set-Cell $p.PageSheet "PageRightMargin" "0 in"
    Set-Cell $p.PageSheet "PageTopMargin" "0 in"
    Set-Cell $p.PageSheet "PageBottomMargin" "0 in"
    $script:PageH = $hMm
    $script:PageW = $wMm
    return $p
}

function Y-Visio([double]$yMm) {
    return To-In ($script:PageH - $yMm)
}

function Style-Text($shape, [double]$sizePt = 9, [string]$color = "#1A222D", [bool]$bold = $false, [bool]$italic = $false, [string]$align = "center", [string]$valign = "middle", [string]$font = "Arial") {
    $style = 0
    if ($bold)   { $style += 1 }
    if ($italic) { $style += 2 }
    Set-Cell $shape "Char.Font"  "FONT(`"$font`")"
    Set-Cell $shape "Char.Size"  "$sizePt pt"
    Set-Cell $shape "Char.Color" (Hex-ToRGB $color)
    Set-Cell $shape "Char.Style" "$style"
    $hMap = @{ left = 0; center = 1; right = 2 }
    $vMap = @{ top = 0; middle = 1; bottom = 2 }
    Set-Cell $shape "Para.HorzAlign" "$($hMap[$align])"
    Set-Cell $shape "VerticalAlign"  "$($vMap[$valign])"
}

function Add-Box($page, [double]$x, [double]$y, [double]$w, [double]$h,
    [string]$text = "",
    [string]$fill = "#FFFFFF",
    [string]$stroke = "#222B35",
    [double]$strokePt = 1.0,
    [int]$linePattern = 1,
    [double]$roundMm = 1.8,
    [double]$fontSize = 8.5,
    [string]$textColor = "#1A222D",
    [bool]$bold = $false,
    [bool]$italic = $false,
    [string]$align = "center",
    [string]$valign = "middle",
    [double]$padMm = 1.0) {

    $x1 = To-In $x
    $y1 = Y-Visio ($y + $h)
    $x2 = To-In ($x + $w)
    $y2 = Y-Visio $y
    $s = $page.DrawRectangle($x1, $y1, $x2, $y2)

    if ($fill -eq "none") {
        Set-Cell $s "FillPattern" "0"
    } else {
        Set-Cell $s "FillPattern" "1"
        Set-Cell $s "FillForegnd" (Hex-ToRGB $fill)
    }

    if ($stroke -eq "none" -or $strokePt -le 0) {
        Set-Cell $s "LinePattern" "0"
    } else {
        Set-Cell $s "LinePattern" "$linePattern"
        Set-Cell $s "LineColor"   (Hex-ToRGB $stroke)
        Set-Cell $s "LineWeight"  "$strokePt pt"
    }

    if ($roundMm -gt 0) {
        Set-Cell $s "Rounding" ("$([math]::Round((To-In $roundMm), 5)) in")
    }

    $padIn = [math]::Round((To-In $padMm), 5)
    Set-Cell $s "LeftMargin"   "$padIn in"
    Set-Cell $s "RightMargin"  "$padIn in"
    Set-Cell $s "TopMargin"    "$padIn in"
    Set-Cell $s "BottomMargin" "$padIn in"

    if ($text -ne "") {
        $s.Text = $text
        Style-Text $s $fontSize $textColor $bold $italic $align $valign
    }
    return $s
}

function Add-Text($page, [double]$x, [double]$y, [double]$w, [double]$h,
    [string]$text,
    [double]$fontSize = 9,
    [string]$color = "#1A222D",
    [bool]$bold = $false,
    [bool]$italic = $false,
    [string]$align = "center",
    [string]$valign = "middle",
    [double]$angleDeg = 0) {

    $s = Add-Box $page $x $y $w $h -text $text -fill "none" -stroke "none" -strokePt 0 -roundMm 0 -fontSize $fontSize -textColor $color -bold $bold -italic $italic -align $align -valign $valign -padMm 0.2
    if ($angleDeg -ne 0) {
        Set-Cell $s "Angle" "$angleDeg deg"
    }
    return $s
}

function Add-Line($page, [double]$x1, [double]$y1, [double]$x2, [double]$y2,
    [string]$color = "#222B35",
    [double]$weightPt = 1.0,
    [int]$pattern = 1,
    [int]$beginArrow = 0,
    [int]$endArrow = 0,
    [int]$arrowSize = 2) {

    $s = $page.DrawLine((To-In $x1), (Y-Visio $y1), (To-In $x2), (Y-Visio $y2))
    Set-Cell $s "LineColor"   (Hex-ToRGB $color)
    Set-Cell $s "LineWeight"  "$weightPt pt"
    Set-Cell $s "LinePattern" "$pattern"
    if ($beginArrow -gt 0) {
        Set-Cell $s "BeginArrow"     "$beginArrow"
        Set-Cell $s "BeginArrowSize" "$arrowSize"
    }
    if ($endArrow -gt 0) {
        Set-Cell $s "EndArrow"     "$endArrow"
        Set-Cell $s "EndArrowSize" "$arrowSize"
    }
    return $s
}

function Add-Polyline($page, [double[]]$ptsMm,
    [string]$color = "#222B35",
    [double]$weightPt = 1.2,
    [int]$pattern = 1,
    [int]$beginArrow = 0,
    [int]$endArrow = 0,
    [int]$arrowSize = 2) {

    $xy = New-Object 'double[]' $ptsMm.Length
    for ($i = 0; $i -lt $ptsMm.Length; $i += 2) {
        $xy[$i]     = To-In $ptsMm[$i]
        $xy[$i + 1] = Y-Visio $ptsMm[$i + 1]
    }
    # visPolyline1D = 8
    $s = $page.DrawPolyline($xy, 8)
    Set-Cell $s "LineColor"   (Hex-ToRGB $color)
    Set-Cell $s "LineWeight"  "$weightPt pt"
    Set-Cell $s "LinePattern" "$pattern"
    Set-Cell $s "FillPattern" "0"
    if ($beginArrow -gt 0) {
        Set-Cell $s "BeginArrow"     "$beginArrow"
        Set-Cell $s "BeginArrowSize" "$arrowSize"
    }
    if ($endArrow -gt 0) {
        Set-Cell $s "EndArrow"     "$endArrow"
        Set-Cell $s "EndArrowSize" "$arrowSize"
    }
    return $s
}

function Add-Circle($page, [double]$cx, [double]$cy, [double]$rMm,
    [string]$fill = "#1E7293",
    [string]$stroke = "#FFFFFF",
    [double]$strokePt = 0.75,
    [string]$text = "",
    [double]$fontSize = 7,
    [string]$textColor = "#FFFFFF",
    [bool]$bold = $true) {

    $s = $page.DrawOval((To-In ($cx - $rMm)), (Y-Visio ($cy + $rMm)), (To-In ($cx + $rMm)), (Y-Visio ($cy - $rMm)))
    Set-Cell $s "FillPattern" "1"
    Set-Cell $s "FillForegnd" (Hex-ToRGB $fill)
    if ($stroke -eq "none" -or $strokePt -le 0) {
        Set-Cell $s "LinePattern" "0"
    } else {
        Set-Cell $s "LinePattern" "1"
        Set-Cell $s "LineColor"   (Hex-ToRGB $stroke)
        Set-Cell $s "LineWeight"  "$strokePt pt"
    }
    if ($text -ne "") {
        $s.Text = $text
        Style-Text $s $fontSize $textColor $bold $false "center" "middle"
    }
    return $s
}

function Add-SquareMarker($page, [double]$cx, [double]$cy, [double]$halfMm, [string]$fill, [string]$stroke = "#FFFFFF", [double]$strokePt = 0.6) {
    return Add-Box $page ($cx - $halfMm) ($cy - $halfMm) (2 * $halfMm) (2 * $halfMm) -fill $fill -stroke $stroke -strokePt $strokePt -roundMm 0
}

function Add-TriangleMarker($page, [double]$cx, [double]$cy, [double]$rMm, [string]$fill, [string]$stroke = "#FFFFFF", [double]$strokePt = 0.6) {
    [double[]]$pts = @(
        (To-In $cx), (Y-Visio ($cy - $rMm * 1.15)),
        (To-In ($cx - $rMm * 1.05)), (Y-Visio ($cy + $rMm * 0.85)),
        (To-In ($cx + $rMm * 1.05)), (Y-Visio ($cy + $rMm * 0.85)),
        (To-In $cx), (Y-Visio ($cy - $rMm * 1.15))
    )
    $s = $page.DrawPolyline($pts, 0)
    Set-Cell $s "FillPattern" "1"
    Set-Cell $s "FillForegnd" (Hex-ToRGB $fill)
    Set-Cell $s "LinePattern" "1"
    Set-Cell $s "LineColor"   (Hex-ToRGB $stroke)
    Set-Cell $s "LineWeight"  "$strokePt pt"
    return $s
}

function Add-RobotIcon($page, [double]$cx, [double]$cy, [double]$scale = 1.0, [string]$color = "#2C3E50") {
    # Simple clean vector robotic arm icon
    $bw = 4.6 * $scale; $bh = 1.4 * $scale
    Add-Box $page ($cx - $bw/2) ($cy + 3.0*$scale) $bw $bh -fill $color -stroke "none" -roundMm 0.3 | Out-Null
    Add-Polyline $page @(
        $cx, ($cy + 3.0*$scale),
        ($cx - 1.2*$scale), ($cy + 0.5*$scale),
        ($cx + 1.6*$scale), ($cy - 2.0*$scale),
        ($cx + 3.0*$scale), ($cy - 1.3*$scale)
    ) -color $color -weightPt (1.8 * $scale) | Out-Null
    Add-Circle $page ($cx - 1.2*$scale) ($cy + 0.5*$scale) (0.75*$scale) -fill "#FFFFFF" -stroke $color -strokePt 0.9 | Out-Null
    Add-Circle $page ($cx + 1.6*$scale) ($cy - 2.0*$scale) (0.75*$scale) -fill "#FFFFFF" -stroke $color -strokePt 0.9 | Out-Null
}

# ==============================================================================
# FIG 1: Heterogeneous Edge VLA System Overview & 3-Level Iterative Computation
# ==============================================================================
function Build-Fig1($doc) {
    $p = Init-Page $doc 1 "Fig1_Edge_VLA" 190 132

    # --- Top panel (a) ---
    # Left inputs: Observation + Instruction
    Add-Text $p 4 4 42 5 "<Observation>" -fontSize 9 -bold $true | Out-Null
    # Stacked camera frames
    Add-Box $p 7 11 33 17 -fill "#EAEFF4" -stroke $C.GrayBorder -strokePt 0.8 -roundMm 1.0 | Out-Null
    Add-Box $p 9 12.5 33 17 -fill "#F3F6FA" -stroke $C.GrayBorder -strokePt 0.8 -roundMm 1.0 | Out-Null
    Add-Box $p 11 14 33 17 -fill "#FFFFFF" -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 1.0 -text "RGB Camera Frames`n(Tabletop Scene)" -fontSize 7.5 -textColor $C.TextMuted | Out-Null

    Add-Text $p 4 34 42 5 "<Instruction>" -fontSize 9 -bold $true | Out-Null
    Add-Box $p 6 40 38 11 -fill $C.GrayBox -stroke $C.GrayBorder -strokePt 0.8 -roundMm 2.0 -text "`"Place the bowl`non the plate.`"" -fontSize 8 -italic $true -bold $true | Out-Null

    # Middle: GPU & FPGA boxes
    # GPU box
    Add-Box $p 53 6 70 21 -fill "#FFFFFF" -stroke $C.AxisDark -strokePt 1.2 -roundMm 1.5 | Out-Null
    Add-Text $p 55 7.5 56 5.5 "Semantic Reasoning" -fontSize 9.5 -bold $true | Out-Null
    Add-Box $p 57 13.5 54 11 -fill "#EDF1F6" -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 2.2 -text "Pre-trained VLM Backbone`n(A8W8, M = 968)" -fontSize 8 -bold $true | Out-Null
    Add-Box $p 114 7.5 7.5 18 -fill $C.GrayBox -stroke $C.GrayBorder -strokePt 0.8 -roundMm 1.0 | Out-Null
    Add-Text $p 113.2 12 9 9 "GPU" -fontSize 8.5 -bold $true -angleDeg 90 | Out-Null

    # FPGA box
    Add-Box $p 53 33 70 21 -fill $C.TealLight -stroke $C.TealBorder -strokePt 1.3 -roundMm 1.5 | Out-Null
    Add-Text $p 55 34.5 56 5.5 "Action Generation" -fontSize 9.5 -bold $true -color $C.TealBorder | Out-Null
    Add-Box $p 57 40.5 54 11 -fill "#9ED3E8" -stroke $C.TealBorder -strokePt 1.1 -roundMm 2.2 -text "Flow-Matching Action Expert`n(A8W4 / KV4)" -fontSize 8 -bold $true -textColor $C.TextDark | Out-Null
    Add-Box $p 114 34.5 7.5 18 -fill $C.TealDark -stroke $C.TealBorder -strokePt 0.8 -roundMm 1.0 | Out-Null
    Add-Text $p 113.2 39 9 9 "FPGA" -fontSize 8.5 -bold $true -color $C.White -angleDeg 90 | Out-Null

    # Arrows into GPU & FPGA
    Add-Line $p 44 19 53 19 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Polyline $p @(44, 45.5, 48.5, 45.5, 48.5, 22, 53, 22) -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    # GPU -> FPGA Prefix KV4
    Add-Line $p 84 27 84 33 -color $C.GreenBorder -weightPt 2.0 -endArrow 4 -arrowSize 3 | Out-Null
    Add-Text $p 86 27.5 28 5 "Prefix KV4" -fontSize 8 -bold $true -color $C.GreenBorder -align "left" | Out-Null

    # Right: Edge VLA Robot & <Action>
    Add-Box $p 134 6 48 8 -fill $C.GrayBox -stroke $C.GrayBorder -strokePt 0.8 -roundMm 2.0 -text "Edge VLA Robot" -fontSize 9 -bold $true | Out-Null
    Add-RobotIcon $p 144 22 1.35 "#25384B"
    Add-RobotIcon $p 158 22 1.35 "#7D93A8"
    Add-RobotIcon $p 172 22 1.35 "#4A7D95"

    Add-Text $p 134 32.5 48 5 "<Action>" -fontSize 9 -bold $true | Out-Null
    $actLabels = @("dT (Pos)", "dR (Rot)", "g (Grip)")
    for ($i = 0; $i -lt 3; $i++) {
        $bx = 132 + $i * 18.2
        Add-Box $p $bx 38.5 16.5 15 -fill "#F4F7FA" -stroke $C.GridLine -strokePt 0.8 -roundMm 1.2 | Out-Null
        Add-Text $p $bx 39 16.5 4.2 $actLabels[$i] -fontSize 6.5 -bold $true -color $C.TextMuted | Out-Null
        Add-RobotIcon $p ($bx + 7.8) 47.5 0.85 "#334E68"
    }
    # FPGA -> Action arrow
    Add-Line $p 123 44 132 44 -color $C.TealBorder -weightPt 1.3 -endArrow 4 | Out-Null

    Add-Text $p 6 56.5 178 5.5 "(a) Heterogeneous Edge VLA System Overview" -fontSize 10 -bold $true | Out-Null

    # --- Bottom panel (b): 3-Level Iterative Computation ---
    # Level 1: Control Level
    Add-Box $p 6 64.5 178 59 -fill "#EAF3F7" -stroke $C.AxisDark -strokePt 1.1 -roundMm 3.0 | Out-Null
    Add-Box $p 9 66.8 40 6.2 -fill "#F8D7DA" -stroke $C.RedBorder -strokePt 0.7 -roundMm 1.5 -text "Workload = (1) x (2) x (3)" -fontSize 7.5 -bold $true -textColor $C.RedBorder | Out-Null
    Add-Text $p 59 66.8 92 6.2 "Control Level  (xK Action Chunks)" -fontSize 9 -bold $true -color $C.GreenBorder -align "left" | Out-Null

    # Level 2: Iteration Level
    Add-Box $p 10 74.5 145 46 -fill $C.AmberPale -stroke $C.AmberBorder -strokePt 1.1 -roundMm 2.5 | Out-Null
    Add-Text $p 58 76 92 5.5 "Iteration Level  (x10 Denoising Steps)" -fontSize 8.8 -bold $true -color "#8C5B12" -align "left" | Out-Null

    # Level 3: Model Level
    Add-Box $p 19 83 102 25.5 -fill $C.TealLight -stroke $C.TealBorder -strokePt 1.1 -roundMm 2.2 | Out-Null
    Add-Text $p 46 84 72 5 "Model Level  (x18 Blocks, M = 50)" -fontSize 8.5 -bold $true -color $C.TealBorder -align "left" | Out-Null

    # Inside Model Level
    Add-Box $p 22 90.5 23 7 -fill $C.GreenLight -stroke $C.GreenBorder -strokePt 0.9 -roundMm 1.5 -text "Prefix KV4" -fontSize 7.8 -bold $true | Out-Null
    Add-Box $p 22 99 23 7 -fill "#A7D9EE" -stroke $C.TealBorder -strokePt 0.9 -roundMm 1.5 -text "Action A8" -fontSize 7.8 -bold $true | Out-Null

    # 3 [MQA | FFN] blocks
    $blkXs = @(50, 71, 102)
    foreach ($bx in $blkXs) {
        Add-Box $p $bx 90.5 7.5 15.5 -fill $C.RedLight -stroke $C.RedBorder -strokePt 0.8 -roundMm 1.2 | Out-Null
        Add-Text $p ($bx - 1.5) 95 10.5 6 "MQA" -fontSize 7.2 -bold $true -angleDeg 90 | Out-Null
        Add-Box $p ($bx + 7.5) 90.5 7.5 15.5 -fill $C.AmberLight -stroke $C.AmberBorder -strokePt 0.8 -roundMm 1.2 | Out-Null
        Add-Text $p ($bx + 6.0) 95 10.5 6 "FFN" -fontSize 7.2 -bold $true -angleDeg 90 | Out-Null
    }
    Add-Line $p 45 94 50 94 -color $C.TealBorder -weightPt 1.0 -endArrow 4 | Out-Null
    Add-Line $p 45 102.5 50 102.5 -color $C.TealBorder -weightPt 1.0 -endArrow 4 | Out-Null
    Add-Line $p 65 98.2 71 98.2 -color $C.AxisDark -weightPt 1.0 -endArrow 4 | Out-Null
    Add-Text $p 87 95.5 10 5 ". . ." -fontSize 11 -bold $true | Out-Null
    Add-Line $p 96 98.2 102 98.2 -color $C.AxisDark -weightPt 1.3 -endArrow 4 | Out-Null

    # Diagonal level indicator badges (1), (2), (3)
    Add-Circle $p 54 70 2.5 -fill $C.GreenBar -stroke $C.White -text "1" -fontSize 7 | Out-Null
    Add-Circle $p 50 78.5 2.5 -fill $C.AmberBorder -stroke $C.White -text "2" -fontSize 7 | Out-Null
    Add-Circle $p 43 86.5 2.5 -fill $C.TealDark -stroke $C.White -text "3" -fontSize 7 | Out-Null

    # Flow-Step Update bar & loop arrows
    Add-Box $p 21 111.5 100 6 -fill $C.GrayBox -stroke $C.GrayBorder -strokePt 0.9 -roundMm 1.5 -text "Flow-Step Update" -fontSize 8.2 -bold $true | Out-Null
    Add-Polyline $p @(121, 98.2, 125.5, 98.2, 125.5, 114.5, 121, 114.5) -color $C.AxisDark -weightPt 1.0 -endArrow 4 | Out-Null
    Add-Polyline $p @(21, 114.5, 14, 114.5, 14, 98.2, 19, 98.2) -color $C.AxisDark -weightPt 1.0 -endArrow 4 | Out-Null

    # Gaussian Noise -> Clean Action inside Iteration Level
    Add-Box $p 128 84 24 8.5 -fill "#D7DDE5" -stroke $C.GrayBorder -strokePt 0.8 -roundMm 1.2 -text "Gaussian`nNoise" -fontSize 7.5 -bold $true | Out-Null
    Add-Line $p 140 92.5 140 102 -color $C.AmberBorder -weightPt 2.0 -endArrow 4 -arrowSize 3 | Out-Null
    Add-Box $p 128 103 24 12 -fill "#FFFFFF" -stroke $C.AmberBorder -strokePt 0.9 -roundMm 1.5 -text "Clean`nAction" -fontSize 7.8 -bold $true -textColor $C.TealBorder | Out-Null

    # Output Action_0 .. Action_49
    Add-Line $p 155 95 161 95 -color $C.AxisDark -weightPt 1.4 -endArrow 4 | Out-Null
    Add-Text $p 161 75 21 6 "Action_0" -fontSize 8.5 -italic $true -bold $true | Out-Null
    Add-RobotIcon $p 171 84 0.85 "#2C3E50"
    Add-Text $p 161 90 21 6 "Action_1" -fontSize 8.5 -italic $true -bold $true | Out-Null
    Add-Text $p 161 96.5 21 5 "..." -fontSize 10 -bold $true | Out-Null
    Add-RobotIcon $p 171 106 0.85 "#2C3E50"
    Add-Text $p 161 112 21 6 "Action_49" -fontSize 8.5 -italic $true -bold $true | Out-Null

    Add-Text $p 6 125 178 5.5 "(b) Action Expert with Three-Level Iterative Computation" -fontSize 10 -bold $true | Out-Null
}

# ==============================================================================
# FIG 2: Closed-Loop pi0.5 LIBERO Goal Quantization vs. Bit Sparsity (Updated)
# ==============================================================================
function Build-Fig2($doc) {
    $p = Init-Page $doc 2 "Fig2_Quant_Sparsity" 190 108
    $pi = [char]0x03C0
    $times = [char]0x00D7

    # Title
    Add-Text $p 10 2.5 170 6.5 "${pi}0.5 LIBERO Goal Closed-Loop Quantization vs. Bit Sparsity (100 Episodes/Arm)" -fontSize 10.5 -bold $true | Out-Null

    # Top centered 4-item legend
    Add-Box $p 23 10.2 144 6.2 -fill "#FFFFFF" -stroke $C.GridLine -strokePt 0.7 -roundMm 1.0 | Out-Null
    Add-Box $p 25.5 12.1 5.0 2.4 -fill $C.TealDark -stroke $C.AxisDark -strokePt 0.9 -roundMm 0 | Out-Null
    Add-Text $p 31.2 11.0 28 4.6 "Success Rate (Ours)" -fontSize 7.2 -align "left" | Out-Null

    Add-Box $p 60.5 12.1 5.0 2.4 -fill "#D5DCE6" -stroke "#8C99A8" -strokePt 0.7 -roundMm 0 | Out-Null
    Add-Text $p 66.2 11.0 30 4.6 "Success Rate (Others)" -fontSize 7.2 -align "left" | Out-Null

    Add-Line $p 97.5 13.3 103.5 13.3 -color "#D67A19" -weightPt 1.8 | Out-Null
    Add-Circle $p 100.5 13.3 1.15 -fill "#D67A19" -stroke $C.White -strokePt 0.4 | Out-Null
    Add-Text $p 104.5 11.0 27 4.6 "Expert Bit Sparsity" -fontSize 7.2 -align "left" | Out-Null

    Add-Line $p 132.5 13.3 138.5 13.3 -color "#4F5D6B" -weightPt 1.5 -pattern 2 | Out-Null
    Add-SquareMarker $p 135.5 13.3 1.0 -fill "#4F5D6B" -stroke $C.White -strokePt 0.4 | Out-Null
    Add-Text $p 139.5 11.0 27 4.6 "Element Zero Sparsity" -fontSize 7.2 -align "left" | Out-Null

    # Plot box coordinates (y range: 0%..112% for headroom above 98% + Zero Loss)
    $px = 23; $py = 19; $pw = 144; $ph = 72
    $y0 = $py + $ph
    $yMax = 112.0

    for ($v = 0; $v -le 100; $v += 20) {
        $gy = $y0 - ($v / $yMax) * $ph
        if ($v -gt 0) {
            Add-Line $p $px $gy ($px + $pw) $gy -color $C.GridLine -weightPt 0.55 | Out-Null
        }
        Add-Line $p ($px - 1.2) $gy $px $gy -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Line $p ($px + $pw) $gy ($px + $pw + 1.2) $gy -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Text $p 7 ($gy - 2.4) 14 4.8 "$v%" -fontSize 8 -align "right" -color $C.TextDark | Out-Null
        Add-Text $p ($px + $pw + 2.2) ($gy - 2.4) 14 4.8 "$v%" -fontSize 8 -align "left" -color $C.TextDark | Out-Null
    }
    Add-Line $p $px $py $px $y0 -color $C.AxisDark -weightPt 1.0 | Out-Null
    Add-Line $p ($px + $pw) $py ($px + $pw) $y0 -color $C.AxisDark -weightPt 1.0 | Out-Null
    Add-Line $p $px $y0 ($px + $pw) $y0 -color $C.AxisDark -weightPt 1.1 | Out-Null

    Add-Text $p -10 ($py + $ph/2 - 3) 34 6 "Task Success Rate (%)" -fontSize 8.8 -bold $true -angleDeg 90 | Out-Null
    Add-Text $p ($px + $pw + 8) ($py + $ph/2 - 3) 34 6 "Activation Sparsity (%)" -fontSize 8.8 -bold $true -angleDeg 90 | Out-Null

    $cats  = @("FP16`nBase", "KV8+`nA8W8", "KV8+`nA8W4", "KV4+A8W4`n(Ours)", "KV4+`nA4W4")
    $succ  = @(96.0, 96.0, 96.0, 98.0, 33.0)
    $bitSp = @($null, 69.3, 69.3, 71.2, 82.6)
    $elmSp = @($null, 10.4, 10.4, 22.5, 34.2)

    $barW = 16.5
    $centers = @()
    for ($i = 0; $i -lt 5; $i++) {
        $cx = $px + ($i + 0.5) * ($pw / 5.0)
        $centers += $cx
        $bh = ($succ[$i] / $yMax) * $ph
        $by = $y0 - $bh

        $bf = if ($i -eq 3) { $C.TealDark } else { "#D5DCE6" }
        $bs = if ($i -eq 3) { $C.AxisDark } else { "#8C99A8" }
        $sw = if ($i -eq 3) { 1.8 } else { 0.8 }
        Add-Box $p ($cx - $barW/2) $by $barW $bh -fill $bf -stroke $bs -strokePt $sw -roundMm 0 | Out-Null

        if ($i -eq 4) {
            Add-Text $p ($cx - 10) ($by + 4.5) 20 5 ("{0:F1}%" -f $succ[$i]) -fontSize 8.5 -bold $true -color $C.TextDark | Out-Null
        } elseif ($i -eq 3) {
            Add-Text $p ($cx - 10) ($by - 5.2) 20 4.8 ("{0:F1}%" -f $succ[$i]) -fontSize 8.8 -bold $true -color $C.TextDark | Out-Null
            Add-Text $p ($cx - 14) ($by - 9.8) 28 4.8 "* Zero Loss" -fontSize 8.5 -bold $true -color $C.TealDark | Out-Null
        } else {
            Add-Text $p ($cx - 10) ($by - 5.0) 20 4.8 ("{0:F1}%" -f $succ[$i]) -fontSize 8.2 -color $C.TextDark | Out-Null
        }

        Add-Text $p ($cx - 13) ($y0 + 1.8) 26 9.5 $cats[$i] -fontSize 8.2 -bold ($i -eq 3) -valign "top" | Out-Null
    }

    # Lines starting from KV8+A8W8 (indices 1..4)
    $bitPts = @(); $elmPts = @()
    for ($i = 1; $i -lt 5; $i++) {
        $bitPts += $centers[$i]; $bitPts += ($y0 - ($bitSp[$i]/$yMax)*$ph)
        $elmPts += $centers[$i]; $elmPts += ($y0 - ($elmSp[$i]/$yMax)*$ph)
    }
    Add-Polyline $p $bitPts -color "#D67A19" -weightPt 2.0 -pattern 1 | Out-Null
    Add-Polyline $p $elmPts -color "#4F5D6B" -weightPt 1.6 -pattern 2 | Out-Null

    for ($i = 1; $i -lt 5; $i++) {
        $byBit = $y0 - ($bitSp[$i]/$yMax)*$ph
        $byElm = $y0 - ($elmSp[$i]/$yMax)*$ph
        Add-Circle $p $centers[$i] $byBit 1.7 -fill "#D67A19" -stroke $C.White -strokePt 0.7 | Out-Null
        Add-SquareMarker $p $centers[$i] $byElm 1.4 -fill "#4F5D6B" -stroke $C.White -strokePt 0.6 | Out-Null

        $bitColor = if ($i -eq 3) { $C.White } else { "#A65A0A" }
        $elmColor = if ($i -eq 3) { $C.White } else { "#3D4A57" }
        Add-Text $p ($centers[$i] - 9) ($byBit - 6.0) 18 4.8 ("{0:F1}%" -f $bitSp[$i]) -fontSize 8.2 -bold $true -color $bitColor | Out-Null
        Add-Text $p ($centers[$i] - 9) ($byElm - 5.8) 18 4.8 ("{0:F1}%" -f $elmSp[$i]) -fontSize 8.2 -bold $true -color $elmColor | Out-Null
    }

    # 3.2x Sparsity Gap bracket at KV4+A8W4 & -63.0 pp Collapse callout
    $bx = $centers[3] + $barW/2 + 2.0
    $yTop = $y0 - (71.2 / $yMax) * $ph
    $yBot = $y0 - (22.5 / $yMax) * $ph
    Add-Polyline $p @(($bx - 1.5), $yTop, $bx, $yTop, $bx, $yBot, ($bx - 1.5), $yBot) -color $C.AxisDark -weightPt 1.0 | Out-Null
    Add-Text $p ($bx + 1.0) (($yTop + $yBot)/2 - 6) 14 12 "3.2${times}`nSparsity`nGap" -fontSize 7.4 -bold $true -color $C.TextDark -align "left" | Out-Null
    Add-Text $p ($centers[4] - 11) ($y0 - (61.0 / $yMax) * $ph) 22 9 "-63.0 pp`nCollapse!" -fontSize 8.4 -bold $true -color $C.RedBorder | Out-Null
}

# ==============================================================================
# FIG 3: DSP Packing Co-Design (a) 2x3 Packing + (b) W4 Packing DSE (Updated)
# ==============================================================================
function Build-Fig3($doc) {
    $p = Init-Page $doc 3 "Fig3_DSP_Packing" 208 110
    $times = [char]0x00D7

    # --- Left Panel (a): Exact 2x3 DSP48E1 Packing ---
    Add-Text $p 4 4 92 6 "(a) Exact 2${times}3 DSP48E1 Packing" -fontSize 10 -bold $true | Out-Null

    # Port A (25-bit)
    Add-Text $p 5 12 43 4.8 "25-bit Port A" -fontSize 8.5 -bold $true | Out-Null
    Add-Box $p 5 17.5 12 10.5 -fill $C.GrayBox -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "u1`n[20:18]" -fontSize 7.5 -bold $true | Out-Null
    Add-Box $p 17 17.5 21 10.5 -fill "#F2F5F8" -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "0...0 guard`n[17:3]" -fontSize 7.2 -textColor $C.TextMuted | Out-Null
    Add-Box $p 38 17.5 10.5 10.5 -fill $C.GrayBox -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "u0`n[2:0]" -fontSize 7.5 -bold $true | Out-Null

    # Port B (18-bit)
    Add-Text $p 52 12 43 4.8 "18-bit Port B" -fontSize 8.5 -bold $true | Out-Null
    Add-Box $p 52 17.5 11.5 10.5 -fill $C.GrayBox -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "v2`n[15:12]" -fontSize 7.2 -bold $true | Out-Null
    Add-Box $p 63.5 17.5 5 10.5 -fill "#F2F5F8" -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "00" -fontSize 7 -textColor $C.TextMuted | Out-Null
    Add-Box $p 68.5 17.5 10.5 10.5 -fill $C.GrayBox -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "v1`n[9:6]" -fontSize 7.2 -bold $true | Out-Null
    Add-Box $p 79 17.5 5 10.5 -fill "#F2F5F8" -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "00" -fontSize 7 -textColor $C.TextMuted | Out-Null
    Add-Box $p 84 17.5 10.5 10.5 -fill $C.GrayBox -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text "v0`n[3:0]" -fontSize 7.2 -bold $true | Out-Null

    # DSP48E1 block
    Add-Box $p 32 35 36 16 -fill $C.AmberLight -stroke $C.AmberBorder -strokePt 1.5 -roundMm 2.5 -text "DSP48E1`n(25${times}18)" -fontSize 9.5 -bold $true | Out-Null
    Add-Polyline $p @(26.5, 28, 26.5, 31.5, 44, 31.5, 44, 35) -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Polyline $p @(73.2, 28, 73.2, 31.5, 56, 31.5, 56, 35) -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null

    # Bits [35:0] 6-slot output
    Add-Line $p 50 51 50 57.5 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Text $p 10 57.5 80 5 "Bits [35:0] (Zero Carry Overlap)" -fontSize 8.5 -bold $true | Out-Null
    $slots = @("u1v2", "u1v1", "u1v0", "u0v2", "u0v1", "u0v0")
    for ($i = 0; $i -lt 6; $i++) {
        $sf = if ($i -lt 3) { $C.AmberLight } else { $C.GrayBox }
        Add-Box $p (5 + $i * 15) 63 15 9 -fill $sf -stroke $C.BlueGrayBd -strokePt 1.0 -roundMm 0 -text $slots[$i] -fontSize 8.2 -bold $true | Out-Null
    }

    # XOR Sign Restore & ACC16
    Add-Line $p 50 72 50 78.5 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Box $p 5 78.5 90 9.5 -fill $C.GreenLight -stroke $C.GreenBorder -strokePt 1.3 -roundMm 2.0 -text "XOR Sign Restore" -fontSize 9 -bold $true | Out-Null

    Add-Line $p 50 88 50 94.5 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Box $p 5 94.5 90 9.5 -fill $C.TealLight -stroke $C.TealBorder -strokePt 1.3 -roundMm 2.0 -text "Signed 16-bit Fabric ACC16" -fontSize 9 -bold $true | Out-Null

    # --- Right Panel (b): W4 Packing DSE (Unified light-gray others + teal Ours) ---
    Add-Text $p 106 3.5 94 10 "(b) W4 Packing DSE`n(2048 Products/Cycle, 200 MHz SAIF)" -fontSize 9.5 -bold $true | Out-Null

    $px = 118; $py = 17; $pw = 72; $ph = 73
    $y0 = $py + $ph
    $lutMax = 75.0; $pwrMax = 3.75

    # Grid & Y ticks (Left: 0..70 kEq.LUT; Right: 0..3.5 W)
    for ($i = 0; $i -le 7; $i++) {
        $valLut = 10.0 * $i
        $gy = $y0 - ($valLut / $lutMax) * $ph
        if ($i -gt 0) { Add-Line $p $px $gy ($px + $pw) $gy -color $C.GridLine -weightPt 0.55 | Out-Null }
        Add-Text $p ($px - 10) ($gy - 2.3) 8.5 4.6 "$([int]$valLut)" -fontSize 7.8 -align "right" -color $C.RedBorder | Out-Null
        Add-Text $p ($px + $pw + 1.5) ($gy - 2.3) 9 4.6 ("{0:F1}" -f (0.5 * $i)) -fontSize 7.8 -align "left" -color $C.TealBorder | Out-Null
    }
    Add-Line $p $px $py $px $y0 -color $C.RedBorder -weightPt 1.1 | Out-Null
    Add-Line $p ($px + $pw) $py ($px + $pw) $y0 -color $C.TealBorder -weightPt 1.1 | Out-Null
    Add-Line $p $px $y0 ($px + $pw) $y0 -color $C.AxisDark -weightPt 1.1 | Out-Null

    Add-Text $p 91 ($py + $ph/2 - 3) 34 6 "Resource (kEq.LUT)" -fontSize 8.5 -bold $true -color $C.RedBorder -angleDeg 90 | Out-Null
    Add-Text $p ($px + $pw - 1) ($py + $ph/2 - 3) 36 6 "SAIF Dynamic Power (W)" -fontSize 8.5 -bold $true -color $C.TealBorder -angleDeg 90 | Out-Null

    $cfg = @("Soft`n(0)", "2${times}2`n(512)", "3${times}2`n(384)", "2${times}3`nOurs`n(340)", "4${times}2`n(256)", "6${times}2`n(256)", "8${times}2`n(128)")
    $pwr = @(1.79, 1.35, 1.24, 1.20, 2.01, 2.10, 3.22)
    $lut = @(35.8, 54.3, 45.1, 42.0, 46.0, 51.3, 63.6)

    $barW = 6.2
    $xs = @(); $lutPts = @()
    for ($i = 0; $i -lt 7; $i++) {
        $cx = $px + ($i + 0.5) * ($pw / 7.0)
        $xs += $cx
        $bh = ($pwr[$i] / $pwrMax) * $ph
        $by = $y0 - $bh

        $bf = if ($i -eq 3) { $C.TealDark } else { "#D5DCE6" }
        $bs = if ($i -eq 3) { $C.AxisDark } else { "#8C99A8" }
        $bw = if ($i -eq 3) { 1.6 } else { 0.8 }
        Add-Box $p ($cx - $barW/2) $by $barW $bh -fill $bf -stroke $bs -strokePt $bw -roundMm 0 | Out-Null

        if ($i -eq 6) {
            Add-Text $p ($cx - 14) ($by - 7.8) 20 7.5 "3.22 W`n(Timing Fail)" -fontSize 6.8 -bold $true -color $C.RedBorder | Out-Null
        } elseif ($i -eq 3) {
            Add-Text $p ($cx - 6.5) ($by - 4.8) 13 4.5 "1.20 W" -fontSize 7.5 -bold $true -color $C.TextDark | Out-Null
        } elseif ($i -eq 0) {
            Add-Text $p ($cx - 5) ($by + 2.2) 10 4.2 "1.79" -fontSize 7.0 -color $C.TextDark | Out-Null
        } else {
            Add-Text $p ($cx - 5) ($by - 4.4) 10 4.2 ("{0:F2}" -f $pwr[$i]) -fontSize 7.0 -color $C.TextDark | Out-Null
        }

        Add-Text $p ($cx - 5.5) ($y0 + 1.5) 11 12 $cfg[$i] -fontSize 7.2 -bold ($i -eq 3) -valign "top" | Out-Null

        $ly = $y0 - ($lut[$i] / $lutMax) * $ph
        $lutPts += $cx; $lutPts += $ly
    }

    # Resource line + markers + labels
    Add-Polyline $p $lutPts -color $C.RedLine -weightPt 1.8 | Out-Null
    for ($i = 0; $i -lt 7; $i++) {
        $cx = $xs[$i]
        $ly = $y0 - ($lut[$i] / $lutMax) * $ph
        Add-Circle $p $cx $ly 1.35 -fill $C.RedLine -stroke $C.White -strokePt 0.6 | Out-Null
        $lblY = if ($i -eq 6) { $ly + 2.2 } else { $ly - 5.0 }
        Add-Text $p ($cx - 5.5) $lblY 11 4.2 ("{0:F1}" -f $lut[$i]) -fontSize 7.2 -bold ($i -eq 3) -color $C.RedBorder | Out-Null
    }

    # Pareto callout box over 2x3
    $cx3 = $xs[3]
    Add-Box $p ($cx3 - 12.5) 51.5 25 8.5 -fill "#EFF6FA" -stroke $C.TealDark -strokePt 0.9 -roundMm 1.2 -text "-32.8% Power`nPareto Optimal" -fontSize 6.8 -bold $true -textColor $C.TealDark | Out-Null
    Add-Line $p $cx3 60.0 $cx3 62.5 -color $C.TealDark -weightPt 0.9 -endArrow 4 -arrowSize 1 | Out-Null

    # Legend inside top-left (3 items)
    Add-Box $p ($px + 2) ($py + 1.5) 38 13.5 -fill "#FFFFFF" -stroke $C.GridLine -strokePt 0.7 -roundMm 1.0 | Out-Null
    Add-Box $p ($px + 4) ($py + 3.2) 5.0 2.3 -fill $C.TealDark -stroke $C.AxisDark -strokePt 0.7 -roundMm 0 | Out-Null
    Add-Text $p ($px + 10) ($py + 2.1) 28 4.2 "Dynamic Power (Ours)" -fontSize 6.8 -align "left" | Out-Null
    Add-Box $p ($px + 4) ($py + 7.2) 5.0 2.3 -fill "#D5DCE6" -stroke "#8C99A8" -strokePt 0.6 -roundMm 0 | Out-Null
    Add-Text $p ($px + 10) ($py + 6.1) 28 4.2 "Dynamic Power (Others)" -fontSize 6.8 -align "left" | Out-Null
    Add-Line $p ($px + 4) ($py + 12.2) ($px + 9) ($py + 12.2) -color $C.RedLine -weightPt 1.5 | Out-Null
    Add-Circle $p ($px + 6.5) ($py + 12.2) 1.0 -fill $C.RedLine -stroke $C.White -strokePt 0.4 | Out-Null
    Add-Text $p ($px + 10) ($py + 10.1) 28 4.2 "Resource (kEq.LUT)" -fontSize 6.8 -align "left" | Out-Null
}

# ==============================================================================
# FIG 4: Intra- & Inter-Operator Shared BG Sparsity (Updated order & palette)
# ==============================================================================
function Build-Fig4($doc) {
    $p = Init-Page $doc 4 "Fig4_Sparsity_Imbalance" 194 106
    $pi = [char]0x03C0

    Add-Text $p 10 2.5 174 6.2 "Intra- & Inter-Operator Shared BG Sparsity in Captured ${pi}0.5 Block 9 (P = 10)" -fontSize 10.5 -bold $true | Out-Null

    # 4-shade monochrome teal-blue palette matching updated figure
    $legCols = @("#D0E3EC", "#7DB2C7", "#3E829E", "#134E66")
    $legTxts = @("BG0 (LSB)", "BG1", "BG2", "BG3 (MSB)")
    Add-Box $p 54 9.8 86 6.0 -fill "#FFFFFF" -stroke $C.GridLine -strokePt 0.7 -roundMm 1.0 | Out-Null
    $lx = 56.5
    for ($j = 0; $j -lt 4; $j++) {
        Add-Box $p $lx 11.6 5.2 2.4 -fill $legCols[$j] -stroke "#7A94A3" -strokePt 0.4 -roundMm 0 | Out-Null
        $tw = if ($j -eq 0 -or $j -eq 3) { 17 } else { 9 }
        Add-Text $p ($lx + 6.0) 10.6 $tw 4.4 $legTxts[$j] -fontSize 7.5 -align "left" | Out-Null
        $lx += (6.0 + $tw + 1.5)
    }

    $px = 21; $py = 19; $pw = 166; $ph = 72
    $y0 = $py + $ph
    $yMax = 114.0

    for ($v = 0; $v -le 100; $v += 20) {
        $gy = $y0 - ($v / $yMax) * $ph
        if ($v -gt 0) { Add-Line $p $px $gy ($px + $pw) $gy -color $C.GridLine -weightPt 0.55 | Out-Null }
        Add-Line $p ($px - 1.2) $gy $px $gy -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Text $p 6 ($gy - 2.3) 13.5 4.6 "$v%" -fontSize 8 -align "right" | Out-Null
    }
    Add-Line $p $px $py $px $y0 -color $C.AxisDark -weightPt 1.1 | Out-Null
    Add-Line $p $px $y0 ($px + $pw) $y0 -color $C.AxisDark -weightPt 1.1 | Out-Null
    Add-Text $p -13 ($py + $ph/2 - 3) 40 6 "Shared Bit-Group Sparsity (%)" -fontSize 8.8 -bold $true -angleDeg 90 | Out-Null

    # Updated forward-pass operator order
    $ops = @(
        @{ name = "QKV`n(avg 41.2%)";     vals = @(1.0, 4.5, 59.8, 99.5) },
        @{ name = "QK`n(avg 37.8%)";      vals = @(0.8, 2.3, 48.8, 99.5) },
        @{ name = "PV`n(avg 98.5%)";      vals = @(96.4, 98.3, 99.3, 100.0) },
        @{ name = "O Proj`n(avg 46.4%)";  vals = @(1.2, 14.0, 70.9, 99.7) },
        @{ name = "Gate/Up`n(avg 41.1%)"; vals = @(1.3, 8.1, 56.6, 98.6) },
        @{ name = "Down`n(avg 65.5%)";    vals = @(2.9, 63.3, 95.6, 100.0) }
    )

    $grpW = $pw / 6.0
    $barW = 5.4
    $gap  = 0.3
    for ($g = 0; $g -lt 6; $g++) {
        $gx = $px + ($g + 0.5) * $grpW
        $startX = $gx - (4 * $barW + 3 * $gap) / 2.0
        for ($b = 0; $b -lt 4; $b++) {
            $val = $ops[$g].vals[$b]
            $bx  = $startX + $b * ($barW + $gap)
            $bh  = [math]::Max(0.5, ($val / $yMax) * $ph)
            $by  = $y0 - $bh
            Add-Box $p $bx $by $barW $bh -fill $legCols[$b] -stroke "#6E8898" -strokePt 0.35 -roundMm 0 | Out-Null

            $txt = "{0:F1}%" -f $val
            if ($g -eq 2) {
                # PV group: clean staggered labels with short leader lines for BG1 & BG3
                if ($b -eq 0 -or $b -eq 2) {
                    Add-Text $p ($bx - 2.4) ($by - 4.4) 10.2 4.0 $txt -fontSize 6.5 -bold $false | Out-Null
                } else {
                    Add-Line $p ($bx + $barW/2) $by ($bx + $barW/2) ($by - 4.0) -color $C.GrayBorder -weightPt 0.6 | Out-Null
                    Add-Text $p ($bx - 2.8) ($by - 8.4) 11.0 4.0 $txt -fontSize 6.6 -bold ($b -eq 3) | Out-Null
                }
            } else {
                Add-Text $p ($bx - 2.8) ($by - 4.4) 11.0 4.0 $txt -fontSize 6.6 -bold ($b -eq 3) | Out-Null
            }
        }
        Add-Text $p ($gx - 13) ($y0 + 1.5) 26 9 $ops[$g].name -fontSize 8.0 -bold $true -valign "top" | Out-Null
    }
}

# ==============================================================================
# FIG 5: High-Sparsity Pipeline Gantt Comparison (NanoBanana Version)
# ==============================================================================
function Build-Fig5($doc) {
    $p = Init-Page $doc 5 "Fig5_Pipeline_Gantt" 198 112
    $times = [char]0x00D7
    $ndash = [char]0x2013

    # --- Panel (a): Unoptimized BG Skip ---
    Add-Text $p 3.5 2.0 185 6.8 "(a) Unoptimized BG Skip (Serial Drain + Weight Reload)" -fontSize 11.2 -bold $true -align "left" | Out-Null

    $ax = 24; $yA1 = 10.5; $yA2 = 24.5; $yA3 = 38.5; $rowH = 10.6; $trackW = 169
    # Subtle alternating lane background bands
    Add-Box $p $ax $yA1 $trackW $rowH -fill "#F5F7FA" -stroke "none" -roundMm 0 | Out-Null
    Add-Box $p $ax $yA3 $trackW $rowH -fill "#F5F7FA" -stroke "none" -roundMm 0 | Out-Null

    Add-Line $p $ax 9.5 $ax 50.5 -color $C.AxisDark -weightPt 1.1 | Out-Null
    Add-Text $p 1.5 $yA1 20.5 $rowH "Off-Chip`nLoad" -fontSize 8.8 -bold $true -align "right" | Out-Null
    Add-Text $p 1.5 $yA2 20.5 $rowH "PE Array`nCompute" -fontSize 8.8 -bold $true -align "right" | Out-Null
    Add-Text $p 1.5 $yA3 20.5 $rowH "Serial`nDrain" -fontSize 8.8 -bold $true -align "right" | Out-Null

    # Geometry matching nanobanana proportions exactly:
    # Load T0, Reload T1, Reload T2 are 3 equal-width adjacent blocks (each 46 mm)
    $xL0 = $ax + 1.2
    $wLoad = 45.5
    $xL1 = $xL0 + $wLoad + 0.3
    $xL2 = $xL1 + $wLoad + 0.3

    # C0 starts partway under T0 (xC0 = ax + 24), C1 under T1, C2 under T2
    $wC  = 15.8; $wD = 18.8; $wLs = 13.5
    $xC0 = $ax + 24.0
    $xD0 = $xC0 + $wC
    $xLS0 = $xD0 + $wD
    $xC1 = $xLS0 + $wLs
    $xD1 = $xC1 + $wC
    $xLS1 = $xD1 + $wD
    $xC2 = $xLS1 + $wLs
    $xD2 = $xC2 + $wC
    $xEndA = $xD2 + $wD + 0.5

    Add-Box $p $xL0 $yA1 $wLoad $rowH -fill "#94A4B8" -stroke "#5A6C82" -strokePt 1.2 -roundMm 2.0 -text "Load W + IA (T0)" -fontSize 8.8 -bold $true | Out-Null
    Add-Box $p $xL1 $yA1 $wLoad $rowH -fill "#94A4B8" -stroke "#5A6C82" -strokePt 1.2 -roundMm 2.0 -text "Reload W + IA (T1)" -fontSize 8.8 -bold $true | Out-Null
    Add-Box $p $xL2 $yA1 $wLoad $rowH -fill "#94A4B8" -stroke "#5A6C82" -strokePt 1.2 -roundMm 2.0 -text "Reload W + IA (T2)" -fontSize 8.8 -bold $true | Out-Null

    $cStartsA = @($xC0, $xC1, $xC2)
    for ($i = 0; $i -lt 3; $i++) {
        $cx = $cStartsA[$i]
        # Dashed downward trigger arrow from Load -> C
        Add-Line $p $cx ($yA1 + $rowH) $cx $yA2 -color "#5A6C82" -weightPt 1.0 -pattern 2 -endArrow 4 -arrowSize 1 | Out-Null
        # Compute block
        Add-Box $p $cx $yA2 $wC $rowH -fill $C.TealDark -stroke $C.TealBorder -strokePt 1.2 -roundMm 2.0 -text "C$i" -fontSize 10.0 -bold $true -textColor $C.White | Out-Null
        # Drain stall dashed box
        Add-Box $p ($cx + $wC + 0.3) $yA2 ($wD - 0.6) $rowH -fill "#FCE6E0" -stroke "#C85A44" -strokePt 1.1 -linePattern 2 -roundMm 2.0 -text "Drain`nstall" -fontSize 8.0 -bold $true -textColor "#9A3420" | Out-Null
        # Dashed downward red arrow C -> D
        Add-Line $p ($cx + $wC) ($yA2 + $rowH) ($cx + $wC) $yA3 -color "#C85A44" -weightPt 1.0 -pattern 2 -endArrow 4 -arrowSize 1 | Out-Null
        # Serial Drain block
        Add-Box $p ($cx + $wC) $yA3 $wD $rowH -fill "#DA634A" -stroke "#9A3420" -strokePt 1.2 -roundMm 2.0 -text "D$i" -fontSize 10.0 -bold $true -textColor $C.White | Out-Null
        # Load stall dashed box (after D0 and D1)
        if ($i -lt 2) {
            Add-Box $p ($cx + $wC + $wD + 0.3) $yA2 ($wLs - 0.6) $rowH -fill "#E9EEF4" -stroke "#5D6F82" -strokePt 1.1 -linePattern 2 -roundMm 2.0 -text "Load`nstall" -fontSize 8.0 -bold $true -textColor "#2D3B4A" | Out-Null
        }
    }

    # Red dotted T0-T2 Done vertical reference line
    Add-Line $p $xEndA 9.5 $xEndA 50.5 -color "#C85A44" -weightPt 1.3 -pattern 3 | Out-Null
    Add-Text $p ($xEndA + 1.0) $yA2 12.5 $rowH "T0${ndash}T2`nDone" -fontSize 8.2 -bold $true -color "#9A3420" -align "center" | Out-Null

    # Section divider
    Add-Line $p 3.5 53 194 53 -color "#CFD8E2" -weightPt 1.1 | Out-Null

    # --- Panel (b): Proposed Pipelined Dataflow ---
    Add-Text $p 3.5 55.0 185 6.8 "(b) Proposed Pipelined Dataflow (L64 Snapshot + Weight Reuse)" -fontSize 11.2 -bold $true -align "left" | Out-Null

    $yB1 = 63.5; $yB2 = 77.5; $yB3 = 91.5
    # Subtle alternating lane background bands
    Add-Box $p $ax $yB1 $trackW $rowH -fill "#F5F7FA" -stroke "none" -roundMm 0 | Out-Null
    Add-Box $p $ax $yB3 $trackW $rowH -fill "#F5F7FA" -stroke "none" -roundMm 0 | Out-Null

    Add-Line $p $ax 62.5 $ax 104.0 -color $C.AxisDark -weightPt 1.1 | Out-Null
    Add-Line $p $ax 104.0 194 104.0 -color $C.AxisDark -weightPt 1.1 | Out-Null
    Add-Text $p 1.5 $yB1 20.5 $rowH "Off-Chip`nLoad" -fontSize 8.8 -bold $true -align "right" | Out-Null
    Add-Text $p 1.5 $yB2 20.5 $rowH "PE Array`nCompute" -fontSize 8.8 -bold $true -align "right" | Out-Null
    Add-Text $p 1.5 $yB3 20.5 $rowH "Snapshot`n& L64 Drain" -fontSize 8.6 -bold $true -align "right" | Out-Null

    # Off-Chip Load: W/KV4 Once + IA0 aligned right to xC0B, then IA1 & IA2
    $xC0B = $ax + 39.5
    $wCB  = 14.5
    $wDB  = 12.2
    Add-Box $p $xL0 $yB1 ($xC0B - $xL0) $rowH -fill "#BFE4CA" -stroke $C.GreenBorder -strokePt 1.2 -roundMm 2.0 -text "Load W / KV4 Once + IA0`n(Resident across M0..M4)" -fontSize 7.8 -bold $true -textColor "#1A3D2B" | Out-Null
    Add-Box $p $xC0B $yB1 9.5 $rowH -fill "#D7EAF6" -stroke "#4A7DA5" -strokePt 1.1 -roundMm 2.0 -text "IA1" -fontSize 8.4 -bold $true | Out-Null
    Add-Box $p ($xC0B + $wCB + 0.5) $yB1 9.5 $rowH -fill "#D7EAF6" -stroke "#4A7DA5" -strokePt 1.1 -roundMm 2.0 -text "IA2" -fontSize 8.4 -bold $true | Out-Null
    Add-Line $p $xC0B ($yB1 + $rowH) $xC0B $yB2 -color $C.GreenBorder -weightPt 1.1 -pattern 2 -endArrow 4 -arrowSize 1 | Out-Null

    # Back-to-back Compute: C0 | C1 | C2 & overlapped D0 | D1 | D2
    for ($i = 0; $i -lt 3; $i++) {
        $cx = $xC0B + $i * $wCB
        Add-Box $p $cx $yB2 $wCB $rowH -fill $C.TealDark -stroke $C.TealBorder -strokePt 1.2 -roundMm 2.0 -text "C$i" -fontSize 10.0 -bold $true -textColor $C.White | Out-Null
        $dx = $cx + $wCB
        Add-Line $p $dx ($yB2 + $rowH) $dx $yB3 -color "#C47D18" -weightPt 1.1 -pattern 2 -endArrow 4 -arrowSize 1 | Out-Null
        Add-Box $p $dx $yB3 $wDB $rowH -fill "#E3755B" -stroke "#9A3420" -strokePt 1.1 -roundMm 2.0 -text "D$i" -fontSize 9.6 -bold $true -textColor $C.White | Out-Null
    }
    Add-Text $p ($ax + 1.5) $yB3 ($xC0B + $wCB - $ax - 3.0) $rowH "1-cycle ACC16 snapshot`nlatch -> concurrent L64 drain" -fontSize 7.8 -bold $true -color "#B36B08" -align "center" | Out-Null

    # Vertical dotted guides & Saved Latency callout (nanobanana light-blue card)
    $xEndB = $xC0B + 3 * $wCB + $wDB
    Add-Line $p $xEndB 62.5 $xEndB 104.0 -color $C.TealDark -weightPt 1.3 -pattern 3 | Out-Null
    Add-Line $p $xEndA 62.5 $xEndA 104.0 -color "#C85A44" -weightPt 1.3 -pattern 3 | Out-Null

    $midSpan = ($xEndB + $xEndA) / 2.0
    Add-Text $p ($xEndB + 1) ($yB1 + 1.8) ($xEndA - $xEndB - 2) 6 "No weight reloads (5${times}${ndash}40${times} reuse)" -fontSize 8.6 -bold $true -color $C.GreenBorder | Out-Null
    Add-Box $p ($midSpan - 27) ($yB2 - 3.0) 54 9.2 -fill "#EBF2F7" -stroke $C.TealDark -strokePt 1.1 -roundMm 1.8 -text "Saved Latency for T0${ndash}T2`n(Drain & Reload Bubbles Eliminated)" -fontSize 7.8 -bold $true -textColor $C.TextDark | Out-Null
    Add-Line $p ($xEndB + 1.5) ($yB2 + 9.2) ($xEndA - 1.5) ($yB2 + 9.2) -color $C.TealDark -weightPt 1.9 -beginArrow 4 -endArrow 4 -arrowSize 2 | Out-Null

    Add-Text $p $ax 105.2 (194 - $ax) 5.5 "Relative Execution Timeline (Illustrative High-Sparsity Regime, 3 Tiles T0${ndash}T2)" -fontSize 8.8 -bold $true | Out-Null
}

# ==============================================================================
# FIG 6: Overall Microarchitecture of the 10x256 u_dut Core
# ==============================================================================
function Build-Fig6($doc) {
    $p = Init-Page $doc 6 "Fig6_Architecture" 196 108

    # Outer dashed u_dut Core boundary (single clean header, no duplicate footer)
    Add-Box $p 4 4 188 99 -fill "#FFFFFF" -stroke $C.TealDark -strokePt 1.6 -linePattern 2 -roundMm 2.0 | Out-Null
    Add-Text $p 8 5.5 180 6 "u_dut Core  (VC709 200 MHz, 88.9k LUT, 425 DSP, 6-CR Floorplan)" -fontSize 10 -bold $true -color $C.TextDark -align "left" | Out-Null

    # Top Scheduler bar
    Add-Box $p 9 13 178 9 -fill $C.GrayBox -stroke $C.GrayBorder -strokePt 1.1 -roundMm 2.0 -text "Tile & Plane Scheduler  (Bank Ownership / Resident Reuse / Handshake)" -fontSize 8.8 -bold $true | Out-Null

    # Left Top: Ping-Pong IA BRAM & 16-K Zero Detector
    Add-Box $p 9 29 36 28 -fill $C.TealLight -stroke $C.TealBorder -strokePt 1.2 -roundMm 2.2 -text "Ping-Pong`nIA BRAM`n(128-B Window`nWrite)" -fontSize 8.5 -bold $true | Out-Null
    Add-Box $p 51 29 34 28 -fill $C.TealLight -stroke $C.TealBorder -strokePt 1.2 -roundMm 2.2 -text "16-K Window`nCompensated`nBG Zero`nDetector" -fontSize 8.5 -bold $true | Out-Null
    Add-Line $p 45 43 51 43 -color $C.TealBorder -weightPt 1.1 -endArrow 4 | Out-Null

    # Left Bottom: Resident W4 / KV-INT4 Half-Buffer BRAM
    Add-Box $p 9 63 36 33 -fill $C.GreenLight -stroke $C.GreenBorder -strokePt 1.2 -roundMm 2.2 -text "Resident W4 /`nKV-INT4`nHalf-Buffer BRAM`n(128-B Write)" -fontSize 8.3 -bold $true | Out-Null

    # Center: 10x256 DSP-Packed PE Array
    Add-Box $p 92 29 61 67 -fill $C.AmberPale -stroke $C.AmberBorder -strokePt 1.5 -roundMm 2.5 | Out-Null
    Add-Text $p 93 30.5 59 6 "10 x 256 DSP-Packed PE Array" -fontSize 9.2 -bold $true | Out-Null
    Add-Box $p 95.5 38 54 27 -fill $C.AmberLight -stroke $C.AmberBorder -strokePt 1.0 -roundMm 2.0 -text "5 Token Pairs x 85 Clusters`n= 425 DSP48E1 (2x3 Packing)`n+`n10 Fabric Tail Lanes" -fontSize 8.2 -bold $true | Out-Null
    Add-Box $p 95.5 68.5 54 24 -fill $C.AmberLight -stroke $C.AmberBorder -strokePt 1.0 -roundMm 2.0 -text "Local Signed 16-bit`nAccumulators (ACC16)" -fontSize 8.5 -bold $true | Out-Null
    Add-Line $p 122.5 65 122.5 68.5 -color $C.AmberBorder -weightPt 1.1 -endArrow 4 | Out-Null

    # Right: Snapshot Bank & 64-Lane Drain
    Add-Box $p 160 29 27 28 -fill $C.RedLight -stroke $C.RedBorder -strokePt 1.2 -roundMm 2.2 -text "ACC16`nSnapshot`nBank`n(40,960 FFs)" -fontSize 8.2 -bold $true | Out-Null
    Add-Box $p 160 64 27 28 -fill $C.RedLight -stroke $C.RedBorder -strokePt 1.2 -roundMm 2.2 -text "64-Lane`nParallel Row`nDrain &`nDequantizer" -fontSize 8.2 -bold $true | Out-Null

    # Scheduler control arrows (downward)
    Add-Line $p 27 22 27 29 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Line $p 68 22 68 29 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Line $p 122.5 22 122.5 29 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Line $p 173.5 22 173.5 29 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null

    # Zero Detector -> PE Array (Active K-Index) & Zero-Operand CE Gating
    Add-Polyline $p @(68, 57, 68, 66, 92, 66) -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Text $p 46 61.5 45 4.2 "Active K-Index" -fontSize 7.6 -bold $true | Out-Null

    # Weight BRAM -> PE Array (Indexed Weight Read)
    Add-Line $p 45 78 92 78 -color $C.GreenBorder -weightPt 1.2 -endArrow 4 | Out-Null
    Add-Text $p 46 72.5 45 4.8 "Indexed Weight Read" -fontSize 7.4 -bold $true | Out-Null
    Add-Text $p 46 78.6 45 4.5 "(8x32 Ch Groups)" -fontSize 7.2 -bold $true -color $C.TextMuted | Out-Null

    # Zero-Operand CE Gating
    Add-Line $p 45 90 92 90 -color $C.AxisDark -weightPt 1.1 -endArrow 4 | Out-Null
    Add-Box $p 52 86.5 33 7.0 -fill "#FFFFFF" -stroke "none" -text "Zero-Operand`nCE Gating" -fontSize 7.4 -bold $true | Out-Null

    # ACC16 -> Snapshot Bank -> 64-Lane Drain -> Partial Sums
    Add-Polyline $p @(149.5, 80.5, 156.5, 80.5, 156.5, 43, 160, 43) -color $C.AxisDark -weightPt 1.2 -endArrow 4 | Out-Null
    Add-Line $p 173.5 57 173.5 64 -color $C.AxisDark -weightPt 1.2 -endArrow 4 | Out-Null
    Add-Line $p 173.5 92 173.5 97.5 -color $C.AxisDark -weightPt 1.2 -endArrow 4 | Out-Null
    Add-Text $p 158 97.6 31 4.5 "Partial Sums" -fontSize 8.0 -bold $true | Out-Null
}

# ==============================================================================
# FIG 7: Multi-BW 17-Point Sweep (10x256) + Block 9 Core Energy Ablation
# ==============================================================================
function Build-Fig7($doc) {
    $p = Init-Page $doc 7 "Fig7_Evaluation" 222 106
    $pi = [char]0x03C0
    $times = [char]0x00D7
    $approx = [char]0x2248

    # --- Left Panel (a): Controlled 17-Point Sweep Across Bandwidths (10x256) ---
    Add-Text $p 12 2.5 112 6.0 "(a) Controlled 17-Point Sweep Across Bandwidths (10${times}256)" -fontSize 9.6 -bold $true | Out-Null

    $px = 18; $py = 11.5; $pw = 78; $ph = 78
    $y0 = $py + $ph
    $yMaxA = 2000.0

    # Horizontal gridlines & Y ticks (0..2000)
    for ($v = 0; $v -le 2000; $v += 500) {
        $gy = $y0 - ($v / $yMaxA) * $ph
        if ($v -gt 0) { Add-Line $p $px $gy ($px + $pw + 32) $gy -color "#EEF2F6" -weightPt 0.5 | Out-Null }
        Add-Line $p ($px - 1.2) $gy $px $gy -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Text $p 4 ($gy - 2.2) 12.5 4.4 "$v" -fontSize 7.6 -align "right" | Out-Null
    }
    # X ticks (10%..90%)
    for ($s = 10; $s -le 90; $s += 10) {
        $gx = $px + (($s - 10) / 80.0) * $pw
        if ($s -gt 10) { Add-Line $p $gx $py $gx $y0 -color "#F1F4F8" -weightPt 0.45 | Out-Null }
        Add-Line $p $gx $y0 $gx ($y0 + 1.3) -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Text $p ($gx - 5) ($y0 + 1.7) 10 4.2 "$s%" -fontSize 7.2 | Out-Null
    }
    Add-Line $p $px $py $px $y0 -color $C.AxisDark -weightPt 1.0 | Out-Null
    Add-Line $p $px $y0 ($px + $pw + 32) $y0 -color $C.AxisDark -weightPt 1.0 | Out-Null

    Add-Text $p -16 ($py + $ph/2 - 3) 44 6 "Effective Throughput (GOPS)" -fontSize 8.5 -bold $true -angleDeg 90 | Out-Null
    Add-Text $p $px ($y0 + 7.2) $pw 5 "Shared BG Sparsity (%)" -fontSize 8.5 -bold $true | Out-Null

    # Exact 17-point curves (10%..90% step 5%) extracted from updated fig7_evaluation.svg
    $ySvgToGops = { param($ys) ($ys | ForEach-Object { [math]::Round((287.29 - $_) / 0.132207, 1) }) }
    $d1_16 = & $ySvgToGops @(256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4,256.4)
    $d1_4  = & $ySvgToGops @(268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1,268.1)
    $d2_16 = & $ySvgToGops @(253.3,251.5,249.5,247.2,244.6,241.8,238.5,234.6,230.2,224.9,218.5,211.0,210.6,210.4,210.2,210.0,209.8)
    $d2_8  = & $ySvgToGops @(253.7,251.9,249.9,249.1,249.1,249.0,248.9,248.9,248.8,248.8,248.7,248.7,248.6,248.6,248.5,248.4,248.4)
    $d2_4  = & $ySvgToGops @(268.1,268.1,268.1,268.1,268.0,268.0,268.0,268.0,268.0,268.0,268.0,267.9,267.9,267.9,267.9,267.9,267.9)
    $d3_16 = & $ySvgToGops @(250.9,248.9,246.5,243.9,240.9,237.5,233.5,228.8,223.3,216.6,208.3,197.8,184.2,165.8,140.0,102.0,44.7)
    $d3_8  = & $ySvgToGops @(251.4,249.3,247.1,244.5,241.6,238.3,234.4,229.9,224.6,218.1,210.2,200.3,187.5,170.3,148.6,145.2,141.9)
    $d3_4  = & $ySvgToGops @(252.2,250.2,248.1,245.6,242.9,239.8,236.1,231.9,227.0,221.1,217.6,216.7,215.8,214.8,213.9,212.9,212.0)

    function Draw-Curve17($arr, [string]$col, [double]$wt, [int]$pat, [string]$mk) {
        $pts = @()
        for ($i = 0; $i -lt 17; $i++) {
            $gx = $px + ($i / 16.0) * $pw
            $gy = $y0 - ($arr[$i] / $yMaxA) * $ph
            $pts += $gx; $pts += $gy
        }
        Add-Polyline $p $pts -color $col -weightPt $wt -pattern $pat | Out-Null
        if ($mk -ne "none") {
            for ($i = 0; $i -lt 17; $i += 2) {
                $gx = $px + ($i / 16.0) * $pw
                $gy = $y0 - ($arr[$i] / $yMaxA) * $ph
                if ($mk -eq "circle")   { Add-Circle $p $gx $gy 1.0 -fill $col -stroke $C.White -strokePt 0.35 | Out-Null }
                if ($mk -eq "triangle") { Add-TriangleMarker $p $gx $gy 1.0 -fill $col -stroke $C.White -strokePt 0.3 | Out-Null }
            }
            # Also ensure 85% point marker for sharp knee visibility
            $gx15 = $px + (15.0 / 16.0) * $pw
            $gy15 = $y0 - ($arr[15] / $yMaxA) * $ph
            if ($mk -eq "circle")   { Add-Circle $p $gx15 $gy15 1.0 -fill $col -stroke $C.White -strokePt 0.35 | Out-Null }
        }
    }

    function Draw-Band17($upperArr, $lowerArr, [string]$fillHex, [int]$transPct = 86) {
        [double[]]$pts = New-Object 'double[]' (35 * 2)
        $k = 0
        for ($i = 0; $i -lt 17; $i++) {
            $pts[$k++] = To-In ($px + ($i / 16.0) * $pw)
            $pts[$k++] = Y-Visio ($y0 - ($upperArr[$i] / $yMaxA) * $ph)
        }
        for ($i = 16; $i -ge 0; $i--) {
            $pts[$k++] = To-In ($px + ($i / 16.0) * $pw)
            $pts[$k++] = Y-Visio ($y0 - ($lowerArr[$i] / $yMaxA) * $ph)
        }
        # Close polygon back to first point
        $pts[$k++] = $pts[0]
        $pts[$k++] = $pts[1]
        $s = $p.DrawPolyline($pts, 0)
        Set-Cell $s "FillPattern"      "1"
        Set-Cell $s "FillForegnd"      (Hex-ToRGB $fillHex)
        Set-Cell $s "FillForegndTrans" "$transPct%"
        Set-Cell $s "LinePattern"      "0"
    }

    # Shaded bandwidth envelopes behind the curves:
    # 1) D3 @ 4..16 GB/s (translucent teal)  2) D2 @ 4..16 GB/s (translucent red)  3) D1 @ 4..16 GB/s (translucent slate)
    Draw-Band17 $d3_16 $d3_4 $C.TealDark 87
    Draw-Band17 $d2_16 $d2_4 $C.RedLine  87
    Draw-Band17 $d1_16 $d1_4 "#4F5D6B"   85

    Draw-Curve17 $d1_16 "#4F5D6B" 1.3 2 "none"
    Draw-Curve17 $d1_4  "#4F5D6B" 1.1 3 "none"
    Draw-Curve17 $d2_4  $C.RedLine 1.1 3 "triangle"
    Draw-Curve17 $d2_8  $C.RedLine 1.3 2 "triangle"
    Draw-Curve17 $d2_16 $C.RedLine 1.7 1 "triangle"
    Draw-Curve17 $d3_4  $C.TealDark 1.3 3 "circle"
    Draw-Curve17 $d3_8  $C.TealDark 1.5 2 "circle"
    Draw-Curve17 $d3_16 $C.TealDark 1.9 1 "circle"

    # Right-side inline curve labels (cleanly stacked, zero overlap)
    $lxA = $px + $pw + 1.8
    Add-Text $p $lxA ($y0 - (1835/$yMaxA)*$ph - 2.2) 34 4.4 "D3 @ 16 GB/s: 1835 GOPS" -fontSize 6.8 -bold $true -color $C.TealDark -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (1100/$yMaxA)*$ph - 2.2) 34 4.4 "D3 @ 8 GB/s: 1100 GOPS"  -fontSize 6.8 -bold $true -color $C.TealDark -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (625/$yMaxA)*$ph - 2.2)  34 4.4 "D2 @ 16 GB/s: 587 GOPS"  -fontSize 6.8 -bold $true -color $C.RedBorder -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (525/$yMaxA)*$ph - 2.2)  34 4.4 "D3 @ 4 GB/s: 570 GOPS"   -fontSize 6.8 -bold $true -color $C.TealDark -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (315/$yMaxA)*$ph - 2.2)  34 4.4 "D2 @ 8 GB/s: 295 GOPS"   -fontSize 6.6 -color $C.RedBorder -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (232/$yMaxA)*$ph - 2.2)  36 4.4 "D1 @ 8-16 GB/s: 232-235" -fontSize 6.4 -bold $true -color "#4F5D6B" -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (155/$yMaxA)*$ph - 2.2)  34 4.4 "D2 @ 4 GB/s: 148 GOPS"   -fontSize 6.4 -color $C.RedBorder -align "left" | Out-Null
    Add-Text $p $lxA ($y0 - (75/$yMaxA)*$ph - 2.2)   34 4.4 "D1 @ 4 GB/s: 146 GOPS"   -fontSize 6.4 -color "#4F5D6B" -align "left" | Out-Null

    # Key insight callout box + pointer arrow
    Add-Box $p ($px + 10) 41 44 10 -fill "#FFFFFF" -stroke $C.TealDark -strokePt 0.9 -roundMm 1.5 -text "D3 @ 4 GB/s ${approx} D2 @ 16 GB/s`n(4${times} lower external BW demand)" -fontSize 6.8 -bold $true -textColor $C.TextDark | Out-Null
    Add-Line $p ($px + 42) 51 ($px + 0.92*$pw) ($y0 - (585/$yMaxA)*$ph) -color $C.TealDark -weightPt 0.9 -endArrow 4 -arrowSize 1 | Out-Null

    # Legend (a) two-column compact box
    Add-Box $p ($px + 1.5) ($py + 1.5) 57 14.5 -fill "#FFFFFF" -stroke $C.GridLine -strokePt 0.6 -roundMm 1.0 | Out-Null
    Add-Line $p ($px + 3) ($py + 4.3) ($px + 8.5) ($py + 4.3) -color $C.TealDark -weightPt 1.6 | Out-Null
    Add-Circle $p ($px + 5.75) ($py + 4.3) 0.9 -fill $C.TealDark -stroke $C.White -strokePt 0.3 | Out-Null
    Add-Text $p ($px + 9.2) ($py + 2.4) 22 4.0 "D3: +Reuse & Snap." -fontSize 6.3 -align "left" | Out-Null
    Add-Line $p ($px + 3) ($py + 8.8) ($px + 8.5) ($py + 8.8) -color $C.RedLine -weightPt 1.4 | Out-Null
    Add-TriangleMarker $p ($px + 5.75) ($py + 8.8) 0.9 -fill $C.RedLine -stroke $C.White -strokePt 0.3 | Out-Null
    Add-Text $p ($px + 9.2) ($py + 6.9) 22 4.0 "D2: +BG Skip" -fontSize 6.3 -align "left" | Out-Null
    Add-Line $p ($px + 3) ($py + 13.3) ($px + 8.5) ($py + 13.3) -color "#4F5D6B" -weightPt 1.2 -pattern 2 | Out-Null
    Add-Text $p ($px + 9.2) ($py + 11.4) 22 4.0 "D1: Packed Dense" -fontSize 6.3 -align "left" | Out-Null

    Add-Line $p ($px + 32.5) ($py + 4.3) ($px + 37.5) ($py + 4.3) -color $C.AxisDark -weightPt 1.3 -pattern 1 | Out-Null
    Add-Text $p ($px + 38.2) ($py + 2.4) 19 4.0 "16 GB/s (Solid)" -fontSize 6.3 -align "left" | Out-Null
    Add-Line $p ($px + 32.5) ($py + 8.8) ($px + 37.5) ($py + 8.8) -color $C.AxisDark -weightPt 1.3 -pattern 2 | Out-Null
    Add-Text $p ($px + 38.2) ($py + 6.9) 19 4.0 "8 GB/s (Dashed)" -fontSize 6.3 -align "left" | Out-Null
    Add-Line $p ($px + 32.5) ($py + 13.3) ($px + 37.5) ($py + 13.3) -color $C.AxisDark -weightPt 1.3 -pattern 3 | Out-Null
    Add-Text $p ($px + 38.2) ($py + 11.4) 19 4.0 "4 GB/s (Dotted)" -fontSize 6.3 -align "left" | Out-Null

    # --- Right Panel (b): Captured pi0.5 Block 9 Ablation (Core Dynamic Energy mJ) ---
    Add-Text $p 129 2.5 91 5.8 "(b) Captured ${pi}0.5 Block 9 Ablation (KV-INT4, Core-Only)" -fontSize 8.8 -bold $true | Out-Null

    $bx = 143; $by = 19.5; $bw = 66; $bh = 70
    $by0 = $by + $bh
    $tMax = 550.0; $eMax = 44.0

    # Legend (b) centered cleanly above plot (single-line items)
    Add-Box $p ($bx - 1) 10.2 68 6.0 -fill "#FFFFFF" -stroke $C.GridLine -strokePt 0.6 -roundMm 0.8 | Out-Null
    Add-Box $p ($bx + 1.2) 12.0 4.8 2.4 -fill "#4B5867" -stroke "none" -roundMm 0 | Out-Null
    Add-Text $p ($bx + 6.8) 11.0 30 4.4 "Throughput (D1/D2/D3)" -fontSize 6.8 -align "left" | Out-Null
    Add-Line $p ($bx + 37.5) 13.2 ($bx + 42.5) 13.2 -color "#C47D18" -weightPt 1.6 | Out-Null
    Add-Circle $p ($bx + 40.0) 13.2 1.0 -fill "#C47D18" -stroke $C.White -strokePt 0.35 | Out-Null
    Add-Text $p ($bx + 43.5) 11.0 23 4.4 "Core Energy (mJ)" -fontSize 6.8 -align "left" | Out-Null

    # Left Y (0..500 GOPS) & Right Y (0..40 mJ)
    for ($v = 0; $v -le 500; $v += 100) {
        $gy = $by0 - ($v / $tMax) * $bh
        if ($v -gt 0) { Add-Line $p $bx $gy ($bx + $bw) $gy -color $C.GridLine -weightPt 0.55 | Out-Null }
        Add-Line $p ($bx - 1.1) $gy $bx $gy -color $C.AxisDark -weightPt 0.8 | Out-Null
        Add-Text $p ($bx - 9.5) ($gy - 2.2) 8.0 4.4 "$v" -fontSize 7.5 -align "right" | Out-Null
    }
    for ($e = 0; $e -le 40; $e += 10) {
        $gy = $by0 - ($e / $eMax) * $bh
        Add-Line $p ($bx + $bw) $gy ($bx + $bw + 1.1) $gy -color "#B36B08" -weightPt 0.8 | Out-Null
        Add-Text $p ($bx + $bw + 1.8) ($gy - 2.2) 7.5 4.4 "$e" -fontSize 7.5 -align "left" -color "#B36B08" | Out-Null
    }
    Add-Line $p $bx $by $bx $by0 -color $C.AxisDark -weightPt 1.0 | Out-Null
    Add-Line $p ($bx + $bw) $by ($bx + $bw) $by0 -color "#B36B08" -weightPt 1.0 | Out-Null
    Add-Line $p $bx $by0 ($bx + $bw) $by0 -color $C.AxisDark -weightPt 1.0 | Out-Null

    Add-Text $p 111 ($by + $bh/2 - 3) 44 6 "Effective Throughput (GOPS)" -fontSize 8.2 -bold $true -angleDeg 90 | Out-Null
    Add-Text $p ($bx + $bw - 8) ($by + $bh/2 - 3) 44 6 "Core Dynamic Energy (mJ)" -fontSize 8.2 -bold $true -color "#B36B08" -angleDeg 90 | Out-Null

    $bNames = @("1. Packed`nDense (D1)", "2. + BG`nSkip (D2)", "3. + Reuse,`nSnap. & Gate (D3)")
    $tVals  = @(228.1, 395.2, 474.8)
    $eVals  = @(34.11, 24.17, 20.66)
    $bCols  = @("#4B5867", "#C85A56", $C.TealDark)

    $colW = 14.5
    $ePts = @(); $bxs = @()
    for ($i = 0; $i -lt 3; $i++) {
        $cx = $bx + ($i + 0.5) * ($bw / 3.0)
        $bxs += $cx
        $hBar = ($tVals[$i] / $tMax) * $bh
        $yBar = $by0 - $hBar

        Add-Box $p ($cx - $colW/2) $yBar $colW $hBar -fill $bCols[$i] -stroke $C.AxisDark -strokePt 0.9 -roundMm 0 | Out-Null
        Add-Text $p ($cx - 9) ($yBar - 4.8) 18 4.5 ("{0:F1}" -f $tVals[$i]) -fontSize 8.2 -bold $true | Out-Null
        Add-Text $p ($cx - 11.5) ($by0 + 1.6) 23 10.5 $bNames[$i] -fontSize 7.2 -bold ($i -eq 2) -valign "top" | Out-Null

        $ye = $by0 - ($eVals[$i] / $eMax) * $bh
        $ePts += $cx; $ePts += $ye
    }

    # Highlight text inside D3 bar
    Add-Text $p ($bxs[2] - 8.0) ($by0 - (365.0/$tMax)*$bh) 16 9 "2.08${times} vs D1`n100.7% Ideal" -fontSize 6.8 -bold $true -color $C.White | Out-Null

    # Core Dynamic Energy line + markers + cards
    Add-Polyline $p $ePts -color "#C47D18" -weightPt 2.0 | Out-Null
    for ($i = 0; $i -lt 3; $i++) {
        $ye = $by0 - ($eVals[$i] / $eMax) * $bh
        Add-Circle $p $bxs[$i] $ye 1.6 -fill "#C47D18" -stroke $C.White -strokePt 0.65 | Out-Null
    }
    Add-Text $p ($bxs[0] - 11) ($by0 - (34.11/$eMax)*$bh - 9.2) 22 7.5 "34.11 mJ`n(3.62 W ${times} 9.41 ms)" -fontSize 6.6 -bold $true -color "#A66308" | Out-Null
    Add-Box $p ($bxs[1] - 11) ($by0 - (24.17/$eMax)*$bh + 2.8) 22 7.5 -fill "#C47D18" -stroke "none" -roundMm 0.8 -text "24.17 mJ (-29.1%)`n4.45 W ${times} 5.43 ms" -fontSize 6.2 -bold $true -textColor $C.White | Out-Null
    Add-Box $p ($bxs[2] - 11) ($by0 - (20.66/$eMax)*$bh + 2.8) 22 7.5 -fill "#C47D18" -stroke "none" -roundMm 0.8 -text "20.66 mJ (-39.4%)`n4.57 W ${times} 4.52 ms" -fontSize 6.2 -bold $true -textColor $C.White | Out-Null
}

# ==============================================================================
# MAIN EXECUTION
# ==============================================================================
$vsdxPath = Join-Path $OutputDir "$BaseName.vsdx"
$pdfPath  = Join-Path $OutputDir "$BaseName.pdf"
if (Test-Path $vsdxPath) {
    try {
        $fs = [System.IO.File]::Open($vsdxPath, 'Open', 'ReadWrite', 'None')
        $fs.Close()
    } catch {
        Write-Host "Target VSDX is locked by another process; writing to ${BaseName}_updated.vsdx instead."
        $vsdxPath = Join-Path $OutputDir "${BaseName}_updated.vsdx"
        $pdfPath  = Join-Path $OutputDir "${BaseName}_updated.pdf"
    }
}

Write-Host "Starting Microsoft Visio via COM..."
$app = New-Object -ComObject Visio.Application
$app.Visible = [bool]$ShowVisio
$app.AlertResponse = 1
$app.ScreenUpdating = 0

try {
    $doc = $app.Documents.Add("")
    Build-Fig1 $doc; Write-Host "  [1/7] Built Fig1_Edge_VLA"
    Build-Fig2 $doc; Write-Host "  [2/7] Built Fig2_Quant_Sparsity"
    Build-Fig3 $doc; Write-Host "  [3/7] Built Fig3_DSP_Packing"
    Build-Fig4 $doc; Write-Host "  [4/7] Built Fig4_Sparsity_Imbalance"
    Build-Fig5 $doc; Write-Host "  [5/7] Built Fig5_Pipeline_Gantt"
    Build-Fig6 $doc; Write-Host "  [6/7] Built Fig6_Architecture"
    Build-Fig7 $doc; Write-Host "  [7/7] Built Fig7_Evaluation"

    $app.ScreenUpdating = 1
    $doc.SaveAs($vsdxPath)
    Write-Host "Saved VSDX: $vsdxPath"

    # Export combined multi-page PDF
    $doc.ExportAsFixedFormat(1, $pdfPath, 1, 0)
    Write-Host "Exported PDF: $pdfPath"

    # Export per-page PNG previews
    foreach ($pg in $doc.Pages) {
        $png = Join-Path $previewDir ("$($pg.NameU).png")
        $pg.Export($png)
        Write-Host "Exported PNG: $png"
    }

    $doc.Close()
} finally {
    if (-not $ShowVisio) {
        $app.Quit()
    }
    [System.Runtime.Interopservices.Marshal]::ReleaseComObject($app) | Out-Null
}

Write-Host "DONE!"
