{{- if .devbox.tokens.GH_TOKEN -}}
# 由 config/values.yaml 经 render-config 渲染生成（~/.config/devbox/tokens.env）
GH_TOKEN={{ .devbox.tokens._GH_TOKEN_prefix }}{{ .devbox.tokens.GH_TOKEN }}
{{- end -}}
