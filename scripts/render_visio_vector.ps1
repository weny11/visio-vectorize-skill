#requires -version 5.1
<#
Render a pure-vector editable Visio redraw from flow_v4_layout.json.

Usage:
  powershell -ExecutionPolicy Bypass -File .\render_flow_v4_vector.ps1
#>

param(
    [string]$LayoutPath = (Join-Path (Get-Location) "flow_v4_layout.json"),
    [string]$OutputPath = (Join-Path (Get-Location) "output\流程V4_纯矢量版.vsdx"),
    [string]$PreviewPath = "",
    [string]$QaPath = ""
)

$ErrorActionPreference = "Stop"

$script:Page = $null
$script:Doc = $null
$script:Scale = 72.0
$script:PageW = 13.89
$script:PageH = 16.42
$script:FontMain = $null
$script:FontTitle = $null
$script:QaWarnings = New-Object System.Collections.Generic.List[object]

function RGBF([int]$r, [int]$g, [int]$b) { return "RGB($r,$g,$b)" }
function VX([double]$x) { return $x / $script:Scale }
function VY([double]$y) { return $script:PageH - ($y / $script:Scale) }

function ColorOf([string]$name) {
    switch ($name) {
        "headerBlue" { return RGBF 122 161 207 }
        "arrowBlue" { return RGBF 122 161 207 }
        "stageBlue" { return RGBF 55 104 178 }
        "dashBlue" { return RGBF 45 105 180 }
        "blueDash" { return RGBF 38 129 205 }
        "cyan" { return RGBF 22 220 224 }
        "titleFill" { return RGBF 255 249 224 }
        "red" { return RGBF 230 0 0 }
        "black" { return RGBF 0 0 0 }
        "white" { return RGBF 255 255 255 }
        default { return $name }
    }
}

function Set-CellSafe($shape, [string]$cellName, [string]$formula) {
    try { $shape.CellsU($cellName).FormulaU = $formula } catch {}
}

function Resolve-OutPath([string]$Path) {
    $full = [System.IO.Path]::GetFullPath($Path)
    $dir = Split-Path -Parent $full
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir | Out-Null
    }
    if (Test-Path $full) {
        $base = [System.IO.Path]::GetFileNameWithoutExtension($full)
        $ext = [System.IO.Path]::GetExtension($full)
        $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
        $full = Join-Path $dir "$base-$stamp$ext"
    }
    return $full
}

function RectPx([object[]]$box) {
    $x = [double]$box[0]
    $y = [double]$box[1]
    $w = [double]$box[2]
    $h = [double]$box[3]
    return @((VX $x), (VY ($y + $h)), (VX ($x + $w)), (VY $y))
}

function Box4($value) {
    $a = @($value)
    if (($a.Count -eq 1) -and ($a[0] -is [System.Array])) {
        $a = @($a[0])
    }
    return [object[]]@([double]$a[0], [double]$a[1], [double]$a[2], [double]$a[3])
}

function Get-FontId([string[]]$names) {
    foreach ($n in $names) {
        try { return $script:Doc.Fonts.ItemU($n).ID } catch {}
        try { return $script:Doc.Fonts.Item($n).ID } catch {}
    }
    return $null
}

function Set-TextStyle(
    $shape,
    [double]$sizePt,
    [bool]$bold = $false,
    [int]$hAlign = 1,
    [int]$vAlign = 1,
    [string]$fontKind = "main",
    [string]$color = "black"
) {
    $fontId = $script:FontMain
    if ($fontKind -eq "title") { $fontId = $script:FontTitle }
    if ($null -ne $fontId) { Set-CellSafe $shape "Char.Font" ([string]$fontId) }
    Set-CellSafe $shape "Char.Size" ("{0} pt" -f $sizePt)
    Set-CellSafe $shape "Char.Color" (ColorOf $color)
    Set-CellSafe $shape "Char.Style" $(if ($bold) { "1" } else { "0" })
    Set-CellSafe $shape "Para.HorzAlign" "$hAlign"
    Set-CellSafe $shape "VerticalAlign" "$vAlign"
    Set-CellSafe $shape "TxtLeftMargin" "0.01 in"
    Set-CellSafe $shape "TxtRightMargin" "0.01 in"
    Set-CellSafe $shape "TxtTopMargin" "0 in"
    Set-CellSafe $shape "TxtBottomMargin" "0 in"
}

