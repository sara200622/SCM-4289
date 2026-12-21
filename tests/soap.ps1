# SOAP 1.1 checks: WSDL, a valid response that reflects a REST change, SOAP Faults.
#   powershell -ExecutionPolicy Bypass -File tests\soap.ps1
. "$PSScriptRoot\helpers.ps1"
$adm = $global:adminToken

$null = Step "Reset data" "POST" "/api/admin/reset" $null 200 $adm

# --- WSDL contract ---
$w = Invoke-Api "GET" "/soap?wsdl" $null $null
Assert "WSDL is served at /soap?wsdl" ($w.Code -eq 200 -and $w.Content -match "GetAvailability" -and $w.Content -match "wsdl:definitions") ("HTTP " + $w.Code)

# --- valid response ---
$r = Invoke-Soap (New-SoapRequest "4289-R1")
Assert "SOAP GetAvailability(4289-R1) = 4309" ($r.Code -eq 200 -and (Get-XmlValue $r.Content "remainingCapacity") -eq "4309") (Show-Result $r)

# --- the SOAP answer reflects a REST transaction ---
$created = Step "REST: create rental (3 x 2 = 6 credits)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 3; days = 2; renter = "alice" } 201 $adm
$id = ($created.Content | ConvertFrom-Json).id
$r = Invoke-Soap (New-SoapRequest "4289-R1")
Assert "SOAP now shows 4303 (reflects the REST transaction)" ($r.Code -eq 200 -and (Get-XmlValue $r.Content "remainingCapacity") -eq "4303") (Show-Result $r)

$null = Step "REST: cancel rental" "DELETE" "/api/rentals/$id" $null 204 $adm
$r = Invoke-Soap (New-SoapRequest "4289-R1")
Assert "SOAP shows 4309 again after the REST cancel" ($r.Code -eq 200 -and (Get-XmlValue $r.Content "remainingCapacity") -eq "4309") (Show-Result $r)

# --- SOAP Faults ---
$f = Invoke-Soap (New-SoapRequest "does-not-exist")
Assert "Invalid resource ID gives a SOAP Fault (HTTP 500, soap:Client)" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:Client" -and $f.Content -match "does-not-exist") (Show-Result $f)

$f = Invoke-Soap "<this is not xml"
Assert "Malformed XML gives a SOAP Fault" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:Client") (Show-Result $f)

$f = Invoke-Soap '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/" xmlns:tns="urn:scm-4289:availability"><soap:Body><tns:DeleteEverything/></soap:Body></soap:Envelope>'
Assert "Unknown operation gives a SOAP Fault" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:Client") (Show-Result $f)

$f = Invoke-Soap '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/" xmlns:tns="urn:scm-4289:availability"><soap:Body><tns:GetAvailabilityRequest/></soap:Body></soap:Envelope>'
Assert "Missing resourceId gives a SOAP Fault" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:Client") (Show-Result $f)

$f = Invoke-Soap '<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Body/></s:Envelope>'
Assert "SOAP 1.2 envelope gives a VersionMismatch Fault" ($f.Code -eq 500 -and (Get-XmlValue $f.Content "faultcode") -eq "soap:VersionMismatch") (Show-Result $f)

# --- read-only: nothing changed ---
Expect-Capacity "Capacity unchanged after the SOAP faults" "4289-R1" 4309

Write-Summary
