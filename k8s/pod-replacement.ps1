# Demonstrates pod replacement: delete the rental pod and watch Kubernetes create a new one.
$ErrorActionPreference = "Stop"
kubectl get pods -n scm-4289
kubectl delete pod -l app=rental-service -n scm-4289
kubectl wait --for=condition=Ready pod -l app=rental-service -n scm-4289 --timeout=120s
kubectl get pods -n scm-4289
