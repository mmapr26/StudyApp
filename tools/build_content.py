#!/usr/bin/env python3
"""Build content.json for StudyApp v2.0 (native) from the canonical v18 sources.

Canonical sources (read-only, never modified) live in tools/sources/ inside
this repo (snapshots of the v18 web data; see tools/sources/README.md for the
origin of each file). If the repo snapshot is missing (local runs from an old
checkout), fall back to the absolute ~/workspace paths.

  教基 628 卡: beisong-cards-v18-5-final.html 里的 FALLBACK_DATA（v17 正文）
               + MINDMAP_DATA（492 条长正文的分点版，页面实际渲染的就是这份）
  人物 198 位: figures_classified_v18_8.json（7 大类 / 34 子类）+
               figures_schools_v18_8.json（17 流派组，86 位有流派）+
               figures_importance.json（每位重要度 ★★★/★★/★，由
               beisong-cards-v18-5-final.html 内嵌 FIGURES_DATA 提取，
               已核对与线上 v18.8 页面完全一致）+
               figures_classified_v17.json（仅补生卒年与国别，v18.8 无此字段）+
               portraits.json（137 张有图）
  体育 1830 卡: tiyu-review/extract/{zhuguan,tiankong-annotated}.json
               + build/subchapters/{merged,panduant}.json
               + build/mindmap/mindmap_all.json（421 条长答案）
               + gen_tiyu_fuxi.py 里的 K18（18 考点，ast 解析，不手抄）

输出: StudyApp/Resources/content.json（App 内置快照；同文件由 Actions 发布到
      https://mmapr26.github.io/study-app/content.json 供 App 拉取更新）
校验: 教基 628 / 体育 1830（410+1194+208+18）/ 人物 198，缺一不可。

用法: python3 tools/build_content.py
"""
import ast
import json
import re
import sys
from collections import Counter
from datetime import datetime, timezone, timedelta
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SOURCES_DIR = REPO_ROOT / "tools" / "sources"
WS = Path("/home/hatch/workspace")  # 旧位置：本机 ~/workspace（快照缺失时 fallback）


def _pick(repo_path: Path, ws_path: Path) -> Path:
    """优先用仓库内的快照；没有快照时回落到本机绝对路径。"""
    return repo_path if repo_path.exists() else ws_path


