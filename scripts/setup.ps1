<#
.SYNOPSIS
    One-shot dev environment setup for Formula Arcana on Windows.

.DESCRIPTION
    Checks the system, installs what is missing (Git for Windows, the MSVC
    Build Tools with the Windows SDK, the Odin compiler, odinfmt/OLS) and runs
    the test suite, so a fresh clone is ready to contribute. Safe to re-run:
    anything already present is left alone.

    Run from the repository root:
        powershell -ExecutionPolicy Bypass -File scripts\setup.ps1

.PARAMETER Check
    Only report what is missing; install nothing.
.PARAMETER Yes
    Don't ask before installing anything.
.PARAMETER NoOls
    Skip odinfmt and the OLS language server.
.PARAMETER SkipTests
    Don't run build.sh test at the end.
.PARAMETER Prefix
    Where Odin and OLS are installed (default: %LOCALAPPDATA%\Programs).
#>
param(
    [switch]$Check,
    [switch]$Yes,
    [switch]$NoOls,
    [switch]$SkipTests,
    [string]$Prefix = (Join-Path $env:LOCALAPPDATA 'Programs')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # Invoke-WebRequest is very slow with the progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$RepoRoot = Split-Path -Parent $PSScriptRoot
$OdinDir = Join-Path $Prefix 'Odin'
$OlsDir = Join-Path $Prefix 'ols'
$OdinReleasesApi = 'https://api.github.com/repos/odin-lang/Odin/releases/latest'
$OlsRepo = 'https://github.com/DanielGavin/ols.git'
$script:Missing = 0

# ---------------------------------------------------------------- output
# Plain ASCII only: Windows PowerShell 5.1 misreads UTF-8 files without a BOM.

function Section($Text) { Write-Host ''; Write-Host "== $Text ==" -ForegroundColor White }
function Ok($Text) { Write-Host '  [ok] ' -ForegroundColor Green -NoNewline; Write-Host $Text }
function Warn($Text) { Write-Host '  [!!] ' -ForegroundColor Yellow -NoNewline; Write-Host $Text }
function Missing($Text) {
    Write-Host '  [x]  ' -ForegroundColor Red -NoNewline; Write-Host $Text
    $script:Missing++
}
function Resolved { $script:Missing-- }
function Die($Text) { Write-Host "error: $Text" -ForegroundColor Red; exit 1 }

function Confirm-Step($Question) {
    if ($Yes) { return $true }
    $reply = Read-Host "  $Question [Y/n]"
    return ($reply -eq '' -or $reply -match '^[Yy]')
}

# ---------------------------------------------------------------- helpers

# Re-reads PATH from the registry so tools installed by winget are visible
# in this session without opening a new terminal.
function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$machine;$user"
}

function Add-UserPath($Dir) {
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $entries = @()
    if ($user) { $entries = $user.Split(';') | Where-Object { $_ -ne '' } }
    if ($entries -notcontains $Dir) {
        [Environment]::SetEnvironmentVariable('Path', (($entries + $Dir) -join ';'), 'User')
        Ok "added $Dir to your user PATH (new terminals pick it up)"
    }
    if (($env:Path.Split(';')) -notcontains $Dir) { $env:Path = "$Dir;$env:Path" }
}

function Test-Command($Name) { return [bool](Get-Command $Name -ErrorAction SilentlyContinue) }

function Invoke-Winget($Id, [string[]]$Extra = @()) {
    if (-not (Test-Command 'winget')) {
        Die "winget not found: install 'App Installer' from the Microsoft Store, or install $Id by hand"
    }
    & winget install --id $Id --exact --source winget --accept-package-agreements --accept-source-agreements @Extra
    if ($LASTEXITCODE -ne 0) { Die "winget could not install $Id (exit $LASTEXITCODE)" }
    Update-SessionPath
}

# Git Bash, never WSL's C:\Windows\System32\bash.exe: build.sh must run
# against the Windows toolchain.
function Find-GitBash {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { return $null }
    $gitRoot = Split-Path -Parent (Split-Path -Parent $git.Source) # ...\Git\cmd\git.exe -> ...\Git
    $bash = Join-Path $gitRoot 'bin\bash.exe'
    if (Test-Path $bash) { return $bash }
    return $null
}

