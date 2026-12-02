// render-config —— 声明式配置渲染器
//
// 读取 values.yaml（值）+ manifest.yaml（目标位置/权限/模板），按清单把配置还原到各目标位置。
// 支持：template（Go text/template 渲染）/ age（age 解密）/ age-dir（age 解密 tar 目录）
//       / value（直接写值）/ raw（原样拷贝）。
// 安全：target 必须相对路径，拒绝绝对路径与 .. 越权；原子写 + 备份 + 权限对齐。
// 模式：--check（校验）/ --dry-run（预演）/ --apply（落盘，默认）。
//
// 构建：CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o bin/render-config .
package main

import (
	"bytes"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"text/template"
	"time"

	"gopkg.in/yaml.v3"
)

const version = "1.0.0"

// ---------------------------------------------------------------------------
// 数据结构
// ---------------------------------------------------------------------------

type Manifest struct {
	Version  int               `yaml:"version"`
	Roots    map[string]string `yaml:"roots"`
	Defaults ItemDefaults      `yaml:"defaults"`
	Items    []Item            `yaml:"items"`
}

type ItemDefaults struct {
	Owner  string `yaml:"owner"`
	Mode   string `yaml:"mode"`
	Backup *bool  `yaml:"backup"`
	When   string `yaml:"when"`
}

type Item struct {
	Name     string  `yaml:"name"`
	Type     string  `yaml:"type"` // template | age | age-dir | value | raw
	Source   string  `yaml:"source"`
	Target   string  `yaml:"target"`
	Root     string  `yaml:"root"` // image | home | portal（对应 roots）
	Mode     string  `yaml:"mode"`
	Owner    string  `yaml:"owner"`
	When     string  `yaml:"when"`     // always | not_exists | changed
	Backup   *bool   `yaml:"backup"`
	Validate string  `yaml:"validate"` // json | yaml | ssh-key | ""（空则不校验）
	Value    string  `yaml:"value"`
	Disabled bool    `yaml:"disabled"` // true 时默认跳过，仅 --only <name> 显式点名才执行
}

type Options struct {
	Manifest   string
	Values     string
	AgeKey     string
	ConfigRoot string // 相对 source 的基准目录（默认 manifest 所在目录）
	RootRoot   string // 覆盖 roots.image
	HomeRoot   string // 覆盖 roots.home
	PortalRoot string // 覆盖 roots.portal
	Mode       string // check | dry-run | apply
	Only       string
	Force      bool
}

func main() {
	os.Exit(run())
}

func run() int {
	var o Options
	fs := flag.NewFlagSet("render-config", flag.ContinueOnError)
	fs.StringVar(&o.Manifest, "manifest", "/run/wb-config/manifest.yaml", "清单路径")
	fs.StringVar(&o.Values, "values", "/run/wb-config/values.yaml", "值文件路径")
	fs.StringVar(&o.AgeKey, "age-key", "", "age 私钥路径（覆盖环境变量 AGE_KEY_FILE）")
	fs.StringVar(&o.ConfigRoot, "config-root", "", "source 相对基准目录（默认 manifest 所在目录）")
	fs.StringVar(&o.RootRoot, "root-root", "", "覆盖 roots.image（宿主侧渲染用）")
	fs.StringVar(&o.HomeRoot, "home-root", "", "覆盖 roots.home")
	fs.StringVar(&o.PortalRoot, "portal-root", "", "覆盖 roots.portal")
	fs.StringVar(&o.Mode, "mode", "apply", "模式：check | dry-run | apply")
	fs.StringVar(&o.Only, "only", "", "只渲染指定 name（逗号分隔）")
	fs.BoolVar(&o.Force, "force", false, "强制覆盖（含 not_exists 项）")
	showVer := fs.Bool("version", false, "打印版本")
	if err := fs.Parse(os.Args[1:]); err != nil {
		return 2
	}
	if *showVer {
		fmt.Println("render-config", version)
		return 0
	}
	// 兼容位置参数：--check / --dry-run / --apply 直接指定 mode
	for _, a := range fs.Args() {
		switch a {
		case "--check", "check":
			o.Mode = "check"
		case "--dry-run", "dry-run":
			o.Mode = "dry-run"
		case "--apply", "apply":
			o.Mode = "apply"
		}
	}

	if o.Mode != "check" && o.Mode != "dry-run" && o.Mode != "apply" {
		fmt.Fprintf(os.Stderr, "错误：未知模式 %q（应为 check/dry-run/apply）\n", o.Mode)
		return 2
	}

	rc := &Renderer{o: &o}
	if err := rc.load(); err != nil {
		fmt.Fprintf(os.Stderr, "错误：加载失败：%v\n", err)
		return 1
	}
	if err := rc.check(); err != nil {
		fmt.Fprintf(os.Stderr, "校验失败：%v\n", err)
		return 1
	}
	if o.Mode == "check" {
		fmt.Println("校验通过（--check）")
		return 0
	}
	applied, skipped, failed := rc.apply()
	fmt.Printf("\n完成：applied=%d skipped=%d failed=%d mode=%s\n", applied, skipped, failed, o.Mode)
	if failed > 0 {
		return 1
	}
	return 0
}

