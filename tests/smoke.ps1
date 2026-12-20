# Smoke test for Task 1 + Task 2. Run with:
#   powershell -ExecutionPolicy Bypass -File tests\smoke.ps1
$base = "http://localhost:5001"
$script:fails = 0

function Invoke-Api($method, $path, $body) {
    $params = @{ Uri = "$base$path"; Method = $method; ContentType = "application/json"; UseBasicParsing = $true }
    if ($body) { $params.Body = ($body | ConvertTo-Json -Compress) }
    try {
        $r = Invoke-WebRequest @params
        $code = [int]$r.StatusCode
        $content = $r.Content
    } catch {
        $resp = $_.Exception.Response
        if ($resp) {
            $code = [int]$resp.StatusCode
            $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
            $content = $sr.ReadToEnd()
        } else {
            $code = 0
            $content = $_.Exception.Message
        }
    }
    return [pscustomobject]@{ Code = $code; Content = $content }
}

function Step($title, $method, $path, $body, $expected) {
    $res = Invoke-Api $method $path $body
    $ok = ($res.Code -eq $expected)
    if (-not $ok) { $script:fails++ }
    $tag = if ($ok) { "PASS" } else { "FAIL" }
    $color = if ($ok) { "Green" } else { "Red" }
    Write-Host ("[{0}] {1}: {2} {3} -> {4} (expected {5})" -f $tag, $title, $method, $path, $res.Code, $expected) -ForegroundColor $color
    if ($res.Content) { Write-Host ("       " + $res.Content) -ForegroundColor DarkGray }
    return $res
}

function Capacity($resourceId) {
    $r = Invoke-Api "GET" "/api/resources/$resourceId" $null
    return ($r.Content | ConvertFrom-Json).remainingCapacity
}

function ExpectCapacity($title, $resourceId, $expected) {
    $actual = Capacity $resourceId
    $ok = ($actual -eq $expected)
    if (-not $ok) { $script:fails++ }
    $tag = if ($ok) { "PASS" } else { "FAIL" }
    $color = if ($ok) { "Green" } else { "Red" }
    Write-Host ("[{0}] {1}: capacity of {2} = {3} (expected {4})" -f $tag, $title, $resourceId, $actual, $expected) -ForegroundColor $color
}

$null = Step "Reset data" "POST" "/api/admin/reset" $null 200
ExpectCapacity "Initial capacity" "4289-R1" 4309

$created = Step "Create rental (3 units x 2 days = 6 credits)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 3; days = 2; renter = "alice" } 201
$id = ($created.Content | ConvertFrom-Json).id
ExpectCapacity "After create" "4289-R1" 4303

$null = Step "Get by id" "GET" "/api/rentals/$id" $null 200
$null = Step "Get unknown id" "GET" "/api/rentals/does-not-exist" $null 404

$null = Step "Days = 5 rejected (rule 1-4)" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 5; renter = "bob" } 400
$null = Step "Days = 0 rejected" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 1; days = 0; renter = "bob" } 400
$null = Step "Days = 4 accepted (boundary)" "POST" "/api/rentals" @{ resourceId = "4289-R2"; quantity = 1; days = 4; renter = "bob" } 201
$null = Step "Unknown resource" "POST" "/api/rentals" @{ resourceId = "nope"; quantity = 1; days = 1; renter = "bob" } 404
$null = Step "Insufficient capacity" "POST" "/api/rentals" @{ resourceId = "4289-R1"; quantity = 5000; days = 1; renter = "bob" } 409
ExpectCapacity "Unchanged after rejected requests" "4289-R1" 4303

$null = Step "Update to 2 x 4 = 8 credits" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 4; renter = "alice" } 200
ExpectCapacity "After update" "4289-R1" 4301
$null = Step "Update with days = 9 rejected" "PUT" "/api/rentals/$id" @{ quantity = 2; days = 9; renter = "alice" } 400
$null = Step "Update beyond capacity rejected" "PUT" "/api/rentals/$id" @{ quantity = 5000; days = 1; renter = "alice" } 409
ExpectCapacity "Unchanged after rejected update" "4289-R1" 4301

$null = Step "Cancel rental" "DELETE" "/api/rentals/$id" $null 204
ExpectCapacity "After cancel (credits returned)" "4289-R1" 4309
$null = Step "Duplicate cancel rejected" "DELETE" "/api/rentals/$id" $null 409
ExpectCapacity "Unchanged after duplicate cancel" "4289-R1" 4309

Write-Host ""
if ($script:fails -eq 0) { Write-Host "ALL CHECKS PASSED" -ForegroundColor Green }
else { Write-Host ("{0} CHECK(S) FAILED" -f $script:fails) -ForegroundColor Red }
