# 背诵助手 StudyApp

教基背诵清单 + 学科体育复习，做进一个原生 iOS App 里。
**v2.4.5：全原生 SwiftUI，不包网页**，零第三方依赖；最低 iOS 16.0； iPhone + iPad 通用。

- **教基**：原生界面，4 部分 / 32 章 / 628 卡（总括 + 分层分点，易混 / 口诀，导图大纲，人物总表 200 位）
- **学科体育**：原生界面，21 科 / 116 子章节 / 1830 卡（18考点 / 客观题 / 判断 / 问答）
- **我的**：头像（相册选，存沙盒）、昵称、学习进度（本机勾选）、内容更新、工具入口、检查更新
- **v2.4.5 8 支笔补齐 + 工具条再缩小 + 全工具自测**：按 OwlLuna 的办法把笔补齐到 11 支——细线笔 .monoline（pencil.line，0.25–10，默认 2）、蜡笔 .crayon（scribble，2–30，默认 8）、水彩笔 .watercolor（drop.fill，2–30，默认 12）、书法笔（pencil.and.scribble，1–20，默认 5；芦苇笔 .reed 是 iOS 26+ 的墨水，iOS 18 上不显示，升级系统后自己出来；但 CI 的 Xcode 16.4 自带 iOS 18 SDK、没有 .reed 符号，现暂用钢笔墨水顶着，等 CI 升 Xcode 26 再接真芦苇笔）；细线笔也加「直线绘制」开关；工具条再缩小（条厚 40、按钮 32、图标 16/14、色点 20、间距 2、长度按内容贴合）；云端自测扩到 7 项——全墨水笔各落一笔（钢笔/细线笔/蜡笔/水彩笔/书法笔都在内）、橡皮擦了笔画数掉下来、套索能选中不闪退、工具条从把手拖到左上角不消失；笔画数断言改成“画完比画前涨了”（同一轮各测试共用一张卡，笔迹会留着，断言绝对 0 会误报，v2.4.4 第二轮就栽在这）。压感粗细只能真 Pencil 上验，模拟器手指拖不出来；套索圈选要靠手指画闭合圈，XCTest 只能画直线，圈选本身也在真机上验。
- **v2.4.4 钢笔（照 OwlLuna 的办法）**：工具条加第 7 支笔「钢笔」，PKInkingTool(.fountainPen)，压感粗细变化是墨水类型自带的——备忘录/自由笔记同款 PencilKit 引擎，不是备忘录独有；图标照 OwlLuna 用 paintbrush.pointed；粗细 1–20、默认 5、独立设置（粗细/浓度/颜色/直线绘制/稳定性），和别的笔一样存本机；云端自测加第 4 项（切钢笔落一笔，笔画数 ≥ 1）。压感粗细只能真 Pencil 上验，模拟器手指拖不出来。注意：钢笔/细线笔/水彩/蜡笔是 iOS 17 才有的墨水（PencilKit 内容版本 2），iOS 16 上回退成圆珠笔；用户在 iOS 18 上，走的是真钢笔。
- **v2.4.3 写字根治 + 工具条改小 + 云端自测**：画布不再嵌在 ScrollView 里，改成盖在滚动视图上面的独立层（触摸不再经过滚动视图；滚动偏移同步，墨迹对齐正文）；工具条收小（条厚 48、按钮 36、图标 18/16、色点 24），拖动离边 48pt 内吸附、位置夹到屏内（拖出屏外就消失的 bug 根治）；每次 push 先在云端 iPad 模拟器里跑 UI 测试（启动、落笔出墨、工具条拖动），过了才发版。
- **v2.4.2 画质（方案 A，用户拍板）**：详情页正文全部换宋体 Songti SC（系统自带衬线体，笔画有粗细对比，质感像纸质书），字重 600；“例：”和次要文字换宋体 600、深灰（只比正文浅一级）、字号提到 14；小字下限提到 14；标题/标签/蓝色小字保持黑体。
- **v2.4.1 修三件事（用户视频报障）**：①不能写——真凶是外层 ScrollView 扣触摸，标注时 delaysContentTouches=false + pan 最少 2 指（单指/单笔写字、双指滚动）；②设置面板跑到页面上方被顶边裁——不用系统 popover，改自定义悬浮面板贴着工具条放，点外面空白处关；③字体/工具像素调到最高——字号一次性切到“特大”（1.25×，App 内最大档），工具条图标放大一档（工具 17→21pt、色点 26→30、按钮 36→44、条厚 52→60）。
- **v2.4.0 标注升级**：每支笔独立设置（粗细/浓度/颜色/线型/直线绘制/稳定性），点工具再点一下弹设置面板（GoodNotes 式），设置存本机；橡皮三档（笔画/精确/圈选）+ 仅擦荧光笔 + 擦除胶带 + 压感橡皮 + 清除整页；覆盖层（文本框/形状/图片/点线虚线笔画），可点选拖动改大小；标注后阅读态也展示墨迹和覆盖层，目录有“已标注”标记。稳定性与压感橡皮是近似版（系统没接口，iOS 27 才有）：稳定性收笔后平滑重建，压感橡皮自研像素擦、半径跟笔力走；自动取消选择 iOS 18 做不了（切工具或点空白处选区本来就没了）。
- **v2.3.1 标注修复**：教基/体育详情页点「编辑」改文字（字段级本机覆盖，只存本机不写回网页，点「已编辑」看原文对比/恢复原文）；iPad 上点了编辑进「标注」段，在卡片上写涂，自定义竖排工具条（画笔/荧光笔/橡皮/套索/尺子/颜色/撤销重做），点了编辑后才出现，可拖到上下左右四边。v2.3.1 修了“落笔不出墨”：画布改 anyInput，Apple Pencil / 手指 / 第三方手写笔都能画（v2.3.0 的 pencilOnly 只认已配对的 Apple Pencil），并止住落笔中途重设工具打断笔画；标注模式下单指是画画，滚动用双指拖动或退出标注。自测功能已删除（真机上一直没用）。

