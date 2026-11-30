#!/usr/bin/env python3
"""Generate tiyu-fuxi.html (sports review zone) from verified data.
Inputs: extract/zhuguan.json (410), extract/tiankong-annotated.json (1194).
Output: build/tiyu-fuxi.html (data embedded, no runtime fetch of JSON).
User confirmed on 2026-11-24 22:42 to use these two data files.
"""
import json, re, html, pathlib, collections

BASE = pathlib.Path('/home/hatch/workspace/tiyu-review')
ZG = json.loads((BASE/'extract/zhuguan.json').read_text(encoding='utf-8'))
TK = json.loads((BASE/'extract/tiankong-annotated.json').read_text(encoding='utf-8'))

PARTS = [
    ('第一部分 · 运动人体科学', ['运动解剖学', '运动生理学', '体育保健学']),
    ('第二部分 · 专业技能知识', ['田径运动', '足球运动', '篮球运动', '排球运动',
                             '体操类运动', '武术运动', '乒羽运动', '游泳运动（仅填空）']),
    ('第三部分 · 体育人文社会学', ['体育概论', '学校体育学', '体育教学论', '体育游戏',
                             '义务教育阶段课程标准（2022版）',
                             '普通高中阶段课程标准（2017版2020年修订）',
                             '体育心理学', '运动训练学', '奥林匹克与其他运动会', '教学实践能力']),
]
TK_MAP = {
    '第一章 田径': '田径运动', '第二章 足球': '足球运动', '第三章 篮球': '篮球运动',
    '第四章 排球': '排球运动', '第五章 体操和健美操': '体操类运动', '第六章 武术': '武术运动',
    '第七章 乒乓球': '乒羽运动', '第八章 羽毛球': '乒羽运动', '第九章 游泳': '游泳运动（仅填空）',
    '第一章 运动解剖学': '运动解剖学', '第二章 运动生理学': '运动生理学',
    '第三章 体育保健学': '体育保健学', '第四章 学校体育学': '学校体育学',
    '第五章 运动训练学': '运动训练学', '第六章 体育心理学': '体育心理学',
}
TK_SUB = {'第七章 乒乓球': '乒乓球', '第八章 羽毛球': '羽毛球'}

def esc(s):
    return html.escape(str(s or ''), quote=True)

def stars(n):
    n = int(n or 0)
    return '★' * n if n else '无星'

def zg_freq(n):
    """主观题星级 -> 优先级（与填空频率口径对齐，见页脚说明）"""
    n = int(n or 0)
    if n >= 4:
        return '高频'
    if n == 3:
        return '中频'
    return '低频'

# ---------- 子章节结构（用户 2026-11-25 确认） ----------
# merged.json：21 科目 → 116 子章节，每张卡恰好归属一个子章节（1622 张全覆盖）
SUB = json.loads((BASE / 'build/subchapters/merged.json').read_text(encoding='utf-8'))['subjects']
# panduant.json：改编判断题（由客观题改编，标明来源；原始资料中本无判断题）
try:
    PD = json.loads((BASE / 'build/subchapters/panduant.json').read_text(encoding='utf-8'))['items']
except Exception:
    PD = []
# mindmap_all.json：421 条长答案的思维导图式结构化数据（2026-11-26 用户拍板全量应用）
try:
    MINDMAP = json.loads((BASE / 'build/mindmap/mindmap_all.json').read_text(encoding='utf-8'))
except Exception:
    MINDMAP = {}

# group data
zg_by_ch = collections.defaultdict(list)
for x in ZG:
    zg_by_ch[x['chapter']].append(x)
tk_by_ch = collections.defaultdict(list)
for x in TK:
    tk_by_ch[TK_MAP[x['chapter']]].append(x)

# id -> 卡片对象（供子章节分组用；K18 部分在 K18 数据定义后补）
ZG_BY_ID = {'zg-' + str(x['id']).replace('.', '-'): x for x in ZG}
TK_BY_ID = {x['id']: x for x in TK}

def split_points(text):
    """把答案按要点分条：按行切分，（1）/①/1. 开头的行独立成条，其余并入上一条。"""
    lines = [ln.strip() for ln in (text or '').split('\n') if ln.strip()]
    items, cur = [], ''
    pat = re.compile(r'^(?:（\d+）|\(\d+\)|[①②③④⑤⑥⑦⑧⑨⑩]|\d+[.、．]\s*\S)')
    for ln in lines:
        if pat.match(ln):
            if cur:
                items.append(cur)
            cur = ln
        else:
            cur = (cur + ' ' + ln) if cur else ln
    if cur:
        items.append(cur)
    return items

def mark_warn(s):
    """保留 [看不清] / [缺页…] 标记并高亮"""
    s = esc(s)
    s = re.sub(r'(\[看不清\])', r'<b class="warn">\1</b>', s)
    s = re.sub(r'(\[缺页[^]]*\])', r'<b class="warn">\1</b>', s)
    return s

EG_RE = re.compile(r'^(例如|比如|如)(?![果何上下此有遇仍])')
PIT_MARKERS = ('切忌', '切勿', '易混', '误区')

def split_point_extras(pt):
    """从一个分点里抽出例子句（放分点下）和易错句（放卡片下）。只换排版不改字。

    全量扫描口径（2026-11-30 补充：全部 1830 张卡都要补）：
    - 例子句：以“如/例如/比如”开头的完整句子（排除如果/如何/如上/如下/如此/如有/如遇/如仍等条件句），
      分点内任意位置都抽，不只抽末句。
    - 易错句：含有“切忌/切勿/易混/误区”的完整句子。来源里“区别”全是原则名/中性比较（如“区别对待原则”、
      “走与跑的主要区别”），不算易错点；“注意……”是注意事项、且整节都可能是注意事项（如儿童少年
      “应注意的事项”一节），抽走会掏空原节，也不算易错点、不搬不动，只留在正文原位。
    句子抽走后分点为空时保留原句（不抽）。
    返回 (正文, [例子句], [易错句])。
    """
    parts = [p for p in re.split(r'(?<=[。；])', pt or '') if p.strip()]
    main, egs, pits = [], [], []
    for s in parts:
        st = s.strip()
        probe = re.sub(r'\s+', '', st[:6])
        if EG_RE.match(st) and not probe.startswith('如此'):
            egs.append(s)
        elif any(m in st for m in PIT_MARKERS):
            pits.append(s)
        else:
            main.append(s)
    # 整条分点全是例子句时不抽——它本身就是例子，抽走会剩一个空壳；
    # 全是易错句时照抽（易错句归卡片下的“易错点”块），调用处保留分点标签不丢字。
    if not main and egs and not pits:
        return pt, [], []
    return ''.join(main), egs, pits

def eg_html_list(egs):
    return ''.join(f'<div class="eg">例：{mark_warn(e)}</div>' for e in egs)

def mm_eg_html_list(egs):
    return ''.join(f'<div class="mm-eg">例：{mark_warn(e)}</div>' for e in egs)

def answer_html(text, pit_col=None):
    """答案分条；例子句抽到分点下，易错句收进 pit_col（由卡片统一放卡片下方）。
    分点抽空后只剩例子/易错句时不留空壳，内容由“例：”块或卡片下“易错点”块承载。"""
    pts = split_points(text)
    if len(pts) <= 1:
        body, egs, pits = split_point_extras(text or '')
        if pit_col is not None:
            pit_col.extend(pits)
        p_html = '<p>' + mark_warn(body or '') + '</p>' if body.strip() else ''
        return p_html + eg_html_list(egs)
    out = ['<ul>']
    for p in pts:
        body, egs, pits = split_point_extras(p)
        if pit_col is not None:
            pit_col.extend(pits)
        if not body.strip() and not egs:
            continue
        out.append('<li>' + mark_warn(body) + eg_html_list(egs) + '</li>')
    out.append('</ul>')
    return ''.join(out)

def mindmap_answer_html(mm, pit_col=None):
    """思维导图式答案：顶部大括号总括展开主要分支，下方按层级分点。mm 为 mindmap_all.json 里的结构化数据。
    例子句抽到分点下，易错句收进 pit_col（由卡片统一放卡片下方）。"""
    title = esc(mm.get('title') or '')
    secs = mm.get('sections') or []
    # 大括号分支用各节标题（带序号），与下方分节一一对应
    br = ''.join(f'<div>{esc(s.get("heading") or "")}</div>' for s in secs)
    out = [f'<div class="mm-brace"><div class="mm-brace-label">总括</div>'
           f'<div class="mm-brace-row"><div class="mm-brace-subject">{title}</div>'
           f'<div class="mm-brace-char">{{</div><div class="mm-brace-branches">{br}</div></div></div>']
    for s in secs:
        heading = esc(s.get('heading') or '')
        note = esc(s.get('note') or '')
        note_html = f' <span class="mm-note">（{note}）</span>' if note else ''
        sec_inner = []
        for p in (s.get('points') or []):
            label = esc(p.get('label') or '')
            body, egs, pits = split_point_extras(p.get('text') or '')
            if pit_col is not None:
                pit_col.extend(pits)
            if body.strip():
                sec_inner.append(f'<div class="mm-pt"><b>{label}：</b>{mark_warn(body)}</div>')
            elif label.strip():
                # 正文全抽成易错句时分点标签也要留着（标签本身就是内容），正文由卡片下“易错点”块承载
                sec_inner.append(f'<div class="mm-pt"><b>{label}：</b></div>')
            sec_inner.append(mm_eg_html_list(egs))
        sec_body = ''.join(sec_inner)
        out.append(f'<div class="mm-sec"><div class="mm-sec-h">{heading}{note_html}</div>{sec_body}</div>')
    return ''.join(out)

def pitfall_html(pits):
    """易错点单独一块放卡片下方。pits 为抽出的易错句列表（原文）。"""
    if not pits:
        return ''
    seen, uniq = set(), []
    for p in pits:
        k = p.strip()
        if k and k not in seen:
            seen.add(k)
            uniq.append(k)
    if not uniq:
        return ''
    return ('<div class="pitfall"><b>⚠ 易错点</b>' +
            ''.join(f'<div>{mark_warn(p)}</div>' for p in uniq) + '</div>')

# ---------- card builders ----------

def zg_card(x, ch):
    cid = 'zg-' + str(x['id']).replace('.', '-')
    st = int(x.get('stars') or 0)
    freq = zg_freq(st)
    typ = x.get('type') or '问答'
    title = esc(x.get('title') or '')
    ans = x.get('answer') or ''
    src = f"主观题背诵 #{x['id']} · 书页 p.{x.get('book_page') or '?'}"
    pits = []
    mm = MINDMAP.get(str(x['id']))
    body_html = mindmap_answer_html(mm, pits) if mm else answer_html(ans, pits)
    return (f'<article class="card" id="{cid}" data-ch="{esc(ch)}" data-type="问答题" '
            f'data-freq="{freq}" data-stars="{st}">'
            f'<div class="card-head"><span class="tag t-qa">{esc(typ)}</span>'
            f'<span class="star s{min(st,3) if st else 1}">{stars(st)}</span>'
            f'<span class="freq f-{freq}">{freq}</span>'
            f'<button type="button" class="quiz-one" onclick="toggleQuizOne(this,event)">自测</button></div>'
            f'<h4>{title}</h4>'
            f'<div class="body">{body_html}</div>{pitfall_html(pits)}'
            f'<div class="foot"><span class="src">{esc(src)}</span>'
            f'<label class="check"><input type="checkbox" data-id="{cid}" onchange="toggleDone(this)"> 背会了</label></div>'
            f'</article>')