// ---------------------------------------------------------------------------
// 渲染器
// ---------------------------------------------------------------------------

type Renderer struct {
	o        *Options
	vals     map[string]interface{}
	manifest Manifest
	cfgRoot  string
	tmplFunc template.FuncMap
	only     map[string]bool
}

func (r *Renderer) load() error {
	// 值
	vb, err := os.ReadFile(r.o.Values)
	if err != nil {
		return fmt.Errorf("读 values: %w", err)
	}
	if err := yaml.Unmarshal(vb, &r.vals); err != nil {
		return fmt.Errorf("解析 values: %w", err)
	}
	// 清单
	mb, err := os.ReadFile(r.o.Manifest)
	if err != nil {
		return fmt.Errorf("读 manifest: %w", err)
	}
	if err := yaml.Unmarshal(mb, &r.manifest); err != nil {
		return fmt.Errorf("解析 manifest: %w", err)
	}
	// source 基准目录
	r.cfgRoot = r.o.ConfigRoot
	if r.cfgRoot == "" {
		r.cfgRoot = filepath.Dir(r.o.Manifest)
	}
	// age key
	if r.o.AgeKey == "" {
		r.o.AgeKey = os.Getenv("AGE_KEY_FILE")
	}
	if r.o.AgeKey == "" {
		for _, c := range []string{"/secrets/key.txt", "/run/devbox/key.txt", "/secrets-pkg/key.txt"} {
			if st, err := os.Stat(c); err == nil && st.Size() > 0 {
				r.o.AgeKey = c
				break
			}
		}
	}
	// only 集合
	r.only = map[string]bool{}
	if r.o.Only != "" {
		for _, n := range strings.Split(r.o.Only, ",") {
			r.only[strings.TrimSpace(n)] = true
		}
	}
	// 模板函数
	r.tmplFunc = template.FuncMap{
		"default": func(def, v interface{}) interface{} {
			if v == nil || v == "" {
				return def
			}
			return v
		},
		"b64dec": func(s string) (string, error) {
			b, err := base64.StdEncoding.DecodeString(strings.TrimSpace(s))
			if err != nil {
				return "", err
			}
			return string(b), nil
		},
		"b64enc": func(s string) string {
			return base64.StdEncoding.EncodeToString([]byte(s))
		},
		// jsonescape 把字符串编码为 JSON 字符串字面量内容（不含两端引号），
		// 用于把含真实换行的私钥安全嵌入 JSON 模板。
		"jsonescape": func(s string) (string, error) {
			b, err := json.Marshal(s)
			if err != nil {
				return "", err
			}
			return string(b[1 : len(b)-1]), nil
		},
		"tojson": func(v interface{}) (string, error) {
			b, err := json.Marshal(v)
			return string(b), err
		},
		"toyaml": func(v interface{}) (string, error) {
			b, err := yaml.Marshal(v)
			return string(b), err
		},
		"indent": func(n int, s string) string {
			pad := strings.Repeat(" ", n)
			lines := strings.Split(strings.TrimRight(s, "\n"), "\n")
			for i := range lines {
				lines[i] = pad + lines[i]
			}
			return strings.Join(lines, "\n")
		},
		"nindent": func(n int, s string) string {
			return "\n" + strings.Repeat(" ", n) + strings.TrimLeft(strings.Repeat(" ", n)+strings.ReplaceAll(strings.TrimRight(s, "\n"), "\n", "\n"+strings.Repeat(" ", n)), "")
		},
		"required": func(name string, v interface{}) (interface{}, error) {
			if v == nil || v == "" {
				return nil, fmt.Errorf("必填值为空: %s", name)
			}
			return v, nil
		},
		"env": func(name string) string {
			return os.Getenv(name)
		},
		"upper": strings.ToUpper,
		"lower": strings.ToLower,
		"trim":  strings.TrimSpace,
	}
	return nil
}

