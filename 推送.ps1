# 推送.ps1 —— 把创意库存进 git，并推到远端
#
# 用法：
#   .\推送.ps1                    # 自动用时间戳当提交信息
#   .\推送.ps1 "加了 05 被入 四条"
#
# 前置：第一次用之前先配远端
#   git remote add origin REMOTE_URL
#   git push -u origin main

param([string]$Message)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

if (-not (Test-Path .git)) {
    Write-Host '这里还不是 git 仓库。先跑：git init' -ForegroundColor Red
    exit 1
}

git add -A

$dirty = git status --porcelain
if (-not $dirty) {
    Write-Host '没有改动，跳过提交。' -ForegroundColor Yellow
    exit 0
}

if ([string]::IsNullOrWhiteSpace($Message)) {
    $Message = '创意库更新 ' + (Get-Date -Format 'yyyy-MM-dd HH:mm')
}

git commit -m $Message
Write-Host '已提交。' -ForegroundColor Green

$remotes = @(git remote)
if ($remotes.Count -eq 0) {
    Write-Host ''
    Write-Host '还没配远端，这次只存在本地。' -ForegroundColor Yellow
    Write-Host '配好之后跑一次：git remote add origin REMOTE_URL' -ForegroundColor Yellow
    exit 2
}

git push
Write-Host '已推送。' -ForegroundColor Green
