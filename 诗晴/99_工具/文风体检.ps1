<#
.SYNOPSIS
  文风体检 —— 按《01_原作\文风指纹.md》的六个硬指标测正文。
.DESCRIPTION
  纯 PowerShell，读 UTF-8 中文；输出「实测 / 目标 / 偏离」。
  ★ 只报偏离，不判定合格。表里出现 "—" 表示该项落在目标区间内，不作评价。
  算法与《文风指纹.md》一致：
    字数   = 去掉所有空白后的字符数
    句子   = 按 。！？ 切
    分句   = 按 ，、 切
    频率   = 计数 / 字数 × 10000
.PARAMETER Path
  单个正文文件，或一个目录（目录模式输出多文件对比表）。
.PARAMETER Filter
  目录模式下匹配的文件名，默认 *.md。
.PARAMETER Recurse
  目录模式递归子目录。
.PARAMETER KeepMarkdown
  保留 Markdown 标记行（标题、引用、表格）一起统计；默认剥离。
.EXAMPLE
  .\文风体检.ps1 -Path "..\06_正文\U01_余韵归途\轮次\第01轮_余韵未拔出温存_正文.md"
.EXAMPLE
  .\文风体检.ps1 -Path "..\06_正文\U01_余韵归途\轮次" -Filter "*_正文.md"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Path,

    [string]$Filter = '*.md',

    [switch]$Recurse,

    [switch]$KeepMarkdown
)

$ErrorActionPreference = 'Stop'

# ────────────────────────────── 目标规格（取自文风指纹.md 第九节）
$Specs = @(
    [pscustomobject]@{ Key = '句长';   Label = '平均句长';       Target = '33–38 字';  Kind = 'range'; Lo = 33; Hi = 38; Unit = '字' }
    [pscustomobject]@{ Key = '分句长'; Label = '平均分句长';     Target = '18–21 字';  Kind = 'range'; Lo = 18; Hi = 21; Unit = '字' }
    [pscustomobject]@{ Key = '叹号';   Label = '感叹号';         Target = '≤20/万字';  Kind = 'max';   Lo = 0;  Hi = 20; Unit = '/万字' }
    [pscustomobject]@{ Key = '省略';   Label = '省略号';         Target = '0 处';       Kind = 'exact'; Lo = 0;  Hi = 0;  Unit = '处' }
    [pscustomobject]@{ Key = '台词';   Label = '台词均长';       Target = '≤10 字';     Kind = 'max';   Lo = 0;  Hi = 10; Unit = '字' }
    [pscustomobject]@{ Key = '好象';   Label = '「好象」密度';   Target = '≥15/万字';  Kind = 'min';   Lo = 15; Hi = 999; Unit = '/万字' }
)

# ────────────────────────────── 基础函数
function Read-Utf8Text {
    param([string]$File)
    if (-not (Test-Path -LiteralPath $File)) { throw "找不到文件：$File" }
    $raw = Get-Content -LiteralPath $File -Raw -Encoding UTF8
    if ($null -eq $raw) { return '' }
    return [string]$raw
}

function Clear-MarkdownNoise {
    param([string]$Text)
    $t = [regex]::Replace($Text, '(?s)```.*?```', '')
    $lines = $t -split "`r?`n"
    $keep = New-Object System.Collections.Generic.List[string]
    foreach ($l in $lines) {
        $x = $l.Trim()
        if ($x -eq '') { continue }
        if ($x -match '^#{1,6}\s') { continue }          # 标题
        if ($x -match '^>') { continue }                 # 引用
        if ($x -match '^[-*_]{3,}$') { continue }        # 分隔线
        if ($x -match '^\|') { continue }                # 表格
        if ($x -match '^!?\[') { continue }              # 图片/链接
        if ($x -match '^\s*[-*+]\s+\*\*') { continue }   # 列表小标题
        $x = $x -replace '\*\*|__|`', ''
        $keep.Add($x)
    }
    return ($keep -join "`n")
}