// check 校验清单合法性（不落盘）
func (r *Renderer) check() error {
	if len(r.manifest.Items) == 0 {
		return errors.New("清单没有任何 items")
	}
	seen := map[string]bool{}
	for i, it := range r.manifest.Items {
		if it.Name == "" {
			return fmt.Errorf("items[%d] 缺少 name", i)
		}
		if seen[it.Name] {
			return fmt.Errorf("重复的 name: %s", it.Name)
		}
		seen[it.Name] = true
		switch it.Type {
		case "template":
			if it.Source == "" {
				return fmt.Errorf("%s: template 缺少 source", it.Name)
			}
			if !fileExists(filepath.Join(r.cfgRoot, it.Source)) {
				return fmt.Errorf("%s: 模板不存在: %s", it.Name, it.Source)
			}
		case "age", "age-dir":
			if it.Source == "" {
				return fmt.Errorf("%s: %s 缺少 source", it.Name, it.Type)
			}
			if !fileExists(filepath.Join(r.cfgRoot, it.Source)) {
				return fmt.Errorf("%s: 密文不存在: %s", it.Name, it.Source)
			}
		case "value", "raw":
			// value 用 Value 字段；raw 用 Source
		default:
			return fmt.Errorf("%s: 未知 type %q", it.Name, it.Type)
		}
		if it.Target == "" {
			return fmt.Errorf("%s: 缺少 target", it.Name)
		}
		if err := safeTarget(it.Target); err != nil {
			return fmt.Errorf("%s: 非法 target: %v", it.Name, err)
		}
		if _, ok := r.manifest.Roots[it.Root]; !ok && it.Root != "" {
			return fmt.Errorf("%s: 未知 root %q（可用：image/home/portal）", it.Name, it.Root)
		}
		if it.Validate != "" && it.Validate != "json" && it.Validate != "yaml" && it.Validate != "ssh-key" {
			return fmt.Errorf("%s: 未知 validate %q", it.Name, it.Validate)
		}
	}
	return nil
}

// ---------------------------------------------------------------------------
// 应用
// ---------------------------------------------------------------------------

func (r *Renderer) apply() (applied, skipped, failed int) {
	for _, it := range r.manifest.Items {
		if len(r.only) > 0 && !r.only[it.Name] {
			continue
		}
		// disabled 条目默认不执行；仅当 --only 明确点名时才跑（如 age 回退解包）
		if it.Disabled && !(len(r.only) > 0 && r.only[it.Name]) {
			fmt.Printf("  SKIP  %-22s （disabled，需 --only %s 显式启用）\n", it.Name, it.Name)
			skipped++
			continue
		}
		target := r.resolveTarget(it)
		when := it.When
		if when == "" {
			when = r.manifest.Defaults.When
		}
		if when == "" {
			when = "changed"
		}
		mode := it.Mode
		if mode == "" {
			mode = r.manifest.Defaults.Mode
		}
		owner := it.Owner
		if owner == "" {
			owner = r.manifest.Defaults.Owner
		}
		backup := r.manifest.Defaults.Backup != nil && *r.manifest.Defaults.Backup
		if it.Backup != nil {
			backup = *it.Backup
		}

		// when 判断
		if when == "not_exists" && pathExists(target) && !r.o.Force {
			fmt.Printf("  SKIP  %-22s → %s（已存在）\n", it.Name, target)
			skipped++
			continue
		}

		// age-dir：解密后按 tar 解包到目标目录，不走单文件原子写
		if it.Type == "age-dir" {
			applied++
			if err := r.applyAgeDir(it, target, mode); err != nil {
				if err == errDryRun {
					// 预演已在 applyAgeDir 内打印，不再重复输出 OK
					continue
				}
				fmt.Printf("  FAIL  %-22s → %s：%v\n", it.Name, target, err)
				failed++
				applied--
				continue
			}
			fmt.Printf("  OK    %-22s → %s/ (tar 解包, mode=%s)\n", it.Name, target, mode)
			continue
		}

		// dry-run 下 age 单文件无需私钥，直接预演
		if r.o.Mode == "dry-run" && it.Type == "age" {
			fmt.Printf("  DRY   %-22s → %s (age 解密，跳过私钥校验)\n", it.Name, target)
			applied++
			continue
		}

		content, err := r.renderItem(it)
		if err != nil {
			fmt.Printf("  FAIL  %-22s → %s：%v\n", it.Name, target, err)
			failed++
			continue
		}

		// validate
		if err := validate(it.Validate, content); err != nil {
			fmt.Printf("  FAIL  %-22s → %s：校验失败 %v\n", it.Name, target, err)
			failed++
			continue
		}

		// changed 判断
		if when == "changed" && fileExists(target) {
			if old, err := os.ReadFile(target); err == nil && bytes.Equal(old, content) {
				fmt.Printf("  SKIP  %-22s → %s（内容未变）\n", it.Name, target)
				skipped++
				continue
			}
		}

		if r.o.Mode == "dry-run" {
			sum := sha256.Sum256(content)
			fmt.Printf("  DRY   %-22s → %s (mode=%s owner=%s sha=%x)\n", it.Name, target, mode, owner, sum[:8])
			applied++
			continue
		}

		if err := atomicWrite(target, content, mode, owner, backup); err != nil {
			fmt.Printf("  FAIL  %-22s → %s：写入失败 %v\n", it.Name, target, err)
			failed++
			continue
		}
		fmt.Printf("  OK    %-22s → %s (mode=%s)\n", it.Name, target, mode)
		applied++
	}
	return
}