function Set-ShapeStyle(
    $shape,
    [string]$lineColor,
    [double]$lineWeightPt,
    [string]$fillColor,
    [bool]$dashed = $false,
    [int]$dashPattern = 0
) {
    if ($fillColor -eq "none") {
        Set-CellSafe $shape "FillPattern" "0"
    } else {
        Set-CellSafe $shape "FillPattern" "1"
        Set-CellSafe $shape "FillForegnd" $fillColor
    }
    if ($lineColor -eq "none") {
        Set-CellSafe $shape "LinePattern" "0"
    } else {
        Set-CellSafe $shape "LineColor" $lineColor
        Set-CellSafe $shape "LineWeight" ("{0} pt" -f $lineWeightPt)
        if ($dashPattern -gt 0) {
            Set-CellSafe $shape "LinePattern" ([string]$dashPattern)
        } else {
            Set-CellSafe $shape "LinePattern" $(if ($dashed) { "2" } else { "1" })
        }
    }
}

function Add-QaTextCheck([object[]]$box, [string]$text, [double]$size, [string]$kind) {
    if ([string]::IsNullOrWhiteSpace($text)) { return }
    $width = [double]$box[2]
    $height = [double]$box[3]
    $lines = $text -split "(`r`n|`n|`r)"
    foreach ($line in $lines) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        $estimated = 0.0
        foreach ($ch in $line.ToCharArray()) {
            if ([int][char]$ch -lt 128) { $estimated += ($size * 0.55) } else { $estimated += ($size * 0.96) }
        }
        if ($estimated -gt ($width * 0.96)) {
            $script:QaWarnings.Add([pscustomobject]@{
                type = "possible_text_overflow"
                kind = $kind
                text = $line
                box = @([double]$box[0], [double]$box[1], [double]$box[2], [double]$box[3])
                fontSize = $size
                estimatedWidth = [Math]::Round($estimated, 2)
                boxWidth = [Math]::Round($width, 2)
            }) | Out-Null
        }
    }
    if (($lines.Count * $size * 1.2) -gt ($height * 1.2)) {
        $script:QaWarnings.Add([pscustomobject]@{
            type = "possible_text_height_overflow"
            kind = $kind
            text = $text
            box = @([double]$box[0], [double]$box[1], [double]$box[2], [double]$box[3])
            fontSize = $size
        }) | Out-Null
    }
}

function Add-Rect([object[]]$box, [string]$fill, [string]$line, [double]$weight = 1.0, [bool]$dash = $false, [int]$dashPattern = 0, [double]$rounding = 0.0) {
    $r = RectPx $box
    $s = $script:Page.DrawRectangle($r[0], $r[1], $r[2], $r[3])
    Set-ShapeStyle $s (ColorOf $line) $weight (ColorOf $fill) $dash $dashPattern
    if ($rounding -gt 0) {
        Set-CellSafe $s "Rounding" ("{0} in" -f ($rounding / $script:Scale))
    }
    return $s
}

function Add-Ellipse([object[]]$box, [string]$fill, [string]$line, [double]$weight = 1.0, [bool]$dash = $false, [int]$dashPattern = 0) {
    $r = RectPx $box
    $s = $script:Page.DrawOval($r[0], $r[1], $r[2], $r[3])
    Set-ShapeStyle $s (ColorOf $line) $weight (ColorOf $fill) $dash $dashPattern
    return $s
}

function Add-Cylinder([object[]]$box, [string]$fill, [string]$line, [double]$weight = 1.0, [double]$capHeight = 18.0) {
    $x = [double]$box[0]
    $y = [double]$box[1]
    $w = [double]$box[2]
    $h = [double]$box[3]
    Add-Rect ([object[]]@($x, ($y + ($capHeight / 2)), $w, ($h - $capHeight))) $fill $line $weight $false 0 | Out-Null
    Add-Ellipse ([object[]]@($x, $y, $w, $capHeight)) $fill $line $weight | Out-Null
    Add-Ellipse ([object[]]@($x, ($y + $h - $capHeight), $w, $capHeight)) "none" $line $weight | Out-Null
}

function Add-Text([object[]]$box, [string]$text, [double]$size, [bool]$bold = $false, [int]$align = 1, [string]$fontKind = "main", [string]$color = "black") {
    $s = Add-Rect $box "none" "none" 0 $false
    $s.Text = $text
    Set-TextStyle $s $size $bold $align 1 $fontKind $color
    Add-QaTextCheck $box $text $size $fontKind
    return $s
}

