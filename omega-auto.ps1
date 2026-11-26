# SPDX-License-Identifier: Apache-2.0
<#
.SYNOPSIS
    OMEGA-AUTO Windows Launcher — Zero-Config Universal Optimizer Front Door.
.DESCRIPTION
    Automatically detects WSL2 and delegates directly to ./omega-auto for the full
    pure-Omega Semantic GOP-DAG + Convex Bitrate Redistribution engine. If WSL2 is
    not installed (or -NativeProbe is passed), runs a read-only native Windows
    hardware + live 1-frame FFmpeg encoder probe (NVENC / AMF / QSV / libx264).
.EXAMPLE
    .\omega-auto.ps1
    .\omega-auto.ps1 render gameplay.mp4
    .\omega-auto.ps1 bench-4k5m
    .\omega-auto.ps1 -NativeProbe
#>

param(
    [switch]$NativeProbe,
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$PassThruArgs
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Test-WslReady {
    $wsl = Get-Command wsl.exe -ErrorAction SilentlyContinue
    if (-not $wsl) { return $false }
    try {
        $null = & wsl.exe -e sh -c "exit 0" 2>$null
        return ($LASTEXITCODE -eq 0)
    } catch {
        return $false
    }
}

if (-not $NativeProbe -and (Test-WslReady)) {
    $drive = $ScriptDir.Substring(0, 1).ToLower()
    $rest = $ScriptDir.Substring(2).Replace("\", "/")
    $wslDir = "/mnt/$drive$rest"
    $wslScript = "$wslDir/omega-auto"
    Write-Host "[omega-auto.ps1] WSL2 detected — delegating to $wslScript" -ForegroundColor Cyan
    & wsl.exe -e sh "$wslScript" @PassThruArgs
    exit $LASTEXITCODE
}

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host " OMEGA-AUTO (Windows Native Probe — Read-Only, hw_writes=0)" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan

# 1. CPU & RAM discovery (read-only CIM queries)
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cs = Get-CimInstance Win32_ComputerSystem | Select-Object -First 1
$gpus = Get-CimInstance Win32_VideoController

$cpuName = ($cpu.Name).Trim()
$physCores = [int]$cpu.NumberOfCores
$logCores = [int]$cpu.NumberOfLogicalProcessors
$ramGb = [math]::Round(($cs.TotalPhysicalMemory / 1GB), 1)

$siliconClass = "x86-64 Desktop/Laptop"
$topoHint = "Standard P-core isolation"
if ($cpuName -match "X3D") {
    $siliconClass = "AMD Ryzen X3D (3D V-Cache CCD0 + Frequency CCD1)"
    $topoHint = "Pin games to V-Cache CCD0; pin OBS/FFmpeg background to CCD1"
} elseif ($cpuName -match "Ryzen|EPYC|AMD") {
    $siliconClass = "AMD Zen x86-64"
    $topoHint = "Reserve core 0 for OS/audio; pin game threads to remaining CCX cores"
} elseif ($cpuName -match "Core\(TM\) i[579]-1[234]|Core\(TM\) Ultra") {
    $siliconClass = "Intel Hybrid (P-cores + E-cores)"
    $topoHint = "Pin games to P-cores; isolate OBS/browser/recording on E-cores"
}

Write-Host ("OS            : Windows {0} ({1})" -f [Environment]::OSVersion.Version, $env:PROCESSOR_ARCHITECTURE)
Write-Host ("SILICON       : {0}" -f $siliconClass)
Write-Host ("CPU           : {0} ({1}C / {2}T)" -f $cpuName, $physCores, $logCores)
Write-Host ("RAM           : {0} GB" -f $ramGb)
foreach ($g in $gpus) {
    $vramGb = if ($g.AdapterRAM -gt 0) { [math]::Round($g.AdapterRAM / 1GB, 1) } else { 0 }
    Write-Host ("GPU           : {0} (driver {1}, reported VRAM ~{2} GB)" -f $g.Name, $g.DriverVersion, $vramGb)
}

# 2. Live 1-frame FFmpeg hardware encoder probe
$ffmpeg = Get-Command ffmpeg.exe -ErrorAction SilentlyContinue
$workingEncoders = @()
$bestEncoder = "none"

if ($ffmpeg) {
    Write-Host ("FFMPEG        : {0}" -f $ffmpeg.Source)
    $candidates = @("av1_nvenc", "hevc_nvenc", "h264_nvenc", "hevc_amf", "h264_amf", "hevc_qsv", "h264_qsv", "libx264")
    foreach ($enc in $candidates) {
        try {
            $proc = Start-Process -FilePath $ffmpeg.Source -ArgumentList @(
                "-hide_banner", "-v", "error",
                "-f", "lavfi", "-i", "color=c=black:s=256x256:r=30:d=0.04",
                "-frames:v", "1", "-pix_fmt", "yuv420p",
                "-c:v", $enc, "-f", "null", "-"
            ) -NoNewWindow -Wait -PassThru -RedirectStandardError ([System.IO.Path]::GetTempFileName())
            if ($proc.ExitCode -eq 0) {
                $workingEncoders += $enc
            }
        } catch {
            # encoder unavailable on this host
        }
    }
    if ($workingEncoders.Count -gt 0) {
        $bestEncoder = $workingEncoders[0]
        Write-Host ("HW_ENCODERS   : {0} (selected primary: {1})" -f ($workingEncoders -join ", "), $bestEncoder) -ForegroundColor Green
    } else {
        Write-Host "HW_ENCODERS   : none passed live 1-frame probe" -ForegroundColor Yellow
    }
} else {
    Write-Host "FFMPEG        : not found on PATH (install via: winget install Gyan.FFmpeg)" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "RECOMMENDED MASTERING & SYSTEM SETTINGS (hw_writes=0):" -ForegroundColor Cyan
Write-Host ("  Topology    : {0}" -f $topoHint)
if ($bestEncoder -match "nvenc") {
    Write-Host ("  YouTube 4K60: ffmpeg -i in.mp4 -c:v {0} -preset p5 -rc vbr -b:v 68000k -maxrate 85000k -bufsize 136000k -g 120 -bf 2 -color_primaries bt709 -color_trc bt709 -colorspace bt709 -movflags +faststart out.mp4" -f $bestEncoder)
    Write-Host "  Twitch 1080 : ffmpeg -i in.mp4 -c:v h264_nvenc -preset p5 -rc cbr -b:v 8000k -maxrate 8000k -bufsize 8000k -g 120 -bf 2 out.flv"
} elseif ($bestEncoder -match "amf") {
    Write-Host ("  YouTube 4K60: ffmpeg -i in.mp4 -c:v {0} -quality balanced -rc vbr_peak -b:v 68000k -maxrate 85000k -bufsize 136000k -g 120 -movflags +faststart out.mp4" -f $bestEncoder)
} elseif ($bestEncoder -match "qsv") {
    Write-Host ("  YouTube 4K60: ffmpeg -i in.mp4 -c:v {0} -preset medium -b:v 68000k -maxrate 85000k -bufsize 136000k -g 120 -movflags +faststart out.mp4" -f $bestEncoder)
} else {
    Write-Host "  YouTube 4K60: ffmpeg -i in.mp4 -c:v libx264 -preset fast -b:v 68000k -maxrate 85000k -bufsize 136000k -g 120 -movflags +faststart out.mp4"
}

Write-Host ""
Write-Host "UNLOCK FULL SEMANTIC GOP-DAG + PURE-OM CONVEX BITRATE ENGINE ON WINDOWS:" -ForegroundColor Green
Write-Host "  1. Install WSL2 (one command, admin PowerShell):  wsl --install"
Write-Host "  2. Inside WSL2 Ubuntu:                            sudo apt-get update && sudo apt-get install -y ffmpeg python3"
Write-Host "  3. Re-run this exact launcher:                    .\omega-auto.ps1 render my_video.mp4"
Write-Host "     Or run the 5-minute 4K60 A/B benchmark:        .\omega-auto.ps1 bench-4k5m"
exit 0
