param(
    [string]$OutDir = (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\animations'),
    [string]$IdleSpritePath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\suisei-sprite.png')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing

function Invoke-CurlDownload {
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [Parameter(Mandatory = $true)][string]$DestPath,
        [string]$Referer,
        [string]$Accept
    )

    $args = @('-sL', '--fail', '-A', 'Mozilla/5.0')
    if ($Accept) {
        $args += @('-H', "Accept: $Accept")
    }
    if ($Referer) {
        $args += @('-e', $Referer)
    }
    $args += @($Url, '-o', $DestPath)

    & curl.exe @args
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $DestPath)) {
        throw "Failed to download $Url (exit code $LASTEXITCODE)"
    }
    if ((Get-Item -LiteralPath $DestPath).Length -le 0) {
        throw "Downloaded empty file from $Url"
    }
}

function Assert-GifHeader {
    param([Parameter(Mandatory = $true)][string]$Path)

    $bytes = Get-Content -LiteralPath $Path -Encoding Byte -TotalCount 6
    if ($bytes.Count -lt 4) {
        throw "Invalid GIF (too short): $Path"
    }
    $hdr = [System.Text.Encoding]::ASCII.GetString($bytes, 0, 4)
    if ($hdr -ne 'GIF8') {
        throw "Invalid GIF header '$hdr' in $Path"
    }
}

function Assert-PngHeader {
    param([Parameter(Mandatory = $true)][string]$Path)

    $bytes = Get-Content -LiteralPath $Path -Encoding Byte -TotalCount 4
    if ($bytes.Count -lt 4 -or $bytes[0] -ne 0x89 -or $bytes[1] -ne 0x50 -or $bytes[2] -ne 0x4E -or $bytes[3] -ne 0x47) {
        throw "Invalid PNG header in $Path"
    }
}

function Save-TrimmedBitmap {
    param(
        [Parameter(Mandatory = $true)][System.Drawing.Bitmap]$SourceBmp,
        [Parameter(Mandatory = $true)][string]$OutPath,
        [int]$Padding = 2
    )

    $w = $SourceBmp.Width
    $h = $SourceBmp.Height
    $pixelFormat = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
    $workBmp = $SourceBmp.Clone($rect, $pixelFormat)

    try {
        $bd = $workBmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $pixelFormat)
        try {
            $stride = $bd.Stride
            $bytes = New-Object 'byte[]' ($stride * $h)
            [System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $bytes, 0, $bytes.Length)
        }
        finally {
            $workBmp.UnlockBits($bd)
        }

        $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
        for ($y = 0; $y -lt $h; $y++) {
            $rowBase = $y * $stride
            for ($x = 0; $x -lt $w; $x++) {
                if ($bytes[$rowBase + ($x * 4) + 3] -gt 0) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                    if ($y -lt $minY) { $minY = $y }
                    if ($y -gt $maxY) { $maxY = $y }
                }
            }
        }

        if ($maxX -lt $minX -or $maxY -lt $minY) {
            throw "No opaque pixels found when trimming $OutPath"
        }

        $cropW = $maxX - $minX + 1
        $cropH = $maxY - $minY + 1
        $outW = $cropW + ($Padding * 2)
        $outH = $cropH + ($Padding * 2)

        $outBmp = [System.Drawing.Bitmap]::new($outW, $outH, $pixelFormat)
        try {
            $outRect = [System.Drawing.Rectangle]::new(0, 0, $outW, $outH)
            $outData = $outBmp.LockBits($outRect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $pixelFormat)
            try {
                $outStride = $outData.Stride
                $outBytes = New-Object 'byte[]' ($outStride * $outH)
                $copyLen = $cropW * 4
                for ($row = 0; $row -lt $cropH; $row++) {
                    $srcOff = (($minY + $row) * $stride) + ($minX * 4)
                    $dstOff = (($Padding + $row) * $outStride) + ($Padding * 4)
                    [System.Buffer]::BlockCopy($bytes, $srcOff, $outBytes, $dstOff, $copyLen)
                }
                [System.Runtime.InteropServices.Marshal]::Copy($outBytes, 0, $outData.Scan0, $outBytes.Length)
            }
            finally {
                $outBmp.UnlockBits($outData)
            }
            $outBmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
        }
        finally {
            $outBmp.Dispose()
        }
    }
    finally {
        $workBmp.Dispose()
    }
}

