#!/usr/bin/env python3
"""私人包内置题库注入后回读断言（只输出聚合计数，不打印题目内容）。

规范注入位置：IPA 内 Payload/Study.app/quiz-bank.json
（App Bundle 根目录，QuizBankLoader.bundledBankURL 首选位置；
Resources/quiz-bank.json 为兼容位置，App 也能读，但注入应以根目录为准）。

用法：
    # 注入完成后、交付前回读断言（题量 / revision 按当期题库传参）
    python3 tools/quiz/check_private_pack.py /private/path/StudyApp-private.ipa \
        --expect-revision 6 --expect-questions 11104 \
        --expect-subjective-questions 2272

    # 也可直接查解包后的 .app 目录
    python3 tools/quiz/check_private_pack.py /private/path/Payload/Study.app \
        --expect-revision 6 --expect-questions 11104

    python3 tools/quiz/check_private_pack.py --self-test

断言：包内恰有一份 quiz-bank.json、位于规范位置（兼容位置只警告）、
JSON 可解析、schemaVersion 受支持、revision 与题量符合预期、题目 id
唯一且非空。传 --expect-subjective-questions 时另断言：恰一份
subjective-bank.json 在 Bundle 根目录（Resources/ 为兼容位置只警告）、
题量与 totalQuestions 符合预期、id 唯一非空、与客观题 id 零重叠。
任一不符退出码非 0，禁止交付。商业题库文件本身绝不进
公开仓库，本脚本只读本地私人包路径。
"""

from __future__ import annotations

import argparse
import json
import sys
import tempfile
import zipfile
from pathlib import Path

SUPPORTED_SCHEMA_VERSION = 1
CANONICAL_IPA_PATH = "Payload/Study.app/quiz-bank.json"
COMPAT_IPA_PATH = "Payload/Study.app/Resources/quiz-bank.json"
SUBJ_CANONICAL_IPA_PATH = "Payload/Study.app/subjective-bank.json"
SUBJ_COMPAT_IPA_PATH = "Payload/Study.app/Resources/subjective-bank.json"


def check_bank_bytes(raw: bytes, expect_revision: int | None,
                     expect_questions: int | None) -> list[str]:
    """校验题库 envelope 字节，返回错误列表（空 = 通过）。"""
    errors: list[str] = []
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        return [f"quiz-bank.json 不是有效 JSON：{exc}"]
    if isinstance(data, list):
        schema_version, revision, questions = SUPPORTED_SCHEMA_VERSION, 1, data
    elif isinstance(data, dict) and isinstance(data.get("questions"), list):
        schema_version = data.get("schemaVersion", SUPPORTED_SCHEMA_VERSION)
        revision = data.get("revision", 1)
        questions = data["questions"]
    else:
        return ["quiz-bank.json 必须是题目数组，或含 questions 数组的对象"]

    if schema_version != SUPPORTED_SCHEMA_VERSION:
        errors.append(
            f"schemaVersion={schema_version} 不受支持（应为 {SUPPORTED_SCHEMA_VERSION}）")
    if expect_revision is not None and revision != expect_revision:
        errors.append(f"revision={revision}，预期 {expect_revision}")
    if expect_questions is not None and len(questions) != expect_questions:
        errors.append(f"题量={len(questions)}，预期 {expect_questions}")
    if not questions:
        errors.append("题库为空")

    seen: set[str] = set()
    duplicates = 0
    empty_ids = 0
    for q in questions:
        qid = str(q.get("id", "")).strip() if isinstance(q, dict) else ""
        if not qid:
            empty_ids += 1
        elif qid in seen:
            duplicates += 1
        seen.add(qid)
    if empty_ids:
        errors.append(f"{empty_ids} 题 id 为空")
    if duplicates:
        errors.append(f"{duplicates} 题 id 重复")
    return errors


def bank_ids(raw: bytes) -> set[str]:
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return set()
    questions = data if isinstance(data, list) else data.get("questions", [])
    return {str(q.get("id", "")).strip() for q in questions
            if isinstance(q, dict) and str(q.get("id", "")).strip()}


