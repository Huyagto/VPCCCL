function Import-CenmAuditOcrKnowledge {
    $path = Join-Path $PSScriptRoot 'cenm_audit_ocr_forms.json'
    $knowledge = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($knowledge.version -ne 1) { throw 'Phiên bản bộ mẫu OCR không được hỗ trợ.' }
    $codes = @($knowledge.formCodes)
    if ($env:CENM_DATA_DIR) {
        $localPath = Join-Path $env:CENM_DATA_DIR 'ocr-forms.local.json'
        if (Test-Path -LiteralPath $localPath -PathType Leaf) {
            try {
                $local = Get-Content -LiteralPath $localPath -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
                $codes += @($local.formCodes | Where-Object { $_ -is [string] -and $_ -match '^[A-Za-z0-9]{2,16}(?:-[A-Za-z0-9]{2,16}){1,3}$' })
            } catch {
                Write-CenmAuditProgress EVENT 'Không đọc được ocr-forms.local.json. Đang dùng bộ mẫu nhận diện tích hợp.'
            }
        }
    }
    $patterns = @($codes | Select-Object -Unique | ForEach-Object {
        ($_.Split('-') | ForEach-Object { [regex]::Escape($_) }) -join '\s*[-\u2013]\s*'
    })
    $knowledge | Add-Member -NotePropertyName FormCodePattern -NotePropertyValue ('(?i)\b(?:' + ($patterns -join '|') + ')\b')
    return $knowledge
}

function Initialize-CenmAuditOcr {
    $script:CenmAuditOcrKnowledge = Import-CenmAuditOcrKnowledge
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

function ConvertTo-CenmAuditNumericBitmap($Bitmap,[bool]$AllowClippedTop,[int]$StampVariant) {
    if (-not ('CenmAuditOcrRaster' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'CenmAuditOcrRaster.cs') }
    $bitmapType = [Windows.Graphics.Imaging.SoftwareBitmap,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
    $pixelFormat = [Windows.Graphics.Imaging.BitmapPixelFormat,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
    $output = $bitmapType::Convert($Bitmap,$pixelFormat::Bgra8)
    try {
        $size = [uint32]($output.PixelWidth * $output.PixelHeight * 4)
        $bufferType = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]
        $pixels = [byte[]]::new($size)
        $output.CopyToBuffer($bufferType::AsBuffer($pixels))
        if ($StampVariant) {
            $clean = [CenmAuditOcrRaster]::IsolateStampRow($pixels,$output.PixelWidth,$output.PixelHeight,$StampVariant)
        } else {
            $clean = [CenmAuditOcrRaster]::CleanNumericField($pixels,$output.PixelWidth,$output.PixelHeight,$AllowClippedTop)
        }
        if (-not $clean) { $output.Dispose(); return }
        $output.CopyFromBuffer($bufferType::AsBuffer($clean))
        return $output
    } catch {
        $output.Dispose()
        throw
    }
}

function Get-CenmAuditPdfPageOcr {
    param($Document, [int]$Index,$Region,[double]$Zoom=1.6,[switch]$Clean,[int]$StampVariant,[double]$PageScale=1)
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
        } else {
            $scale *= $PageScale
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
            $numeric = if ($Clean) { ConvertTo-CenmAuditNumericBitmap $bitmap ([bool]$Region.AllowClippedTop) $StampVariant }
            if ($StampVariant -and -not $numeric) { return }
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

function Get-CenmAuditNotaryCandidates([string]$Text) {
    $normalized = ConvertTo-CenmAuditOcrLabel $Text
    $matches = [regex]::Matches($normalized, $script:CenmAuditOcrKnowledge.labels.notary + '\s*[:.\-\u2022]?\s*((?:[0-9][ \t]*){1,12})(?![a-z0-9])')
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
    $patterns = $script:CenmAuditOcrKnowledge.labels
    $books = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $patterns.book | Sort-Object Left)
    $codes = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $script:CenmAuditOcrKnowledge.FormCodePattern)
    $labels = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $patterns.notaryPosition)
    # The OCR sometimes merges "số" and the book number into the form code.
    if (-not $books.Count -and $codes.Count) {
        $books = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $patterns.partialBook | Where-Object {
            $anchor = $_
            $codes | Where-Object {
                $_.Left -gt $anchor.Right -and $_.Left - $anchor.Right -lt ($anchor.Bottom-$anchor.Top)*9 -and
                    [Math]::Abs(($_.Top+$_.Bottom-$anchor.Top-$anchor.Bottom)/2) -le ($anchor.Bottom-$anchor.Top)
            } | Select-Object -First 1
        })
    }
    $isolatedBookLabel = -not $books.Count
    if ($isolatedBookLabel -and $labels.Count) {
        # A strong notary label can anchor the field even when only "Quyển" remains visible to OCR.
        $books = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern ('(?i)^\s*[,.:]?\s*' + ($patterns.partialBook -replace '^\(\?i\)', '') + '\s*[,.:\u2022]?\s*$'))
    }
    if (-not $books.Count) { return }
    $partials = @(Get-CenmAuditOcrLabelBounds -Page $Page -Pattern $patterns.partialNotary)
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
            if ($isolatedBookLabel) { continue }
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
            RequiresCorroboration=$isolatedBookLabel
            LeftAllowance=[Math]::Min($left, $lineHeight * 0.5)/$Page.Width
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

