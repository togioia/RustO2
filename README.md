<p align="center">
  <img src="docs/assets/logo.svg" width="120" alt="RustO2 logo" />
</p>

<h1 align="center">RustO2</h1>

<p align="center">
  <strong>A high-performance Rust re-implementation of the WSO2 gateway core.</strong><br/>
  OAuth2 · Ed25519 JWT · JWKS · rate limiting · circuit breaking · Prometheus · Grafana
</p>

<p align="center">
  <a href="https://github.com/togioia/RustO2/actions/workflows/ci.yml"><img src="https://github.com/togioia/RustO2/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache--2.0-blue.svg" alt="License"></a>
  <img src="https://img.shields.io/badge/rust-1.99-orange.svg" alt="Rust 1.99">
  <img src="https://img.shields.io/badge/docker-distroless-2496ED.svg" alt="Distroless">
</p>

<p align="center"><a href="README.it.md">Italiano</a></p>

---

## Why RustO2?

WSO2's integration stack is built around a powerful set of ideas: a mediation
pipeline, per-API security policies, throttling, endpoint resilience and
observability. RustO2 rebuilds the *core* of that model in Rust as a focused,
cloud-native experiment:

- **No application server, no OSGi, no management console.** Two static binaries,
  YAML configuration and a container.
- **No garbage collector.** Request handling is ownership-based, so there are no
  GC pauses to pollute tail latency.
- **Streaming by default for native routes.** Request and response bodies are
  piped through the gateway without being buffered; WSO2 artifact routes buffer
  only as much as mediation needs, within `artifacts.max_body_bytes`.
- **Security without shared secrets.** `rusto2-is` signs Ed25519 JWTs and
  publishes the public key as JWKS; `rusto2-gw` verifies tokens locally.

This is **not** a WSO2 fork and contains no WSO2 code. It is an independent
implementation whose target is **behavioral parity with the WSO2 API Manager
Gateway/Key Manager core**, plus a practical subset of Micro Integrator
mediation. It now imports APIM `api.yaml` definitions, Synapse `<api>`/sequence
XML and CAR packages, and executes a growing mediator subset. The honest gap
analysis and milestone plan live in
[docs/WSO2_PARITY.md](docs/WSO2_PARITY.md); the supported Synapse subset is
documented in [docs/SYNAPSE.md](docs/SYNAPSE.md).

## What is implemented

| WSO2 concept | RustO2 implementation |
|---|---|
| WSO2 artifacts | APIM `api.yaml`, Synapse `<api>`/`<sequence>` XML and `.car` ZIP import |
| Synapse mediation subset | `rusto2-synapse`: `log`, `property`, `filter`, `switch`, `payloadFactory`, `enrich`, `call`, `send`, `respond`, `header`, `drop`, named sequences/endpoints and fault sequences |
| API Gateway / reverse proxy | `rusto2-gw`: axum server, streaming reqwest proxy for native routes |
| Per-API security policy | Declarative routes in `rusto2.yaml` with method allowlists, JWT and scopes |
| Key manager / OAuth2 token service | `rusto2-is`: `client_credentials`, Ed25519 JWTs, JWKS, discovery, RFC 7662/7009 |
| JWT validation at the gateway | Axum middleware with in-memory JWKS cache and key rotation refresh |
| Throttling | Pluggable DashMap or Redis token bucket per `client_id` or client IP |
| Token lifecycle | `jti` blocklist with TTL, opt-in introspection and a short gateway cache |
| Endpoint circuit breaker | Per-route closed / open / half-open state machine |
| Observability | JSON logs, request correlation, Prometheus metrics, Grafana dashboard |
| Deployment | Multi-stage distroless images, Docker Compose demo, Helm chart with probes/HPA/PDB |

### Feature checklist

- [x] APIM API definition import: context/version, operations, scopes, endpoint
- [x] Synapse `<api>` import with URI templates and in/out/fault sequences
- [x] CAR package loading with size limits and explicit unsupported-artifact warnings
- [x] Mediation engine: `log`, `property`, `filter`, `switch`, `payloadFactory`,
      `enrich`, `call`, `send`, `respond`, `header`, `drop`, named sequences/endpoints
