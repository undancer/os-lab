#!/usr/bin/env pwsh
# earthw.ps1 — demo 的薄封装（PowerShell 版），行为与 ./earthw 一致。
# 用法: ./earthw.ps1 <all|kernel|initrd|rootfs|images|verify|clean|help> [earth 参数...]
param(
    [Parameter(Position = 0)]
    [string]$Command = "help",

    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$EarthArgs = @()
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$AlpineImage = if ($env:ALPINE_IMAGE) { $env:ALPINE_IMAGE } else { "alpine:3.20" }
$EarthFlags = if ($env:EARTH_FLAGS) { $env:EARTH_FLAGS -split '\s+' } else { @() }
$BuildrootArgs = @()
if ($env:BUILDROOT_VERSION) { $BuildrootArgs += "--BUILDROOT_VERSION=$env:BUILDROOT_VERSION" }
if ($env:BUILDROOT_SHA256) { $BuildrootArgs += "--BUILDROOT_SHA256=$env:BUILDROOT_SHA256" }

function Show-Usage {
    @"
用法: earthw.ps1 <命令> [参数...]

命令:
  all       构建全部模块并执行契约校验
  kernel    只构建 kernel/out
  initrd    只构建 initrd/out
  rootfs    只构建 rootfs/out
  images    只构建 images/out
  verify    只执行 images+verify
  clean     删除各模块 out/ 与 .tmp-earth-out
  help      显示本帮助

环境变量:
  EARTH_BIN      earth 可执行文件；不设置时依次查找 PATH、~/.local/bin、~/.earth/bin
  ALPINE_IMAGE   基础镜像，默认 alpine:3.20
  BUILDROOT_VERSION  Buildroot 版本，默认 2025.02.20
  BUILDROOT_SHA256   Buildroot tarball 的 sha256；换版本时需要一起改
  EARTH_FLAGS    传给 earth 的全局参数，例如 --ci

示例:
  ./earthw.ps1 all
  `$env:ALPINE_IMAGE='docker.1ms.run/library/alpine:3.20'; ./earthw.ps1 all
  `$env:EARTH_FLAGS='--ci'; ./earthw.ps1 verify
"@
}

function Resolve-EarthBin {
    if ($env:EARTH_BIN) {
        $candidates = @($env:EARTH_BIN)
    }
    else {
        foreach ($name in @("earth", "earth.exe")) {
            $cmd = Get-Command $name -ErrorAction SilentlyContinue
            if ($cmd) { return $cmd.Source }
        }

        $homeDir = if ($HOME) { $HOME } else { $env:USERPROFILE }
        $candidates = @(
            (Join-Path $homeDir ".local/bin/earth.exe"),
            (Join-Path $homeDir ".local/bin/earth"),
            (Join-Path $homeDir ".earth/bin/earth.exe"),
            (Join-Path $homeDir ".earth/bin/earth"),
            (Join-Path $homeDir "bin/earth.exe"),
            (Join-Path $homeDir "scoop/shims/earth.exe"),
            (Join-Path $Root "tools/earth.exe"),
            (Join-Path $env:LOCALAPPDATA "Microsoft/WinGet/Links/earth.exe"),
            "C:\ProgramData\chocolatey\bin\earth.exe"
        )
    }

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
        $cmd = Get-Command $candidate -ErrorAction SilentlyContinue
        if ($cmd) { return $cmd.Source }
    }

    return $null
}

function Stop-EarthMissing {
    Write-Host "错误: 找不到 earth 可执行文件。" -ForegroundColor Red
    if ($env:EARTH_BIN) {
        Write-Host "  EARTH_BIN 指向的路径不存在或不可执行: $env:EARTH_BIN" -ForegroundColor Red
    }
    Write-Host "  安装 EarthBuild: https://docs.earthbuild.dev/install"
    Write-Host "  或指定路径: `$env:EARTH_BIN='C:\path\to\earth.exe'; .\earthw.ps1 <command>"
    exit 127
}

function Invoke-Earth {
    param(
        [string]$Dir,
        [string]$Target,
        [string[]]$Extra
    )

    $bin = Resolve-EarthBin
    if (-not $bin) { Stop-EarthMissing }

    Push-Location (Join-Path $Root $Dir)
    try {
        & $bin @EarthFlags $Target "--ALPINE_IMAGE=$AlpineImage" @BuildrootArgs @Extra
        exit $LASTEXITCODE
    }
    finally {
        Pop-Location
    }
}

switch ($Command) {
    "all"    { Invoke-Earth -Dir "."      -Target "+all"    -Extra $EarthArgs }
    "kernel" { Invoke-Earth -Dir "kernel" -Target "+kernel" -Extra $EarthArgs }
    "initrd" { Invoke-Earth -Dir "initrd" -Target "+initrd" -Extra $EarthArgs }
    "rootfs" { Invoke-Earth -Dir "rootfs" -Target "+rootfs" -Extra $EarthArgs }
    "images" { Invoke-Earth -Dir "images" -Target "+images" -Extra $EarthArgs }
    "verify" { Invoke-Earth -Dir "images" -Target "+verify" -Extra $EarthArgs }
    "clean" {
        Get-ChildItem -Path $Root -Directory |
            Where-Object { $_.Name -ne ".tmp-earth-out" } |
            ForEach-Object {
                $out = Join-Path $_.FullName "out"
                if (Test-Path $out) { Remove-Item -Recurse -Force $out }
            }
        $tmp = Join-Path $Root ".tmp-earth-out"
        if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
        Write-Output "cleaned: */out .tmp-earth-out"
    }
    { $_ -in @("help", "--help", "-h") } { Show-Usage }
    default {
        Write-Error "未知命令: $Command"
        Show-Usage
        exit 2
    }
}
