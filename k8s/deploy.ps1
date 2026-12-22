# Loads the images into the kind cluster and deploys both services. Stops at the first failure.
#   powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1 -Tag 1.0.0
param([string]$Tag = "1.0.0")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path

function Exec([string]$what, [scriptblock]$cmd) {
    Write-Host (">> " + $what) -ForegroundColor Cyan
    & $cmd
    if ($LASTEXITCODE -ne 0) { throw ("FAILED: " + $what + " (exit code " + $LASTEXITCODE + ")") }
}

if (-not (Test-Path "$root\secrets\jwt-key.txt")) { & "$root\make-secret.cmd" }

$clusters = @(& kind get clusters 2>$null)
if ($clusters -notcontains "scm-4289") {
    Exec "Create kind cluster scm-4289" { kind create cluster --name scm-4289 }
}
Exec "Use the cluster" { kubectl config use-context kind-scm-4289 }

Exec "Load credits image into the cluster" { kind load docker-image ("scm-4289/credits-service:" + $Tag) --name scm-4289 }
Exec "Load rental image into the cluster" { kind load docker-image ("scm-4289/rental-service:" + $Tag) --name scm-4289 }

Exec "Create namespace scm-4289" { kubectl apply -f "$root\k8s\namespace.yaml" }

Write-Host ">> Create Secret jwt-secret from secrets\jwt-key.txt" -ForegroundColor Cyan
kubectl create secret generic jwt-secret --from-file=jwt-key="$root\secrets\jwt-key.txt" -n scm-4289 --dry-run=client -o yaml | kubectl apply -f -
if ($LASTEXITCODE -ne 0) { throw "FAILED: create secret" }

Write-Host (">> Apply Deployments and Services with image tag " + $Tag) -ForegroundColor Cyan
(Get-Content "$root\k8s\credits.yaml" -Raw) -replace "image: scm-4289/credits-service:\S+", ("image: scm-4289/credits-service:" + $Tag) | kubectl apply -f -
if ($LASTEXITCODE -ne 0) { throw "FAILED: apply credits.yaml" }
(Get-Content "$root\k8s\rental.yaml" -Raw) -replace "image: scm-4289/rental-service:\S+", ("image: scm-4289/rental-service:" + $Tag) | kubectl apply -f -
if ($LASTEXITCODE -ne 0) { throw "FAILED: apply rental.yaml" }

Exec "Wait for credits-service" { kubectl rollout status deployment/credits-service -n scm-4289 --timeout=180s }
Exec "Wait for rental-service" { kubectl rollout status deployment/rental-service -n scm-4289 --timeout=180s }
Exec "Show pods and services" { kubectl get pods,svc -n scm-4289 }
Write-Host "DEPLOY OK" -ForegroundColor Green
