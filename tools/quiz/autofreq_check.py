#!/usr/bin/env python3
"""复算 autoFreq 聚合，核对 App 内算法（StudyApp/AutoFreq.swift）与数据侧产出一致。

口径（阈值写死）：只算 role=primary 且 uncertain=false 的映射，按题次计
（同一题只计一次）；知识点频次 = primary 题次，高频门槛 >= 3；
章节频次 = 该章知识点 primary 题次之和（归属按 content 卡片：
教基 webKey→章节 id，体育卡 id→学科名），高频章取 Top 5，
并列按章节 id 升序。

只输出聚合计数，不输出题目原文。题库与映射文件本身是私有数据，不要提交公开仓库。

用法：
  python3 tools/quiz/autofreq_check.py --self-test
  python3 tools/quiz/autofreq_check.py \
      --bank /private/quiz-bank.json \
      --content StudyApp/Resources/content.json \
      --aggregates /private/mapping-full/aggregates.json \
      --autofreq /private/mapping-full/autofreq.json
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

CHAPTER_TOP_N = 5
KNOWLEDGE_MIN_FREQUENCY = 3


def build_index(mappings: list[dict[str, Any]],
                knowledge_chapter: dict[str, str]) -> dict[str, dict[str, int]]:
    knowledge_frequency: dict[str, int] = {}
    chapter_frequency: dict[str, int] = {}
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
        chapter_id = knowledge_chapter.get(knowledge_id)
        if chapter_id is not None:
            chapter_frequency[chapter_id] = chapter_frequency.get(chapter_id, 0) + 1
    high_knowledge = {k: v for k, v in knowledge_frequency.items()
                      if v >= KNOWLEDGE_MIN_FREQUENCY}
    ranked = sorted(chapter_frequency.items(), key=lambda kv: (-kv[1], kv[0]))
    high_chapters = dict(ranked[:CHAPTER_TOP_N])
    return {
        "knowledgeFrequency": knowledge_frequency,
        "chapterFrequency": chapter_frequency,
        "highFreqKnowledge": high_knowledge,
        "highFreqChapters": high_chapters,
    }


def knowledge_chapter_from_content(content: dict[str, Any]) -> dict[str, str]:
    result: dict[str, str] = {}
    for chapter in content["beisong"]["chapters"]:
        for card in chapter["cards"]:
            result[card["webKey"]] = chapter["id"]
    for card in content["tiyu"]["cards"]:
        result[card["id"]] = card["subject"]
    return result


def self_test() -> int:
    # 知识点边界：题次 3 达阈值、2 不达；secondary / uncertain / 同题重复不计。
    mappings = (
        [{"questionId": f"q{i}", "knowledgeId": "k3", "role": "primary"} for i in range(3)]
        + [{"questionId": f"q{i}", "knowledgeId": "k2", "role": "primary"} for i in range(3, 5)]
        + [{"questionId": "q5", "knowledgeId": "k2", "role": "secondary"},
           {"questionId": "q6", "knowledgeId": "k2", "role": "primary", "uncertain": True},
           {"questionId": "q0", "knowledgeId": "k2", "role": "primary"}]
    )
    # 章节边界：6 章频次 60/50/40/30/20/10，Top 5 含第 5 名、不含第 6 名。
    chapter_of = {"k3": "ch-a", "k2": "ch-a"}
    for rank, count in enumerate([60, 50, 40, 30, 20, 10]):
        chapter_of[f"kc{rank}"] = f"ch-{rank}"
        mappings += [{"questionId": f"c{rank}-{i}", "knowledgeId": f"kc{rank}",
                      "role": "primary"} for i in range(count)]
    index = build_index(mappings, chapter_of)
    assert index["knowledgeFrequency"]["k3"] == 3, index["knowledgeFrequency"]
    assert index["knowledgeFrequency"]["k2"] == 2, index["knowledgeFrequency"]
    assert "k3" in index["highFreqKnowledge"] and "k2" not in index["highFreqKnowledge"]
    assert set(index["highFreqChapters"]) == {f"ch-{i}" for i in range(5)}, index["highFreqChapters"]
    assert index["chapterFrequency"]["ch-a"] == 5
    print("self-test 通过：知识点阈值 3/2、章节 Top5 边界、secondary/uncertain/同题重复不计")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="复算 autoFreq 聚合并与数据侧产出核对")
    parser.add_argument("--self-test", action="store_true", help="只跑阈值边界自检")
    parser.add_argument("--bank", type=Path, help="含 mappings 的 quiz-bank.json（私有）")
    parser.add_argument("--content", type=Path, help="StudyApp content.json")
    parser.add_argument("--aggregates", type=Path, help="mapping-full/aggregates.json（可选核对）")
    parser.add_argument("--autofreq", type=Path, help="mapping-full/autofreq.json（可选核对）")
    args = parser.parse_args()

    if args.self_test:
        return self_test()
    if not args.bank or not args.content:
        parser.error("需要 --bank 与 --content（或 --self-test）")

    bank = json.loads(args.bank.read_text(encoding="utf-8"))
    content = json.loads(args.content.read_text(encoding="utf-8"))
    mappings = bank.get("mappings") or []
    index = build_index(mappings, knowledge_chapter_from_content(content))
    print(f"mappings {len(mappings)} 条；知识点 {len(index['knowledgeFrequency'])} 个，"
          f"高频知识点（>={KNOWLEDGE_MIN_FREQUENCY}）{len(index['highFreqKnowledge'])} 个；"
          f"章节 {len(index['chapterFrequency'])} 个，高频章 Top{CHAPTER_TOP_N}："
          + "、".join(f"{k}={v}" for k, v in
                      sorted(index["highFreqChapters"].items(), key=lambda kv: -kv[1])))

    ok = True
    if args.aggregates:
        aggregates = json.loads(args.aggregates.read_text(encoding="utf-8"))
        expected = {row["knowledgeId"]: row["frequency"] for row in aggregates}
        match = expected == index["knowledgeFrequency"]
        print(f"aggregates 知识点频次核对：{'一致' if match else '不一致'}"
              f"（{len(expected)} 个）")
        ok = ok and match
    if args.autofreq:
        autofreq = json.loads(args.autofreq.read_text(encoding="utf-8"))
        expected_chapters = {row["chapterId"]: row["frequency"]
                             for row in autofreq["chapterFrequency"]}
        expected_high_chapters = {row["chapterId"]: row["frequency"]
                                  for row in autofreq["highFreqChapters"]}
        expected_high_knowledge = {row["knowledgeId"]: row["frequency"]
                                   for row in autofreq["highFreqKnowledge"]}
        checks = [
            ("chapterFrequency", expected_chapters == index["chapterFrequency"]),
            ("highFreqChapters", expected_high_chapters == index["highFreqChapters"]),
            ("highFreqKnowledge", expected_high_knowledge == index["highFreqKnowledge"]),
        ]
        for name, match in checks:
            print(f"autofreq {name} 核对：{'一致' if match else '不一致'}")
            ok = ok and match
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
