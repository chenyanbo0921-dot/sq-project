# 解密解包 · AES-256
# 用法：.\解密解包.ps1 -InFile "D:\hide\sq.dat" -OutDir "C:\sq" -Password "你的密码"
#      -OutDir 必须是原路径（或它的父目录），否则会话里的文件引用会断

param(
    [Parameter(Mandatory=$true)][string]$InFile,
    [Parameter(Mandatory=$true)][string]$OutDir,
    [Parameter(Mandatory=$true)][string]$Password,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

if(-not (Test-Path -LiteralPath $InFile)){ throw "文件不存在: $InFile" }

if((Test-Path -LiteralPath $OutDir) -and -not $Force){
    $cnt = (Get-ChildItem -LiteralPath $OutDir -Force | Measure-Object).Count
    if($cnt -gt 0){
        throw "目标目录已存在且非空: $OutDir`n如果确认要覆盖，加 -Force"
    }
}

Write-Host "① 解密中…" -ForegroundColor Cyan

$fs = [System.IO.File]::OpenRead($InFile)
try{
    $hdr = New-Object byte[] 40
    $read = 0
    while($read -lt 40){
        $n = $fs.Read($hdr, $read, 40 - $read)
        if($n -le 0){ throw "文件太短，不是本工具生成的加密包" }
        $read += $n
    }

    $magic = [System.Text.Encoding]::ASCII.GetString($hdr, 0, 4)
    if($magic -ne "SQC1"){ throw "格式不匹配（magic=$magic），不是本工具生成的加密包" }

    $iter = [BitConverter]::ToInt32($hdr, 4)
    $salt = New-Object byte[] 16
    $iv   = New-Object byte[] 16
    [Array]::Copy($hdr, 8,  $salt, 0, 16)
    [Array]::Copy($hdr, 24, $iv,   0, 16)

    try{
        $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes(
            $Password, $salt, $iter, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
        $key = $kdf.GetBytes(32); $kdf.Dispose()
    } catch {
        $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, $iter)
        $key = $kdf.GetBytes(32); $kdf.Dispose()
    }

    $aes = [System.Security.Cryptography.Aes]::Create()
    $aes.KeySize = 256
    $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = $key
    $aes.IV  = $iv
    $dec = $aes.CreateDecryptor()

    $tmpZip = Join-Path $env:TEMP ("squnpack_" + [guid]::NewGuid().ToString("N") + ".zip")
    $fsOut = [System.IO.File]::Create($tmpZip)
    try{
        $cs = New-Object System.Security.Cryptography.CryptoStream($fs, $dec, [System.Security.Cryptography.CryptoStreamMode]::Read)
        $cs.CopyTo($fsOut)
        $cs.Dispose()
    } finally {
        $fsOut.Dispose(); $dec.Dispose(); $aes.Dispose()
    }
} finally {
    $fs.Dispose()
}

Write-Host "② 解包中…" -ForegroundColor Cyan

try{
    if(-not (Test-Path -LiteralPath $OutDir)){ New-Item -ItemType Directory -Force $OutDir | Out-Null }
    # 注意：PowerShell 5.1 (.NET Framework) 的两参数版才通用；
    # 三参数版第 3 个参数是 entryNameEncoding，不是 overwriteFiles
    [System.IO.Compression.ZipFile]::ExtractToDirectory($tmpZip, $OutDir)
} catch {
    Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue
    throw "解包失败（密码错？文件损坏？）: $($_.Exception.Message)"
}

Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue

$files = (Get-ChildItem -LiteralPath $OutDir -Recurse -File | Measure-Object)
Write-Host ("③ 完成: {0} 个文件 → {1}" -f $files.Count, $OutDir) -ForegroundColor Green
Write-Host ""
Write-Host "现在可以打开原来的会话继续了。" -ForegroundColor Cyan