def tk_card(x, ch):
    cid = x['id']
    typ = x.get('type') or '填空'
    freq = x.get('frequency') or '低频'
    if typ in ('填空', '选择改填空', '选择题'):
        sec, tlabel = '客观题', '客观'
    elif typ == '名词解释':
        sec, tlabel = '问答题', '名词解释'
    else:
        sec, tlabel = '问答题', typ
    if cid == 'TK-1031':
        sec, tlabel = '判断题', '判断'  # 填空资料中混入的唯一判断表述，归入判断题分区
    kp = esc(x.get('knowledge_point') or '')
    q = esc(x.get('question') or '')
    ans = (x.get('answer') or '').strip()
    pits = []
    if sec == '客观题':
        ans_body, ans_egs, ans_pits = split_point_extras(ans)
        if not ans_body.strip() and not ans_egs:
            ans_body, ans_egs, ans_pits = ans, [], []
        pits.extend(ans_pits)
        ans_html = ('<div class="ans"><b>答案：</b>' + mark_warn(ans_body) + eg_html_list(ans_egs) + '</div>') if ans else \
                   '<div class="ans"><b>答案：</b><b class="warn">原资料未标出答案</b></div>'
        body = f'<div class="body"><p>{q}</p>{ans_html}</div>'
    else:
        mm = MINDMAP.get(cid)
        if mm:
            body_inner = mindmap_answer_html(mm, pits)
        elif ans:
            body_inner = answer_html(ans, pits)
        else:
            body_inner = ('<div class="ans"><b>答案：</b><b class="warn">原资料未标出答案</b></div>')
        body = f'<div class="body"><p>{q}</p>{body_inner}</div>'
    sub = TK_SUB.get(x.get('chapter'), '')
    sub_html = f'<span class="sub">{esc(sub)}</span>' if sub else ''
    dup = '（与同章他题重复，原文保留）' if '重复' in q else ''
    src = f"填空资料 · {esc(x.get('source_file') or '')} p.{x.get('page') or '?'} · {cid}"
    return (f'<article class="card" id="{cid}" data-ch="{esc(ch)}" data-type="{sec}" '
            f'data-freq="{freq}" data-kp="{kp}">'
            f'<div class="card-head"><span class="tag t-obj">{esc(tlabel)}</span>{sub_html}'
            f'<span class="freq f-{freq}">{esc(freq)}</span>'
            f'<button type="button" class="quiz-one" onclick="toggleQuizOne(this,event)">自测</button></div>'
            f'<h4>{q}</h4>'
            f'<div class="kp">考点：{kp}{esc(dup)}</div>'
            f'{body}{pitfall_html(pits)}'
            f'<div class="foot"><span class="src">{src}</span>'
            f'<label class="check"><input type="checkbox" data-id="{cid}" onchange="toggleDone(this)"> 背会了</label></div>'
            f'</article>')

# ---------- 18考点速记（华图《考前30分》），嵌进对应章节 ----------
K18 = [{'id': 't1', 'title': '考点一 · 骨骼肌特性及收缩的形式', 'stars': 2, 'body': '物理特性：伸展性、弹性、粘滞性。粘滞性与温度有关——体温升高，粘滞性下降；体温低时，粘滞性升高。\n生理特性：兴奋性、收缩性、传导性。\n按长度变化分：缩短收缩、等长收缩、拉长收缩。\n按收缩形式分四种：\n（1）向心收缩：张力大于阻力，起止点互相靠近，肌肉缩短。如仰卧起坐起身时腹直肌、持哑铃臂前屈时肱二头肌。\n（2）离心收缩：张力小于外力，起止点互相远离，肌肉拉长。如仰卧起坐躺下时腹直肌、持哑铃臂前屈再复原时肱二头肌。\n（3）等长收缩：张力等于外力，肌肉收缩但长度不变。如蹲马步、悬垂、手倒立等静止动作。\n（4）超等长收缩：肌肉先做离心式拉长，继而做向心式收缩的复合形式。如跳深练习时股四头肌。', 'warn': '', 'mnem': '口诀：向心缩短张力大，离心拉长张力小，等长长度不变，超等长先拉后缩。'}, {'id': 't2', 'title': '考点二 · 工作状态与机体吸氧量、需氧量', 'stars': 3, 'body': '需氧量：机体为维持某种生理活动所需要的氧量。\n摄氧量：单位时间内机体能够摄取并利用的氧量。\n真稳定状态：机体吸氧量和需氧量保持平衡。\n假稳定状态：吸氧量已达到并稳定在最大吸氧量水平，但仍小于需氧量。\n最大摄氧量：人体在进行有大量肌肉群参加的长时间剧烈运动中，当心肺功能和肌肉利用氧的能力达到人体极限水平时，单位时间内（通常以每分钟为计算单位）所能摄取的氧量，也称最大耗氧量。它反映了机体吸入氧、运输氧和利用氧的能力，是评定人体有氧工作能力的重要指标之一。\n影响最大摄氧量的因素：心脏的泵血功能（中央机制）+ 肌肉利用氧的能力（外周机制）。\n乳酸阈：血乳酸出现急剧增加的那一点，所对应的运动强度即乳酸阈强度。它反映机体的代谢方式由有氧代谢为主过渡到无氧代谢为主的临界点或转折点。', 'warn': '', 'mnem': '易混：真稳定=吸氧=需氧；假稳定=吸氧已达最大、仍小于需氧。'}, {'id': 't3', 'title': '考点三 · 脑干对躯体运动的反射', 'stars': 1, 'body': '1. 状态反射：头部空间位置改变时，反射性地引起四肢肌张力重新调整。如弯道跑步时身体向左侧倾斜，躯干右侧肌张力增加，以保持身体姿势。\n2. 翻正反射：当人和动物处于不正常体位时，通过一系列动作将体位恢复常态。如体操运动员的空翻转体、跳水运动中转体、人从体操器械掉下来时用手撑地。\n3. 旋转运动反射：人体在进行主动或被动旋转运动时，为了恢复正常体位而产生肌张力重新调配、恢复常态的现象。如体操后手翻、空翻及跳马、篮球转体过人等动作，都要先转头以带动身体使动作迅速协调完成。\n4. 直线运动反射：人体在主动或被动地进行直线加、减速运动时，发生肌张力重新调配、恢复常态的现象。', 'warn': '', 'mnem': '关键词：状态看头位，翻正恢复常态，旋转先转头。'}, {'id': 't4', 'title': '考点四 · 三大供能系统', 'stars': 3, 'body': '1. 磷酸原系统（ATP-CP）：供能在 6–8 秒时达到最大值，一般在 10 秒内耗尽。如举重、投掷项目、100 米跑。\n2. 酵解能系统（糖酵解/乳酸能）：供能在 30 秒–2 分钟左右时为供能高峰值。如 200 米跑、400 米跑、100 米游泳、1 分钟跳绳。\n3. 氧化能系统（有氧氧化）：维持运动的时间较长（糖类可达 1.5–2 小时，脂肪更长时间），是长时间运动的主要能源。', 'warn': '', 'mnem': '口诀：磷酸原 10 秒内，酵解 2 分钟，有氧管长跑。'}, {'id': 't5', 'title': '考点五 · 组织损伤', 'stars': 3, 'body': '1. 闭合性软组织损伤：局部皮肤或黏膜完整，无裂口与外界相通，损伤时的出血积聚在组织内，体育运动中最为常见。常见：挫伤、肌肉肌腱拉伤、关节韧带扭伤、滑囊炎、肌腱腱鞘炎等。\n处理三期：\n（1）早期（损伤发生在 24–48 小时以内）：制动、止血、防肿、镇痛及减轻炎症。方法：冷敷、加压包扎并抬高伤肢；外敷新药常可达到消肿、止痛和减轻炎症的效果。\n（2）中期（损伤发生在 24–48 小时以后）：改善局部的血液和淋巴循环，促进组织的新陈代谢，加速淤血和渗出液的吸收及坏死组织的清除，促进再生恢复，防止粘连形成。方法：理疗（热疗）、按摩、针灸、痛点药物注射、外贴或外敷活血、化瘀、生新的中草药。\n（3）晚期：恢复和增强肌肉、关节的功能。方法：以按摩、理疗和功能锻炼为主，配合支持带固定及中草药熏洗等，对有瘢痕和粘连应设法软化或分离。\n2. 开放性软组织损伤：受伤部位皮肤或黏膜破裂，伤口与外界相通，常有组织液渗出或血液自创口流出。常见：擦伤、切割伤、刺伤和撕裂伤。处理原则：及时止血和处理创口、预防感染。先止血然后再处理伤口（清洗、消毒、缝合、包扎、消炎）。', 'warn': '', 'mnem': '易混：早期冷敷加压抬高，24–48 小时后才热敷。'}, {'id': 't6', 'title': '考点六 · 绷带包扎法', 'stars': 1, 'body': '1. 环形包扎法：适用于头额部、手腕和小腿下部等粗细均匀的部位。\n2. 螺旋形包扎法：用于包扎肢体粗细相差不多的部位，如上臂、大腿下段和手指等处。\n3. 转折形包扎法：用于包扎前臂、大腿和小腿粗细相差较大的部位。\n4. “8”字形包扎法：多用于包扎肘、膝、踝等关节处。', 'warn': '', 'mnem': '口诀：环形粗细匀，螺旋差不大，转折差较大，8 字包关节。'}, {'id': 't7', 'title': '考点七 · 常见运动损伤的试验检查', 'stars': 1, 'body': '1. 肩关节损伤的检查方法：（1）杜格氏（Dugas）症（搭肩试验）（2）痛弧试验（3）反弓试验（4）肩关节内旋试验（5）肱二头肌抗阻力收缩试验。\n2. 肘关节损伤的检查方法：（1）米拉氏试验（2）前臂外展试验（3）抗阻屈腕试验（4）肘后三角（5）抗阻伸腕试验。\n3. 腕关节损伤的检查方法：（1）芬氏征（2）屈腕试验（3）腕软骨盘挤压试验（4）拇指轴心挤压试验（5）掌骨头叩击试验（6）指间关节侧搬试验。\n4. 膝关节损伤的检查方法：（1）麦氏试验（2）抽屉试验（3）髌骨研磨试验（4）膝关节侧搬离试验（5）单足半蹲试验（6）髌骨软骨摩擦试验。', 'warn': '', 'mnem': '只记名字和对应关节即可，选择题常考配对。'}, {'id': 't8', 'title': '考点八 · 运动技能形成规律', 'stars': 3, 'body': '运动技能形成分三个阶段：\n1. 认知定向阶段（泛化）：对动作有初步认知，动作不协调、多余动作多。\n2. 动作的连结阶段（分化）：动作逐渐准确、协调，多余动作减少。\n3. 协调完善阶段（自动化/巩固自动化）：动作熟练、自动化，轻松自如。', 'warn': '', 'mnem': '口诀：泛化—分化—自动化。'}, {'id': 't9', 'title': '考点九 · 体育教学方法', 'stars': 3, 'body': '1. 以语言传递信息为主的教学方法：讲解法、问答法、讨论法。\n2. 以直接感知为主的教学方法：示范法、演示法、保护与帮助法。\n3. 以身体练习为主的教学方法：分解练习法、完整练习法、循环练习法、重复练习法、变换练习法（更换练习法）、领会教学法。\n4. 以情景和竞赛活动为主的教学方法：游戏法、比赛法、情景教学法。\n5. 以探究活动为主的体育教学方法：发现法、问题探究法、小群体教学法。', 'warn': '', 'mnem': '分类口诀：语言、感知、身体练、情景竞赛、探究。'}, {'id': 't10', 'title': '考点十 · 体育课', 'stars': 3, 'body': '1. 体育课的类型：主要是根据课的教学目标、教材性质和学生的特点等因素所划分的课的不同种类。学校体育课从内容性质上分，通常分为体育与健康理论课和体育与健康实践课两大类。体育与健康实践课一般包括 4 种类型：新授课、复习课、综合课和考核课。\n2. 体育课的负荷：包括运动负荷和心理负荷。运动负荷，又称生理负荷，是指人做练习时所承受的生理负荷。运动负荷包括运动量和运动强度两个方面。\n3. 衡量一节课生理负荷的平均心率标准：小学生 120–130 次/分钟，初中生 120–140 次/分钟，高中女生 120–140 次/分钟，高中男生 130–150 次/分钟。\n4. 调节体育课运动负荷的方法：（1）改变练习内容；（2）改变运动的某些基本要素；（3）改变练习的重复次数，延长或缩短练习的时间和练习的间隔时间，即改变练习的密度；（4）改变练习的顺序和组合，安排合理休息时间；（5）改变练习的条件；（6）改变课的组织教法。', 'warn': '', 'mnem': '必背数字：小 120–130，初 120–140，高女 120–140，高男 130–150。'}, {'id': 't11', 'title': '考点十一 · 体育课堂教学评价', 'stars': 2, 'body': '1. 体育课堂教学评价的功能：诊断功能、激励功能、反馈功能、导向功能。\n2. 体育教学评价的四个基本构成因素：（1）体育教学评价的目的——为什么评价；（2）体育教学评价主体——谁来进行评价；（3）体育教学评价的内容——评价什么；（4）体育教学评价的技术与手段（方法）——怎么评价。', 'warn': '', 'mnem': '口诀：功能诊激反导向，构成目的主体内容方法。'}, {'id': 't12', 'title': '考点十二 · 义务教育体育与健康课程基本理念', 'stars': 2, 'body': '1. 坚持“健康第一”的指导思想，促进学生健康成长；\n2. 激发运动兴趣，培养学生终身体育的意识；\n3. 以学生发展为中心，重视学生的主体地位；\n4. 关注个体差异与不同需求，确保每一个学生受益。', 'warn': '⚠️ 这份是 2020 年资料、按旧版课标写的。2022 年版《义务教育体育与健康课程标准》已更新表述，背这条时以 2022 版课标为准，别照旧版背。', 'mnem': '口诀：健康第一、激发兴趣、学生中心、关注差异。'}, {'id': 't13', 'title': '考点十三 · 高中体育与健康课程基本理念', 'stars': 2, 'body': '1. 落实“立德树人”根本任务和“健康第一”指导思想，促进学生健康与全面发展；\n2. 尊重学生的学习需求，培养学生对运动的喜爱；\n3. 改革课程内容与教学方式，提高学生的综合能力和优良品格；\n4. 注重学生运动专长的培养，奠定学生终身体育的基础；\n5. 建立多元学习评价体系，激励学生更好地学习和发展。', 'warn': '', 'mnem': '与义务教育版对比记：高中多了“运动专长”和“多元评价”。'}, {'id': 't14', 'title': '考点十四 · 田径类', 'stars': 3, 'body': '1. 跨栏跑栏间跑技术特点：重心高、频率快、节奏强，栏间三步步长的比例是小、大、中。\n2. 背越式跳高和跨越式跳高都是用远离横杆的脚起跳。跨越式跳高是直线助跑，背越式跳高是直线+弧线助跑（八步丈量法也称 5、6、7）。\n3. 三级跳远：第一跳为单足跳，第二跳为跨步跳，第三跳为跳跃，即前两跳为同一条腿跳跃，最后一跳用另一条腿进行跳跃。\n补充数据（教招常考）：跳跃成绩看腾起初速度和腾起角度；跑速看步频和步长；投掷看出手速度和出手角度；高度项目成绩相等，先比试跳次数，再比失败次数。', 'warn': '', 'mnem': '口诀：栏间小大中，三级跳单—跨—跳，跳高都用远离脚。'}, {'id': 't15', 'title': '考点十五 · 球类', 'stars': 3, 'body': '1. 排球正面双手垫球：击球部位应以两手臂腕关节以上 10 厘米左右、桡骨内侧合成的平面上垫击为佳，击球点保持在腹前约一臂距离。\n2. 排球正面传球：击球点约在额前上方一球左右为宜。\n3. 比赛场次与轮次计算：\n（1）单循环比赛的场次计算公式为 N×(N-1)/2，N 为参赛队伍数；轮次计算方法：奇不变、偶减一（奇偶数指参赛队伍数）。\n（2）单淘汰比赛场数计算方法：N-1，N 为参赛队伍数；比赛轮数计算方法：如果参加的队数是 2 的乘方数，则比赛轮数是以 2 为底的幂的指数；如果参赛的队数不是 2 的乘方数，则轮数是较大的一个以 2 为底的幂的指数。\n4. 篮球原地单手肩上投篮：出手的瞬间，应当用食指和中指用力拨球，使球产生向后的旋转。\n5. 行进间单手肩上低手投篮又称“三步上篮”，是在行进间接球或运球后做近距离投篮时所采用的一种方法。“三步”的动作特点是一大、二小、三高。\n6. 快攻的发动时机：抢篮板球后发动快攻的比例最高，抢断球后发动快攻的成功率最高。\n补充数据（教招常考）：排球场 18×9 米，男网高 2.43 米、女网 2.24 米，五局三胜、每球得分制；篮球 3 秒、5 秒、8 秒、24 秒违例，篮筐高 3.05 米；足球场 105×68 米（世界杯），球门 7.32×2.44 米，罚球点 11 米。', 'warn': '', 'mnem': '易混：快攻比例最高是抢篮板，成功率最高是抢断球。'}, {'id': 't16', 'title': '考点十六 · 武术', 'stars': 2, 'body': '1. 武术基本手型：拳、掌、勾。\n2. 武术基本步型：弓步、马步、仆步、虚步、歇步。\n3. 武术基本手法：冲拳、架拳、推掌等。\n4. 武术基本腿法：上踢腿、侧踢腿、外摆腿、里合腿、弹腿、侧踹腿、后扫腿等。\n5. 四击：踢、打、摔、拿四种武术技法。\n6. 太极拳：结合阴阳五行变化、中医经络学、古代的引导术和吐纳术形成的一种内外兼修、柔和、缓慢、轻灵、刚柔相济的拳术。太极拳运动特点：体松心静、缓慢柔和、动作呼吸和意念配合。', 'warn': '', 'mnem': '口诀：手型拳掌勾，步型弓马仆虚歇，四击踢打摔拿。'}, {'id': 't17', 'title': '考点十七 · 体操类', 'stars': 1, 'body': '1. 口令：在行进间下达口令时，除“向左转—走”和“由一列横队变二列横队”时动令落于左脚外，其余动令均落于右脚。\n2. 队列队形的基本术语：\n（1）队形：学生共同做动作时，按教材规定所排成的队伍的形式叫队形。\n（2）列：学生左右并列成一排叫列。\n（3）路：学生前后重叠成一行叫路。\n（4）间隔：指学生单个的或成队的彼此之间左右相隔的间隙。\n（5）距离：指学生（包括成队的）彼此之间前后相距的间隙。\n（6）基准学生：指集体做动作时，按教师所指定的作为目标的学生。\n3. 队形变化（原地与行进间）：\n（1）一列横队变二列横队：原地口令“成二列横队——走!”，双数学生左脚向后退一步，右脚向右跨一步站到单数学生身后，左脚向右脚靠拢；行进间动令落于左脚，单数学生继续前进，双数学生原地踏脚两步，第三步进到单数学生身后继续前进。\n（2）二列横队变一列横队：先拉开一步间隔，口令“成一列横队——走!”，双数学生左脚向左跨一步，右脚向前跨一步站到单数学生左方，左脚向右脚靠拢；行进间动令落于右脚，单数学生原地踏步两步，双数学生进到单数学生左边继续行进。\n（3）一路纵队变二路纵队：口令“成二路纵队齐步——走!”，双数学生右脚向右跨一步，左脚到单数学生右方，右脚向左脚靠拢。\n（4）一列横队变一路纵队：口令“成一路纵队齐步——走!”，右翼基准学生照直前进，其余学生向右转，依次进到基准学生原来的位置后转向新方向跟进。\n（5）横队与纵队互换：停止间按向右（左）转，行进间按向右（左）转走。', 'warn': '', 'mnem': '易混：列是左右并列，路是前后重叠；间隔是左右，距离是前后。行进间变二列动令落左脚、变一列落右脚。'}, {'id': 't18', 'title': '考点十八 · 奥运相关知识', 'stars': 2, 'body': '1. 1896 年，法国人皮埃尔·德·顾拜旦创立了第 1 届现代奥林匹克运动会，并确立了田径为奥运会的第一运动。顾拜旦被誉为现代奥林匹克之父，著有《体育颂》一书。\n2. 奥运格言（口号）是“更快、更高、更强”，支撑和造就“更快、更高、更强”的是“自信、自强、自尊”。\n3. 《奥林匹克宪章》赋予奥林匹克精神的内容是“相互理解、友谊长久、团结一致和公平竞争”。\n4. 奥运会的宗旨：和平、友谊、进步。\n5. 奥运五环的颜色从左到右的分布是：蓝、黄、黑、绿、红。', 'warn': '⚠️ 勘误：这份 2020 年资料写的是旧格言。2021 年 7 月国际奥委会已将奥运格言改为“更快、更高、更强——更团结”（Faster, Higher, Stronger – Together），考试按新格言答。', 'mnem': '口诀：1896 顾拜旦，五环蓝黄黑绿红，宗旨和平友谊进步。'}]
K18_CH = {'t1': '运动解剖学', 't2': '运动生理学', 't3': '运动生理学', 't4': '运动生理学', 't5': '体育保健学', 't6': '体育保健学', 't7': '体育保健学', 't8': '体育心理学', 't9': '体育教学论', 't10': '体育教学论', 't11': '体育教学论', 't12': '义务教育阶段课程标准（2022版）', 't13': '普通高中阶段课程标准（2017版2020年修订）', 't14': '田径运动', 't15': '篮球运动', 't16': '武术运动', 't17': '体操类运动', 't18': '奥林匹克与其他运动会'}
K18_BY_CH = {}
for _x in K18:
    K18_BY_CH.setdefault(K18_CH[_x["id"]], []).append(_x)