function Measure-Voice {
    param([string]$Raw, [string]$File)

    $text = $Raw
    if (-not $KeepMarkdown) {
        $stripped = Clear-MarkdownNoise -Text $text
        if (($stripped -replace '\s', '').Length -gt 0) { $text = $stripped }
    }

    $noSpace = $text -replace '\s', ''
    $chars = $noSpace.Length

    $rawSentences = [regex]::Split($text, '[。！？]')
    $sentences = @()
    foreach ($s in $rawSentences) {
        if (($s -replace '\s', '').Length -gt 0) { $sentences += $s }
    }
    $nSent = $sentences.Count

    $longest = 0
    $longestText = ''
    foreach ($s in $sentences) {
        $sl = ($s -replace '\s', '').Length
        if ($sl -gt $longest) { $longest = $sl; $longestText = (($s -replace '\s', '')) }
    }

    if ($chars -eq 0 -or $nSent -eq 0) {
        throw "文件里没有可统计的正文：$File"
    }

    # 分句口径与《文风指纹.md》对齐：分句数 = 逗号/顿号的断点数；
    # 分句均长 = （字数 − 句末标点数）/ 断点数。原作实测 ≈19.9，落在 18–21。
    $commaCount = ([regex]::Matches($text, '[，、]')).Count
    $sentEndCount = ([regex]::Matches($text, '[。！？]')).Count
    $avgSent = $chars / $nSent
    $avgClause = if ($commaCount -gt 0) { ($chars - $sentEndCount) / $commaCount } else { $avgSent }

    $excl = ([regex]::Matches($text, '[！!]')).Count
    $exclPer = $excl / $chars * 10000

    $ell = ([regex]::Matches($text, '…+')).Count + ([regex]::Matches($text, '\.{3,}')).Count

    # 台词：中文引号「」『』“”与英文双引号
    $quotes = @()
    foreach ($m in [regex]::Matches($text, '[“「『]([^”」』]*)[”」』]')) { $quotes += $m.Groups[1].Value }
    foreach ($m in [regex]::Matches($text, '"([^"]*)"')) { $quotes += $m.Groups[1].Value }
    $quoteLens = @()
    foreach ($q in $quotes) {
        $ql = ($q -replace '\s', '').Length
        if ($ql -gt 0) { $quoteLens += $ql }
    }
    $nQuote = $quoteLens.Count
    $avgQuote = if ($nQuote -gt 0) { ($quoteLens | Measure-Object -Average).Average } else { 0 }

    $hao = ([regex]::Matches($text, '好象')).Count
    $haoPer = $hao / $chars * 10000
    $haoxiang = ([regex]::Matches($text, '好像')).Count

    $paren = ([regex]::Matches($text, '（[^）]*）')).Count + ([regex]::Matches($text, '\([^\)]*\)')).Count

    [pscustomobject]@{
        File        = $File
        Chars       = $chars
        Sentences   = $nSent
        Comma       = $commaCount
        AvgSentence = [math]::Round($avgSent, 2)
        AvgClause   = [math]::Round($avgClause, 2)
        Excl        = $excl
        ExclPer     = [math]::Round($exclPer, 2)
        Ellipsis    = $ell
        QuoteCount  = $nQuote
        AvgQuote    = [math]::Round($avgQuote, 2)
        Hao         = $hao
        HaoPer      = [math]::Round($haoPer, 2)
        HaoXiang    = $haoxiang
        Paren       = $paren
        Longest     = $longest
        LongestText = $longestText
    }
}

function Get-Deviation {
    param($Spec, $Value)
    $dev = 0.0
    $desc = '—'
    switch ($Spec.Kind) {
        'range' {
            if ($Value -lt $Spec.Lo) { $dev = $Spec.Lo - $Value; $desc = ('低于下限 {0:N1} {1}' -f $dev, $Spec.Unit) }
            elseif ($Value -gt $Spec.Hi) { $dev = $Value - $Spec.Hi; $desc = ('高于上限 {0:N1} {1}' -f $dev, $Spec.Unit) }
        }
        'max' {
            if ($Value -gt $Spec.Hi) { $dev = $Value - $Spec.Hi; $desc = ('超出 {0:N1} {1}' -f $dev, $Spec.Unit) }
        }
        'min' {
            if ($Value -lt $Spec.Lo) { $dev = $Spec.Lo - $Value; $desc = ('不足 {0:N1} {1}' -f $dev, $Spec.Unit) }
        }
        'exact' {
            if ($Value -ne $Spec.Hi) { $dev = [math]::Abs($Value - $Spec.Hi); $desc = ('应为 {0}，实为 {1}' -f $Spec.Hi, $Value) }
        }
    }
    [pscustomobject]@{ Dev = [math]::Round($dev, 2); Desc = $desc; Off = ($dev -gt 0) }
}

function Get-MetricValue {
    param($Measure, [string]$Key)
    switch ($Key) {
        '句长'   { $Measure.AvgSentence }
        '分句长' { $Measure.AvgClause }
        '叹号'   { $Measure.ExclPer }
        '省略'   { $Measure.Ellipsis }
        '台词'   { $Measure.AvgQuote }
        '好象'   { $Measure.HaoPer }
    }
}

function Format-Value {
    param($Spec, $Value)
    if ($Spec.Key -in @('叹号', '好象')) { return ('{0:N1}' -f $Value) }
    if ($Spec.Key -eq '省略') { return ('{0}' -f $Value) }
    return ('{0:N1}' -f $Value)
}

