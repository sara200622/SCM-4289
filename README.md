# SCM-4289 - Rental / Rental credits

- Assignment number (N): 4289
- Project: Equipment: Rental (Service A) / Rental credits (Service B)
- Initial capacities: 4289-R1 = 4309, 4289-R2 = 4314, 4289-R3 = 4319
- Business rule: credits = quantity x days; rental days from 1 to 4
- Namespace: scm-4289

(More sections are added as each task is completed.)

## Run locally
1. `run-credits-service.cmd`  (Service B, gRPC on port 5002)
2. `run-rental-service.cmd`   (Service A, REST on port 5001). On first start it creates `secrets\jwt-key.txt`
   (random signing key, ignored by Git) and passes it to the service as the environment variable `Jwt__Key`.
3. Tests:
   - `powershell -ExecutionPolicy Bypass -File tests\smoke.ps1`
   - `powershell -ExecutionPolicy Bypass -File tests\security.ps1`

## Token generation (dummy accounts)
```
powershell -ExecutionPolicy Bypass -File tools\make-token.ps1 -User alice -Role user
powershell -ExecutionPolicy Bypass -File tools\make-token.ps1 -User admin1 -Role admin
```
Use it as `Authorization: Bearer <token>`. Tokens are HS256 JWTs checked for signature, expiry, issuer and audience.
PUT, DELETE and `/api/admin/reset` need the `admin` role (a valid user token gets HTTP 403).

## WebSocket (Service A)
Endpoint: `ws://localhost:5001/ws`. The handshake needs the header `Authorization: Bearer <token>` (401 without it).
Client messages (JSON): `{"action":"subscribe","resourceId":"4289-R1"}` or `{"action":"unsubscribe","resourceId":"4289-R1"}`.
Replies: `subscribed` / `unsubscribed` or `{"type":"error","message":"..."}`.
After a successful REST create, update or cancel, subscribers of that resource receive
`{"type":"RentalCreated|RentalUpdated|RentalCancelled","transactionId":"...","resourceId":"...","remainingCapacity":N}`.

- Console client: `run-ws-listener.cmd 4289-R1` (leave it open, then use the REST API in another window).
- Automated test: `run-ws-selftest.cmd`

## SOAP 1.1 (Service A)
- Endpoint: `POST http://localhost:5001/soap`, WSDL: `http://localhost:5001/soap?wsdl` (source file: `contracts/availability.wsdl`).
- Operation `GetAvailability` is read-only; Service A asks Service B over gRPC.
- Errors are SOAP Faults sent with HTTP 500 (`soap:Client` for a bad request or unknown resource,
  `soap:VersionMismatch` for SOAP 1.2, `soap:Server` when Service B is down).
- SOAP has no JWT because it must stay internal (cluster only, reached with `kubectl port-forward`).
- Executable XML requests: `soap/get-availability.xml` and `soap/invalid-resource.xml`
```
curl.exe -s -X POST http://localhost:5001/soap -H "Content-Type: text/xml; charset=utf-8" -H "SOAPAction: urn:scm-4289:availability/GetAvailability" --data-binary "@soap/get-availability.xml"
curl.exe -s -X POST http://localhost:5001/soap -H "Content-Type: text/xml; charset=utf-8" -H "SOAPAction: urn:scm-4289:availability/GetAvailability" --data-binary "@soap/invalid-resource.xml"
```
- Automated test: `powershell -ExecutionPolicy Bypass -File tests\soap.ps1`
- Implementation note: the SOAP 1.1 envelope handling is written by hand with System.Xml.Linq (no CoreWCF), to keep the code small.

## API documentation (OpenAPI / Swagger)
- File: `contracts/openapi.yaml` (request and response examples included)
- With Service A running: Swagger UI at `http://localhost:5001/swagger`, raw file at `http://localhost:5001/openapi.yaml`.
  Use the Authorize button with a token from `tools\make-token.ps1`.

## Tests
All suites need Service B and Service A running.
- `run-all-tests.cmd` runs the REST, JWT/roles, SOAP and WebSocket suites and saves labelled logs in `evidence\logs`.
- `powershell -ExecutionPolicy Bypass -File tests\grpc-failure.ps1` is the gRPC failure test. It asks you to stop and restart Service B,
  and checks that failed operations return 503 and leave the state unchanged.
- Business-rule boundaries (days 0, 1, 4, 5), insufficient capacity and duplicate cancel are in `tests\smoke.ps1`.

## Sources of external code and tools
- ASP.NET Core, Grpc.AspNetCore / Grpc.Net.Client / Google.Protobuf / Grpc.Tools, Microsoft.AspNetCore.Authentication.JwtBearer (NuGet packages).
- Swagger UI (swagger-ui-dist 5.17.14) loaded from the jsDelivr CDN for the `/swagger` page.
- The code and tests were written with the help of an AI assistant (Claude, by Anthropic), then run, tested and reviewed by the author.

## Docker (Task 6a)
Two Dockerfiles (multi-stage, built from the repository root): `credits-service/Dockerfile` and `rental-service/Dockerfile`.
Images are version tagged `scm-4289/credits-service:1.0.0` and `scm-4289/rental-service:1.0.0`.
1. `docker-build.cmd` builds both images
2. `docker-run.cmd` runs both containers on the network `scm-4289-net` (stop the local services first).
   Service A finds Service B at `http://credits-service:5002` (variable `Services__B__Url`) and gets the signing key from `Jwt__Key`.
3. `docker-verify.cmd` runs the REST/gRPC test against the containers and saves `evidence\logs\05-docker-containers.log`.
   The test only passes if Service A talks to Service B inside the Docker network.
4. `docker-stop.cmd` removes the containers.

## Kubernetes (Task 6b)
Local cluster with kind (`kind create cluster --name scm-4289`), namespace `scm-4289`.
- `k8s/namespace.yaml`, `k8s/credits.yaml`, `k8s/rental.yaml` (Deployment + Service each, ClusterIP, readiness/liveness probes).
- The runtime address of Service B is the Kubernetes DNS name `http://credits-service:5002`.
- The JWT key is a Secret (`jwt-secret`) created by `k8s/deploy.ps1` from `secrets\jwt-key.txt` (`k8s/secret.example.yaml` is only a template).
- gRPC and SOAP are not exposed outside the cluster. Reach Service A with `kubectl port-forward svc/rental-service 5001:5001 -n scm-4289`.
- Deploy: `powershell -ExecutionPolicy Bypass -File k8s\deploy.ps1`
- Pod replacement: `k8s\pod-replacement.ps1`. Rolling update: `k8s\rolling-update.ps1 -Tag 1.0.1`.
- Each service has one replica because the data is kept in memory.

## Local CI/CD pipeline (Task 6c)
`run-pipeline.cmd` (manual trigger) runs `ci/pipeline.ps1` on the current Git commit:
build, test (REST, JWT, SOAP, WebSocket), build the images, load them into kind, deploy, and verify through port-forward.
It stops at the first failure and writes the log to `evidence\logs\pipeline-<time>.log`.