# (科目, 子章节) -> {'zg':[], 'tk_obj':[], 'tk_qa':[], 'tk_jdg':[], 'k18':[], 'pd':[]}
K18_BY_ID = {x['id']: x for x in K18}
CARDS_BY_SUB = {}
for _ch, _sub in SUB.items():
    for _sc in _sub['subchapters']:
        _key = (_ch, _sc['name'])
        _g = {'zg': [], 'tk_obj': [], 'tk_qa': [], 'tk_jdg': [], 'k18': [], 'pd': []}
        for _cid in _sc['ids']:
            if _cid.startswith('zg-'):
                _g['zg'].append(ZG_BY_ID[_cid])
            elif _cid.startswith('TK-'):
                _x = TK_BY_ID[_cid]
                if _cid == 'TK-1031':
                    _g['tk_jdg'].append(_x)
                elif _x.get('type') in ('填空', '选择改填空', '选择题'):
                    _g['tk_obj'].append(_x)
                else:
                    _g['tk_qa'].append(_x)
            elif _cid.startswith('t'):
                _g['k18'].append(K18_BY_ID[_cid])
        CARDS_BY_SUB[_key] = _g
for _pd in PD:
    CARDS_BY_SUB.setdefault((_pd['subject'], _pd['subchapter']), {'zg': [], 'tk_obj': [], 'tk_qa': [], 'tk_jdg': [], 'k18': [], 'pd': []})['pd'].append(_pd)

def k18_card(x, ch):
    cid = x["id"]
    st = int(x["stars"])
    freq = "高频" if st == 3 else ("中频" if st == 2 else "低频")
    title = esc(x["title"])
    # 口诀里以“易混：”开头的 4 条单独成“易错点”块放卡片下方，其余口诀保留原位；
    # 正文里的易错句（切忌/切勿/易混/误区）也收进同一块
    pits = []
    body_html = answer_html(x["body"], pits)
    mn = x.get("mnem") or ""
    if mn.startswith('易混：'):
        pits.insert(0, mn)
        mnem = ''
    else:
        mnem = f'<div class="kp">{esc(mn)}</div>' if mn else ""
    warn = f'<div class="warn-box">{esc(x["warn"])}</div>' if x.get("warn") else ""
    src18 = f"华图《考前30分》{x['title']} · " + "★" * st
    return (f'<article class="card k18" id="{cid}" data-ch="{esc(ch)}" data-type="考点速记" '
            f'data-freq="{freq}" data-stars="{st}">'
            f'<div class="card-head"><span class="tag t-k18">18考点</span>'
            f'<span class="star s{st}">{"★" * st}</span>'
            f'<span class="freq f-{freq}">{freq}</span>'
            f'<button type="button" class="quiz-one" onclick="toggleQuizOne(this,event)">自测</button></div>'
            f'<h4>{title}</h4>'
            f'<div class="body">{body_html}</div>'
            f'{warn}{mnem}{pitfall_html(pits)}'
            f'<div class="foot"><span class="src">{esc(src18)}</span>'
            f'<label class="check"><input type="checkbox" data-id="{cid}" onchange="toggleDone(this)"> 背会了</label></div>'
            f'</article>')

