{{- /* Tailnet device names. The resolver keeps the slug short enough. */ -}}
{{- define "expedition.host" -}}xp-{{ required "slug" .root.Values.slug }}-{{ .part }}{{- end -}}
{{- define "expedition.url" -}}https://{{ include "expedition.host" . }}.{{ .root.Values.tailnet }}{{- end -}}

{{- define "expedition.labels" -}}
app.kubernetes.io/part-of: expedition-preview
preview.317atc.co.uk/branch: {{ .Values.slug | quote }}
{{- end -}}

{{- /* As in ../stack: on home (ADR 0004), amd64 only, and the first to go. */ -}}
{{- define "expedition.podSpec" -}}
nodeSelector:
  role: interactive
priorityClassName: preview
imagePullSecrets:
  - name: ghcr-pull
# Nothing here talks to Kubernetes.
automountServiceAccountToken: false
enableServiceLinks: false
{{- end -}}

{{- /* A Service and a name on the tailnet, and nowhere else: no Funnel. The
     logins are public knowledge. */ -}}
{{- define "expedition.expose" -}}
apiVersion: v1
kind: Service
metadata:
  name: {{ .part }}
  namespace: xp-{{ .root.Values.slug }}
  labels:
    {{- include "expedition.labels" .root | nindent 4 }}
spec:
  selector:
    app: {{ .app }}
  ports:
    - port: {{ .port }}
      targetPort: {{ .port }}
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: {{ .part }}
  namespace: xp-{{ .root.Values.slug }}
  labels:
    {{- include "expedition.labels" .root | nindent 4 }}
spec:
  ingressClassName: tailscale
  defaultBackend:
    service:
      name: {{ .part }}
      port:
        number: {{ .port }}
  tls:
    - hosts:
        - {{ include "expedition.host" . }}
{{- end -}}

{{- /* The settings of compose.yaml, with https and tailnet names. APP_ENV=dev
     keeps every email, text and call in /dev/inbox. */ -}}
{{- define "expedition.apiEnv" -}}
- { name: APP_ENV, value: dev }
- { name: DATABASE_URL, value: "postgresql+psycopg://expedition_app:app@127.0.0.1:5432/expedition" }
- { name: PUBLIC_URL, value: {{ include "expedition.url" (dict "root" . "part" "web") | quote }} }
- { name: S3_ENDPOINT_URL, value: "http://127.0.0.1:9000" }
# Browsers download files straight from the store.
- { name: S3_PUBLIC_ENDPOINT_URL, value: {{ include "expedition.url" (dict "root" . "part" "files") | quote }} }
{{ include "expedition.siteEnv" . }}
{{- end -}}

{{- /* The website, sign-up and paying. The web app needs them as well: it
     decides from them which pages there are. "fake" is /dev/payments. */ -}}
{{- define "expedition.siteEnv" -}}
- { name: SIGN_UP_OPEN, value: "true" }
- { name: SUPPORT_EMAIL, value: support@example.org }
- { name: PAYMENTS_PROVIDER, value: fake }
{{- end -}}
