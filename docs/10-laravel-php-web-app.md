# 10. Laravel and PHP for a web app

How a Laravel application is put together, and how that lines up with `charts/laravel`. This is the application side. The Kubernetes objects and why each one exists are in [09. Laravel chart architecture](09-laravel-chart-architecture.md). Install values are in the [chart README](../charts/laravel/README.md).

The framework docs for this layout are [deployment](https://laravel.com/docs/deployment), [configuration](https://laravel.com/docs/configuration), [structure](https://laravel.com/docs/structure), [queues](https://laravel.com/docs/queues), and [scheduling](https://laravel.com/docs/scheduling).

---

## 1. PHP and Laravel

**PHP** is the language. On a web server it runs one request, builds a response, and finishes. It does not keep your users in memory between clicks. Anything that must survive the next request (a login, a shopping cart, a row in a table) has to be stored somewhere else: a cookie, Redis, or PostgreSQL.

**Laravel** is a PHP framework. It gives the app a front door, routing, a database layer, queues, a scheduler, and the `php artisan` command. You write the pages, the rules, and the jobs. Laravel runs them. The Helm chart does not contain that code. It starts the processes your image already has.

One image, several processes. The web process answers HTTP. A worker process runs queued jobs. A scheduler process runs tasks that are due. They share the same code and the same environment variables. They do not share each other's memory.

```mermaid
flowchart LR
  browser[Browser]
  nginx[Nginx]
  php[PHP-FPM runs Laravel]
  pg[(PostgreSQL)]
  redis[(Redis)]

  browser -->|HTTPS| nginx
  nginx -->|one request| php
  php --> pg
  php --> redis
  php -->|HTML or JSON| nginx --> browser
```

---

## 2. One request, from the browser to your code

A production Laravel site uses two programs in front of your code. **Nginx** accepts the HTTP connection and serves files that are already built (CSS, JavaScript, images). **PHP-FPM** runs PHP. Nginx hands PHP only the requests that need the application, and only through `public/index.php`.

That file is the front door. Every page, form, and API call enters there. Laravel then:

1. Loads configuration from environment variables (`APP_URL`, `DB_HOST`, and the rest).
2. Runs **middleware**: shared checks such as "is this form genuine?" and "is this user logged in?".
3. Matches the URL to a **route** in `routes/web.php` or `routes/api.php`.
4. Runs the **controller** (or a small function on the route) that does the work: read the database, render a page, return JSON.
5. Sends the response back through Nginx.

```mermaid
flowchart TB
  req[GET /orders/15]
  nginx[Nginx: file on disk, or pass to PHP]
  front[public/index.php]
  mid[Middleware]
  route[Route]
  code[Your controller]
  db[(PostgreSQL)]

  req --> nginx --> front --> mid --> route --> code --> db
  db --> code --> nginx
```

`public/` is the only directory Nginx is allowed to serve. The rest of the project (`app/`, `config/`, `.env`, `vendor/`) stays off the web root. A request for `/wp-login.php` or a hidden file never becomes a PHP script. The chart's Nginx config follows that rule.

Two containers share the web pod because they must see the same `public/` path. An init container copies `public/` onto a small shared volume. PHP-FPM listens on `127.0.0.1:9000` inside the pod. That address is not reachable from other pods.

---

## 3. The project on disk

A new Laravel app (`composer create-project laravel/laravel`) looks like this. Only the rows that change how you deploy are spelled out.

| Path | What it is |
|---|---|
| `public/index.php` | Front door. The chart points Nginx here. |
| `public/build/` | CSS and JavaScript produced by Vite before the image is built. Nginx serves these as files. |
| `routes/web.php`, `routes/api.php` | Which URL runs which code. |
| `app/Http/Controllers` | The code behind those URLs. |
| `app/Models` | PHP classes that read and write database tables. |
| `app/Jobs` | Work that should leave the web request and run on a worker. |
| `routes/console.php` | Scheduled tasks. The chart runs them. It does not define them. |
| `database/migrations` | Ordered changes to the database schema. The chart runs `php artisan migrate`. |
| `config/` | PHP files that read environment variables and expose them to the app. |
| `storage/` | Logs, compiled views, uploads, and the framework cache. Must be writable. |
| `bootstrap/cache` | The files `php artisan optimize` writes. Must be writable. |
| `vendor/` | Composer dependencies, baked into the image. |
| `.env` | Local secrets and settings. The chart replaces this with Kubernetes env and a Secret. |

`storage/` and `bootstrap/cache` are writable empty directories in each pod. The root filesystem of the container is read-only. Uploaded files under `storage/app` live on that pod only, unless you point `FILESYSTEM_DISK` at S3 or attach a shared volume.

---

## 4. The same app is four kinds of work

A single PHP process cannot be the web server, the queue, and the scheduler at once if you want each to scale and fail on its own. Laravel's own production docs split them. The chart is that split.

| Work | What your code does | What the chart runs |
|---|---|---|
| Answer HTTP | Routes, controllers, Blade pages, JSON | Deployment `web`: Nginx and PHP-FPM, 2 replicas |
| Slow or retryable work | A class in `app/Jobs` that implements `ShouldQueue` | Deployment `worker-default`: `php artisan queue:work` |
| Work on a clock | `Schedule::command(...)->daily()` in `routes/console.php` | CronJob: `php artisan schedule:run` every minute |
| Change the database | A new file in `database/migrations` | Job: `php artisan migrate --force --isolated` before the new pods serve traffic |

Horizon can replace the worker Deployment. Reverb can add a websocket process. Octane or FrankenPHP can replace Nginx and PHP-FPM with one PHP server. All four are off until you enable them. The default is the layout in the table.

```mermaid
flowchart TB
  subgraph image [One image]
    code[Your Laravel code]
  end
  web[Web pods answer HTTP]
  worker[Worker pods run jobs]
  cron[Scheduler runs due tasks]
  migrate[Migrate job updates the schema]

  code --> web
  code --> worker
  code --> cron
  code --> migrate
```

PostgreSQL and Redis are not in the image and not in the chart. The app reaches them through `DB_HOST` and `REDIS_HOST`.

---

## 5. Where each Laravel idea shows up in the chart

| Laravel idea | Chart |
|---|---|
| Nginx site, document root `public/` | `web.server: nginx` and the generated Nginx config |
| PHP-FPM | Second container in the web pod, port `phpFpm.port` (9000) |
| `php artisan optimize` on deploy | Init container, `optimize.enabled` |
| Health URL `/up` | Readiness and startup probes |
| `APP_DEBUG=false`, `APP_URL`, `LOG_CHANNEL=stderr` | `config.env` |
| `APP_KEY`, `DB_PASSWORD` | `secret` or `externalSecret`, not the ConfigMap |
| `DB_CONNECTION=pgsql` | `config.env`. You run PostgreSQL yourself |
| Cache, session, and queue on Redis | `CACHE_STORE`, `SESSION_DRIVER`, `QUEUE_CONNECTION` |
| `queue:work --sleep=3 --tries=3 --timeout=60 --max-time=3600` | `workers.pools` |
| One cron line, `schedule:run` | `scheduler` CronJob, `concurrencyPolicy: Forbid` |
| `migrate --force` | `migrate` Job |
| Maintenance mode visible to every pod | `APP_MAINTENANCE_DRIVER=cache` |
| Public files from `storage/app/public` | Nginx alias `/storage/` |
| Trust the load balancer's `X-Forwarded-*` headers | You add this in `bootstrap/app.php`. The chart only forwards the headers |

`config.env` overrides any `.env` baked into the image. Put hosts and feature flags there. Put passwords and `APP_KEY` in the secret.

---

## 6. How to build the app

### 6.1 Image

Build one image that contains the code, `vendor/`, and the compiled frontend. The chart's contract:

- The process starts as user `33` (Debian's `www-data`). An image that only drops to that user after starting as root will not run under the chart's pod security.
- The project lives at `/var/www/html` (`app.workdir`). `public/index.php` is at `/var/www/html/public/index.php`.
- `php`, `artisan`, and `sh` are on `PATH`.
- For the default web server, PHP-FPM listens on TCP port `9000` with `clear_env = no`, so the Kubernetes environment variables reach PHP. The pid file is under `/tmp`.
- The image includes `pdo_pgsql` and the `phpredis` extension (`REDIS_CLIENT=phpredis`).
- Do not copy a production `.env` or `APP_KEY` into the image.

`composer install --no-dev --optimize-autoloader` and `npm run build` happen in the image build. Pods do not run Composer or Node.

### 6.2 Configuration

Read settings through `config/`, which reads the environment. After `php artisan optimize`, Laravel caches config, and a call to `env()` outside the `config/` directory returns null. Keep `env('DB_HOST')` inside `config/database.php` and use `config('database.connections.pgsql.host')` everywhere else.

Set at least:

- `APP_URL` to the public `https://` origin. Laravel builds links and redirects from it.
- `APP_KEY` to a long random value (`php artisan key:generate --show`). Every replica must use the same key, or cookies and encrypted values from one pod fail on the next.
- `DB_*` and `REDIS_*` to the services you operate.
- `FILESYSTEM_DISK=s3` (or another shared disk) when more than one web pod serves uploads.

In `bootstrap/app.php`, trust the proxy that sits in front of the pod. Otherwise Laravel thinks every request is plain HTTP from inside the cluster, and redirects and secure cookies break.

```php
->withMiddleware(function (Middleware $middleware): void {
    $middleware->trustProxies(at: '*');
})
```

Tighten `at` to your ingress range when you know it. Leave the framework health route at `/up`. The chart calls that path for readiness. A check that also pings the database belongs in a separate monitor: if it is the liveness probe, a database blip restarts every pod.

### 6.3 Pages and actions

Put URLs in `routes/web.php` (browser, session, CSRF) or `routes/api.php` (token or stateless clients). Put the work in a controller or a job.

A request should stay short: validate input, read or write a few rows, return the page. Mail, PDF generation, image processing, and calls to slow third parties go in a job. The controller dispatches the job and returns. The worker Deployment picks the job up from Redis.

```php
ProcessPodcast::dispatch($podcast);
```

The job class lives in `app/Jobs` and implements `ShouldQueue`. The chart's worker command is `queue:work` on the `redis` connection, three tries, a 60 second timeout, and a recycle after an hour. Keep each job shorter than that timeout, and keep the queue's `retry_after` longer than the timeout, so a second worker does not start the same job while the first is still running.

### 6.4 Clock work

Register tasks in `routes/console.php`:

```php
use Illuminate\Support\Facades\Schedule;

Schedule::command('reports:daily')->daily();
```

The chart runs `schedule:run` once a minute. That command wakes up, runs whatever is due, and exits. You do not add a second cron. For tasks that must fire more than once a minute, set `scheduler.mode: work` so one pod stays up and runs `schedule:work`.

### 6.5 Database changes

Add a migration for every schema change. Deploy the image. The chart runs `php artisan migrate --force --isolated` before the new web pods take traffic. `--force` is required when `APP_ENV=production`. `--isolated` takes a lock in Redis so two migrators cannot run together.

Write migrations so they can run while the previous version is still serving. Add a column first. Use it in the next release. Drop the old column in a later release.

---

## 7. Practices that match this chart

**Keep the web pods stateless.** Session on Redis, cache on Redis, queue on Redis, files on S3. Then any pod can serve the next request, and a restart loses nothing but in-flight work.

**Leave `APP_DEBUG` false.** A debug page prints environment variables and stack traces to the visitor. Logs go to stderr (`LOG_CHANNEL=stderr`) so `kubectl logs` shows them. `LOG_LEVEL=warning` keeps normal traffic out of the log stream.

**One `APP_KEY` per environment.** Rotating it logs everyone out and makes old encrypted columns unreadable. Store it in the secret manager, and let External Secrets create the Kubernetes Secret.

**Do not serve uploads from the pod when you run two web replicas.** The chart warns about `FILESYSTEM_DISK=local` in that case. A file saved on pod A is a 404 on pod B.

**Use the database for durable data and Redis for data you can rebuild.** PostgreSQL holds users, orders, and migrations. Redis holds sessions, cache, and the queue. Losing Redis should log people out and empty the cache. It should not delete the business data. Horizon, `migrate --isolated`, and `onOneServer` all need that shared cache.

**Bound every job.** Set `$tries`, a `timeout` at or below the worker `--timeout`, and a `failed()` path or the `failed_jobs` table so a poison message does not retry forever. The chart recycles the worker every hour (`--max-time=3600`) so a slow memory leak dies with the process. Kubernetes starts a new one.

**Keep the scheduler in the app, and keep a single runner in the cluster.** The CronJob uses `Forbid`, so a slow task does not overlap the next minute. `onOneServer()` is extra safety if a second scheduler ever appears. It needs the same Redis cache.

**Cache the framework on boot, and skip that cache when routes cannot be cached.** `optimize` writes config, route, view, and event caches. Closure routes cannot be cached. If `route:cache` fails, set `optimize.enabled: false` until those routes are controller classes.

**Trust the proxy, and send cookies only over HTTPS.** The chart sets `SESSION_SECURE_COOKIE=true` and forwards `X-Forwarded-Proto`. The app still has to trust the proxy, and `APP_URL` has to be the `https://` address users type.

**Give each process the memory it actually uses.** PHP-FPM's `pm.max_children` times the memory of one child has to fit `web.resources.limits.memory`. A worker limit has to fit one job. The chart sets memory limits and does not set CPU limits, so a short PHP spike is not throttled.

**Roll forward with the image tag.** A new tag rolls the web Deployment (`maxUnavailable: 0` keeps one pod up) and the workers. Workers finish the current job on `SIGTERM`. Nginx and PHP-FPM get a graceful quit so in-flight requests finish. You do not run `queue:restart` by hand.