function Add-TitleBox([object[]]$box, [string]$text, [double]$size, [bool]$bold = $false, [string]$fill = "titleFill", [string]$line = "black", [double]$weight = 1.35) {
    Add-Rect $box $fill $line $weight $false | Out-Null
    Add-Text $box $text $size $bold 1 "title" | Out-Null
}

function Add-Line(
    [double]$x1, [double]$y1, [double]$x2, [double]$y2,
    [string]$color = "black",
    [double]$weight = 1.0,
    [bool]$endArrow = $false,
    [bool]$dashed = $false,
    [int]$dashPattern = 0,
    [int]$arrowSize = 2,
    [bool]$startArrow = $false
) {
    $s = $script:Page.DrawLine((VX $x1), (VY $y1), (VX $x2), (VY $y2))
    Set-CellSafe $s "LineColor" (ColorOf $color)
    Set-CellSafe $s "LineWeight" ("{0} pt" -f $weight)
    if ($dashPattern -gt 0) {
        Set-CellSafe $s "LinePattern" ([string]$dashPattern)
    } else {
        Set-CellSafe $s "LinePattern" $(if ($dashed) { "2" } else { "1" })
    }
    if ($endArrow) {
        Set-CellSafe $s "EndArrow" "4"
        Set-CellSafe $s "EndArrowSize" ([string]$arrowSize)
    }
    if ($startArrow) {
        Set-CellSafe $s "BeginArrow" "4"
        Set-CellSafe $s "BeginArrowSize" ([string]$arrowSize)
    }
    return $s
}

function Add-Polyline([object[]]$points, [string]$fill, [string]$line, [double]$weight = 0.6) {
    [double[]]$arr = @()
    foreach ($p in $points) {
        $arr += (VX ([double]$p[0]))
        $arr += (VY ([double]$p[1]))
    }
    $arr += (VX ([double]$points[0][0]))
    $arr += (VY ([double]$points[0][1]))
    $s = $script:Page.DrawPolyline($arr, 0)
    Set-ShapeStyle $s (ColorOf $line) $weight (ColorOf $fill) $false
    return $s
}

function Add-Path(
    [object[]]$points,
    [string]$color = "black",
    [double]$weight = 1.0,
    [bool]$endArrow = $false,
    [bool]$startArrow = $false,
    [bool]$dashed = $false,
    [int]$dashPattern = 0,
    [int]$arrowSize = 2
) {
    if ($points.Count -lt 2) { return }
    [double[]]$arr = @()
    foreach ($p in $points) {
        $arr += (VX ([double]$p[0]))
        $arr += (VY ([double]$p[1]))
    }
    $s = $script:Page.DrawPolyline($arr, 0)
    Set-ShapeStyle $s (ColorOf $color) $weight "none" $dashed $dashPattern
    if ($endArrow) {
        Set-CellSafe $s "EndArrow" "4"
        Set-CellSafe $s "EndArrowSize" ([string]$arrowSize)
    }
    if ($startArrow) {
        Set-CellSafe $s "BeginArrow" "4"
        Set-CellSafe $s "BeginArrowSize" ([string]$arrowSize)
    }
    return $s
}

function Add-Bezier(
    [object[]]$points,
    [string]$color = "black",
    [double]$weight = 1.0,
    [bool]$endArrow = $false,
    [bool]$startArrow = $false,
    [bool]$dashed = $false,
    [int]$dashPattern = 0,
    [int]$arrowSize = 2,
    [int]$degree = 3
) {
    if ($points.Count -lt 4) { return }
    [double[]]$arr = @()
    foreach ($p in $points) {
        $arr += (VX ([double]$p[0]))
        $arr += (VY ([double]$p[1]))
    }
    $s = $script:Page.DrawBezier($arr, $degree, 0)
    Set-ShapeStyle $s (ColorOf $color) $weight "none" $dashed $dashPattern
    if ($endArrow) {
        Set-CellSafe $s "EndArrow" "4"
        Set-CellSafe $s "EndArrowSize" ([string]$arrowSize)
    }
    if ($startArrow) {
        Set-CellSafe $s "BeginArrow" "4"
        Set-CellSafe $s "BeginArrowSize" ([string]$arrowSize)
    }
    return $s
}

