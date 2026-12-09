#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""StudyApp 发版版本号一键同步（审查报告 P0-4 / 排期 W1-1）。

一条命令完成三处同步，杜绝人工多处改漏：
  1. StudyApp.xcodeproj/project.pbxproj 里主 App target（PRODUCT_BUNDLE_IDENTIFIER
     = com.workbuddy.studyapp）的 MARKETING_VERSION 与 CURRENT_PROJECT_VERSION
     （Debug/Release 两份配置；UI 测试 target 的 1.0 不动）。
  2. 仓库根 version.json（version / notes / ipa_url，与 build.yml 生成口径一致：
     IPA 走 GitHub Release 资产，version.json 本体由 build.yml 发布到 pages）。
  3. 可选 --tag：在当前 HEAD 创建 v<version> tag（发版 tag 必须打在 main 上，
     由调用方保证当前提交已在 main）。

用法：
  python3 tools/release/bump_version.py 2.12.0 --notes "本版说明" [--tag]
  python3 tools/release/bump_version.py 2.12.0 --build 38 --notes "..."

不带 --build 时 build 号 = 现有 build + 1。
脚本只改文件，不做 git add/commit/push（发版流程仍由人确认后执行）。
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PBXPROJ = ROOT / "StudyApp.xcodeproj" / "project.pbxproj"
VERSION_JSON = ROOT / "version.json"
BUNDLE_ID = "com.workbuddy.studyapp"


def app_target_blocks(text: str):
    """ yielding (start, end) spans of XCBuildConfiguration blocks of the app target."""
    # XCBuildConfiguration 条目形如：  XXXX /* Debug */ = { ... };
    pattern = re.compile(r"\t\t[0-9A-F]{24} /\* (?:Debug|Release) \*/ = \{\n(?:.*\n)*?\t\t\};", re.M)
    for m in pattern.finditer(text):
        if f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID};" in m.group(0):
            yield m


def current_values(text: str):
    versions, builds = set(), set()
    for m in app_target_blocks(text):
        block = m.group(0)
        versions.add(re.search(r"MARKETING_VERSION = ([0-9.]+);", block).group(1))
        builds.add(int(re.search(r"CURRENT_PROJECT_VERSION = (\d+);", block).group(1)))
    if len(versions) != 1 or len(builds) != 1:
        raise SystemExit(f"主 App target 版本号不一致，先人工核对：versions={versions} builds={builds}")
    return versions.pop(), builds.pop()


def main() -> int:
    ap = argparse.ArgumentParser(description="StudyApp 版本号一键同步")
    ap.add_argument("version", help="新 MARKETING_VERSION，如 2.12.0")
    ap.add_argument("--build", type=int, default=None, help="新 CURRENT_PROJECT_VERSION（默认现有 +1）")
    ap.add_argument("--notes", default="", help="发版说明（写进 version.json 的 notes）")
    ap.add_argument("--tag", action="store_true", help="在当前 HEAD 创建 v<version> tag")
    args = ap.parse_args()

    if not re.fullmatch(r"\d+\.\d+\.\d+", args.version):
        raise SystemExit("版本号格式应为 X.Y.Z")

    text = PBXPROJ.read_text(encoding="utf-8")
    old_ver, old_build = current_values(text)
    new_build = args.build if args.build is not None else old_build + 1

    # 只在主 App target 的配置块内替换，避免误伤 UI 测试 target 的 1.0。
    out, last = [], 0
    replaced = 0
    for m in app_target_blocks(text):
        block = m.group(0)
        block = block.replace(f"MARKETING_VERSION = {old_ver};", f"MARKETING_VERSION = {args.version};")
        block = block.replace(f"CURRENT_PROJECT_VERSION = {old_build};", f"CURRENT_PROJECT_VERSION = {new_build};")
        out.append(text[last:m.start()])
        out.append(block)
        last = m.end()
        replaced += 1
    out.append(text[last:])
    if replaced != 2:
        raise SystemExit(f"预期改 2 个配置块（Debug/Release），实际 {replaced}，已中止")
    PBXPROJ.write_text("".join(out), encoding="utf-8")

    data = {
        "version": args.version,
        "notes": args.notes or f"StudyApp v{args.version} 更新。",
        "ipa_url": f"https://github.com/mmapr26/StudyApp/releases/download/v{args.version}/StudyApp-v{args.version}.ipa",
    }
    VERSION_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"pbxproj: {old_ver} (build {old_build}) → {args.version} (build {new_build})，共改 {replaced} 个配置块")
    print(f"version.json 已同步：{data['ipa_url']}")

    if args.tag:
        tag = f"v{args.version}"
        exists = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "-q", "--verify", f"refs/tags/{tag}"],
                                capture_output=True)
        if exists.returncode == 0:
            print(f"tag {tag} 已存在，跳过创建")
        else:
            subprocess.run(["git", "-C", str(ROOT), "tag", "-a", tag, "-m", f"StudyApp {tag}"],
                           check=True)
            print(f"已在当前 HEAD 创建 tag {tag}（推送时记得 git push origin {tag}）")
    return 0


if __name__ == "__main__":
    sys.exit(main())