## 内容同步（content.json）

内容不在代码里，在 `content.json` 里：
- App 内置一份快照（`StudyApp/Resources/content.json`），首装离线也能全量背，不是示例内容。
- 网页/资料改了 → 把 `tools/revision.txt` 里的数字 +1 → 重新跑 `tools/build_content.py` 生成新 `content.json` → 推 main 发布。
- App 启动时静默查一次，「我的」页点一下「检查内容更新」，有新 revision 就下载替换，旧版留作回滚；失败静默，继续用本地版。
- 改代码、改功能才需要下新安装包。

数据源（只读，不改原文件）：
- 教基：`beisong-data-v20-0.json`（v20 正文）+ `beisong_mindmap_v20_0.json`（492 条分点版）
- 体育：`tiyu-review/extract/` + `build/subchapters/` + `build/mindmap/mindmap_all.json`
- 人物：`beisong_figures_v19_1.json`（200 位总表，西蒙拆 3 条）+ `figures_classified_v18_8.json`（7 大类/34 子类/分类补充）+ `figures_schools_v18_8.json`（17 流派组）+ 肖像（137 张，`StudyApp/Portraits/`）

生成器：`tools/build_content.py`（跑完自带校验：628 / 1830 / 200，缺一不可）。

## App 更新（半自动）

- 启动时自动检查一次新版，有新版弹个轻提示（每个版本只弹一次），点一下下载 .ipa → 分享到 SideStore 安装。
- 「我的」页随时可以手动点「检查更新」。
- 7 天证书有效期到了，在 SideStore 里点一下「刷新」续期，不用连电脑。

## 发布流程（全自动）

推 `main` → GitHub Actions 云端编译（免签名 .ipa）→ 自动把 `.ipa` + `version.json` + `content.json`
推到公开仓库 `mmapr26.github.io` 的 `study-app/` 目录。不用手动拿包、不用手动上传。

需要仓库 Secret：`GH_PAGES_TOKEN`（有 repo 写权限的 PAT）。

## 发新版

1. 只改内容：改数据源 → 把 `tools/revision.txt` 里的数字 +1 → 跑 `tools/build_content.py` → 提交推 `main`。
2. 改代码：改 `StudyApp.xcodeproj/project.pbxproj` 里的 `MARKETING_VERSION`（和 `CURRENT_PROJECT_VERSION` 一起改），否则 App 端比对版本号看不到新版。
3. 提交并推 `main`，等 Actions 跑完（约几分钟）。
4. 核对 https://mmapr26.github.io/study-app/version.json 里的版本号和 .ipa 链接，
   以及 https://mmapr26.github.io/study-app/content.json 的 revision。

## iPhone / iPad