function Add-Matrix($element) {
    [object[]]$box = Box4 $element.box
    [int]$rows = [int]$element.rows
    [int]$cols = [int]$element.cols
    $line = if ($element.line) { [string]$element.line } else { "black" }
    $weight = if ($null -ne $element.weight) { [double]$element.weight } else { 0.55 }
    $defaultFill = if ($element.fill) { [string]$element.fill } else { "white" }
    [double]$cellW = [double]$box[2] / $cols
    [double]$cellH = [double]$box[3] / $rows
    for ($r = 0; $r -lt $rows; $r++) {
        $fill = $defaultFill
        if ($null -ne $element.rowFills -and $r -lt $element.rowFills.Count) {
            $fill = [string]$element.rowFills[$r]
        }
        for ($c = 0; $c -lt $cols; $c++) {
            Add-Rect ([object[]]@(([double]$box[0] + $c * $cellW), ([double]$box[1] + $r * $cellH), $cellW, $cellH)) $fill $line $weight $false 0 | Out-Null
        }
    }
}

function Add-Bullets($block) {
    [object[]]$dash = Box4 $block.dashBox
    [object[]]$title = Box4 $block.titleBox
    Add-Rect $dash "none" "dashBlue" 1.15 $true | Out-Null
    $titleSize = if ($null -ne $block.titleFontSize) { [double]$block.titleFontSize } else { 12.7 }
    $titleBold = if ($null -ne $block.titleBold) { [bool]$block.titleBold } else { $false }
    $titleFill = if ($block.titleFill) { [string]$block.titleFill } else { "titleFill" }
    $titleLine = if ($block.titleLine) { [string]$block.titleLine } else { "black" }
    $titleWeight = if ($null -ne $block.titleWeight) { [double]$block.titleWeight } else { 1.35 }
    Add-TitleBox $title $block.title $titleSize $titleBold $titleFill $titleLine $titleWeight

    [double]$left = [Convert]::ToDouble($dash[0]) + 16
    [double]$top = [Convert]::ToDouble($dash[1]) + 36
    [double]$lineH = 19
    for ($i = 0; $i -lt $block.items.Count; $i++) {
        [double]$y = $top + ($i * $lineH)
        [double]$textLeft = $left + 24
        [double]$textWidth = [Convert]::ToDouble($dash[2]) - 38
        [double]$itemSize = 12.1
        [bool]$itemBold = $false
        [double]$itemX = $textLeft
        [double]$itemY = $y
        [double]$itemW = $textWidth
        [double]$itemH = 17
        if ($null -ne $block.itemStyles -and $i -lt $block.itemStyles.Count -and $null -ne $block.itemStyles[$i]) {
            $style = $block.itemStyles[$i]
            if ($null -ne $style.fontSize) { $itemSize = [double]$style.fontSize }
            if ($null -ne $style.bold) { $itemBold = [bool]$style.bold }
            if ($null -ne $style.box) {
                $styleBox = Box4 $style.box
                $itemX = [double]$styleBox[0]
                $itemY = [double]$styleBox[1]
                $itemW = [double]$styleBox[2]
                $itemH = [double]$styleBox[3]
            }
        }
        Add-Text -box ([object[]]@($left, $y, 15, 17)) -text "•" -size 12.8 -bold $true -align 1 -fontKind "main" | Out-Null
        Add-Text -box ([object[]]@($itemX, $itemY, $itemW, $itemH)) -text ([string]$block.items[$i]) -size $itemSize -bold $itemBold -align 0 -fontKind "main" | Out-Null
    }
}

