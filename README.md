# SCM-4289 - Rental / Rental credits

- Assignment number (N): 4289
- Project: Equipment: Rental (Service A) / Rental credits (Service B)
- Initial capacities: 4289-R1 = 4309, 4289-R2 = 4314, 4289-R3 = 4319
- Business rule: credits = quantity x days; rental days from 1 to 4
- Namespace: scm-4289

(More sections are added as each task is completed.)

## Run locally
1. `run-credits-service.cmd`  (Service B, gRPC on port 5002)
2. `run-rental-service.cmd`   (Service A, REST on port 5001)
3. `powershell -ExecutionPolicy Bypass -File tests\smoke.ps1`