- iPhone：单列 + 底部标签栏。
- iPad：双栏（左侧目录 + 右侧内容），用 `horizontalSizeClass` 分支；我的页内容居中、最大宽 680pt。
- 两套布局分别验收，不要指望自动适配。
- 同步规则（用户立规）：以后改网页的同时，按软件兼容性同步到软件上，必须兼容 iPad 尺寸，相当于手机和平板两个版本。

## 文件

| 文件 | 说明 |
| --- | --- |
| `StudyApp/StudyAppApp.swift` | App 入口、三个共享 Store 的组装 |
| `StudyApp/ContentView.swift` | 底部 3 个 tab |
| `StudyApp/Models.swift` | content.json 的全部数据模型 |
| `StudyApp/ContentStore.swift` | 内容加载（内置快照 / 缓存 / 远端拉取 / 回滚） |
| `StudyApp/ProgressStore.swift` | 学习进度：本机勾选，存 Documents/progress.json |
| `StudyApp/BeisongView.swift` | 教基：章节列表、卡片列表、卡片详情、导图大纲、搜索 |
| `StudyApp/TiyuView.swift` | 体育：科目、子章节、卡片列表、卡片详情、搜索 |
| `StudyApp/FiguresView.swift` | 人物总表：时间线 / 分类、人物详情、肖像 |
| `StudyApp/CardViews.swift` | 共享小组件：星级、勾选、分点答案、易错点、肖像 |
| `StudyApp/CardPager.swift` | 卡片详情翻页器（教基/体育/人物）+ v2.3.0 编辑入口 |
| `StudyApp/CardOverridesStore.swift` | v2.3.0 文字覆盖 + Pencil 墨迹（本机覆盖层，Documents/overrides.json + annotations/）；v2.4.0 加覆盖层 JSON + 贴纸图 |
| `StudyApp/PencilCanvasView.swift` | v2.3.0 Pencil 画布（PencilKit）+ 自定义竖排工具条；v2.4.0 每支笔独立设置 + 设置面板 + 直线/平滑/橡皮三档/自定义擦除；v2.4.1 标注时 ScrollView 触摸配置 + 自定义悬浮面板 + 工具条放大 |
| `StudyApp/AnnotationOverlay.swift` | v2.4.0 覆盖层（文本框/形状/图片/虚线笔画）+ 阅读态墨迹展示 + 插入/擦除拦截层 |
| `StudyApp/CardEditSheet.swift` | v2.3.0 文字编辑表单 + 已编辑原文对比/恢复 |
| `StudyApp/ProfileView.swift` | 我的页 |
| `StudyApp/AvatarStore.swift` / `PhotoPicker.swift` | 头像存取、相册选图 |
| `StudyApp/UpdateChecker.swift` | 检查更新（手动 + 启动自动一次） |
| `StudyApp/Theme.swift` | 配色（浅色白底蓝字 / 深色自动变深灰） |
| `StudyApp/Resources/content.json` | 内置内容快照（生成器产物，不要手改） |
| `StudyApp/Portraits/` | 137 张人物肖像（有可靠来源的才有，没有的不编） |
| `tools/build_content.py` | 内容生成器（教基 + 体育 + 人物 → content.json） |
| `.github/workflows/build.yml` | 云端编译 + 自动发布到 github.io |
| `version.json` | 版本文件模板（发布时由工作流重写） |
| `USER_GUIDE.md` | 给用户的操作说明（装机、更新、同步） |

## 局限（先说死）

- 本机没有 Mac/Xcode，工程没有在本地编译过；云端编译结果才是能不能编过的证明。
  编译失败时按 Actions 日志改。
- App 自己不能替换自己：更新安装那一步必须由 SideStore（或 Sideloadly）做。
- 免费 Apple ID 签名 7 天过期，续期在 SideStore 里点刷新。
- 免费号最多同时装 3 个 App：LUTix + StudyApp + SideStore 已占满，没有余量。
- 勾选进度存在 App 本机，和网页 localStorage 不是同一份；覆盖安装保留，删除重装清空。
- 文字编辑与 Pencil 标注也只存本机（不写回网页、不进 content.json）；换手机或删 App 会丢，内容更新后 id 不变的卡改动还在。
- 体育有 5 张卡的答案在原资料里就是空的（和网页上一样），App 里照实显示，不编答案。

<!-- CI rerun trigger 2026-12-24b v2.13.11 -->