function Add-Stage($stage) {
    [object[]]$stageBox = Box4 $stage.box
    [object[]]$titleBox = Box4 $stage.titleBox
    Add-Rect $stageBox "white" $(if ($stage.line) { [string]$stage.line } else { "stageBlue" }) $(if ($null -ne $stage.weight) { [double]$stage.weight } else { 2.0 }) $false | Out-Null
    Add-TitleBox $titleBox $stage.title $(if ($null -ne $stage.titleFontSize) { [double]$stage.titleFontSize } else { 15.5 }) $(if ($null -ne $stage.titleBold) { [bool]$stage.titleBold } else { $false }) $(if ($stage.titleFill) { [string]$stage.titleFill } else { "titleFill" }) $(if ($stage.titleLine) { [string]$stage.titleLine } else { "black" }) $(if ($null -ne $stage.titleWeight) { [double]$stage.titleWeight } else { 1.35 })

    foreach ($block in $stage.blocks) {
        Add-Bullets $block
    }

    $rootX = [double]$titleBox[0] + ([double]$titleBox[2] / 2)
    $rootY = [double]$titleBox[1] + [double]$titleBox[3]
    $splitY = $rootY + 18
    Add-Line $rootX $rootY $rootX $splitY "black" 1.55 $false $false | Out-Null
    foreach ($block in $stage.blocks) {
        $tb = Box4 $block.titleBox
        $bx = [double]$tb[0] + ([double]$tb[2] / 2)
        $by = [double]$tb[1]
        Add-Line $rootX $splitY $bx $by "black" 1.55 $false $false | Out-Null
    }

    for ($i = 0; $i -lt ($stage.blocks.Count - 1); $i++) {
        $from = Box4 $stage.blocks[$i].titleBox
        $to = Box4 $stage.blocks[$i + 1].titleBox
        $x1 = [double]$from[0] + [double]$from[2]
        $y = [double]$from[1] + ([double]$from[3] / 2)
        $x2 = [double]$to[0]
        Add-Line $x1 $y $x2 $y "black" 1.6 $true $false | Out-Null
    }
}

function Add-Element($element) {
    $kind = if ($element.type) { [string]$element.type } else { "rect" }
    switch ($kind.ToLowerInvariant()) {
        "rect" {
            Add-Rect -box (Box4 $element.box) -fill $(if ($element.fill) { $element.fill } else { "none" }) -line $(if ($element.line) { $element.line } else { "black" }) -weight $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) -dash $(if ($null -ne $element.dash) { [bool]$element.dash } else { $false }) -dashPattern $(if ($null -ne $element.dashPattern) { [int]$element.dashPattern } else { 0 }) -rounding $(if ($null -ne $element.rounding) { [double]$element.rounding } else { 0.0 }) | Out-Null
        }
        "ellipse" {
            Add-Ellipse -box (Box4 $element.box) -fill $(if ($element.fill) { $element.fill } else { "none" }) -line $(if ($element.line) { $element.line } else { "black" }) -weight $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) -dash $(if ($null -ne $element.dash) { [bool]$element.dash } else { $false }) -dashPattern $(if ($null -ne $element.dashPattern) { [int]$element.dashPattern } else { 0 }) | Out-Null
        }
        "cylinder" {
            Add-Cylinder -box (Box4 $element.box) -fill $(if ($element.fill) { $element.fill } else { "white" }) -line $(if ($element.line) { $element.line } else { "black" }) -weight $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) -capHeight $(if ($null -ne $element.capHeight) { [double]$element.capHeight } else { 18.0 }) | Out-Null
        }
        "matrix" {
            Add-Matrix $element
        }
        "text" {
            Add-Text -box (Box4 $element.box) -text ([string]$element.text) -size $(if ($null -ne $element.fontSize) { [double]$element.fontSize } else { 12.0 }) -bold $(if ($null -ne $element.bold) { [bool]$element.bold } else { $false }) -align $(if ($null -ne $element.align) { [int]$element.align } else { 1 }) -fontKind $(if ($element.fontKind) { [string]$element.fontKind } else { "main" }) -color $(if ($element.color) { [string]$element.color } else { "black" }) | Out-Null
        }
        "titlebox" {
            Add-TitleBox -box (Box4 $element.box) -text ([string]$element.text) -size $(if ($null -ne $element.fontSize) { [double]$element.fontSize } else { 13.0 }) -bold $(if ($null -ne $element.bold) { [bool]$element.bold } else { $false }) -fill $(if ($element.fill) { [string]$element.fill } else { "titleFill" }) -line $(if ($element.line) { [string]$element.line } else { "black" }) -weight $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.35 })
        }
        "line" {
            $from = @($element.from)
            $to = @($element.to)
            Add-Line ([double]$from[0]) ([double]$from[1]) ([double]$to[0]) ([double]$to[1]) $(if ($element.color) { $element.color } else { "black" }) $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) $(if ($null -ne $element.endArrow) { [bool]$element.endArrow } else { $false }) $(if ($null -ne $element.dash) { [bool]$element.dash } else { $false }) $(if ($null -ne $element.dashPattern) { [int]$element.dashPattern } else { 0 }) $(if ($null -ne $element.arrowSize) { [int]$element.arrowSize } else { 2 }) $(if ($null -ne $element.startArrow) { [bool]$element.startArrow } else { $false }) | Out-Null
        }
        "polyline" {
            Add-Polyline $element.points $(if ($element.fill) { $element.fill } else { "none" }) $(if ($element.line) { $element.line } else { "black" }) $(if ($null -ne $element.weight) { [double]$element.weight } else { 0.6 }) | Out-Null
        }
        "path" {
            Add-Path $element.points $(if ($element.color) { $element.color } else { "black" }) $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) $(if ($null -ne $element.endArrow) { [bool]$element.endArrow } else { $false }) $(if ($null -ne $element.startArrow) { [bool]$element.startArrow } else { $false }) $(if ($null -ne $element.dash) { [bool]$element.dash } else { $false }) $(if ($null -ne $element.dashPattern) { [int]$element.dashPattern } else { 0 }) $(if ($null -ne $element.arrowSize) { [int]$element.arrowSize } else { 2 }) | Out-Null
        }
        "bezier" {
            Add-Bezier $element.points $(if ($element.color) { $element.color } else { "black" }) $(if ($null -ne $element.weight) { [double]$element.weight } else { 1.0 }) $(if ($null -ne $element.endArrow) { [bool]$element.endArrow } else { $false }) $(if ($null -ne $element.startArrow) { [bool]$element.startArrow } else { $false }) $(if ($null -ne $element.dash) { [bool]$element.dash } else { $false }) $(if ($null -ne $element.dashPattern) { [int]$element.dashPattern } else { 0 }) $(if ($null -ne $element.arrowSize) { [int]$element.arrowSize } else { 2 }) $(if ($null -ne $element.degree) { [int]$element.degree } else { 3 }) | Out-Null
        }
        default {
            throw "Unsupported element type: $kind"
        }
    }
}

