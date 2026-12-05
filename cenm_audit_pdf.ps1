function Initialize-CenmAuditOcr {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $script:CenmOcrAwait = [System.WindowsRuntimeSystemExtensions].GetMethods() |
        Where-Object { $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
            $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' } |
        Select-Object -First 1
    $script:CenmOcrAction = [System.WindowsRuntimeSystemExtensions].GetMethods() |
        Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' } |
        Select-Object -First 1
    $ocrType = [Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
    $languageType = [Windows.Globalization.Language,Windows.Globalization,ContentType=WindowsRuntime]
    $script:CenmOcrEngine = $ocrType::TryCreateFromLanguage($languageType::new('vi-VN'))
    if (-not $script:CenmOcrEngine) { $script:CenmOcrEngine = $ocrType::TryCreateFromUserProfileLanguages() }
    if (-not $script:CenmOcrEngine) { throw 'Windows OCR has no installed recognition language.' }
}

function Wait-CenmAuditOcrOperation($Operation, [type]$ResultType) {
    $task = if ($ResultType) {
        $script:CenmOcrAwait.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    } else {
        $script:CenmOcrAction.Invoke($null, @($Operation))
    }
    $task.GetAwaiter().GetResult()
}

function ConvertTo-CenmAuditNumericBitmap($Bitmap,[bool]$AllowClippedTop) {
    if (-not ('CenmAuditOcrRaster' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'CenmAuditOcrRaster.cs') }
    $bitmapType = [Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
    $pixelFormat = [Windows.Graphics.Imaging.BitmapPixelFormat,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
    $output = $bitmapType::Convert($Bitmap,$pixelFormat::Bgra8)
    try {
        $size = [uint32]($output.PixelWidth * $output.PixelHeight * 4)
        $bufferType = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]
        $pixels = [byte[]]::new($size)
        $output.CopyToBuffer($bufferType::AsBuffer($pixels))
        $clean = [CenmAuditOcrRaster]::CleanNumericField($pixels,$output.PixelWidth,$output.PixelHeight,$AllowClippedTop)
        $output.CopyFromBuffer($bufferType::AsBuffer($clean))
        return $output
    } catch {
        $output.Dispose()
        throw
    }
}

function Get-CenmAuditPdfPageOcr {
    param($Document, [int]$Index,$Region,[double]$Zoom=1.6,[switch]$Clean)
    $page = $Document.GetPage($Index)
    $stream = [Windows.Storage.Streams.InMemoryRandomAccessStream,Windows.Storage.Streams,ContentType=WindowsRuntime]::new()
    try {
        $options = [Windows.Data.Pdf.PdfPageRenderOptions,Windows.Data.Pdf,ContentType=WindowsRuntime]::new()
        $limit = [Math]::Min(3200, [Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]::MaxImageDimension)
        $width = $page.Size.Width
        $height = $page.Size.Height
        $scale = $limit / [Math]::Max($width, $height)
        if ($Region) {
            $rect = $options.SourceRect
            $rect.X = $width * $Region.Left
            $rect.Y = $height * $Region.Top
            $rect.Width = $width * $Region.Width
            $rect.Height = $height * $Region.Height
            $options.SourceRect = $rect
            $width *= $Region.Width
            $height *= $Region.Height
            $scale = [Math]::Min($scale * $Zoom, $limit / [Math]::Max($width,$height))
        }
        $options.DestinationWidth = [uint32]($width * $scale)
        $options.DestinationHeight = [uint32]($height * $scale)
        $null = Wait-CenmAuditOcrOperation ($page.RenderToStreamAsync($stream, $options))
        $stream.Seek(0)
        $decoderType = [Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
        $bitmapType = [Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
        $resultType = [Windows.Media.Ocr.OcrResult,Windows.Foundation,ContentType=WindowsRuntime]
        $decoder = Wait-CenmAuditOcrOperation ($decoderType::CreateAsync($stream)) $decoderType
        $bitmap = Wait-CenmAuditOcrOperation ($decoder.GetSoftwareBitmapAsync()) $bitmapType
        try {
            $numeric = if ($Clean) { ConvertTo-CenmAuditNumericBitmap $bitmap ([bool]$Region.AllowClippedTop) }
            try {
                $image = if ($numeric) { $numeric } else { $bitmap }
                $result = Wait-CenmAuditOcrOperation ($script:CenmOcrEngine.RecognizeAsync($image)) $resultType
            } finally { if ($numeric) { $numeric.Dispose() } }
            [pscustomobject]@{ Text=$result.Text; Lines=$result.Lines; Width=$options.DestinationWidth; Height=$options.DestinationHeight }
        } finally { $bitmap.Dispose() }
    } finally {
        $stream.Dispose()
        $page.Dispose()
    }
}

function ConvertTo-CenmAuditOcrLabel([string]$Text) {
    [regex]::Replace($Text.Normalize([Text.NormalizationForm]::FormD), '\p{Mn}', '')
}

# Windows OCR without Vietnamese can render the label as "S6cöngchfrng".
$script:CenmNotaryLabel = '(?i)\bS[o06]\s*c[o0]ng\s*ch(?:u|fr|t|o|i)ng'
$script:CenmNotarySpatialLabel = '(?i)\bS[o06]\s*c[o0]ng\s*ch[\p{L}(''\u2022]{2,9}'
$script:CenmPartialNotaryLabel = '(?i)\b(?:S[o06]|c[o0]ng)\s*ch[\p{L}(''\u2022]{2,9}'
$script:CenmBookLabel = '(?i)\bquy[e3](?:n\s*s[o06]|11[i1][o06])\b'
$script:CenmNotaryFormCode = '(?i)\bCC\s*[-\u2013]\s*SCC\b'

function Get-CenmAuditNotaryCandidates([string]$Text) {
    $normalized = ConvertTo-CenmAuditOcrLabel $Text
    $matches = [regex]::Matches($normalized, $script:CenmNotaryLabel + '\s*[:.\-\u2022]?\s*((?:[0-9][ \t]*){1,12})(?![a-z0-9])')
    foreach ($match in $matches) { ($match.Groups[1].Value -replace '\s', '') }
}

function Get-CenmAuditOcrLabelBounds {
    param($Page,[string]$Pattern)
    foreach ($line in $Page.Lines) {
        if ((ConvertTo-CenmAuditOcrLabel $line.Text) -notmatch $Pattern) { continue }
        $text = ''
        $words = foreach ($word in $line.Words) {
            $part = ConvertTo-CenmAuditOcrLabel $word.Text
            $start = $text.Length
            $text += $part + ' '
            [pscustomobject]@{ Start=$start; End=$start+$part.Length; Bounds=$word.BoundingRect }
        }
        foreach ($match in [regex]::Matches($text,$Pattern)) {
            $bounds = @($words | Where-Object { $_.Start -lt ($match.Index+$match.Length) -and $_.End -gt $match.Index } | ForEach-Object Bounds)
            if (-not $bounds.Count) { continue }
            [pscustomobject]@{
                Left = ($bounds.X | Measure-Object -Minimum).Minimum
                Right = (($bounds | ForEach-Object { $_.X+$_.Width }) | Measure-Object -Maximum).Maximum
                Top = ($bounds.Y | Measure-Object -Minimum).Minimum
                Bottom = (($bounds | ForEach-Object { $_.Y+$_.Height }) | Measure-Object -Maximum).Maximum
            }
        }
    }
}

function Get-CenmAuditNotaryRegions($Page) {
    $books = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $script:CenmBookLabel | Sort-Object Left)
    if (-not $books.Count) { return }
    $labels = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $script:CenmNotarySpatialLabel)
    $partials = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $script:CenmPartialNotaryLabel)
    $codes = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $script:CenmNotaryFormCode)
    foreach ($book in $books) {
        $bookHeight = $book.Bottom - $book.Top
        $center = ($book.Top+$book.Bottom)/2
        $onSameRowToLeft = {
            $gap = $book.Left - $_.Right
            $gap -ge $bookHeight -and $gap -le $Page.Width * 0.55 -and
                [Math]::Abs(($_.Top+$_.Bottom)/2 - $center) -le $bookHeight * 0.75
        }
        $label = $labels | Where-Object $onSameRowToLeft | Sort-Object Right -Descending | Select-Object -First 1
        if (-not $label) {
            # If OCR lost part of the left label, require the form code to the right of the book.
            $formCode = $codes | Where-Object {
                $_.Left -gt $book.Right -and [Math]::Abs(($_.Top+$_.Bottom)/2 - $center) -le $bookHeight
            } | Select-Object -First 1
            if (-not $formCode) { continue }
            $label = $partials | Where-Object $onSameRowToLeft | Sort-Object Right -Descending | Select-Object -First 1
            if (-not $label) { continue }
        }
        $lineHeight = $label.Bottom - $label.Top
        $left = $label.Right + 2
        $right = $book.Left - 2
        if ($right - $left -lt $lineHeight) { continue }
        $top = [Math]::Max(0,$label.Top - $lineHeight * 0.83)
        $bottom = [Math]::Min($Page.Height,$label.Bottom + $lineHeight * 1.1)
        [pscustomobject]@{
            Left=$left/$Page.Width; Top=$top/$Page.Height
            Width=($right-$left)/$Page.Width; Height=($bottom-$top)/$Page.Height
        }
    }
}

function Get-CenmAuditNotaryFieldNumber([string]$Text) {
    # The separated stamp field uses six digits. Accept only the complete field.
    if ($Text -match '^\s*(?:[0-9O][ \t]*){6}$' -and $Text -match '[0-9]') {
        return ($Text -replace '\s','' -replace 'O','0')
    }
}

function Get-CenmAuditNotaryRegionWords($Page,$Region) {
    $placed = [Collections.Generic.List[object]]::new()
    $numbers = @(foreach ($line in $Page.Lines) {
        $lineWords = foreach ($word in $line.Words) {
            $rect = $word.BoundingRect
            $x = ($rect.X + $rect.Width/2)/$Page.Width
            $y = ($rect.Y + $rect.Height/2)/$Page.Height
            if ($x -gt $Region.Left -and $x -lt ($Region.Left+$Region.Width) -and
                $y -gt $Region.Top -and $y -lt ($Region.Top+$Region.Height)) {
                $entry = [pscustomobject]@{ Left=$x; Text=$word.Text }
                $placed.Add($entry)
                $entry
            }
        }
        Get-CenmAuditNotaryFieldNumber (($lineWords | Sort-Object Left | ForEach-Object Text) -join ' ')
    })
    if ($numbers.Count) { return @($numbers | Select-Object -Unique) }
    Get-CenmAuditNotaryFieldNumber (($placed | Sort-Object Left | ForEach-Object Text) -join ' ')
}

function Read-CenmAuditNotaryRegion {
    param($Document,[int]$Index,$Region,[string[]]$PageNumbers)
    $fullReads = @(foreach ($zoom in 1,1.6) {
        Assert-CenmNotCancelled
        $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $Region -Zoom $zoom -Clean
        if (@($field.Lines | ForEach-Object { $_ }).Count -eq 1) { Get-CenmAuditNotaryFieldNumber $field.Text }
    })
    $initial = @($PageNumbers + $fullReads | Where-Object { $_ } | Select-Object -Unique)
    if ($fullReads.Count -eq 2 -and $initial.Count -eq 1) { return $initial }

    # On some scans the stamp touches the body text immediately above the guide.
    $tightReads = @(foreach ($fraction in 0.17,0.23) {
        Assert-CenmNotCancelled
        $trimmed = [pscustomobject]@{
            Left=$Region.Left; Width=$Region.Width
            Top=$Region.Top+$Region.Height*$fraction; Height=$Region.Height*(1-$fraction)
            AllowClippedTop=$true
        }
        $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $trimmed -Zoom 1.3 -Clean
        if (@($field.Lines | ForEach-Object { $_ }).Count -eq 1) { Get-CenmAuditNotaryFieldNumber $field.Text }
    })
    $cleanReads = @($fullReads + $tightReads | Select-Object -Unique)
    # Resolve a page/field disagreement only when both crop shapes agree.
    if ($cleanReads.Count -eq 1 -and $fullReads.Count -gt 0 -and $tightReads.Count -gt 0) { return $cleanReads }
    @($initial + $cleanReads | Select-Object -Unique)
}

function Get-CenmAuditPdfNotaryNumber([string]$Path) {
    if (-not $script:CenmOcrEngine) { Initialize-CenmAuditOcr }
    $pdfType = [Windows.Data.Pdf.PdfDocument,Windows.Data.Pdf,ContentType=WindowsRuntime]
    $stream = [Windows.Storage.Streams.InMemoryRandomAccessStream,Windows.Storage.Streams,ContentType=WindowsRuntime]::new()
    try {
        $writer = [Windows.Storage.Streams.DataWriter,Windows.Storage.Streams,ContentType=WindowsRuntime]::new($stream)
        try {
            $writer.WriteBytes([IO.File]::ReadAllBytes($Path))
            $null = Wait-CenmAuditOcrOperation ($writer.StoreAsync()) ([uint32])
            $null = $writer.DetachStream()
        } finally { $writer.Dispose() }
        $stream.Seek(0)
        $document = Wait-CenmAuditOcrOperation ($pdfType::LoadFromStreamAsync($stream)) $pdfType
        for ($index = [int]$document.PageCount - 1; $index -ge [Math]::Max(0, [int]$document.PageCount - 4); $index--) {
            Assert-CenmNotCancelled
            $page = Get-CenmAuditPdfPageOcr -Document $document -Index $index
            $candidates = @($page.Lines | ForEach-Object { Get-CenmAuditNotaryCandidates $_.Text } | Select-Object -Unique)
            $regions = @(Get-CenmAuditNotaryRegions $page)
            $cropped = @(foreach ($region in $regions) {
                Assert-CenmNotCancelled
                $regionWords = @(Get-CenmAuditNotaryRegionWords $page $region)
                if ($regions.Count -eq 1 -and $candidates.Count -eq 1) { $regionWords += $candidates }
                Read-CenmAuditNotaryRegion -Document $document -Index $index -Region $region -PageNumbers $regionWords
            })
            if ($regions.Count -eq 1 -and $candidates.Count -eq 1 -and $cropped.Count) { return @($cropped | Select-Object -Unique) }
            if ($cropped.Count -or $candidates.Count) { return @($candidates + $cropped | Select-Object -Unique) }
        }
    } finally { $stream.Dispose() }
}