- [x] Explicit failure on unsupported mediators, endpoints and security schemes
- [x] Per-route allowlisted methods, upstream and strip-prefix policies
- [x] Streaming request/response proxying with connection pooling
- [x] `X-Forwarded-For`, `X-Forwarded-Host`, `X-Forwarded-Proto`
- [x] `X-RustO2-Request-Id` + `X-Request-Id` correlation end to end
- [x] OAuth2 `POST /oauth2/token` (form or JSON, Basic or body credentials)
- [x] Ed25519 key generation or PEM loading, `kid` thumbprint, JWKS ETag
- [x] JWT signature, `iss`, `aud`, `exp`, `nbf` and scope validation
- [x] Token-bucket rate limiting with `429`, `X-RateLimit-*`, `Retry-After`
- [x] Pluggable quota backend: in-process DashMap or distributed Redis Lua
- [x] RFC 7662 introspection, RFC 7009 revocation and gateway-side revocation cache
- [x] Circuit breaker with `503` fail-fast and half-open recovery
- [x] Prometheus counters, histograms and in-flight gauge on `/metrics`
- [x] Structured JSON logs with request id, route, status and latency
- [x] Docker Compose stack with httpbin, Redis, Prometheus and Grafana
- [x] Helm chart with probes, HPA, PDB, NetworkPolicy and ServiceMonitor
- [x] cargo-audit/cargo-deny, SBOM, cosign signing and SLSA provenance
- [x] Unit tests, property tests, cargo-fuzz, end-to-end smoke script and CI
- [x] Native benchmark harness with CPU pinning, open-loop latency and charts

## Architecture

```mermaid
flowchart LR
    C["Client"]
    IS["rusto2-is<br/>OAuth2 + Ed25519 + JWKS<br/>:9000"]
    GW["rusto2-gw<br/>policy engine + streaming proxy<br/>:8080"]
    SYN["rusto2-synapse<br/>APIM/Synapse/CAR + mediators"]
    R[("Redis<br/>distributed quotas")]
    B["Backend<br/>httpbin :8080"]
    P["Prometheus<br/>:9090"]
    G["Grafana<br/>:3000"]

    SYN -->|"artifact routes"| GW
    C -->|"1. POST /oauth2/token"| IS
    IS -->|"2. signed JWT"| C
    C -->|"3. Bearer JWT"| GW
    GW -->|"4. GET /.well-known/jwks.json"| IS
    GW -->|"5. verify signature + scope"| GW
    GW <-->|"6. token bucket (Lua)"| R
    GW -->|"7. RFC 7662 (if enabled)"| IS
    GW -->|"8. stream request"| B
    B -->|"9. stream response"| GW
    GW -->|"10. response + X-RustO2-Request-Id"| C
    GW -.->|"/metrics"| P
    P --> G
```

```mermaid
sequenceDiagram
    autonumber
    participant C as Client
    participant IS as rusto2-is
    participant GW as rusto2-gw
    participant B as Backend

    C->>IS: POST /oauth2/token (client_credentials)
    IS-->>C: Ed25519 JWT (sub, exp, iss, scope)
    C->>GW: GET /api/resource (Authorization: Bearer ...)
    GW->>IS: GET /.well-known/jwks.json (cached)
    GW->>GW: verify JWT + required scope + token bucket
    GW->>B: proxy request (streaming)
    B-->>GW: response (streaming)
    GW-->>C: 200 + X-RustO2-Request-Id
```

### WSO2 artifact compatibility

Artifacts are loaded at startup from `artifacts.paths`. Each resource becomes a
route with the WSO2 path shape `/context/version/resource`, and is executed by
the Synapse mediation engine. Native `rusto2.yaml` routes keep the streaming
proxy path.

| Artifact | What is imported |
|---|---|
| APIM `api.yaml` | name, context, version, lifecycle state, endpoint, operations, HTTP verbs and OAuth2 scopes |
| OpenAPI with `x-wso2-*` | base path, server/endpoint URLs, operations and scopes |
| Synapse `<api>` | resources, URI templates, in/out/fault sequences and named sequence/endpoint references |
| Synapse `<sequence>` / `<endpoint>` | named definitions used by API sequences |
| `.car` | ZIP scan for the artifact types above; proxy services, tasks and stores are reported as unsupported |

The demo loads one APIM definition and one Synapse API:

```bash
TOKEN=$(curl -s -X POST http://localhost:9000/oauth2/token \
  -H 'Content-Type: application/x-www-form-urlencoded' \
  --data-urlencode grant_type=client_credentials \
  --data-urlencode client_id=demo-client \
  --data-urlencode client_secret=demo-secret \
  --data-urlencode 'scope=read write' \
  | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')

# APIM api.yaml: GET /pizzashack/1.0.0/get
curl -i -H "Authorization: Bearer $TOKEN" \
  http://localhost:8080/pizzashack/1.0.0/get

# Synapse <api>: property -> filter -> switch -> payloadFactory -> outSequence
curl -i -H "Authorization: Bearer $TOKEN" \
  http://localhost:8080/demo/1.0.0/items/42

# Synapse call through a named endpoint + outSequence
curl -i -H "Authorization: Bearer $TOKEN" \
  http://localhost:8080/demo/1.0.0/anything/foo
```