// errDryRun 用于 dry-run 时短路 age-dir 流程（已在内部打印 DRY 行）
var errDryRun = errors.New("dry-run")

// applyAgeDir 解密 age 密文（tar.gz）并解包到目标目录，带 --strip-components=1
func (r *Renderer) applyAgeDir(it Item, target, modeStr string) error {
	if r.o.Mode == "dry-run" {
		fmt.Printf("  DRY   %-22s → %s/ (age-dir 解包，跳过私钥校验)\n", it.Name, target)
		return errDryRun
	}
	if r.o.AgeKey == "" {
		return errors.New("未提供 age 私钥（--age-key 或 AGE_KEY_FILE）")
	}
	enc := filepath.Join(r.cfgRoot, it.Source)
	if err := os.MkdirAll(target, 0o755); err != nil {
		return err
	}
	// age -d | tar -xzf - -C target --strip-components=1
	ageCmd := exec.Command("age", "-d", "-i", r.o.AgeKey, enc)
	tarCmd := exec.Command("tar", "-xzf", "-", "-C", target, "--strip-components=1")
	tarCmd.Stdin, _ = ageCmd.StdoutPipe()
	var errBuf bytes.Buffer
	tarCmd.Stderr = &errBuf
	ageCmd.Stderr = &errBuf
	if err := tarCmd.Start(); err != nil {
		return err
	}
	if err := ageCmd.Run(); err != nil {
		return fmt.Errorf("age 解密失败: %w (%s)", err, errBuf.String())
	}
	if err := tarCmd.Wait(); err != nil {
		return fmt.Errorf("tar 解包失败: %w (%s)", err, errBuf.String())
	}
	if modeStr != "" {
		if m, err := strconv.ParseUint(strings.TrimPrefix(modeStr, "0"), 8, 32); err == nil {
			_ = os.Chmod(target, os.FileMode(m))
		}
	}
	// owner（best-effort）
	if it.Owner != "" || r.manifest.Defaults.Owner != "" {
		owner := it.Owner
		if owner == "" {
			owner = r.manifest.Defaults.Owner
		}
		_ = exec.Command("chown", "-R", owner, target).Run()
	}
	return nil
}

func (r *Renderer) renderItem(it Item) ([]byte, error) {
	switch it.Type {
	case "template":
		src := filepath.Join(r.cfgRoot, it.Source)
		b, err := os.ReadFile(src)
		if err != nil {
			return nil, err
		}
		tmpl, err := template.New(it.Name).Funcs(r.tmplFunc).Option("missingkey=error").Parse(string(b))
		if err != nil {
			return nil, fmt.Errorf("模板解析: %w", err)
		}
		var out bytes.Buffer
		if err := tmpl.Execute(&out, r.vals); err != nil {
			return nil, fmt.Errorf("模板执行: %w", err)
		}
		return out.Bytes(), nil

	case "value":
		tmpl, err := template.New(it.Name).Funcs(r.tmplFunc).Option("missingkey=error").Parse(it.Value)
		if err != nil {
			return nil, err
		}
		var out bytes.Buffer
		if err := tmpl.Execute(&out, r.vals); err != nil {
			return nil, err
		}
		return out.Bytes(), nil

	case "raw":
		return os.ReadFile(filepath.Join(r.cfgRoot, it.Source))

	case "age", "age-dir":
		enc := filepath.Join(r.cfgRoot, it.Source)
		if r.o.AgeKey == "" {
			return nil, errors.New("未提供 age 私钥（--age-key 或 AGE_KEY_FILE）")
		}
		cmd := exec.Command("age", "-d", "-i", r.o.AgeKey, enc)
		var out bytes.Buffer
		cmd.Stdout = &out
		cmd.Stderr = os.Stderr
		if err := cmd.Run(); err != nil {
			return nil, fmt.Errorf("age 解密失败: %w", err)
		}
		if it.Type == "age" {
			return out.Bytes(), nil
		}
		// age-dir 由 applyAgeDir 单独处理，不应到这里
		return nil, errors.New("age-dir 应由 applyAgeDir 处理")
	}
	return nil, fmt.Errorf("未知 type %q", it.Type)
}

