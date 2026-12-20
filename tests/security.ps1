# JWT checks: missing / invalid / expired tokens, and admin-only PUT and DELETE.
#   powershell -ExecutionPolicy Bypass -File tests\security.ps1
. "$PSScriptRoot\helpers.ps1"
$adm = $global:adminToken
$usr = $global:userToken
$make = "$PSScriptRoot\..\tools\make-token.ps1"

$null = Step "Reset data (admin)" "POST" "/api/admin/reset" $null 200 $adm

# --- authentication: 401 ---
$null = Step "Missing token" "GET" "/api/resources/4289-R1" $null 401 ""
$null = Step "Garbage token" "GET" "/api/resources/4289-R1" $null 401 "not-a-jwt"

$parts = $usr.Split('.')
$tampered = $parts[0] + "." + $parts[1] + "." + ("A" * 43)
$null = Step "Tampered signature" "GET" "/api/resources/4289-R1" $null 401 $tampered

$wrongKey = & $make -User "alice" -Role "admin" -Key "this-is-a-different-secret-key-0123456789"
$null = Step "Signed with another key" "GET" "/api/resources/4289-R1" $null 401 $wrongKey

$expired = & $make -User "alice" -Role "user" -Minutes -5
$null = Step "Expired token" "GET" "/api/resources/4289-R1" $null 401 $expired

$badIssuer = & $make -User "alice" -Role "user" -Issuer "evil-issuer"
$null = Step "Wrong issuer" "GET" "/api/resources/4289-R1" $null 401 $badIssuer

$badAudience = & $make -User "alice" -Role "user" -Audience "other-api"
$null = Step "Wrong audience" "GET" "/api/resources/4289-R1" $null 401 $badAudience

# --- valid tokens ---
$null = Step "Valid user token can read" "GET" "/api/resources/4289-R1" $null 200 $usr
$created = Step "Valid user token can create" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 1; renter = "alice" } 201 $usr
$id = ($created.Content | ConvertFrom-Json).id
Expect-Capacity "After user create" "4289-R1" 4308

# --- authorization: 403 for a valid non-admin token ---
$null = Step "User cannot PUT" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 2; renter = "alice" } 403 $usr
$null = Step "User cannot DELETE" "DELETE" "/api/rentals/$id" $null 403 $usr
$null = Step "User cannot reset" "POST" "/api/admin/reset" $null 403 $usr
$still = Step "Rental unchanged after 403" "GET" "/api/rentals/$id" $null 200 $usr
$j = $still.Content | ConvertFrom-Json
if ($j.quantity -ne 1 -or $j.days -ne 1 -or $j.status -ne "Active") { $global:fails++; Write-Host "[FAIL] rental was changed by a forbidden request" -ForegroundColor Red }
else { Write-Host "[PASS] rental unchanged: quantity 1, days 1, Active" -ForegroundColor Green }
Expect-Capacity "Capacity unchanged after 403" "4289-R1" 4308

# --- admin allowed ---
$null = Step "Admin can PUT" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 2; renter = "alice" } 200 $adm
$null = Step "Admin can DELETE" "DELETE" "/api/rentals/$id" $null 204 $adm
Expect-Capacity "Credits returned after admin delete" "4289-R1" 4309

Write-Summary
