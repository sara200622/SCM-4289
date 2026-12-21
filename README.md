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