# ---------- 改编判断题（由客观题改编，标明来源；原始资料中本无判断题） ----------
def pd_card(x, ch):
    cid = x['id']
    src = x.get('source') or ''
    # 频率继承改编来源的卡片
    freq = '中频'
    if src.startswith('zg-') and src in ZG_BY_ID:
        freq = zg_freq(int(ZG_BY_ID[src].get('stars') or 0))
    elif src.startswith('TK-') and src in TK_BY_ID:
        freq = TK_BY_ID[src].get('frequency') or '中频'
    ans = bool(x.get('answer'))
    ans_txt = '√ 正确' if ans else '× 错误'
    ans_cls = 'pd-true' if ans else 'pd-false'
    stmt = esc(x.get('statement') or '')
    expl = x.get('explanation') or ''
    pits = []
    expl_body, expl_egs, expl_pits = split_point_extras(expl)
    if not expl_body.strip() and not expl_egs:
        expl_body, expl_egs, expl_pits = expl, [], []
    pits.extend(expl_pits)
    wf = x.get('wrong_from') or ''
    wf_html = f'<div class="kp">错误值取自同一章节的 {esc(wf)}</div>' if wf else ''
    return (f'<article class="card pd" id="{cid}" data-ch="{esc(ch)}" data-type="判断题" '
            f'data-freq="{freq}">'
            f'<div class="card-head"><span class="tag t-jdg">判断·改编</span>'
            f'<span class="freq f-{freq}">{freq}</span>'
            f'<button type="button" class="quiz-one" onclick="toggleQuizOne(this,event)">自测</button></div>'
            f'<h4>{stmt}</h4>'
            f'<div class="body"><p><span class="{ans_cls}">{ans_txt}</span></p>'
            f'<div class="ans"><b>解析：</b>{mark_warn(expl_body)}{eg_html_list(expl_egs)}</div></div>'
            f'{wf_html}{pitfall_html(pits)}'
            f'<div class="foot"><span class="src">改编自 {esc(src)} · 原始资料中无判断题</span>'
            f'<label class="check"><input type="checkbox" data-id="{cid}" onchange="toggleDone(this)"> 背会了</label></div>'
            f'</article>')

# ---------- chapter sections ----------

def mindmap_html(ch, idx):
    """教基式树形导图：科目 → 子章节 → 重点节点，点节点跳到对应卡片/章节"""
    branches = []
    for n, sc in enumerate(SUB[ch]['subchapters'], 1):
        g = CARDS_BY_SUB.get((ch, sc['name']), {'zg': [], 'tk_obj': [], 'tk_qa': [], 'tk_jdg': [], 'k18': [], 'pd': []})
        cnt = len(sc['ids'])
        leaves = []
        # 主观题标题（星级越高越靠前，高频加亮）
        for x in sorted(g['zg'], key=lambda z: -(int(z.get('stars') or 0)))[:6]:
            cid = 'zg-' + str(x['id']).replace('.', '-')
            st = int(x.get('stars') or 0)
            hl = ' hl' if st >= 4 else ''
            leaves.append(f'<li><a class="leaf{hl}" href="#{cid}">{esc(x.get("title") or "")} <span class="mini">{stars(st)}</span></a></li>')
        # 填空高频知识点（高频优先，取前 6 个，链到本子章节第一张含该知识点的卡）
        tk_all = g['tk_obj'] + g['tk_qa']
        kps = collections.Counter((x.get('knowledge_point') or '') for x in tk_all if x.get('knowledge_point'))
        def kp_key(k):
            f = [x.get('frequency') for x in tk_all if (x.get('knowledge_point') or '') == k]
            return 0 if '高频' in f else (1 if '中频' in f else 2)
        for k in sorted(kps, key=lambda k: (kp_key(k), -kps[k]))[:6]:
            tgt = next((x['id'] for x in tk_all if (x.get('knowledge_point') or '') == k), '')
            hl = ' hl' if kp_key(k) == 0 else ''
            leaves.append(f'<li><a class="leaf{hl}" href="#{tgt}">{esc(k)} <span class="mini">（{kps[k]}题）</span></a></li>')
        leaves_html = ''.join(leaves) or '<li class="leaf">本节无重点节点</li>'
        branches.append(f'<li><a class="branch" href="#ch{idx}-sc{n}">{esc(sc["name"])} <span class="mini">{cnt}题</span></a><ul>{leaves_html}</ul></li>')
    return (f'<details class="mindmap" open data-mm><summary>章节思维导图（点节点看卡片，★高亮为高频重点；双指捏合可放大，全屏看）</summary>'
            f'<div class="mm-view"><div class="mm-zoom"><ul class="tree">{"".join(branches)}</ul></div></div>'
            f'<button type="button" class="mm-fs-x" aria-label="退出全屏">✕</button></details>')

def chapter_html(part, ch, idx):
    zg_list = zg_by_ch.get(ch, [])
    tk_list = tk_by_ch.get(ch, [])
    total = len(zg_list) + len(tk_list)
    hf = sum(1 for x in tk_list if x.get('frequency') == '高频') + \
         sum(1 for x in zg_list if int(x.get('stars') or 0) >= 4)
    n_pd = sum(len(CARDS_BY_SUB.get((ch, sc['name']), {}).get('pd', [])) for sc in SUB[ch]['subchapters'])
    sec = [f'<section class="chapter" id="ch{idx}" data-ch="{esc(ch)}">',
           f'<h2 class="grp">{esc(ch)} <span class="cnt">{total}题 · 高频{ hf } · 主观{len(zg_list)} · 填空{len(tk_list)} · 改编判断{n_pd}道</span></h2>']
    if ch == '运动解剖学':
        sec.append('<div class="note3d">三维肌肉骨骼交互图（示意模型，位置与比例为教学示意，起止点文字以教材为准）：'
                   '<iframe src="muscle-3d.html" title="人体肌肉骨骼三维交互图" loading="lazy"></iframe>'
                   '<p><a href="muscle-3d.html" target="_blank">在新页面打开三维图 →</a></p></div>')
        sec.append('<div class="note3d">完整人体图谱（2,234 个部件 · 15 个系统，已汉化；点任意结构看中文名，考试重点肌肉附起点、止点与功能）：<iframe src="/atlas/" title="完整人体图谱" loading="lazy" style="height:680px"></iframe><p><a href="/atlas/" target="_blank">在新页面打开完整图谱 →</a></p></div>')
    elif ch in ('运动生理学', '体育保健学', '田径运动', '体操类运动'):
        sec.append('<p class="note3d-link">本章涉及肌肉内容，可打开 <a href="muscle-3d.html" target="_blank">三维肌肉骨骼交互图 →</a> 对照查看。'
                   '（示意模型，起止点文字以教材为准）</p>')
    sec.append(mindmap_html(ch, idx))
    for n, sc in enumerate(SUB[ch]['subchapters'], 1):
        g = CARDS_BY_SUB.get((ch, sc['name']), {'zg': [], 'tk_obj': [], 'tk_qa': [], 'tk_jdg': [], 'k18': [], 'pd': []})
        cnt = len(sc['ids'])
        sec.append(f'<div class="subchapter" id="ch{idx}-sc{n}" data-ch="{esc(ch)}" data-sub="{esc(sc["name"])}">')
        sec.append(f'<h3 class="sub-h">{esc(sc["name"])} <span class="cnt">{cnt}题</span></h3>')
        # 18考点速记（嵌在本子章节）
        if g['k18']:
            sec.append(f'<h4 class="sec-h">18考点速记 <span class="cnt">{len(g["k18"])}张 · 华图《考前30分》</span></h4>')
            sec.append('<div class="cards">' + ''.join(k18_card(x, ch) for x in g['k18']) + '</div>')
        # 客观题
        sec.append(f'<h4 class="sec-h">客观题 <span class="cnt">{len(g["tk_obj"])}题</span></h4>')
        if g['tk_obj']:
            sec.append('<div class="cards">' + ''.join(tk_card(x, ch) for x in g['tk_obj']) + '</div>')
        else:
            sec.append('<p class="empty">本节填空资料中无客观题。</p>')
        # 判断题：改编判断题 + 填空资料中混入的原题 TK-1031
        jdg_n = len(g['pd']) + len(g['tk_jdg'])
        sec.append(f'<h4 class="sec-h">判断题 <span class="cnt">{jdg_n}道</span></h4>')
        if jdg_n:
            if g['tk_jdg']:
                sec.append('<p class="empty">以下1题是填空资料中混入的判断表述（原题 TK-1031）；其余为由客观题改编的判断题，每道已标明来源：</p>')
            sec.append('<div class="cards">' + ''.join(tk_card(x, ch) for x in g['tk_jdg']) + ''.join(pd_card(x, ch) for x in g['pd']) + '</div>')
        else:
            sec.append('<p class="empty">原始资料中无判断题，本节判断题分区为空——未编造题目充数。</p>')
        # 问答题
        qa_total = len(g['zg']) + len(g['tk_qa'])
        sec.append(f'<h4 class="sec-h">问答题 <span class="cnt">{qa_total}题</span></h4>')
        cards = ''.join(zg_card(x, ch) for x in g['zg']) + ''.join(tk_card(x, ch) for x in g['tk_qa'])
        sec.append('<div class="cards">' + cards + '</div>' if cards else '<p class="empty">本节无问答题。</p>')
        sec.append('</div>')
    sec.append('</section>')
    return ''.join(sec)

# ---------- 左侧目录栏（与教基页 v17.5 同款：总览 + 3 部分 / 21 科目 / 116 子章节） ----------
def nav_html(nav_parts):
    out = ['<nav id="toc" aria-label="章节目录">',
           '<div class="toc-head"><span>目录</span><button class="toc-x" id="tocCollapse" title="收起目录">«</button></div>',
           '<div class="toc-search"><input type="search" id="navQ" placeholder="搜章节 / 搜具体题，如：三大供能系统"></div>',
           '<div class="toc-tools"><button id="tocExpandAll">全部展开</button><button id="tocCollapseAll">全部收起</button></div>',
           '<div id="navResults" class="toc-results" hidden></div>',
           '<div class="toc-list" id="tocList">',
           '<a class="toc-overview" href="#top" data-toc="top">总览</a>']
    for p in nav_parts:
        out.append(f'<details class="toc-part" open><summary>{esc(p["part"])}</summary>')
        for s in p['subjects']:
            hot = '<span class="toc-hot" title="重点章节">★</span>' if s.get('hot') else ''
            out.append(f'<details class="toc-sub"><summary><a href="#ch{s["idx"]}" data-toc="ch{s["idx"]}"><span class="t">{esc(s["name"])}</span>{hot}</a><span class="n">{s["count"]}题</span></summary><ul>')
            for sc in s['subs']:
                out.append(f'<li><a href="#{sc["id"]}" data-toc="{sc["id"]}"><span>{esc(sc["name"])}</span><span class="n">{sc["count"]}题</span></a></li>')
            out.append('</ul></details>')
        out.append('</details>')
    out.append('</div></nav>')
    return ''.join(out)

# ---------- page template ----------

