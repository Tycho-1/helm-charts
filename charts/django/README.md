# django

Production [Django](https://docs.djangoproject.com/en/6.1/howto/deployment/) chart for a web app. The resource decisions are in [docs/12-django-chart-architecture.md](../../docs/12-django-chart-architecture.md).

`manage.py runserver` is not a production server. The chart runs Gunicorn (WSGI) or Uvicorn (ASGI). PostgreSQL stays outside the release. The placeholder `DATABASE_URL` uses the `postgres` scheme and has no password.

| Django | This chart |
|---|---|
| `gunicorn myproject.wsgi` ([Gunicorn howto](https://docs.djangoproject.com/en/6.1/howto/deployment/wsgi/gunicorn/)) | Web Deployment. Bind is `0.0.0.0`, because the documented default `127.0.0.1` is not reachable from the Service. |
| `manage.py check --deploy` | Init container on the migrate Job |
| `manage.py migrate` | Helm pre-upgrade Job, `--noinput` |
| Database sessions, cleared on a schedule ([checklist](https://docs.djangoproject.com/en/6.1/howto/deployment/checklist/#sessions)) | One daily CronJob, `manage.py clearsessions` |
| `collectstatic`, then a web server or object storage serves `STATIC_ROOT` | Done in the image build. The chart does not serve static files with `runserver`. |
| Celery | Off until `celery.enabled`. Not part of Django itself. Its broker is RabbitMQ. |

## Install

```bash
helm install my-app ./charts/django -f my-values.yaml
```

```yaml
image:
  repository: ghcr.io/example/django
  tag: "1.4.2"
app:
  wsgi: myproject.wsgi:application
config:
  env:
    DJANGO_SETTINGS_MODULE: myproject.settings.production
    ALLOWED_HOSTS: app.example.com
    CSRF_TRUSTED_ORIGINS: https://app.example.com
secret:
  enabled: true
  stringData:
    SECRET_KEY: "replace-me"
    DATABASE_URL: "postgres://app:secret@postgres.database.svc:5432/app"
```

Prefer `externalSecret` over `secret.stringData`. Do not commit real secrets.

## What the app must do

The chart injects environment variables. Settings have to read them.

- `SECRET_KEY` from the environment, never from the image.
- `DEBUG` parsed from the string `"False"`. A raw string assigned in Python is still true.
- `ALLOWED_HOSTS` set. Django will not serve when debug is off and this is empty.
- `DATABASE_URL` parsed into `DATABASES` with the PostgreSQL backend.
- `CSRF_COOKIE_SECURE` and `SESSION_COOKIE_SECURE` parsed from `"True"`.
- `CSRF_TRUSTED_ORIGINS` includes the public `https://` origin.
- `SECURE_PROXY_SSL_HEADER = ("HTTP_X_FORWARDED_PROTO", "https")` so Django trusts the ingress. Gunicorn is started with `--forwarded-allow-ips`.
- Cache is not the per-process local memory backend once more than one web pod runs. The [checklist](https://docs.djangoproject.com/en/6.1/howto/deployment/checklist/#caches) calls that out.
- `collectstatic` runs in the image build. Serve `STATIC_ROOT` with WhiteNoise, nginx, or object storage. User uploads (`MEDIA_ROOT`) are untrusted and should not live on a single pod. Use object storage, or a `ReadWriteMany` volume.

`CONN_MAX_AGE` is a settings value, not a chart flag. Set it in the app if connecting to PostgreSQL dominates request time. Each Gunicorn worker keeps its own connection.

## Image contract

UID/GID `1000`, read-only root filesystem, no service-account token. `python`, `manage.py`, and `gunicorn` are on `PATH` in `app.workdir`. `PYTHONPATH` is that same directory: Gunicorn, Uvicorn, and Celery import the project from the module path, and the working directory is not on it. Set `extraEnv` if the image needs a different `PYTHONPATH`. For `web.server: uvicorn`, the image includes `uvicorn` and an ASGI application. `/tmp` is the only writable path. `HOME` and `TMPDIR` point there. `PYTHONDONTWRITEBYTECODE` and `PYTHONUNBUFFERED` are set.

Gunicorn gets `SIGTERM` and waits up to `web.gracefulTimeoutSeconds`. The pod grace period is longer than that.

## Processes

- **Web** defaults to 2 replicas, `maxUnavailable: 0`. Probes are TCP on the Gunicorn port, because Django has no built-in health URL. Liveness stays TCP, including when you add an HTTP readiness path, so `SECURE_SSL_REDIRECT` does not restart the pod. Set `web.readinessPath` only for a view that returns 200 with no redirect, and set `web.probeHost` to a name in `ALLOWED_HOSTS`.
- **Migrate** is a Helm hook. `check --deploy` runs first. Set `migrate.strategy: init` if GitOps does not run Helm hooks. That runs the same two containers on each new web pod, and on Celery pods when Celery is enabled. The clearsessions CronJob does not migrate.
- **clearsessions** runs once a day. Turn it off if sessions are not stored in the database.
- **Celery** is a separate Deployment per queue, plus an optional beat Deployment locked to one replica. Enable it only when the app has tasks. [Celery's broker is RabbitMQ](https://docs.celeryq.dev/en/stable/getting-started/backends-and-brokers/rabbitmq.html). Install the [Cluster Operator](https://www.rabbitmq.com/kubernetes/operator/install-operator) once per cluster (current releases need Kubernetes 1.31 and cert-manager), then set `rabbitmq.enabled`. This chart submits a `RabbitmqCluster`. The operator creates the broker and a Secret named `<cluster>-default-user` with `username`, `password`, `host`, and `port`. The app builds `broker_url` from those four values (the default virtual host is `/`). URL-encode the password. `rabbitmq.replicas` is `1` unless you set it. Use `3` when the queue must survive a node loss. The count must stay odd, and the operator will not scale `3` down to `1` (it can pause at `0`). Celery declares classic queues unless the app sets `task_default_queue_type`. Leave `rabbitmq.enabled` off when the broker already exists. Migrate and clearsessions do not read the broker Secret, so the migrate hook can finish before the operator has created it. Beat writes its schedule under `/tmp`, so a restart starts from an empty schedule file.

## Kubernetes defaults

Non-root, dropped capabilities, memory limits, no CPU limits, topology spread with `ScheduleAnyway`. Ingress and HTTPRoute stay off until you set hosts. A NetworkPolicy can be turned on. It allows DNS, traffic inside the namespace, and PostgreSQL `5432`, AMQP `5672`, Redis `6379`, HTTPS, and mail submission.

`app.kubernetes.io/version` is the image tag. `Chart.appVersion` stays the Django docs generation this chart follows (`6.1`).

The same shape appears in the Laravel charts here: one image, web and background processes kept apart, migrations before traffic, and PostgreSQL outside the release. Django's session cleanup is only `clearsessions`. Celery is optional and is not part of Django.
