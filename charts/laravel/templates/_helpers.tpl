{{/*
Expand the name of the chart.
*/}}
{{- define "laravel.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Fully qualified app name.
*/}}
{{- define "laravel.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{- define "laravel.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Resource name with a suffix, truncated to 63 characters.
Usage: include "laravel.componentName" (list . "web")
*/}}
{{- define "laravel.componentName" -}}
{{- $root := index . 0 -}}
{{- $suffix := index . 1 -}}
{{- printf "%s-%s" (include "laravel.fullname" $root) $suffix | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel.labels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
helm.sh/chart: {{ include "laravel.chart" $ }}
app.kubernetes.io/name: {{ include "laravel.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
app.kubernetes.io/part-of: laravel
app.kubernetes.io/managed-by: {{ $.Release.Service }}
{{- if $.Values.image.tag }}
app.kubernetes.io/version: {{ $.Values.image.tag | quote }}
{{- else if $.Chart.AppVersion }}
app.kubernetes.io/version: {{ $.Chart.AppVersion | quote }}
{{- end }}
{{- if $component }}
app.kubernetes.io/component: {{ $component }}
{{- end }}
{{- with $.Values.commonLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel.selectorLabels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
app.kubernetes.io/name: {{ include "laravel.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
{{- if $component }}
app.kubernetes.io/component: {{ $component }}
{{- end }}
{{- end }}

{{- define "laravel.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "laravel.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "laravel.configMapName" -}}
{{- printf "%s-env" (include "laravel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel.nginxConfigName" -}}
{{- printf "%s-nginx" (include "laravel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel.phpFpmConfigName" -}}
{{- printf "%s-php-fpm" (include "laravel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel.secretName" -}}
{{- if .Values.secret.name }}
{{- .Values.secret.name }}
{{- else }}
{{- printf "%s-app" (include "laravel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "laravel.externalSecretTargetName" -}}
{{- if .Values.externalSecret.target.name }}
{{- .Values.externalSecret.target.name }}
{{- else }}
{{- include "laravel.secretName" . }}
{{- end }}
{{- end }}

{{- define "laravel.pvcName" -}}
{{- printf "%s-storage" (include "laravel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel.image" -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag }}
{{- end }}

{{/*
Annotations so the migrate hook can see the ServiceAccount, env, and Secret.
Empty when migrations are disabled or run as an init container.
*/}}
{{- define "laravel.preHookAnnotations" -}}
{{- if and .Values.migrate.enabled (eq .Values.migrate.strategy "hook") -}}
helm.sh/hook: pre-install,pre-upgrade
helm.sh/hook-weight: "-10"
helm.sh/hook-delete-policy: before-hook-creation
{{- end -}}
{{- end }}

{{- define "laravel.httpPort" -}}
{{- if eq .Values.web.server "nginx" -}}
{{- .Values.web.nginx.port -}}
{{- else if eq .Values.web.server "octane" -}}
{{- .Values.web.octane.port -}}
{{- else -}}
{{- .Values.web.frankenphp.port -}}
{{- end -}}
{{- end }}

{{- define "laravel.envFrom" -}}
- configMapRef:
    name: {{ include "laravel.configMapName" . }}
{{- if .Values.existingSecret }}
- secretRef:
    name: {{ .Values.existingSecret }}
{{- end }}
{{- if .Values.secret.enabled }}
- secretRef:
    name: {{ include "laravel.secretName" . }}
{{- end }}
{{- if .Values.externalSecret.enabled }}
- secretRef:
    name: {{ include "laravel.externalSecretTargetName" . }}
{{- end }}
{{- with .Values.extraEnvFrom }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel.podAnnotations" -}}
{{- $ := .root -}}
checksum/config: {{ list $.Values.config.env $.Values.extraEnv | toYaml | sha256sum }}
checksum/optimize: {{ $.Values.optimize.enabled | toString | sha256sum }}
{{- if $.Values.secret.enabled }}
checksum/secret: {{ $.Values.secret.stringData | toYaml | sha256sum }}
{{- end }}
{{- if or $.Values.existingSecret $.Values.externalSecret.enabled }}
checksum/external-secret: {{ list $.Values.externalSecret.data $.Values.externalSecret.dataFrom $.Values.existingSecret | toYaml | sha256sum }}
{{- end }}
{{- if .nginx }}
checksum/nginx: {{ list $.Values.web.nginx $.Values.app.workdir $.Values.phpFpm | toYaml | sha256sum }}
{{- end }}
{{- with $.Values.podAnnotations }}
{{ toYaml . }}
{{- end }}
{{- with $.Values.commonAnnotations }}
{{ toYaml . }}
{{- end }}
{{- if $.Values.istio.enabled }}
{{- if ne ($.Values.istio.sidecarInjectAnnotation | toString) "" }}
sidecar.istio.io/inject: {{ $.Values.istio.sidecarInjectAnnotation | quote }}
{{- end }}
{{- with $.Values.istio.podAnnotations }}
{{ toYaml . }}
{{- end }}
{{- end }}
{{- if .defaultContainer }}
kubectl.kubernetes.io/default-container: {{ .defaultContainer | quote }}
{{- end }}
{{- end }}

{{- define "laravel.podLabels" -}}
{{- $ := .root -}}
{{- include "laravel.labels" (dict "root" $ "component" .component) }}
{{- if and $.Values.istio.enabled $.Values.istio.revision }}
istio.io/rev: {{ $.Values.istio.revision | quote }}
{{- end }}
{{- with $.Values.podLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
nodeSelector, affinity, tolerations, topology spread, priority and runtime class.
.local is the workload values map. .component is the selector component.
*/}}
{{- define "laravel.podScheduling" -}}
{{- $root := .root -}}
{{- $local := .local -}}
{{- $component := .component -}}
{{- with ($local.priorityClassName | default $root.Values.priorityClassName) }}
priorityClassName: {{ . | quote }}
{{- end }}
{{- with ($local.runtimeClassName | default $root.Values.runtimeClassName) }}
runtimeClassName: {{ . | quote }}
{{- end }}
{{- with ($local.nodeSelector | default $root.Values.nodeSelector) }}
nodeSelector:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with ($local.affinity | default $root.Values.affinity) }}
affinity:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- with ($local.tolerations | default $root.Values.tolerations) }}
tolerations:
  {{- toYaml . | nindent 2 }}
{{- end }}
{{- if $root.Values.topologySpread.enabled }}
topologySpreadConstraints:
  {{- range $root.Values.topologySpread.constraints }}
  - maxSkew: {{ .maxSkew }}
    topologyKey: {{ .topologyKey | quote }}
    whenUnsatisfiable: {{ .whenUnsatisfiable }}
    labelSelector:
      matchLabels:
        {{- include "laravel.selectorLabels" (dict "root" $root "component" $component) | nindent 8 }}
  {{- end }}
{{- end }}
{{- end }}

{{- define "laravel.mountsPersistence" -}}
{{- $workload := .workload -}}
{{- if and .root.Values.persistence.enabled (has $workload .root.Values.persistence.mountWorkloads) -}}
true
{{- end -}}
{{- end }}

{{- define "laravel.writableVolumeMounts" -}}
{{- $ := .root -}}
- name: tmp
  mountPath: /tmp
- name: storage-framework
  mountPath: {{ $.Values.app.workdir }}/storage/framework
- name: storage-logs
  mountPath: {{ $.Values.app.workdir }}/storage/logs
- name: storage-app
  mountPath: {{ $.Values.app.workdir }}/storage/app
- name: bootstrap-cache
  mountPath: {{ $.Values.app.workdir }}/bootstrap/cache
{{- with $.Values.extraVolumeMounts }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel.volumes" -}}
{{- $ := .root -}}
- name: tmp
  emptyDir: {}
- name: storage-framework
  emptyDir: {}
- name: storage-logs
  emptyDir: {}
- name: bootstrap-cache
  emptyDir: {}
- name: storage-app
  {{- if include "laravel.mountsPersistence" (dict "root" $ "workload" .workload) }}
  persistentVolumeClaim:
    claimName: {{ include "laravel.pvcName" $ }}
  {{- else }}
  emptyDir: {}
  {{- end }}
{{- if and (eq .workload "web") (eq $.Values.web.server "nginx") }}
- name: public
  emptyDir: {}
- name: nginx-config
  configMap:
    name: {{ include "laravel.nginxConfigName" $ }}
{{- if $.Values.phpFpm.pool.enabled }}
- name: php-fpm-pool
  configMap:
    name: {{ include "laravel.phpFpmConfigName" $ }}
{{- end }}
{{- end }}
{{- with $.Values.extraVolumes }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel.prepareInit" -}}
{{- $ := .root -}}
{{- $optimize := $.Values.optimize.enabled -}}
{{- if hasKey . "optimize" -}}
{{- $optimize = .optimize -}}
{{- end -}}
- name: prepare
  image: {{ include "laravel.image" $ }}
  imagePullPolicy: {{ $.Values.image.pullPolicy }}
  workingDir: {{ $.Values.app.workdir | quote }}
  command: ["sh", "-c"]
  args:
    - |
      set -eu
      mkdir -p storage/app/public storage/framework/cache/data storage/framework/sessions storage/framework/views storage/framework/testing storage/logs bootstrap/cache
      {{- if $optimize }}
      php artisan optimize
      {{- end }}
      {{- if .share }}
      mkdir -p {{ .share }}
      # cp -a and chmod of the mount point fail without CAP_FOWNER. Copy the tree,
      # then chmod only the files we created.
      cp -R public/. {{ .share }}/
      find {{ .share }} -mindepth 1 -exec chmod a+rX {} +
      {{- end }}
  envFrom:
    {{- include "laravel.envFrom" $ | nindent 4 }}
  {{- with $.Values.extraEnv }}
  env:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  securityContext:
    {{- toYaml $.Values.securityContext | nindent 4 }}
  volumeMounts:
    {{- include "laravel.writableVolumeMounts" (dict "root" $) | nindent 4 }}
    {{- if .share }}
    - name: public
      mountPath: {{ .share }}
    {{- end }}
  resources:
    {{- toYaml $.Values.optimize.resources | nindent 4 }}
{{- end }}

{{- define "laravel.migrateContainer" -}}
- name: migrate
  image: {{ include "laravel.image" . }}
  imagePullPolicy: {{ .Values.image.pullPolicy }}
  workingDir: {{ .Values.app.workdir | quote }}
  command: {{ include "laravel.migrateCommand" . }}
  envFrom:
    {{- include "laravel.envFrom" . | nindent 4 }}
  {{- with .Values.extraEnv }}
  env:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  securityContext:
    {{- toYaml .Values.securityContext | nindent 4 }}
  volumeMounts:
    {{- include "laravel.writableVolumeMounts" (dict "root" .) | nindent 4 }}
  resources:
    {{- toYaml .Values.migrate.resources | nindent 4 }}
{{- end }}

{{/*
Migrate init container. Used when migrate.strategy is init, on every long-lived workload.
--isolated makes the extras no-ops. The scheduler CronJob does not migrate.
*/}}
{{- define "laravel.migrateInit" -}}
{{- if and .Values.migrate.enabled (eq .Values.migrate.strategy "init") }}
{{- include "laravel.migrateContainer" . }}
{{- end }}
{{- end }}

{{- define "laravel.migrateCommand" -}}
{{- $cmd := list "php" "artisan" "migrate" -}}
{{- if .Values.migrate.force -}}
{{- $cmd = append $cmd "--force" -}}
{{- end -}}
{{- if .Values.migrate.isolated -}}
{{- $cmd = append $cmd "--isolated" -}}
{{- end -}}
{{- range .Values.migrate.extraArgs -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{/*
Queue worker argv for one pool. Missing keys inherit workers.*.
*/}}
{{- define "laravel.queueWorkCommand" -}}
{{- $ := .root -}}
{{- $pool := .pool -}}
{{- $connection := $.Values.workers.connection -}}
{{- if hasKey $pool "connection" -}}{{- $connection = $pool.connection -}}{{- end -}}
{{- $sleep := $.Values.workers.sleep -}}
{{- if hasKey $pool "sleep" -}}{{- $sleep = $pool.sleep -}}{{- end -}}
{{- $tries := $.Values.workers.tries -}}
{{- if hasKey $pool "tries" -}}{{- $tries = $pool.tries -}}{{- end -}}
{{- $timeout := $.Values.workers.timeout -}}
{{- if hasKey $pool "timeout" -}}{{- $timeout = $pool.timeout -}}{{- end -}}
{{- $maxTime := $.Values.workers.maxTime -}}
{{- if hasKey $pool "maxTime" -}}{{- $maxTime = $pool.maxTime -}}{{- end -}}
{{- $memory := $.Values.workers.memory -}}
{{- if hasKey $pool "memory" -}}{{- $memory = $pool.memory -}}{{- end -}}
{{- $queues := $.Values.workers.queues -}}
{{- if hasKey $pool "queues" -}}{{- $queues = $pool.queues -}}{{- end -}}
{{- $maxJobs := $.Values.workers.maxJobs -}}
{{- if hasKey $pool "maxJobs" -}}{{- $maxJobs = $pool.maxJobs -}}{{- end -}}
{{- $force := $.Values.workers.force -}}
{{- if hasKey $pool "force" -}}{{- $force = $pool.force -}}{{- end -}}
{{- $cmd := list "php" "artisan" "queue:work" $connection "--sleep" (printf "%v" $sleep) "--tries" (printf "%v" $tries) "--timeout" (printf "%v" $timeout) "--max-time" (printf "%v" $maxTime) "--memory" (printf "%v" $memory) -}}
{{- if $queues -}}
{{- $cmd = append $cmd "--queue" $queues -}}
{{- end -}}
{{- if gt (int $maxJobs) 0 -}}
{{- $cmd = append $cmd "--max-jobs" (printf "%v" $maxJobs) -}}
{{- end -}}
{{- if $force -}}
{{- $cmd = append $cmd "--force" -}}
{{- end -}}
{{- range ($pool.extraArgs | default list) -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{- define "laravel.poolReplicas" -}}
{{- $pool := .pool -}}
{{- if hasKey $pool "replicaCount" -}}
{{- $pool.replicaCount -}}
{{- else -}}
{{- .root.Values.workers.replicaCount -}}
{{- end -}}
{{- end }}

{{- define "laravel.webPhpCommand" -}}
{{- if .Values.web.command -}}
{{- toJson .Values.web.command -}}
{{- else if eq .Values.web.server "octane" -}}
{{- $cmd := list "php" "artisan" "octane:start" (printf "--server=%s" .Values.web.octane.server) (printf "--host=%s" .Values.web.octane.host) (printf "--port=%v" .Values.web.octane.port) -}}
{{- range .Values.web.octane.extraArgs -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- else if eq .Values.web.server "frankenphp" -}}
{{- $cmd := list "frankenphp" "php-server" "-l" (printf ":%v" .Values.web.frankenphp.port) "-r" .Values.web.frankenphp.root -}}
{{- range .Values.web.frankenphp.extraArgs -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end -}}
{{- end }}

{{/*
Nginx config. Dollar signs are Helm variables, so every Nginx variable is a quoted string.
SCRIPT_FILENAME is set after /etc/nginx/fastcgi_params so it is the path PHP-FPM opens.
A relative include would be resolved next to this file, because nginx is started with -c.
<app.workdir>/public + $fastcgi_script_name. That matches the Laravel deployment sample
(root = public, requests for index.php only). The PHP container must have the app at the same path.
*/}}
{{- define "laravel.nginxConf" -}}
worker_processes auto;
error_log /dev/stderr warn;
pid /tmp/nginx.pid;
daemon off;

events {
    worker_connections 1024;
}

http {
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    access_log /dev/stdout;
    sendfile on;
    server_tokens off;
    client_max_body_size {{ .Values.web.nginx.clientMaxBodySize }};
    client_body_temp_path /tmp/client_body;
    map {{ "$http_x_forwarded_proto" }} {{ "$laravel_forwarded_proto" }} {
        default {{ "$http_x_forwarded_proto" }};
        ""      {{ "$scheme" }};
    }
    map {{ "$http_x_forwarded_host" }} {{ "$laravel_forwarded_host" }} {
        default {{ "$http_x_forwarded_host" }};
        ""      {{ "$host" }};
    }
    map {{ "$http_x_forwarded_port" }} {{ "$laravel_forwarded_port" }} {
        default {{ "$http_x_forwarded_port" }};
        ""      {{ "$server_port" }};
    }
    proxy_temp_path /tmp/proxy;
    fastcgi_temp_path /tmp/fastcgi;
    uwsgi_temp_path /tmp/uwsgi;
    scgi_temp_path /tmp/scgi;

    server {
        listen {{ .Values.web.nginx.port }};
        {{- if .Values.web.nginx.ipv6 }}
        listen [::]:{{ .Values.web.nginx.port }};
        {{- end }}
        server_name _;
        root {{ .Values.app.workdir }}/public;

        add_header X-Frame-Options "SAMEORIGIN" always;
        add_header X-Content-Type-Options "nosniff" always;

        index index.php;
        charset utf-8;
        {{- if .Values.web.nginx.realIp.enabled }}
        {{- range .Values.web.nginx.realIp.from }}
        set_real_ip_from {{ . }};
        {{- end }}
        real_ip_header {{ .Values.web.nginx.realIp.header }};
        real_ip_recursive on;
        {{- end }}

        location ^~ /storage/ {
            alias {{ .Values.app.workdir }}/storage/app/public/;
        }

        location / {
            try_files {{ "$uri $uri/ /index.php?$query_string" }};
        }

        location = /favicon.ico { access_log off; log_not_found off; }
        location = /robots.txt { access_log off; log_not_found off; }

        error_page 404 /index.php;

        location ~ ^/index\.php(/|$) {
            fastcgi_pass 127.0.0.1:{{ .Values.phpFpm.port }};
            include /etc/nginx/fastcgi_params;
            fastcgi_param SCRIPT_FILENAME {{ printf "%s%s%s" .Values.app.workdir "/public" "$fastcgi_script_name" }};
            fastcgi_param HTTP_X_FORWARDED_FOR {{ "$proxy_add_x_forwarded_for" }};
            fastcgi_param HTTP_X_FORWARDED_PROTO {{ "$laravel_forwarded_proto" }};
            fastcgi_param HTTP_X_FORWARDED_HOST {{ "$laravel_forwarded_host" }};
            fastcgi_param HTTP_X_FORWARDED_PORT {{ "$laravel_forwarded_port" }};
            fastcgi_read_timeout {{ .Values.web.nginx.fastcgiReadTimeout }};
            fastcgi_buffer_size {{ .Values.web.nginx.fastcgiBufferSize }};
            fastcgi_buffers {{ .Values.web.nginx.fastcgiBuffers }};
            fastcgi_busy_buffers_size {{ .Values.web.nginx.fastcgiBusyBuffersSize }};
            fastcgi_hide_header X-Powered-By;
        }

        location ~ \.php$ {
            return 404;
        }

        location ~ /\.(?!well-known).* {
            deny all;
        }
    }
}
{{- end }}