CSS = """
:root{--bg:#f4f6fb;--card:#fff;--ink:#1f2937;--mut:#6b7280;--line:#e5e7eb;--red:#dc2626;--blue:#2563eb;--green:#16a34a}
body.dark{--bg:#111827;--card:#1f2937;--ink:#f3f4f6;--mut:#9ca3af;--line:#374151}
*{box-sizing:border-box;margin:0;padding:0}
body{font-family:-apple-system,"PingFang SC","Microsoft YaHei",sans-serif;background:var(--bg);color:var(--ink);padding:16px;max-width:960px;margin:0 auto;line-height:1.7}
a{color:var(--blue)}
header{text-align:center;padding:8px 0 4px}
header h1{font-size:22px}
header p{color:var(--mut);font-size:13px;margin-top:4px}
.nav{font-size:14px;margin-top:8px}
.nav a{margin:0 8px}
.toolbar{display:flex;gap:8px;flex-wrap:wrap;margin:14px 0}
.toolbar input{flex:1;min-width:160px;padding:9px 12px;border:1px solid var(--line);border-radius:999px;background:var(--card);color:var(--ink);font-size:14px}
.btn{padding:9px 14px;border:1px solid var(--line);border-radius:999px;background:var(--card);color:var(--ink);font-size:13px;cursor:pointer}
.btn.on{background:var(--ink);color:var(--bg);border-color:var(--ink)}
.progress{height:10px;background:var(--line);border-radius:999px;overflow:hidden;margin:6px 0 2px}
.progress i{display:block;height:100%;background:linear-gradient(90deg,#22c55e,#16a34a);width:0%}
.progtext{font-size:13px;color:var(--mut);text-align:right}
.chips{display:flex;gap:6px;flex-wrap:wrap;margin:12px 0}
.chips a{font-size:12px;padding:5px 10px;border:1px solid var(--line);border-radius:999px;background:var(--card);color:var(--ink);text-decoration:none}
h2.grp{font-size:18px;margin:26px 0 8px;padding-left:10px;border-left:4px solid var(--green)}
h2.grp .cnt{font-size:12px;color:var(--mut);font-weight:400}
h3.sub-h{font-size:16px;margin:18px 0 8px}
h3.sub-h .cnt{font-size:12px;color:var(--mut);font-weight:400}
.part-h{font-size:20px;margin:30px 0 4px}
.part-h p{font-size:13px;color:var(--mut)}
.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(300px,1fr));gap:12px}
.card{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:14px;box-shadow:0 1px 6px rgba(0,0,0,.05)}
.card h4{font-size:15px;margin:8px 0;line-height:1.55}
.card .body{font-size:14px}
.card .body ul{padding-left:20px}
.card .body li{margin:4px 0}
.card .body p{margin:4px 0}
.card-head{display:flex;gap:6px;flex-wrap:wrap;align-items:center}
.tag{font-size:12px;font-weight:700;border-radius:99px;padding:2px 9px;background:#eef2ff;color:#3730a3}
.t-obj{background:#ecfdf5;color:#065f46}
.t-k18{background:#fef3c7;color:#92400e}
.warn-box{font-size:13px;background:#fef9c3;color:#713f12;border-radius:8px;padding:8px 10px;margin-top:8px}
body.dark .warn-box{background:#422006;color:#fde68a}
.star{font-size:12px;font-weight:700;border-radius:99px;padding:2px 9px}
.s3{background:#fee2e2;color:#b91c1c}.s2{background:#dbeafe;color:#1d4ed8}.s1{background:#f3f4f6;color:#374151}
.freq{font-size:12px;font-weight:700;border-radius:99px;padding:2px 9px}
.f-高频{background:#dc2626;color:#fff}.f-中频{background:#2563eb;color:#fff}.f-低频{background:#f3f4f6;color:#374151}
.kp{font-size:12px;color:var(--mut);border-top:1px dashed var(--line);padding-top:6px;margin-top:6px}
.ans{margin-top:6px}
.foot{display:flex;justify-content:space-between;gap:8px;align-items:center;margin-top:10px;border-top:1px dashed var(--line);padding-top:8px}
.src{font-size:11px;color:var(--mut)}
.check{font-size:12px;white-space:nowrap;cursor:pointer}
.check input{width:18px;height:18px;accent-color:var(--green);vertical-align:middle}
.warn{color:#b91c1c;background:#fef2f2;padding:0 3px;border-radius:4px}
.empty{font-size:14px;color:var(--mut);background:var(--card);border:1px dashed var(--line);border-radius:12px;padding:12px}
.mindmap{background:var(--card);border:1px solid var(--line);border-radius:14px;padding:12px;margin:10px 0}
.mindmap summary{cursor:pointer;font-weight:700}
/* 思维导图式答案（2026-11-26）：大括号总括 + 分层分点 */
.mm-brace{background:var(--bg);border:1px solid var(--line);border-radius:12px;padding:12px 14px;margin-bottom:12px}
.mm-brace-label{font-size:12px;font-weight:700;color:var(--mut);margin-bottom:6px}
.mm-brace-row{display:flex;align-items:center;gap:10px}
.mm-brace-subject{font-size:16px;font-weight:800;line-height:1.35;max-width:38%}
.mm-brace-char{font-size:72px;line-height:1;color:var(--green);font-weight:300;flex-shrink:0}
.mm-brace-branches{display:flex;flex-direction:column;gap:3px;font-size:14px;font-weight:700}
.mm-sec{border-left:3px solid var(--green);padding-left:12px;margin-bottom:12px}
.mm-sec-h{font-size:15px;font-weight:800;margin-bottom:3px}
.mm-note{font-weight:400;font-size:13px;color:var(--mut)}
.mm-pt{font-size:14px;line-height:1.75}
.mini{font-size:11px;color:var(--mut)}
.tree{list-style:none;padding-left:6px;font-size:14px}
.tree ul{list-style:none;padding-left:22px;border-left:2px solid var(--line);margin:2px 0 6px}
.tree li{margin:4px 0}
.tree a.branch{font-weight:700;color:var(--ink);text-decoration:none}
.tree a.branch:hover{text-decoration:underline}
.tree a.leaf{color:var(--ink);text-decoration:none}
.tree a.leaf:hover{text-decoration:underline}
.tree a.hl{background:#fff176;color:#b91c1c;font-weight:700;border-radius:4px;padding:0 4px}
body.dark .tree a.hl{background:#854d0e;color:#fef08a}
.subchapter{border-top:2px solid var(--line);margin-top:18px;padding-top:4px}
h4.sec-h{font-size:15px;margin:14px 0 8px}
h4.sec-h .cnt{font-size:12px;color:var(--mut);font-weight:400}
.t-jdg{background:#f3e8ff;color:#6b21a8}
.pd-true{color:#15803d;font-weight:700}
.pd-false{color:#b91c1c;font-weight:700}
.note3d{background:#fefce8;border:1px solid #fde68a;border-radius:14px;padding:12px;margin:10px 0;font-size:14px}
.note3d iframe{width:100%;height:520px;border:1px solid var(--line);border-radius:12px;background:#fff;margin-top:8px}
.note3d-link{font-size:14px;background:var(--card);border:1px dashed var(--line);border-radius:12px;padding:10px}
.legend{font-size:13px;color:var(--mut);background:var(--card);border:1px solid var(--line);border-radius:12px;padding:12px;margin:10px 0;text-align:left}
body.quiz .card .body{visibility:hidden}
body.quiz .card.reveal .body{visibility:visible}
body.quiz .card{cursor:pointer}
.card.done{opacity:.72}
.card.done h4{text-decoration:line-through;color:var(--mut)}
/* ---------- 左侧目录栏（与教基页 v17.5 同款结构：桌面固定左栏 / 手机抽屉） ---------- */
#toc{position:fixed;top:0;left:0;bottom:0;width:272px;background:var(--card);border-right:1px solid var(--line);z-index:60;display:flex;flex-direction:column;transform:translateX(-102%);transition:transform .25s ease;box-shadow:0 0 24px rgba(0,0,0,.14)}
#tocOverlay{position:fixed;inset:0;background:rgba(0,0,0,.45);z-index:55;opacity:0;pointer-events:none;transition:opacity .25s ease}
body.nav-drawer #tocOverlay{opacity:1;pointer-events:auto}
body.nav-drawer #toc{transform:none}
@media(min-width:1100px){
  body.nav-open #toc{transform:none;box-shadow:none}
  body.nav-open{max-width:1232px;padding-left:288px}
  body.nav-open #tocFab{display:none}
}
.toc-head{display:flex;align-items:center;justify-content:space-between;padding:14px 14px 8px;font-size:17px;font-weight:800}
.toc-head .toc-x{border:1px solid var(--line);background:var(--card);color:var(--ink);border-radius:999px;width:30px;height:30px;font-size:15px;cursor:pointer;line-height:1}
.toc-search{padding:0 12px 8px}
.toc-search input{width:100%;padding:9px 12px;border:1px solid var(--line);border-radius:999px;background:var(--bg);color:var(--ink);font-size:13px}
.toc-tools{display:flex;gap:10px;padding:0 14px 8px}
.toc-tools button{border:none;background:none;color:var(--blue);font-size:12px;cursor:pointer;padding:0}
.toc-list{flex:1;overflow-y:auto;padding:0 8px 16px;font-size:14px}
.toc-list a{text-decoration:none;color:var(--ink)}
.toc-list a:hover{text-decoration:underline}
.toc-overview{display:block;padding:8px 10px;border-radius:8px;font-weight:700}
.toc-part{border-top:1px solid var(--line);margin-top:6px;padding-top:4px}
.toc-part summary{cursor:pointer;font-weight:800;font-size:13px;color:var(--mut);padding:8px 10px;list-style:none}
.toc-part summary::-webkit-details-marker{display:none}
.toc-sub{margin:2px 0}
.toc-sub summary{cursor:pointer;padding:6px 10px;border-radius:8px;list-style:none;display:flex;justify-content:space-between;gap:6px;align-items:baseline}
.toc-sub summary::-webkit-details-marker{display:none}
.toc-sub summary:hover{background:var(--bg)}
.toc-sub summary .t{font-weight:700}
.toc-sub summary .n{font-size:11px;color:var(--mut);white-space:nowrap}
.toc-sub ul{list-style:none;padding-left:16px}
.toc-sub li a{display:flex;justify-content:space-between;gap:6px;padding:5px 10px;border-radius:8px;font-size:13px}
.toc-sub li a:hover{background:var(--bg)}
.toc-sub li a .n{font-size:11px;color:var(--mut);white-space:nowrap}
.toc-list a.active{background:#dcfce7;color:#166534;font-weight:700}
body.dark .toc-list a.active{background:#14532d;color:#bbf7d0}
.toc-results{flex:1;overflow-y:auto;padding:0 8px 16px;font-size:13px}
.nr-group{margin-bottom:12px}
.nr-h{font-size:12px;font-weight:800;color:var(--mut);padding:6px 10px 2px}
.nr-row{display:block;padding:8px 10px;border-radius:10px;cursor:pointer;text-decoration:none;color:var(--ink)}
.nr-row:hover{background:var(--bg)}
.nr-row .nr-t{font-weight:700;line-height:1.5}
.nr-row .nr-t mark,.nr-snip mark{background:#fde047;color:#713f12;border-radius:3px;padding:0 2px}
body.dark .nr-row .nr-t mark,body.dark .nr-snip mark{background:#854d0e;color:#fef08a}
.nr-meta{font-size:11px;color:var(--mut);margin-top:2px}
.nr-snip{font-size:12px;color:var(--mut);line-height:1.6;margin-top:2px}
.nr-tags{display:flex;gap:4px;flex-wrap:wrap;margin-top:6px}
.nr-tag{font-size:11px;border:1px solid var(--line);border-radius:999px;background:var(--card);color:var(--ink);padding:2px 8px;cursor:pointer}
.nr-tag:hover{border-color:var(--blue);color:var(--blue)}
.nr-empty{padding:16px 10px;color:var(--mut);text-align:center}
#tocFab{position:fixed;left:12px;top:12px;z-index:50;padding:8px 14px;border:1px solid var(--line);border-radius:999px;background:var(--card);color:var(--ink);font-size:13px;font-weight:700;cursor:pointer;box-shadow:0 2px 10px rgba(0,0,0,.12)}
.card.flash{animation:tocflash 1.8s ease}
@keyframes tocflash{0%,100%{box-shadow:0 1px 6px rgba(0,0,0,.05)}25%{box-shadow:0 0 0 3px #16a34a,0 1px 6px rgba(0,0,0,.05)}}
/* ---------- v18：单卡自测 / 例子 / 易错点 / 导图手势全屏 / 底部浮层 / 目录重点标记 / 按需渲染 ---------- */
.quiz-one{margin-left:auto;font-size:11px;padding:3px 10px;border:1px solid var(--line);border-radius:999px;background:var(--bg);color:var(--ink);cursor:pointer;white-space:nowrap;flex-shrink:0}
.quiz-one.on{background:var(--ink);color:var(--bg);border-color:var(--ink)}
.card.qhide .body{visibility:hidden}
body.quiz .card .body{visibility:hidden}
body.quiz .card.reveal .body{visibility:visible}
.card.qhide.reveal .body{visibility:visible}
.eg,.mm-eg{font-size:13px;color:#166534;background:#f0fdf4;border-left:3px solid #22c55e;border-radius:0 8px 8px 0;padding:6px 10px;margin:6px 0}
body.dark .eg,body.dark .mm-eg{background:#052e16;color:#bbf7d0}
.pitfall{font-size:13px;color:#991b1b;background:#fef2f2;border:1px solid #fecaca;border-radius:10px;padding:8px 10px;margin-top:8px}
.pitfall>b{display:block;margin-bottom:2px}
.pitfall div{line-height:1.65}
body.dark .pitfall{background:#450a0a;color:#fecaca;border-color:#7f1d1d}
/* 导图手势：捏合/拖动层 + 捏合全屏（不要按钮触发，捏合到 1.5 倍进全屏，缩到 1 倍出） */
.mm-view{overflow:hidden;touch-action:pan-y;border-radius:10px}
.mm-zoom{will-change:transform;transform-origin:0 0}
.mindmap{position:relative}
.mindmap.fs{position:fixed;inset:0;z-index:70;margin:0;border-radius:0;overflow:auto;background:var(--card);transition:top .3s ease,left .3s ease,width .3s ease,height .3s ease,border-radius .3s ease}
.mindmap.fs .mm-view{height:calc(100% - 46px);overflow:auto}
.mindmap.fs summary{position:sticky;top:0;background:var(--card);z-index:2;padding-bottom:8px}
.mm-fs-x{display:none;position:fixed;top:12px;right:12px;z-index:72;width:34px;height:34px;border-radius:999px;border:1px solid var(--line);background:var(--card);color:var(--ink);font-size:15px;cursor:pointer;box-shadow:0 2px 10px rgba(0,0,0,.18)}
.mindmap.fs .mm-fs-x{display:block}
.tree a.flash{animation:nodeflash 1.8s ease}
@keyframes nodeflash{0%,100%{background:transparent}25%{background:#fde047;border-radius:4px}}
/* 底部浮层：点导图节点滑出卡片，导图位置、缩放都不动 */
#sheetOverlay{position:fixed;inset:0;background:rgba(0,0,0,.45);z-index:75;opacity:0;pointer-events:none;transition:opacity .25s ease}
body.sheet-open #sheetOverlay{opacity:1;pointer-events:auto}
#sheet{position:fixed;left:0;right:0;bottom:0;height:62vh;max-height:92vh;background:var(--card);border-radius:18px 18px 0 0;box-shadow:0 -6px 30px rgba(0,0,0,.25);z-index:80;transform:translateY(102%);transition:transform .3s ease;display:flex;flex-direction:column}
body.sheet-open #sheet{transform:none}
#sheetHandle{display:flex;align-items:center;justify-content:center;position:relative;padding:12px 12px 8px;cursor:grab;touch-action:none;flex-shrink:0}
.sheet-grip{width:44px;height:5px;border-radius:999px;background:var(--line)}
#sheetX{position:absolute;right:12px;top:8px;width:30px;height:30px;border-radius:999px;border:1px solid var(--line);background:var(--card);color:var(--ink);font-size:14px;cursor:pointer}
#sheetBody{flex:1;overflow-y:auto;padding:4px 14px 10px}
#sheetBody .card{box-shadow:none;border:none;padding:0}
#sheetBody .card .body{visibility:visible !important}
.sheet-foot{display:flex;gap:8px;padding:10px 14px calc(10px + env(safe-area-inset-bottom));border-top:1px solid var(--line);flex-shrink:0}
.sheet-foot .btn{flex:1;text-align:center}
#backToNode{position:fixed;right:14px;bottom:calc(18px + env(safe-area-inset-bottom));z-index:65;padding:9px 16px;border-radius:999px;border:1px solid var(--line);background:var(--card);color:var(--ink);font-size:13px;font-weight:700;cursor:pointer;box-shadow:0 4px 16px rgba(0,0,0,.2)}
.toc-hot{color:#dc2626;font-size:13px;margin-left:2px}
/* 按需渲染：打开立刻画第一屏，章节滑到哪画哪（浏览器原生 content-visibility） */
.chapter,.subchapter{content-visibility:auto;contain-intrinsic-size:auto 900px}
"""

