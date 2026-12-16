# 12. Django chart architecture

Why `charts/django` is shaped the way it is. It follows the [Django deployment guide](https://docs.djangoproject.com/en/6.1/howto/deployment/), the [deployment checklist](https://docs.djangoproject.com/en/6.1/howto/deployment/checklist/), and the [Gunicorn howto](https://docs.djangoproject.com/en/6.1/howto/deployment/wsgi/gunicorn/). Install values are in the [chart README](../charts/django/README.md).

Django does not define a queue worker or a one-minute scheduler. Those stay out of the default install. Celery is optional and off.

---

## 1. What one release is

One Helm release is one Django project. Gunicorn (or Uvicorn) serves HTTP. PostgreSQL stays outside the release.

```mermaid
flowchart LR
  client[Client]
  edge[Ingress or HTTPRoute]
  svc[Service]
  web[Web Deployment]
  pg[(PostgreSQL)]
  media[Object storage]

  client --> edge --> svc --> web
  web --> pg
  web --> media
```

A daily CronJob runs `manage.py clearsessions`. That deletes expired database sessions. It does not run the application's own scheduled work.

---

## 2. Request path

The [Gunicorn howto](https://docs.djangoproject.com/en/6.1/howto/deployment/wsgi/gunicorn/) starts `gunicorn myproject.wsgi`, which listens on `127.0.0.1:8000`. A Service cannot reach loopback inside the pod, so the chart binds `0.0.0.0` and sets `--forwarded-allow-ips` so the ingress `X-Forwarded-Proto` header is visible. The app still sets `SECURE_PROXY_SSL_HEADER`. `PYTHONPATH` is the app directory, because Gunicorn imports `myproject.wsgi` from the module path and does not add the working directory itself.

```mermaid
flowchart TB
  subgraph pod [Web pod]
    app["Gunicorn :8000"]
  end
  svc[Service port 80] --> app
  app --> pg[(PostgreSQL)]
```

`SIGTERM` is Gunicorn's graceful stop. The pod waits longer than `--graceful-timeout`.

Probes are TCP. They do not send a Host header, and an HTTPS redirect does not affect them. Django does not ship a health route. Set `web.readinessPath` only for a view that returns 200 with no redirect, and set `web.probeHost` to a name in `ALLOWED_HOSTS`. The kubelet would otherwise call the pod IP, and Django rejects that host. Liveness stays TCP so a check that also pings the database does not restart the pod.

Static files are collected when the image is built. The [static files guide](https://docs.djangoproject.com/en/6.1/howto/static-files/deployment/) then serves `STATIC_ROOT` from a web server, a CDN, or object storage.

---

## 3. Workloads

| Django | Kubernetes object | Why |
|---|---|---|
| Gunicorn or Uvicorn, not `runserver` | Deployment `web`, 2 replicas | Replicas are the "multiple application instances behind a load balancer" path. Two replicas and `maxUnavailable: 0` keep one pod serving during a rollout. |
| `manage.py check --deploy` | Init container on the migrate Job | The checklist's automated checks fail the deploy before traffic changes. |
| `manage.py migrate --noinput` | Job, hook `pre-install,pre-upgrade` | Schema changes finish before the new pods serve. `--noinput` is the non-interactive flag. |
| `manage.py clearsessions` | CronJob, once a day, `Forbid` | The checklist says to clear old database sessions. One run at a time. |
| Celery worker | Optional Deployment per queue | Not part of Django. Off until the app has tasks. The broker is RabbitMQ. |
| Celery beat | Optional Deployment, 1 replica, `Recreate` | A second beat process would schedule the same tasks twice. |
| RabbitMQ | Optional `RabbitmqCluster` | The [Cluster Operator](https://www.rabbitmq.com/kubernetes/operator/install-operator) creates the broker, the Service, and the default-user Secret. This chart does not write a StatefulSet. The migrate hook does not wait on that Secret. |

```mermaid
sequenceDiagram
  participant Helm
  participant Hook as Weight -10
  participant Migrate as Migrate Job -5
  participant Apps as Web Deployment

  Helm->>Hook: ServiceAccount, env ConfigMap, Secret
  Helm->>Migrate: check --deploy, then migrate --noinput
  Migrate-->>Helm: exit 0
  Helm->>Apps: roll web
```

`migrate.strategy: init` runs those two containers on each new web pod, and on Celery worker and beat pods when those are enabled. PostgreSQL serializes concurrent `migrate` runs. The clearsessions CronJob does not migrate.

---

## 4. Settings the chart expects the app to honor

| Env | Checklist |
|---|---|
| `SECRET_KEY` in the secret | Must be random, secret, and different per environment |
| `DEBUG=False` | Debug leaks settings and source |
| `ALLOWED_HOSTS` | Required when debug is off |
| `DATABASE_URL` with the PostgreSQL scheme | Database passwords are treated like `SECRET_KEY`. The chart does not install PostgreSQL |
| `CSRF_COOKIE_SECURE`, `SESSION_COOKIE_SECURE` | Set once the public site is HTTPS |
| `CSRF_TRUSTED_ORIGINS` | Public origin, including `https://` |

Local-memory cache and local media are per pod. With two web replicas, use a shared cache and object storage for uploads.

---

## 5. What this chart leaves out

| Not in the chart | Why |
|---|---|
| PostgreSQL, the RabbitMQ Cluster Operator, Redis, object storage, backups | They outlive an app release. The chart can submit a `RabbitmqCluster`; the operator has to be installed already |
| A static-file server | `collectstatic` belongs in the image. Serving `STATIC_ROOT` is WhiteNoise, nginx, or a bucket |
| Celery, until you enable it | Django's deploy guide does not include it |
| Module boundaries inside the project | That is application code |

---

## 6. Overlap with the Laravel charts

The same four rules show up in the Laravel charts in this repository: one image split into a web Deployment and background processes, migrations finished before traffic, PostgreSQL outside the release, and local files or a per-process cache that break once more than one web pod is running.

`clearsessions` only deletes expired database sessions. It is not a task scheduler. Celery is a separate project, off by default.