function Get-ZValue($value) {
    if ($null -ne $value.z) { return [double]$value.z }
    return 0.0
}

function Init-Page($layout) {
    $script:Scale = [double]$layout.page.scale
    $script:PageW = [double]$layout.page.logicalWidth / $script:Scale
    $script:PageH = [double]$layout.page.logicalHeight / $script:Scale
    $script:Page = $script:Doc.Pages.Item(1)
    try { $script:Page.Name = "pure vector" } catch {}
    Set-CellSafe $script:Page.PageSheet "PageWidth" ("{0} in" -f $script:PageW)
    Set-CellSafe $script:Page.PageSheet "PageHeight" ("{0} in" -f $script:PageH)
    Set-CellSafe $script:Page.PageSheet "DrawingScale" "1 in"
    Set-CellSafe $script:Page.PageSheet "PageScale" "1 in"
    Set-CellSafe $script:Page.PageSheet "DrawingResizeType" "0"
}

$layout = Get-Content -Raw -Encoding UTF8 $LayoutPath | ConvertFrom-Json
$outputFullPath = Resolve-OutPath $OutputPath

try {
    $visio = New-Object -ComObject Visio.Application
} catch {
    Write-Error "Microsoft Visio COM automation is unavailable. Confirm that Microsoft Visio desktop is installed."
    exit 1
}

