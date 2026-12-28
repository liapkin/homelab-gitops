{{- define "app.labels" -}}
app.kubernetes.io/name: budget-tracker
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
{{- define "app.tag" -}}
{{ required "images.tag must be set, see gitops/envs" .Values.images.tag }}
{{- end }}
{{- define "app.locked" -}}
allowPrivilegeEscalation: false
readOnlyRootFilesystem: true
capabilities: { drop: [ALL] }
{{- end }}