`examples/wso2/build-car.sh` packages the same artifacts as a `.car`; point
`artifacts.paths` at the archive to exercise the CAR loader.

Unsupported mediators fail **at startup** with the mediator name and XML
location. Unsupported artifact types inside a CAR are logged and skipped; the
loaded APIs still start, which matches a partial deployment better than a silent
drop. See [docs/SYNAPSE.md](docs/SYNAPSE.md) for the exact mediator and
expression subset.

### Security model

1. On startup the gateway fetches the JWKS from `rusto2-is` (and keeps retrying if
   the identity server is still booting).
2. Every protected request is checked against a `kid`-selected Ed25519 key.
   Signature, issuer, audience, expiry and not-before are validated.
3. The route's required scopes must be a subset of the token's `scope` claim.
4. An unknown `kid` triggers a rate-limited JWKS refresh, so key rotation works
   without a gateway restart.
5. Failed refreshes keep the last known-good keys: a short identity-server
   outage does not take the data plane down.

### Traffic and resilience

- **Token bucket.** Each `(route, client_id)` or `(route, IP)` key has a bucket
  with `rps` refill and `burst` capacity. The default in-memory backend shards
  state with DashMap; the Redis backend runs the refill atomically in Lua so all
  gateway replicas share the same quota. If Redis is down, `fail_open` decides
  between availability and strict quota (`503`).
- **429 responses** include `X-RateLimit-Limit`, `X-RateLimit-Remaining` and
  `Retry-After`; the request never reaches the backend. `X-RateLimit-Limit` is
  the bucket capacity (`burst`), while `rps` is the sustained refill rate.
- **Revocation.** Protected routes can opt into `revocation_check`. The gateway
  caches RFC 7662 introspection results for a few seconds, so a revoked `jti`
  stops working without paying an identity round trip on every request. Routes
  without the flag keep the pure local-JWKS fast path.
- **Circuit breaker.** Five consecutive upstream errors (configurable) open the
  route circuit. Requests fail fast with `503` and `Retry-After`. After the
  recovery window, a single half-open probe decides whether to close or reopen.

## Quick start

Requirements: Docker with Compose v2. Nothing else.

```bash
git clone https://github.com/togioia/RustO2.git
cd RustO2
docker compose up -d --build
./scripts/demo.sh
```

Then open:

| Service | URL | Credentials |
|---|---|---|
| Gateway | http://localhost:8080 | JWT from `rusto2-is` |
| Identity server | http://localhost:9000 | demo client below |
| Prometheus | http://localhost:9090 | — |
| Grafana | http://localhost:3000 | `admin` / `admin` |
| httpbin (direct) | http://localhost:8081 | — |
| Redis | internal only (`redis:6379`) | — |

Demo clients (override with environment variables):

| client_id | client_secret | scopes |
|---|---|---|
| `demo-client` | `demo-secret` | `read`, `write`, `admin` |
| `readonly-client` | `readonly-secret` | `read` |
| `gateway-client` | `gateway-secret` | `introspect` (used by the gateway) |

> The demo secrets are intentionally public. Replace them via
> `RUSTO2_DEMO_SECRET` / `RUSTO2_READONLY_SECRET` / `RUSTO2_GATEWAY_SECRET`
> before exposing anything.

## curl cookbook

### 1. Get an access token

```bash
TOKEN=$(curl -s -X POST http://localhost:9000/oauth2/token \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -d "grant_type=client_credentials" \
  -d "client_id=demo-client" \
  -d "client_secret=demo-secret" \
  -d "scope=read write" | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')

echo "${TOKEN:0:40}..."
```

HTTP Basic is supported too:

```bash
curl -u demo-client:demo-secret \
  -d "grant_type=client_credentials&scope=read" \
  http://localhost:9000/oauth2/token
```

### 2. Call a protected API

```bash
curl -i -H "Authorization: Bearer $TOKEN" \
  "http://localhost:8080/api/get?hello=rusto2"
```

The gateway forwards the request to httpbin with the original body streamed and
adds the correlation and forwarding headers:

```http
HTTP/1.1 200 OK
x-rusto2-request-id: 0192f0a1-7c3e-7b1a-9a2e-5f2b1c3d4e5f
```

### 3. Exercise security policies

