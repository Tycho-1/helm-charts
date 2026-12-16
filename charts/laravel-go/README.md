# laravel-go

Production [Laravel Go](https://laravel.com/go/docs) chart. One binary, several processes, matching the framework's [deployment](https://laravel.com/go/docs/deployment), [queues](https://laravel.com/go/docs/queues), and [scheduling](https://laravel.com/go/docs/scheduling) docs. Why each Kubernetes object exists is in [docs/11-laravel-go-chart-architecture.md](../../docs/11-laravel-go-chart-architecture.md).

Laravel Go is the Go framework (`go.laravel.com`), docs generation **0.x**. It is not the PHP chart with a Go sidecar.

| Laravel Go | This chart |
|---|---|
| `./app` with `SERVER_HOST=0.0.0.0` | Web Deployment. The binary listens for HTTP. No Nginx. |
| `SIGTERM`, then `SERVER_SHUTDOWN_TIMEOUT` (default 20s) | Pod grace period longer than that timeout |
| Health URL `/up` | Readiness and startup probes |
| `./app migrate --force` before the new binary serves | Helm pre-upgrade Job. Go takes a database lock |
| `./app queue:work --concurrency=4` under a process manager | Worker Deployment. Grace period is more than twice the longest job `Timeout` (the queues doc's `TimeoutStopSec`) |
| One cron: `* * * * * ./app schedule:run` | One CronJob, `concurrencyPolicy: Forbid` |

PostgreSQL stays outside this release. The deployment example is `DATABASE_URL=postgres://…`.

## Install

```bash
helm install my-app ./charts/laravel-go -f my-values.yaml
```

```yaml
image:
  repository: ghcr.io/example/laravel-go
  tag: "1.4.2"
config:
  env:
    APP_URL: https://app.example.com
    FILESYSTEM_DISK: s3
    AWS_BUCKET: my-bucket
    AWS_DEFAULT_REGION: eu-central-1
secret:
  enabled: true
  stringData:
    APP_KEY: "base64:..."
    DATABASE_URL: "postgres://app:secret@postgres.database.svc:5432/app"
```

Prefer `externalSecret` over `secret.stringData`. Do not commit real secrets. A secret value replaces the same key from the env ConfigMap.

## Image contract

The chart runs as UID/GID `65532` (`podSecurityContext`), the distroless `nonroot` user, with a read-only root filesystem and no service-account token.

The image should:

- Start as that UID. The binary is `app.binary` (`/app/app`), and `public/` sits next to it under `app.workdir`.
- Serve HTTP when the binary is started with no arguments.
- Write uploads and daily logs under `storage/`. The chart mounts an emptyDir there (or a PVC). `public/` stays in the image.
- Log to stderr. `LOG_CHANNEL=stderr` is set for you.

A distroless image has no shell. `web.preStopSleepSeconds` stays `0` unless the image contains `sleep`.

## Processes

- **Web** defaults to 2 replicas and `maxUnavailable: 0`. Readiness is `GET /up`. Liveness is TCP. The container sets `SERVER_HOST`, `SERVER_PORT`, `SERVER_SHUTDOWN_TIMEOUT`, and `SERVER_MAX_CONNECTIONS`.
- **Workers** default to the queues doc's production unit: `queue:work database --concurrency 4 --sleep 3`. One process runs four jobs at once. Raise `replicaCount` for more processes. `terminationGracePeriodSeconds` is 150, which is more than twice `jobTimeoutSeconds` (60). Keep the app's job `Timeout` at or below that 60 seconds. A rolling update sends `SIGTERM`, which is the Kubernetes form of `queue:restart`.
- **Scheduler** is one CronJob per minute. Tasks that are due in that minute run together, and `schedule:run` waits for them. It does not replay minutes the cluster missed. For sub-minute tasks, set `scheduler.interruptOnDeploy: true` so an upgrade runs `schedule:interrupt` with the new binary. That signal needs `CACHE_STORE=database` or `redis`.
- **Migrate** is a Helm hook by default, so the ServiceAccount and env ConfigMap are hooks too (weight `-10`, migrate at `-5`). Set `migrate.strategy: init` if your GitOps tool does not run Helm hooks.

`SESSION_DRIVER=cookie` is the framework default and works with more than one web pod. `CACHE_STORE=database` replaces the framework's `memory` default so `OnOneRunner` and `WithoutOverlapping` share a lock. `QUEUE_CONNECTION=database` matches the framework when `DATABASE_URL` is set.

`FILESYSTEM_DISK=local` is per pod (`storage/app/private`). Use `s3` when more than one web pod serves files. The deployment doc says the same thing. A `ReadWriteOnce` volume is rejected if more than one pod would mount it.

## What this chart does not run

`reverb:start` is a single process for local development. The [websockets doc](https://laravel.com/go/docs/websockets#production) says it does not scale across servers. Point `REVERB_HOST` at managed Reverb instead of adding a pod here.

The chart does not install PostgreSQL, Redis, or object storage. Redis is optional: set `CACHE_STORE=redis` or `QUEUE_CONNECTION=redis` and `REDIS_URL`.

Trust the ingress addresses in `bootstrap/app.go`:

```go
Middleware: func(m *laravel.Middleware, cfg *config.Config) {
    m.Proxies = []string{"10.0.0.0/8"}
},
```

## Kubernetes defaults

Restricted-style pod security, a ServiceAccount without a token, memory limits, no CPU limits, topology spread with `ScheduleAnyway`, and a NetworkPolicy you can turn on. Ingress and HTTPRoute stay off until you set hosts.

`app.kubernetes.io/version` is the image tag. `Chart.appVersion` stays the Laravel Go docs generation this chart follows (`0.x`).
