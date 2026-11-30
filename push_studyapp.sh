#!/bin/bash
# 背诵助手：建私有仓 mmapr26/StudyApp → 配 GH_PAGES_TOKEN → 推 main → 云端自动编译发布。
# token 运行时从 LUTix 交接文档提取，不落盘、不打印（和 LUTix v11/v12 同一套路）。
set -euo pipefail
cd "$(dirname "$0")"

TOKEN=$(python3 - <<'EOF'
import zipfile, re
with zipfile.ZipFile('/home/hatch/workspace/user/files/LUTix.docx') as z:
    xml = z.read('word/document.xml').decode('utf-8', 'ignore')
m = re.search(r'ghp_[A-Za-z0-9]+', xml)
print(m.group(0) if m else '')
EOF
)
if [ -z "$TOKEN" ]; then echo "no token"; exit 1; fi
export GH_TOKEN="$TOKEN"

echo "== 1. 建私有仓 mmapr26/StudyApp（已存在也不报错） =="
curl -s -o /tmp/studyapp_repo.json -w "建仓 HTTP %{http_code}\n" -X POST \
  -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" \
  https://api.github.com/user/repos \
  -d '{"name":"StudyApp","private":true,"description":"背诵助手：教基+学科体育+我的（SwiftUI+WKWebView）"}'
python3 -c "import json; d=json.load(open('/tmp/studyapp_repo.json')); print('仓库：', d.get('full_name', d))"

echo "== 2. 配发布密钥 GH_PAGES_TOKEN（给 Actions 推 github.io 用） =="
gh secret set GH_PAGES_TOKEN --repo mmapr26/StudyApp --body "$TOKEN"
echo "密钥已配好"

echo "== 3. 推 main（触发云端编译 + 自动发布） =="
if [ ! -d .git ]; then git init -b main; fi
git config user.name "mmapr26"
git config user.email "mmmapr26@gmail.com"
# 只加本工程的文件（portraits/ 是兄弟任务的工作目录，不进本仓库）
git add .github StudyApp StudyApp.xcodeproj README.md USER_GUIDE.md version.json .gitignore push_studyapp.sh
git commit -m "v1.0: 背诵助手首版：教基+学科体育+我的页，启动自动查更新，发布全自动" || echo "没有新改动可提交"
git remote remove origin 2>/dev/null || true
git remote add origin https://github.com/mmapr26/StudyApp.git
# 用 credential helper 传 token（不写进 .git/config；Bearer 头对 git 端口会被 401 打回）
# 注意：helper 是子进程，必须用已 export 的 GH_TOKEN
GIT_TERMINAL_PROMPT=0 git -c credential.helper='!f() { echo username=x-access-token; echo password=$GH_TOKEN; }; f' push -u origin main
echo "已推 main，云端编译自动开始。看进度：https://github.com/mmapr26/StudyApp/actions"
