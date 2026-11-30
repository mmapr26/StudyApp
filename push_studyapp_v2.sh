#!/bin/bash
# 背诵助手 v2.0：全原生 SwiftUI 版 → 推 main → 云端自动编译发布。
# token 运行时从 LUTix 交接文档提取，不落盘、不打印（和 LUTix v11/v12、StudyApp v1.0 同一套路）。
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

echo "== 1. 配发布密钥 GH_PAGES_TOKEN（已配过也不报错） =="
gh secret set GH_PAGES_TOKEN --repo mmapr26/StudyApp --body "$TOKEN" || echo "密钥设置跳过（可能已配好）"

echo "== 2. 推 main（触发云端编译 + 自动发布） =="
git config user.name "mmapr26"
git config user.email "mmmapr26@gmail.com"
# 只加本工程的文件（根目录 portraits/ 是兄弟任务的工作目录，不进本仓库；
# 肖像进仓库的是 StudyApp/Portraits/ 那 137 张）
git add .github StudyApp StudyApp.xcodeproj tools README.md USER_GUIDE.md version.json .gitignore push_studyapp.sh push_studyapp_v2.sh
git status --short | head -40
git commit -m "v2.0: 全原生 SwiftUI 版：教基628+体育1830+人物198，content.json 内容更新" || echo "没有新改动可提交"
git remote remove origin 2>/dev/null || true
git remote add origin https://github.com/mmapr26/StudyApp.git
# 用 credential helper 传 token（不写进 .git/config；Bearer 头对 git 端口会被 401 打回）
# 注意：helper 是子进程，必须用已 export 的 GH_TOKEN
GIT_TERMINAL_PROMPT=0 git -c credential.helper='!f() { echo username=x-access-token; echo password=$GH_TOKEN; }; f' push -u origin main
echo "已推 main，云端编译自动开始。看进度：https://github.com/mmapr26/StudyApp/actions"
