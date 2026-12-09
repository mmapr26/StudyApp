#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""内容单一事实来源（SSOT）硬校验（审查报告 P0-3 / 排期 W4-3）。

定位（写死在脚本里，不靠人工纪律）：
  - tools/sources/ 是卡片内容的唯一上游（SSOT）。
  - Firestore 共享库只是「编辑暂存区」：暂存区里的变更必须先落回
    tools/sources/ 并重新生成 content.json，才允许发布新 revision。
  - 本脚本在 content.yml 生成新 revision 之前运行，两道硬校验：
    1) 确定性：用当前 tools/sources 重新生成 content.json，与仓库已提交的
       content.json 做规范化比对（忽略 revision / updatedAt）。不一致 →
       说明有人手改了 content.json 或源变了没重新生成，exit 1。
    2) 云端暂存区不得比 SSOT 新：读 Firestore beisong/meta 与 tiyu/meta 的
       version，与本地源数据 version 比对（教基源 beisong-data 的 version、
       体育源 tiyu-meta.json 的 version）。云端更大 → 说明编辑只落在云端、
       没落回 SSOT，exit 1 并打印差异报告，要求先把云端变更导出落回源数据。
       网络不可达时只警告不拦截（exit 0），避免 CI 网络抖动误杀；
       云端可达且更新才是真漂移，必须拦。

用法：python3 tools/check_content_ssot.py [--skip-cloud]
"""
import json
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT_ID = "mmapr26-site"  # 与 StudyApp/FirebaseConfig.swift 的 projectId 一致（公开标识，非密钥）


def canon(d: dict) -> str:
    d = dict(d)
    d.pop("revision", None)
    d.pop("updatedAt", None)
    return json.dumps(d, ensure_ascii=False, sort_keys=True, separators=(",", ":"))


def check_determinism() -> bool:
    committed_path = ROOT / "StudyApp" / "Resources" / "content.json"
    committed = json.loads(committed_path.read_text(encoding="utf-8"))
    before = canon(committed)
    r = subprocess.run([sys.executable, str(ROOT / "tools" / "build_content.py")],
                       capture_output=True, text=True)
    if r.returncode != 0:
        print("✗ build_content.py 重新生成失败：\n" + r.stdout[-2000:] + r.stderr[-2000:])
        return False
    regenerated = json.loads(committed_path.read_text(encoding="utf-8"))
    if canon(regenerated) != before:
        print("✗ SSOT 确定性校验失败：tools/sources 重新生成的结果与已提交 content.json 不一致。")
        print("  → 源数据变了请提交重新生成的 content.json；禁止手改 content.json。")
        return False
    print("✓ 确定性校验通过：content.json 与 tools/sources 重新生成结果一致")
    return True


def fetch_cloud_version(collection: str):
    url = (f"https://firestore.googleapis.com/v1/projects/{PROJECT_ID}"
           f"/databases/(default)/documents/{collection}/meta")
    try:
        with urllib.request.urlopen(url, timeout=15) as resp:
            doc = json.loads(resp.read().decode("utf-8"))
        fields = doc.get("fields", {})
        v = fields.get("version", {})
        return int(v.get("integerValue") or v.get("doubleValue") or 0)
    except Exception as e:  # 网络/权限问题不误杀，返回 None 表示未知
        print(f"  （{collection}/meta 读取失败，仅警告：{e}）")
        return None


def check_cloud_not_ahead() -> bool:
    beisong_local = json.loads((ROOT / "tools/sources/beisong/beisong-data-v22-0.json")
                               .read_text(encoding="utf-8"))["version"]
    tiyu_local = json.loads((ROOT / "tools/sources/tiyu/tiyu-meta.json")
                            .read_text(encoding="utf-8"))["version"]
    ok = True
    for name, collection, local in (("教基", "beisong", beisong_local), ("体育", "tiyu", tiyu_local)):
        cloud = fetch_cloud_version(collection)
        if cloud is None:
            continue
        if cloud > local:
            ok = False
            print(f"✗ {name}云端暂存区 version={cloud} 比 SSOT 源数据 version={local} 新："
                  f"有编辑只落在云端、未落回 tools/sources/。先导出云端变更落回源数据再同步。")
        else:
            print(f"✓ {name}云端 version={cloud} ≤ SSOT version={local}")
    return ok


def main() -> int:
    skip_cloud = "--skip-cloud" in sys.argv
    ok = check_determinism()
    if not skip_cloud:
        ok = check_cloud_not_ahead() and ok
    if not ok:
        print("\nSSOT 校验未通过，已拦截本次内容同步。")
        return 1
    print("\nSSOT 校验通过。")
    return 0


if __name__ == "__main__":
    sys.exit(main())