# "odin version dev-2026-09-nightly:a2fb372" -> "2026-09"
function Get-OdinMonth($Text) {
    if ($Text -match 'dev-(\d{4}-\d{2})') { return $Matches[1] }
    return $null
}

# ---------------------------------------------------------------- steps

function Step-Git {
    Section 'Git for Windows (git + bash for build.sh)'
    $bash = Find-GitBash
    if ($bash) { Ok "git: $((Get-Command git).Source)"; Ok "bash: $bash"; return }
    if (Test-Command 'git') {
        Missing 'git found but not Git for Windows (no bin\bash.exe next to it)'
    } else {
        Missing 'git not found'
    }
    if ($Check) { return }
    if (-not (Confirm-Step 'Install Git for Windows with winget?')) { Die 'Git for Windows is required' }
    Invoke-Winget 'Git.Git'
    if (-not (Find-GitBash)) { Die 'Git installed but bash.exe was not found; open a new terminal and re-run' }
    Resolved
    Ok 'installed Git for Windows'
}

function Step-Msvc {
    Section 'MSVC Build Tools and Windows SDK'
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $vsPath = $null
    if (Test-Path $vswhere) {
        $vcTools = 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64'
        $vsPath = & $vswhere -latest -products * -requires $vcTools -property installationPath
        if (-not $vsPath) {
            # vswhere hides installs marked incomplete (an interrupted update,
            # a pending reboot) even when the compiler files are all there.
            $incomplete = & $vswhere -all -products * -requires $vcTools -property installationPath |
                Where-Object { Test-Path (Join-Path $_ 'VC\Tools\MSVC') } | Select-Object -First 1
            if ($incomplete) {
                $vsPath = $incomplete
                Warn "the Visual Studio install at $incomplete is marked incomplete;"
                Warn "if builds fail to link, open Visual Studio Installer and choose Repair"
            }
        }
    }
    $sdkRoot = $null
    $kits = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction SilentlyContinue
    if ($kits -and $kits.KitsRoot10 -and (Test-Path (Join-Path $kits.KitsRoot10 'Lib'))) { $sdkRoot = $kits.KitsRoot10 }

    if ($vsPath -and $sdkRoot) { Ok "MSVC: $vsPath"; Ok "Windows SDK: $sdkRoot"; return }
    if (-not $vsPath) { Missing 'MSVC C++ build tools not found' }
    if (-not $sdkRoot) { Missing 'Windows 10/11 SDK not found' }
    if ($Check) { return }
    if (-not (Confirm-Step 'Install Visual Studio Build Tools (C++ workload, ~3 GB, asks for admin)?')) {
        Die 'the MSVC toolchain is required: Odin links with it'
    }
    Invoke-Winget 'Microsoft.VisualStudio.2022.BuildTools' @(
        '--override',
        '--passive --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
    )
    if (-not $vsPath) { Resolved }
    if (-not $sdkRoot) { Resolved }
    Ok 'installed Visual Studio Build Tools'
}

function Get-LatestOdinRelease {
    try {
        $release = Invoke-RestMethod -Uri $OdinReleasesApi -Headers @{ 'User-Agent' = 'formula-arcana-setup' }
    } catch {
        return $null
    }
    $asset = $release.assets | Where-Object { $_.name -like 'odin-windows-amd64*.zip' } | Select-Object -First 1
    if (-not $asset) { return $null }
    return @{ Tag = $release.tag_name; Url = $asset.browser_download_url; Name = $asset.name }
}

function Install-Odin($Release) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ("odin-setup-" + [Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        Write-Host "  downloading $($Release.Name)..."
        $zip = Join-Path $tmp 'odin.zip'
        Invoke-WebRequest -Uri $Release.Url -OutFile $zip -UseBasicParsing
        Expand-Archive -Path $zip -DestinationPath $tmp
        $exe = Get-ChildItem -Path $tmp -Recurse -Filter 'odin.exe' | Select-Object -First 1
        if (-not $exe) { Die "no odin.exe in $($Release.Name)" }
        New-Item -ItemType Directory -Force -Path $Prefix | Out-Null
        if (Test-Path $OdinDir) { Remove-Item -Recurse -Force $OdinDir }
        # odin.exe finds base\, core\ and vendor\ next to itself: move the whole folder.
        Move-Item -Path $exe.DirectoryName -Destination $OdinDir
    } finally {
        Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    }
    Add-UserPath $OdinDir
    Ok "installed Odin $($Release.Tag) -> $OdinDir"
}