function Split-SpriteStrip {
    param(
        [Parameter(Mandatory = $true)][string]$StripPath,
        [Parameter(Mandatory = $true)][string]$OutDir,
        [Parameter(Mandatory = $true)][string]$Prefix,
        [int]$MaxFrames = 0,
        [int]$Padding = 2,
        [int]$MainMinPixels = 400,
        [int]$SparkMinPixels = 4,
        [int]$SparkMaxDist = 12
    )

    $rawBmp = [System.Drawing.Bitmap]::new($StripPath)
    $w = $rawBmp.Width
    $h = $rawBmp.Height
    $pixelFormat = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    $rect = [System.Drawing.Rectangle]::new(0, 0, $w, $h)
    $workBmp = $rawBmp.Clone($rect, $pixelFormat)
    $rawBmp.Dispose()

    try {
        $bd = $workBmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadOnly, $pixelFormat)
        try {
            $stride = $bd.Stride
            $bytes = New-Object 'byte[]' ($stride * $h)
            [System.Runtime.InteropServices.Marshal]::Copy($bd.Scan0, $bytes, 0, $bytes.Length)
        }
        finally {
            $workBmp.UnlockBits($bd)
        }

        # Label 8-connected opaque components so overlapping-X poses separate without clipping
        $total = $w * $h
        $labels = New-Object 'int[]' $total
        $qx = New-Object 'int[]' $total
        $qy = New-Object 'int[]' $total
        $components = [System.Collections.Generic.List[object]]::new()
        $nextLabel = 1

        for ($y0 = 0; $y0 -lt $h; $y0++) {
            for ($x0 = 0; $x0 -lt $w; $x0++) {
                $idx0 = ($y0 * $w) + $x0
                if ($labels[$idx0] -ne 0) { continue }
                if ($bytes[($y0 * $stride) + ($x0 * 4) + 3] -eq 0) { continue }

                $lbl = $nextLabel
                $nextLabel++
                $labels[$idx0] = $lbl
                $head = 0
                $tail = 1
                $qx[0] = $x0
                $qy[0] = $y0
                $minX = $x0; $maxX = $x0; $minY = $y0; $maxY = $y0

                while ($head -lt $tail) {
                    $cx = $qx[$head]
                    $cy = $qy[$head]
                    $head++
                    if ($cx -lt $minX) { $minX = $cx }
                    if ($cx -gt $maxX) { $maxX = $cx }
                    if ($cy -lt $minY) { $minY = $cy }
                    if ($cy -gt $maxY) { $maxY = $cy }

                    for ($dy = -1; $dy -le 1; $dy++) {
                        $ny = $cy + $dy
                        if ($ny -lt 0 -or $ny -ge $h) { continue }
                        $nRowBase = $ny * $stride
                        $nIdxBase = $ny * $w
                        for ($dx = -1; $dx -le 1; $dx++) {
                            if ($dx -eq 0 -and $dy -eq 0) { continue }
                            $nx = $cx + $dx
                            if ($nx -lt 0 -or $nx -ge $w) { continue }
                            $nIdx = $nIdxBase + $nx
                            if ($labels[$nIdx] -eq 0 -and $bytes[$nRowBase + ($nx * 4) + 3] -gt 0) {
                                $labels[$nIdx] = $lbl
                                $qx[$tail] = $nx
                                $qy[$tail] = $ny
                                $tail++
                            }
                        }
                    }
                }

                $components.Add([PSCustomObject]@{
                    Label  = $lbl
                    Count  = $tail
                    MinX   = $minX
                    MaxX   = $maxX
                    MinY   = $minY
                    MaxY   = $maxY
                })
            }
        }

        $mainComps = @($components | Where-Object { $_.Count -ge $MainMinPixels } | Sort-Object -Property MinX)
        if ($mainComps.Count -eq 0) {
            throw "No pose components found in sprite strip $StripPath"
        }

        # Group each main pose with nearby small spark/effect components
        $frameGroups = @()
        for ($i = 0; $i -lt $mainComps.Count; $i++) {
            $mc = $mainComps[$i]
            $frameGroups += [PSCustomObject]@{
                Main       = $mc
                LabelSet   = [System.Collections.Generic.HashSet[int]]::new([int[]]@($mc.Label))
                MinX       = $mc.MinX
                MaxX       = $mc.MaxX
                MinY       = $mc.MinY
                MaxY       = $mc.MaxY
            }
        }

        $sparkComps = @($components | Where-Object { $_.Count -ge $SparkMinPixels -and $_.Count -lt $MainMinPixels })
        foreach ($sc in $sparkComps) {
            $bestIdx = -1
            $bestDist = [double]::MaxValue
            for ($i = 0; $i -lt $frameGroups.Count; $i++) {
                $mc = $frameGroups[$i].Main
                $dx = 0
                if ($sc.MaxX -lt $mc.MinX) { $dx = $mc.MinX - $sc.MaxX }
                elseif ($sc.MinX -gt $mc.MaxX) { $dx = $sc.MinX - $mc.MaxX }
                $dy = 0
                if ($sc.MaxY -lt $mc.MinY) { $dy = $mc.MinY - $sc.MaxY }
                elseif ($sc.MinY -gt $mc.MaxY) { $dy = $sc.MinY - $mc.MaxY }
                $dist = [Math]::Sqrt(($dx * $dx) + ($dy * $dy))
                if ($dist -lt $bestDist) {
                    $bestDist = $dist
                    $bestIdx = $i
                }
            }
            if ($bestIdx -ge 0 -and $bestDist -le $SparkMaxDist) {
                $grp = $frameGroups[$bestIdx]
                [void]$grp.LabelSet.Add($sc.Label)
                if ($sc.MinX -lt $grp.MinX) { $grp.MinX = $sc.MinX }
                if ($sc.MaxX -gt $grp.MaxX) { $grp.MaxX = $sc.MaxX }
                if ($sc.MinY -lt $grp.MinY) { $grp.MinY = $sc.MinY }
                if ($sc.MaxY -gt $grp.MaxY) { $grp.MaxY = $sc.MaxY }
            }
        }

        $limit = $frameGroups.Count
        if ($MaxFrames -gt 0 -and $MaxFrames -lt $limit) {
            $limit = $MaxFrames
        }

        $outputFiles = [System.Collections.Generic.List[string]]::new()
        for ($i = 0; $i -lt $limit; $i++) {
            $grp = $frameGroups[$i]
            $cropW = $grp.MaxX - $grp.MinX + 1
            $cropH = $grp.MaxY - $grp.MinY + 1
            $outW = $cropW + ($Padding * 2)
            $outH = $cropH + ($Padding * 2)

            $outBmp = [System.Drawing.Bitmap]::new($outW, $outH, $pixelFormat)
            try {
                $outRect = [System.Drawing.Rectangle]::new(0, 0, $outW, $outH)
                $outData = $outBmp.LockBits($outRect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $pixelFormat)
                try {
                    $outStride = $outData.Stride
                    $outBytes = New-Object 'byte[]' ($outStride * $outH)
                    for ($row = 0; $row -lt $cropH; $row++) {
                        $srcY = $grp.MinY + $row
                        $srcRowBase = $srcY * $stride
                        $lblRowBase = $srcY * $w
                        $dstRowBase = ($Padding + $row) * $outStride
                        for ($col = 0; $col -lt $cropW; $col++) {
                            $srcX = $grp.MinX + $col
                            $lbl = $labels[$lblRowBase + $srcX]
                            if ($lbl -ne 0 -and $grp.LabelSet.Contains($lbl)) {
                                $sOff = $srcRowBase + ($srcX * 4)
                                $dOff = $dstRowBase + (($Padding + $col) * 4)
                                $outBytes[$dOff]     = $bytes[$sOff]
                                $outBytes[$dOff + 1] = $bytes[$sOff + 1]
                                $outBytes[$dOff + 2] = $bytes[$sOff + 2]
                                $outBytes[$dOff + 3] = $bytes[$sOff + 3]
                            }
                        }
                    }
                    [System.Runtime.InteropServices.Marshal]::Copy($outBytes, 0, $outData.Scan0, $outBytes.Length)
                }
                finally {
                    $outBmp.UnlockBits($outData)
                }

                $fileName = "${Prefix}_${i}.png"
                $filePath = Join-Path $OutDir $fileName
                $outBmp.Save($filePath, [System.Drawing.Imaging.ImageFormat]::Png)
                $outputFiles.Add($fileName)
            }
            finally {
                $outBmp.Dispose()
            }
        }

        return @($outputFiles)
    }
    finally {
        $workBmp.Dispose()
    }
}

