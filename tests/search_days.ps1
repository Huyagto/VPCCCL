$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_dates.ps1')
$passes=@(Get-CenmSearchDatePasses '06/11/2020' '06/11/2020')
if(($passes.DateFrom -join ',') -ne '06/11/2020,07/11/2020,05/11/2020,08/11/2020,04/11/2020'){throw 'Incorrect nearest-day order'}
if(@($passes | Where-Object {$_.DateFrom -ne $_.DateTo}).Count){throw 'Single-day search expanded to a range'}
$passes=@(Get-CenmSearchDatePasses '01/01/2020' '02/01/2020')
if(($passes.DateFrom -join ',') -ne '01/01/2020,03/01/2020,31/12/2019,04/01/2020,30/12/2019'){throw 'Year boundary or multi-day box is incorrect'}
$passes=@(Get-CenmSearchDatePasses '01/03/2020' '01/03/2020')
if($passes[2].DateFrom -ne '29/02/2020' -or $passes[4].DateFrom -ne '28/02/2020'){throw 'Leap day search is incorrect'}
'PASS: original range then +1,-1,+2,-2; one day per fallback; multi-day boxes, year boundary and leap day.'
