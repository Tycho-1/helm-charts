# 09. Laravel chart architecture

Why `charts/laravel` is shaped the way it is. The chart follows the [Laravel deployment](https://laravel.com/docs/deployment), [queues](https://laravel.com/docs/queues), and [scheduling](https://laravel.com/docs/scheduling) docs, and uses a Kubernetes object where those docs use a Unix process. How the PHP application itself is built is in [10. Laravel and PHP for a web app](10-laravel-php-web-app.md). Install and values live in the [chart README](../charts/laravel/README.md).

---

## 1. What one release is

One Helm release is one Laravel codebase and several processes. PostgreSQL, Redis, and object storage stay outside the release. They outlive a bad app deploy, and Laravel already treats them as remote services (`DB_CONNECTION`, `REDIS_HOST`, `FILESYSTEM_DISK`).

```mermaid
flowchart LR
  client[Client]
  edge[Ingress or HTTPRoute]
  svc[Service]
  web[Web Deployment]
  workers[Worker Deployments]
  horizon[Horizon Deployment]
  sched[Scheduler CronJob]
  reverb[Reverb Deployment]
  pg[(PostgreSQL)]
  redis[(Redis)]
  disk[S3 or PVC]

  client --> edge --> svc --> web
  client -.-> reverb
  web --> pg
  web --> redis
  web --> disk
  workers --> pg
  workers --> redis
  horizon --> redis
  sched --> pg
  sched --> redis
  reverb --> redis
```

Horizon is off unless you enable it. Reverb is off unless you enable it. Workers and Horizon are mutually exclusive: Horizon starts the queue workers itself.

---

## 2. Request path

Default `web.server` is `nginx`, which is the server block in the deployment doc: document root `public/`, `try_files` to `index.php`, every other `.php` URL returns 404.

Nginx and PHP-FPM share a pod so FastCGI can use `127.0.0.1:9000`. A Unix socket would need a shared volume and matching UIDs. TCP on localhost is the same trust boundary and survives the two container filesystems.

Containers do not share an image filesystem. An init container copies `public/` onto an emptyDir mounted at the same path in Nginx. `SCRIPT_FILENAME` is `<workdir>/public` plus the script name, which is the path PHP-FPM opens in its own filesystem. `/storage/` on Nginx is an alias to `storage/app/public`, which is what `php artisan storage:link` does on a single server.

```mermaid
flowchart TB
  subgraph pod [Web pod]
    init[Init: mkdir, optimize, copy public]
    nginx[Nginx :8080]
    fpm[PHP-FPM :9000]
    init --> nginx
    init --> fpm
    nginx -->|FastCGI 127.0.0.1:9000| fpm
  end
  svc[Service port 80] --> nginx
  fpm --> pg[(PostgreSQL)]
  fpm --> redis[(Redis)]
```

`octane` and `frankenphp` drop the Nginx container. The PHP process listens for HTTP itself. Probes and the Service still use the named port `http`.

Nginx forwards `X-Forwarded-For`, `Proto`, `Host`, and `Port`. Laravel only honors them after the app trusts the proxy in `bootstrap/app.php`. The chart cannot do that half.

---

## 3. Workloads and why each object exists

| Laravel on a VM | Kubernetes object | Why this object |
|---|---|---|
| Nginx + PHP-FPM | Deployment `web`, 2 replicas, Service | HTTP scale is independent of queues. Two replicas plus `maxUnavailable: 0` keep one pod serving during a rollout. |
| Supervisor `numprocs` of `queue:work` | One Deployment per `workers.pools` entry | A stuck worker must not restart Nginx. Replica count is `numprocs`. Pools exist so `high` and `default` can scale apart. |
| `php artisan horizon` | Deployment `horizon` | Same image, different command. One replica uses `Recreate`, which is `horizon:terminate` and then start again. |
| One crontab line, `schedule:run` every minute | CronJob, `concurrencyPolicy: Forbid` | The docs allow a single scheduler. `Forbid` stops a second minute from starting while the first is still running. |
| `schedule:work` for sub-minute tasks | Deployment `scheduler`, 1 replica, `Recreate` | A CronJob cannot own a timeline that stays up inside the minute. More than one replica would double-run tasks. |
| `php artisan migrate --force` | Job, Helm hook `pre-install,pre-upgrade` | Migrate before new code serves traffic. `--force` is required when `APP_ENV=production`. `--isolated` takes a cache lock so two migrators cannot run. |
| Reverb | Deployment + Service | Long-lived process, same as the docs. Clients reconnect when their pod is replaced. |
| `/up` | Startup and readiness HTTP probes; liveness is TCP | `/up` is the framework health route. A `DiagnosingHealth` listener that checks Postgres would restart the pod if it were the liveness probe. TCP only answers "the process accepts connections". |
| Supervisor `stopwaitsecs` | `terminationGracePeriodSeconds` | Must be longer than the worker `--timeout`, or kubelet sends `SIGKILL` while the job is still running. The chart rejects a grace period that is not greater than the timeout. |
| `queue:restart` on a shared disk | Rolling update | A new image replaces the pod. `SIGTERM` tells `queue:work` to finish the current job. `--max-time=3600` exits on purpose so the kubelet starts a fresh process and drops leaked memory. That is Supervisor `autorestart`. |
| Writable `storage/` and `bootstrap/cache` | emptyDir volumes, optional PVC on `storage/app` | The root filesystem is read-only. Framework cache, views, and logs are per pod. Uploads are not, so the default `FILESYSTEM_DISK=local` is wrong once `web.replicaCount` is greater than 1. Use S3 or a `ReadWriteMany` volume. |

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
    pdb[PodDisruptionBudget web]
  end
  sa --> web
  sa --> w1
  sa --> cron
  sa --> job
  cm --> web
  cm --> w1
  cm --> cron
  cm --> job
  sec --> web
  sec --> w1
  svc --> web
  pdb --> web
```

Optional objects, all off until you turn them on: Horizon, Reverb, Ingress, HTTPRoute, HPA, NetworkPolicy, PVC, the in-chart Secret. The ServiceAccount, env ConfigMap, web Deployment, worker Deployment, scheduler, and migrate Job are the default set.

---

## 4. Deploy order

Helm hooks run before the Deployments. The migrate Job needs the ServiceAccount, the env ConfigMap, and the Secret to exist, so those three carry the same hook at weight `-10`. The Job is weight `-5`. `before-hook-creation` deletes the previous hook objects and recreates them. It does not delete them after success, so the running pods can still read the ConfigMap.

```mermaid
sequenceDiagram
  participant Helm
  participant Hook as Weight -10
  participant Migrate as Migrate Job
  participant Apps as Deployments and CronJob

  Helm->>Hook: ServiceAccount, env ConfigMap, Secret or ExternalSecret
  Helm->>Migrate: php artisan optimize then migrate --force --isolated
  Migrate-->>Helm: exit 0
  Helm->>Apps: roll web, workers, scheduler
```

`migrate.strategy: init` is the other path, for GitOps tools that do not run Helm hooks. The migrate container is then an init container on each new web, worker, Horizon, Reverb, and scheduler pod. `--isolated` makes every pod after the first a no-op. The every-minute CronJob does not migrate and does not run `optimize`. `schedule:run` boots, runs what is due, and exits. Optimizing there would rebuild the route cache sixty times an hour.

---

## 5. Pod security and networking

These are platform choices, not Laravel requirements.

| Decision | Reason |
|---|---|
| `runAsUser` / `fsGroup` 33, `runAsNonRoot`, seccomp `RuntimeDefault` | Matches `www-data` on Debian PHP images and a restricted Pod Security policy. Nginx runs as the same UID so it can read the copied `public/` tree. No root init container. |
| Drop all capabilities, no privilege escalation, read-only root | The process only needs the mounted writable dirs: `/tmp`, `storage/framework`, `storage/logs`, `storage/app`, `bootstrap/cache`. |
| ServiceAccount with `automountServiceAccountToken: false` | The app does not call the Kubernetes API. A mounted token is an extra credential. |
| `enableServiceLinks: false` | A Service named `redis` would set `REDIS_PORT=tcp://…` and break Laravel, which expects a port number. |
| Memory limits, no CPU limits | Memory limits stop one pod from taking the node. CPU limits cause throttle on PHP request spikes. Requests are set so the scheduler and the HPA have a number. |
| Topology spread `ScheduleAnyway` | Prefer different nodes. A one-node cluster can still schedule. |
| PodDisruptionBudget only when more than one pod is required | `minAvailable: 1` with a single replica blocks eviction of that replica. |
| NetworkPolicy off until enabled | An empty policy drops traffic. The preset allows DNS, TCP inside the release namespace, Postgres `5432`, and the other ports in `networkPolicy.egressPorts`. |
| Ingress and HTTPRoute off | The cluster already chooses NGINX Ingress or a Gateway. The chart attaches to that, and it does not create a Gateway. |
| ExternalSecret over `secret.stringData` | `APP_KEY` and `DB_PASSWORD` should come from a secret store. The chart will render a Kubernetes Secret if you turn `secret.enabled` on. Do not commit the values. |

On delete, Nginx gets `nginx -s quit` and PHP-FPM gets `SIGQUIT`, after a short sleep so Endpoints drop the pod first. Both programs treat `SIGTERM` as a fast stop and would cut in-flight requests. `queue:work` is different: its own `SIGTERM` handler finishes the current job, so workers do not use that preStop.

---

## 6. Data services

```mermaid
flowchart LR
  app[PHP processes]
  app -->|DB_CONNECTION=pgsql| pg[(PostgreSQL)]
  app -->|CACHE_STORE SESSION_DRIVER QUEUE_CONNECTION| redis[(Redis)]
  app -->|FILESYSTEM_DISK| disk[S3 or shared volume]
```

| Choice | Reason |
|---|---|
| `DB_CONNECTION=pgsql` | Laravel supports PostgreSQL (`pgsql`, version 10+). The chart does not install it. SQLite is Laravel's sample default and is one file, so it cannot back two web pods. MySQL stays available: set `DB_CONNECTION=mysql` and port `3306`. |
| Redis for cache, session, and queue | The file driver is per pod. The `sync` queue driver runs jobs inside the web request. `onOneServer` and `migrate --isolated` need a shared cache. Horizon is Redis-only. |
| `APP_DEBUG=false`, `LOG_CHANNEL=stderr` | Debug output leaks configuration. stderr is the container log stream. |
| `APP_MAINTENANCE_DRIVER=cache` | The file maintenance driver would only take one pod down. |

The image must include `pdo_pgsql` and the Redis extension you set (`REDIS_CLIENT=phpredis`).

---

## 7. What this chart leaves to the cluster

| Not in the chart | Usual place |
|---|---|
| PostgreSQL, Redis, object storage | Their own operators or managed services |
| Queue-depth autoscaling | KEDA. The chart HPA is CPU, because the metrics API does not know the Redis queue length |
| PHP-FPM and Nginx metrics | A scrape annotation or exporter, if you want them |
| Trusting proxies | Application code |
| Backups | The database and the object store, not the stateless pods |
