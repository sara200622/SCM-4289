# REST CRUD + business rule + gRPC capacity checks (uses an admin token).
#   powershell -ExecutionPolicy Bypass -File tests\smoke.ps1
. "$PSScriptRoot\helpers.ps1"
$adm = $global:adminToken

$null = Step "Reset data" "POST" "/api/admin/reset" $null 200 $adm
Expect-Capacity "Initial capacity" "4289-R1" 4309

$created = Step "Create rental (3 units x 2 days = 6 credits)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 3; days = 2; renter = "alice" } 201 $adm
$id = ($created.Content | ConvertFrom-Json).id
Expect-Capacity "After create" "4289-R1" 4303

$null = Step "Get by id" "GET" "/api/rentals/$id" $null 200 $adm
$null = Step "Get unknown id" "GET" "/api/rentals/does-not-exist" $null 404 $adm

$null = Step "Days = 5 rejected (rule 1-4)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 5; renter = "bob" } 400 $adm
$null = Step "Days = 0 rejected" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 0; renter = "bob" } 400 $adm
$null = Step "Days = 4 accepted (boundary)" "POST" "/api/rentals" @{ resourceId = "4289-R2"; quantity = 1; days = 4; renter = "bob" } 201 $adm
$null = Step "Unknown resource" "POST" "/api/rentals" @{ resourceId = "nope"; quantity = 1; days = 1; renter = "bob" } 404 $adm
$null = Step "Insufficient capacity" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 5000; days = 1; renter = "bob" } 409 $adm
Expect-Capacity "Unchanged after rejected requests" "4289-R1" 4303

$null = Step "Update to 2 x 4 = 8 credits" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 4; renter = "alice" } 200 $adm
Expect-Capacity "After update" "4289-R1" 4301
$null = Step "Update with days = 9 rejected" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 9; renter = "alice" } 400 $adm
$null = Step "Update beyond capacity rejected" "PUT" "/api/rentals/$id" @{ quantity = 5000; days = 1; renter = "alice" } 409 $adm
Expect-Capacity "Unchanged after rejected update" "4289-R1" 4301

$null = Step "Cancel rental" "DELETE" "/api/rentals/$id" $null 204 $adm
Expect-Capacity "After cancel (credits returned)" "4289-R1" 4309
$null = Step "Duplicate cancel rejected" "DELETE" "/api/rentals/$id" $null 409 $adm
Expect-Capacity "Unchanged after duplicate cancel" "4289-R1" 4309

Write-Summary
