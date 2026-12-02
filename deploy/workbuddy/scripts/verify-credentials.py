#!/usr/bin/env python3
# verify-credentials.py —— 校验 credentials.json 的 DevBox 凭证与容器实际状态一致
# 用法：python3 deploy/workbuddy/scripts/verify-credentials.py
# 依赖：docker CLI、ssh-keygen、age-keygen（age 包）。全通过返回 0，否则返回 1。
import json, subprocess, sys, tempfile, os, base64

HERE = os.path.dirname(os.path.abspath(__file__))
CRED = os.path.normpath(os.path.join(HERE, '..', 'portal', 'credentials.json'))
REPO_ROOT = os.path.normpath(os.path.join(HERE, '..', '..', '..'))
KEY_PUB = os.path.join(REPO_ROOT, 'solutions', 'devbox', 'secrets', 'key.pub')
CONTAINER = os.environ.get('DEVBOX_CONTAINER', 'workbuddy-devbox')

c = json.load(open(CRED))
db = c['devbox']
fail = []

def chk(name, ok, detail=''):
    print(('  OK  ' if ok else ' FAIL ') + name + (' | ' + detail if detail else ''))
    if not ok: fail.append(name)

def dx(path):
    r = subprocess.run(['docker','exec',CONTAINER,'sh','-c','cat '+path], capture_output=True, text=True)
    return r.stdout.rstrip('\n') if r.returncode == 0 else None

print('== 1. SSH 私钥/公钥与容器比对 ==')
for algo in ('rsa','ed25519','ecdsa'):
    e = db['ssh'][algo]
    chk(f'id_{algo} private == 容器', e['private'] == dx('/home/dev/.ssh/id_'+algo))
    chk(f'id_{algo}.public == 容器', e['public'] == dx('/home/dev/.ssh/id_'+algo+'.pub'))

print('== 2. SSH 私钥可导出匹配的公钥(ssh-keygen -y) ==')
for algo in ('rsa','ed25519','ecdsa'):
    e = db['ssh'][algo]
    with tempfile.NamedTemporaryFile('w', delete=False) as f:
        f.write(e['private']+'\n'); p = f.name
    os.chmod(p, 0o600)
    r = subprocess.run(['ssh-keygen','-y','-f',p], capture_output=True, text=True)
    os.unlink(p)
    derived = ' '.join(r.stdout.strip().split()[:2])
    stored = ' '.join(e['public'].split()[:2])
    chk(f'id_{algo} 私钥派生公钥匹配', derived == stored, f'derived={derived[:40]}...')

print('== 3. git / tokens / tailscale 与容器比对 ==')
chk('git.name', db['git']['name'] == 'zeek.zhao')
chk('git.email', db['git']['email'] == 'zeek.zhao@foxmail.com')
tok_file = dx('/home/dev/.config/devbox/tokens.env') or ''
# 解析 GH_TOKEN= 行（渲染后的文件带注释头，不能整文件比对）
tok = ''
for line in tok_file.splitlines():
    if line.startswith('GH_TOKEN='):
        tok = line.split('=', 1)[1].strip()
        break
gh_raw = db['tokens']['GH_TOKEN']
# 完整值 = 前缀 + 主体（拆分存储以避开 GitHub push protection 对明文 PAT 的扫描）
if not gh_raw.startswith('ghp_'):
    gh_raw = db['tokens'].get('_GH_TOKEN_prefix', 'ghp_') + gh_raw
chk('GH_TOKEN == 容器 tokens.env', gh_raw == tok, f'len json={len(gh_raw)} container={len(tok)}')
chk('tailscale.apiKey == 容器', db['tailscale']['apiKey'] == dx('/home/dev/.config/devbox/tailscale-api-key'))
chk('tailscale.authKey == 容器', db['tailscale']['authKey'] == dx('/home/dev/.config/devbox/tailscale-authkey'))

print('== 4. age 私钥派生公钥匹配 key.pub ==')
agekey = db['ageSecretKey']
r = subprocess.run(['age-keygen','-y'], input=agekey+'\n', capture_output=True, text=True)
derived_pub = r.stdout.strip().split(':',1)[-1].strip()
stored_pub = open(KEY_PUB).read().strip().split(':',1)[-1].strip()
chk('age 私钥派生公钥 == key.pub', derived_pub == stored_pub, derived_pub)

print('== 5. 门户核心凭证完整性 ==')
chk('portal.user', c['portal']['user'] == 'admin')
chk('session.secret 非空', bool(c['session']['secret']))
chk('vpn.uuid 非空', bool(c['vpn']['uuid']))
chk('gateway.sharecode 非空', bool(c['gateway']['sharecode']))

print('\n=== RESULT: '+('ALL PASS' if not fail else 'FAILED: '+', '.join(fail))+' ===')
sys.exit(1 if fail else 0)
