# ============================================================
# 诗晴工程 · 体检脚本（只读，不改任何文件）
# 用法: powershell -File "C:\sq\诗晴\99_工具\检查.ps1"
# ============================================================
param([string]$Root = '')

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = Split-Path -Parent $PSScriptRoot }
if (-not (Test-Path -LiteralPath $Root)) { Write-Host "找不到项目根: $Root" -ForegroundColor Red; exit 1 }

$script:issues = 0
function Head($t) { Write-Host ""; Write-Host ("=" * 64) -ForegroundColor DarkGray; Write-Host $t -ForegroundColor Cyan; Write-Host ("=" * 64) -ForegroundColor DarkGray }
function Bad($t) { $script:issues++; Write-Host ("  [!] " + $t) -ForegroundColor Yellow }
function Ok($t) { Write-Host ("  [ok] " + $t) -ForegroundColor DarkGreen }
function Note($t) { Write-Host ("       " + $t) -ForegroundColor Gray }
function CJK($p) { return ([regex]::Matches([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8), '[\u4e00-\u9fff]')).Count }

Write-Host "诗晴工程体检 · 根目录: $Root" -ForegroundColor White
$allFiles = Get-ChildItem -LiteralPath $Root -Recurse -File -Force

# ---------- 1 空文件 ----------
Head "1. 空文件（0 字节）"
$empty = @($allFiles | Where-Object { $_.Length -eq 0 })
if ($empty.Count -eq 0) { Ok "无空文件" }
else {
    Bad "发现 $($empty.Count) 个 0 字节文件"
    $empty | ForEach-Object { Note $_.FullName.Replace($Root + '\', '') }
}

# ---------- 2 重复内容 ----------
Head "2. 重复内容（同 MD5）"
$dups = @($allFiles | Where-Object { $_.Length -gt 0 } | Get-FileHash -Algorithm MD5 | Group-Object Hash | Where-Object { $_.Count -gt 1 })
if ($dups.Count -eq 0) { Ok "无重复文件" }
else {
    Bad "发现 $($dups.Count) 组重复"
    foreach ($g in $dups) {
        Note ("组 " + $g.Name.Substring(0, 8) + "：")
        $g.Group | ForEach-Object { Note ("   " + $_.Path.Replace($Root + '\', '')) }
    }
}

# ---------- 3 单元结构 + 轮次配对 + 记账一致性 ----------
Head "3. 单元结构与轮次"
$unitRoot = Join-Path $Root '06_正文'
if (-not (Test-Path -LiteralPath $unitRoot)) { Bad "缺 06_正文 目录" }
else {
    $units = @(Get-ChildItem -LiteralPath $unitRoot -Directory | Where-Object { $_.Name -like 'U*' })
    if ($units.Count -eq 0) { Note "06_正文 下暂无单元目录（等卷纲定稿）" }
    foreach ($u in $units) {
        Write-Host ("  -- " + $u.Name) -ForegroundColor White

        foreach ($need in @('提示词.md', '状态账本.md', '摘要链.md')) {
            if (Test-Path -LiteralPath (Join-Path $u.FullName $need)) { Ok $need }
            else { Bad ("缺 " + $need) }
        }

        # 规划层：单元纲应在 04_剧情\单元纲\
        $plotFile = Join-Path $Root ("04_剧情\单元纲\" + $u.Name + '.md')
        if (Test-Path -LiteralPath $plotFile) { Ok ("单元纲（04_剧情\单元纲\" + $u.Name + ".md）") }
        else { Note ("缺规划层单元纲: 04_剧情\单元纲\" + $u.Name + ".md（总领/剧情师补）") }

        $rdir = Join-Path $u.FullName '轮次'
        if (-not (Test-Path -LiteralPath $rdir)) { Bad "缺 轮次\ 目录"; continue }

        $files = @(Get-ChildItem -LiteralPath $rdir -File -Filter '*.md')
        $tasks = @($files | Where-Object { $_.Name -match '^(第\d{2}轮)_(.+)_任务\.md$' })
        $bodies = @($files | Where-Object { $_.Name -match '^(第\d{2}轮)_(.+)_正文\.md$' })

        $taskKeys = @($tasks | ForEach-Object { $_.Name -replace '_任务\.md$', '' })
        $bodyKeys = @($bodies | ForEach-Object { $_.Name -replace '_正文\.md$', '' })

        $missBody = @($taskKeys | Where-Object { $bodyKeys -notcontains $_ })
        $missTask = @($bodyKeys | Where-Object { $taskKeys -notcontains $_ })

        Ok ("任务单 " + $tasks.Count + " 份 / 正文 " + $bodies.Count + " 份")
        if ($missBody.Count -gt 0) { Note ("待写: " + ($missBody -join '、')) }
        if ($missTask.Count -gt 0) { Bad ("有正文无任务单: " + ($missTask -join '、')) }

        # 字数
        $nums = @()
        foreach ($b in $bodies) {
            $n = CJK $b.FullName
            $nums += [int]($b.Name.Substring(1, 2))
            if ($n -lt 2400 -or $n -gt 3200) { Bad ("字数越界(2400-3200): " + $b.Name + " = " + $n) }
        }

        # 记账一致性
        $maxBody = 0
        if ($nums.Count -gt 0) { $maxBody = ($nums | Measure-Object -Maximum).Maximum }

        $ledger = Join-Path $u.FullName '状态账本.md'
        if (Test-Path -LiteralPath $ledger) {
            $t = [System.IO.File]::ReadAllText($ledger, [System.Text.Encoding]::UTF8)
            $m = [regex]::Match($t, '当前进度[:：]\s*第\s*(\d+)\s*轮')
            if ($m.Success) {
                $ln = [int]$m.Groups[1].Value
                if ($ln -ne $maxBody) { Bad ("状态账本进度(第" + $ln + "轮) 与 已写正文(第" + $maxBody + "轮) 不一致") }
                else { Ok ("状态账本进度与正文一致（第" + $ln + "轮）") }
            }
            else { Bad "状态账本里找不到 '当前进度：第 NN 轮' 这一行" }
        }

        $chain = Join-Path $u.FullName '摘要链.md'
        if (Test-Path -LiteralPath $chain) {
            $ct = [System.IO.File]::ReadAllText($chain, [System.Text.Encoding]::UTF8)
            $cn = ([regex]::Matches($ct, '(?m)^##\s+第\d+轮')).Count
            if ($cn -ne $maxBody) { Bad ("摘要链 " + $cn + " 段，但已写正文 " + $maxBody + " 轮——第 " + ($cn + 1) + " 轮起无法承接") }
            else { Ok ("摘要链段数与正文一致（" + $cn + " 段）") }
        }

        # 双线账本完整性（新世界观必需）
        if (Test-Path -LiteralPath $ledger) {
            $lt = [System.IO.File]::ReadAllText($ledger, [System.Text.Encoding]::UTF8)
            if ($lt -match '当前形态') { Ok "账本含「当前形态」" } else { Bad "账本缺「当前形态」字段（双线结构必需）" }
            if ($lt -match '##\s*六\s*战斗态') { Ok "账本含「六 战斗态」" } else { Bad "账本缺「六 战斗态」一节" }
            if ($lt -match '胶衣破损层级') { Ok "账本含「胶衣破损层级」" } else { Bad "账本缺「胶衣破损层级」" }
        }

        # 暴力红线词扫描：无血、无伤、无骨折（战斗线与都市线通用）
        $banned = @('流血', '出血', '血丝', '血迹', '渗血', '鲜血', '血腥', '血珠', '血痕', '见血',
            '伤口', '伤痕', '淤青', '瘀青', '骨折', '骨裂', '断骨', '脱臼', '内伤',
            '撕裂伤', '划伤', '擦伤', '咬破', '破皮')
        $hit = @()
        foreach ($b in $bodies) {
            $bt = [System.IO.File]::ReadAllText($b.FullName, [System.Text.Encoding]::UTF8)
            foreach ($w in $banned) {
                if ($bt.Contains($w)) { $hit += ($b.Name + " 含「" + $w + "」") }
            }
        }
        if ($hit.Count -eq 0) { Ok "正文无暴力红线词" }
        else {
            Bad ("正文出现红线词 " + $hit.Count + " 处（无血无伤铁律）")
            $hit | Select-Object -Unique | ForEach-Object { Note $_ }
        }
    }
}

# ---------- 4 引用断链 ----------
Head "4. 文档内部 ``xxx.md`` / ``xxx.ps1`` 引用"
$nameSet = @{}
$allFiles | ForEach-Object { $nameSet[$_.Name] = $true }
$archRoot = Join-Path (Split-Path -Parent $Root) '_归档'
if (Test-Path -LiteralPath $archRoot) {
    Get-ChildItem -LiteralPath $archRoot -Recurse -File -Force | ForEach-Object { $nameSet[$_.Name] = $true }
}
$broken = @()
# 变更日志是历史记录，天然引用已删除的文件，不做断链检查
$noLinkCheck = @('04_变更日志.md')
foreach ($f in @($allFiles | Where-Object { $_.Extension -eq '.md' -and $noLinkCheck -notcontains $_.Name })) {
    $inFence = $false
    foreach ($ln in [System.IO.File]::ReadAllLines($f.FullName, [System.Text.Encoding]::UTF8)) {
        if ($ln -match '^\s*```') { $inFence = -not $inFence; continue }
        if ($inFence) { continue }
        foreach ($m in [regex]::Matches($ln, '`([^`\r\n]{2,90}?\.(md|ps1|txt))`')) {
            $ref = $m.Groups[1].Value
            if ($ref -match 'XX|NN|第NN') { continue }
            if ($ref -match '^[A-Za-z]:') {
                if (-not (Test-Path -LiteralPath $ref)) { $broken += ($f.Name + '  ->  ' + $ref) }
                continue
            }
            $leaf = ($ref -split '[\\/]')[-1]
            if (-not $nameSet.ContainsKey($leaf)) { $broken += ($f.Name + '  ->  ' + $ref) }
        }
    }
}
if ($broken.Count -eq 0) { Ok "无断链" }
else {
    Bad "断链 $($broken.Count) 处"
    $broken | Select-Object -Unique | ForEach-Object { Note $_ }
}

# ---------- 5 命名规范 ----------
Head "5. 命名规范"
$badnames = @($allFiles | Where-Object { $_.Name -match ' \(\d+\)\.' -or $_.Name -match '副本' -or $_.Name -match '轮次模板' })
if ($badnames.Count -eq 0) { Ok "命名合规" }
else {
    Bad "命名不规范 $($badnames.Count) 个"
    $badnames | ForEach-Object { Note $_.FullName.Replace($Root + '\', '') }
}

# ---------- 汇总 ----------
Head "汇总"
Write-Host ("  文件总数: " + $allFiles.Count) -ForegroundColor White
if ($script:issues -eq 0) { Write-Host "  体检通过 ✓" -ForegroundColor Green }
else { Write-Host ("  共 " + $script:issues + " 项问题，见上方 [!] 行") -ForegroundColor Yellow }
Write-Host ""
