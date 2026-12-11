{{- if .devbox.git.name -}}
# 由 config/values.yaml 经 render-config 渲染生成（~/.gitconfig）
[user]
	name = {{ .devbox.git.name }}
	email = {{ .devbox.git.email }}
[init]
	defaultBranch = {{ .devbox.git.defaultBranch }}
{{- end -}}
