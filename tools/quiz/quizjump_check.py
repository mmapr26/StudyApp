#!/usr/bin/env python3
"""核对徽标跳转口径（StudyApp/QuizJump.swift + QuizStore.ensureQuestions）。

本地无 Swift 工具链时，用同口径 Python 镜像验纯逻辑，并真测数据侧
分片产出（validate_quiz_bank.build_private_payloads）：
- 跳转目标筛选：primary + secondary、uncertain 不挂、同题去重
  primary 优先、主考点在前同角色按题库顺序；
- 分片索引：meta.chunkIndex 覆盖全部题目且指向真实分片，
  映射分片 payload 可解回原 mappings，单片不超字节上限；
- 按需下载选片：有索引只选缺题所在分片，无索引顺序扫描。

Swift 侧行为（缓存直达 / 加载重试 / 返回原位置 / 滑动）由
StudyAppUITests/QuizJumpUITests.swift 在 CI 模拟器验。

用法：
  python3 tools/quiz/quizjump_check.py --self-test
  python3 tools/quiz/quizjump_check.py --bank /private/quiz-bank.json
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import sys
from pathlib import Path
from typing import Any


def load_validate_module():
    path = Path(__file__).with_name("validate_quiz_bank.py")
    spec = importlib.util.spec_from_file_location("validate_quiz_bank", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def resolve_targets(
    mappings: list[dict[str, Any]],
    knowledge_ids: set[str],
    question_order: dict[str, int],
    only_role: str | None = None,
) -> list[tuple[str, str]]:
    """QuizJumpResolver.targets 的同口径镜像。"""
    role_by_question: dict[str, str] = {}
    for mapping in mappings:
        if mapping.get("knowledgeId") not in knowledge_ids:
            continue
        if mapping.get("uncertain"):
            continue
        if mapping.get("role") not in ("primary", "secondary"):
            continue
        question_id = mapping["questionId"]
        if role_by_question.get(question_id) == "primary":
            continue
        role_by_question[question_id] = mapping["role"]
    if only_role is not None:
        role_by_question = {
            q: r for q, r in role_by_question.items() if r == only_role
        }
    return sorted(
        role_by_question.items(),
        key=lambda kv: (
            0 if kv[1] == "primary" else 1,
            question_order.get(kv[0], sys.maxsize),
            kv[0],
        ),
    )


def candidate_chunks(
    chunk_ids: list[str],
    chunk_index: dict[str, str],
    missing: list[str],
) -> list[str]:
    """QuizStore.ensureQuestions 选片口径镜像。"""
    indexed = [cid for cid in chunk_ids
               if any(chunk_index.get(qid) == cid for qid in missing)]
    if not indexed and not chunk_index:
        return list(chunk_ids)
    return indexed


def synthetic_question(qid: str, order: int) -> dict[str, Any]:
    return {
        "id": qid, "subject": "beisong", "partId": "edu",
        "chapterId": "ch-edu-1", "order": order, "type": "single",
        "stem": f"合成题 {qid}",
        "options": [{"key": "A", "text": "甲"}, {"key": "B", "text": "乙"}],
        "answer": ["A"], "explanation": "",
    }


def self_test() -> int:
    failures: list[str] = []

    def check(name: str, actual: Any, expected: Any) -> None:
        if actual != expected:
            failures.append(f"{name}: 实际 {actual!r}，期望 {expected!r}")

    # 跳转目标筛选：主在前、次在后、uncertain 不挂、去重 primary 优先。
    mappings = [
        {"questionId": "q2", "knowledgeId": "k1", "role": "primary", "uncertain": False},
        {"questionId": "q1", "knowledgeId": "k1", "role": "primary", "uncertain": False},
        {"questionId": "q3", "knowledgeId": "k1", "role": "secondary", "uncertain": False},
        {"questionId": "q4", "knowledgeId": "k1", "role": "primary", "uncertain": True},
        {"questionId": "q3", "knowledgeId": "k2", "role": "primary", "uncertain": False},
        {"questionId": "q5", "knowledgeId": "k9", "role": "primary", "uncertain": False},
        {"questionId": "q6", "knowledgeId": "k1", "role": "other", "uncertain": False},
    ]
    order = {"q1": 0, "q2": 1, "q3": 2}
    check("知识点目标", resolve_targets(mappings, {"k1"}, order),
          [("q1", "primary"), ("q2", "primary"), ("q3", "secondary")])
    check("章节目标（多知识点合并去重）",
          resolve_targets(mappings, {"k1", "k2"}, order),
          [("q1", "primary"), ("q2", "primary"), ("q3", "primary")])
    check("未缓存题排同角色已缓存之后",
          resolve_targets(mappings, {"k1"}, {"q2": 0}),
          [("q2", "primary"), ("q1", "primary"), ("q3", "secondary")])
    check("无映射为空", resolve_targets(mappings, {"nope"}, order), [])
    # 点「关联 N」徽标只跳关联题组（第 7 项，去重后按最终角色过滤）。
    check("只看关联题组",
          resolve_targets(mappings, {"k1"}, order, only_role="secondary"),
          [("q3", "secondary")])

    # 分片产出：chunkIndex 全覆盖、映射分片可解回、字节不超上限。
    validate = load_validate_module()
    questions = [synthetic_question(f"q{i}", i) for i in range(1, 8)]
    manifest, docs = validate.build_private_payloads(1, 3, questions, mappings)
    check("chunkIndex 全覆盖", sorted(manifest["chunkIndex"]),
          sorted(q["id"] for q in questions))
    check("chunkIndex 指向真实分片",
          all(cid in docs for cid in manifest["chunkIndex"].values()), True)
    mapping_ids = manifest.get("mappingChunkIds", [])
    check("有映射分片", len(mapping_ids) >= 1, True)
    decoded_mappings = []
    for cid in mapping_ids:
        decoded_mappings += json.loads(docs[cid]["payloadJson"])
    check("映射分片解回原 mappings", decoded_mappings, mappings)
    check("单片字节不超上限",
          all(doc["byteCount"] <= validate.MAX_CHUNK_PAYLOAD_BYTES
              for doc in docs.values()), True)
    decoded_questions = []
    for cid in manifest["chunkIds"]:
        decoded_questions += json.loads(docs[cid]["payloadJson"])
    check("题目分片解回原题", [q["id"] for q in decoded_questions],
          [q["id"] for q in questions])

    # 按需下载选片。
    check("有索引只选所在分片",
          candidate_chunks(["chunk-0001", "chunk-0002"],
                           {"q1": "chunk-0001", "q9": "chunk-0002"}, ["q9"]),
          ["chunk-0002"])
    check("无索引顺序扫描",
          candidate_chunks(["chunk-0001", "chunk-0002"], {}, ["q9"]),
          ["chunk-0001", "chunk-0002"])
    check("索引里没有该题则不下载",
          candidate_chunks(["chunk-0001"], {"q1": "chunk-0001"}, ["q9"]), [])

    if failures:
        print("quizjump_check 自测失败：", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1
    print("quizjump_check 自测通过：目标筛选 / 分片索引 / 映射分片 / 选片口径一致")
    return 0


def check_bank(path: Path) -> int:
    validate = load_validate_module()
    schema_version, revision, questions, mappings = validate.load_bank(path)
    errors = validate.validate(schema_version, questions)
    if errors:
        print(f"题库校验未通过（{len(errors)} 项），先修题库再谈跳转分片",
              file=sys.stderr)
        return 1
    manifest, docs = validate.build_private_payloads(
        schema_version, revision, questions, mappings)
    assert sorted(manifest["chunkIndex"]) == sorted(q["id"] for q in questions)
    print(
        f"跳转分片核对通过：{len(questions)} 题、{len(mappings)} 条映射，"
        f"题目分片 {len(manifest['chunkIds'])} 个、"
        f"映射分片 {len(manifest.get('mappingChunkIds', []))} 个，"
        f"chunkIndex 覆盖全部题目"
    )
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="核对徽标跳转口径与分片产出")
    parser.add_argument("--self-test", action="store_true", help="合成数据自测")
    parser.add_argument("--bank", type=Path, help="私有题库 JSON（不要提交公开仓库）")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if args.bank:
        return check_bank(args.bank)
    parser.error("需要 --self-test 或 --bank")


if __name__ == "__main__":
    raise SystemExit(main())