try {
    $visio.Visible = $true
    $script:Doc = $visio.Documents.Add("")
    Init-Page $layout
    $script:FontMain = Get-FontId @("SimSun", "宋体", "Microsoft YaHei", "微软雅黑")
    $script:FontTitle = Get-FontId @("SimSun", "宋体", "SimHei", "黑体", "Microsoft YaHei")

    if ($null -ne $layout.title -and $null -ne $layout.title.box) {
        $titleBox = Box4 $layout.title.box
        if ([double]$titleBox[2] -gt 0 -and [double]$titleBox[3] -gt 0) {
            Add-Rect -box $titleBox -fill "headerBlue" -line "none" -weight 0 -dash $false | Out-Null
            if (-not [string]::IsNullOrWhiteSpace([string]$layout.title.text)) {
                Add-Text -box ([object[]]@($titleBox[0], ([double]$titleBox[1] + 6), $titleBox[2], ([double]$titleBox[3] - 8))) -text $layout.title.text -size 16.8 -bold $true -align 1 -fontKind "title" | Out-Null
            }
        }
    }

    if ($null -ne $layout.leftArrow -and $null -ne $layout.leftArrow.shaft) {
        $shaftBox = Box4 $layout.leftArrow.shaft
        if ([double]$shaftBox[2] -gt 0 -and [double]$shaftBox[3] -gt 0) {
            Add-Rect -box $shaftBox -fill "arrowBlue" -line "black" -weight 0.55 -dash $false | Out-Null
            Add-Polyline $layout.leftArrow.head "arrowBlue" "black" 0.55 | Out-Null
            foreach ($line in $layout.leftArrow.capLines) {
                Add-Line $line[0] $line[1] $line[2] $line[3] "black" 0.65 $false $false | Out-Null
            }
            $railBox = $layout.leftArrow.textBox
            for ($i = 0; $i -lt $layout.leftArrow.text.Count; $i++) {
                Add-Text -box ([object[]]@($railBox[0], ([double]$railBox[1] + $i * 42), $railBox[2], 34)) -text ([string]$layout.leftArrow.text[$i]) -size 22.5 -bold $true -align 1 -fontKind "title" | Out-Null
            }
        }
    }

    foreach ($outline in $layout.outlines) {
        Add-Rect -box (Box4 $outline.box) -fill "none" -line $outline.color -weight ([double]$outline.weight) -dash ([bool]$outline.dash) -dashPattern $(if ($null -ne $outline.dashPattern) { [int]$outline.dashPattern } else { 0 }) | Out-Null
    }

    foreach ($stage in $layout.stages) {
        if ($null -eq $stage.box) { continue }
        $stageBox = Box4 $stage.box
        if ([double]$stageBox[2] -le 0 -or [double]$stageBox[3] -le 0) { continue }
        Add-Stage $stage
    }

    if ($null -ne $layout.elements) {
        foreach ($element in (@($layout.elements) | Sort-Object { Get-ZValue $_ })) {
            Add-Element $element
        }
    }

    foreach ($line in $layout.feedbackLines) {
        $endArrow = $true
        if (($line[0][0] -eq $line[1][0]) -or ($line[0][1] -eq 92 -and $line[1][1] -eq 92)) {
            $endArrow = $false
        }
        Add-Line $line[0][0] $line[0][1] $line[1][0] $line[1][1] "red" 1.3 $endArrow $true | Out-Null
    }

    $script:Doc.SaveAs($outputFullPath)
    if ([string]::IsNullOrWhiteSpace($PreviewPath)) {
        $PreviewPath = [System.IO.Path]::ChangeExtension($outputFullPath, ".preview.png")
    }
    $previewFullPath = [System.IO.Path]::GetFullPath($PreviewPath)
    $previewDir = Split-Path -Parent $previewFullPath
    if (-not (Test-Path $previewDir)) {
        New-Item -ItemType Directory -Path $previewDir | Out-Null
    }
    $script:Doc.Pages.Item(1).Export($previewFullPath)
    if ([string]::IsNullOrWhiteSpace($QaPath)) {
        $QaPath = [System.IO.Path]::ChangeExtension($outputFullPath, ".qa.json")
    }
    $qaFullPath = [System.IO.Path]::GetFullPath($QaPath)
    $qaDir = Split-Path -Parent $qaFullPath
    if (-not (Test-Path $qaDir)) {
        New-Item -ItemType Directory -Path $qaDir | Out-Null
    }
    [double]$qaWidthIn = [double]$script:PageW
    [double]$qaHeightIn = [double]$script:PageH
    [double]$qaScale = [double]$script:Scale
    [int]$qaShapeCount = [int]$script:Page.Shapes.Count
    [object[]]$qaWarnings = $script:QaWarnings.ToArray()
    $qa = [pscustomobject]@{
        layoutPath = [System.IO.Path]::GetFullPath($LayoutPath)
        outputPath = $outputFullPath
        previewPath = $previewFullPath
        page = [pscustomobject]@{
            widthIn = [Math]::Round($qaWidthIn, 3)
            heightIn = [Math]::Round($qaHeightIn, 3)
            scale = $qaScale
        }
        shapeCount = $qaShapeCount
        warningCount = $qaWarnings.Count
        warnings = $qaWarnings
    }
    $qa | ConvertTo-Json -Depth 8 | Set-Content -Path $qaFullPath -Encoding UTF8
    Write-Host "Saved pure-vector Visio file: $outputFullPath" -ForegroundColor Green
    Write-Host "Saved preview PNG: $previewFullPath" -ForegroundColor Green
    Write-Host "Saved QA report: $qaFullPath" -ForegroundColor Green
} finally {
    if ($null -ne $script:Doc) {
        try { $script:Doc.Saved = $true } catch {}
    }
}









