# Demonstrates a rolling update of rental-service to a new image version.
#   powershell -ExecutionPolicy Bypass -File k8s\rolling-update.ps1 -Tag 1.0.1
param([string]$Tag = "1.0.1")
$ErrorActionPreference = "Stop"
$root = (Resolve-Path "$PSScriptRoot\..").Path
docker build -f "$root\rental-service\Dockerfile" -t ("scm-4289/rental-service:" + $Tag) $root
if ($LASTEXITCODE -ne 0) { throw "docker build failed" }
kind load docker-image ("scm-4289/rental-service:" + $Tag) --name scm-4289
if ($LASTEXITCODE -ne 0) { throw "kind load failed" }
kubectl set image deployment/rental-service rental-service=("scm-4289/rental-service:" + $Tag) -n scm-4289
kubectl rollout status deployment/rental-service -n scm-4289 --timeout=180s
kubectl get pods -n scm-4289
kubectl rollout history deployment/rental-service -n scm-4289