JS = """
const KEY='tiyu-fuxi-v1';
let done=new Set(JSON.parse(localStorage.getItem(KEY)||'[]'));
try{const old=JSON.parse(localStorage.getItem('tiyu-v1')||'[]');let m=false;old.forEach(id=>{if(/^t[0-9]+$/.test(id)&&!done.has(id)){done.add(id);m=true;}});if(m)localStorage.setItem(KEY,JSON.stringify([...done]));}catch(e){}
function applyDone(){document.querySelectorAll('.card input[type=checkbox]').forEach(cb=>{cb.checked=done.has(cb.dataset.id);cb.closest('.card').classList.toggle('done',cb.checked)});updProg();}
function toggleDone(cb){cb.checked?done.add(cb.dataset.id):done.delete(cb.dataset.id);localStorage.setItem(KEY,JSON.stringify([...done]));cb.closest('.card').classList.toggle('done',cb.checked);updProg();}
function updProg(){const all=document.querySelectorAll('.card').length;const n=done.size;document.getElementById('bar').style.width=(all?n/all*100:0)+'%';document.getElementById('progtext').textContent='已勾 '+n+' / '+all+' · '+Math.round(all?n/all*100:0)+'%';}
let fType='全部',fFreq='全部';
function setF(v,btn,kind){if(kind==='type')fType=v;else fFreq=v;btn.parentElement.querySelectorAll('.btn').forEach(b=>{if(b.dataset.kind===kind)b.classList.remove('on')});btn.classList.add('on');filter();}
function filter(){
  const q=(document.getElementById('q').value||'').trim();
  let shown=0;
  document.querySelectorAll('.card').forEach(c=>{
    const okT=fType==='全部'||c.dataset.type===fType;
    const okF=fFreq==='全部'||c.dataset.freq===fFreq;
    const okQ=!q||c.textContent.includes(q);
    const show=okT&&okF&&okQ; c.style.display=show?'':'none'; if(show)shown++;
  });
  document.querySelectorAll('.subchapter').forEach(s=>{
    s.style.display=[...s.querySelectorAll('.card')].some(c=>c.style.display!=='none')?'':'none';
  });
  document.querySelectorAll('.chapter').forEach(s=>{
    s.style.display=[...s.querySelectorAll('.card')].some(c=>c.style.display!=='none')?'':'none';
  });
  document.getElementById('countText').textContent='当前显示 '+shown+' 张卡片';
}
function toggleQuiz(){document.body.classList.toggle('quiz');const b=document.getElementById('quizBtn');b.textContent=document.body.classList.contains('quiz')?'退出自测':'自测：遮住答案';b.classList.toggle('on');}
/* 单卡自测：只遮这一张卡的正文，再点显示；与全局自测独立 */
function toggleQuizOne(btn,ev){
  if(ev) ev.stopPropagation();
  const card=btn.closest('.card'); if(!card) return;
  const hide=card.classList.toggle('qhide');
  btn.textContent=hide?'显示':'自测';
  btn.classList.toggle('on',hide);
}
function toggleDark(){document.body.classList.toggle('dark');localStorage.setItem('tiyu-fuxi-dark',document.body.classList.contains('dark')?'1':'0');}
document.addEventListener('click',e=>{const c=e.target.closest('.card');if(document.body.classList.contains('quiz')&&c&&!e.target.closest('a,label,input,button'))c.classList.toggle('reveal');});
if(localStorage.getItem('tiyu-fuxi-dark')==='1')document.body.classList.add('dark');
applyDone();

/* ---------- 左侧目录栏：折叠/抽屉、滚动高亮、搜章节+搜具体题 ---------- */
const NAVKEY='tiyu-nav-collapsed';
const isDesktop=()=>window.innerWidth>=1100;
function navApply(){
  if(isDesktop()){
    document.body.classList.toggle('nav-open',localStorage.getItem(NAVKEY)!=='1');
    document.body.classList.remove('nav-drawer');
  }else{
    document.body.classList.remove('nav-open');
  }
}
function navToggle(){
  if(isDesktop()){
    const collapsed=localStorage.getItem(NAVKEY)==='1';
    localStorage.setItem(NAVKEY,collapsed?'0':'1');
    navApply();
  }else{
    document.body.classList.toggle('nav-drawer');
  }
}
document.getElementById('tocCollapse').addEventListener('click',navToggle);
document.getElementById('tocFab').addEventListener('click',navToggle);
document.getElementById('tocOverlay').addEventListener('click',()=>document.body.classList.remove('nav-drawer'));
window.addEventListener('resize',navApply);
navApply();
/* 分组全部展开/收起 */
document.getElementById('tocExpandAll').addEventListener('click',()=>{document.querySelectorAll('#tocList details').forEach(d=>d.open=true);});
document.getElementById('tocCollapseAll').addEventListener('click',()=>{document.querySelectorAll('#tocList details.toc-sub').forEach(d=>d.open=false);});
/* 顶栏筛选重置（目录跳转前调用，避免目标卡片被筛选隐藏导致跳不过去） */
function resetFilters(){
  const q=document.getElementById('q'); if(q) q.value='';
  fType='全部'; fFreq='全部';
  document.querySelectorAll('.toolbar .btn[data-kind]').forEach(b=>b.classList.toggle('on',b.textContent.indexOf('全部')===0));
  filter();
}
/* 滚动高亮：当前子章节 + 所属科目 */
let spyTick=false;
function spy(){
  spyTick=false;
  const subs=[...document.querySelectorAll('.subchapter')];
  let cur=null;
  for(const s of subs){ if(s.getBoundingClientRect().top<=160) cur=s; else break; }
  let key='top';
  if(cur) key=cur.id;
  else if(window.scrollY>80){
    const chs=[...document.querySelectorAll('.chapter')];
    for(const c of chs){ if(c.getBoundingClientRect().top<=160) key=c.id; else break; }
  }
  document.querySelectorAll('#tocList a[data-toc]').forEach(a=>a.classList.toggle('active',a.dataset.toc===key));
  const act=document.querySelector('#tocList a[data-toc="'+key+'"]');
  if(act){ const det=act.closest('details'); if(det) det.open=true; const sub=act.closest('.toc-sub'); if(sub) sub.open=true; }
}
window.addEventListener('scroll',()=>{ if(!spyTick){ spyTick=true; requestAnimationFrame(spy); } },{passive:true});
spy();
/* 目录点击：手机抽屉点后关闭；目标被筛选隐藏时先重置筛选再跳 */
document.getElementById('tocList').addEventListener('click',e=>{
  const a=e.target.closest('a[data-toc]'); if(!a) return;
  document.body.classList.remove('nav-drawer');
  const tgt=document.getElementById(a.dataset.toc);
  if(tgt && tgt.closest('.subchapter,.chapter') && tgt.closest('.subchapter,.chapter').style.display==='none'){
    e.preventDefault(); resetFilters();
    setTimeout(()=>tgt.scrollIntoView({behavior:'smooth',block:'start'}),30);
  }
});
/* ---------- 目录搜索：章节名 + 全部卡片（标题+正文），同标题多章节合并 ---------- */
let navIdx=null;
function escHtml(s){return s.replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;');}
function freqRank(f){return f==='高频'?0:(f==='中频'?1:2);}
function buildNavIdx(){
  navIdx={cards:[],chapters:[]};
  document.querySelectorAll('.chapter').forEach(sec=>{
    navIdx.chapters.push({id:sec.id,title:sec.dataset.ch,kind:'chapter'});
    sec.querySelectorAll('.subchapter').forEach(sc=>{
      navIdx.chapters.push({id:sc.id,title:sc.dataset.sub,kind:'sub',parent:sec.dataset.ch});
    });
  });
  document.querySelectorAll('.card').forEach(c=>{
    const h=c.querySelector('h4');
    const subEl=c.closest('.subchapter');
    navIdx.cards.push({id:c.id,title:(h?h.textContent:'').trim(),ch:c.dataset.ch||'',sub:subEl?subEl.dataset.sub:'',type:c.dataset.type||'',freq:c.dataset.freq||'',stars:c.dataset.stars||'',text:c.textContent.replace(/\\s+/g,' ').trim()});
  });
}
function snippet(text,q){
  const i=text.toLowerCase().indexOf(q.toLowerCase());
  if(i<0) return escHtml(text.slice(0,80))+(text.length>80?'…':'');
  const s=Math.max(0,i-30), e=Math.min(text.length,i+q.length+40);
  return (s>0?'…':'')+escHtml(text.slice(s,i))+'<mark>'+escHtml(text.slice(i,i+q.length))+'</mark>'+escHtml(text.slice(i+q.length,e))+(e<text.length?'…':'');
}
function navSearch(q){
  q=(q||'').trim(); if(!q) return null;
  const ql=q.toLowerCase();
  if(!navIdx) buildNavIdx();
  const chRes=navIdx.chapters.filter(c=>c.title.toLowerCase().includes(ql)).slice(0,10);
  const groups=new Map();
  navIdx.cards.forEach((cd,ord)=>{
    const tHit=cd.title.toLowerCase().includes(ql);
    const bHit=!tHit && cd.text.toLowerCase().includes(ql);
    if(!tHit && !bHit) return;
    let g=groups.get(cd.title);
    if(!g){ g={title:cd.title,targets:[],titleHit:false,rank:9,ord}; groups.set(cd.title,g); }
    g.targets.push(cd);
    if(tHit) g.titleHit=true;
    g.rank=Math.min(g.rank,freqRank(cd.freq));
  });
  const cardRes=[...groups.values()].sort((a,b)=>(b.titleHit-a.titleHit)||(a.rank-b.rank)||(a.ord-b.ord)).slice(0,30);
  return {ch:chRes,cards:cardRes,q};
}
function navRender(res){
  const box=document.getElementById('navResults'), list=document.getElementById('tocList');
  if(!res){ box.hidden=true; box.innerHTML=''; list.hidden=false; return; }
  list.hidden=true; box.hidden=false;
  const q=res.q;
  let h='';
  h+='<div class="nr-group"><div class="nr-h">章节（'+res.ch.length+'）</div>';
  if(res.ch.length){
    res.ch.forEach(c=>{
      const meta=c.kind==='sub'?escHtml(c.parent):'科目';
      h+='<a class="nr-row" href="#'+c.id+'" data-jump="'+c.id+'"><div class="nr-t">'+escHtml(c.title)+'</div><div class="nr-meta">'+meta+' · '+(c.kind==='sub'?'子章节':'科目')+'</div></a>';
    });
  }else h+='<div class="nr-empty">没有匹配的章节</div>';
  h+='</div><div class="nr-group"><div class="nr-h">卡片（'+res.cards.length+'）</div>';
  if(res.cards.length){
    res.cards.forEach(g=>{
      const first=g.targets.find(t=>t.title.toLowerCase().includes(q.toLowerCase()))||g.targets[0];
      const stars=first.stars?(' · '+'★'.repeat(Math.min(3,parseInt(first.stars)||0))):'';
      const freq=first.freq?(' · '+first.freq):'';
      h+='<div class="nr-row" data-card="'+first.id+'"><div class="nr-t">'+escHtml(g.title)+'</div><div class="nr-meta">'+escHtml(first.ch)+' · '+escHtml(first.sub)+freq+stars+'</div><div class="nr-snip">'+snippet(first.text,q)+'</div>';
      if(g.targets.length>1){
        const seen=new Set(); let tags='';
        g.targets.forEach(t=>{ const k=t.ch+'|'+t.sub; if(seen.has(k))return; seen.add(k); tags+='<button class="nr-tag" data-card="'+t.id+'">'+escHtml(t.ch)+'·'+escHtml(t.sub)+'</button>'; });
        h+='<div class="nr-tags">'+tags+'</div>';
      }
      h+='</div>';
    });
  }else h+='<div class="nr-empty">没有匹配的卡片</div>';
  h+='</div>';
  box.innerHTML=h;
}
document.getElementById('navQ').addEventListener('input',e=>navRender(navSearch(e.target.value)));
/* 搜索结果点击：关抽屉、重置筛选、跳转、卡片短暂高亮 */
document.getElementById('navResults').addEventListener('click',e=>{
  const tag=e.target.closest('.nr-tag');
  const row=e.target.closest('[data-card],[data-jump]');
  const id=tag?tag.dataset.card:(row?(row.dataset.card||row.dataset.jump):null);
  if(!id) return;
  e.preventDefault(); e.stopPropagation();
  document.body.classList.remove('nav-drawer');
  const tgt=document.getElementById(id); if(!tgt) return;
  const hiddenAnc=tgt.closest('.subchapter,.chapter');
  if(hiddenAnc && hiddenAnc.style.display==='none') resetFilters();
  setTimeout(()=>{
    tgt.scrollIntoView({behavior:'smooth',block:'center'});
    if(tgt.classList.contains('card')){ tgt.classList.remove('flash'); void tgt.offsetWidth; tgt.classList.add('flash'); setTimeout(()=>tgt.classList.remove('flash'),1900); }
  },30);
});
/* 跳到指定卡片/章节：被筛选隐藏时先重置筛选，标题完整可见并闪一下 */
function jumpToCard(id){
  const tgt=document.getElementById(id); if(!tgt) return;
  const hiddenAnc=tgt.closest('.subchapter,.chapter');
  if(hiddenAnc && hiddenAnc.style.display==='none') resetFilters();
  setTimeout(()=>{
    tgt.scrollIntoView({behavior:'smooth',block:'center'});
    if(tgt.classList.contains('card')){ tgt.classList.remove('flash'); void tgt.offsetWidth; tgt.classList.add('flash'); setTimeout(()=>tgt.classList.remove('flash'),1900); }
  },30);
}
function clampN(v,a,b){return Math.max(a,Math.min(b,v));}
/* ---------- 导图手势：捏合/拖动（rAF 每帧只画一次）+ 捏合全屏 ---------- */
/* 体育页导图是树形 <details> 列表（非图形导图）：手势作用在整棵树上——捏合缩放文字树、拖动平移；
   捏合到 1.5 倍进全屏（0.3s 平滑铺满屏），全屏里继续捏合/拖动；捏合缩到 1 倍出全屏；
   全屏时点节点退出全屏并直接跳卡；非全屏点节点开底部浮层（见第 8 项）。
   阈值错开（进 1.5 / 出 1.0），避免边界来回跳；全屏时页面滚动锁定，退出后回到原来位置。 */
function initMindmap(mm){
  const view=mm.querySelector('.mm-view'), zoom=mm.querySelector('.mm-zoom');
  if(!view||!zoom) return;
  const S={scale:1,tx:0,ty:0,fs:false};
  let touches=new Map(), pinch=null, drag=null, pending=false, vel={x:0,y:0}, lastT=0, inertiaId=0, savedScroll=0, placeholder=null;
  function apply(){ pending=false; zoom.style.transform='translate('+S.tx+'px,'+S.ty+'px) scale('+S.scale+')'; }
  function schedule(){ if(!pending){ pending=true; requestAnimationFrame(apply); } }
  function bounds(){
    const vw=view.clientWidth, vh=view.clientHeight;
    const cw=zoom.scrollWidth, ch=zoom.scrollHeight;
    return {minX:Math.min(0,vw-cw*S.scale), maxX:0, minY:Math.min(0,vh-ch*S.scale), maxY:0};
  }
  function clampT(soft){
    const b=bounds(), m=soft?48:0;
    S.tx=clampN(S.tx,b.minX-m,b.maxX+m);
    S.ty=clampN(S.ty,b.minY-m,b.maxY+m);
  }
  function stopInertia(){ if(inertiaId){ cancelAnimationFrame(inertiaId); inertiaId=0; } }
  function startInertia(){
    stopInertia();
    let vx=vel.x, vy=vel.y, last=performance.now();
    if(Math.hypot(vx,vy)<0.08) return;
    const step=(now)=>{
      const dt=Math.min(32,now-last); last=now;
      S.tx+=vx*dt; S.ty+=vy*dt;
      vx*=Math.pow(0.92,dt/16); vy*=Math.pow(0.92,dt/16);
      clampT(true); schedule();
      if(Math.hypot(vx,vy)>0.08) inertiaId=requestAnimationFrame(step);
      else { inertiaId=0; clampT(false); schedule(); }
    };
    inertiaId=requestAnimationFrame(step);
  }
  function lockScroll(){ savedScroll=window.scrollY; document.documentElement.style.overflow='hidden'; document.body.style.overflow='hidden'; }
  function unlockScroll(){ document.documentElement.style.overflow=''; document.body.style.overflow=''; }
  function enterFs(){
    if(S.fs) return; S.fs=true;
    const r=mm.getBoundingClientRect();
    placeholder=document.createElement('div');
    placeholder.style.height=r.height+'px';
    mm.parentNode.insertBefore(placeholder,mm);
    lockScroll();
    mm.style.position='fixed'; mm.style.margin='0'; mm.style.zIndex='70';
    mm.style.top=r.top+'px'; mm.style.left=r.left+'px';
    mm.style.width=r.width+'px'; mm.style.height=r.height+'px';
    void mm.offsetWidth;
    mm.classList.add('fs');
    mm.style.top='0'; mm.style.left='0'; mm.style.width='100%'; mm.style.height='100%';
    S.scale=1; S.tx=0; S.ty=0; schedule();
    setTimeout(()=>{ mm.style.top=''; mm.style.left=''; mm.style.width=''; mm.style.height=''; },330);
  }
  function exitFs(){
    if(!S.fs) return; S.fs=false;
    const pr=placeholder?placeholder.getBoundingClientRect():null;
    mm.style.top=(pr?pr.top:0)+'px'; mm.style.left=(pr?pr.left:0)+'px';
    mm.style.width=(pr?pr.width:window.innerWidth)+'px'; mm.style.height=(pr?pr.height:200)+'px';
    setTimeout(()=>{
      mm.classList.remove('fs');
      mm.style.position=''; mm.style.margin=''; mm.style.zIndex='';
      mm.style.top=''; mm.style.left=''; mm.style.width=''; mm.style.height='';
      if(placeholder){ placeholder.remove(); placeholder=null; }
      unlockScroll();
      window.scrollTo(0,savedScroll);
      S.scale=1; S.tx=0; S.ty=0; schedule();
    },320);
  }
  view.addEventListener('touchstart',e=>{
    stopInertia();
    for(const t of e.changedTouches) touches.set(t.identifier,{x:t.clientX,y:t.clientY});
    if(touches.size===2){
      const arr=[...touches.values()];
      const r=zoom.getBoundingClientRect();
      const cx=(arr[0].x+arr[1].x)/2, cy=(arr[0].y+arr[1].y)/2;
      pinch={d0:Math.hypot(arr[0].x-arr[1].x,arr[0].y-arr[1].y), s0:S.scale,
             px:(cx-(r.left-S.tx))/S.scale, py:(cy-(r.top-S.ty))/S.scale,
             L0:r.left-S.tx, T0:r.top-S.ty};
      drag=null;
      e.preventDefault();
    }else if(touches.size===1){
      const t=[...touches.values()][0];
      drag={x0:t.x,y0:t.y,tx0:S.tx,ty0:S.ty,lx:t.x,ly:t.y};
      vel={x:0,y:0}; lastT=performance.now();
    }
  },{passive:false});
  view.addEventListener('touchmove',e=>{
    if(touches.size===2 && pinch){
      e.preventDefault();
      for(const t of e.changedTouches){ if(touches.has(t.identifier)) touches.set(t.identifier,{x:t.clientX,y:t.clientY}); }
      const arr=[...touches.values()];
      const d=Math.hypot(arr[0].x-arr[1].x,arr[0].y-arr[1].y);
      const cx=(arr[0].x+arr[1].x)/2, cy=(arr[0].y+arr[1].y)/2;
      const s=clampN(pinch.s0*d/pinch.d0,0.3,2);
      S.scale=s;
      S.tx=cx-pinch.L0-pinch.px*s;
      S.ty=cy-pinch.T0-pinch.py*s;
      clampT(true); schedule();
    }else if(touches.size===1 && drag){
      const t=[...touches.values()][0];
      if(S.scale>1.01){
        e.preventDefault();
        const now=performance.now();
        const dt=Math.max(1,now-lastT); lastT=now;
        vel.x=0.7*vel.x+0.3*((t.x-drag.lx)/dt);
        vel.y=0.7*vel.y+0.3*((t.y-drag.ly)/dt);
        drag.lx=t.x; drag.ly=t.y;
        S.tx=drag.tx0+(t.x-drag.x0); S.ty=drag.ty0+(t.y-drag.y0);
        clampT(true); schedule();
      }
      /* 缩放为 1 时不拦截，交给页面/容器原生滚动 */
    }
  },{passive:false});
  function onEnd(e){
    for(const t of e.changedTouches) touches.delete(t.identifier);
    if(touches.size===1){
      const t=[...touches.values()][0];
      drag={x0:t.x,y0:t.y,tx0:S.tx,ty0:S.ty,lx:t.x,ly:t.y};
      vel={x:0,y:0}; lastT=performance.now();
      pinch=null;
    }
    if(touches.size===0){
      const wasPinch=!!pinch; pinch=null; drag=null;
      if(!S.fs && S.scale>=1.5){ enterFs(); return; }
      if(S.fs && S.scale<=1.0){ exitFs(); return; }
      S.scale=clampN(S.scale,0.3,2);
      clampT(false); schedule();
      if(wasPinch) vel={x:0,y:0};
      if(S.scale>1.01) startInertia();
    }
  }
  view.addEventListener('touchend',onEnd);
  view.addEventListener('touchcancel',onEnd);
  /* 节点点击：全屏时退出全屏并直接跳卡；非全屏时开底部浮层 */
  mm.addEventListener('click',e=>{
    const leaf=e.target.closest('a.leaf');
    const br=e.target.closest('a.branch');
    if(!leaf && !br) return;
    const id=(leaf||br).getAttribute('href').slice(1);
    if(S.fs){
      e.preventDefault();
      exitFs();
      setTimeout(()=>jumpToCard(id),340);
    }else if(leaf){
      e.preventDefault();
      openSheet(id,leaf);
    }
    /* 非全屏 branch：走默认锚点跳转 */
  });
  mm.querySelector('.mm-fs-x').addEventListener('click',()=>{ if(S.fs) exitFs(); });
}
document.querySelectorAll('.mindmap').forEach(initMindmap);
/* ---------- 底部浮层：点导图节点滑出卡片，导图位置、缩放都不动 ---------- */
let sheetCardId=null, sheetNode=null, sheetOrig=null, sheetH=62;
function setSheetH(vh){ sheetH=clampN(vh,30,92); document.getElementById('sheet').style.height=sheetH+'vh'; }
function openSheet(cardId,nodeEl){
  const orig=document.getElementById(cardId); if(!orig) return;
  sheetCardId=cardId; sheetNode=nodeEl; sheetOrig=orig;
  const body=document.getElementById('sheetBody');
  const clone=orig.cloneNode(true);
  clone.id='sheet-'+cardId;
  clone.classList.remove('flash','qhide','reveal');
  const qb=clone.querySelector('.quiz-one');
  if(qb){ qb.textContent='自测'; qb.classList.remove('on'); }
  const cb=clone.querySelector('input[type=checkbox]');
  if(cb){
    cb.removeAttribute('onchange');
    const origCb=orig.querySelector('input[type=checkbox]');
    cb.checked=origCb?origCb.checked:false;
    cb.addEventListener('change',()=>{ if(origCb){ origCb.checked=cb.checked; toggleDone(origCb); } });
  }
  body.innerHTML=''; body.appendChild(clone);
  setSheetH(62);
  document.body.classList.add('sheet-open');
  document.getElementById('backToNode').hidden=true;
}
function closeSheet(){ document.body.classList.remove('sheet-open'); }
document.getElementById('sheetX').addEventListener('click',closeSheet);
document.getElementById('sheetOverlay').addEventListener('click',closeSheet);
document.getElementById('sheetBig').addEventListener('click',()=>setSheetH(sheetH>80?62:92));
document.getElementById('sheetGo').addEventListener('click',()=>{
  if(!sheetOrig) return;
  const tgt=sheetOrig;
  closeSheet();
  setTimeout(()=>{ jumpToCard(tgt.id); document.getElementById('backToNode').hidden=false; },120);
});
document.getElementById('backToNode').addEventListener('click',()=>{
  const b=document.getElementById('backToNode'); b.hidden=true;
  if(!sheetNode) return;
  const mm=sheetNode.closest('.mindmap');
  if(mm && !mm.open) mm.open=true;
  sheetNode.scrollIntoView({behavior:'smooth',block:'center'});
  sheetNode.classList.remove('flash'); void sheetNode.offsetWidth; sheetNode.classList.add('flash');
  setTimeout(()=>sheetNode.classList.remove('flash'),1900);
});
window.addEventListener('scroll',()=>{
  const b=document.getElementById('backToNode');
  if(b.hidden||!sheetOrig) return;
  const r=sheetOrig.getBoundingClientRect();
  if(r.bottom<0||r.top>window.innerHeight) b.hidden=true;
},{passive:true});
/* 浮层拖拽条：上下拖改高度，往下拖过 80px 关掉 */
(function(){
  const handle=document.getElementById('sheetHandle');
  let sh=null;
  handle.addEventListener('touchstart',e=>{
    if(e.target.closest('button')) return;
    const t=e.touches[0];
    sh={y:t.clientY,h:sheetH,dy:0};
    e.preventDefault();
  },{passive:false});
  handle.addEventListener('touchmove',e=>{
    if(!sh) return;
    const t=e.touches[0];
    sh.dy=t.clientY-sh.y;
    setSheetH(sh.h-sh.dy/window.innerHeight*100);
    e.preventDefault();
  },{passive:false});
  handle.addEventListener('touchend',()=>{
    if(!sh) return;
    if(sh.dy>80||sheetH<35) closeSheet();
    sh=null;
  });
})();
"""