```bash
# 401: no token
curl -i http://localhost:8080/api/get

# 403: read-only client on a write-scoped route
READONLY_TOKEN=$(curl -s -X POST http://localhost:9000/oauth2/token \
  -d "grant_type=client_credentials" \
  -d "client_id=readonly-client" \
  -d "client_secret=readonly-secret" \
  | sed -n 's/.*"access_token":"\([^"]*\)".*/\1/p')
curl -i -H "Authorization: Bearer $READONLY_TOKEN" \
  http://localhost:8080/admin/get

# 405: POST is not allowed on /public
curl -i -X POST http://localhost:8080/public/get

# 200: anonymous route
curl -i http://localhost:8080/public/get
```

### 4. See the rate limiter

```bash
for i in $(seq 1 15); do
  curl -s -o /dev/null -w "%{http_code}\n" http://localhost:8080/public/get
done
```

With `rps: 10` and `burst: 10`, the first requests succeed and the rest return:

```http
HTTP/1.1 429 Too Many Requests
x-ratelimit-limit: 10
x-ratelimit-remaining: 0
retry-after: 1
```

### 5. Inspect JWKS and metrics

```bash
curl -s http://localhost:9000/.well-known/jwks.json | python -m json.tool
curl -s http://localhost:9000/.well-known/openid-configuration | python -m json.tool
curl -s http://localhost:8080/metrics | grep '^rusto2_'
```

Decoded JWT payload:

```json
{
  "sub": "demo-client",
  "iss": "http://localhost:9000",
  "aud": "rusto2",
  "exp": 1790000000,
  "iat": 1789996400,
  "nbf": 1789996400,
  "jti": "0192f0a1-7c3e-7b1a-9a2e-5f2b1c3d4e5f",
  "scope": "read write",
  "client_id": "demo-client"
}
```

### 6. Introspect and revoke a token

```bash
# Introspection (RFC 7662) uses the gateway-client credentials.
curl -s -u gateway-client:gateway-secret \
  -d "token=$TOKEN" \
  http://localhost:9000/oauth2/introspect

# Revoke the token as its owner (RFC 7009).
curl -s -o /dev/null -w "%{http_code}\n" \
  -u demo-client:demo-secret \
  -d "token=$TOKEN" \
  http://localhost:9000/oauth2/revoke

# The introspection endpoint now returns active=false.
curl -s -u gateway-client:gateway-secret \
  -d "token=$TOKEN" \
  http://localhost:9000/oauth2/introspect
```

`/admin` has `revocation_check: true`, so after the gateway's 5-second cache
window a revoked token gets `401`. `/api` keeps the fast local-JWKS path and does
not call introspection, which is the trade-off exposed by the per-route flag.

## Configuration

### `rusto2.yaml` — gateway

```yaml
server:
  listen: 0.0.0.0:8080
  trust_proxy: false          # honour X-Forwarded-For for the client IP
  request_timeout_secs: 30
  connect_timeout_secs: 5
  pool_max_idle_per_host: 256

identity:
  issuer: http://localhost:9000
  audience: rusto2
  jwks_url: http://localhost:9000/.well-known/jwks.json
  refresh_secs: 300
  leeway_secs: 15
  introspection_url: http://localhost:9000/oauth2/introspect
  introspection_client_id: gateway-client
  introspection_client_secret: ${RUSTO2_GATEWAY_SECRET:-gateway-secret}
  revocation_cache_secs: 5
  revocation_fail_open: true

rate_limiting:
  backend: memory             # memory | redis
  redis_url: redis://127.0.0.1:6379/0
  key_prefix: "rusto2:ratelimit:"
  fail_open: true

artifacts:
  paths:
    - ./examples/wso2/apim
    - ./examples/wso2/synapse
  auth: jwt                   # security for plain Synapse <api> resources
  scopes: []
  revocation_check: false
  max_body_bytes: 2097152     # mediated routes buffer up to this limit
  default_upstream: http://httpbin:8080

routes:
  - name: httpbin
    prefix: /api
    upstream: http://httpbin:8080
    strip_prefix: true
    methods: [GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS]
    auth:
      mode: jwt                 # jwt | none
      scopes: [read]
    rate_limit:
      rps: 100
      burst: 200
      key: client               # client | ip
    circuit_breaker:
      failure_threshold: 5
      recovery_secs: 10

  - name: admin
    prefix: /admin
    upstream: http://httpbin:8080
    strip_prefix: true
    methods: [GET]
    auth:
      mode: jwt
      scopes: [write]
      revocation_check: true
    rate_limit:
      rps: 30
      burst: 60
      key: client
```

Routes are matched by longest prefix on segment boundaries, so `/api/v2` can
override `/api`. The method allowlist is enforced **before** authentication and
returns `405` with an `Allow` header.

