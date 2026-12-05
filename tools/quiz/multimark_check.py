#!/usr/bin/env python3
"""核对一题多处标记口径（第 7 项，StudyApp/AutoFreq.swift + QuizJump.swift）。

本地无 Swift 工具链时，用同口径 Python 镜像验纯逻辑：
- primary 处完整考频标识：频次只计 primary（按题次、uncertain 不算），
  secondary 多处标记不重复计数、不改变高频判定；
- secondary 处关联标记：关联题次按（知识点，题）去重，同一知识点对
  同一题已有 primary 时不算关联；点「关联 N」只跳关联题组且题数 = N；
- 题目详情反向考点：主考点在前、次考点在后，同一知识点只留一条
  （primary 优先），uncertain 不挂，找不到卡片的如实保留；
- 多位置完整性：每道多映射题在每个映射知识点处都有标记
  （primary 频次或关联题次覆盖），反向考点覆盖全部映射知识点。

Swift 侧呈现（双徽标样式、反向跳回卡片）由
StudyAppUITests/QuizJumpUITests.swift 在 CI 模拟器验。

只输出聚合计数，不输出题目原文。映射文件是私有数据，不要提交公开仓库。

用法：
  python3 tools/quiz/multimark_check.py --self-test
  python3 tools/quiz/multimark_check.py --mappings /private/mapping-full/mappings.json
  python3 tools/quiz/multimark_check.py --bank /private/quiz-bank.json
  python3 tools/quiz/multimark_check.py --mappings /private/mapping-full/mappings.json \
      --content StudyApp/Resources/content.json
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

KNOWLEDGE_MIN_FREQUENCY = 3


def build_marks(mappings: list[dict[str, Any]]) -> dict[str, dict[str, int]]:
    """AutoFreqIndex.build 的标记相关镜像：primary 频次 + 关联题次。"""
    knowledge_frequency: dict[str, int] = {}
    counted_questions: set[str] = set()
    for mapping in mappings:
        if mapping.get("role") != "primary" or mapping.get("uncertain"):
            continue
        question_id = mapping["questionId"]
        if question_id in counted_questions:
            continue
        counted_questions.add(question_id)
        knowledge_id = mapping["knowledgeId"]
        knowledge_frequency[knowledge_id] = knowledge_frequency.get(knowledge_id, 0) + 1

    primary_pairs = {
        (m["knowledgeId"], m["questionId"])
        for m in mappings
        if m.get("role") == "primary" and not m.get("uncertain")
    }
    secondary_frequency: dict[str, int] = {}
    counted_secondary: set[tuple[str, str]] = set()
    for mapping in mappings:
        if mapping.get("role") != "secondary" or mapping.get("uncertain"):
            continue
        pair = (mapping["knowledgeId"], mapping["questionId"])
        if pair in primary_pairs or pair in counted_secondary:
            continue
        counted_secondary.add(pair)
        secondary_frequency[pair[0]] = secondary_frequency.get(pair[0], 0) + 1

    return {
        "knowledgeFrequency": knowledge_frequency,
        "highFreqKnowledge": {
            k: v for k, v in knowledge_frequency.items()
            if v >= KNOWLEDGE_MIN_FREQUENCY
        },
        "secondaryFrequency": secondary_frequency,
    }


def question_refs(mappings: list[dict[str, Any]], question_id: str,
                  directory: dict[str, str]) -> list[tuple[str, str, bool]]:
    """QuestionKnowledgeResolver.refs 镜像：(knowledgeId, role, 有卡片)。"""
    role_by_knowledge: dict[str, str] = {}
    for mapping in mappings:
        if mapping.get("questionId") != question_id or mapping.get("uncertain"):
            continue
        if mapping.get("role") not in ("primary", "secondary"):
            continue
        knowledge_id = mapping["knowledgeId"]
        if role_by_knowledge.get(knowledge_id) == "primary":
            continue
        role_by_knowledge[knowledge_id] = mapping["role"]

    def sort_key(item: tuple[str, str]) -> tuple[int, int, str, str]:
        knowledge_id, role = item
        title = directory.get(knowledge_id)
        return (
            0 if role == "primary" else 1,
            0 if title is not None else 1,
            title if title is not None else knowledge_id,
            knowledge_id,
        )

    return [
        (knowledge_id, role, knowledge_id in directory)
        for knowledge_id, role in sorted(role_by_knowledge.items(), key=sort_key)
    ]


def secondary_targets(mappings: list[dict[str, Any]],
                      knowledge_id: str) -> list[str]:
    """点「关联 N」徽标的题组镜像（QuizJumpResolver onlyRole=secondary）：
    先按知识点去重（primary 优先），再按最终角色过滤。"""
    role_by_question: dict[str, str] = {}
    for mapping in mappings:
        if mapping.get("knowledgeId") != knowledge_id or mapping.get("uncertain"):
            continue
        if mapping.get("role") not in ("primary", "secondary"):
            continue
        question_id = mapping["questionId"]
        if role_by_question.get(question_id) == "primary":
            continue
        role_by_question[question_id] = mapping["role"]
    return sorted(q for q, role in role_by_question.items() if role == "secondary")


def check_completeness(mappings: list[dict[str, Any]]) -> dict[str, int]:
    """多位置完整性全量核对，返回聚合计数；不一致抛 AssertionError。"""
    marks = build_marks(mappings)
    primary_freq = marks["knowledgeFrequency"]
    secondary_freq = marks["secondaryFrequency"]

    # 考频只计 primary：频次总和 = 有 primary 的 distinct 题数，
    # secondary 标记再多也不增加。
    primary_questions = {
        m["questionId"] for m in mappings
        if m.get("role") == "primary" and not m.get("uncertain")
    }
    assert sum(primary_freq.values()) == len(primary_questions), (
        sum(primary_freq.values()), len(primary_questions))

    # 每道题的反向考点覆盖全部（非 uncertain）映射知识点，且恰好一条
    # primary（数据口径：无 primary 不入库；多 primary 时频次只计首条，
    # 这里只核对至少一条并单独计数）。
    by_question: dict[str, list[dict[str, Any]]] = {}
    for mapping in mappings:
        if mapping.get("uncertain"):
            continue
        if mapping.get("role") in ("primary", "secondary"):
            by_question.setdefault(mapping["questionId"], []).append(mapping)

    multi = 0
    max_refs = 0
    multi_primary = 0
    for question_id, rows in by_question.items():
        refs = question_refs(rows, question_id, directory={})
        expected_knowledge = {row["knowledgeId"] for row in rows}
        assert {ref[0] for ref in refs} == expected_knowledge, question_id
        assert len(refs) == len(expected_knowledge), question_id
        primaries = [ref for ref in refs if ref[1] == "primary"]
        assert primaries, f"{question_id} 没有 primary 考点"
        if len(primaries) > 1:
            multi_primary += 1
        # 主考点在前：refs 中 primary 必须排在 secondary 之前。
        roles = [ref[1] for ref in refs]
        assert roles == sorted(roles, key=lambda r: 0 if r == "primary" else 1)
        if len(refs) > 1:
            multi += 1
        max_refs = max(max_refs, len(refs))

    # 每个 secondary 知识点：关联徽标计数 = 点开的关联题组题数，
    # 且每道关联题的反向考点里都有这个知识点（双向一致）。
    by_knowledge: dict[str, list[dict[str, Any]]] = {}
    for mapping in mappings:
        by_knowledge.setdefault(mapping["knowledgeId"], []).append(mapping)
    for knowledge_id, count in secondary_freq.items():
        targets = secondary_targets(by_knowledge[knowledge_id], knowledge_id)
        assert len(targets) == count, (knowledge_id, len(targets), count)
        for question_id in targets:
            refs = question_refs(by_question[question_id], question_id,
                                 directory={})
            assert (knowledge_id, "secondary", False) in refs, (
                question_id, knowledge_id)

    return {
        "mappings": len(mappings),
        "questions": len(by_question),
        "multiMappingQuestions": multi,
        "maxRefsPerQuestion": max_refs,
        "multiPrimaryQuestions": multi_primary,
        "primaryKnowledge": len(primary_freq),
        "highFreqKnowledge": len(marks["highFreqKnowledge"]),
        "secondaryKnowledge": len(secondary_freq),
        "secondaryMarks": sum(secondary_freq.values()),
    }


def self_test() -> int:
    failures: list[str] = []

    def check(name: str, actual: Any, expected: Any) -> None:
        if actual != expected:
            failures.append(f"{name}: 实际 {actual!r}，期望 {expected!r}")

    # q1 多处：k1 primary、k2/k3 secondary；k1 另有 q2/q3 primary
    # （题次 3 达高频）+ q4 secondary；k2 只有 secondary；
    # q5 uncertain 不挂；k1 对 q2 另有一条 secondary（同处双标应去重）。
    mappings = [
        {"questionId": "q1", "knowledgeId": "k1", "role": "primary"},
        {"questionId": "q2", "knowledgeId": "k1", "role": "primary"},
        {"questionId": "q3", "knowledgeId": "k1", "role": "primary"},
        {"questionId": "q4", "knowledgeId": "k1", "role": "secondary"},
        {"questionId": "q4", "knowledgeId": "k4", "role": "primary"},
        {"questionId": "q2", "knowledgeId": "k1", "role": "secondary"},
        {"questionId": "q1", "knowledgeId": "k2", "role": "secondary"},
        {"questionId": "q2", "knowledgeId": "k2", "role": "secondary"},
        {"questionId": "q1", "knowledgeId": "k3", "role": "secondary"},
        {"questionId": "q5", "knowledgeId": "k2", "role": "secondary",
         "uncertain": True},
        {"questionId": "q5", "knowledgeId": "k9", "role": "primary",
         "uncertain": True},
    ]
    marks = build_marks(mappings)
    check("primary 频次只计 primary", marks["knowledgeFrequency"],
          {"k1": 3, "k4": 1})
    check("高频判定不受 secondary 影响", marks["highFreqKnowledge"], {"k1": 3})
    check("关联题次（同处双标/uncertain 去重）",
          marks["secondaryFrequency"], {"k1": 1, "k2": 2, "k3": 1})
    check("关联题组与徽标计数一致 k1", secondary_targets(mappings, "k1"), ["q4"])
    check("关联题组与徽标计数一致 k2",
          secondary_targets(mappings, "k2"), ["q1", "q2"])

    directory = {"k1": "甲卡", "k2": "乙卡"}  # k3 找不到卡片
    check("反向考点主前次后、无卡保留",
          question_refs(mappings, "q1", directory),
          [("k1", "primary", True), ("k2", "secondary", True),
           ("k3", "secondary", False)])
    check("uncertain 题无反向考点", question_refs(mappings, "q5", directory), [])

    stats = check_completeness(mappings)
    check("多映射题数", stats["multiMappingQuestions"], 3)
    check("单题最多考点", stats["maxRefsPerQuestion"], 3)

    if failures:
        print("multimark_check 自测失败：", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1
    print("multimark_check 自测通过：考频只计 primary、关联去重、"
          "反向考点主前次后、多位置完整")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="核对一题多处标记口径")
    parser.add_argument("--self-test", action="store_true", help="合成数据自测")
    parser.add_argument("--mappings", type=Path,
                        help="数据侧 mappings.json（私有，不要提交公开仓库）")
    parser.add_argument("--bank", type=Path,
                        help="含 mappings 的 quiz-bank.json（私有）")
    parser.add_argument("--content", type=Path,
                        help="content.json（可选：核对知识点都能解析到卡片）")
    args = parser.parse_args()

    if args.self_test:
        return self_test()
    if args.mappings:
        mappings = json.loads(args.mappings.read_text(encoding="utf-8"))
    elif args.bank:
        bank = json.loads(args.bank.read_text(encoding="utf-8"))
        mappings = bank.get("mappings") or []
    else:
        parser.error("需要 --self-test、--mappings 或 --bank")

    stats = check_completeness(mappings)
    if args.content:
        content = json.loads(args.content.read_text(encoding="utf-8"))
        directory = {
            card["webKey"]
            for chapter in content["beisong"]["chapters"]
            for card in chapter["cards"]
        } | {card["id"] for card in content["tiyu"]["cards"]}
        unresolved = {m["knowledgeId"] for m in mappings} - directory
        assert not unresolved, f"{len(unresolved)} 个知识点解析不到卡片"
        print(f"知识点→卡片解析核对通过：{len(directory)} 张卡覆盖全部映射知识点")
    print(
        "一题多处标记核对通过："
        f"mappings {stats['mappings']} 条、映射题 {stats['questions']} 道、"
        f"多映射题 {stats['multiMappingQuestions']} 道"
        f"（单题最多 {stats['maxRefsPerQuestion']} 处）、"
        f"primary 知识点 {stats['primaryKnowledge']} 个"
        f"（高频 {stats['highFreqKnowledge']} 个）、"
        f"关联标记知识点 {stats['secondaryKnowledge']} 个"
        f"（关联标记 {stats['secondaryMarks']} 处）、"
        f"多 primary 题 {stats['multiPrimaryQuestions']} 道"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