def check_subjective_bytes(raw: bytes, expect_questions: int,
                           objective_ids: set[str]) -> list[str]:
    errors: list[str] = []
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        return [f"subjective-bank.json 不是有效 JSON：{exc}"]
    if not (isinstance(data, dict) and isinstance(data.get("questions"), list)):
        return ["subjective-bank.json 必须是含 questions 数组的对象"]
    if data.get("schemaVersion", SUPPORTED_SCHEMA_VERSION) != SUPPORTED_SCHEMA_VERSION:
        errors.append(f"主观题 schemaVersion={data.get('schemaVersion')} 不受支持")
    questions = data["questions"]
    if len(questions) != expect_questions:
        errors.append(f"主观题量={len(questions)}，预期 {expect_questions}")
    if data.get("totalQuestions") != len(questions):
        errors.append(
            f"主观 totalQuestions={data.get('totalQuestions')} 与题量 {len(questions)} 不符")
    ids = [str(q.get("id", "")).strip() if isinstance(q, dict) else ""
           for q in questions]
    if any(not i for i in ids):
        errors.append(f"{sum(1 for i in ids if not i)} 道主观题 id 为空")
    if len(set(ids)) != len(ids):
        errors.append(f"{len(ids) - len(set(ids))} 道主观题 id 重复")
    overlap = set(ids) & objective_ids
    if overlap:
        errors.append(f"主观与客观 id 重叠 {len(overlap)} 个")
    return errors


def check_ipa(path: Path, expect_revision: int | None,
              expect_questions: int | None,
              expect_subjective: int | None = None) -> tuple[list[str], list[str]]:
    """返回 (errors, warnings)。"""
    errors: list[str] = []
    warnings: list[str] = []
    with zipfile.ZipFile(path) as zf:
        names = [n for n in zf.namelist()
                 if n.rsplit("/", 1)[-1] == "quiz-bank.json"]
        if not names:
            return [f"包内没有 quiz-bank.json（规范位置 {CANONICAL_IPA_PATH}）"], warnings
        if len(names) > 1:
            errors.append(f"包内有 {len(names)} 份 quiz-bank.json：{names}")
        target = CANONICAL_IPA_PATH if CANONICAL_IPA_PATH in names else names[0]
        if target == COMPAT_IPA_PATH:
            warnings.append(
                f"quiz-bank.json 在兼容位置 {COMPAT_IPA_PATH}，"
                f"App 能读，但注入应改到规范位置 {CANONICAL_IPA_PATH}")
        elif target != CANONICAL_IPA_PATH:
            errors.append(
                f"quiz-bank.json 位置不对：{target}（规范位置 {CANONICAL_IPA_PATH}）")
        raw = zf.read(target)
        if expect_subjective is not None:
            subj_names = [n for n in zf.namelist()
                          if n.rsplit("/", 1)[-1] == "subjective-bank.json"]
            if not subj_names:
                errors.append(
                    f"包内没有 subjective-bank.json（规范位置 {SUBJ_CANONICAL_IPA_PATH}）")
            else:
                if len(subj_names) > 1:
                    errors.append(
                        f"包内有 {len(subj_names)} 份 subjective-bank.json：{subj_names}")
                subj_target = (SUBJ_CANONICAL_IPA_PATH
                               if SUBJ_CANONICAL_IPA_PATH in subj_names
                               else subj_names[0])
                if subj_target == SUBJ_COMPAT_IPA_PATH:
                    warnings.append(
                        f"subjective-bank.json 在兼容位置 {SUBJ_COMPAT_IPA_PATH}，"
                        f"App 能读，但注入应改到规范位置 {SUBJ_CANONICAL_IPA_PATH}")
                elif subj_target != SUBJ_CANONICAL_IPA_PATH:
                    errors.append(
                        f"subjective-bank.json 位置不对：{subj_target}"
                        f"（规范位置 {SUBJ_CANONICAL_IPA_PATH}）")
                errors += check_subjective_bytes(
                    zf.read(subj_target), expect_subjective, bank_ids(raw))
    errors += check_bank_bytes(raw, expect_revision, expect_questions)
    return errors, warnings


