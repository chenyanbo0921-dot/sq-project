# 加密打包 · AES-256
# 用法：.\加密打包.ps1 -Path "C:\sq" -OutFile "D:\hide\sq.dat" -Password "你的密码"
#      加 -RemoveSource 会在加密成功后删除原目录（慎用）

param(
    [Parameter(Mandatory=$true)][string]$Path,
    [Parameter(Mandatory=$true)][string]$OutFile,
    [Parameter(Mandatory=$true)][string]$Password,
    [switch]$RemoveSource,
    [switch]$KeepZip
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

if(-not (Test-Path -LiteralPath $Path)){ throw "路径不存在: $Path" }

$src = (Resolve-Path -LiteralPath $Path).Path
$outDir = Split-Path -Parent $OutFile
if($outDir -and -not (Test-Path $outDir)){ New-Item -ItemType Directory -Force $outDir | Out-Null }

$tmpZip = Join-Path $env:TEMP ("sqpack_" + [guid]::NewGuid().ToString("N") + ".zip")

Write-Host "① 打包中…（这可能需要几分钟）" -ForegroundColor Cyan
try{
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $src, $tmpZip,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $true   # includeBaseDirectory
    )
} catch {
    throw "打包失败: $($_.Exception.Message)"
}

$zipInfo = Get-Item -LiteralPath $tmpZip
Write-Host ("   包体: {0:N1} MB" -f ($zipInfo.Length / 1MB)) -ForegroundColor Gray

Write-Host "② 加密中…" -ForegroundColor Cyan

# --- 格式: MAGIC(4) + ITER(4) + SALT(16) + IV(16) + CIPHERTEXT ---
$magic = [System.Text.Encoding]::ASCII.GetBytes("SQC1")
$iter  = 200000
$salt  = New-Object byte[] 16
$iv    = New-Object byte[] 16
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($salt)
$rng.GetBytes($iv)
$rng.Dispose()

# 派生密钥（优先 SHA256，不支持则退回 SHA1）
try{
    $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes(
        $Password, $salt, $iter, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $key = $kdf.GetBytes(32)
    $kdf.Dispose()
} catch {
    $kdf = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, $iter)
    $key = $kdf.GetBytes(32)
    $kdf.Dispose()
}

$aes = [System.Security.Cryptography.Aes]::Create()
$aes.KeySize = 256
$aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
$aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7
$aes.Key = $key
$aes.IV  = $iv
$enc = $aes.CreateEncryptor()

$fsIn  = [System.IO.File]::OpenRead($tmpZip)
$fsOut = [System.IO.File]::Create($OutFile)
try{
    $fsOut.Write($magic, 0, 4)
    $iterBytes = [BitConverter]::GetBytes([int]$iter)
    $fsOut.Write($iterBytes, 0, 4)
    $fsOut.Write($salt, 0, 16)
    $fsOut.Write($iv, 0, 16)

    $cs = New-Object System.Security.Cryptography.CryptoStream($fsOut, $enc, [System.Security.Cryptography.CryptoStreamMode]::Write)
    $fsIn.CopyTo($cs)
    $cs.FlushFinalBlock()
    $cs.Dispose()
} finally {
    $fsIn.Dispose(); $fsOut.Dispose(); $enc.Dispose(); $aes.Dispose()
}

Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue

$outInfo = Get-Item -LiteralPath $OutFile
Write-Host ("③ 完成: {0}" -f $outInfo.FullName) -ForegroundColor Green
Write-Host ("   大小: {0:N1} MB   （原 {1:N1} MB 压缩包）" -f ($outInfo.Length / 1MB), ($zipInfo.Length / 1MB)) -ForegroundColor Gray
Write-Host "   算法: AES-256-CBC / PBKDF2-SHA256 20 万次 / 随机盐" -ForegroundColor Gray

if($RemoveSource){
    Write-Host "④ 删除原目录…" -ForegroundColor Yellow
    Remove-Item -LiteralPath $src -Recurse -Force
    Write-Host "   已删除: $src" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "解密命令：" -ForegroundColor Cyan
Write-Host ("  .\解密解包.ps1 -InFile `"{0}`" -OutDir `"{1}`" -Password `"你的密码`"" -f $outInfo.FullName, (Split-Path -Parent $src)) -ForegroundColor Gray
