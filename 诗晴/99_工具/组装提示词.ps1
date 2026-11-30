# ============================================================
# 诗晴工程 · 提示词组装
# 把 L1(系统提示词) + L2(单元状态) + L3(摘要链/前文承接/本轮任务)
# 拼成一份可直接发模型的 txt
#
# 用法:
#   powershell -File "C:\sq\诗晴\99_工具\组装提示词.ps1" -Unit U01_余韵归途 -Round 5
#   -Round 0  只导出 L1+L2（新单元开工自检用）
#   -NoLedger 不附状态账本（调试用）
# ============================================================
param(
    [Parameter(Mandatory = $true)][string]$Unit,
    [Parameter(Mandatory = $true)][int]$Round,
    [string]$Root = 'C:\sq\诗晴',
    [int]$TailChars = 300,
    [switch]$NoLedger,
    [ValidateSet('auto', 'urban', 'battle')][string]$Line = 'auto'   # 按本轮所属线裁剪 L2：都市态/战斗态/两者都要
)

$ErrorActionPreference = 'Stop'
$unitDir = Join-Path $Root ("05_单元\" + $Unit)
if (-not (Test-Path -LiteralPath $unitDir)) {
    Write-Host "找不到单元目录: $unitDir" -ForegroundColor Red
    Write-Host "现有单元:" -ForegroundColor Yellow
    Get-ChildItem (Join-Path $Root '05_单元') -Directory | ForEach-Object { Write-Host ("  " + $_.Name) }
    exit 1
}

function Read-Text($p) { return [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8) }
function Fail($m) { Write-Host ("[!] " + $m) -ForegroundColor Red; exit 1 }

# ---------- L1 系统提示词 ----------
$promptPath = Join-Path $unitDir '提示词.md'
if (-not (Test-Path -LiteralPath $promptPath)) { Fail "缺 提示词.md" }
$L1 = Read-Text $promptPath

# ---------- L2 状态账本（按节裁剪） ----------
$L2 = ''
if (-not $NoLedger) {
    $ledgerPath = Join-Path $unitDir '状态账本.md'
    if (Test-Path -LiteralPath $ledgerPath) {
        # 双线账本章节：〇总览／一 时间地点／二 都市衣装／三 都市痕迹／四 随身／五 信息
        #              六 战斗态／七 他说过的话／八 她说过的话／九 已发生事件(摘要链覆盖)／十 钩子／十一 历史
        $keep = @('〇', '一', '二', '三', '四', '五', '六', '七', '八', '十')
        if ($Line -eq 'urban') { $keep = @($keep | Where-Object { $_ -ne '六' }) }
        if ($Line -eq 'battle') { $keep = @($keep | Where-Object { $_ -ne '二' -and $_ -ne '三' }) }
        $lines = [System.IO.File]::ReadAllLines($ledgerPath)
        $buf = New-Object System.Collections.Generic.List[string]
        $on = $false
        foreach ($ln in $lines) {
            if ($ln -match '^##\s+(十一|十|[〇一二三四五六七八九])') {
                $on = ($keep -contains $Matches[1])
            }
            if ($on) { $buf.Add($ln) }
        }
        $L2 = ($buf -join "`r`n").Trim()
        if ($L2.Length -lt 50) { Fail "状态账本裁剪后为空，检查标题格式是否以 '## 〇 ' 或 '## 一 ' 开头" }
    }
    else { Write-Host "[!] 没有 状态账本.md，跳过 L2" -ForegroundColor Yellow }
}

# ---------- L3-1 摘要链（到上一轮为止） ----------
$L3chain = ''
$chainPath = Join-Path $unitDir '摘要链.md'
if ($Round -gt 1) {
    if (-not (Test-Path -LiteralPath $chainPath)) { Fail "缺 摘要链.md，无法承接前文" }
    $txt = Read-Text $chainPath
    $blocks = [regex]::Matches($txt, '(?ms)^##\s+第(\d+)轮.*?(?=^##\s+第\d+轮|^<!--|\z)')
    $picked = @()
    foreach ($b in $blocks) {
        if ([int]$b.Groups[1].Value -le ($Round - 1)) { $picked += $b.Value.Trim() }
    }
    if ($picked.Count -lt ($Round - 1)) {
        Write-Host ("[!] 摘要链只有 " + $picked.Count + " 段，本轮需要 " + ($Round - 1) + " 段——先补齐") -ForegroundColor Yellow
    }
    $L3chain = ($picked -join "`r`n`r`n")
}

# ---------- L3-2 前文承接（上一轮正文末 300 字） ----------
$prev = ''
if ($Round -gt 1) {
    $n = $Round - 1
    $pat = ("第{0:D2}轮_*_正文.md" -f $n)
    $f = Get-ChildItem -LiteralPath (Join-Path $unitDir '轮次') -File -Filter $pat -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $f) { Fail ("缺上一轮正文: " + $pat) }
    $body = (Read-Text $f.FullName).TrimEnd()
    if ($body.Length -gt $TailChars) {
        $prev = '……' + $body.Substring($body.Length - $TailChars)
    }
    else { $prev = $body }
}

