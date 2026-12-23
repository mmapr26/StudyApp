#!/usr/bin/env python3
"""把网页版人体图谱 v12 产物改成 App 本地副本（AtlasModule/）。

用法：先把 v12 产物（index.html、assets/、favicon.svg、ATTRIBUTION.md、
models/atlas.json、models/body-*.bin）拷进 AtlasModule/，再跑本脚本。
脚本幂等：已打过补丁的文件再次运行不会重复注入。

本地副本与网页版的差异（只改加载与上报，不动数据/功能/画质口径）：
1. index.html 资源引用改相对路径（./assets/...），配合 atlasapp:// scheme。
2. JS 强制走未压缩 .bin 分片（a=!1&&...），彻底绕开 WKWebView 的
   DecompressionStream/Blob.stream 解压链——v2.9.0 图谱在 App 内停在
   #boot 遮罩 300 秒+、页面看门狗都不触发的头号嫌疑；包内因此不带
   .bin.gz（省约 32MB）。
3. DPR 上限 1.5（iPad 全屏帧缓冲约 -44%）、手机亦 1.5（v2.13.11 帧率优先口径：ProMotion 目标 60–120fps，
   无头软件 GL 实测 DPR2 帧率明显更低，清晰度让位于帧数）；
   模型几何与材质不变。
7. v2.13.11 覆盖层 atlas3d-overlay.js/.css（底栏五入口/逐层剥离/部位/
   器官球形排列/实验曲线/聚焦底栏/心脏中文名/帧率采样/分片预加载）：
   index.html 引用两行，文件本体随仓库维护、重拷网页产物时勿删。
4. 注入原生桥（atlas 通道）：上报 ready/进度/modelLoaded（canvas 出现
   且「N 个部件可见」>0）/点选结构/可见数变化（系统切换）/考试标注
   开关/bootError。只读 DOM 文本轮询，绝不做像素采样——旧本地副本
   每帧 drawImage 同步读回 WebGL canvas 取证，在软件 GL 下会串行化
   渲染管线，是当年 App 内卡死的另一嫌疑，本次去掉。
5. 页面看门狗超时 90s→60s，与原生 60s 超时对齐（原生独立计时，
   页面主线程真卡死时也能转错误态+重试，见 AtlasWebView.swift）。
6. 修全屏控件脚本的 MutationObserver 死循环（本次定位的卡死真凶）：
   ensureControls 每次被观察器唤起都无条件给全屏按钮 span 写
   textContent（同值也写）→ 产生 childList 变更 → 观察器再次唤起
   → 主线程被微任务饿死，React 挂载后一切 JS（分片请求、看门狗、
   桥上报）全部停摆，表现为停在 #boot 遮罩无限加载。改成同值不写。
   本地 headless Chromium + CDP Debugger.pause 实锤栈顶即
   syncLabels←ensureControls；WKWebView 同理。
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / "AtlasModule"

BRIDGE = """
<script>
// App 本地副本专用（网页版无此段）：原生桥上报，见 tools/atlas/patch_atlas_module.py。
(function(){
  var ready=false, lastVisible=-1, lastStructure='', lastPct=-1, lastExam='', t0=Date.now();
  function post(msg){ try{ window.webkit.messageHandlers.atlas.postMessage(msg); }catch(e){} }
  window.addEventListener('error',function(e){
    if(ready) return;
    var m=(e&&e.message)||'';
    if(!m && e.target && (e.target.src||e.target.href)) m='资源加载失败：'+(e.target.src||e.target.href);
    if(m) post({type:'bootError', message:String(m)});
  },true);
  window.addEventListener('unhandledrejection',function(e){
    if(ready) return;
    var r=e&&e.reason;
    post({type:'bootError', message:String(r&&r.message?r.message:'数据加载失败')});
  });
  window.__atlasDiag=function(m){ post({type:'diag', key:String(m)}); };
  post({type:'ready'});
  setInterval(function(){
    var text=(document.body&&document.body.innerText)||'';
    if(!ready){
      var pm=text.match(/(\\d{1,3})\\s*%/);
      if(pm){ var pct=+pm[1]; if(pct!==lastPct){ lastPct=pct; post({type:'progress', pct:pct}); } }
    }
    if(!ready){
      var root=document.getElementById('root');
      var pm2=text.match(/(\d{1,3})\s*%/);
      var vm2=text.match(/([\d,]+)\s*个部件可见/);
      post({type:'diag', key:'rs='+document.readyState+' root='+(root?root.childElementCount:-1)
        +' canvas='+document.querySelectorAll('canvas').length
        +' boot='+(document.getElementById('boot')?'y':'n')
        +' pct='+(pm2?pm2[1]:'-')+' vis='+(vm2?vm2[1]:'-')
        +' frames='+(window.__atlasFrames||0)+' t='+Math.round((Date.now()-t0)/1000)+'s'});
    }
    var vm=text.match(/([\\d,]+)\\s*个部件可见/);
    var visible=vm?parseInt(vm[1].replace(/,/g,''),10):(window.__atlasVisible||-1);
    var canvas=document.querySelector('.scene canvas');
    if(!ready && canvas && window.__atlasReady && visible>0){
      ready=true; lastVisible=visible;
      post({type:'modelLoaded', visible:visible});
    } else if(ready && visible>0 && visible!==lastVisible){
      lastVisible=visible;
      post({type:'visible', visible:visible});
    }
    var title=document.querySelector('.structure-title');
    var name=title?title.textContent.trim():'';
    if(name && name!==lastStructure){
      lastStructure=name;
      post({type:'structure', key:name});
    }
    var btns=document.querySelectorAll('button');
    for(var i=0;i<btns.length;i++){
      if(btns[i].textContent.indexOf('常见考试内容')>=0){
        var state=(' '+btns[i].className+' ').indexOf(' active ')>=0?'on':'off';
        if(state!==lastExam){ lastExam=state; if(ready) post({type:'exam', key:state}); }
        break;
      }
    }
  },500);
})();
</script>
"""


def patch_index() -> None:
    path = ROOT / "index.html"
    html = path.read_text(encoding="utf-8")
    for old, new in [
        ('href="/atlas/favicon.svg"', 'href="./favicon.svg"'),
        ('src="/atlas/assets/', 'src="./assets/'),
        ('href="/atlas/assets/', 'href="./assets/'),
        ("Date.now()-start>90000", "Date.now()-start>60000"),
        ("加载超时（超过 90 秒仍未完成）。请检查网络后重新加载。",
         "加载超时（超过 60 秒仍未完成）。请点重新加载。"),
    ]:
        if old in html:
            assert html.count(old) == 1, f"index.html 中 {old!r} 命中 {html.count(old)} 次"
            html = html.replace(old, new)
    # 6. MutationObserver 死循环修复：同值不写 DOM
    old_sync = (
        "b.setAttribute('aria-label', immersive?'退出全屏':'全屏');\n"
        "      b.title=immersive?'退出全屏':'全屏';\n"
        "      var s=b.querySelector('span'); if(s)s.textContent=immersive?'退出全屏':'全屏';"
    )
    new_sync = (
        "var label=immersive?'退出全屏':'全屏';\n"
        "      if(b.getAttribute('aria-label')!==label)b.setAttribute('aria-label',label);\n"
        "      if(b.title!==label)b.title=label;\n"
        "      var s=b.querySelector('span'); if(s&&s.textContent!==label)s.textContent=label;"
    )
    if old_sync in html:
        assert html.count(old_sync) == 1
        html = html.replace(old_sync, new_sync)
    else:
        assert "s.textContent!==label" in html, "syncLabels 代码没找到"
    # 7. v2.13.11 覆盖层引用（文件本体在 AtlasModule/ 随仓库维护）
    if "atlas3d-overlay" not in html:
        assert (ROOT / "atlas3d-overlay.js").exists(), "缺 atlas3d-overlay.js"
        assert (ROOT / "atlas3d-overlay.css").exists(), "缺 atlas3d-overlay.css"
        html = html.replace("</head>",
                            '<link rel="stylesheet" href="./atlas3d-overlay.css"/></head>', 1)
        html = html.replace("</body>",
                            '<script src="./atlas3d-overlay.js"></script></body>', 1)
    if "messageHandlers.atlas" not in html:
        assert "</body>" in html
        html = html.replace("</body>", BRIDGE + "</body>", 1)
    path.write_text(html, encoding="utf-8")
    print("index.html patched")


def patch_js() -> None:
    js_files = sorted((ROOT / "assets").glob("*.js"))
    assert len(js_files) == 1, js_files
    path = js_files[0]
    js = path.read_text(encoding="utf-8")
    # 2. 强制未压缩分片
    old = "a=!!r.gzip&&typeof DecompressionStream<`u`"
    if old in js:
        assert js.count(old) == 1
        js = js.replace(old, "a=!1&&typeof DecompressionStream<`u`")
    else:
        assert "a=!1&&typeof DecompressionStream" in js, "分片格式选择代码没找到"
    # 3. DPR 上限 1.5（v2.13.11 帧率优先口径，两处）
    for old, new in [
        ("Math.min(devicePixelRatio,innerWidth<768?1.5:2)",
         "Math.min(devicePixelRatio,1.5)"),
        ("Math.min(devicePixelRatio,t.clientWidth<768||t.clientHeight<600?1.5:2)",
         "Math.min(devicePixelRatio,t.clientWidth<768?2:1.5)"),
        ("Math.min(devicePixelRatio,1.5)",
         "Math.min(devicePixelRatio,1.5)"),
    ]:
        if old in js:
            js = js.replace(old, new)
    # 7. 加载阶段打点（原生诊断）：分片 fetch/建模起止经桥上报，
    # 失败时状态串能看到慢在哪一步；正常使用无可见影响。
    for old, new in [
        ("s=await Wx(await fetch(a?r.gzip:r.url,{signal:E.signal}),r.bytes,a)",
         "s=await Wx(await fetch(a?r.gzip:r.url,{signal:E.signal}),r.bytes,a);window.__atlasDiag&&window.__atlasDiag('fetched chunk '+t)"),
        ("CB.set(t,s),await xb(t,s,NS)",
         "CB.set(t,s),window.__atlasDiag&&window.__atlasDiag('building chunk '+t),await xb(t,s,NS),window.__atlasDiag&&window.__atlasDiag('built chunk '+t)"),
    ]:
        if old in js and new not in js:
            assert js.count(old) == 1, old
            js = js.replace(old, new)
    for old, new in [
        ("n||(a=!0,i=!0)","n||(a=!0,i=!0,window.__atlasReady=!0)"),
        ("r=e.parts.filter(e=>o.isolate?n.has(e.id):t.has(e.system)||n.has(e.id)),a=r.map(e=>e.id).join(`,`)+`:`+k.aspect.toFixed(3);",
         "r=e.parts.filter(e=>o.isolate?n.has(e.id):t.has(e.system)||n.has(e.id)),a=(window.__atlasVisible=r.length,r.map(e=>e.id).join(`,`)+`:`+k.aspect.toFixed(3));"),
        ("Ne=()=>{if(n)return;r=requestAnimationFrame(Ne);",
         "Ne=()=>{if(n)return;r=requestAnimationFrame(Ne);window.__atlasFrames=(window.__atlasFrames||0)+1;"),
    ]:
        if old in js and new not in js:
            assert js.count(old) == 1, old
            js = js.replace(old, new)
    path.write_text(js, encoding="utf-8")
    print(f"{path.name} patched")


def check_ascii() -> None:
    bad = [str(p) for p in ROOT.rglob("*") if not str(p.relative_to(ROOT)).isascii()]
    assert not bad, f"非 ASCII 文件名（IPA 侧载会乱码）：{bad}"
    bins = sorted((ROOT / "models").glob("body-*.bin"))
    gzs = sorted((ROOT / "models").glob("*.gz"))
    assert len(bins) == 15, f"body 分片应 15 个，实际 {len(bins)}"
    assert not gzs, f"包内不带 .gz：{gzs}"
    total = sum(p.stat().st_size for p in ROOT.rglob("*") if p.is_file())
    print(f"ASCII 检查通过；分片 15 个 .bin、无 .gz；AtlasModule 总计 {total/1e6:.1f}MB")


if __name__ == "__main__":
    if not ROOT.is_dir():
        sys.exit(f"找不到 {ROOT}，先把 v12 产物拷进来")
    patch_index()
    patch_js()
    check_ascii()