def check_app_dir(path: Path, expect_revision: int | None,
                  expect_questions: int | None,
                  expect_subjective: int | None = None) -> tuple[list[str], list[str]]:
    errors: list[str] = []
    warnings: list[str] = []
    found = sorted(path.rglob("quiz-bank.json"))
    if not found:
        return [f"{path} 内没有 quiz-bank.json（规范位置 Study.app/quiz-bank.json）"], warnings
    if len(found) > 1:
        errors.append(f"包内有 {len(found)} 份 quiz-bank.json：{found}")
    canonical = path / "quiz-bank.json"
    compat = path / "Resources" / "quiz-bank.json"
    target = canonical if canonical in found else found[0]
    if target == compat:
        warnings.append(
            "quiz-bank.json 在兼容位置 Resources/，App 能读，"
            "但注入应改到 Bundle 根目录")
    elif target != canonical:
        errors.append(f"quiz-bank.json 位置不对：{target}（应在 Bundle 根目录）")
    raw = target.read_bytes()
    errors += check_bank_bytes(raw, expect_revision, expect_questions)
    if expect_subjective is not None:
        subj_found = sorted(path.rglob("subjective-bank.json"))
        if not subj_found:
            errors.append(f"{path} 内没有 subjective-bank.json（应在 Bundle 根目录）")
        else:
            if len(subj_found) > 1:
                errors.append(
                    f"包内有 {len(subj_found)} 份 subjective-bank.json：{subj_found}")
            subj_canonical = path / "subjective-bank.json"
            subj_compat = path / "Resources" / "subjective-bank.json"
            subj_target = subj_canonical if subj_canonical in subj_found else subj_found[0]
            if subj_target == subj_compat:
                warnings.append(
                    "subjective-bank.json 在兼容位置 Resources/，App 能读，"
                    "但注入应改到 Bundle 根目录")
            elif subj_target != subj_canonical:
                errors.append(
                    f"subjective-bank.json 位置不对：{subj_target}（应在 Bundle 根目录）")
            errors += check_subjective_bytes(
                subj_target.read_bytes(), expect_subjective, bank_ids(raw))
    return errors, warnings


def fake_bank(revision: int, count: int) -> bytes:
    questions = [{
        "id": f"fake-{i + 1}", "subject": "beisong", "partId": "edu",
        "chapterId": "ch-edu-1", "order": i + 1, "type": "single",
        "stem": f"假题 {i + 1}",
        "options": [{"key": "A", "text": "甲"}, {"key": "B", "text": "乙"}],
        "answer": ["A"], "explanation": "解析",
    } for i in range(count)]
    return json.dumps({
        "schemaVersion": 1, "revision": revision,
        "sourceKind": "private", "sourceLabel": "私有题库",
        "savedAt": "2026-01-01T00:00:00Z", "questions": questions,
    }, ensure_ascii=False).encode("utf-8")


