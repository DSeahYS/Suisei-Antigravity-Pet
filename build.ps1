param(
    [switch]$Launch,
    [string]$CustomSpritePath = '',
    [switch]$ForceSprite,
    [switch]$FetchAnimations
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$rootDir = $PSScriptRoot
$spriteScript = Join-Path $rootDir 'scripts\prepare-suisei-sprite.ps1'
$spriteOut = Join-Path $rootDir 'assets\suisei-sprite.png'
$customSourceDefault = Join-Path $rootDir 'assets\custom-source.png'
$animScript = Join-Path $rootDir 'scripts\fetch-suisei-animations.ps1'
$animDir = Join-Path $rootDir 'assets\animations'
$animManifest = Join-Path $animDir 'manifest.json'
$animCheckGif = Join-Path $animDir 'chibi_default_idle.gif'
$appDir = Join-Path $rootDir 'app'
$csPath = Join-Path $appDir 'SuiseiPet.cs'
$exePath = Join-Path $appDir 'SuiseiPet.exe'
$fwDir = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319'
$cscPath = Join-Path $fwDir 'csc.exe'

# Step 1: Prepare custom sprite only when explicitly requested
$spriteUpdated = $false
if (-not [string]::IsNullOrWhiteSpace($CustomSpritePath)) {
    Write-Host 'Preparing custom Suisei sprite...'
    & $spriteScript -SourcePath $CustomSpritePath -OutPath $spriteOut
    $spriteUpdated = $true
}
elseif ($ForceSprite -and (Test-Path -LiteralPath $customSourceDefault)) {
    Write-Host 'Preparing Suisei sprite from assets\custom-source.png...'
    & $spriteScript -SourcePath $customSourceDefault -OutPath $spriteOut
    $spriteUpdated = $true
}

# Step 1b: Fetch animation pack if missing, incomplete, or -FetchAnimations is specified
if ($FetchAnimations -or -not (Test-Path -LiteralPath $animManifest) -or -not (Test-Path -LiteralPath $animCheckGif) -or -not (Test-Path -LiteralPath $spriteOut)) {
    Write-Host 'Fetching Suisei animation pack...'
    & $animScript -OutDir $animDir -IdleSpritePath $spriteOut
}
elseif ($spriteUpdated -and (Test-Path -LiteralPath $animDir) -and (Test-Path -LiteralPath $spriteOut)) {
    Copy-Item -LiteralPath $spriteOut -Destination (Join-Path $animDir 'is_idle.png') -Force
}

# Step 2: Stop any running SuiseiPet process
$running = Get-Process -Name 'SuiseiPet' -ErrorAction SilentlyContinue
if ($running) {
    Write-Host 'Stopping running SuiseiPet process...'
    Stop-Process -Name 'SuiseiPet' -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
}

# Step 3: Compile app\SuiseiPet.cs into app\SuiseiPet.exe
if (-not (Test-Path -LiteralPath $csPath)) {
    throw "Missing C# source file: $csPath"
}
if (-not (Test-Path -LiteralPath $cscPath)) {
    throw "Missing C# compiler: $cscPath"
}

$refs = @(
    'System.dll',
    'System.Core.dll',
    'System.Drawing.dll',
    'System.Windows.Forms.dll',
    'System.Web.Extensions.dll',
    'System.Xaml.dll',
    'WPF\WindowsBase.dll',
    'WPF\PresentationCore.dll',
    'WPF\PresentationFramework.dll'
) | ForEach-Object { "/reference:$(Join-Path $fwDir $_)" }

$cscArgs = @(
    '/nologo',
    '/target:winexe',
    '/optimize+',
    '/utf8output',
    "/out:$exePath"
) + $refs + @($csPath)

Write-Host 'Compiling SuiseiPet.exe...'
& $cscPath @cscArgs
if ($LASTEXITCODE -ne 0) {
    throw "csc.exe failed with exit code $LASTEXITCODE"
}

# Step 4: Register SuiseiPetLauncher scheduled task
$taskName = 'SuiseiPetLauncher'
$userName = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name
$action = New-ScheduledTaskAction -Execute $exePath -WorkingDirectory $appDir
$principal = New-ScheduledTaskPrincipal -UserId $userName -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew

Write-Host "Registering scheduled task '$taskName'..."
Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $settings -Force | Out-Null

# Step 4b: Sync installed Antigravity plugin before launching SuiseiPet.exe
$pluginsDir = Join-Path $env:USERPROFILE '.gemini\config\plugins'
$pluginTarget = Join-Path $pluginsDir 'suisei-pet'
Write-Host 'Syncing Antigravity plugin...'
try {
    if (Test-Path -LiteralPath $pluginsDir) {
        Get-ChildItem -LiteralPath $pluginsDir -Filter '.install-*' -Force -ErrorAction SilentlyContinue |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $pluginTarget) {
        & robocopy $rootDir $pluginTarget /MIR /XD .git /NFL /NDL /NJH /NJS /NC /NS | Out-Null
        if ($LASTEXITCODE -ge 8) {
            Write-Warning "Antigravity plugin robocopy exited with code $LASTEXITCODE."
        }
    }
    elseif (Get-Command 'agy' -ErrorAction SilentlyContinue) {
        & agy plugin install $rootDir | Out-Null
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Antigravity plugin install exited with code $LASTEXITCODE."
        }
    }
}
catch {
    Write-Warning "Antigravity plugin sync failed: $_"
}

# Step 5: Optionally launch SuiseiPet
if ($Launch) {
    Write-Host 'Launching SuiseiPet...'
    try {
        Start-ScheduledTask -TaskName $taskName
    }
    catch {
        Start-Process -FilePath $exePath -WorkingDirectory $appDir
    }
}

Write-Host "Build complete: $exePath"