# ---------- L3-3 本轮任务单 ----------
$task = ''
$taskFile = $null
if ($Round -ge 1) {
    $pat = ("第{0:D2}轮_*_任务.md" -f $Round)
    $taskFile = Get-ChildItem -LiteralPath (Join-Path $unitDir '轮次') -File -Filter $pat -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($taskFile) { $task = Read-Text $taskFile.FullName }
    else { Write-Host ("[!] 缺本轮任务单: " + $pat + "（只导出 L1+L2）") -ForegroundColor Yellow }
}

# 任务单里的【前文承接】是人工槽位，组装时由脚本自动填在 L3 开头，这里整块剥掉，避免重复
if ($task) {
    $tl = $task -split "`r?`n"
    $kept = New-Object System.Collections.Generic.List[string]
    $skipping = $false
    foreach ($ln in $tl) {
        if ($ln -match '^\s*【前文承接') { $skipping = $true; continue }
        if ($skipping -and $ln -match '^\s*【') { $skipping = $false }
        if (-not $skipping) { $kept.Add($ln) }
    }
    $task = ($kept -join "`r`n").Trim()
}

# ---------- 拼装 ----------
$sb = New-Object System.Text.StringBuilder
function Add($t) { [void]$script:sb.AppendLine($t) }

Add "===== 【L1 · 系统提示词｜规则层，全程不变】 ====="
Add ""
Add $L1.Trim()
Add ""

if ($L2) {
    Add "===== 【L2 · 本单元当前状态｜必须与正文完全一致】 ====="
    Add ""
    Add $L2
    Add ""
}

Add "===== 【L3 · 上下文与本轮任务】 ====="
Add ""

if ($prev) {
    Add "【前文承接｜上一轮正文结尾原文，勿改写】"
    Add ""
    Add $prev
    Add ""
}

if ($L3chain) {
    Add "【故事到目前为止｜逐轮摘要】"
    Add ""
    Add $L3chain
    Add ""
}

if ($task) {
    Add "【本轮任务单】"
    Add ""
    Add $task.Trim()
    Add ""
}

Add "===== 【执行指令】 ====="
Add ""
Add "以上三部分构成本轮全部输入。请严格按【本轮任务单】的【本轮剧情范围】输出纯正文："
Add "从起点开始、到终点立刻停笔，不写终点之后的内容；不写标题、不写说明、不写小结。"
Add "全程诗晴第三人称限知视角，不写男性内心活动。"

# ---------- 落盘 ----------
$outDir = Join-Path $unitDir '轮次'
$base = if ($taskFile) { [System.IO.Path]::GetFileNameWithoutExtension($taskFile.Name) -replace '_任务$', '' }
        else { ("第{0:D2}轮_未命名" -f $Round) }
$outPath = Join-Path $outDir ($base + '_提示.txt')
[System.IO.File]::WriteAllText($outPath, $sb.ToString(), (New-Object System.Text.UTF8Encoding($false)))

$cjk = ([regex]::Matches($sb.ToString(), '[\u4e00-\u9fff]')).Count
Write-Host ""
Write-Host "已生成: $outPath" -ForegroundColor Green
Write-Host ("  L1 约 8600 字 ／ L2 约 " + ([regex]::Matches($L2, '[\u4e00-\u9fff]')).Count + " 字 ／ 合计 " + $cjk + " 汉字") -ForegroundColor Gray
if ($cjk -gt 15000) { Write-Host "  ⚠ 超过 1.5 万字，模型会开始丢细节锚点：砍摘要链或减少本轮重点数量" -ForegroundColor Yellow }
if ($Round -ge 1) {
    $nb = Join-Path $outDir ($base + '_正文.md')
    Write-Host ("  下一步: 把上面的 txt 整份发模型 → 产出存为 " + (Split-Path $nb -Leaf)) -ForegroundColor Gray
}
Write-Host ""
