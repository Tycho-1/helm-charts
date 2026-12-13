{{/*
Expand the name of the chart.
*/}}
{{- define "laravel-go.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel-go.fullname" -}}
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

{{- define "laravel-go.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel-go.componentName" -}}
{{- $root := index . 0 -}}
{{- $suffix := index . 1 -}}
{{- printf "%s-%s" (include "laravel-go.fullname" $root) $suffix | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel-go.labels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
helm.sh/chart: {{ include "laravel-go.chart" $ }}
app.kubernetes.io/name: {{ include "laravel-go.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
app.kubernetes.io/part-of: laravel-go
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

{{- define "laravel-go.selectorLabels" -}}
{{- $ := .root | default . -}}
{{- $component := "" -}}
{{- if and .root (hasKey . "component") -}}
{{- $component = .component -}}
{{- end -}}
app.kubernetes.io/name: {{ include "laravel-go.name" $ }}
app.kubernetes.io/instance: {{ $.Release.Name }}
{{- if $component }}
app.kubernetes.io/component: {{ $component }}
{{- end }}
{{- end }}

{{- define "laravel-go.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "laravel-go.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "laravel-go.configMapName" -}}
{{- printf "%s-env" (include "laravel-go.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel-go.secretName" -}}
{{- if .Values.secret.name }}
{{- .Values.secret.name }}
{{- else }}
{{- printf "%s-app" (include "laravel-go.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{- define "laravel-go.externalSecretTargetName" -}}
{{- if .Values.externalSecret.target.name }}
{{- .Values.externalSecret.target.name }}
{{- else }}
{{- include "laravel-go.secretName" . }}
{{- end }}
{{- end }}

{{- define "laravel-go.pvcName" -}}
{{- printf "%s-storage" (include "laravel-go.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "laravel-go.image" -}}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag }}
{{- end }}

{{/*
Hook the ServiceAccount, env ConfigMap, and Secret so migrate and schedule:interrupt can read them.
*/}}
{{- define "laravel-go.preHookAnnotations" -}}
{{- if or (and .Values.migrate.enabled (eq .Values.migrate.strategy "hook")) .Values.scheduler.interruptOnDeploy -}}
helm.sh/hook: pre-install,pre-upgrade
helm.sh/hook-weight: "-10"
helm.sh/hook-delete-policy: before-hook-creation
{{- end -}}
{{- end }}

{{- define "laravel-go.envFrom" -}}
- configMapRef:
    name: {{ include "laravel-go.configMapName" . }}
{{- if .Values.existingSecret }}
- secretRef:
    name: {{ .Values.existingSecret }}
{{- end }}
{{- if .Values.secret.enabled }}
- secretRef:
    name: {{ include "laravel-go.secretName" . }}
{{- end }}
{{- if .Values.externalSecret.enabled }}
- secretRef:
    name: {{ include "laravel-go.externalSecretTargetName" . }}
{{- end }}
{{- with .Values.extraEnvFrom }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel-go.podAnnotations" -}}
{{- $ := .root -}}
checksum/config: {{ list $.Values.config.env $.Values.extraEnv | toYaml | sha256sum }}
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

{{- define "laravel-go.podLabels" -}}
{{- $ := .root -}}
{{- include "laravel-go.labels" (dict "root" $ "component" .component) }}
{{- if and $.Values.istio.enabled $.Values.istio.revision }}
istio.io/rev: {{ $.Values.istio.revision | quote }}
{{- end }}
{{- with $.Values.podLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel-go.podScheduling" -}}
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
        {{- include "laravel-go.selectorLabels" (dict "root" $root "component" $component) | nindent 8 }}
  {{- end }}
{{- end }}
{{- end }}

{{- define "laravel-go.mountsPersistence" -}}
{{- if and .root.Values.persistence.enabled (has .workload .root.Values.persistence.mountWorkloads) -}}
true
{{- end -}}
{{- end }}

{{- define "laravel-go.volumeMounts" -}}
{{- $ := .root -}}
- name: tmp
  mountPath: /tmp
- name: storage
  mountPath: {{ $.Values.app.workdir }}/storage
{{- with $.Values.extraVolumeMounts }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel-go.volumes" -}}
{{- $ := .root -}}
- name: tmp
  emptyDir: {}
- name: storage
  {{- if include "laravel-go.mountsPersistence" (dict "root" $ "workload" .workload) }}
  persistentVolumeClaim:
    claimName: {{ include "laravel-go.pvcName" $ }}
  {{- else }}
  emptyDir: {}
  {{- end }}
{{- with $.Values.extraVolumes }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{- define "laravel-go.migrateCommand" -}}
{{- $cmd := list .Values.app.binary "migrate" -}}
{{- if .Values.migrate.force -}}
{{- $cmd = append $cmd "--force" -}}
{{- end -}}
{{- range .Values.migrate.extraArgs -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{- define "laravel-go.migrateContainer" -}}
- name: migrate
  image: {{ include "laravel-go.image" . }}
  imagePullPolicy: {{ .Values.image.pullPolicy }}
  workingDir: {{ .Values.app.workdir | quote }}
  command: {{ include "laravel-go.migrateCommand" . }}
  envFrom:
    {{- include "laravel-go.envFrom" . | nindent 4 }}
  {{- with .Values.extraEnv }}
  env:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  securityContext:
    {{- toYaml .Values.securityContext | nindent 4 }}
  volumeMounts:
    {{- include "laravel-go.volumeMounts" (dict "root" .) | nindent 4 }}
  resources:
    {{- toYaml .Values.migrate.resources | nindent 4 }}
{{- end }}

{{- define "laravel-go.migrateInit" -}}
{{- if and .Values.migrate.enabled (eq .Values.migrate.strategy "init") }}
{{- include "laravel-go.migrateContainer" . }}
{{- end }}
{{- end }}

{{/*
queue:work argv for one pool. Missing keys inherit workers.*.
The production example is: queue:work --concurrency=4
*/}}
{{- define "laravel-go.queueWorkCommand" -}}
{{- $ := .root -}}
{{- $pool := .pool -}}
{{- $connection := $.Values.workers.connection -}}
{{- if hasKey $pool "connection" -}}{{- $connection = $pool.connection -}}{{- end -}}
{{- $concurrency := $.Values.workers.concurrency -}}
{{- if hasKey $pool "concurrency" -}}{{- $concurrency = $pool.concurrency -}}{{- end -}}
{{- $sleep := $.Values.workers.sleep -}}
{{- if hasKey $pool "sleep" -}}{{- $sleep = $pool.sleep -}}{{- end -}}
{{- $maxTime := $.Values.workers.maxTime -}}
{{- if hasKey $pool "maxTime" -}}{{- $maxTime = $pool.maxTime -}}{{- end -}}
{{- $maxJobs := $.Values.workers.maxJobs -}}
{{- if hasKey $pool "maxJobs" -}}{{- $maxJobs = $pool.maxJobs -}}{{- end -}}
{{- $stopWhenEmpty := $.Values.workers.stopWhenEmpty -}}
{{- if hasKey $pool "stopWhenEmpty" -}}{{- $stopWhenEmpty = $pool.stopWhenEmpty -}}{{- end -}}
{{- $queues := $.Values.workers.queues -}}
{{- if hasKey $pool "queues" -}}{{- $queues = $pool.queues -}}{{- end -}}
{{- $cmd := list $.Values.app.binary "queue:work" -}}
{{- if $connection -}}
{{- $cmd = append $cmd $connection -}}
{{- end -}}
{{- if gt (int $concurrency) 0 -}}
{{- $cmd = append $cmd "--concurrency" -}}
{{- $cmd = append $cmd (printf "%v" $concurrency) -}}
{{- end -}}
{{- $cmd = append $cmd "--sleep" -}}
{{- $cmd = append $cmd (printf "%v" $sleep) -}}
{{- if $queues -}}
{{- $cmd = append $cmd "--queue" -}}
{{- $cmd = append $cmd $queues -}}
{{- end -}}
{{- if gt (int $maxTime) 0 -}}
{{- $cmd = append $cmd "--max-time" -}}
{{- $cmd = append $cmd (printf "%v" $maxTime) -}}
{{- end -}}
{{- if gt (int $maxJobs) 0 -}}
{{- $cmd = append $cmd "--max-jobs" -}}
{{- $cmd = append $cmd (printf "%v" $maxJobs) -}}
{{- end -}}
{{- if $stopWhenEmpty -}}
{{- $cmd = append $cmd "--stop-when-empty" -}}
{{- end -}}
{{- range ($pool.extraArgs | default list) -}}
{{- $cmd = append $cmd . -}}
{{- end -}}
{{- toJson $cmd -}}
{{- end }}

{{- define "laravel-go.poolReplicas" -}}
{{- if hasKey .pool "replicaCount" -}}
{{- .pool.replicaCount -}}
{{- else -}}
{{- .root.Values.workers.replicaCount -}}
{{- end -}}
{{- end }}

{{- define "laravel-go.webCommand" -}}
{{- if .Values.web.command -}}
{{- toJson .Values.web.command -}}
{{- else -}}
{{- toJson (list .Values.app.binary) -}}
{{- end -}}
{{- end }}
