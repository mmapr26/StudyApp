#!/usr/bin/env python3
"""Build content.json for StudyApp v2.1 (native) from the canonical v21 sources.

Canonical sources (read-only, never modified) live in tools/sources/ inside
this repo (snapshots of the v21 web data; see tools/sources/README.md for the
origin of each file). If the repo snapshot is missing (local runs from an old
checkout), fall back to the absolute ~/workspace paths.

  教基 629 卡: beisong-data-v22-0.json（v22 正文，version 22）
               + beisong_mindmap_v20_0.json（492 条长正文的分点版）
  人物 200 位: beisong_figures_v19_1.json（200 位总表：姓名/生卒年/国别/
               流派原始值/重要度 ★★★103/★★83/★14；西蒙拆 3 条）+
               figures_classified_v18_8.json（7 大类 / 34 子类 / 分类补充）+
               figures_schools_v18_8.json（17 流派组，86 位有流派，主归属以
               本文件为准，总表 school 字段是原始复合写法，不直接用）+
               portraits.json（137 张有图；肖像只归西蒙测验条）
  体育： tiyu-review/extract/{zhuguan,tiankong-annotated,k18}.json
               + build/subchapters/{merged,panduant}.json
               + build/mindmap/mindmap_all.json（421 条长答案）
               + tiyu-meta.json（云端 meta 清单：总卡数/导图数/每科卡数，
                 构建时核对；编辑器新增/删除卡后卡数会变，禁止写死）
               （K18 自编辑器 Step 0 起在 extract/k18.json，不再从生成器
               ast 解析；生成器文件仍随快照保存备查，构建不再读它。）

输出: StudyApp/Resources/content.json（App 内置快照；同文件由 Actions 发布到
      https://mmapr26.github.io/study-app/content.json 供 App 拉取更新）
校验: 教基 629（★★★232/★★320/★77）/ 体育按 tiyu-meta.json 核对
      （总卡数/导图数/每科卡数）/ 人物 200（7 类 / 34 子类 / 17 流派组 /
      86 位有流派），缺一不可。

用法: python3 tools/build_content.py
"""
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


BEISONG_DATA = _pick(
    SOURCES_DIR / "beisong" / "beisong-data-v22-0.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/beisong-data-v22-0.json")
BEISONG_MINDMAP = _pick(
    SOURCES_DIR / "beisong" / "beisong_mindmap_v20_0.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/beisong_mindmap_v20_0.json")
FIGURES_JSON = _pick(
    SOURCES_DIR / "beisong" / "figures_classified_v18_8.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/figures_classified_v18_8.json")
# 人物总表 v19.1（200 位，含生卒年/国别/重要度；西蒙拆 3 条）
FIGURES_V19_JSON = _pick(
    SOURCES_DIR / "beisong" / "beisong_figures_v19_1.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/beisong_figures_v19_1.json")
SCHOOLS_JSON = _pick(
    SOURCES_DIR / "beisong" / "figures_schools_v18_8.json",
    WS / "goals/goal-6/files/jiaji-beisong-qingdan-jihua/figures_schools_v18_8.json")
PORTRAITS_JSON = _pick(
    SOURCES_DIR / "beisong" / "portraits.json",
    WS / "study-app/portraits/portraits.json")
TIYU = _pick(SOURCES_DIR / "tiyu", WS / "tiyu-review")
OUT = REPO_ROOT / "StudyApp" / "Resources" / "content.json"
REPORT = Path(__file__).resolve().parent / "build_content_report.json"

WARNINGS = []


def warn(msg):
    WARNINGS.append(msg)
    print("WARN:", msg)