### `rusto2-is.yaml` — identity server

```yaml
token:
  issuer: http://localhost:9000
  audience: rusto2
  ttl_secs: 3600

keys:
  private_key_path: ./data/ed25519.pem
  generate_if_missing: true

revocation:
  max_ttl_secs: 86400

clients:
  - client_id: demo-client
    client_secret: ${RUSTO2_DEMO_SECRET:-demo-secret}
    scopes: [read, write, admin]
  - client_id: gateway-client
    client_secret: ${RUSTO2_GATEWAY_SECRET:-gateway-secret}
    scopes: [introspect]
```

If the PEM file is absent and `generate_if_missing` is true, a new Ed25519
PKCS#8 key is generated with mode `0600`. `${VAR}` and `${VAR:-default}` are
expanded from the environment.

### Environment overrides

| Variable | Service | Purpose |
|---|---|---|
| `RUSTO2_CONFIG` | both | Path to the YAML file |
| `RUSTO2_ARTIFACTS_DIR` | gateway | Base directory for WSO2 artifacts in containers |
| `RUSTO2_GW_LISTEN` | gateway | Override listen address |
| `RUSTO2_ISSUER` | gateway | Expected JWT issuer |
| `RUSTO2_JWKS_URL` | gateway | Internal JWKS URL |
| `RUSTO2_RATE_LIMIT_RPS` | gateway | Override every route's `rps`; `0` disables limiting |
| `RUSTO2_RATE_LIMIT_BURST` | gateway | Override every route's burst |
| `RUSTO2_RATE_LIMIT_BACKEND` | gateway | `memory` or `redis` |
| `RUSTO2_REDIS_URL` | gateway | Redis URL for distributed quotas |
| `RUSTO2_RATE_LIMIT_PREFIX` | gateway | Redis key namespace |
| `RUSTO2_RATE_LIMIT_FAIL_OPEN` | gateway | Allow traffic when Redis is unavailable |
| `RUSTO2_INTROSPECTION_URL` | gateway | RFC 7662 endpoint |
| `RUSTO2_GATEWAY_CLIENT_ID` | gateway | Client id used for introspection |
| `RUSTO2_GATEWAY_SECRET` | both | Gateway introspection client secret |
| `RUSTO2_REVOCATION_CACHE_SECS` | gateway | Introspection result cache TTL |
| `RUSTO2_REVOCATION_FAIL_OPEN` | gateway | Allow traffic when introspection fails |
| `RUSTO2_IS_LISTEN` | identity | Override listen address |
| `RUSTO2_ISSUER` | identity | Override the issuer placed in tokens |
| `RUSTO2_AUDIENCE` | identity | Override the JWT audience |
| `RUSTO2_KEY_PATH` | identity | Override private key path |
| `RUST_LOG` | both | `tracing` filter, e.g. `info,rusto2_gw=debug` |

## Observability

Logs are single-line JSON on stdout, including the correlation id:

```json
{"timestamp":"2026-11-11T10:00:00.000Z","level":"INFO","message":"request completed","status":200,"latency_ms":0.84,"target":"rusto2_common::telemetry","span":{"method":"GET","path":"/api/get","request_id":"01a1caa8-570b-767a-99b2-ec74f316b80b","name":"http.request"}}
```

Metrics exposed by the gateway:

| Metric | Type | Labels |
|---|---|---|
| `rusto2_http_requests_total` | counter | `route`, `method`, `status` |
| `rusto2_http_request_duration_seconds` | histogram | `route` |
| `rusto2_auth_failures_total` | counter | `reason`, `route` |
| `rusto2_rate_limited_total` | counter | `route` |
| `rusto2_rate_limit_errors_total` | counter | `route`, `backend` |
| `rusto2_circuit_open_total` | counter | `route` |
| `rusto2_circuit_rejected_total` | counter | `route` |
| `rusto2_revocation_errors_total` | counter | `route` |
| `rusto2_upstream_errors_total` | counter | `route` |
| `rusto2_gateway_inflight` | gauge | — |
| `rusto2_identity_tokens_issued_total` | counter | `client` |
| `rusto2_identity_token_errors_total` | counter | `reason` |
| `rusto2_identity_introspections_total` | counter | `result` |
| `rusto2_identity_revocations_total` | counter | — |

The Grafana dashboard is provisioned automatically from
`deploy/grafana/dashboards/rusto2.json`. Prometheus alert rules for auth failure
spikes, quota-backend errors, open circuits, upstream errors and introspection
failures live in `deploy/prometheus/alerts.yml`.

## Performance

### Benchmark setup