function Resolve-CenmAuditStampDisagreement {
    param($Document,[int]$Index,$Region,[string[]]$Candidates)
    $reads = $script:CenmAuditOcrKnowledge.stampReads
    $agreed = @(foreach ($pair in $reads.separated | Group-Object { ($_.variant - 1) % 5 }) {
        $numbers = @(foreach ($profile in $pair.Group) {
            foreach ($zoom in $reads.disagreementZooms) {
                Assert-CenmNotCancelled
                $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $Region -Zoom $zoom -Clean -StampVariant $profile.variant
                if ($field -and @($field.Lines | ForEach-Object { $_ }).Count -eq 1) {
                    # Dots in this six-glyph crop are remnants of the printed guide.
                    Get-CenmAuditNotaryFieldNumber ($field.Text -replace '\.', ' ')
                }
            }
        })
        $unique = @($numbers | Select-Object -Unique)
        if ($numbers.Count -eq $pair.Count * $reads.disagreementZooms.Count -and $unique.Count -eq 1) {
            $unique[0]
        }
    })
    $agreed = @($agreed | Select-Object -Unique)
    if ($agreed.Count -eq 1 -and $agreed[0] -in $Candidates) { return $agreed[0] }
}

function Read-CenmAuditConsensusBands {
    param($Document,[int]$Index,$Region,$Profile,[double]$LeftMargin)
    $numbers = @(foreach ($topTrim in $Profile.topTrims) {
        $band = [pscustomobject]@{
            Left=$Region.Left-$LeftMargin; Width=$Region.Width+$LeftMargin
            Top=$Region.Top+$Region.Height*$topTrim; Height=$Region.Height*(1-$topTrim-$Profile.bottomTrim)
            AllowClippedTop=$true
        }
        foreach ($zoom in $Profile.zooms) {
            Assert-CenmNotCancelled
            $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $band -Zoom $zoom -Clean
            if (@($field.Lines | ForEach-Object { $_ }).Count -eq 1) { Get-CenmAuditNotaryFieldNumber $field.Text }
        }
    })
    $agreed = @($numbers | Select-Object -Unique)
    if ($numbers.Count -eq $Profile.topTrims.Count * $Profile.zooms.Count -and $agreed.Count -eq 1) { return $agreed[0] }
}

