param(
    [Parameter(Mandatory = $false)][string]$SourcePath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\custom-source.png'),
    [string]$OutPath = (Join-Path (Split-Path -Parent $PSScriptRoot) 'assets\suisei-sprite.png')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($SourcePath)) {
    throw 'SourcePath must not be empty.'
}
if ([string]::IsNullOrWhiteSpace($OutPath)) {
    throw 'OutPath must not be empty.'
}

$SourcePath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SourcePath)
$OutPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutPath)

if (-not (Test-Path -LiteralPath $SourcePath)) {
    throw "Source sprite not found: $SourcePath"
}

Add-Type -AssemblyName System.Drawing

$srcRaw = $null
$workBmp = $null
$outBmp = $null

try {
    $srcRaw = [System.Drawing.Bitmap]::new($SourcePath)
    $width = $srcRaw.Width
    $height = $srcRaw.Height

    $rect = [System.Drawing.Rectangle]::new(0, 0, $width, $height)
    $pixelFormat = [System.Drawing.Imaging.PixelFormat]::Format32bppArgb
    $workBmp = $srcRaw.Clone($rect, $pixelFormat)
    $srcRaw.Dispose()
    $srcRaw = $null

    $bmpData = $workBmp.LockBits($rect, [System.Drawing.Imaging.ImageLockMode]::ReadWrite, $pixelFormat)
    try {
        $stride = $bmpData.Stride
        $byteCount = $stride * $height
        $pixels = New-Object 'byte[]' $byteCount
        [System.Runtime.InteropServices.Marshal]::Copy($bmpData.Scan0, $pixels, 0, $byteCount)

        # Sample top-left background color (BGRA layout in Format32bppArgb)
        $bgB = [int]$pixels[0]
        $bgG = [int]$pixels[1]
        $bgR = [int]$pixels[2]

        # 1. Clear bottom-right IDOL SHOWDOWN watermark region (x >= 380 && y >= 565; shoe ends at x=379, y=547; watermark starts at x=384, y=576)
        $wmStartY = [Math]::Min(565, $height)
        $wmStartX = [Math]::Min(380, $width)
        for ($y = $wmStartY; $y -lt $height; $y++) {
            $rowBase = $y * $stride
            for ($x = $wmStartX; $x -lt $width; $x++) {
                $off = $rowBase + ($x * 4)
                $pixels[$off] = 0
                $pixels[$off + 1] = 0
                $pixels[$off + 2] = 0
                $pixels[$off + 3] = 0
            }
        }

        # 2. BFS flood-fill from all 4 borders using Manhattan color distance <= 55
        $totalPixels = $width * $height
        $visited = New-Object 'bool[]' $totalPixels
        $queue = New-Object 'int[]' $totalPixels
        $head = 0
        $tail = 0

        for ($x = 0; $x -lt $width; $x++) {
            # Top border (y = 0)
            $idxTop = $x
            if (-not $visited[$idxTop]) {
                $off = $x * 4
                $a = [int]$pixels[$off + 3]
                $dist = [Math]::Abs([int]$pixels[$off + 2] - $bgR) + [Math]::Abs([int]$pixels[$off + 1] - $bgG) + [Math]::Abs([int]$pixels[$off] - $bgB)
                if ($a -eq 0 -or $dist -le 55) {
                    $visited[$idxTop] = $true
                    $queue[$tail] = $idxTop
                    $tail++
                }
            }
            # Bottom border (y = height - 1)
            $botY = $height - 1
            $idxBot = ($botY * $width) + $x
            if (-not $visited[$idxBot]) {
                $off = ($botY * $stride) + ($x * 4)
                $a = [int]$pixels[$off + 3]
                $dist = [Math]::Abs([int]$pixels[$off + 2] - $bgR) + [Math]::Abs([int]$pixels[$off + 1] - $bgG) + [Math]::Abs([int]$pixels[$off] - $bgB)
                if ($a -eq 0 -or $dist -le 55) {
                    $visited[$idxBot] = $true
                    $queue[$tail] = $idxBot
                    $tail++
                }
            }
        }

        for ($y = 1; $y -lt ($height - 1); $y++) {
            # Left border (x = 0)
            $idxLeft = $y * $width
            if (-not $visited[$idxLeft]) {
                $off = $y * $stride
                $a = [int]$pixels[$off + 3]
                $dist = [Math]::Abs([int]$pixels[$off + 2] - $bgR) + [Math]::Abs([int]$pixels[$off + 1] - $bgG) + [Math]::Abs([int]$pixels[$off] - $bgB)
                if ($a -eq 0 -or $dist -le 55) {
                    $visited[$idxLeft] = $true
                    $queue[$tail] = $idxLeft
                    $tail++
                }
            }
            # Right border (x = width - 1)
            $rightX = $width - 1
            $idxRight = ($y * $width) + $rightX
            if (-not $visited[$idxRight]) {
                $off = ($y * $stride) + ($rightX * 4)
                $a = [int]$pixels[$off + 3]
                $dist = [Math]::Abs([int]$pixels[$off + 2] - $bgR) + [Math]::Abs([int]$pixels[$off + 1] - $bgG) + [Math]::Abs([int]$pixels[$off] - $bgB)
                if ($a -eq 0 -or $dist -le 55) {
                    $visited[$idxRight] = $true
                    $queue[$tail] = $idxRight
                    $tail++
                }
            }
        }

        while ($head -lt $tail) {
            $cur = $queue[$head]
            $head++
            $cx = $cur % $width
            $cy = [int][Math]::Floor($cur / $width)
            $cOff = ($cy * $stride) + ($cx * 4)
            $pixels[$cOff] = 0
            $pixels[$cOff + 1] = 0
            $pixels[$cOff + 2] = 0
            $pixels[$cOff + 3] = 0

            if ($cx -gt 0) {
                $nIdx = $cur - 1
                if (-not $visited[$nIdx]) {
                    $nOff = $cOff - 4
                    $a = [int]$pixels[$nOff + 3]
                    if ($a -eq 0 -or ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 55) {
                        $visited[$nIdx] = $true
                        $queue[$tail] = $nIdx
                        $tail++
                    }
                }
            }
            if ($cx -lt ($width - 1)) {
                $nIdx = $cur + 1
                if (-not $visited[$nIdx]) {
                    $nOff = $cOff + 4
                    $a = [int]$pixels[$nOff + 3]
                    if ($a -eq 0 -or ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 55) {
                        $visited[$nIdx] = $true
                        $queue[$tail] = $nIdx
                        $tail++
                    }
                }
            }
            if ($cy -gt 0) {
                $nIdx = $cur - $width
                if (-not $visited[$nIdx]) {
                    $nOff = $cOff - $stride
                    $a = [int]$pixels[$nOff + 3]
                    if ($a -eq 0 -or ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 55) {
                        $visited[$nIdx] = $true
                        $queue[$tail] = $nIdx
                        $tail++
                    }
                }
            }
            if ($cy -lt ($height - 1)) {
                $nIdx = $cur + $width
                if (-not $visited[$nIdx]) {
                    $nOff = $cOff + $stride
                    $a = [int]$pixels[$nOff + 3]
                    if ($a -eq 0 -or ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 55) {
                        $visited[$nIdx] = $true
                        $queue[$tail] = $nIdx
                        $tail++
                    }
                }
            }
        }

        # 3. Flood-fill enclosed background pockets (>= 20 pixels, Manhattan distance <= 24)
        $pocketVisited = New-Object 'bool[]' $totalPixels
        for ($y = 0; $y -lt $height; $y++) {
            $rowBase = $y * $stride
            $idxBase = $y * $width
            for ($x = 0; $x -lt $width; $x++) {
                $idx = $idxBase + $x
                if ($pocketVisited[$idx]) { continue }
                $off = $rowBase + ($x * 4)
                if ([int]$pixels[$off + 3] -eq 0) {
                    $pocketVisited[$idx] = $true
                    continue
                }
                $dist = [Math]::Abs([int]$pixels[$off + 2] - $bgR) + [Math]::Abs([int]$pixels[$off + 1] - $bgG) + [Math]::Abs([int]$pixels[$off] - $bgB)
                if ($dist -gt 24) {
                    $pocketVisited[$idx] = $true
                    continue
                }

                $pocketVisited[$idx] = $true
                $head = 0
                $tail = 1
                $queue[0] = $idx

                while ($head -lt $tail) {
                    $cur = $queue[$head]
                    $head++
                    $cx = $cur % $width
                    $cy = [int][Math]::Floor($cur / $width)
                    $cOff = ($cy * $stride) + ($cx * 4)

                    if ($cx -gt 0) {
                        $nIdx = $cur - 1
                        if (-not $pocketVisited[$nIdx]) {
                            $nOff = $cOff - 4
                            if ([int]$pixels[$nOff + 3] -gt 0 -and ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 24) {
                                $pocketVisited[$nIdx] = $true
                                $queue[$tail] = $nIdx
                                $tail++
                            }
                        }
                    }
                    if ($cx -lt ($width - 1)) {
                        $nIdx = $cur + 1
                        if (-not $pocketVisited[$nIdx]) {
                            $nOff = $cOff + 4
                            if ([int]$pixels[$nOff + 3] -gt 0 -and ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 24) {
                                $pocketVisited[$nIdx] = $true
                                $queue[$tail] = $nIdx
                                $tail++
                            }
                        }
                    }
                    if ($cy -gt 0) {
                        $nIdx = $cur - $width
                        if (-not $pocketVisited[$nIdx]) {
                            $nOff = $cOff - $stride
                            if ([int]$pixels[$nOff + 3] -gt 0 -and ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 24) {
                                $pocketVisited[$nIdx] = $true
                                $queue[$tail] = $nIdx
                                $tail++
                            }
                        }
                    }
                    if ($cy -lt ($height - 1)) {
                        $nIdx = $cur + $width
                        if (-not $pocketVisited[$nIdx]) {
                            $nOff = $cOff + $stride
                            if ([int]$pixels[$nOff + 3] -gt 0 -and ([Math]::Abs([int]$pixels[$nOff + 2] - $bgR) + [Math]::Abs([int]$pixels[$nOff + 1] - $bgG) + [Math]::Abs([int]$pixels[$nOff] - $bgB)) -le 24) {
                                $pocketVisited[$nIdx] = $true
                                $queue[$tail] = $nIdx
                                $tail++
                            }
                        }
                    }
                }

                if ($tail -ge 20) {
                    for ($i = 0; $i -lt $tail; $i++) {
                        $pIdx = $queue[$i]
                        $px = $pIdx % $width
                        $py = [int][Math]::Floor($pIdx / $width)
                        $pOff = ($py * $stride) + ($px * 4)
                        $pixels[$pOff] = 0
                        $pixels[$pOff + 1] = 0
                        $pixels[$pOff + 2] = 0
                        $pixels[$pOff + 3] = 0
                    }
                }
            }
        }

        # 4. Find tight non-transparent bounding box
        $minX = $width
        $minY = $height
        $maxX = -1
        $maxY = -1

        for ($y = 0; $y -lt $height; $y++) {
            $rowBase = $y * $stride
            for ($x = 0; $x -lt $width; $x++) {
                $a = $pixels[$rowBase + ($x * 4) + 3]
                if ($a -gt 0) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                    if ($y -lt $minY) { $minY = $y }
                    if ($y -gt $maxY) { $maxY = $y }
                }
            }
        }

        if ($maxX -lt $minX -or $maxY -lt $minY) {
            throw "No opaque pixels remained after background removal."
        }

        $cropW = $maxX - $minX + 1
        $cropH = $maxY - $minY + 1
        $pad = 2
        $outW = $cropW + ($pad * 2)
        $outH = $cropH + ($pad * 2)

        $outBmp = [System.Drawing.Bitmap]::new($outW, $outH, $pixelFormat)
        $outRect = [System.Drawing.Rectangle]::new(0, 0, $outW, $outH)
        $outData = $outBmp.LockBits($outRect, [System.Drawing.Imaging.ImageLockMode]::WriteOnly, $pixelFormat)
        try {
            $outStride = $outData.Stride
            $outBytes = New-Object 'byte[]' ($outStride * $outH)
            $copyLen = $cropW * 4
            for ($row = 0; $row -lt $cropH; $row++) {
                $srcOffset = (($minY + $row) * $stride) + ($minX * 4)
                $dstOffset = (($pad + $row) * $outStride) + ($pad * 4)
                [System.Buffer]::BlockCopy($pixels, $srcOffset, $outBytes, $dstOffset, $copyLen)
            }
            [System.Runtime.InteropServices.Marshal]::Copy($outBytes, 0, $outData.Scan0, $outBytes.Length)
        }
        finally {
            $outBmp.UnlockBits($outData)
        }
    }
    finally {
        $workBmp.UnlockBits($bmpData)
    }

    $outDir = Split-Path -Parent $OutPath
    if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
        New-Item -ItemType Directory -Path $outDir -Force | Out-Null
    }
    $outBmp.Save($OutPath, [System.Drawing.Imaging.ImageFormat]::Png)
    Write-Output "Prepared sprite: $OutPath ($($outBmp.Width)x$($outBmp.Height), bbox=${minX},${minY}..${maxX},${maxY}, bg=${bgR},${bgG},${bgB})"
}
finally {
    if ($null -ne $outBmp) { $outBmp.Dispose() }
    if ($null -ne $workBmp) { $workBmp.Dispose() }
    if ($null -ne $srcRaw) { $srcRaw.Dispose() }
}