// ---------------------------------------------------------------------------
// 辅助
// ---------------------------------------------------------------------------

func (r *Renderer) resolveTarget(it Item) string {
	root := r.manifest.Roots[it.Root]
	switch it.Root {
	case "image":
		if r.o.RootRoot != "" {
			root = r.o.RootRoot
		}
	case "home":
		if r.o.HomeRoot != "" {
			root = r.o.HomeRoot
		}
	case "portal":
		if r.o.PortalRoot != "" {
			root = r.o.PortalRoot
		}
	}
	if root == "" {
		root = "/"
	}
	// ~ 展开到 home
	t := it.Target
	if strings.HasPrefix(t, "~/") {
		hr := r.manifest.Roots["home"]
		if r.o.HomeRoot != "" {
			hr = r.o.HomeRoot
		}
		return filepath.Join(hr, strings.TrimPrefix(t, "~/"))
	}
	return filepath.Join(root, t)
}

func safeTarget(t string) error {
	if t == "" || strings.HasPrefix(t, "/") {
		return fmt.Errorf("必须是相对路径: %q", t)
	}
	for _, c := range strings.Split(t, "/") {
		if c == ".." {
			return fmt.Errorf("不允许 .. 组件: %q", t)
		}
	}
	return nil
}

func fileExists(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir()
}

// pathExists 判断路径是否存在（含目录），用于 when=not_exists 的目录目标判断
func pathExists(p string) bool {
	_, err := os.Stat(p)
	return err == nil
}

func validate(kind string, content []byte) error {
	switch kind {
	case "", "none":
		return nil
	case "json":
		var v interface{}
		return json.Unmarshal(content, &v)
	case "yaml":
		var v interface{}
		return yaml.Unmarshal(content, &v)
	case "ssh-key":
		s := strings.TrimSpace(string(content))
		if !strings.Contains(s, "PRIVATE KEY-----") {
			return errors.New("不含 PEM PRIVATE KEY 标记")
		}
		return nil
	}
	return fmt.Errorf("未知 validate %q", kind)
}

// atomicWrite 原子写 + 备份 + 权限对齐
func atomicWrite(target string, content []byte, modeStr, owner string, backup bool) error {
	dir := filepath.Dir(target)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	// 备份
	if backup && fileExists(target) {
		ts := strconv.FormatInt(time.Now().Unix(), 10)
		bak := target + ".bak." + ts
		if b, err := os.ReadFile(target); err == nil {
			_ = os.WriteFile(bak, b, 0o600)
		}
	}
	mode := os.FileMode(0o644)
	if modeStr != "" {
		if m, err := strconv.ParseUint(strings.TrimPrefix(modeStr, "0"), 8, 32); err == nil {
			mode = os.FileMode(m)
		}
	}
	tmp, err := os.CreateTemp(dir, ".render-*")
	if err != nil {
		return err
	}
	tmpName := tmp.Name()
	defer os.Remove(tmpName)
	if _, err := tmp.Write(content); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Chmod(mode); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	if err := os.Rename(tmpName, target); err != nil {
		return err
	}
	// chown（best-effort，宿主侧无权限时忽略）
	if owner != "" {
		parts := strings.SplitN(owner, ":", 2)
		cmd := exec.Command("chown", owner)
		if len(parts) == 2 {
			cmd = exec.Command("chown", parts[0]+":"+parts[1])
		}
		cmd.Args = append(cmd.Args, target)
		_ = cmd.Run()
	}
	return nil
}
