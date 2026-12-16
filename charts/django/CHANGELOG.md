# Changelog

Changelog for the `django` chart. Newer versions go at the top. See [docs/03-chart-changelog.md](../../docs/03-chart-changelog.md).

## 0.1.0

- Initial chart for Django 6.1: Gunicorn (or Uvicorn), `migrate --noinput` before traffic, `check --deploy`, and a daily `clearsessions` CronJob. Default database is PostgreSQL. Celery is off until enabled. RabbitMQ is an optional `RabbitmqCluster` for the Cluster Operator.