def self_test() -> int:
    with tempfile.TemporaryDirectory() as tmp:
        tmp_path = Path(tmp)
        # 规范位置 + 题量/revision 符合预期 → 通过
        good = tmp_path / "good.ipa"
        with zipfile.ZipFile(good, "w") as zf:
            zf.writestr(CANONICAL_IPA_PATH, fake_bank(6, 3))
        errors, warnings = check_ipa(good, 6, 3)
        assert not errors and not warnings, (errors, warnings)
        # 题量不符 → 失败
        errors, _ = check_ipa(good, 6, 11104)
        assert errors, "题量不符应报错"
        # revision 不符 → 失败
        errors, _ = check_ipa(good, 7, 3)
        assert errors, "revision 不符应报错"
        # 无题库（公开包误当私人包交付）→ 失败
        empty = tmp_path / "empty.ipa"
        with zipfile.ZipFile(empty, "w") as zf:
            zf.writestr("Payload/Study.app/Info.plist", b"fake")
        errors, _ = check_ipa(empty, 6, 3)
        assert errors, "包内无题库应报错"
        # 兼容位置 → 通过但警告
        compat = tmp_path / "compat.ipa"
        with zipfile.ZipFile(compat, "w") as zf:
            zf.writestr(COMPAT_IPA_PATH, fake_bank(6, 3))
        errors, warnings = check_ipa(compat, 6, 3)
        assert not errors and warnings, (errors, warnings)
        # .app 目录规范位置 → 通过
        app_dir = tmp_path / "Study.app"
        app_dir.mkdir()
        (app_dir / "quiz-bank.json").write_bytes(fake_bank(6, 3))
        errors, warnings = check_app_dir(app_dir, 6, 3)
        assert not errors and not warnings, (errors, warnings)
        # 主观题：规范位置 + 题量对 + 与客观零重叠 → 通过；重叠/缺失 → 失败
        subj = {"schemaVersion": 1, "revision": 7, "totalQuestions": 2,
                "questions": [{"id": "subj-1"}, {"id": "subj-2"}]}
        with_subj = tmp_path / "with-subj.ipa"
        with zipfile.ZipFile(with_subj, "w") as zf:
            zf.writestr(CANONICAL_IPA_PATH, fake_bank(6, 3))
            zf.writestr(SUBJ_CANONICAL_IPA_PATH,
                        json.dumps(subj, ensure_ascii=False).encode("utf-8"))
        errors, warnings = check_ipa(with_subj, 6, 3, 2)
        assert not errors and not warnings, (errors, warnings)
        errors, _ = check_ipa(with_subj, 6, 3, 2272)
        assert errors, "主观题量不符应报错"
        errors, _ = check_ipa(good, 6, 3, 2)
        assert errors, "缺主观题库应报错"
        subj["questions"][0]["id"] = "fake-1"
        overlap = tmp_path / "overlap.ipa"
        with zipfile.ZipFile(overlap, "w") as zf:
            zf.writestr(CANONICAL_IPA_PATH, fake_bank(6, 3))
            zf.writestr(SUBJ_CANONICAL_IPA_PATH,
                        json.dumps(subj, ensure_ascii=False).encode("utf-8"))
        errors, _ = check_ipa(overlap, 6, 3, 2)
        assert errors, "主客观 id 重叠应报错"
    print("check_private_pack self-test OK")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="私人包内置题库注入后回读断言")
    parser.add_argument("path", nargs="?", type=Path,
                        help="私人包 .ipa 路径或解包后的 .app 目录")
    parser.add_argument("--expect-revision", type=int, default=None)
    parser.add_argument("--expect-questions", type=int, default=None)
    parser.add_argument("--expect-subjective-questions", type=int, default=None)
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()
    if args.path is None:
        parser.error("需要私人包 .ipa 或 .app 路径（或用 --self-test）")
    if not args.path.exists():
        print(f"::error::路径不存在：{args.path}", file=sys.stderr)
        return 1

    if args.path.is_dir():
        errors, warnings = check_app_dir(
            args.path, args.expect_revision, args.expect_questions,
            args.expect_subjective_questions)
    else:
        errors, warnings = check_ipa(
            args.path, args.expect_revision, args.expect_questions,
            args.expect_subjective_questions)
    for warning in warnings:
        print(f"::warning::{warning}")
    if errors:
        for error in errors:
            print(f"::error::{error}", file=sys.stderr)
        print("私人包题库回读断言未通过，禁止交付。", file=sys.stderr)
        return 1
    print(
        "私人包题库回读断言通过：quiz-bank.json 在规范位置，"
        f"revision={args.expect_revision}，题量={args.expect_questions}，"
        f"主观题量={args.expect_subjective_questions}。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
