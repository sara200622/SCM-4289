# Local token generator (dummy accounts only).
# Examples:
#   powershell -ExecutionPolicy Bypass -File tools\make-token.ps1 -User alice -Role user
#   powershell -ExecutionPolicy Bypass -File tools\make-token.ps1 -User admin1 -Role admin
#   ... -Minutes -5      (already expired token, for tests)
param(
    [string]$User = "alice",
    [string]$Role = "user",
    [int]$Minutes = 60,
    [string]$Issuer = "scm-4289-auth",
    [string]$Audience = "scm-4289-api",
    [string]$KeyFile = "$PSScriptRoot\..\secrets\jwt-key.txt",
    [string]$Key
)
$ErrorActionPreference = "Stop"

function ConvertTo-Base64Url([byte[]]$bytes) {
    return [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_')
}

if (-not $Key) { $Key = (Get-Content -Path $KeyFile -Raw).Trim() }

$now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$headerJson = '{"alg":"HS256","typ":"JWT"}'
$payload = [ordered]@{
    iss  = $Issuer
    aud  = $Audience
    sub  = $User
    role = $Role
    iat  = [long]$now
    nbf  = [long]($now - 3600)
    exp  = [long]($now + ($Minutes * 60))
}
$payloadJson = $payload | ConvertTo-Json -Compress

$h = ConvertTo-Base64Url ([Text.Encoding]::UTF8.GetBytes($headerJson))
$p = ConvertTo-Base64Url ([Text.Encoding]::UTF8.GetBytes($payloadJson))
$signingInput = $h + "." + $p

$hmac = New-Object System.Security.Cryptography.HMACSHA256(, [Text.Encoding]::UTF8.GetBytes($Key))
$sig = ConvertTo-Base64Url ($hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes($signingInput)))

Write-Output ($signingInput + "." + $sig)