Measured on 11 November 2026 against the v0.3.0 tree on a WSL2 Ubuntu 22.04
host with 8 vCPUs and 16 GB of RAM. The gateway and identity server are the
static musl binaries that ship in the distroless images, executed natively. The
backend is `go-httpbin 2.26.0` and the load generator is `oha 1.16.0` over
HTTP/1.1 keep-alive.

The three processes are CPU-pinned: backend on 2 vCPUs, gateway on 4, load
generator on 2. Every number is the median of 3 repetitions, never the best
run. Throughput is measured closed-loop; added latency is measured open-loop
with `--latency-correction`, so queueing is visible instead of hidden. Rate
limiting is disabled for throughput runs.

![Throughput vs concurrency](docs/assets/bench/throughput-vs-concurrency.svg)

| 64 connections | Req/s | p50 | p99 | p99.9 |
|---|---:|---:|---:|---:|
| Direct httpbin (no gateway, 2 vCPU) | 18 364 | 2.98 ms | 10.7 ms | 14.4 ms |
| Gateway internals (`/healthz`, no upstream) | **54 091** | 1.09 ms | 4.46 ms | 8.59 ms |
| Streaming proxy, no JWT | 13 129 | 4.34 ms | 13.4 ms | 18.7 ms |
| Streaming proxy + Ed25519 JWT | 9 577 | 6.39 ms | 14.9 ms | 23.3 ms |

The gateway's own endpoint reaches 54 000 req/s, so the middleware stack is not
the limit: the proxy hop itself — two TCP legs, streaming in both directions,
the reqwest connection pool — is what costs CPU. The backend alone tops out at
~18 400 req/s on 2 pinned vCPUs, but the proxy rows plateau below that because
the gateway saturates first: 13 100 req/s without JWT and 9 577 with JWT on
4 vCPUs. That is ~2 400 req/s per vCPU with full authentication, and a
saturation point around 10 000 req/s.

### Added latency at a fixed rate

![Added latency at a fixed arrival rate](docs/assets/bench/latency-vs-load.svg)

| Target | System | Achieved | p50 | p99 |
|---:|---|---:|---:|---:|
| 2 000 req/s | direct | 2 000 | 0.56 ms | 0.87 ms |
| 2 000 req/s | + JWT | 1 999 | 0.86 ms | 1.50 ms |
| 5 000 req/s | direct | 4 999 | 0.52 ms | 1.10 ms |
| 5 000 req/s | + JWT | 4 999 | 0.94 ms | 2.43 ms |
| 10 000 req/s | + JWT | 9 763 | 352 ms | 504 ms |

At 5 000 req/s the full authentication path — signature, issuer, audience,
expiry and scope, with the JWKS cached — costs **+0.42 ms at p50 and +1.33 ms
at p99**. The last row is the saturation knee: the gateway is past capacity on
4 vCPUs and the queue explodes, while 9 763 req/s still complete.

### What each policy costs

![Policy cost at a fixed rate](docs/assets/bench/feature-cost.svg)

| Added on top of | p50 | p99 |
|---|---:|---:|
| JWT validation (vs direct) | +0.42 ms | +1.33 ms |
| In-memory token bucket (vs JWT) | +0.08 ms | +2.7 ms |
| Redis token bucket (vs in-memory) | +1.24 ms | +1.9 ms |
| APIM `api.yaml` through the mediation engine | ~-5% req/s, +0.5 ms | — |
| Synapse `<api>` in/out sequence | ~-10% req/s, +0.6 ms | — |

The in-memory quota is effectively free. Redis is the cost of sharing quotas
across gateway replicas, and the 1.2 ms delta here includes Docker Desktop's
port proxy. Mediated routes pay 5-10% of throughput to buffer the body and run
`property`, `filter`, `switch`, `enrich` and `payloadFactory`; native routes
keep streaming.

### Footprint

![Start time, memory and image size](docs/assets/bench/footprint.svg)

| | Cold start | Idle RSS | Image |
|---|---:|---:|---:|
| `rusto2-gw` (with WSO2 artifacts) | **7 ms** | **7.9 MiB** | **10.7 MB** |
| `rusto2-is` | **7 ms** | **4.3 MiB** | **6.3 MB** |
| WSO2 APIM 4.5.0 (reference) | 79 s | 1 418 MiB | 1 237 MB |

The WSO2 row is a footprint reference, not a feature comparison: APIM ships the
publisher, developer portal, key manager and a full mediation runtime. It is
there to make the trade-off explicit, roughly 11 000x faster to start, 180x
smaller in memory and 116x smaller as an image.

