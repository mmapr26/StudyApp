# tools/sources/ —— content.json 的标准数据源（快照）

`tools/build_content.py` 只从这里读数据（仓库自带，GitHub Actions 也能直接用，
不再依赖本机 ~/workspace 的绝对路径）。

## 文件对照（改内容时覆盖同名文件即可）

| 本目录文件 | 原位置（本机 ~/workspace） | 内容 |
|---|---|---|
| beisong/beisong-data-v21-0.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 教基 628 卡 v21 正文（version 21；133 板块，顺序+树结构变、内容一字未动；导图未动仍用 beisong_mindmap_v20_0.json） |
| beisong/beisong-data-v20-0.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 教基 628 卡 v20 正文（version 20）——已由 v21 取代，文件保留备查，生成器不再读 |
| beisong/beisong_mindmap_v20_0.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 教基 492 条长正文分点版（取代 MINDMAP_DATA） |
| beisong/beisong_figures_v19_1.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 人物 200 位总表（姓名/生卒年/国别/重要度 ★★★103/★★83/★14；西蒙拆 3 条） |
| beisong/beisong-cards-v18-5-final.html | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 教基 628 卡：FALLBACK_DATA（v17 正文）+ MINDMAP_DATA（492 条分点版）——已由上面两个 v20 文件取代，文件保留备查，生成器不再读 |
| beisong/figures_classified_v18_8.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 人物分类补充（7 大类 / 34 子类；总表 200 位见 beisong_figures_v19_1.json） |
| beisong/figures_schools_v18_8.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 人物流派 17 组（86 位有流派，主归属 + alsoSchool） |
| beisong/figures_importance.json | 本仓库内生成（由 beisong-cards-v18-5-final.html 内嵌 FIGURES_DATA 提取，已核对与线上 v18.8 页面完全一致） | 人物重要度 ★★★ 102 / ★★ 82 / ★ 14——已由 beisong_figures_v19_1.json 取代（★★★103/★★83/★14），文件保留备查，生成器不再读 |
| beisong/figures_classified_v17.json | goals/goal-6/files/jiaji-beisong-qingdan-jihua/ | 仅补人物生卒年与国别（v18.8 文件无此字段；已核对与网页 FIGURES_DATA 完全一致）——已由 beisong_figures_v19_1.json 取代，文件保留备查，生成器不再读 |
| beisong/portraits.json | study-app/portraits/portraits.json | 人物→肖像文件映射（137 张有图；图本身在 StudyApp/Portraits/） |
| tiyu/extract/zhuguan.json | tiyu-review/extract/ | 体育主观题 410 |
| tiyu/extract/tiankong-annotated.json | tiyu-review/extract/ | 体育填空/简答 1194 |
| tiyu/build/subchapters/panduant.json | tiyu-review/build/subchapters/ | 体育判断 208 |
| tiyu/build/subchapters/merged.json | tiyu-review/build/subchapters/ | 体育 21 科目 / 116 子章节结构 |
| tiyu/build/mindmap/mindmap_all.json | tiyu-review/build/mindmap/ | 体育 421 条长答案思维导图 |
| tiyu/build/gen_tiyu_fuxi.py | tiyu-review/build/ | 18 考点（K18，脚本用 ast 解析，不手抄） |

`SOURCES.json` 记录每个文件的 SHA256 与来源，用于核对快照是否与原文件一致。

## 网页内容改了之后怎么同步到 App（只用做这一步）

1. 把改好的源文件按上表覆盖到本目录同名文件（文件名不变）。
2. push 到 main（只推数据，不用改代码、不用手动改 revision）。
3. `.github/workflows/content.yml` 自动：重新生成 content.json → 与线上已发布
   的比对（忽略 revision / updatedAt 两个元数据字段）→ 内容真变了才把
   revision +1、提交回仓库并发布到 study-app/；内容没变则什么都不做。
   随后 `build.yml` 自动重编 IPA（内置快照也同步更新）。

注意：不要直接手改 `StudyApp/Resources/content.json` 或 `tools/revision.txt`，
那两个文件由工作流全权管理。