BEISONG_HTML = _pick(
    SOURCES_DIR / "beisong" / "beisong-cards-v18-5-final.html",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/beisong-cards-v18-5-final.html")
FIGURES_JSON = _pick(
    SOURCES_DIR / "beisong" / "figures_classified_v18_8.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/figures_classified_v18_8.json")
FIGURES_V17_JSON = _pick(
    SOURCES_DIR / "beisong" / "figures_classified_v17.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/figures_classified_v17.json")
SCHOOLS_JSON = _pick(
    SOURCES_DIR / "beisong" / "figures_schools_v18_8.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/figures_schools_v18_8.json")
# 重要度只有仓库内有（由 beisong 快照内嵌 FIGURES_DATA 提取），无本机回落
IMPORTANCE_JSON = SOURCES_DIR / "beisong" / "figures_importance.json"
PORTRAITS_JSON = _pick(
    SOURCES_DIR / "beisong" / "portraits.json",
    WS / "study-app/portraits/portraits.json")
TIYU = _pick(SOURCES_DIR / "tiyu", WS / "tiyu-review")
GEN_TIYU = TIYU / "build/gen_tiyu_fuxi.py"
OUT = REPO_ROOT / "StudyApp" / "Resources" / "content.json"
REPORT = Path(__file__).resolve().parent / "build_content_report.json"

WARNINGS = []


def warn(msg):
    WARNINGS.append(msg)
    print("WARN:", msg)


# ---------- 通用 ----------
def extract_js_const(html: str, name: str) -> str:
    """从 HTML 里抠出 `const NAME = {...};` 的 JSON 文本（括号配平）。"""
    i = html.find("const " + name + " =")
    assert i >= 0, f"not found: {name}"
    j = html.find("=", i) + 1
    while html[j] in " \t\n":
        j += 1
    start = j
    depth = 0
    instr = False
    esc = False
    quote = ""
    k = j
    while k < len(html):
        c = html[k]
        if instr:
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == quote:
                instr = False
        else:
            if c in "\"'`":
                instr = True
                quote = c
            elif c in "[{":
                depth += 1
            elif c in "]}":
                depth -= 1
                if depth == 0:
                    return html[start:k + 1]
        k += 1
    raise ValueError(f"unbalanced: {name}")


def strip_html(s: str) -> str:
    s = re.sub(r"<[^>]+>", "", s or "")
    s = s.replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", '"')
    return re.sub(r"\s+", " ", s).strip()


# ---------- 体育：照搬 gen_tiyu_fuxi.py 的分条 / 例子 / 易错抽取（只换排版不改字） ----------
def split_points(text):
    lines = [ln.strip() for ln in (text or "").split("\n") if ln.strip()]
    items, cur = [], ""
    pat = re.compile(r"^(?:（\d+）|\(\d+\)|[①②③④⑤⑥⑦⑧⑨⑩]|\d+[.、．]\s*\S)")
    for ln in lines:
        if pat.match(ln):
            if cur:
                items.append(cur)
            cur = ln
        else:
            cur = (cur + " " + ln) if cur else ln
    if cur:
        items.append(cur)
    return items


EG_RE = re.compile(r"^(例如|比如|如)(?![果何上下此有遇仍])")
PIT_MARKERS = ("切忌", "切勿", "易混", "误区")


def split_point_extras(pt):
    parts = [p for p in re.split(r"(?<=[。；])", pt or "") if p.strip()]
    main, egs, pits = [], [], []
    for s in parts:
        st = s.strip()
        probe = re.sub(r"\s+", "", st[:6])
        if EG_RE.match(st) and not probe.startswith("如此"):
            egs.append(s)
        elif any(m in st for m in PIT_MARKERS):
            pits.append(s)
        else:
            main.append(s)
    if not main and egs and not pits:
        return pt, [], []
    return "".join(main), egs, pits


def structure_answer(text):
    """普通答案 -> 分条 lines[{text, examples}] + pitfalls[]。"""
    pts = split_points(text)
    lines, pits = [], []
    if len(pts) <= 1:
        body, egs, p = split_point_extras(text or "")
        pits.extend(p)
        if body.strip():
            lines.append({"text": body, "examples": egs})
        elif egs:
            lines.append({"text": "", "examples": egs})
        return lines, pits
    for p in pts:
        body, egs, pp = split_point_extras(p)
        pits.extend(pp)
        if not body.strip() and not egs:
            continue
        lines.append({"text": body, "examples": egs})
    return lines, pits


def structure_mindmap(mm):
    """长答案思维导图 -> sections（每点抽例子）+ pitfalls[]。"""
    sections = []
    pits = []
    for sec in mm.get("sections", []):
        pts = []
        for p in sec.get("points", []):
            body, egs, pp = split_point_extras(p.get("text", ""))
            pits.extend(pp)
            pts.append({"label": p.get("label", ""), "text": body, "examples": egs})
        sections.append({"heading": sec.get("heading", ""), "note": sec.get("note", ""), "points": pts})
    return {"branches": mm.get("branches", []), "sections": sections}, pits


def zg_freq(n):
    n = int(n or 0)
    if n >= 4:
        return "高频"
    if n == 3:
        return "中频"
    return "低频"


# ---------- 教基 ----------
def build_beisong():
    html = BEISONG_HTML.read_text(encoding="utf-8")
    fb = json.loads(extract_js_const(html, "FALLBACK_DATA"))
    mm = json.loads(extract_js_const(html, "MINDMAP_DATA"))
    assert len(fb["chapters"]) == 32, f"chapters={len(fb['chapters'])}"
    total = 0
    chapters = []
    for ch in fb["chapters"]:
        cards = []
        titles = [it["title"] for it in ch["items"]]
        dup = [t for t, c in Counter(titles).items() if c > 1]
        if dup:
            warn(f"教基 {ch['title']} 有重名卡片: {dup}")
        for idx, it in enumerate(ch["items"], 1):
            total += 1
            level = it.get("level", "").count("★")
            card = {
                "id": f"bs-{ch['id']}-{idx:03d}",
                "title": it["title"],
                "level": level,
                "exam": it.get("exam", ""),
                "body": it.get("body", ""),
                "detail": [d for d in it.get("detail", []) if d],
                "webKey": it.get("key", ""),
            }
            if it.get("yihun"):
                card["yihun"] = it["yihun"]
            if it.get("koujue"):
                card["koujue"] = it["koujue"]
            m = mm.get(it["title"])
            if m:
                card["mindmap"] = {
                    "branches": m.get("branches", []),
                    "sections": [
                        {"heading": s.get("heading", ""), "note": s.get("note", ""),
                         "points": [{"label": p.get("label", ""), "text": p.get("text", "")}
                                    for p in s.get("points", [])]}
                        for s in m.get("sections", [])
                    ],
                }
            cards.append(card)
        chapters.append({
            "id": ch["id"],
            "part": ch["part"],
            "title": ch["title"],
            "focus": ch.get("focus", ""),
            "exam": ch.get("exam", ""),
            "overview": strip_html(ch.get("ov", "")),
            "tree": fb["trees"][ch["treeIndex"]]["tree"] if isinstance(ch.get("treeIndex"), int) else None,
            "cards": cards,
        })
    assert total == 628, f"教基卡片数={total}，不是 628"
    with_mm = sum(1 for ch in chapters for c in ch["cards"] if "mindmap" in c)
    print(f"教基: {total} 卡，32 章，4 部分，长正文分点 {with_mm} 条")
    return {"parts": fb["parts"], "chapters": chapters}


# ---------- 人物 ----------
def parse_sort_year(years: str):
    """生卒年 -> 排序用年份（前=负数；世纪取中值；解析不出=None）。"""
    s = (years or "").strip()
    m = re.search(r"前\s*(\d+)\s*世纪", s)
    if m:
        return -((int(m.group(1)) - 1) * 100 + 50)
    m = re.search(r"(\d+)\s*世纪", s)
    if m:
        return (int(m.group(1)) - 1) * 100 + 50
    m = re.search(r"前\s*(\d{1,4})", s)
    if m:
        return -int(m.group(1))
    m = re.search(r"约?\s*(\d{1,4})", s)
    if m:
        return int(m.group(1))
    return None


def build_figures():
    """人物 v18.8：分类结构（34 子类）+ 流派（17 组）+ 重要度（★★★/★★/★）。

    数据来源（四份，缺一不可，全部以姓名对齐）：
      figures_classified_v18_8.json：7 大类 / 34 子类 / 198 位的分类补充
        （identity/points/keywords/examAngles/answerPhrases/notes/alsoIn）
      figures_classified_v17.json：仅补生卒年（years）与国别（country），
        v18.8 文件里没有这两个字段；已核对与网页 FIGURES_DATA 完全一致
      figures_schools_v18_8.json：17 流派组；主归属 = 该人物所在的组，
        alsoSchool = 组内 alsoSchool 名单（5 位）；112 位无流派字段的不进流派视图
      figures_importance.json：每位人物的重要度（★★★ 102 / ★★ 82 / ★ 14），
        由 beisong-cards-v18-5-final.html 内嵌 FIGURES_DATA 提取，
        已核对与线上 v18.8 页面完全一致
    """
    data18 = json.loads(FIGURES_JSON.read_text(encoding="utf-8"))
    data17 = json.loads(FIGURES_V17_JSON.read_text(encoding="utf-8"))
    schools = json.loads(SCHOOLS_JSON.read_text(encoding="utf-8"))
    importance = {f["name"]: f.get("importance", "")
                  for f in json.loads(IMPORTANCE_JSON.read_text(encoding="utf-8"))}
    portraits = json.loads(PORTRAITS_JSON.read_text(encoding="utf-8"))
    assert isinstance(data18, list) and len(data18) == 7, "v18.8 分类不是 7 大类"
    assert isinstance(schools, list) and len(schools) == 17, "流派不是 17 组"

    # v17：姓名 -> 整条（只取 years / country）
    base17 = {}
    for cat in data17["categories"]:
        for f in cat["figures"]:
            base17[f["name"]] = f
    # 流派：姓名 -> 主归属；姓名 -> alsoSchool 名单
    primary = {}
    also_school = {}
    for grp in schools:
        for m in grp["figures"]:
            assert m["name"] not in primary, f"人物 {m['name']} 在两个流派组出现"
            primary[m["name"]] = grp["name"]
            also_school[m["name"]] = list(m.get("alsoSchool") or [])
    school_names = {g["name"] for g in schools}
    for name, extras in also_school.items():
        for e in extras:
            assert e in school_names, f"{name} 的 alsoSchool {e} 不是流派组名"

    scheme = []
    categories = []
    total = 0
    with_img = 0
    subcat_total = 0
    for cat in data18:
        scheme.append({
            "id": cat.get("id", ""),
            "name": cat["name"],
            "basis": cat.get("basis", ""),
            "questionTypes": cat.get("questionTypes", {}),
            "confusables": cat.get("confusables", []),
        })
        subs_out = []
        figs = []
        for sc in cat["subcats"]:
            subcat_total += 1
            subs_out.append({"code": sc["code"], "name": sc["name"], "count": len(sc["figures"])})
            for f in sc["figures"]:
                total += 1
                name = f.get("name", "")
                b17 = base17.get(name)
                if b17 is None:
                    warn(f"人物 {name} 在 v17 文件里没有生卒年/国别")
                years = b17.get("years", "") if b17 else ""
                p = portraits.get(name, {})
                img = p.get("file") if p.get("status") == "have" else None
                if img:
                    with_img += 1
                imp = importance.get(name, "")
                if imp not in ("★★★", "★★", "★"):
                    warn(f"人物 {name} 没有重要度")
                figs.append({
                    "name": name,
                    "years": years,
                    "sortYear": parse_sort_year(years),
                    "country": b17.get("country", "") if b17 else "",
                    "school": primary.get(name, ""),
                    "alsoSchool": also_school.get(name, []),
                    "importance": imp,
                    "subcategory": sc["code"],
                    "identity": f.get("identity", ""),
                    "points": f.get("points", []),
                    "keywords": f.get("keywords", []),
                    "examAngles": f.get("examAngles", []),
                    "answerPhrases": f.get("answerPhrases", []),
                    "notes": f.get("notes", []),
                    "alsoIn": f.get("alsoIn", []),
                    "portrait": img,
                })
        categories.append({
            "categoryId": cat.get("id", ""),
            "name": cat["name"],
            "basis": cat.get("basis", ""),
            "questionTypes": cat.get("questionTypes", {}),
            "confusables": cat.get("confusables", []),
            "subcategories": subs_out,
            "figures": figs,
        })
    assert total == 198, f"人物数={total}，不是 198"
    assert subcat_total == 34, f"子类数={subcat_total}，不是 34"
    assert len(primary) == 86, f"有流派人物={len(primary)}，不是 86"
    all_names = {f["name"] for c in categories for f in c["figures"]}
    missing = [n for n in primary if n not in all_names]
    assert not missing, f"流派成员不在分类数据里: {missing}"
    schools_out = [{
        "id": g["id"], "name": g["name"], "statement": g.get("statement", ""),
        "members": [m["name"] for m in g["figures"]],
    } for g in schools]
    print(f"人物: {total} 位，7 类，34 子类，17 流派组（86 位有流派），有肖像 {with_img} 位，无肖像 {total - with_img} 位")
    return {"scheme": scheme, "categories": categories, "schools": schools_out}

# ---------- 体育 ----------
def load_k18():
    """从 gen_tiyu_fuxi.py 用 ast 抠 K18 列表和 K18_CH 映射（不手抄）。"""
    tree = ast.parse(GEN_TIYU.read_text(encoding="utf-8"))
    k18 = k18_ch = None
    for node in ast.walk(tree):
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name):
            if node.targets[0].id == "K18":
                k18 = ast.literal_eval(node.value)
            elif node.targets[0].id == "K18_CH":
                k18_ch = ast.literal_eval(node.value)
    assert isinstance(k18, list) and len(k18) == 18, "K18 解析失败"
    assert isinstance(k18_ch, dict) and len(k18_ch) == 18, "K18_CH 解析失败"
    return k18, k18_ch


