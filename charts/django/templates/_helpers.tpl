{{- define "django.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "django.fullname" -}}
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

{{- define "django.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "django.componentName" -}}
{{- $root := index . 0 -}}
{{- $suffix := index . 1 -}}
{{- if gt (len $suffix) 48 -}}
{{- fail (printf "resource suffix %q is longer than 48 characters" $suffix) -}}
{{- end -}}
{{- $base := include "django.fullname" $root | trunc (int (sub 62 (len $suffix))) | trimSuffix "-" -}}
{{- printf "%s-%s" $base $suffix -}}
{{- end }}

{{- define "django.labels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
helm.sh/chart: {{ include "django.chart" $ }}
app.kubernetes.io/name: {{ include "django.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
app.kubernetes.io/part-of: django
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

{{- define "django.selectorLabels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
app.kubernetes.io/name: {{ include "django.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
{{- if $component }}
app.kubernetes.io/component: {{ $component }}
{{- end }}
{{- end }}

{{- define "django.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "django.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "django.configMapName" -}}
{{- printf "%s-env" (include "django.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "django.secretName" -}}
{{- if .Values.secret.name }}
{{- .Values.secret.name }}
{{- else }}
{{- printf "%s-app" (include "django.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "django.externalSecretTargetName" -}}
{{- if .Values.externalSecret.target.name }}
{{- .Values.externalSecret.target.name }}
{{- else }}
{{- include "django.secretName" . }}
{{- end }}
{{- end }}

{{- define "django.pvcName" -}}
{{- printf "%s-media" (include "django.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "django.rabbitmqClusterName" -}}
{{- $base := include "django.fullname" . | trunc 41 | trimSuffix "-" -}}
{{- printf "%s-rabbitmq" $base | trunc 50 | trimSuffix "-" -}}
{{- end }}

{{- define "django.rabbitmqSecretName" -}}
{{- printf "%s-default-user" (include "django.rabbitmqClusterName" .) -}}
{{- end }}

{{- define "django.image" -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag }}
{{- end }}

{{- define "django.preHookAnnotations" -}}
{{- if and .Values.migrate.enabled (eq .Values.migrate.strategy "hook") -}}
helm.sh/hook: pre-install,pre-upgrade
helm.sh/hook-weight: "-10"
helm.sh/hook-delete-policy: before-hook-creation
{{- end -}}
{{- end }}

{{- define "django.envFrom" -}}
- configMapRef:
    name: {{ include "django.configMapName" . }}
{{- if .Values.existingSecret }}
- secretRef:
    name: {{ .Values.existingSecret }}
{{- end }}
{{- if .Values.secret.enabled }}
- secretRef:
    name: {{ include "django.secretName" . }}
{{- end }}
{{- if .Values.externalSecret.enabled }}
- secretRef:
    name: {{ include "django.externalSecretTargetName" . }}
{{- end }}
{{- with .Values.extraEnvFrom }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "django.runtimeEnv" -}}
- name: PYTHONDONTWRITEBYTECODE
  value: "1"
- name: PYTHONUNBUFFERED
  value: "1"
- name: PYTHONPATH
  value: {{ required "app.workdir is required" .workdir | quote }}
- name: HOME
  value: /tmp
- name: TMPDIR
  value: /tmp
{{- if .rabbitmqCluster }}
- name: RABBITMQ_USERNAME
  valueFrom:
    secretKeyRef:
      name: {{ .rabbitmqCluster }}-default-user
      key: username
- name: RABBITMQ_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ .rabbitmqCluster }}-default-user
      key: password
- name: RABBITMQ_HOST
  valueFrom:
    secretKeyRef:
      name: {{ .rabbitmqCluster }}-default-user
      key: host
- name: RABBITMQ_PORT
  valueFrom:
    secretKeyRef:
      name: {{ .rabbitmqCluster }}-default-user
      key: port
{{- end }}
{{- with .extraEnv }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "django.podAnnotations" -}}
{{- $ := .root -}}
checksum/config: {{ list $.Values.config.env $.Values.extraEnv $.Values.rabbitmq.enabled | toYaml | sha256sum }}
{{- if $.Values.secret.enabled }}
checksum/secret: {{ $.Values.secret.stringData | toYaml | sha256sum }}
{{- end }}
{{- if or $.Values.existingSecret $.Values.externalSecret.enabled }}
checksum/external-secret: {{ list $.Values.externalSecret.data $.Values.externalSecret.dataFrom $.Values.existingSecret | toYaml | sha256sum }}
{{- end }}
{{- with $.Values.podAnnotations }}
{{ toYaml . }}
{{- end }}
{{- with $.Values.commonAnnotations }}
{{ toYaml . }}
{{- end }}
{{- if .defaultContainer }}
kubectl.kubernetes.io/default-container: {{ .defaultContainer | quote }}
{{- end }}
{{- end }}

{{- define "django.podLabels" -}}
{{- $ := .root -}}
{{- include "django.labels" (dict "root" $ "component" .component) }}
{{- with $.Values.podLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "django.podScheduling" -}}
{{- $root := .root -}}
{{- $local := .local -}}
{{- $component := .component -}}
{{- with ($local.priorityClassName | default $root.Values.priorityClassName) }}
priorityClassName: {{ . | quote }}
{{- end }}
{{- $runtime := $root.Values.runtimeClassName -}}
{{- if and (hasKey $local "runtimeClassName") $local.runtimeClassName -}}
{{- $runtime = $local.runtimeClassName -}}
{{- end }}
{{- with $runtime }}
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
        {{- include "django.selectorLabels" (dict "root" $root "component" $component) | nindent 8 }}
  {{- end }}
{{- end }}
{{- end }}

{{- define "django.mountsMedia" -}}
{{- if and .root.Values.persistence.enabled (has .workload .root.Values.persistence.mountWorkloads) -}}
true
{{- end -}}
{{- end }}

{{- define "django.volumeMounts" -}}
{{- $ := .root -}}
- name: tmp
  mountPath: /tmp
{{- if include "django.mountsMedia" (dict "root" $ "workload" .workload) }}
- name: media
  mountPath: {{ $.Values.persistence.mountPath | quote }}
{{- end }}
{{- with $.Values.extraVolumeMounts }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "django.volumes" -}}
{{- $ := .root -}}
- name: tmp
  emptyDir: {}
{{- if include "django.mountsMedia" (dict "root" $ "workload" .workload) }}
- name: media
  persistentVolumeClaim:
    claimName: {{ include "django.pvcName" $ }}
{{- end }}
{{- with $.Values.extraVolumes }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "django.migrateCommand" -}}
{{- $cmd := list .Values.app.python "manage.py" "migrate" -}}
{{- if .Values.migrate.noInput -}}
{{- $cmd = append $cmd "--noinput" -}}
{{- end -}}
{{- range .Values.migrate.extraArgs -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{- define "django.checkCommand" -}}
{{- toJson (list .Values.app.python "manage.py" "check" "--deploy") -}}
{{- end }}

{{- define "django.webCommand" -}}
{{- if .Values.web.command -}}
{{- toJson .Values.web.command -}}
{{- else if eq .Values.web.server "uvicorn" -}}
{{- $cmd := list "uvicorn" .Values.app.asgi "--host" "0.0.0.0" "--port" (printf "%v" .Values.web.port) "--workers" (printf "%v" .Values.web.workers) "--timeout-graceful-shutdown" (printf "%v" .Values.web.gracefulTimeoutSeconds) -}}
{{- toJson $cmd -}}
{{- else -}}
{{- $cmd := list "gunicorn" .Values.app.wsgi "--bind" (printf "0.0.0.0:%v" .Values.web.port) "--workers" (printf "%v" .Values.web.workers) "--graceful-timeout" (printf "%v" .Values.web.gracefulTimeoutSeconds) "--worker-tmp-dir" "/tmp" "--access-logfile" "-" "--error-logfile" "-" "--forwarded-allow-ips" .Values.web.forwardedAllowIps -}}
{{- toJson $cmd -}}
{{- end -}}
{{- end }}

{{- define "django.celeryCommand" -}}
{{- $ := .root -}}
{{- $pool := .pool -}}
{{- $queue := $pool.queue | default "celery" -}}
{{- $concurrency := $pool.concurrency | default $.Values.celery.concurrency -}}
{{- $cmd := list "celery" "-A" $.Values.app.celery "worker" "-Q" $queue "--concurrency" (printf "%v" $concurrency) "--loglevel" $.Values.celery.logLevel -}}
{{- if gt (int $.Values.celery.timeLimitSeconds) 0 -}}
{{- $cmd = append $cmd "--time-limit" -}}
{{- $cmd = append $cmd (printf "%v" $.Values.celery.timeLimitSeconds) -}}
{{- end -}}
{{- range ($pool.extraArgs | default list) -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{- define "django.poolReplicas" -}}
{{- if hasKey .pool "replicaCount" -}}
{{- .pool.replicaCount -}}
{{- else -}}
{{- .root.Values.celery.replicaCount -}}
{{- end -}}
{{- end }}

{{- define "django.pythonContainer" -}}
{{- $ := .root -}}
- name: {{ .name }}
  image: {{ include "django.image" $ }}
  imagePullPolicy: {{ $.Values.image.pullPolicy }}
  workingDir: {{ $.Values.app.workdir | quote }}
  command: {{ .command }}
  securityContext:
    {{- toYaml $.Values.securityContext | nindent 4 }}
  envFrom:
    {{- include "django.envFrom" $ | nindent 4 }}
  env:
    {{- include "django.runtimeEnv" (dict "extraEnv" $.Values.extraEnv "workdir" $.Values.app.workdir "rabbitmqCluster" "") | nindent 4 }}
  resources:
    {{- toYaml .resources | nindent 4 }}
  volumeMounts:
    {{- include "django.volumeMounts" (dict "root" $ "workload" .workload) | nindent 4 }}
{{ end }}

{{/*
check --deploy then migrate, as init containers, when migrate.strategy is init.
*/}}
{{- define "django.migrateInits" -}}
{{- $ := .root -}}
{{- if and $.Values.migrate.enabled (eq $.Values.migrate.strategy "init") }}
{{- if $.Values.migrate.checkDeploy }}
{{- include "django.pythonContainer" (dict "root" $ "name" "check-deploy" "workload" .workload "command" (include "django.checkCommand" $) "resources" $.Values.migrate.resources) }}
{{ end -}}
{{- include "django.pythonContainer" (dict "root" $ "name" "migrate" "workload" .workload "command" (include "django.migrateCommand" $) "resources" $.Values.migrate.resources) }}
{{- end }}
{{- end }}
