# Changelog

Changelog for the `laravel` chart. Newer versions go at the top. See [docs/03-chart-changelog.md](../../docs/03-chart-changelog.md).

## 0.1.1

- The web init container copies `public/` with `cp -R` and chmods the copied files only. `cp -a` and `chmod` of the emptyDir mount failed without `CAP_FOWNER`.
- Nginx includes `/etc/nginx/fastcgi_params` by absolute path. A relative include was resolved next to the chart config, and Nginx did not start.

## 0.1.0

- Initial chart: Nginx and PHP-FPM web pods, queue workers, scheduler CronJob, and a migrate hook, with production pod security defaults. Default database driver is PostgreSQL (`pgsql`).