def build_tiyu():
    zg = json.loads((TIYU / "extract/zhuguan.json").read_text(encoding="utf-8"))
    tk = json.loads((TIYU / "extract/tiankong-annotated.json").read_text(encoding="utf-8"))
    pd = json.loads((TIYU / "build/subchapters/panduant.json").read_text(encoding="utf-8"))["items"]
    sub = json.loads((TIYU / "build/subchapters/merged.json").read_text(encoding="utf-8"))["subjects"]
    mm = json.loads((TIYU / "build/mindmap/mindmap_all.json").read_text(encoding="utf-8"))
    k18, k18_ch = load_k18()

    # id -> (subject, subchapter)
    loc = {}
    for subj, sdata in sub.items():
        for sc in sdata["subchapters"]:
            for cid in sc["ids"]:
                if cid in loc:
                    warn(f"体育卡片 {cid} 在两个子章节出现: {loc[cid]} vs {(subj, sc['name'])}")
                loc[cid] = (subj, sc["name"])

    cards = []
    unmapped = []

    def place(cid):
        if cid not in loc:
            unmapped.append(cid)
            return ("", "")
        return loc[cid]

    for x in zg:
        cid = "zg-" + str(x["id"])
        subj, sch = place(cid)
        st = int(x.get("stars") or 0)
        m = mm.get(str(x["id"]))
        card = {
            "id": cid, "subject": subj, "subchapter": sch, "kind": "zg",
            "type": x.get("type", ""), "title": x.get("title", ""),
            "answer": x.get("answer", ""), "stars": st, "freq": zg_freq(st),
            "part": x.get("part", ""), "bookPage": x.get("book_page"),
        }
        if m:
            card["mindmap"], pits = structure_mindmap(m)
            card["pitfalls"] = pits
        else:
            card["lines"], card["pitfalls"] = structure_answer(x.get("answer", ""))
        cards.append(card)

    for x in tk:
        cid = x["id"]
        subj, sch = place(cid)
        kind = "tk_jdg" if cid == "TK-1031" else ("tk_obj" if x.get("type") in ("填空", "选择改填空", "选择题") else "tk_qa")
        m = mm.get(cid)
        card = {
            "id": cid, "subject": subj, "subchapter": sch, "kind": kind,
            "type": "判断" if kind == "tk_jdg" else x.get("type", ""),
            "title": x.get("question", ""), "question": x.get("question", ""),
            "answer": x.get("answer", ""), "stars": 0, "freq": x.get("frequency", ""),
            "knowledgePoint": x.get("knowledge_point", ""),
            "relatedIds": [str(v) for v in (x.get("related_zhuguan_ids") or [])],
            "section": x.get("section", ""), "qno": x.get("qno", ""),
        }
        if m:
            card["mindmap"], pits = structure_mindmap(m)
            card["pitfalls"] = pits
        else:
            card["lines"], card["pitfalls"] = structure_answer(x.get("answer", ""))
        cards.append(card)

    for x in pd:
        cards.append({
            "id": x["id"], "subject": x.get("subject", ""), "subchapter": x.get("subchapter", ""),
            "kind": "pd", "type": "判断", "title": x.get("statement", ""),
            "statement": x.get("statement", ""), "correct": bool(x.get("answer")),
            "answer": "正确" if x.get("answer") else "错误",
            "explanation": x.get("explanation", ""), "source": x.get("source", ""),
            "stars": 0, "freq": "", "lines": [], "pitfalls": [],
        })

    for x in k18:
        cid = x["id"]
        subj, sch = place(cid)
        st = int(x["stars"])
        lines, pits = structure_answer(x.get("body", ""))
        mn = x.get("mnem", "")
        if mn.startswith("易混："):
            pits.insert(0, mn)
            mn = ""
        cards.append({
            "id": cid, "subject": subj, "subchapter": sch, "kind": "k18",
            "type": "考点速记", "title": x.get("title", ""), "answer": x.get("body", ""),
            "stars": st, "freq": "高频" if st == 3 else ("中频" if st == 2 else "低频"),
            "warn": x.get("warn", ""), "mnem": mn, "lines": lines, "pitfalls": pits,
        })

    if unmapped:
        warn(f"体育有 {len(unmapped)} 张卡没进任何子章节: {unmapped[:10]}")
    by_kind = Counter(c["kind"] for c in cards)
    print(f"体育: {len(cards)} 卡 {dict(by_kind)}，子章节 116，科目 21")
    assert len(cards) == 1830, f"体育卡片数={len(cards)}，不是 1830"
    assert by_kind["zg"] == 410 and by_kind["tk_obj"] + by_kind["tk_qa"] + by_kind["tk_jdg"] == 1194 \
        and by_kind["pd"] == 208 and by_kind["k18"] == 18, f"体育分项不对: {dict(by_kind)}"

    subjects = []
    for subj, sdata in sub.items():
        subs = []
        for sc in sdata["subchapters"]:
            subs.append({"name": sc["name"], "cardIds": sc["ids"]})
        subjects.append({"name": subj, "subchapters": subs})
    return {"subjects": subjects, "cards": cards}