function Step-Odin {
    Section 'Odin compiler'
    $release = Get-LatestOdinRelease
    if (-not $release) { Warn 'could not reach GitHub to look up the latest Odin release' }

    $odin = Get-Command odin -ErrorAction SilentlyContinue
    if ($odin) {
        $have = (& $odin.Source version 2>$null | Out-String).Trim()
        $haveMonth = Get-OdinMonth $have
        $latestMonth = $null
        if ($release) { $latestMonth = Get-OdinMonth $release.Tag }
        if (-not $latestMonth -or -not $haveMonth -or ($haveMonth -ge $latestMonth)) {
            Ok "$have ($($odin.Source))"
            return
        }
        # CI always uses the latest release, and newer compilers add checks
        # that older ones let through, so an old local compiler can pass
        # tests that then fail in CI.
        if ($odin.Source -like "$OdinDir\*") {
            Missing "$have is older than the latest release $($release.Tag) (CI uses the latest)"
            if ($Check) { return }
            Install-Odin $release
            Resolved
        } else {
            Warn "$have is older than the latest release $($release.Tag), which CI uses:"
            Warn "update $($odin.Source) or CI may reject code that passes locally"
        }
        return
    }

    Missing 'odin not found on PATH'
    if ($Check) { return }
    if (-not $release) { Die 'cannot install Odin without GitHub access' }
    Install-Odin $release
    Resolved
}

function Step-Ols {
    Section 'odinfmt and OLS (editor tooling)'
    if ($NoOls) { Ok 'skipped (-NoOls)'; return }
    if (Test-Command 'odinfmt') {
        Ok "odinfmt: $((Get-Command odinfmt).Source)"
        if (Test-Command 'ols') { Ok "ols: $((Get-Command ols).Source)" }
        return
    }
    Missing 'odinfmt not found on PATH (needed by build.sh format)'
    if ($Check) { return }
    if (-not (Test-Command 'git')) { Die 'git is needed to fetch OLS' }
    if (Test-Path (Join-Path $OlsDir '.git')) {
        & git -C $OlsDir pull --ff-only --quiet
    } else {
        & git clone --depth 1 --quiet $OlsRepo $OlsDir
    }
    if ($LASTEXITCODE -ne 0) { Die 'could not fetch OLS' }
    Write-Host '  building OLS and odinfmt (takes a minute or two)...'
    $log = Join-Path $OlsDir 'setup-build.log'
    Push-Location $OlsDir
    try {
        & cmd /c "build.bat && odinfmt.bat" *> $log
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($code -ne 0) { Get-Content $log | Write-Host; Die "building OLS failed (log: $log)" }
    # ols.exe, odinfmt.exe and the builtin\ folder OLS needs sit together here.
    Add-UserPath $OlsDir
    Resolved
    Ok "odinfmt and ols -> $OlsDir"
}

function Step-Tests {
    Section 'Test suite'
    if ($SkipTests) { Ok 'skipped (-SkipTests)'; return }
    if ($Check -and $script:Missing -gt 0) { Warn 'skipped: fix the missing items first'; return }
    $bash = Find-GitBash
    if (-not $bash) { Die 'Git Bash is needed to run build.sh' }
    Push-Location $RepoRoot
    try {
        & $bash ./build.sh test
        $code = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    if ($code -ne 0) { Die 'tests failed: see the output above' }
    Ok 'all tests pass'
}

# ---------------------------------------------------------------- main

Write-Host "Formula Arcana dev setup ($RepoRoot)" -ForegroundColor White
if ($Check) { Write-Host 'check mode: nothing will be installed' }

Step-Git
Step-Msvc
Step-Odin
Step-Ols
Step-Tests

Section 'Done'
if ($script:Missing -gt 0) {
    Missing "$($script:Missing) item(s) missing: run without -Check to install them"
    exit 1
}
Ok "ready: open a new terminal, then from Git Bash try ./build.sh run, or ./build.sh bot"