# ---------- 通用 ----------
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
    fb = json.loads(BEISONG_DATA.read_text(encoding="utf-8"))
    assert fb.get("version") == 22, f"beisong data version={fb.get('version')}，不是 22"
    mm_list = json.loads(BEISONG_MINDMAP.read_text(encoding="utf-8"))
    assert isinstance(mm_list, list) and len(mm_list) == 492, f"mindmap={len(mm_list)}，不是 492"
    mm = {m["title"]: m for m in mm_list}
    assert len(mm) == 492, "mindmap 标题有重复"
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
    assert total == 629, f"教基卡片数={total}，不是 629"
    with_mm = sum(1 for ch in chapters for c in ch["cards"] if "mindmap" in c)
    assert with_mm == 492, f"长正文分点={with_mm}，不是 492"
    stars = Counter(c["level"] for ch in chapters for c in ch["cards"])
    assert (stars[3], stars[2], stars[1]) == (232, 320, 77), \
        f"教基星级={dict(stars)}，不是 232/320/77"
    print(f"教基: {total} 卡，32 章，4 部分，长正文分点 {with_mm} 条，星级 232/320/77")
    return {"parts": fb["parts"], "chapters": chapters, "keyMigration": fb.get("keyMigration", {})}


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
    """人物 v19.1/v18.8：总表 200 位（西蒙拆 3 条）+ 分类（34 子类）+ 流派（17 组）。

    数据来源（主名单是 v19.1 总表，分类补充来自 v18.8，全部以姓名对齐）：
      beisong_figures_v19_1.json：200 位总表。姓名/生卒年/国别/重要度
        （★★★103/★★83/★14）以它为准；西蒙拆 3 条（比纳—西蒙测验/
        价值澄清模式/问题解决信息加工说），生卒年与国别未载
      figures_classified_v18_8.json：7 大类 / 34 子类 / 分类补充
        （identity/points/keywords/examAngles/answerPhrases/notes/alsoIn）；
        旧单条“西蒙”在 2cb 智力测验，3 条拆分后都继承该子类
      figures_schools_v18_8.json：17 流派组；主归属 = 该人物所在的组，
        alsoSchool = 组内 alsoSchool 名单（5 位）；112 位无流派的不进流派视图。
        注意：总表里的 school 是原始值（含复合写法如“儒家、内发论”，共 49 种），
        不能直接当主归属用，主归属仍以本文件为准
      portraits.json：137 张有图；肖像只归西蒙（比纳—西蒙测验）条
    """
    data18 = json.loads(FIGURES_JSON.read_text(encoding="utf-8"))
    flat19 = json.loads(FIGURES_V19_JSON.read_text(encoding="utf-8"))
    schools = json.loads(SCHOOLS_JSON.read_text(encoding="utf-8"))
    portraits = json.loads(PORTRAITS_JSON.read_text(encoding="utf-8"))
    assert isinstance(data18, list) and len(data18) == 7, "v18.8 分类不是 7 大类"
    assert isinstance(flat19, list) and len(flat19) == 200, f"v19.1 总表={len(flat19)}，不是 200"
    assert isinstance(schools, list) and len(schools) == 17, "流派不是 17 组"
    flat_by_name = {f["name"]: f for f in flat19}
    assert len(flat_by_name) == 200, "v19.1 总表姓名有重复"
    imp_count = Counter(f.get("importance", "") for f in flat19)
    assert (imp_count["★★★"], imp_count["★★"], imp_count["★"]) == (103, 83, 14), \
        f"人物重要度={dict(imp_count)}，不是 103/83/14"

    # 分类补充：姓名 -> (子类 code, 补充条目)；旧“西蒙”单条已拆成 3 条，下面单独处理
    cls_by_name = {}
    for cat in data18:
        for sc in cat["subcats"]:
            for f in sc["figures"]:
                cls_by_name[f["name"]] = (sc["code"], f)
    simon_cat_code = cls_by_name["西蒙"][0]
    # 西蒙拆分条的补充：identity/points 取总表的 status/coreIdeas；
    # keywords/examAngles/answerPhrases 按旧单条的补充拆开（测验条取第 1 组，
    # 价值澄清条取第 2 组；信息加工条总表 coreIdeas 里取词，旧补充里没有）
    simon_sub = {
        "西蒙（比纳—西蒙测验）": {
            "keywords": ["比纳—西蒙测验"],
            "examAngles": ["单选、简答：智力测验（心理学第6章）"],
            "answerPhrases": ["西蒙与比纳合作编制世界上第一个智力测验——比纳—西蒙测验。"],
        },
        "西蒙（价值澄清模式）": {
            "keywords": ["价值澄清模式", "拉斯", "哈明"],
            "examAngles": ["单选、简答：价值澄清模式（第10章）"],
            "answerPhrases": ["西蒙是价值澄清模式的代表人物之一，主张教育的主要目的是帮助学生学会选择。"],
        },
        "西蒙（问题解决信息加工说）": {
            "keywords": ["信息加工说", "纽厄尔", "一般问题解决者程序"],
            "examAngles": [],
            "answerPhrases": [],
        },
    }
    supplement = {}
    for name, (code, f) in cls_by_name.items():
        if name == "西蒙":
            continue
        supplement[name] = {
            "subcategory": code,
            "identity": f.get("identity", ""),
            "points": f.get("points", []),
            "keywords": f.get("keywords", []),
            "examAngles": f.get("examAngles", []),
            "answerPhrases": f.get("answerPhrases", []),
            "notes": f.get("notes", []),
            "alsoIn": f.get("alsoIn", []),
        }
    for name, extra in simon_sub.items():
        fl = flat_by_name[name]
        supplement[name] = {
            "subcategory": simon_cat_code,
            "identity": fl.get("status", ""),
            "points": list(fl.get("coreIdeas") or []),
            "keywords": extra["keywords"],
            "examAngles": extra["examAngles"],
            "answerPhrases": extra["answerPhrases"],
            "notes": [],
            "alsoIn": [],
        }
    assert len(supplement) == 200, f"人物补充={len(supplement)}，不是 200"
    missing_supp = [n for n in flat_by_name if n not in supplement]
    assert not missing_supp, f"总表人物没有分类补充: {missing_supp}"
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
            # 本子类的人物：按分类文件顺序，旧“西蒙”处换成 3 条拆分
            sub_names = []
            for f in sc["figures"]:
                if f["name"] == "西蒙":
                    sub_names.extend(simon_sub.keys())
                else:
                    sub_names.append(f["name"])
            subs_out.append({"code": sc["code"], "name": sc["name"], "count": len(sub_names)})
            for name in sub_names:
                total += 1
                fl = flat_by_name[name]
                sup = supplement[name]
                years = fl.get("years") or ""
                # 肖像只归西蒙（比纳—西蒙测验）条：portraits.json 里只有旧名“西蒙”
                if name == "西蒙（比纳—西蒙测验）":
                    p = portraits.get("西蒙", {})
                else:
                    p = portraits.get(name, {})
                img = p.get("file") if p.get("status") == "have" else None
                if img:
                    with_img += 1
                figs.append({
                    "name": name,
                    "years": years,
                    "sortYear": parse_sort_year(years),
                    "country": fl.get("country") or "",
                    "school": primary.get(name, ""),
                    "alsoSchool": also_school.get(name, []),
                    "importance": fl.get("importance", ""),
                    "subcategory": sup["subcategory"],
                    "identity": sup["identity"],
                    "points": sup["points"],
                    "keywords": sup["keywords"],
                    "examAngles": sup["examAngles"],
                    "answerPhrases": sup["answerPhrases"],
                    "notes": sup["notes"],
                    "alsoIn": sup["alsoIn"],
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
    assert total == 200, f"人物数={total}，不是 200"
    assert subcat_total == 34, f"子类数={subcat_total}，不是 34"
    assert len(primary) == 86, f"有流派人物={len(primary)}，不是 86"
    all_names = {f["name"] for c in categories for f in c["figures"]}
    assert all_names == set(flat_by_name), \
        f"输出人物与 v19.1 总表不一致: 多出 {sorted(all_names - set(flat_by_name))} 缺少 {sorted(set(flat_by_name) - all_names)}"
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
    """从 extract/k18.json 读 K18 列表（18 考点速记）。

    历史：以前用 ast 解析 gen_tiyu_fuxi.py 里的 K18 字面量；编辑器 Step 0
    已把 K18 抽成 extract/k18.json，现行生成器里只剩 K18 = _K18_DATA['K18']
    （下标取值，ast.literal_eval 会抛错），所以改读 JSON。K18_CH 映射在
    build_tiyu() 里未被使用（K18 卡归属走 merged.json 的 ids），不再加载。
    卡数不写死：新增考点（t19+）时只断言结构有效。
    """
    data = json.loads((TIYU / "extract/k18.json").read_text(encoding="utf-8"))
    k18 = data["K18"]
    assert isinstance(k18, list) and k18, "K18 不是非空列表"
    ids = [x["id"] for x in k18]
    assert len(ids) == len(set(ids)), "K18 id 有重复"
    for x in k18:
        assert x.get("id") and x.get("title") and x.get("body") is not None, \
            f"K18 条目缺 id/title/body: {x.get('id')}"
    return k18


def load_tiyu_manifest():
    """体育快照清单（体育侧随快照附上的云端 meta）：总卡数/导图数/每科卡数。

    缺失就报错，不要静默用写死数字代替——快照不完整时构建必须失败。
    """
    p = TIYU / "tiyu-meta.json"
    if not p.exists():
        raise FileNotFoundError(
            f"体育快照缺 tiyu-meta.json（{p}），请体育侧随快照附上云端 meta 清单")
    return json.loads(p.read_text(encoding="utf-8"))


def build_tiyu():
    zg = json.loads((TIYU / "extract/zhuguan.json").read_text(encoding="utf-8"))
    tk = json.loads((TIYU / "extract/tiankong-annotated.json").read_text(encoding="utf-8"))
    pd = json.loads((TIYU / "build/subchapters/panduant.json").read_text(encoding="utf-8"))["items"]
    sub = json.loads((TIYU / "build/subchapters/merged.json").read_text(encoding="utf-8"))["subjects"]
    mm = json.loads((TIYU / "build/mindmap/mindmap_all.json").read_text(encoding="utf-8"))
    k18 = load_k18()
    manifest = load_tiyu_manifest()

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
    n_subchapters = sum(len(sdata["subchapters"]) for sdata in sub.values())
    print(f"体育: {len(cards)} 卡 {dict(by_kind)}，子章节 {n_subchapters}，科目 {len(sub)}")
    # 清单核对（tiyu-meta.json，体育侧随快照附）：总卡数/导图数/每科卡数，禁止写死。
    # 编辑器新增/删除卡后数字会变，断言读清单——分项只打印，结构用下面三条兜底。
    assert len(cards) == manifest["totalCards"], \
        f"体育卡片数={len(cards)}，清单 totalCards={manifest['totalCards']}"
    assert len(mm) == manifest["totalMindmap"], \
        f"体育导图数={len(mm)}，清单 totalMindmap={manifest['totalMindmap']}"
    by_subject = Counter(c["subject"] for c in cards)
    for s in manifest["subjects"]:
        assert by_subject.get(s["name"], 0) == s["cards"], \
            f"体育 {s['name']} 卡数={by_subject.get(s['name'], 0)}，清单={s['cards']}"
    mm_by_subject = Counter()
    for key in mm:
        cid = key if key in loc else ("zg-" + key if ("zg-" + key) in loc else None)
        if cid is None:
            warn(f"体育导图 {key} 找不到对应的卡")
        else:
            mm_by_subject[loc[cid][0]] += 1
    for s in manifest["subjects"]:
        assert mm_by_subject.get(s["name"], 0) == s["mindmap"], \
            f"体育 {s['name']} 导图数={mm_by_subject.get(s['name'], 0)}，清单={s['mindmap']}"
    assert len({c["id"] for c in cards}) == len(cards), "体育卡片 id 有重复"

    subjects = []
    for subj, sdata in sub.items():
        subs = []
        for sc in sdata["subchapters"]:
            subs.append({"name": sc["name"], "cardIds": sc["ids"]})
        subjects.append({"name": subj, "subchapters": subs})
    return {"subjects": subjects, "cards": cards}


# ---------- 体育思维导图 55 单元（中匠未来，独立入口） ----------
def build_mindmap_units():
    p = _pick(SOURCES_DIR / "mindmap-units.json",
              WS / "zhongjiang-integration/output/mindmap-units.json")
    d = json.loads(p.read_text(encoding="utf-8"))
    units = d["units"] if isinstance(d, dict) else d
    assert len(units) == 55, f"导图单元数={len(units)}，不是 55"
    out = []
    for u in units:
        out.append({
            "unit": u.get("unit"), "part": u.get("part", ""), "title": u.get("title", ""),
            "stars": u.get("stars", 0), "starLabel": u.get("starLabel", ""),
            "headCard": u.get("headCard", {}), "examStats": u.get("examStats", {}),
            "pages": u.get("pages", ""), "tree": u.get("tree", []),
        })
    print(f"导图单元: {len(out)} 个")
    return out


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
        "source": "beisong-data-v22-0.json (v22 正文) + beisong_mindmap_v20_0.json (492 条分点版) + beisong_figures_v19_1.json (200 位总表) + figures_classified_v18_8.json (7 大类/34 子类/分类补充) + figures_schools_v18_8.json (17 流派组) + portraits.json + tiyu JSON inputs",
        "beisong": beisong,
        "tiyu": tiyu,
        "mindmapUnits": build_mindmap_units(),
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