# ---------- 主流程 ----------
def main():
    beisong = build_beisong()
    figures = build_figures()
    tiyu = build_tiyu()
    now = datetime.now(timezone(timedelta(hours=8))).isoformat(timespec="seconds")
    rev_file = Path(__file__).resolve().parent / "revision.txt"
    try:
        revision = int(rev_file.read_text(encoding="utf-8").strip())
    except Exception:
        revision = 1
    out = {
        "revision": revision,
        "schemaVersion": 1,
        "updatedAt": now,
        "source": "beisong-cards-v18-5-final.html (FALLBACK_DATA+MINDMAP_DATA) + tiyu JSON inputs + figures_classified_v18_8.json + figures_schools_v18_8.json + figures_importance.json (FIGURES_DATA) + figures_classified_v17.json (years/country only)",
        "beisong": beisong,
        "tiyu": tiyu,
        "figures": figures,
    }
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(f"写出 {OUT}，{OUT.stat().st_size:,} 字节")
    REPORT.write_text(json.dumps({
        "revision": revision, "updatedAt": now,
        "beisongCards": sum(len(c["cards"]) for c in beisong["chapters"]),
        "beisongChapters": len(beisong["chapters"]),
        "tiyuCards": len(tiyu["cards"]),
        "tiyuSubjects": len(tiyu["subjects"]),
        "figures": sum(len(c["figures"]) for c in figures["categories"]),
        "warnings": WARNINGS,
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    if WARNINGS:
        print(f"警告 {len(WARNINGS)} 条，见 {REPORT}")
    else:
        print("校验全部通过，0 警告")


if __name__ == "__main__":
    main()