function Write-SingleReport {
    param($Measure)
    $name = [System.IO.Path]::GetFileName($Measure.File)
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('')
    $out.Add('============================================================')
    $out.Add("文风体检 · $name")
    $out.Add('============================================================')
    $out.Add(('字数（去空白） {0:N0}    句子 {1}    逗号断点 {2}    每句断点 {3:N2}' -f $Measure.Chars, $Measure.Sentences, $Measure.Comma, ($Measure.Comma / [math]::Max($Measure.Sentences, 1))))
    $out.Add(('台词 {0} 条   括号内心 {1} 处   最长句 {2} 字   好像(异体) {3} 处' -f $Measure.QuoteCount, $Measure.Paren, $Measure.Longest, $Measure.HaoXiang))
    $out.Add('')

    $deviations = New-Object System.Collections.Generic.List[string]
    $rows = New-Object System.Collections.Generic.List[string]
    $rows.Add('| 指标 | 实测 | 目标 | 偏离 |')
    $rows.Add('|---|---|---|---|')
    foreach ($spec in $Specs) {
        $v = Get-MetricValue -Measure $Measure -Key $spec.Key
        $d = Get-Deviation -Spec $spec -Value $v
        $rows.Add(('| {0} | {1} | {2} | {3} |' -f $spec.Label, (Format-Value -Spec $spec -Value $v), $spec.Target, $d.Desc))
        if ($d.Off) { $deviations.Add(('  ✗ {0}：{1}（目标 {2}，{3}）' -f $spec.Label, (Format-Value -Spec $spec -Value $v), $spec.Target, $d.Desc)) }
    }

    $out.Add('【偏离项】')
    if ($deviations.Count -eq 0) {
        $out.Add('  （无偏离项）')
    }
    else {
        foreach ($d in $deviations) { $out.Add($d) }
    }
    $out.Add('')
    $out.Add('【全部指标】')
    foreach ($r in $rows) { $out.Add($r) }
    $out.Add('')
    $out.Add('以上只列偏离量，不作合格判定。')
    $out.Add(('最长句：{0}' -f $Measure.LongestText))
    $out.Add('')
    $out -join "`n"
}

function Write-DirectoryReport {
    param([object[]]$Measures)

    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('')
    $out.Add('============================================================')
    $out.Add("文风体检 · 对比表（$($Measures.Count) 个文件）")
    $out.Add('============================================================')
    $out.Add('')
    $out.Add('| 文件 | 字数 | 句长 | 偏离 | 分句长 | 偏离 | ！/万 | 偏离 | 省略号 | 台词均长 | 偏离 | 好象/万 | 偏离 | 偏离项 |')
    $out.Add('|---|---|---|---|---|---|---|---|---|---|---|---|---|---|')
    $detail = New-Object System.Collections.Generic.List[string]

    foreach ($m in $Measures) {
        $cells = @()
        $cells += [System.IO.Path]::GetFileName($m.File)
        $cells += ('{0:N0}' -f $m.Chars)
        $offCount = 0
        foreach ($spec in $Specs) {
            $v = Get-MetricValue -Measure $m -Key $spec.Key
            $d = Get-Deviation -Spec $spec -Value $v
            if ($d.Off) { $offCount++ }
            $cells += (Format-Value -Spec $spec -Value $v)
            $cells += $d.Desc
        }
        $cells += $offCount
        $out.Add('| ' + ($cells -join ' | ') + ' |')

        $detail.Add('')
        $detail.Add(('[ {0} ]' -f [System.IO.Path]::GetFileName($m.File)))
        foreach ($spec in $Specs) {
            $v = Get-MetricValue -Measure $m -Key $spec.Key
            $d = Get-Deviation -Spec $spec -Value $v
            if ($d.Off) { $detail.Add(('  ✗ {0}：{1}（目标 {2}，{3}）' -f $spec.Label, (Format-Value -Spec $spec -Value $v), $spec.Target, $d.Desc)) }
        }
        if ($offCount -eq 0) { $detail.Add('  （无偏离项）') }
    }

    $out.Add('')
    $out.Add('【逐文件偏离项】')
    foreach ($d in $detail) { $out.Add($d) }
    $out.Add('')
    $out.Add('表中 "—" 表示落在目标区间内；本表只列偏离量，不作合格判定。')
    $out.Add('')
    $out -join "`n"
}

# ────────────────────────────── 主流程
if (Test-Path -LiteralPath $Path -PathType Container) {
    $files = @()
    if ($Recurse) {
        $files = Get-ChildItem -LiteralPath $Path -Filter $Filter -File -Recurse | Sort-Object FullName
    }
    else {
        $files = Get-ChildItem -LiteralPath $Path -Filter $Filter -File | Sort-Object Name
    }
    if ($files.Count -eq 0) { throw "目录里没有匹配 $Filter 的文件：$Path" }

    $measures = New-Object System.Collections.Generic.List[object]
    foreach ($f in $files) {
        try {
            $t = Read-Utf8Text -File $f.FullName
            $measures.Add((Measure-Voice -Raw $t -File $f.FullName))
        }
        catch {
            Write-Warning ("跳过 {0}：{1}" -f $f.Name, $_.Exception.Message)
        }
    }
    Write-DirectoryReport -Measures $measures.ToArray()
}
else {
    $t = Read-Utf8Text -File $Path
    $m = Measure-Voice -Raw $t -File $Path
    Write-SingleReport -Measure $m
}
