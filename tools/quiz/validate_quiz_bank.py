#!/usr/bin/env python3
"""Validate a StudyApp quiz bank and optionally split it into Firestore chunks.

Input is either:
  {"schemaVersion": 1, "revision": 1, "questions": [...], "mappings": [...]}
or a bare question array.

The manifest carries chunkIndex (question id -> chunk id) so the app can
download only the chunk containing an uncached question when jumping from
a knowledge-point badge, plus mappingChunkIds for the question->knowledge
mappings (autoFreq / badge jump), split by the same byte budget.

The commercial question data itself must stay out of the public repository.
Run this locally / in the private data pipeline, then upload the generated
chunk payloads to Firestore collection quizPrivate after owner-only rules
have been merged and rule-tested.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Any

SUPPORTED_SCHEMA_VERSION = 1
MAX_CHUNK_PAYLOAD_BYTES = 700_000
SUBJECTS = {"beisong", "tiyu", "教基", "教育基础", "教育理论基础", "体育", "学科体育"}
TYPES = {
    "single", "single_choice", "single-choice", "单选", "单选题",
    "multiple", "multiple_choice", "multiple-choice", "多选", "多选题",
    "judgement", "judgment", "true_false", "true-false", "判断", "判断题",
}
MULTIPLE_TYPES = {"multiple", "multiple_choice", "multiple-choice", "多选", "多选题"}


def load_bank(
    path: Path,
) -> tuple[int, int, list[dict[str, Any]], list[dict[str, Any]]]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if isinstance(data, list):
        return SUPPORTED_SCHEMA_VERSION, 1, data, []
    if not isinstance(data, dict) or not isinstance(data.get("questions"), list):
        raise ValueError("输入必须是题目数组，或含 questions 数组的对象")
    mappings = data.get("mappings") or []
    if not isinstance(mappings, list):
        raise ValueError("mappings 必须是数组")
    return (
        int(data.get("schemaVersion", SUPPORTED_SCHEMA_VERSION)),
        int(data.get("revision", 1)),
        data["questions"],
        mappings,
    )


def validate(schema_version: int, questions: list[dict[str, Any]]) -> list[str]:
    errors: list[str] = []
    if schema_version != SUPPORTED_SCHEMA_VERSION:
        errors.append(
            f"schemaVersion={schema_version} 不受支持（当前只支持 {SUPPORTED_SCHEMA_VERSION}）"
        )
    if not questions:
        errors.append("题库为空")

    seen_ids: set[str] = set()
    for index, q in enumerate(questions, start=1):
        if not isinstance(q, dict):
            errors.append(f"第 {index} 题：不是对象")
            continue
        qid = str(q.get("id", "")).strip()
        label = qid or f"第 {index} 题"
        if not qid:
            errors.append(f"{label}：id 为空")
        elif any(ch.isspace() for ch in qid):
            errors.append(f"{label}：id 不能含空白")
        elif qid in seen_ids:
            errors.append(f"{label}：id 重复")
        seen_ids.add(qid)

        subject = str(q.get("subject", "")).strip()
        if subject not in SUBJECTS:
            errors.append(f"{label}：subject 不合法（{subject!r}）")
        if not str(q.get("chapterId", "")).strip():
            errors.append(f"{label}：chapterId 为空")
        if subject in {"beisong", "教基", "教育基础", "教育理论基础"}:
            if not str(q.get("partId", "")).strip():
                errors.append(f"{label}：教基题缺 partId")
        if subject in {"tiyu", "体育", "学科体育"}:
            if not str(q.get("subchapterId", "")).strip():
                errors.append(f"{label}：体育题缺 subchapterId")

        order = q.get("order", 0)
        if not isinstance(order, int) or order < 0:
            errors.append(f"{label}：order 必须是非负整数")
        if not str(q.get("stem", "")).strip():
            errors.append(f"{label}：题干为空")

        qtype = str(q.get("type", "")).strip()
        if qtype not in TYPES:
            errors.append(f"{label}：type 不合法（{qtype!r}）")

        options = q.get("options")
        option_keys: set[str] = set()
        if not isinstance(options, list) or len(options) < 2:
            errors.append(f"{label}：选项少于 2 个")
            options = options if isinstance(options, list) else []
        for option in options:
            if not isinstance(option, dict):
                errors.append(f"{label}：选项不是对象")
                continue
            key = str(option.get("key", "")).strip().upper()
            if len(key) != 1 or key not in "ABCDEFGHTF":
                errors.append(f"{label}：选项 key 不合法（{key!r}）")
            elif key in option_keys:
                errors.append(f"{label}：选项 key 重复（{key}）")
            option_keys.add(key)
            if not str(option.get("text", "")).strip() and not str(option.get("imageURL", "")).strip():
                errors.append(f"{label}：选项 {key} 既无文字也无图片")

        answer = q.get("answer")
        if not isinstance(answer, list) or not answer:
            errors.append(f"{label}：answer 必须是非空数组")
            answer_set: set[str] = set()
        else:
            answer_set = {str(item).strip().upper() for item in answer}
        if not answer_set.issubset(option_keys):
            errors.append(f"{label}：answer 含不存在的选项")
        if qtype in MULTIPLE_TYPES:
            if len(answer_set) < 2:
                errors.append(f"{label}：多选题 answer 至少 2 个")
        elif qtype in TYPES and len(answer_set) != 1:
            errors.append(f"{label}：单选/判断题 answer 必须恰好 1 个")

        for field in ("knowledgeTags", "tags", "qualityFlags"):
            if field in q and not isinstance(q[field], list):
                errors.append(f"{label}：{field} 必须是数组")
        if "explanation" in q and not isinstance(q["explanation"], str):
            errors.append(f"{label}：explanation 必须是字符串（允许为空）")
        year = q.get("year")
        if year is not None and (not isinstance(year, int) or not 1900 <= year <= 2100):
            errors.append(f"{label}：year 不合理（{year!r}）")
        page = q.get("originalPage")
        if page is not None and (not isinstance(page, int) or page < 0):
            errors.append(f"{label}：originalPage 必须是非负整数")
    return errors


def serialized_items(items: list[dict[str, Any]]) -> str:
    return json.dumps(items, ensure_ascii=False, separators=(",", ":"), sort_keys=True)


def serialized_questions(questions: list[dict[str, Any]]) -> str:
    return serialized_items(questions)


def split_chunks(items: list[dict[str, Any]]) -> list[list[dict[str, Any]]]:
    """Split by serialized UTF-8 bytes, not by item count."""
    chunks: list[list[dict[str, Any]]] = []
    current: list[dict[str, Any]] = []
    for item in items:
        single = serialized_items([item]).encode("utf-8")
        if len(single) > MAX_CHUNK_PAYLOAD_BYTES:
            label = item.get("id") or item.get("questionId") or "?"
            raise ValueError(f"{label} 单条 payload 超过 {MAX_CHUNK_PAYLOAD_BYTES} 字节")
        candidate = current + [item]
        if current and len(serialized_items(candidate).encode("utf-8")) > MAX_CHUNK_PAYLOAD_BYTES:
            chunks.append(current)
            current = [item]
        else:
            current = candidate
    if current:
        chunks.append(current)
    return chunks


def build_private_payloads(
    schema_version: int,
    revision: int,
    questions: list[dict[str, Any]],
    mappings: list[dict[str, Any]],
) -> tuple[dict[str, Any], dict[str, dict[str, Any]]]:
    """Build quizPrivate meta manifest + chunk docs (pure, testable).

    manifest.chunkIndex maps every question id to its chunk so badge jump
    can fetch only the containing chunk; mappings ride in their own
    mapping-chunk docs listed in manifest.mappingChunkIds.
    """
    chunks = split_chunks(questions)
    chunk_ids = [f"chunk-{index:04d}" for index in range(1, len(chunks) + 1)]
    chunk_index: dict[str, str] = {}
    docs: dict[str, dict[str, Any]] = {}
    for chunk_id, chunk in zip(chunk_ids, chunks):
        for question in chunk:
            chunk_index[str(question["id"])] = chunk_id
        payload = serialized_items(chunk)
        docs[chunk_id] = {
            "schemaVersion": schema_version,
            "revision": revision,
            "questionCount": len(chunk),
            "byteCount": len(payload.encode("utf-8")),
            "payloadJson": payload,
        }
    manifest: dict[str, Any] = {
        "schemaVersion": schema_version,
        "revision": revision,
        "totalQuestions": len(questions),
        "chunkIds": chunk_ids,
        "chunkIndex": chunk_index,
    }
    if mappings:
        mapping_chunks = split_chunks(mappings)
        mapping_chunk_ids = [
            f"mapping-chunk-{index:04d}"
            for index in range(1, len(mapping_chunks) + 1)
        ]
        manifest["mappingChunkIds"] = mapping_chunk_ids
        for chunk_id, chunk in zip(mapping_chunk_ids, mapping_chunks):
            payload = serialized_items(chunk)
            docs[chunk_id] = {
                "schemaVersion": schema_version,
                "revision": revision,
                "questionCount": len(chunk),
                "byteCount": len(payload.encode("utf-8")),
                "payloadJson": payload,
            }
    return manifest, docs


def main() -> int:
    parser = argparse.ArgumentParser(description="校验 StudyApp 刷题题库并按字节分片")
    parser.add_argument("input", type=Path, help="题库 JSON 文件")
    parser.add_argument(
        "--out-dir",
        type=Path,
        help="输出 quizPrivate manifest/chunk JSON 的目录（不要提交到公开仓库）",
    )
    args = parser.parse_args()

    try:
        schema_version, revision, questions, mappings = load_bank(args.input)
    except Exception as exc:  # noqa: BLE001 - CLI should print a concise reason
        print(f"读取失败：{exc}", file=sys.stderr)
        return 2

    errors = validate(schema_version, questions)
    if errors:
        print(f"校验未通过（{len(errors)} 项）：", file=sys.stderr)
        for error in errors[:50]:
            print(f"- {error}", file=sys.stderr)
        if len(errors) > 50:
            print(f"- 其余 {len(errors) - 50} 项已省略", file=sys.stderr)
        return 1

    manifest, docs = build_private_payloads(
        schema_version, revision, questions, mappings
    )
    print(
        f"校验通过：{len(questions)} 题、{len(mappings)} 条映射，"
        f"schemaVersion={schema_version}，revision={revision}，"
        f"题目分片 {len(manifest['chunkIds'])} 个、"
        f"映射分片 {len(manifest.get('mappingChunkIds', []))} 个"
        f"（单片 ≤{MAX_CHUNK_PAYLOAD_BYTES} 字节）"
    )
    for doc_id, doc in docs.items():
        print(f"- {doc_id}: {doc['questionCount']} 条，payload {doc['byteCount']} 字节")

    if args.out_dir:
        args.out_dir.mkdir(parents=True, exist_ok=True)
        (args.out_dir / "meta.json").write_text(
            json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8"
        )
        for doc_id, doc in docs.items():
            (args.out_dir / f"{doc_id}.json").write_text(
                json.dumps(doc, ensure_ascii=False, indent=2), encoding="utf-8"
            )
        print(f"已写出 manifest 与分片到 {args.out_dir}（私有数据，不要提交公开仓库）")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
