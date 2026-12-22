# gRPC failure test: Service B is stopped on purpose. Run with:
#   powershell -ExecutionPolicy Bypass -File tests\grpc-failure.ps1
. "$PSScriptRoot\helpers.ps1"
$adm = $global:adminToken

Write-Host "PART 1: both services are running" -ForegroundColor Cyan
$null = Step "Reset data" "POST" "/api/admin/reset" $null 200 $adm
$created = Step "Create a rental (3 x 2 = 6 credits)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 3; days = 2; renter = "alice" } 201 $adm
$id = ($created.Content | ConvertFrom-Json).id
$before = Invoke-Api "GET" "/api/rentals" $null $adm
$countBefore = @($before.Content | ConvertFrom-Json).Count

Write-Host ""
Write-Host "PART 2: STOP Service B now. Click its window, press Ctrl+C, then Y." -ForegroundColor Yellow
Read-Host "Press Enter here when Service B is stopped"

$null = Step "Create while B is down is rejected" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 1; renter = "bob" } 503 $adm
$null = Step "Update while B is down is rejected" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 4; renter = "alice" } 503 $adm
$null = Step "Cancel while B is down is rejected" "DELETE" "/api/rentals/$id" $null 503 $adm
$null = Step "Read capacity while B is down" "GET" "/api/resources/4289-R1" $null 503 $adm
$f = Invoke-Soap (New-SoapRequest "4289-R1")
Assert "SOAP gives a soap:Server Fault while B is down" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:Server") (Show-Result $f)

$g = Step "The rental can still be read" "GET" "/api/rentals/$id" $null 200 $adm
$j = $g.Content | ConvertFrom-Json
Assert "Rental is unchanged: quantity 3, days 2, credits 6, Active" ($j.quantity -eq 3 -and $j.days -eq 2 -and $j.credits -eq 6 -and $j.status -eq "Active") ""
$after = Invoke-Api "GET" "/api/rentals" $null $adm
$countAfter = @($after.Content | ConvertFrom-Json).Count
Assert ("No new rental was stored (count " + $countBefore + " -> " + $countAfter + ")") ($countAfter -eq $countBefore) ""

Write-Host ""
Write-Host "PART 3: START Service B again (run-credits-service.cmd in its window)." -ForegroundColor Yellow
Read-Host "Press Enter here when Service B says Now listening on 5002"

$ok = $false
for ($i = 0; $i -lt 20; $i++) {
    $r = Invoke-Api "GET" "/api/resources/4289-R1" $null $adm
    if ($r.Code -eq 200) { $ok = $true; break }
    Start-Sleep -Seconds 2
}
Assert "Service A reconnects to Service B" $ok ""
$null = Step "Reset data after the test" "POST" "/api/admin/reset" $null 200 $adm

Write-Summary
