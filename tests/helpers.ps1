# Shared helpers for the test scripts (dot-sourced).
$global:base = "http://localhost:5001"
$global:fails = 0
$global:adminToken = & "$PSScriptRoot\..\tools\make-token.ps1" -User "admin1" -Role "admin"
$global:userToken  = & "$PSScriptRoot\..\tools\make-token.ps1" -User "alice" -Role "user"

function Invoke-Api($method, $path, $body, $token) {
    $params = @{ Uri = ($global:base + $path); Method = $method; ContentType = "application/json"; UseBasicParsing = $true }
    if ($token) { $params.Headers = @{ Authorization = ("Bearer " + $token) } }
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

function Step($title, $method, $path, $body, $expected, $token) {
    $res = Invoke-Api $method $path $body $token
    $ok = ($res.Code -eq $expected)
    if (-not $ok) { $global:fails++ }
    $tag = if ($ok) { "PASS" } else { "FAIL" }
    $color = if ($ok) { "Green" } else { "Red" }
    Write-Host ("[{0}] {1}: {2} {3} -> {4} (expected {5})" -f $tag, $title, $method, $path, $res.Code, $expected) -ForegroundColor $color
    if ($res.Content) { Write-Host ("       " + $res.Content) -ForegroundColor DarkGray }
    return $res
}

function Get-Capacity($resourceId) {
    $r = Invoke-Api "GET" ("/api/resources/" + $resourceId) $null $global:adminToken
    return ($r.Content | ConvertFrom-Json).remainingCapacity
}

function Expect-Capacity($title, $resourceId, $expected) {
    $actual = Get-Capacity $resourceId
    $ok = ($actual -eq $expected)
    if (-not $ok) { $global:fails++ }
    $tag = if ($ok) { "PASS" } else { "FAIL" }
    $color = if ($ok) { "Green" } else { "Red" }
    Write-Host ("[{0}] {1}: capacity of {2} = {3} (expected {4})" -f $tag, $title, $resourceId, $actual, $expected) -ForegroundColor $color
}

function Write-Summary() {
    Write-Host ""
    if ($global:fails -eq 0) { Write-Host "ALL CHECKS PASSED" -ForegroundColor Green }
    else { Write-Host ("{0} CHECK(S) FAILED" -f $global:fails) -ForegroundColor Red }
}

# ---- SOAP helpers ----
Add-Type -AssemblyName System.Net.Http

# Uses HttpClient (it does not throw on HTTP 500, which is the status of every SOAP 1.1 Fault).
function Invoke-Soap($xml) {
    $client = New-Object System.Net.Http.HttpClient
    try {
        $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, ($global:base + "/soap"))
        $req.Content = New-Object System.Net.Http.StringContent($xml, [System.Text.Encoding]::UTF8, "text/xml")
        $req.Headers.Add("SOAPAction", "urn:scm-4289:availability/GetAvailability")
        $resp = $client.SendAsync($req).GetAwaiter().GetResult()
        $text = $resp.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        return [pscustomobject]@{ Code = [int]$resp.StatusCode; Content = $text }
    } catch {
        return [pscustomobject]@{ Code = 0; Content = $_.Exception.Message }
    } finally {
        $client.Dispose()
    }
}

function Show-Result($res) { return ("HTTP " + $res.Code + " " + $res.Content) }

function New-SoapRequest($resourceId) {
    return ('<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/" xmlns:tns="urn:scm-4289:availability"><soap:Body><tns:GetAvailabilityRequest><tns:resourceId>' + $resourceId + '</tns:resourceId></tns:GetAvailabilityRequest></soap:Body></soap:Envelope>')
}

function Get-XmlValue($content, $localName) {
    try {
        $x = [xml]$content
        $n = $x.SelectSingleNode("//*[local-name()='" + $localName + "']")
        if ($n) { return $n.InnerText }
    } catch { }
    return $null
}

function Assert($title, [bool]$ok, $detail) {
    if (-not $ok) { $global:fails++ }
    $tag = if ($ok) { "PASS" } else { "FAIL" }
    $color = if ($ok) { "Green" } else { "Red" }
    Write-Host ("[{0}] {1}" -f $tag, $title) -ForegroundColor $color
    if ($detail) { Write-Host ("       " + $detail) -ForegroundColor DarkGray }
}
