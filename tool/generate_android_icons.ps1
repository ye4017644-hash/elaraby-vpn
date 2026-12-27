Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName System.Drawing

function New-RoundedRectPath {
    param(
        [float]$X,
        [float]$Y,
        [float]$Width,
        [float]$Height,
        [float]$Radius
    )
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = $Radius * 2.0
    $path.AddArc($X, $Y, $d, $d, 180, 90)
    $path.AddArc($X + $Width - $d, $Y, $d, $d, 270, 90)
    $path.AddArc($X + $Width - $d, $Y + $Height - $d, $d, $d, 0, 90)
    $path.AddArc($X, $Y + $Height - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

function New-RegularPolygonPoints {
    param(
        [float]$CenterX,
        [float]$CenterY,
        [float]$Radius,
        [int]$Sides,
        [double]$RotationRadians
    )
    $points = New-Object 'System.Drawing.PointF[]' $Sides
    for ($i = 0; $i -lt $Sides; $i++) {
        $angle = $RotationRadians + (2.0 * [Math]::PI * $i / $Sides)
        $px = [float]($CenterX + $Radius * [Math]::Cos($angle))
        $py = [float]($CenterY + $Radius * [Math]::Sin($angle))
        $points[$i] = New-Object System.Drawing.PointF($px, $py)
    }
    return ,$points
}

function New-EightPointStarPoints {
    param(
        [float]$CenterX,
        [float]$CenterY,
        [float]$OuterRadius
    )
    # Exact boundary of two overlapping squares rotated by 45 degrees.
    $innerRadius = [float]($OuterRadius * [Math]::Sqrt(2.0 - [Math]::Sqrt(2.0)))
    $points = New-Object 'System.Drawing.PointF[]' 16
    for ($i = 0; $i -lt 16; $i++) {
        $angle = $i * ([Math]::PI / 8.0)
        $r = if (($i % 2) -eq 0) { $OuterRadius } else { $innerRadius }
        $px = [float]($CenterX + $r * [Math]::Cos($angle))
        $py = [float]($CenterY + $r * [Math]::Sin($angle))
        $points[$i] = New-Object System.Drawing.PointF($px, $py)
    }
    return ,$points
}

function New-ElarabyIconPng {
    param(
        [int]$Size,
        [string]$OutputPath
    )

    $bmp = New-Object System.Drawing.Bitmap($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.Clear([System.Drawing.Color]::Transparent)

        $pad = [float]($Size * 0.04)
        $tileSize = [float]($Size - ($pad * 2.0))
        $cornerRadius = [float]($tileSize * 0.22)
        $cx = [float]($Size / 2.0)
        $cy = [float]($Size / 2.0)

        # Rounded dark navy tile matching ElarabyTheme.dark()
        $tilePath = New-RoundedRectPath -X $pad -Y $pad -Width $tileSize -Height $tileSize -Radius $cornerRadius
        $bgRect = New-Object System.Drawing.RectangleF($pad, $pad, $tileSize, $tileSize)
        $bgBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $bgRect,
            [System.Drawing.Color]::FromArgb(255, 15, 23, 42),
            [System.Drawing.Color]::FromArgb(255, 11, 17, 32),
            45.0
        )
        try {
            $g.FillPath($bgBrush, $tilePath)
        } finally {
            $bgBrush.Dispose()
        }

        # Subtle radial neon blue glow clipped inside the tile
        $savedClip = $g.Clip
        $g.SetClip($tilePath)
        $glowPath = New-Object System.Drawing.Drawing2D.GraphicsPath
        $glowRadius = [float]($tileSize * 0.48)
        $glowPath.AddEllipse($cx - $glowRadius, $cy - $glowRadius, $glowRadius * 2.0, $glowRadius * 2.0)
        $glowBrush = New-Object System.Drawing.Drawing2D.PathGradientBrush($glowPath)
        try {
            $glowBrush.CenterColor = [System.Drawing.Color]::FromArgb(72, 37, 99, 235)
            $glowBrush.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 37, 99, 235))
            $g.FillPath($glowBrush, $glowPath)
        } finally {
            $glowBrush.Dispose()
            $glowPath.Dispose()
            $g.Clip = $savedClip
        }

        # 8-pointed geometric star
        $outerRadius = [float]($tileSize * 0.37)
        $starPoints = New-EightPointStarPoints -CenterX $cx -CenterY $cy -OuterRadius $outerRadius
        $starRect = New-Object System.Drawing.RectangleF(
            ($cx - $outerRadius),
            ($cy - $outerRadius),
            ($outerRadius * 2.0),
            ($outerRadius * 2.0)
        )
        $starBrush = New-Object System.Drawing.Drawing2D.LinearGradientBrush(
            $starRect,
            [System.Drawing.Color]::FromArgb(255, 56, 189, 248),
            [System.Drawing.Color]::FromArgb(255, 37, 99, 235),
            45.0
        )
        $starPen = New-Object System.Drawing.Pen(
            [System.Drawing.Color]::FromArgb(180, 56, 189, 248),
            [float][Math]::Max(1.0, $Size * 0.022)
        )
        $starPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        try {
            $g.FillPolygon($starBrush, $starPoints)
            $g.DrawPolygon($starPen, $starPoints)
        } finally {
            $starBrush.Dispose()
            $starPen.Dispose()
        }

        # Inner dark octagon cutout
        $innerPoints = New-RegularPolygonPoints -CenterX $cx -CenterY $cy -Radius ($outerRadius * 0.52) -Sides 8 -RotationRadians ([Math]::PI / 8.0)
        $innerBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(230, 11, 17, 32))
        $innerPen = New-Object System.Drawing.Pen(
            [System.Drawing.Color]::FromArgb(150, 56, 189, 248),
            [float][Math]::Max(0.8, $Size * 0.016)
        )
        $innerPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
        try {
            $g.FillPolygon($innerBrush, $innerPoints)
            $g.DrawPolygon($innerPen, $innerPoints)
        } finally {
            $innerBrush.Dispose()
            $innerPen.Dispose()
        }

        # Center diamond node
        $corePoints = New-RegularPolygonPoints -CenterX $cx -CenterY $cy -Radius ($outerRadius * 0.21) -Sides 4 -RotationRadians 0.0
        $coreBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 224, 242, 254))
        try {
            $g.FillPolygon($coreBrush, $corePoints)
        } finally {
            $coreBrush.Dispose()
        }

        $tilePath.Dispose()

        $dir = Split-Path -Parent $OutputPath
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Force -Path $dir | Out-Null
        }
        $bmp.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $g.Dispose()
        $bmp.Dispose()
    }
}

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$resRoot = Join-Path $repoRoot 'app\android\app\src\main\res'

$targets = @(
    @{ Folder = 'mipmap-mdpi';    Size = 48  },
    @{ Folder = 'mipmap-hdpi';    Size = 72  },
    @{ Folder = 'mipmap-xhdpi';   Size = 96  },
    @{ Folder = 'mipmap-xxhdpi';  Size = 144 },
    @{ Folder = 'mipmap-xxxhdpi'; Size = 192 }
)

foreach ($target in $targets) {
    $outFile = Join-Path (Join-Path $resRoot $target.Folder) 'ic_launcher.png'
    New-ElarabyIconPng -Size $target.Size -OutputPath $outFile
    Write-Host "Generated $outFile ($($target.Size)x$($target.Size))"
}