# Local CI/CD pipeline (manual trigger, runs from the current Git commit):
#   build -> test -> build images -> load into kind -> deploy -> verify.
# Stops at the first failure. The execution log is saved in evidence\logs\pipeline-<time>.log
#   powershell -ExecutionPolicy Bypass -File ci\pipeline.ps1
# Stop the local Service A and B first (ports 5001 and 5002 must be free).
param([string]$Version = "1.0.0")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path
Set-Location $root
New-Item -ItemType Directory -Force -Path "$root\evidence\logs" | Out-Null
$log = "$root\evidence\logs\pipeline-" + (Get-Date -Format "yyyyMMdd-HHmmss") + ".log"
Start-Transcript -Path $log | Out-Null

$script:stage = "start"
$script:procs = @()
$failed = $false

function Stage([string]$name) {
    $script:stage = $name
    Write-Host ""
    Write-Host ("===== STAGE: " + $name + " =====") -ForegroundColor Cyan
}

function Exec([string]$what, [scriptblock]$cmd) {
    Write-Host (">> " + $what)
    & $cmd
    if ($LASTEXITCODE -ne 0) { throw ($what + " failed (exit code " + $LASTEXITCODE + ")") }
}

function Wait-Port([int]$port, [int]$seconds) {
    for ($i = 0; $i -lt $seconds; $i++) {
        try {
            $c = New-Object System.Net.Sockets.TcpClient
            $c.Connect("127.0.0.1", $port)
            $c.Close()
            return
        } catch { Start-Sleep -Seconds 1 }
    }
    throw ("Nothing is listening on port " + $port + " after " + $seconds + " seconds")
}

function Run-Suite([string]$name, [string]$file) {
    Write-Host (">> test suite: " + $name)
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $file 2>&1 | Out-String
    Write-Host $out
    if ($out -notmatch "ALL CHECKS PASSED") { throw ("Test suite failed: " + $name) }
}

try {
    Stage "Commit"
    $sha = (git rev-parse --short HEAD).Trim()
    Write-Host ("Commit: " + $sha)
    git log -1 --pretty=format:"%h %s (%an, %ad)"
    $dirty = git status --porcelain
    if ($dirty) { Write-Host "WARNING: there are uncommitted changes (the pipeline builds the working tree)" -ForegroundColor Yellow }
    $tag = $Version + "-" + $sha

    Stage "Check that ports 5001 and 5002 are free"
    $busy = @(Get-NetTCPConnection -LocalPort 5001, 5002 -State Listen -ErrorAction SilentlyContinue)
    if ($busy.Count -gt 0) { throw "Ports 5001/5002 are in use. Stop the local Service A and B first (Ctrl+C in their windows)." }
    if (-not (Test-Path "$root\secrets\jwt-key.txt")) { & "$root\make-secret.cmd" }

    Stage "Build"
    Exec "dotnet build credits-service" { dotnet build "$root\credits-service" -c Release --nologo -v q }
    Exec "dotnet build rental-service" { dotnet build "$root\rental-service" -c Release --nologo -v q }
    Exec "dotnet build ws-client" { dotnet build "$root\tools\ws-client" -c Release --nologo -v q }

    Stage "Start services for the tests"
    $env:Jwt__Key = (Get-Content "$root\secrets\jwt-key.txt" -Raw).Trim()
    $b = Start-Process dotnet -ArgumentList "bin\Release\net10.0\CreditsService.dll" -WorkingDirectory "$root\credits-service" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\evidence\logs\pipeline-credits.out" -RedirectStandardError "$root\evidence\logs\pipeline-credits.err"
    $script:procs += $b
    $a = Start-Process dotnet -ArgumentList "bin\Release\net10.0\RentalService.dll" -WorkingDirectory "$root\rental-service" -PassThru -WindowStyle Hidden -RedirectStandardOutput "$root\evidence\logs\pipeline-rental.out" -RedirectStandardError "$root\evidence\logs\pipeline-rental.err"
    $script:procs += $a
    Wait-Port 5002 40
    Wait-Port 5001 40

    Stage "Test"
    Run-Suite "REST, business rules, capacity" "$root\tests\smoke.ps1"
    Run-Suite "JWT and roles" "$root\tests\security.ps1"
    Run-Suite "SOAP" "$root\tests\soap.ps1"
    $env:WS_TOKEN = (& "$root\tools\make-token.ps1" -User admin1 -Role admin)
    Write-Host ">> test suite: WebSocket"
    $out = & dotnet run --project "$root\tools\ws-client" -c Release --no-build -- selftest 2>&1 | Out-String
    Write-Host $out
    if ($out -notmatch "ALL CHECKS PASSED") { throw "Test suite failed: WebSocket" }

    Stage "Stop the test services"
    foreach ($p in $script:procs) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force } }
    $script:procs = @()

    Stage "Build Docker images"
    Exec "docker build credits-service" { docker build -f "$root\credits-service\Dockerfile" -t ("scm-4289/credits-service:" + $Version) -t ("scm-4289/credits-service:" + $tag) $root }
    Exec "docker build rental-service" { docker build -f "$root\rental-service\Dockerfile" -t ("scm-4289/rental-service:" + $Version) -t ("scm-4289/rental-service:" + $tag) $root }

    Stage "Load images into kind and deploy"
    & "$root\k8s\deploy.ps1" -Tag $tag

    Stage "Verify the deployed services"
    $pf = Start-Process kubectl -ArgumentList "port-forward svc/rental-service 5001:5001 -n scm-4289" -PassThru -WindowStyle Hidden
    $script:procs += $pf
    Wait-Port 5001 30
    Run-Suite "REST against the cluster" "$root\tests\smoke.ps1"

    Write-Host ""
    Write-Host ("PIPELINE SUCCEEDED for commit " + $sha) -ForegroundColor Green
} catch {
    $failed = $true
    Write-Host ""
    Write-Host ("PIPELINE FAILED at stage '" + $script:stage + "': " + $_.Exception.Message) -ForegroundColor Red
} finally {
    foreach ($p in $script:procs) { if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force } }
    Stop-Transcript | Out-Null
}
if ($failed) { exit 1 }
