# 11. Laravel Go chart architecture

Why `charts/laravel-go` is shaped the way it is. The chart follows the [Laravel Go deployment](https://laravel.com/go/docs/deployment), [queues](https://laravel.com/go/docs/queues), and [scheduling](https://laravel.com/go/docs/scheduling) docs. Install and values live in the [chart README](../charts/laravel-go/README.md).

Laravel Go compiles to one binary. The PHP chart's Nginx and PHP-FPM pod does not apply here.

---

## 1. What one release is

One Helm release is one Laravel Go codebase. The binary serves HTTP. Queue workers and the scheduler are the same binary with different arguments. PostgreSQL and object storage stay outside the release.

```mermaid
flowchart LR
  client[Client]
  edge[Ingress or HTTPRoute]
  svc[Service]
  web[Web Deployment]
  workers[Worker Deployments]
  sched[Scheduler CronJob]
  pg[(PostgreSQL)]
  disk[S3]

  client --> edge --> svc --> web
  web --> pg
  web --> disk
  workers --> pg
  sched --> pg
```

---

## 2. Request path

`./app` with no arguments is the server. In a container it must listen on every interface, so the chart sets `SERVER_HOST=0.0.0.0` and `SERVER_PORT=8000`. `public/` is baked into the image. The binary reads it from the working directory.

```mermaid
flowchart TB
  subgraph pod [Web pod]
    app["Binary :8000"]
  end
  svc[Service port 80] --> app
  app --> pg[(PostgreSQL)]
```

`SIGTERM` stops new connections and waits up to `SERVER_SHUTDOWN_TIMEOUT` (20 seconds unless you change it). The pod's grace period is longer than that wait. A preStop sleep is off by default because a distroless image has no `sleep`.

`/up` returns 200 once the process has started. Readiness uses that URL, which is the load-balancer check in the deployment doc. Liveness is TCP.

The app still has to trust the proxy in `bootstrap/app.go` (`m.Proxies`). The chart cannot do that half.

---

## 3. Workloads

| Laravel Go | Kubernetes object | Why |
|---|---|---|
| `./app` | Deployment `web`, 2 replicas, Service | The binary is the HTTP server. Two replicas and `maxUnavailable: 0` keep one pod serving during a rollout. |
| systemd `queue:work --concurrency=4`, `TimeoutStopSec=150`, `KillSignal=SIGTERM` | Deployment per pool, grace 150s | `--concurrency` is goroutines in one process. Replicas are more processes. Grace is more than twice the longest job `Timeout`, so `Failed` can run. |
| One cron, `schedule:run` every minute | CronJob, `Forbid`, start deadline 60s | One scheduler. Tasks due in that minute run together inside the process. Missed minutes are not replayed, so a late start is dropped instead of piled up. |
| `schedule:work` | Deployment `scheduler`, 1 replica, `Recreate` | The long-running form. More than one replica would run the schedule twice. |
| `migrate --force` before traffic | Job, hook `pre-install,pre-upgrade` | The deployment doc runs migrate before the new binary serves. Go's database lock covers a second migrator. |
| `schedule:interrupt` after a sub-minute deploy | Optional hook Job | A `schedule:run` that is repeating sub-minute tasks keeps the old binary until the minute ends. The new binary sends the signal through a shared cache. Off until you enable it. |

```mermaid
flowchart TB
  subgraph release [One Helm release]
    sa[ServiceAccount]
    cm[ConfigMap env]
    sec[Secret or ExternalSecret]
    web[Deployment web]
    w1[Deployment worker-default]
    cron[CronJob scheduler]
    job[Job migrate]
    svc[Service]
  end
  sa --> web
  sa --> w1
  sa --> cron
  sa --> job
  cm --> web
  cm --> w1
  cm --> cron
  cm --> job
  svc --> web
```

---

## 4. Deploy order

```mermaid
sequenceDiagram
  participant Helm
  participant Hook as Weight -10
  participant Migrate as Migrate Job -5
  participant Apps as Deployments and CronJob

  Helm->>Hook: ServiceAccount, env ConfigMap, Secret or ExternalSecret
  Helm->>Migrate: migrate --force
  Migrate-->>Helm: exit 0
  Helm->>Apps: roll web, workers, scheduler
```

`scheduler.interruptOnDeploy` adds a pre-upgrade Job at weight `-4`, after migrate, running `schedule:interrupt`. `migrate.strategy: init` moves migrate onto each new web, worker, and `schedule:work` pod. The every-minute CronJob does not migrate.

A rolling update replaces worker pods. `SIGTERM` is the signal the queues doc describes: stop claiming jobs, finish the ones in flight. That is `queue:restart` when Kubernetes is the process manager.

---

## 5. Settings taken from the docs

| Choice | Doc |
|---|---|
| `APP_DEBUG=false`, `APP_URL`, `DATABASE_URL` | Deployment, environment configuration. The password lives in the secret. |
| `LOG_CHANNEL=stderr`, `LOG_LEVEL=info` | Logging. stderr is the default channel. |
| `SESSION_DRIVER=cookie` | Configuration default. Any web pod can read the cookie. |
| `CACHE_STORE=database` | Scheduling. `memory` is per process, so `OnOneRunner` and `WithoutOverlapping` would not share a lock. |
| `QUEUE_CONNECTION=database` | Configuration: `database` when `DATABASE_URL` is set, otherwise `sync`. `sync` would run jobs inside the request. |
| `FILESYSTEM_DISK=local`, with a warning above one replica | Filesystem and deployment. Production uploads belong on S3. `local` is `storage/app/private` on that pod. |
| No `reverb:start` Deployment | WebSockets production section. That server is one process and does not scale. |

---

## 6. What this chart leaves to the cluster

| Not in the chart | Usual place |
|---|---|
| PostgreSQL, object storage, backups | Managed services |
| Redis | Only if you point `CACHE_STORE` or `QUEUE_CONNECTION` at it |
| Managed Reverb | `REVERB_HOST` and the other `REVERB_*` variables |
| Trusting proxies | `bootstrap/app.go` |
| Queue-depth autoscaling | The chart HPA is CPU |