def build():
    idx = 0
    parts_html, chips = [], []
    nav_parts = []
    # 重点科目标记（第 9 项）：zg 卡恰好三星（与教基 ★★★ 同口径）10 条以上的科目，目录栏打红色 ★。
    # 116 个子章节按同一口径算过，最多 6 条，无一达标，子章节行不打标记。
    HOT = {ch: sum(1 for x in zg_by_ch.get(ch, []) if int(x.get('stars') or 0) == 3) for ch in SUB}
    for part, chs in PARTS:
        parts_html.append(f'<div class="part-h">{esc(part)}</div>')
        nav_subjects = []
        for ch in chs:
            idx += 1
            chips.append(f'<a href="#ch{idx}">{esc(ch)}</a>')
            parts_html.append(chapter_html(part, ch, idx))
            subs, ch_count = [], 0
            for n, sc in enumerate(SUB[ch]['subchapters'], 1):
                g = CARDS_BY_SUB.get((ch, sc['name']), {'zg': [], 'tk_obj': [], 'tk_qa': [], 'tk_jdg': [], 'k18': [], 'pd': []})
                cnt = len(g['zg']) + len(g['tk_obj']) + len(g['tk_qa']) + len(g['tk_jdg']) + len(g['k18']) + len(g['pd'])
                ch_count += cnt
                subs.append({'id': f'ch{idx}-sc{n}', 'name': sc['name'], 'count': cnt})
            nav_subjects.append({'idx': idx, 'name': ch, 'count': ch_count, 'subs': subs, 'hot': HOT[ch] >= 10})
        nav_parts.append({'part': part, 'subjects': nav_subjects})
    total = len(ZG) + len(TK)
    html_doc = f"""<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>体育复习专区 · 教师编（主观题410+填空1194）</title><style>{CSS}</style></head>
<body>
<div id="tocOverlay"></div>
<button id="tocFab">☰ 目录</button>
{nav_html(nav_parts)}
<header id="top"><h1>体育复习专区 · 教师编</h1>
<p>主观题背诵 410 题 + 填空题 1194 题 · 共 {total} 张题卡 + 18 张考点速记卡（华图《考前30分》，嵌在对应子章节）+ {len(PD)} 道改编判断题 · 按 21 科 116 子章节分 · 每节分客观 / 判断 / 问答</p>
<div class="nav"><a href="/">← 教基背诵首页</a><a href="muscle-3d.html" target="_blank">三维肌肉骨骼图 →</a></div>
<div class="progress"><i id="bar"></i></div><div class="progtext" id="progtext"></div>
<div class="toolbar">
<input type="search" id="q" placeholder="搜题干、知识点、答案，比如：三大供能系统、铅球、2022课标…" oninput="filter()">
<button class="btn on" data-kind="type" onclick="setF('全部',this,'type')">全部题型</button>
<button class="btn" data-kind="type" onclick="setF('客观题',this,'type')">客观题</button>
<button class="btn" data-kind="type" onclick="setF('问答题',this,'type')">问答题</button>
<button class="btn" data-kind="type" onclick="setF('判断题',this,'type')">判断题</button>
<button class="btn on" data-kind="freq" onclick="setF('全部',this,'freq')">全部优先级</button>
<button class="btn" data-kind="freq" onclick="setF('高频',this,'freq')">高频</button>
<button class="btn" data-kind="freq" onclick="setF('中频',this,'freq')">中频</button>
<button class="btn" data-kind="freq" onclick="setF('低频',this,'freq')">低频</button>
<button class="btn" id="quizBtn" onclick="toggleQuiz()">自测：遮住答案</button>
<button class="btn" onclick="toggleDark()">深色</button>
</div>
<div id="countText" class="progtext" style="text-align:left"></div>
<div class="chips">{''.join(chips)}</div>
<div class="legend"><b>怎么用：</b>点章节跳到那一章；按题型、优先级筛选；搜关键词；自测模式点卡片才显示答案；勾选存本机浏览器里。<br>
<b>答案新格式（2026-11-26）：</b>长答案已改成思维导图式——顶部大括号先把主要分支一次展开，下面再按层级分点写，内容与原文一字不漏，只把顺序和表述理顺了。短答案（填空、判断）还是原来的一句话。<br>
<b>优先级口径：</b>填空题高频/中频/低频按真题调研综合判断（多来源反复出现或2020贵州特岗回忆真题印证为高频）；主观题★★★★★/★★★★对应高频、★★★对应中频、★★及以下对应低频。6个目标地区均无公开体育真题，频率不是“6地真题统计”。<br>
<b>来源：</b>主观题《主观题背诵》（教考体育-波哥），填空题抖音“一个体育老师”，均未注明考试地区，卡片上写“通用资料”，不冒充某地真题。判断题：原始资料中无判断题分区（仅 TK-1031 一题是原题中混入的判断表述）；各节判断题由本节客观题改编，每道标明“改编自”哪张卡，错误题的错误值取自同一节其他题卡的真实内容，不冒充真题。<br>
<b>注意：</b>带 [看不清] 的题是原书页面重影模糊，410题答案缺失是原书第143页未包含在PDF中，均已原样标注。<br>
<b>18考点速记：</b>华图《考前30分》18考点已嵌在对应子章节（各节“18考点速记”），星级为华图重要程度（★★★→高频、★★→中频、★→低频），口诀/易混与课标、奥运格言勘误一并保留；原18考点页的勾选首次打开本页时自动带过来，之后两边各自记录。<br>
<b>左侧目录：</b>按 21 科 116 节跳转，滚动时自动高亮当前章节；目录里可搜章节名或具体题（标题+正文），同题多章节合并显示、点章节标签跳到对应那张；点「«」收起目录，刷新后还记得；手机上点左上角「☰ 目录」滑出抽屉；带红色 ★ 的科目是重点章节（主观题三星 10 条以上）。<br>
<b>导图手势：</b>双指捏合放大/缩小导图（0.3–2 倍），单指拖动平移，松手带一点惯性；捏合到约 1.5 倍时导图铺满全屏，缩到约 1 倍时缩回原位；全屏里点节点直接跳到对应卡片，平时点节点从底部滑出卡片浮层，导图不动；浮层里点“去卡片”跳过去，卡片旁有“↑ 回导图”。<br>
<b>自测：</b>每张卡片头都有“自测”小按钮，只遮这一张；顶栏“自测”仍是全局遮住/显示。<br>
<b>例子与易错点：</b>答案里的例子句标成“例：”跟在分点下面；易错内容单独放卡片下方“⚠ 易错点”一块。只用资料里原有的话，没编新的。<br>
<b>打开更快：</b>章节按需渲染，滑到哪画哪，打开立刻出内容。</div>
</header>
<main>{''.join(parts_html)}</main>
<div id="sheetOverlay"></div>
<div id="sheet" role="dialog" aria-label="卡片">
<div id="sheetHandle"><span class="sheet-grip"></span><button id="sheetX" type="button" aria-label="关闭">✕</button></div>
<div id="sheetBody"></div>
<div class="sheet-foot"><button class="btn" id="sheetGo" type="button">去卡片 ↓</button><button class="btn" id="sheetBig" type="button">拉大 ⤢</button></div>
</div>
<button id="backToNode" type="button" hidden>↑ 回导图</button>
<script>{JS}</script>
</body></html>"""
    out = BASE / 'build/tiyu-fuxi.html'
    out.write_text(html_doc, encoding='utf-8')
    # verification counts only (no content dump)
    n_cards = html_doc.count('<article class="card')
    n_ch = html_doc.count('<section class="chapter"')
    n_sc = html_doc.count('<div class="subchapter"')
    n_pd = html_doc.count('data-type="判断题"')
    n_eg = html_doc.count('class="eg"') + html_doc.count('class="mm-eg"')
    n_pit = html_doc.count('class="pitfall"')
    n_quiz = html_doc.count('class="quiz-one"')
    n_hot = sum(1 for v in HOT.values() if v >= 10)
    print('TOTAL_CARDS', n_cards, '(题卡', total, '+ 18考点 + 改编判断', len(PD), ')',
          'CHAPTERS', n_ch, 'SUBCHAPTERS', n_sc, 'JDG', n_pd, 'BYTES', out.stat().st_size)
    print('EG_BLOCKS', n_eg, 'PITFALL_CARDS', n_pit, 'QUIZ_ONE_BTNS', n_quiz, 'HOT_SUBJECTS', n_hot)
    print('HOT_COUNTS', {ch: HOT[ch] for ch in SUB})
    assert n_quiz == n_cards, f'quiz-one buttons {n_quiz} != cards {n_cards}'
    assert n_hot == 7, f'hot subjects {n_hot} != 7'
    assert n_cards == total + 18 + len(PD), f'card count {n_cards} != {total + 18 + len(PD)}'
    assert n_ch == 21, f'chapter count {n_ch} != 21'
    assert n_sc == 116, f'subchapter count {n_sc} != 116'
    assert n_pd == len(PD) + 1, f'judge count {n_pd} != {len(PD) + 1}'  # +1 是 TK-1031 原题
    print('OK')

if __name__ == '__main__':
    build()