if ([string]::IsNullOrWhiteSpace($OutDir)) {
    throw 'OutDir must not be empty.'
}
if ([string]::IsNullOrWhiteSpace($IdleSpritePath)) {
    throw 'IdleSpritePath must not be empty.'
}

$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
$IdleSpritePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($IdleSpritePath)

if (-not (Test-Path -LiteralPath $OutDir)) {
    New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
}
$idleSpriteDir = Split-Path -Parent $IdleSpritePath
if ($idleSpriteDir -and -not (Test-Path -LiteralPath $idleSpriteDir)) {
    New-Item -ItemType Directory -Path $idleSpriteDir -Force | Out-Null
}

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("suisei-anim-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tempDir -Force | Out-Null

try {
    # 1. HoloCure Chibi Animated GIFs
    $chibiGifs = @(
        @{ File = 'chibi_default_idle.gif'; Url = 'https://static.wikia.nocookie.net/holocure/images/9/9d/Hoshimachi_Suisei_IdleAnim.gif/revision/latest?format=original' },
        @{ File = 'chibi_default_run.gif';  Url = 'https://static.wikia.nocookie.net/holocure/images/2/24/Hoshimachi_Suisei_RunAnim.gif/revision/latest?format=original' },
        @{ File = 'chibi_o1_idle.gif';      Url = 'https://static.wikia.nocookie.net/holocure/images/d/da/Hoshimachi_Suisei_O1_IdleAnim.gif/revision/latest?format=original' },
        @{ File = 'chibi_o1_run.gif';       Url = 'https://static.wikia.nocookie.net/holocure/images/a/ab/Hoshimachi_Suisei_O1_RunAnim.gif/revision/latest?format=original' },
        @{ File = 'chibi_o2_idle.gif';      Url = 'https://static.wikia.nocookie.net/holocure/images/9/92/Hoshimachi_Suisei_O2_IdleAnim.gif/revision/latest?format=original' },
        @{ File = 'chibi_o2_run.gif';       Url = 'https://static.wikia.nocookie.net/holocure/images/3/3c/Hoshimachi_Suisei_O2_RunAnim.gif/revision/latest?format=original' }
    )

    Write-Host 'Downloading HoloCure Chibi GIFs...'
    foreach ($gif in $chibiGifs) {
        $dest = Join-Path $OutDir $gif.File
        Invoke-CurlDownload -Url $gif.Url -DestPath $dest -Referer 'https://holocure.fandom.com/' -Accept 'image/gif,image/png,*/*'
        Assert-GifHeader -Path $dest
    }

    # 1b. 7TV Chibi Suisei Animated GIFs
    $sevenTvGifs = @(
        @{ File = 'chibi_dance.gif';  Id = '01G6RF2DGR000C5DHX3RQKTM1C' }, # SuiDance
        @{ File = 'chibi_pls.gif';    Id = '01M4YWWAZYY2EREHRZKQF14359' }, # suiPls
        @{ File = 'chibi_bounce.gif'; Id = '01FSG4A15R0001Z3WXBKV36FK5' }, # SuiBounce
        @{ File = 'chibi_chop.gif';   Id = '01GZGNBRQR000AV6PHYMKWYX43' }, # suiChop
        @{ File = 'chibi_jam.gif';    Id = '01GGQ572WG0009T7VBR63NKMDJ' }, # suiJAM
        @{ File = 'chibi_vibe.gif';   Id = '01GYV2T4Q0000EW6AGPE8ZJ61P' }, # SuiVibe
        @{ File = 'chibi_yay.gif';    Id = '01G4H7VRB0000487MWX9F941DQ' }, # suiWavyYay
        @{ File = 'chibi_pat.gif';    Id = '01FJGFGHKG0005ZW4QCZF2KH4M' }  # suiseiPat
    )

    Write-Host 'Downloading 7TV Chibi Suisei GIFs...'
    foreach ($gif in $sevenTvGifs) {
        $dest = Join-Path $OutDir $gif.File
        $url = "https://cdn.7tv.app/emote/$($gif.Id)/2x.gif"
        Invoke-CurlDownload -Url $url -DestPath $dest -Accept 'image/gif,*/*'
        Assert-GifHeader -Path $dest
    }

    # 2. Mizuumi Idol Showdown single poses (trimmed with 2px border)
    $singlePoses = @(
        @{ File = 'is_wink.png';         Url = 'https://mizuumi.wiki/images/c/ce/IS_Suisei_LM.png' },
        @{ File = 'is_sing_calm.png';    Url = 'https://mizuumi.wiki/images/1/11/IS_Suisei_22S.png' },
        @{ File = 'is_mic_offer.png';    Url = 'https://mizuumi.wiki/images/6/63/IS_Suisei_5L.png' },
        @{ File = 'is_mic_fan.png';      Url = 'https://mizuumi.wiki/images/f/f0/IS_Suisei_22H.png' },
        @{ File = 'is_axe_shoulder.png'; Url = 'https://mizuumi.wiki/images/f/fd/IS_Suisei_236S_install.png' },
        @{ File = 'is_axe_dash.png';     Url = 'https://mizuumi.wiki/images/2/2b/IS_Suisei_236S_ground.png' },
        @{ File = 'is_axe_cleave.png';   Url = 'https://mizuumi.wiki/images/a/a9/IS_Suisei_236H.png' },
        @{ File = 'is_axe_air.png';      Url = 'https://mizuumi.wiki/images/f/fb/IS_Suisei_jS.png' },
        @{ File = 'is_lounge.png';       Url = 'https://mizuumi.wiki/images/c/ca/IS_Suisei_3M.png' },
        @{ File = 'is_backdash.png';     Url = 'https://mizuumi.wiki/images/1/16/Suisei_Backdash.png' },
        @{ File = 'chibi_plush.png';     Url = 'https://mizuumi.wiki/images/7/7b/Suisei_Plush.png' },
        @{ File = 'is_finger_wink.png';  Url = 'https://mizuumi.wiki/images/a/a3/IS_Suisei_2M.png' },
        @{ File = 'is_axe_sweep.png';    Url = 'https://mizuumi.wiki/images/1/17/IS_Suisei_3H.png' },
        @{ File = 'is_axe_up.png';       Url = 'https://mizuumi.wiki/images/e/e8/IS_Suisei_2H.png' },
        @{ File = 'is_dagger_kneel.png'; Url = 'https://mizuumi.wiki/images/d/d1/IS_Suisei_2L.png' },
        @{ File = 'is_axe_spin.png';     Url = 'https://mizuumi.wiki/images/c/cd/IS_Suisei_236M.png' },
        @{ File = 'is_jump_kick.png';    Url = 'https://mizuumi.wiki/images/8/8d/IS_Suisei_jL.png' },
        @{ File = 'is_star_kick.png';    Url = 'https://mizuumi.wiki/images/5/57/IS_Suisei_MH.png' }
    )

    Write-Host 'Downloading & trimming Mizuumi single poses...'
    foreach ($pose in $singlePoses) {
        $rawPath = Join-Path $tempDir $pose.File
        Invoke-CurlDownload -Url $pose.Url -DestPath $rawPath
        Assert-PngHeader -Path $rawPath
        $bmp = [System.Drawing.Bitmap]::new($rawPath)
        try {
            Save-TrimmedBitmap -SourceBmp $bmp -OutPath (Join-Path $OutDir $pose.File) -Padding 2
        }
        finally {
            $bmp.Dispose()
        }
    }

    # 3. Base idle sprite (from $IdleSpritePath, or seeded from is_wink.png on fresh clone)
    $idleDest = Join-Path $OutDir 'is_idle.png'
    if (Test-Path -LiteralPath $IdleSpritePath) {
        if (-not [string]::Equals($IdleSpritePath, $idleDest, [System.StringComparison]::OrdinalIgnoreCase)) {
            Copy-Item -LiteralPath $IdleSpritePath -Destination $idleDest -Force
        }
    }
    else {
        $winkPath = Join-Path $OutDir 'is_wink.png'
        if (-not (Test-Path -LiteralPath $winkPath)) {
            throw "Seed idle sprite not found: $winkPath"
        }
        Copy-Item -LiteralPath $winkPath -Destination $IdleSpritePath -Force
        Copy-Item -LiteralPath $winkPath -Destination $idleDest -Force
        Write-Host "Seeded default idle sprite from is_wink.png: $IdleSpritePath"
    }
    Assert-PngHeader -Path $IdleSpritePath
    Assert-PngHeader -Path $idleDest

    # 4. Mizuumi multi-frame sprite strips
    $strips = @(
        @{ Id = 'is_axe_combo';  Url = 'https://mizuumi.wiki/images/8/87/IS_Suisei_5H.png';  MaxFrames = 0 },
        @{ Id = 'is_mic_whirl';  Url = 'https://mizuumi.wiki/images/7/72/IS_Suisei_22L.png'; MaxFrames = 0 },
        @{ Id = 'is_mic_drop';   Url = 'https://mizuumi.wiki/images/6/68/IS_Suisei_22M.png'; MaxFrames = 0 },
        @{ Id = 'is_comet_kick'; Url = 'https://mizuumi.wiki/images/9/95/IS_Suisei_6H.png';  MaxFrames = 2 }
    )

    Write-Host 'Downloading & splitting Mizuumi sprite strips...'
    $stripFrames = @{}
    foreach ($strip in $strips) {
        $rawPath = Join-Path $tempDir "$($strip.Id)_strip.png"
        Invoke-CurlDownload -Url $strip.Url -DestPath $rawPath
        Assert-PngHeader -Path $rawPath
        $files = Split-SpriteStrip -StripPath $rawPath -OutDir $OutDir -Prefix $strip.Id -MaxFrames $strip.MaxFrames -Padding 2
        $stripFrames[$strip.Id] = $files
        Write-Host ("  {0}: {1} frames ({2})" -f $strip.Id, $files.Count, ($files -join ', '))
    }

    # 5. Build and validate manifest.json
    $clips = @(
        [ordered]@{ id = 'is_idle';            style = 'full';  moods = @('idle');                             emotions = @('calm', 'curious');               type = 'frames'; files = @('is_idle.png');                   frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_wink';            style = 'full';  moods = @('idle', 'ready', 'needs_input');     emotions = @('curious', 'pleading', 'celebrate'); type = 'frames'; files = @('is_wink.png');                   frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_sing_calm';       style = 'full';  moods = @('idle', 'background');               emotions = @('reading', 'thinking', 'calm');     type = 'frames'; files = @('is_sing_calm.png');              frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_mic_offer';       style = 'full';  moods = @('needs_input');                      emotions = @('pleading');                      type = 'frames'; files = @('is_mic_offer.png');              frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_mic_fan';         style = 'full';  moods = @('ready');                            emotions = @('celebrate');                     type = 'frames'; files = @('is_mic_fan.png');                frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_mic_whirl';       style = 'full';  moods = @('ready', 'working');                 emotions = @('celebrate', 'thinking');         type = 'frames'; files = @($stripFrames['is_mic_whirl']);  frameMs = 320; targetHeight = 135 },
        [ordered]@{ id = 'is_mic_drop';        style = 'full';  moods = @('ready', 'idle');                    emotions = @('celebrate');                     type = 'frames'; files = @($stripFrames['is_mic_drop']);   frameMs = 300; targetHeight = 135 },
        [ordered]@{ id = 'is_finger_wink';     style = 'full';  moods = @('ready', 'idle');                    emotions = @('celebrate', 'curious');          type = 'frames'; files = @('is_finger_wink.png');            frameMs = 500; targetHeight = 115 },
        [ordered]@{ id = 'is_axe_shoulder';    style = 'full';  moods = @('working');                          emotions = @('coding');                        type = 'frames'; files = @('is_axe_shoulder.png');           frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_axe_dash';        style = 'full';  moods = @('working', 'walk');                  emotions = @('action', 'coding');              type = 'frames'; files = @('is_axe_dash.png');               frameMs = 500; targetHeight = 110 },
        [ordered]@{ id = 'is_axe_cleave';      style = 'full';  moods = @('working');                          emotions = @('action');                        type = 'frames'; files = @('is_axe_cleave.png');             frameMs = 500; targetHeight = 130 },
        [ordered]@{ id = 'is_axe_air';         style = 'full';  moods = @('ready', 'working');                 emotions = @('celebrate', 'action');           type = 'frames'; files = @('is_axe_air.png');                frameMs = 500; targetHeight = 135 },
        [ordered]@{ id = 'is_axe_combo';       style = 'full';  moods = @('working');                          emotions = @('action', 'coding');              type = 'frames'; files = @($stripFrames['is_axe_combo']);  frameMs = 260; targetHeight = 135 },
        [ordered]@{ id = 'is_axe_spin';        style = 'full';  moods = @('working');                          emotions = @('action');                        type = 'frames'; files = @('is_axe_spin.png');               frameMs = 500; targetHeight = 130 },
        [ordered]@{ id = 'is_axe_sweep';       style = 'full';  moods = @('working');                          emotions = @('action');                        type = 'frames'; files = @('is_axe_sweep.png');              frameMs = 500; targetHeight = 105 },
        [ordered]@{ id = 'is_axe_up';          style = 'full';  moods = @('working');                          emotions = @('action');                        type = 'frames'; files = @('is_axe_up.png');                 frameMs = 500; targetHeight = 140 },
        [ordered]@{ id = 'is_dagger_kneel';    style = 'full';  moods = @('working', 'idle');                  emotions = @('coding', 'curious');             type = 'frames'; files = @('is_dagger_kneel.png');           frameMs = 500; targetHeight = 110 },
        [ordered]@{ id = 'is_comet_kick';      style = 'full';  moods = @('working', 'walk');                  emotions = @('action');                        type = 'frames'; files = @($stripFrames['is_comet_kick']); frameMs = 280; targetHeight = 130 },
        [ordered]@{ id = 'is_jump_kick';       style = 'full';  moods = @('working', 'walk');                  emotions = @('action');                        type = 'frames'; files = @('is_jump_kick.png');              frameMs = 500; targetHeight = 125 },
        [ordered]@{ id = 'is_star_kick';       style = 'full';  moods = @('working', 'ready');                 emotions = @('action', 'celebrate');           type = 'frames'; files = @('is_star_kick.png');              frameMs = 500; targetHeight = 125 },
        [ordered]@{ id = 'is_lounge';          style = 'full';  moods = @('sleeping', 'background');           emotions = @('sleepy', 'calm');                type = 'frames'; files = @('is_lounge.png');                 frameMs = 500; targetHeight = 70  },
        [ordered]@{ id = 'is_backdash';        style = 'full';  moods = @('blocked');                          emotions = @('shocked');                       type = 'frames'; files = @('is_backdash.png');               frameMs = 500; targetHeight = 115 },
        [ordered]@{ id = 'chibi_default_idle'; style = 'chibi'; moods = @('idle', 'background', 'needs_input'); emotions = @('curious', 'calm');              type = 'gif';    files = @('chibi_default_idle.gif');        frameMs = 180; targetHeight = 86  },
        [ordered]@{ id = 'chibi_default_run';  style = 'chibi'; moods = @('walk', 'working', 'ready');         emotions = @('coding', 'action', 'celebrate');   type = 'gif';    files = @('chibi_default_run.gif');         frameMs = 120; targetHeight = 86  },
        [ordered]@{ id = 'chibi_o1_idle';      style = 'chibi'; moods = @('idle', 'background');               emotions = @('reading', 'thinking', 'calm');     type = 'gif';    files = @('chibi_o1_idle.gif');             frameMs = 180; targetHeight = 84  },
        [ordered]@{ id = 'chibi_o1_run';       style = 'chibi'; moods = @('walk', 'working', 'ready');         emotions = @('action', 'coding');              type = 'gif';    files = @('chibi_o1_run.gif');              frameMs = 120; targetHeight = 84  },
        [ordered]@{ id = 'chibi_o2_idle';      style = 'chibi'; moods = @('idle', 'sleeping', 'background');   emotions = @('thinking', 'sleepy');            type = 'gif';    files = @('chibi_o2_idle.gif');             frameMs = 180; targetHeight = 82  },
        [ordered]@{ id = 'chibi_o2_run';       style = 'chibi'; moods = @('walk', 'working');                  emotions = @('coding', 'action');              type = 'gif';    files = @('chibi_o2_run.gif');              frameMs = 120; targetHeight = 82  },
        [ordered]@{ id = 'chibi_plush';        style = 'chibi'; moods = @('sleeping', 'background', 'blocked'); emotions = @('sleepy', 'shocked', 'calm');    type = 'frames'; files = @('chibi_plush.png');               frameMs = 500; targetHeight = 68  },
        [ordered]@{ id = 'chibi_dance';        style = 'chibi'; moods = @('ready', 'working');                 emotions = @('celebrate', 'coding');           type = 'gif';    files = @('chibi_dance.gif');               frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_pls';          style = 'chibi'; moods = @('needs_input', 'blocked');           emotions = @('pleading', 'shocked');           type = 'gif';    files = @('chibi_pls.gif');                 frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_bounce';       style = 'chibi'; moods = @('idle', 'ready');                    emotions = @('curious', 'celebrate');          type = 'gif';    files = @('chibi_bounce.gif');              frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_chop';         style = 'chibi'; moods = @('working', 'ready');                 emotions = @('coding', 'action');              type = 'gif';    files = @('chibi_chop.gif');                frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_jam';          style = 'chibi'; moods = @('working', 'background', 'idle');    emotions = @('coding', 'thinking');            type = 'gif';    files = @('chibi_jam.gif');                 frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_vibe';         style = 'chibi'; moods = @('idle', 'background', 'working');    emotions = @('reading', 'thinking', 'calm');     type = 'gif';    files = @('chibi_vibe.gif');                frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_yay';          style = 'chibi'; moods = @('ready');                            emotions = @('celebrate');                     type = 'gif';    files = @('chibi_yay.gif');                 frameMs = 90;  targetHeight = 84  },
        [ordered]@{ id = 'chibi_pat';          style = 'chibi'; moods = @('idle', 'sleeping', 'background');   emotions = @('sleepy', 'calm');                type = 'gif';    files = @('chibi_pat.gif');                 frameMs = 90;  targetHeight = 82  }
    )

    foreach ($clip in $clips) {
        if ($clip.files.Count -eq 0) {
            throw "Clip '$($clip.id)' has no files."
        }
        foreach ($f in $clip.files) {
            $fp = Join-Path $OutDir $f
            if (-not (Test-Path -LiteralPath $fp)) {
                throw "Missing clip file '$fp' for clip '$($clip.id)'"
            }
            if ((Get-Item -LiteralPath $fp).Length -le 0) {
                throw "Empty clip file '$fp' for clip '$($clip.id)'"
            }
        }
    }

    $manifest = [ordered]@{ clips = $clips }
    $manifestPath = Join-Path $OutDir 'manifest.json'
    $json = $manifest | ConvertTo-Json -Depth 5
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($manifestPath, $json, $utf8NoBom)

    Write-Host "Animation pack ready: $manifestPath ($($clips.Count) clips)"
}
finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
