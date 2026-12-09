#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""发版配置集中校验（审查报告 P1-8 / 排期 W5-2）。

把「发版时靠记忆核对」变成脚本硬校验，进 CI 后配置错漏在合并前就拦：
  1. pbxproj 主 App target 的 MARKETING_VERSION / CURRENT_PROJECT_VERSION
     在 Debug/Release 两份配置中一致；
  2. 仓库根 version.json 的 version 与 pbxproj 一致（bump 脚本同步产物）；
  3. 若当前提交打了 v* tag，tag 版本必须与 pbxproj 一致；
  4. IPHONEOS_DEPLOYMENT_TARGET（主 App target）= 16.0；
  5. FirebaseConfig.swift 含 projectId 且非空（只核对存在性，绝不打印任何密钥类字段）；
  6. Info.plist 可解析且含 CFBundleDisplayName。

用法：python3 tools/release/config_check.py
"""
import json
import plistlib
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
failures = []


def fail(msg):
    failures.append(msg)
    print("✗ " + msg)


def ok(msg):
    print("✓ " + msg)


def app_blocks(text):
    pattern = re.compile(r"\t\t[0-9A-F]{24} /\* (?:Debug|Release) \*/ = \{\n(?:.*\n)*?\t\t\};", re.M)
    return [m.group(0) for m in pattern.finditer(text)
            if "PRODUCT_BUNDLE_IDENTIFIER = com.workbuddy.studyapp;" in m.group(0)]


def main() -> int:
    pbx = (ROOT / "StudyApp.xcodeproj" / "project.pbxproj").read_text(encoding="utf-8")
    blocks = app_blocks(pbx)
    if len(blocks) != 2:
        fail(f"主 App target 配置块应为 2 个，实际 {len(blocks)}")
        blocks = blocks or []
    versions = {re.search(r"MARKETING_VERSION = ([0-9.]+);", b).group(1) for b in blocks}
    builds = {re.search(r"CURRENT_PROJECT_VERSION = (\d+);", b).group(1) for b in blocks}
    targets = {re.search(r"IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);", b).group(1) for b in blocks}
    if len(versions) == 1:
        ok(f"MARKETING_VERSION 两配置一致：{versions.pop()}")
        ver = json.loads((ROOT / "version.json").read_text(encoding="utf-8"))["version"] \
            if (ROOT / "version.json").exists() else None
        pbx_ver = re.search(r"MARKETING_VERSION = ([0-9.]+);", blocks[0]).group(1)
        if ver is not None and ver != pbx_ver:
            fail(f"version.json 的 version={ver} 与 pbxproj={pbx_ver} 不一致（用 bump_version.py 同步）")
        elif ver is not None:
            ok("version.json 与 pbxproj 版本一致")
        # tag 一致性（当前 HEAD 有 v* tag 时）
        tags = subprocess.run(["git", "-C", str(ROOT), "tag", "--points-at", "HEAD"],
                              capture_output=True, text=True).stdout.split()
        for t in tags:
            if t.startswith("v") and t[1:] != pbx_ver:
                fail(f"当前提交的 tag {t} 与 pbxproj 版本 {pbx_ver} 不一致")
        if any(t.startswith("v") for t in tags):
            ok(f"当前提交 tag 与版本一致：{[t for t in tags if t.startswith('v')]}")
    else:
        fail(f"MARKETING_VERSION 两配置不一致：{versions}")
    if len(builds) == 1:
        ok(f"CURRENT_PROJECT_VERSION 两配置一致：{builds.pop()}")
    else:
        fail(f"CURRENT_PROJECT_VERSION 两配置不一致：{builds}")
    if targets == {"16.0"}:
        ok("IPHONEOS_DEPLOYMENT_TARGET = 16.0")
    else:
        fail(f"部署目标异常：{targets}")

    fb = (ROOT / "StudyApp" / "Cloud" / "FirebaseConfig.swift").read_text(encoding="utf-8")
    if re.search(r'projectId\s*=\s*"[^"]+"', fb):
        ok("FirebaseConfig 含 projectId（仅核对存在性）")
    else:
        fail("FirebaseConfig 缺 projectId")

    info = plistlib.loads((ROOT / "StudyApp" / "Info.plist").read_bytes())
    if info.get("CFBundleDisplayName") or info.get("CFBundleName"):
        ok("Info.plist 含显示名")
    else:
        fail("Info.plist 缺显示名")

    if failures:
        print(f"\n配置校验失败：{len(failures)} 项")
        return 1
    print("\n配置校验全部通过。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
