# Documentation

Read in this order.

| | Document | Contents |
|---|----------|----------|
| 01 | [Hosting a Helm chart repository](01-hosting-helm-repo.md) | Classic repository: `index.yaml`, packages, GitHub Pages |
| 02 | [Publish workflow](02-publish-helm-workflow.md) | `.github/workflows/publish-helm.yml` |
| 03 | [Chart changelog](03-chart-changelog.md) | `CHANGELOG.md` and `artifacthub.io/changes` |
| 04 | [Helm OCI registries](04-helm-oci.md) | `helm push`, `helm install oci://`, registry paths |
| 05 | [OCI publish (GHCR)](05-publish-helm-oci-workflow.md) | Same workflow pushes chart versions to `ghcr.io` |
| 06 | [Migrating a Helm chart repository to OCI](06-migrate-to-oci.md) | Moving consumers from the classic repository to OCI |
| 07 | [Artifact Hub](07-artifact-hub.md) | Registering the published repository |
| 08 | [Microservice chart standardization](08-microservices-helm-standardization.md) | Design note on starters for many service charts |
| 09 | [Laravel chart architecture](09-laravel-chart-architecture.md) | Why the Laravel chart uses each Kubernetes resource, with diagrams |
| 10 | [Laravel and PHP for a web app](10-laravel-php-web-app.md) | How a Laravel app is built, how that maps onto the chart, and the practices that match it |
| 11 | [Laravel Go chart architecture](11-laravel-go-chart-architecture.md) | Why the Laravel Go chart uses each Kubernetes resource, with diagrams |
| 12 | [Django chart architecture](12-django-chart-architecture.md) | Why the Django chart runs Gunicorn, migrations, and session cleanup the way it does |
