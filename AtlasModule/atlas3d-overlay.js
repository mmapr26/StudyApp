/* v2.13.11 自由笔记式 3D 医学模型体验覆盖层（App 本地副本专用）。
   在既有图谱（BodyParts3D 2,234 部件/15 系统，CC BY 4.0）之上补：
   底栏五入口（搜索/层次/部位/器官/实验）、左侧逐层剥离滑杆（含 X 光透视档）、
   部位卡片、器官单模型（心脏/肺与气道 + 示意生理曲线）、球形/列表排列切换、
   单结构聚焦底栏（聚焦/单独观察/隐藏）、心脏等结构中文名补译。
   驱动方式：点击既有系统开关与搜索结果，不改模型数据；同值不写 DOM，
   避免 MutationObserver 死循环（v2.13.5 教训）。 */
(function () {
  'use strict';
  if (window.__atlas3dInstalled) return;
  window.__atlas3dInstalled = true;
  var params = new URLSearchParams(location.search);
  var embed = params.get('embed'); // 卡片页嵌入：只留模型+标签
  function post(msg) { try { window.webkit.messageHandlers.atlas.postMessage(msg); } catch (e) {} }

  /* ---------- 中文名补译（既有词典缺心脏腔室/瓣膜/主要内脏） ---------- */
  var ZH = {
    'heart': '心脏', 'cavity of right ventricle': '右心室', 'cavity of left ventricle': '左心室',
    'cavity of right atrium': '右心房', 'cavity of left atrium': '左心房',
    'wall of ventricle': '心室壁', 'wall of right atrium': '右心房壁', 'wall of left atrium': '左心房壁',
    'anterior leaflet of mitral valve': '二尖瓣前叶', 'posterior leaflet of mitral valve': '二尖瓣后叶',
    'anterior leaflet of tricuspid valve': '三尖瓣前叶', 'posterior leaflet of tricuspid valve': '三尖瓣后叶',
    'septal leaflet of tricuspid valve': '三尖瓣隔叶',
    'anterior cusp of aortic valve': '主动脉瓣前半月瓣', 'right posterior cusp of aortic valve': '主动脉瓣右后半月瓣',
    'left posterior cusp of aortic valve': '主动脉瓣左后半月瓣',
    'anterior cusp of pulmonary valve': '肺动脉瓣前半月瓣', 'right anterior cusp of pulmonary valve': '肺动脉瓣右前半月瓣',
    'left anterior cusp of pulmonary valve': '肺动脉瓣左前半月瓣',
    'ascending aorta': '升主动脉', 'arch of aorta': '主动脉弓', 'descending aorta': '降主动脉',
    'abdominal aorta': '腹主动脉', 'pulmonary trunk': '肺动脉干',
    'superior vena cava': '上腔静脉', 'inferior vena cava': '下腔静脉',
    'right lung': '右肺', 'left lung': '左肺', 'trachea': '气管', 'diaphragm': '膈肌',
    'liver': '肝', 'stomach': '胃', 'pancreas': '胰腺', 'spleen': '脾',
    'right kidney': '右肾', 'left kidney': '左肾', 'kidney': '肾', 'urinary bladder': '膀胱',
    'esophagus': '食管', 'small intestine': '小肠', 'large intestine': '大肠',
    'brain': '脑', 'spinal cord': '脊髓', 'skull': '颅骨', 'vertebral column': '脊柱',
    'femur': '股骨', 'tibia': '胫骨', 'fibula': '腓骨', 'patella': '髌骨',
    'humerus': '肱骨', 'radius': '桡骨', 'ulna': '尺骨', 'scapula': '肩胛骨',
    'clavicle': '锁骨', 'sternum': '胸骨', 'pelvis': '骨盆'
  };
  function zhOf(en) { return ZH[String(en || '').trim().toLowerCase()] || null; }
  function translateDom() {
    document.querySelectorAll('.structure-title,.part-label,.part-hover,.search-result-name').forEach(function (el) {
      var t = el.textContent.trim(), z = zhOf(t);
      if (z && t !== z) el.textContent = z;
    });
  }

  /* ---------- 逐层剥离：档位 -> 可见系统集合（开关 aria-label「显示X」） ---------- */
  var SYS = ['骨骼系统', '肌肉系统', '心脏', '感觉器', '动脉系统', '静脉系统', '神经系统',
    '呼吸系统', '消化系统', '泌尿系统', '淋巴系统', '内分泌系统', '生殖系统', '皮肤', '结缔组织'];
  var PEELS = [
    { name: '皮肤', on: ['皮肤', '肌肉系统', '骨骼系统'] },
    { name: '肌肉', on: ['肌肉系统', '骨骼系统'] },
    { name: '内脏', on: ['骨骼系统', '心脏', '呼吸系统', '消化系统', '泌尿系统', '内分泌系统', '淋巴系统'] },
    { name: '血管神经', on: ['心脏', '动脉系统', '静脉系统', '神经系统'] },
    { name: '骨骼', on: ['骨骼系统'] },
    { name: 'X光', on: ['骨骼系统', '动脉系统', '神经系统'], xray: true }
  ];
  var peelLevel = 1;
  function switches() {
    var map = {};
    document.querySelectorAll('[role="switch"][aria-label^="显示"]').forEach(function (s) {
      map[s.getAttribute('aria-label').slice(2)] = s;
    });
    return map;
  }
  function applyPeel(level, silent) {
    peelLevel = Math.max(0, Math.min(PEELS.length - 1, level | 0));
    var want = PEELS[peelLevel].on, map = switches(), missing = false;
    SYS.forEach(function (name) {
      var s = map[name]; if (!s) { missing = true; return; }
      var checked = s.getAttribute('aria-checked') === 'true';
      if (checked !== (want.indexOf(name) >= 0)) s.click();
    });
    document.body.classList.toggle('atlas3d-xray', !!PEELS[peelLevel].xray);
    var slider = document.getElementById('atlas3d-peel');
    if (slider && +slider.value !== 5 - peelLevel) slider.value = 5 - peelLevel;
    var label = document.getElementById('atlas3d-peel-name');
    if (label && label.textContent !== PEELS[peelLevel].name) label.textContent = PEELS[peelLevel].name;
    if (!silent) post({ type: 'peel', key: PEELS[peelLevel].name, level: peelLevel });
    return !missing;
  }

  /* ---------- 结构聚焦：借既有搜索（中文/英文名）点选定位高亮 ---------- */
  var focusQueue = [], focusing = false;
  function focusStructure(query) {
    focusQueue.push(query);
    if (!focusing) nextFocus();
  }
  function nextFocus() {
    var query = focusQueue.shift();
    if (!query) { focusing = false; return; }
    focusing = true;
    var tries = 0;
    (function attempt() {
      var input = document.querySelector('.search-panel input');
      if (!input) {
        var btn = document.querySelector('button[aria-label="搜索解剖结构"]');
        if (btn) btn.click();
        if (++tries < 20) return setTimeout(attempt, 300);
        return nextFocus();
      }
      var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
      setter.call(input, query);
      input.dispatchEvent(new Event('input', { bubbles: true }));
      setTimeout(function () {
        var items = document.querySelectorAll('.anatomy-search-results [role="option"], .anatomy-search-results li, .anatomy-search-results button');
        var target = null, q = query.toLowerCase();
        items.forEach(function (it) {
          var en = it.querySelector('.search-result-en');
          var name = (en ? en.textContent : it.textContent).trim().toLowerCase();
          if (!target && name === q) target = it;
        });
        if (!target && items.length) target = items[0];
        if (target) target.click();
        post({ type: 'focus', key: zhOf(query) || query });
        setTimeout(nextFocus, 600);
      }, 700);
    })();
  }

  /* ---------- 结构目录（考试向精选，均已核对存在于 atlas.json 概念表） ---------- */
  var GROUPS = [
    ['心脏', [['右心房', 'cavity of right atrium'], ['右心室', 'cavity of right ventricle'],
      ['左心房', 'cavity of left atrium'], ['左心室', 'cavity of left ventricle'],
      ['二尖瓣', 'anterior leaflet of mitral valve'], ['三尖瓣', 'anterior leaflet of tricuspid valve'],
      ['主动脉瓣', 'anterior cusp of aortic valve'], ['肺动脉瓣', 'anterior cusp of pulmonary valve'],
      ['升主动脉', 'ascending aorta'], ['主动脉弓', 'arch of aorta'], ['肺动脉干', 'pulmonary trunk'],
      ['上腔静脉', 'superior vena cava'], ['下腔静脉', 'inferior vena cava']]],
    ['骨骼', [['颅骨', 'skull'], ['脊柱', 'vertebral column'], ['锁骨', 'clavicle'], ['肩胛骨', 'scapula'],
      ['胸骨', 'sternum'], ['肱骨', 'humerus'], ['桡骨', 'radius'], ['尺骨', 'ulna'],
      ['骨盆', 'pelvis'], ['股骨', 'femur'], ['髌骨', 'patella'], ['胫骨', 'tibia'], ['腓骨', 'fibula']]],
    ['肌肉', [['三角肌', 'left deltoid'], ['肱二头肌', 'long head of left biceps brachii'],
      ['肱三头肌', 'long head of left triceps brachii'], ['胸大肌', 'left pectoralis major'],
      ['背阔肌', 'left latissimus dorsi'], ['斜方肌', 'left trapezius'], ['腹直肌', 'left rectus abdominis'],
      ['臀大肌', 'left gluteus maximus'], ['股四头肌', 'left rectus femoris'],
      ['股二头肌', 'long head of left biceps femoris'], ['腓肠肌', 'medial head of left gastrocnemius'],
      ['比目鱼肌', 'left soleus'], ['膈肌', 'diaphragm']]],
    ['内脏', [['右肺', 'right lung'], ['左肺', 'left lung'], ['气管', 'trachea'], ['食管', 'esophagus'],
      ['肝', 'liver'], ['胃', 'stomach'], ['胰腺', 'pancreas'], ['脾', 'spleen'],
      ['小肠', 'small intestine'], ['大肠', 'large intestine'], ['右肾', 'right kidney'],
      ['左肾', 'left kidney'], ['膀胱', 'urinary bladder']]],
    ['神经', [['脑', 'brain'], ['脊髓', 'spinal cord']]]
  ];
  var REGIONS = [
    ['头颈', 'skull', 4], ['胸部', 'heart', 2], ['腹部与骨盆', 'liver', 2],
    ['手臂与手', 'humerus', 1], ['腿部与足', 'femur', 1], ['背部', 'vertebral column', 1]
  ];
  var ORGANS = [
    ['心脏', 'heart', 3], ['右肺', 'right lung', 2], ['左肺', 'left lung', 2], ['肝', 'liver', 2],
    ['胃', 'stomach', 2], ['右肾', 'right kidney', 2], ['脑', 'brain', 3], ['股骨', 'femur', 4],
    ['脊柱', 'vertebral column', 4], ['膀胱', 'urinary bladder', 2], ['脾', 'spleen', 2], ['胰腺', 'pancreas', 2]
  ];

  /* ---------- DOM 搭建 ---------- */
  var root = document.createElement('div');
  root.id = 'atlas3d-root';
  root.innerHTML =
    '<div class="atlas3d-rail" id="atlas3d-rail">' +
      '<span class="atlas3d-rail-title">层次</span>' +
      '<input id="atlas3d-peel" type="range" min="0" max="5" step="1" value="4" aria-label="逐层剥离">' +
      '<span class="atlas3d-peel-name" id="atlas3d-peel-name">肌肉</span></div>' +
    '<nav class="atlas3d-dock" aria-label="3D模型入口">' +
      ['搜索', '层次', '部位', '器官', '实验'].map(function (n) {
        return '<button type="button" data-entry="' + n + '" aria-label="' + n + '">' + n + '</button>';
      }).join('') + '</nav>' +
    '<div class="atlas3d-chip" id="atlas3d-chip"><span class="atlas3d-chip-name" id="atlas3d-chip-name"></span>' +
      '<button type="button" data-chip="focus">聚焦</button>' +
      '<button type="button" data-chip="isolate">单独观察</button>' +
      '<button type="button" data-chip="hide">隐藏</button>' +
      '<button type="button" data-chip="label" aria-label="标签开关" aria-pressed="true">标签</button></div>' +
    '<section class="atlas3d-panel" id="atlas3d-panel" aria-label="结构面板">' +
      '<div class="atlas3d-panel-head"><b id="atlas3d-panel-title">结构</b>' +
      '<input id="atlas3d-search" type="search" placeholder="搜结构，如：右心室" aria-label="搜索结构列表">' +
      '<button type="button" id="atlas3d-panel-close" aria-label="关闭面板">×</button></div>' +
      '<div class="atlas3d-mode" id="atlas3d-mode">' +
        '<button type="button" data-mode="sphere" aria-pressed="true">球形排列</button>' +
        '<button type="button" data-mode="list" aria-pressed="false">列表排列</button></div>' +
      '<div class="atlas3d-sphere" id="atlas3d-sphere" aria-label="球形排列菜单"></div>' +
      '<div class="atlas3d-list" id="atlas3d-list"></div></section>' +
    '<section class="atlas3d-lab" id="atlas3d-lab" aria-label="生理实验">' +
      '<div class="atlas3d-lab-head"><b>实验 · 生理曲线（示意）</b>' +
      '<button type="button" id="atlas3d-lab-close" aria-label="关闭实验">×</button></div>' +
      '<div class="atlas3d-lab-row"><span>心率</span><b>72 次/分</b>' +
      '<button type="button" data-lab="heart">心脏模型</button></div>' +
      '<canvas id="atlas3d-ecg" width="520" height="110"></canvas>' +
      '<div class="atlas3d-lab-row"><span>呼吸</span><b>12 次/分</b>' +
      '<button type="button" data-lab="lung">肺与气道</button></div>' +
      '<canvas id="atlas3d-breath" width="520" height="110"></canvas>' +
      '<div class="atlas3d-lab-row"><span>心脏分区</span>' +
      '<button type="button" data-heart="surface" aria-pressed="true">表面细节</button>' +
      '<button type="button" data-heart="zones" aria-pressed="false">解剖分区</button></div>' +
      '<div class="atlas3d-list" id="atlas3d-heart-list"></div></section>';
  document.body.appendChild(root);
  if (embed) document.body.classList.add('atlas3d-embed');

  var panel = document.getElementById('atlas3d-panel');
  var listEl = document.getElementById('atlas3d-list');
  var sphereEl = document.getElementById('atlas3d-sphere');
  var panelTitle = document.getElementById('atlas3d-panel-title');
  var searchInput = document.getElementById('atlas3d-search');
  var modeEl = document.getElementById('atlas3d-mode');
  var panelKind = 'organs', arrangeMode = 'sphere';

  function itemButton(zh, en, peel) {
    return '<button type="button" class="atlas3d-item" data-en="' + en + '" data-peel="' + (peel == null ? '' : peel) + '">' +
      '<span class="atlas3d-item-zh">' + zh + '</span><span class="atlas3d-item-en">' + en + '</span></button>';
  }
  function renderList() {
    var q = (searchInput.value || '').trim().toLowerCase();
    var html = '';
    if (panelKind === 'regions') {
      html = '<div class="atlas3d-cards">' + REGIONS.filter(function (r) {
        return !q || r[0].indexOf(q) >= 0;
      }).map(function (r) {
        return '<button type="button" class="atlas3d-card" data-en="' + r[1] + '" data-peel="' + r[2] + '">' + r[0] + '</button>';
      }).join('') + '</div>';
    } else {
      GROUPS.forEach(function (g) {
        var items = g[1].filter(function (it) {
          return !q || it[0].indexOf(q) >= 0 || it[1].indexOf(q) >= 0;
        });
        if (!items.length) return;
        html += '<div class="atlas3d-group">' + g[0] + '</div>' + items.map(function (it) {
          return itemButton(it[0], it[1], g[0] === '心脏' ? 3 : g[0] === '骨骼' ? 4 : g[0] === '肌肉' ? 1 : 2);
        }).join('');
      });
    }
    listEl.innerHTML = html || '<div class="atlas3d-empty">没有匹配的结构，换个关键词试试。</div>';
  }
  /* 球形排列：结构分布在球面，拖动旋转挑选，点击聚焦 */
  var sphereAngle = 0;
  function renderSphere() {
    sphereEl.innerHTML = ORGANS.map(function (o, i) {
      return '<button type="button" class="atlas3d-orb" data-en="' + o[1] + '" data-peel="' + o[2] +
        '" data-i="' + i + '">' + o[0] + '</button>';
    }).join('');
    layoutSphere();
  }
  function layoutSphere() {
    var n = ORGANS.length, R = Math.min(sphereEl.clientWidth, 260) / 2 - 34;
    sphereEl.querySelectorAll('.atlas3d-orb').forEach(function (el, i) {
      var phi = Math.acos(1 - 2 * (i + 0.5) / n);           // 纬度
      var theta = sphereAngle + i * 2.399963;               // 黄金角经度
      var x = Math.sin(phi) * Math.sin(theta), y = Math.cos(phi), z = Math.sin(phi) * Math.cos(theta);
      var s = 0.62 + 0.38 * ((z + 1) / 2);
      el.style.transform = 'translate(-50%,-50%) translate(' + (x * R) + 'px,' + (y * R * 0.82) + 'px) scale(' + s + ')';
      el.style.opacity = String(0.55 + 0.45 * ((z + 1) / 2));
      el.style.zIndex = String(Math.round((z + 1) * 10));
    });
  }
  var dragX = null;
  sphereEl.addEventListener('pointerdown', function (e) { dragX = e.clientX; });
  sphereEl.addEventListener('pointermove', function (e) {
    if (dragX == null) return;
    sphereAngle += (e.clientX - dragX) * 0.012; dragX = e.clientX; layoutSphere();
  });
  ['pointerup', 'pointercancel', 'pointerleave'].forEach(function (t) {
    sphereEl.addEventListener(t, function () { dragX = null; });
  });

  function setArrange(mode) {
    arrangeMode = mode;
    modeEl.querySelectorAll('button').forEach(function (b) {
      b.setAttribute('aria-pressed', String(b.dataset.mode === mode));
    });
    var sphere = mode === 'sphere' && panelKind === 'organs';
    sphereEl.style.display = sphere ? 'block' : 'none';
    listEl.style.display = sphere ? 'none' : 'block';
    if (sphere) { renderSphere(); post({ type: 'arrange', key: 'sphere' }); }
    else post({ type: 'arrange', key: 'list' });
  }
  function openPanel(kind) {
    panelKind = kind;
    panelTitle.textContent = kind === 'regions' ? '部位' : '器官与结构';
    modeEl.style.display = kind === 'organs' ? 'flex' : 'none';
    panel.classList.add('show');
    renderList(); setArrange(arrangeMode);
  }
  function closePanel() { panel.classList.remove('show'); }

  document.getElementById('atlas3d-peel').addEventListener('input', function (e) { applyPeel(5 - +e.target.value); });
  document.getElementById('atlas3d-panel-close').addEventListener('click', closePanel);
  searchInput.addEventListener('input', renderList);
  modeEl.addEventListener('click', function (e) {
    var b = e.target.closest('button[data-mode]'); if (b) setArrange(b.dataset.mode);
  });
  root.addEventListener('click', function (e) {
    var entry = e.target.closest('button[data-entry]');
    if (entry) {
      var name = entry.dataset.entry;
      document.querySelectorAll('.atlas3d-dock button').forEach(function (b) {
        b.setAttribute('aria-pressed', String(b === entry));
      });
      if (name === '搜索') {
        closePanel();
        var sb = document.querySelector('button[aria-label="搜索解剖结构"]'); if (sb) sb.click();
      } else if (name === '层次') {
        closePanel(); applyPeel((peelLevel + 1) % PEELS.length);
      } else if (name === '部位') openPanel('regions');
      else if (name === '器官') openPanel('organs');
      else if (name === '实验') { closePanel(); openLab(); }
      post({ type: 'entry', key: name });
      return;
    }
    var item = e.target.closest('[data-en]');
    if (item && root.contains(item)) {
      if (item.dataset.peel !== '') applyPeel(+item.dataset.peel);
      focusStructure(item.dataset.en);
      closePanel();
    }
  });

  /* ---------- 单结构聚焦底栏 ---------- */
  var chip = document.getElementById('atlas3d-chip');
  var chipName = document.getElementById('atlas3d-chip-name');
  var lastStructureEn = '';
  chip.addEventListener('click', function (e) {
    var b = e.target.closest('button[data-chip]'); if (!b) return;
    if (b.dataset.chip === 'focus' && lastStructureEn) focusStructure(lastStructureEn);
    if (b.dataset.chip === 'isolate') {
      var iso = document.querySelector('.detail-actions .primary-action');
      if (iso) iso.click();
      post({ type: 'isolate', key: chipName.textContent });
    }
    if (b.dataset.chip === 'hide') {
      var clear = document.querySelector('.detail-actions .secondary-action');
      if (clear) clear.click();
      chip.classList.remove('show'); document.body.classList.remove('atlas3d-chip-show');
      post({ type: 'hide', key: chipName.textContent });
    }
    if (b.dataset.chip === 'label') {
      var off = document.body.classList.toggle('atlas3d-labels-off');
      b.setAttribute('aria-pressed', String(!off));
      post({ type: 'label', key: off ? 'off' : 'on' });
    }
  });

  /* ---------- 实验：示意生理曲线（心率 72/分、呼吸 12/分）+ 心脏分区 ---------- */
  var lab = document.getElementById('atlas3d-lab'), labTimer = null;
  var HEART_SURFACE = [['心室壁', 'wall of ventricle'], ['升主动脉', 'ascending aorta'],
    ['肺动脉干', 'pulmonary trunk'], ['上腔静脉', 'superior vena cava'], ['下腔静脉', 'inferior vena cava']];
  var HEART_ZONES = GROUPS[0][1].slice(0, 8);
  function renderHeartList(zones) {
    document.getElementById('atlas3d-heart-list').innerHTML =
      (zones ? HEART_ZONES : HEART_SURFACE).map(function (it) { return itemButton(it[0], it[1], 3); }).join('');
  }
  function drawCurve(canvas, t, kind) {
    var ctx = canvas.getContext('2d'), W = canvas.width, H = canvas.height;
    ctx.clearRect(0, 0, W, H);
    ctx.strokeStyle = 'rgba(47,125,110,.25)'; ctx.lineWidth = 1;
    for (var gx = 0; gx < W; gx += 26) { ctx.beginPath(); ctx.moveTo(gx, 0); ctx.lineTo(gx, H); ctx.stroke(); }
    ctx.strokeStyle = kind === 'ecg' ? '#d64541' : '#2f7d6e'; ctx.lineWidth = 2.5; ctx.beginPath();
    for (var x = 0; x < W; x++) {
      var sec = t - (W - x) / W * 4, y;
      if (kind === 'ecg') {
        var p = (sec * 72 / 60) % 1;
        y = p < 0.1 ? Math.sin(p / 0.1 * Math.PI) * 0.12
          : p < 0.16 ? -0.18 : p < 0.22 ? 1 : p < 0.28 ? -0.28
          : p < 0.55 ? Math.sin((p - 0.28) / 0.27 * Math.PI) * 0.3 : 0;
      } else y = Math.sin(sec * 12 / 60 * Math.PI * 2) * 0.8;
      var py = H * 0.62 - y * H * 0.5;
      x === 0 ? ctx.moveTo(x, py) : ctx.lineTo(x, py);
    }
    ctx.stroke();
  }
  function openLab() {
    lab.classList.add('show'); renderHeartList(false);
    if (labTimer) return;
    var t0 = performance.now();
    (function frame(now) {
      if (!lab.classList.contains('show')) { labTimer = null; return; }
      var t = (now - t0) / 1000;
      drawCurve(document.getElementById('atlas3d-ecg'), t, 'ecg');
      drawCurve(document.getElementById('atlas3d-breath'), t, 'breath');
      labTimer = requestAnimationFrame(frame);
    })(t0);
    post({ type: 'lab', key: 'open' });
  }
  document.getElementById('atlas3d-lab-close').addEventListener('click', function () { lab.classList.remove('show'); });
  lab.addEventListener('click', function (e) {
    var b = e.target.closest('button[data-lab]');
    if (b) {
      if (b.dataset.lab === 'heart') { applyPeel(3); focusStructure('heart'); }
      else { applyPeel(2); focusStructure('right lung'); }
      lab.classList.remove('show');
    }
    var h = e.target.closest('button[data-heart]');
    if (h) {
      lab.querySelectorAll('button[data-heart]').forEach(function (x) {
        x.setAttribute('aria-pressed', String(x === h));
      });
      renderHeartList(h.dataset.heart === 'zones');
    }
  });

  /* ---------- 选中结构同步到聚焦底栏 + 中文补译 ---------- */
  var lastTitle = '';
  setInterval(function () {
    translateDom();
    var title = document.querySelector('.structure-title');
    var name = title ? title.textContent.trim() : '';
    var enEl = document.querySelector('.structure-en');
    if (enEl) lastStructureEn = enEl.textContent.trim();
    else if (name && !lastStructureEn) lastStructureEn = name;
    if (name && name !== lastTitle) {
      lastTitle = name;
      if (chipName.textContent !== name) chipName.textContent = name;
      chip.classList.add('show'); document.body.classList.add('atlas3d-chip-show');
    }
    if (!name && lastTitle) { lastTitle = ''; lastStructureEn = ''; chip.classList.remove('show'); document.body.classList.remove('atlas3d-chip-show'); }
  }, 600);

  /* ---------- 原生深链 / 卡片嵌入入口 ---------- */
  window.__atlas3dPeel = function (level) { applyPeel(level); };
  window.__atlas3dFocus = function (query, peel) {
    if (peel != null && peel >= 0) applyPeel(peel);
    if (query) focusStructure(query);
  };
  window.__atlas3dOpen = function (entry) {
    var b = document.querySelector('.atlas3d-dock button[data-entry="' + entry + '"]');
    if (b) b.click();
  };
  if (embed) {
    var q = params.get('focus'), p = params.get('peel');
    var wait = setInterval(function () {
      if (window.__atlasReady) {
        clearInterval(wait);
        window.__atlas3dFocus(q, p == null ? null : +p);
      }
    }, 500);
  }
  /* ---------- 性能：帧率采样上报（5 秒窗口）+ 空闲预加载其余分片 ----------
     渲染管线既有优化：几何已简化（2.29M 三角形/2,234 网格）、按系统懒加载
     分片、DPR 上限（手机 2 / 大屏 1.5）、标签避让只在选中时布局。
     预加载走 idle 顺序 fetch，命中 scheme handler 的 immutable 缓存头，
     切系统时免等取片；失败静默（正式切换时既有链路会重试）。 */
  var fpsFrames = 0, fpsStart = performance.now();
  (function fpsLoop(now) {
    fpsFrames++;
    if (now - fpsStart >= 5000) {
      var fps = Math.round(fpsFrames * 1000 / (now - fpsStart));
      window.__atlas3dFps = fps;
      post({ type: 'fps', key: String(fps) });
      fpsFrames = 0; fpsStart = now;
    }
    requestAnimationFrame(fpsLoop);
  })(fpsStart);
  if (!embed) {
    var preload = function () {
      var chunks = [];
      for (var i = 2; i < 15; i++) chunks.push('./models/body-' + i + '.bin');
      (function next() {
        var url = chunks.shift(); if (!url) { post({ type: 'preload', key: 'done' }); return; }
        fetch(url).then(function (r) { return r.arrayBuffer(); })
          .then(function () { setTimeout(function(){ (window.requestIdleCallback || function(f){f();})(next); }, 400); })
          .catch(function () { setTimeout(function(){ (window.requestIdleCallback || function(f){f();})(next); }, 400); });
      })();
    };
    var waitReady = setInterval(function () {
      if (window.__atlasReady) { clearInterval(waitReady); setTimeout(preload, 3000); }
    }, 1000);
  }
  post({ type: 'overlayReady', key: embed ? 'embed' : 'full' });
})();
