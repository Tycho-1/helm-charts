# laravel

Production [Laravel](https://laravel.com/docs) chart. One image, several processes, matching the framework's own deployment layout. How the PHP app is built is in [docs/10-laravel-php-web-app.md](../../docs/10-laravel-php-web-app.md). The resource decisions are in [docs/09-laravel-chart-architecture.md](../../docs/09-laravel-chart-architecture.md).

| Laravel (VM / Supervisor) | This chart |
|---|---|
| Nginx → `public/index.php` → PHP-FPM ([deployment](https://laravel.com/docs/deployment#nginx)) | Web pod: Nginx container and PHP-FPM container. FastCGI to `127.0.0.1:9000`. Only `index.php` is executed. |
| `php artisan optimize` on deploy | Init container before the app starts |
| `php artisan migrate --force` | Helm pre-upgrade Job (`--isolated` when the cache store is up) |
| `queue:work --sleep=3 --tries=3 --max-time=3600` under Supervisor ([queues](https://laravel.com/docs/queues#supervisor-configuration)) | Worker Deployment. Replicas are `numprocs`. `terminationGracePeriodSeconds` is `stopwaitsecs`. Exit on `--max-time` is `autorestart`. |
| `php artisan horizon` ([Horizon](https://laravel.com/docs/horizon#deploying-horizon)) | Optional Deployment. One replica uses Recreate (`horizon:terminate`, then start again). Do not enable `workers` as well. |
| One cron: `* * * * * php artisan schedule:run` ([scheduling](https://laravel.com/docs/scheduling#running-the-scheduler)) | One CronJob, `concurrencyPolicy: Forbid` |
| Reverb / Octane, reloaded on deploy | Optional. A new image rolls the Deployment (Kubernetes sends SIGTERM; the process monitor restart is the Deployment). |
| Health URL `/up` | Readiness and startup probes |

`web.server` can be `octane` or `frankenphp` instead of Nginx. FrankenPHP's simple form in the deployment doc is `frankenphp php-server`; the chart binds it to an unprivileged port.

PostgreSQL, Redis, and object storage stay outside this release. Laravel's driver name in `DB_CONNECTION` is `pgsql`.

## Install

```bash
helm install my-app ./charts/laravel -f my-values.yaml
```

```yaml
image:
  repository: ghcr.io/example/laravel
  tag: "1.4.2"
config:
  env:
    APP_URL: https://app.example.com
    DB_HOST: postgres.database.svc
    REDIS_HOST: redis.cache.svc
    FILESYSTEM_DISK: s3
secret:
  enabled: true
  stringData:
    APP_KEY: "base64:..."
    DB_PASSWORD: "..."
    REDIS_PASSWORD: "..."
```

Prefer `externalSecret` over `secret.stringData` in production. Do not commit real secrets.

## Image contract

The chart runs as UID/GID `33` (`podSecurityContext`), with a read-only root filesystem, dropped capabilities, and no service-account token. `enableServiceLinks` is false so a Service named `redis` cannot overwrite `REDIS_PORT`.

The image should:

- Start as that UID. The stock `php` image that only drops to `www-data` after starting as root will not run until you change `podSecurityContext` (that fails a restricted Pod Security policy).
- Contain the app at `app.workdir` (`/var/www/html`), with `php`, `artisan`, and `sh` on `PATH`.
- For `web.server: nginx`: PHP-FPM listens on **TCP** `phpFpm.port` (9000), on `127.0.0.1` or `0.0.0.0`, with **`clear_env = no`**. A Unix socket is not shared with the Nginx container. `pm.max_children` times the memory of one worker must fit `web.resources.limits.memory`.
- Write PID files under `/tmp` (`pid = /tmp/php-fpm.pid`). The chart mounts emptyDirs on `/tmp`, `storage/framework`, `storage/logs`, `storage/app`, and `bootstrap/cache`.
- Log to stderr (`LOG_CHANNEL=stderr` is set for you).

`php artisan optimize` runs once when a long-lived pod starts. The scheduler CronJob does not: `schedule:run` boots, runs, and exits, and optimizing every minute would redo `route:cache` on each tick. If `route:cache` fails on closure routes, set `optimize.enabled: false`.

Nginx follows the [deployment sample](https://laravel.com/docs/deployment#nginx) and also forwards `X-Forwarded-*` (proto, host, port, for) so Laravel can see the client and the scheme. Trust those proxies in `bootstrap/app.php`. Set `web.nginx.realIp` when access logs should show the client address. `/storage/` is aliased to `storage/app/public` (what `storage:link` does on a VM). IPv6 listen is off unless `web.nginx.ipv6` is true. On shutdown, Nginx and PHP-FPM get `SIGQUIT` after the preStop sleep; `SIGTERM` would drop in-flight requests.

## Processes

- **Web** defaults to 2 replicas, `maxUnavailable: 0`, PDB when more than one pod is required, probes on `/up` for readiness. Liveness is TCP so a `DiagnosingHealth` listener that checks the database does not kill the pod.
- **Workers** default to one pool: `php artisan queue:work redis --sleep=3 --tries=3 --timeout=60 --max-time=3600 --memory=128`. Keep `--timeout` several seconds below the queue's `retry_after`. Keep `terminationGracePeriodSeconds` longer than the longest job.
- **Scheduler** is one CronJob per minute. For sub-minute tasks, set `scheduler.mode: work` (one `schedule:work` pod). Tasks that run on multiple servers in the docs (`onOneServer`) are already single-runner here; still use a shared cache if you ever run a second scheduler.
- **Migrate** is a Helm hook by default, so the ServiceAccount and env ConfigMap are hooks too (weight `-10`, job at `-5`). They stay after the hook (`before-hook-creation` only). Set `migrate.strategy: init` if your GitOps tool does not run Helm hooks; `--isolated` then runs on each new long-lived pod, and the first one migrates. `--isolated` needs the cache store (Redis). The scheduler CronJob does not migrate.

`FILESYSTEM_DISK=local` is per pod. Use S3 (or another shared disk) when `web.replicaCount` is greater than 1. A `ReadWriteOnce` volume is rejected if more than one pod would mount it.

## Kubernetes defaults

Restricted-style pod security, dedicated ServiceAccount without a token, CPU and memory requests, memory limits (no CPU limits, so the process is not throttled), topology spread with `ScheduleAnyway`, and a NetworkPolicy you can turn on (`networkPolicy.enabled`). The policy allows DNS, TCP inside the release namespace, and the ports in `networkPolicy.egressPorts`. Ingress and Gateway API HTTPRoute are off until you set hosts.

- `app.kubernetes.io/version` is the image tag (the running build). `Chart.appVersion` stays the Laravel docs generation this chart follows.

Queue autoscaling in this chart is CPU, and a pool can override `workers.autoscaling`. Queue depth is a better signal; add KEDA in the cluster if you need it. The chart does not ship a database.