There is no JVM heap, no GC and no warm-up phase, so latency stays bounded
under concurrency instead of showing collection pauses. On the native streaming
route an 8 MiB request body costs +0.04 ms p50 and +0.1 MiB of RSS compared
with 1 KiB — the body is never buffered.

### Soak and allocator tuning

A 300-second run at 5 000 req/s exposes a trade-off that short benchmarks miss.
With the compose default `MIMALLOC_PURGE_DELAY=0`, RSS stays at 13-20 MiB but
p99 rose to 537 ms; with `MIMALLOC_PURGE_DELAY=10000`, p99 was 11 ms and RSS
stayed at 15-23 MiB. If you run RustO2 at sustained load, start with a nonzero
purge delay and watch both metrics. See
[docs/BENCHMARKS.md](docs/BENCHMARKS.md#soak-and-the-allocator-trade-off).

Reproduce:

```bash
bash bench/setup.sh --build
bash bench/run_coldstart.sh
bash bench/run_e2e.sh
bash bench/run_soak.sh
python3 bench/report.py
python3 bench/charts.py
```

The harness runs the services natively with `taskset`; no Compose stack needed.
Raw runs, methodology, the allocator A/B, the WSO2 reference and the caveats
live in [docs/BENCHMARKS.md](docs/BENCHMARKS.md). The `Benchmark` GitHub Actions
workflow still runs the containerized path on every release tag and uploads the
raw report as an artifact.

These are orders of magnitude, not a vendor benchmark: the load generator and
the services share one WSL2 host, and the host also runs unrelated containers.
The absolute RPS is indicative; the paired comparisons that share a run are the
stable part.

## Kubernetes

A production-minded Helm chart lives in `deploy/helm/rusto2`: ConfigMaps for the
routes and clients, Secret/PVC handling for the signing key, liveness and
readiness probes, gateway HPA, PodDisruptionBudgets, NetworkPolicies and an
optional ServiceMonitor. The chart does not deploy a backend or Redis; point its
values at your own services.

```bash
helm upgrade --install rusto2 deploy/helm/rusto2 \
  --namespace rusto2 --create-namespace
kubectl -n rusto2 port-forward svc/rusto2-gw 8080:8080
```

See [docs/KUBERNETES.md](docs/KUBERNETES.md) for image loading, HPA, key
sharing, Redis quotas and revocation settings.

## Supply chain

On a `v*` tag, the release workflow builds the two images, publishes them to
GHCR, generates SPDX SBOMs with Syft, signs the image digests keyless with
cosign and attaches SLSA build provenance. CI also runs `cargo-audit`
(non-blocking advisory scan) and `cargo-deny` (blocking policy gate).

```bash
cosign verify ghcr.io/togioia/rusto2-gw:0.3.0 \
  --certificate-identity-regexp 'https://github.com/togioia/RustO2/.github/workflows/release.yml@.*' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com

gh attestation verify oci://ghcr.io/togioia/rusto2-gw:0.3.0 \
  --repo togioia/RustO2
```

See [docs/SUPPLY_CHAIN.md](docs/SUPPLY_CHAIN.md) for the full policy, SBOM
artifacts and verification commands.

## Testing

```bash
cargo test --workspace --all-targets   # unit tests
cargo clippy --workspace --all-targets -- -D warnings
./scripts/smoke.sh                     # end-to-end against the running stack
```

The smoke script covers token issuance, JWKS, valid/invalid/missing JWT, scope
enforcement, method allowlists, anonymous routes, `429` rate limiting,
RFC 7662/7009 introspection/revocation, circuit breaker opening and recovery,
and Prometheus output.

Property-based tests live in the crate test modules; the JWT header and env
expander fuzz targets are documented in [docs/FUZZING.md](docs/FUZZING.md).

## Repository layout

```text
crates/
  rusto2-common/   telemetry, request correlation, env expansion
  rusto2-is/       OAuth2 client_credentials, Ed25519 keys, JWKS, revocation
  rusto2-synapse/  WSO2 artifact parser, MessageContext and mediation engine
  rusto2-gw/       proxy, route policy, JWT filter, quota backends, breaker
deploy/
  prometheus/      scrape configuration and alert rules
  grafana/         datasource, dashboard provisioning, dashboard JSON
  helm/rusto2/     production-minded Kubernetes chart
docs/              WSO2 parity matrix, Synapse subset, Kubernetes, supply chain, fuzzing, benchmarks
examples/wso2/     APIM api.yaml, Synapse <api>/sequences and CAR build script
docker/            multi-stage distroless Dockerfiles
fuzz/              cargo-fuzz targets (excluded from the normal workspace)
scripts/           demo, smoke, benchmark and oha installer
bench/             native benchmark harness, pinned lab, report and charts
rusto2.yaml        gateway routes and policies
rusto2-is.yaml     clients, issuer, key location
```

## Design notes and limitations

- **Streaming for native routes, buffering for mediated routes.** YAML routes use
  `reqwest::Body::wrap_stream` and `Body::from_stream`, so large payloads stay
  flat. WSO2 artifact routes must materialize the body to run `payloadFactory`,
  `enrich` and expressions; `artifacts.max_body_bytes` bounds that buffer
  (2 MiB by default) and returns `413` beyond it. The gateway does not retry
  non-idempotent requests.
- **Mediation is a deliberate subset.** `rusto2-synapse` implements the
  mediators listed in [docs/SYNAPSE.md](docs/SYNAPSE.md). `class`, `script`,
  `xslt`, `iterate`, `clone`, `aggregate` and the rest fail at startup rather
  than being skipped. Java class mediators are out of scope; a native plugin ABI
  is the intended extension point.
- **APIM policy is partial.** OAuth2 scopes and PUBLISHED/DEPRECATED lifecycle
  state are enforced. API keys, subscriptions, Bronze/Silver/Gold tiers, custom
  throttling policies, backend JWT, CORS and failover/load-balanced endpoints
  are M3 work. APIs using an unsupported security scheme, endpoint type or
  custom authorization header are rejected at load time.
- **Latency accounting.** The gateway's Prometheus histogram stops when the
  upstream response headers arrive; oha measures the full request/response cycle.
  Both are useful, but they are not the same number.
- **Ed25519 only.** The JWKS filter deliberately rejects non-EdDSA keys to avoid
  algorithm-confusion attacks. RSA support would be a small extension.
- **Single identity-server key.** Key rotation is supported through the JWKS
  refresh path, but `rusto2-is` publishes one active key at a time.
- **In-memory quotas.** The default rate-limit backend and circuit state are per
  gateway instance. The Redis backend solves quotas for multi-replica
  deployments; circuit state is still local. Revocation entries live in the
  identity server's memory, so a multi-replica `rusto2-is` needs a shared store.
- **Revocation is opt-in and eventually consistent.** `/admin` checks a
  short-lived introspection cache; `/api` keeps the zero-network local-JWKS
  fast path. Revocations live in the identity server's memory and are lost on
  restart or when scaling to multiple identity replicas.
- **Not production hardened.** There is no TLS listener, admin API, refresh token
  flow, OAuth2 authorization code/PKCE or persistent audit log. See
  [SECURITY.md](SECURITY.md).

## Roadmap

The primary roadmap is the WSO2 fidelity track in
[docs/WSO2_PARITY.md](docs/WSO2_PARITY.md):

1. **M1 — WSO2 artifacts: implemented.** APIM `api.yaml`, OpenAPI with
   `x-wso2-*`, Synapse `<api>`/`<sequence>`/`<endpoint>` XML and `.car` import.
2. **M2 — Mediation engine: implemented for the documented subset.** `log`,
   `property`, `filter`, `switch`, `payloadFactory`, `enrich`, `call`, `send`,
   `respond`, `header`, `drop`, named sequences/endpoints and fault sequences.
   Next: more expressions, XML enrichment and a native plugin ABI.
3. **M3 — APIM semantics (next):** applications/subscriptions, tiers, API
   keys, backend JWT, CORS, failover/load-balanced endpoints and fuller
   lifecycle enforcement.
4. **M4 — Key manager:** authorization code/PKCE, password grant, refresh tokens,
   DCR, opaque tokens and multiple key managers.
5. **M5 — Traffic Manager parity:** APIM tier policies and advanced throttling.
6. **M6 — MI subset:** data services, tasks, stores/processors, hot deployment
   and OTel/analytics.

Supporting platform work, lower priority until M1–M3 are credible:

- OpenTelemetry OTLP traces exported to Tempo/Jaeger
- Hot reload of configuration and CAR artifacts
- Shared revocation storage for a multi-replica identity server
- TLS/mTLS, overlapping JWT key rotation and Argon2 client secrets
- Fuzzing and property tests wired into scheduled CI
- SHA-pinned GitHub Actions and OpenSSF Scorecard

## License

Apache-2.0. RustO2 is an independent project and is not affiliated with WSO2
LLC; see [NOTICE](NOTICE).

## Contributing

Contributions are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the
development workflow and the [Code of Conduct](CODE_OF_CONDUCT.md) before
participating. Security issues must be reported privately, as described in
[SECURITY.md](SECURITY.md).

<p align="center"><sub>A focused, cloud-native take on the core of a WSO2-style API gateway.</sub></p>