function Read-CenmAuditNotaryRegion {
    param($Document,[int]$Index,$Region,[string[]]$PageNumbers,[switch]$RequireCorroboration)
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
    $corroborated = $false
    if ($cleanReads.Count -gt 1 -or ($Region.RequiresCorroboration -and -not $cleanReads.Count)) {
        $profile = $script:CenmAuditOcrKnowledge.stampReads.borderConfirmation
        $agreed = Read-CenmAuditConsensusBands -Document $Document -Index $Index -Region $Region -Profile $profile
        if ($agreed -and (-not $initial.Count -or ($initial.Count -eq 1 -and $initial[0] -eq $agreed)) -and
            (-not $cleanReads.Count -or $agreed -in $cleanReads)) { return $agreed }
    }
    if (-not $cleanReads.Count -and $initial.Count -eq 1) {
        $band = [pscustomobject]@{
            Left=$Region.Left; Width=$Region.Width
            Top=$Region.Top+$Region.Height*0.08; Height=$Region.Height*0.62
            AllowClippedTop=$true
        }
        $bandReads = @(foreach ($zoom in 0.8,1.25) {
            Assert-CenmNotCancelled
            $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $band -Zoom $zoom -Clean
            if (@($field.Lines | ForEach-Object { $_ }).Count -eq 1) { Get-CenmAuditNotaryFieldNumber $field.Text }
        })
        if ($bandReads.Count -eq 2 -and $bandReads[0] -eq $bandReads[1]) { return $bandReads[0] }
        $initial = @($initial + $bandReads | Select-Object -Unique)
    }
    if (-not $cleanReads.Count) {
        # At lower scale, trimming just above the stamp can detach a digit from the preceding text.
        $lowScaleReads = @(foreach ($fraction in 0.18,0.19) {
            Assert-CenmNotCancelled
            $trimmed = [pscustomobject]@{
                Left=$Region.Left; Width=$Region.Width
                Top=$Region.Top+$Region.Height*$fraction; Height=$Region.Height*(1-$fraction)
                AllowClippedTop=$true
            }
            $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $trimmed -Zoom 0.8 -Clean
            if (@($field.Lines | ForEach-Object { $_ }).Count -eq 1) { Get-CenmAuditNotaryFieldNumber $field.Text }
        })
        if ($lowScaleReads.Count -eq 2 -and $lowScaleReads[0] -eq $lowScaleReads[1]) {
            $cleanReads = @($lowScaleReads[0])
            $corroborated = $true
        }
    }
    if (-not $cleanReads.Count) {
        # Isolate six evenly spaced glyphs and require the same reading with two vertical crop heights.
        $stampReads = @(foreach ($profile in $script:CenmAuditOcrKnowledge.stampReads.separated) {
            Assert-CenmNotCancelled
            $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $Region -Zoom $profile.zoom -Clean -StampVariant $profile.variant
            if ($field -and @($field.Lines | ForEach-Object { $_ }).Count -eq 1) {
                $number = Get-CenmAuditNotaryFieldNumber $field.Text
                if ($number) { [pscustomobject]@{ Number=$number; ShortCrop=($profile.variant -gt 5) } }
            }
        })
        $stampNumbers = @($stampReads.Number | Where-Object { $_ } | Select-Object -Unique)
        if ($stampNumbers.Count -gt 1) {
            $agreed = Resolve-CenmAuditStampDisagreement -Document $Document -Index $Index -Region $Region -Candidates $stampNumbers
            if ($agreed -and (-not $initial.Count -or ($initial.Count -eq 1 -and $initial[0] -eq $agreed))) { return $agreed }
            return @($initial + $stampNumbers | Select-Object -Unique)
        }
        if ($stampNumbers.Count -eq 1 -and $true -in $stampReads.ShortCrop -and $false -in $stampReads.ShortCrop) {
            $cleanReads = $stampNumbers
            $corroborated = $true
        }
    }
    if (-not $cleanReads.Count) {
        # If the stamp crosses the guide, preserve ink below the dots on the second reading mode.
        foreach ($mode in 'dottedGuide','overlappingGuide') {
            $guideReads = @(foreach ($profile in $script:CenmAuditOcrKnowledge.stampReads.$mode) {
                Assert-CenmNotCancelled
                $field = Get-CenmAuditPdfPageOcr -Document $Document -Index $Index -Region $Region -Zoom $profile.zoom -Clean -StampVariant $profile.variant
                if ($field -and @($field.Lines | ForEach-Object { $_ }).Count -eq 1) {
                    Get-CenmAuditNotaryFieldNumber $field.Text
                }
            })
            if ($guideReads.Count -ne 2) { continue }
            if ($guideReads[0] -ne $guideReads[1]) { return @($initial + $guideReads | Select-Object -Unique) }
            $cleanReads = @($guideReads[0])
            $corroborated = $true
            break
        }
    }
    if (-not $initial.Count -and -not $cleanReads.Count -and $Region.LeftAllowance -gt 0) {
        # OCR can fuse the first stamped digit into the final word of the field label.
        $profile = $script:CenmAuditOcrKnowledge.stampReads.leftMarginConfirmation
        $agreed = Read-CenmAuditConsensusBands -Document $Document -Index $Index -Region $Region -Profile $profile -LeftMargin $Region.LeftAllowance
        if ($agreed) { return $agreed }
    }
    # Resolve a page/field disagreement only when both crop shapes agree.
    if ($cleanReads.Count -eq 1 -and $fullReads.Count -gt 0 -and $tightReads.Count -gt 0) { return $cleanReads }
    if ($RequireCorroboration -and -not $corroborated) {
        $conflicts = @($initial + $cleanReads | Select-Object -Unique)
        if ($conflicts.Count -gt 1) { return $conflicts }
        return
    }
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
        foreach ($scale in $script:CenmAuditOcrKnowledge.pageScales) {
            $fallback = $scale -ne 1.0
            for ($index = [int]$document.PageCount - 1; $index -ge [Math]::Max(0, [int]$document.PageCount - 4); $index--) {
                Assert-CenmNotCancelled
                $page = Get-CenmAuditPdfPageOcr -Document $document -Index $index -PageScale $scale
                $candidates = @($page.Lines | ForEach-Object { Get-CenmAuditNotaryCandidates $_.Text } | Select-Object -Unique)
                $regions = @(Get-CenmAuditNotaryRegions $page)
                $cropped = @(foreach ($region in $regions) {
                    Assert-CenmNotCancelled
                    $regionWords = @(Get-CenmAuditNotaryRegionWords $page $region)
                    if ($regions.Count -eq 1 -and $candidates.Count -eq 1) { $regionWords += $candidates }
                    Read-CenmAuditNotaryRegion -Document $document -Index $index -Region $region -PageNumbers $regionWords -RequireCorroboration:($fallback -or $region.RequiresCorroboration)
                })
                if ($regions.Count -eq 1 -and $candidates.Count -eq 1 -and $cropped.Count) { return @($cropped | Select-Object -Unique) }
                if ($cropped.Count -or ($candidates.Count -and -not $fallback)) { return @($candidates + $cropped | Select-Object -Unique) }
            }
        }
    } finally { $stream.Dispose() }
}
