(() => {
  'use strict';

  const DATA = window.PET_DATA || {};
  const MOTION = DATA.motion || {};
  const VOICE = DATA.voice || { lines: {}, groups: {} };
  const GAZE = DATA.gaze || {};
  const $ = (sel) => document.querySelector(sel);

  const pet = $('#pet');
  const petWrap = $('#petWrap');
  const speech = $('#speech');
  const keyLayer = $('#keyLayer');
  const ctxmenu = $('#ctxmenu');
  const toastEl = $('#toast');
  const gazeL = $('#gazeL');
  const gazeR = $('#gazeR');
  const gazeImgs = [gazeL.querySelector('img'), gazeR.querySelector('img')];

  const INFO = {
    pyra: { name: '焰' }, mythra: { name: '光' }, nia: { name: '尼亚' },
    tora: { name: '虎' }, dromarch: { name: '白虎' }, poppi: { name: '花' }
  };
  const ROSTER = ['pyra', 'mythra', 'nia', 'tora', 'dromarch', 'poppi'];
  const SIMPLE_CHARS = new Set(['nia', 'tora', 'dromarch', 'poppi']);

  function loadSaved() {
    try { return JSON.parse(localStorage.getItem('xenopet-state') || '{}') || {}; }
    catch (e) { return {}; }
  }
  const saved = loadSaved();
  const query = new URLSearchParams(location.search);

  const qChar = query.get('char');
  const initialChar = ROSTER.includes(qChar) ? qChar : (ROSTER.includes(saved.char) ? saved.char : 'pyra');
  const state = {
    char: initialChar,
    muted: !!saved.muted,
    autoSwitch: saved.autoSwitch !== false,
    lang: query.get('lang') === 'zh' ? 'zh' : query.get('lang') === 'ja' ? 'ja' : (saved.langRev === 2 && saved.lang === 'zh' ? 'zh' : 'ja'),
    sleeping: false,
    locked: false,
    lastActivity: Date.now(),
    lastSwitch: Date.now(),
    permission: null,
    camera: null,
    lastVision: null,
    scale: (() => {
      const qs = parseFloat(query.get('scale'));
      if (Number.isFinite(qs)) return Math.max(0.7, Math.min(1.5, qs));
      const s = Number(saved.scale);
      return Number.isFinite(s) && s > 0 ? Math.max(0.7, Math.min(1.5, s)) : 1;
    })()
  };

  function clampScale(v) { return Math.max(0.7, Math.min(1.5, Math.round(v * 100) / 100)); }

  function persist() {
    try {
      localStorage.setItem('xenopet-state', JSON.stringify({
        char: state.char, muted: state.muted, autoSwitch: state.autoSwitch, scale: state.scale, lang: state.lang, langRev: 2
      }));
    } catch (e) {}
  }

  function setScale(v, fromUser) {
    state.scale = clampScale(Number(v) || 1);
    document.documentElement.style.setProperty('--pet-scale', String(state.scale));
    const range = $('#sizeRange');
    const val = $('#sizeVal');
    if (range) range.value = String(Math.round(state.scale * 100));
    if (val) val.textContent = Math.round(state.scale * 100) + '%';
    if (fromUser) {
      persist();
      post('setScale', { scale: state.scale });
      setTimeout(() => { if (!ctxmenu.classList.contains('hidden')) clampMenuToWindow(); }, 60);
    }
  }

  function post(type, extra) {
    try {
      window.webkit.messageHandlers.pet.postMessage(Object.assign({ type }, extra || {}));
    } catch (e) {}
  }

  function otherChar() {
    const i = ROSTER.indexOf(state.char);
    return i < 0 ? ROSTER[0] : ROSTER[(i + 1) % ROSTER.length];
  }
  function applyChar(ch) {
    for (const c of ROSTER) document.body.classList.remove('char-' + c);
    document.body.classList.add('char-' + ch);
    document.body.classList.toggle('simple-char', SIMPLE_CHARS.has(ch));
  }

  // ---------- frame engine ----------
  let serial = 0;
  let frameTimer = 0;
  let currentAction = 'idle';

  function applyGazeShift() {
    const dx = (gazeX * 4.6).toFixed(2) + 'px';
    const dy = (-gazeY * 3.8).toFixed(2) + 'px';
    const tr = 'translate(' + dx + ',' + dy + ')';
    gazeImgs[0].style.transform = tr;
    gazeImgs[1].style.transform = tr;
  }

  function applyGazeMask(path) {
    const g = GAZE[path];
    if (!g || g.length < 2) {
      gazeL.classList.remove('on');
      gazeR.classList.remove('on');
      return;
    }
    const f = 420 / 500;
    const gm = Number(query.get('gazemask')) > 0 ? Number(query.get('gazemask')) : 1.55;
    [gazeL, gazeR].forEach((el, i) => {
      const e = g[i];
      el.style.setProperty('--ecx', (e[0] * f).toFixed(1) + 'px');
      el.style.setProperty('--ecy', (e[1] * f).toFixed(1) + 'px');
      el.style.setProperty('--erx', ((e[2] + 1) * f * gm).toFixed(1) + 'px');
      el.style.setProperty('--ery', ((e[3] + 1) * f * gm).toFixed(1) + 'px');
    });
    gazeL.classList.add('on');
    gazeR.classList.add('on');
    applyGazeShift();
  }

  function setSrc(path) {
    if (pet.getAttribute('src') !== path) {
      pet.setAttribute('src', path);
      gazeImgs[0].setAttribute('src', path);
      gazeImgs[1].setAttribute('src', path);
      applyGazeMask(path);
    }
  }

  function loopAction(name) {
    const a = MOTION[state.char] && MOTION[state.char][name];
    const frames = a && a.loop && a.loop.length ? a.loop : null;
    if (!frames) return;
    const mine = ++serial;
    clearTimeout(frameTimer);
    currentAction = name;
    let i = 0;
    const step = () => {
      if (mine !== serial) return;
      const f = frames[i % frames.length];
      setSrc(f[0]);
      i++;
      frameTimer = setTimeout(step, f[1]);
    };
    step();
  }

  let simpleAnim = null;

  function simpleFrames(name) {
    const T = (a) => { const o = {}; for (const k in a) o[k] = a[k]; return o; };
    if (name === 'cheer') return [
      T({ transform: 'translateY(0) scale(1)' }), T({ transform: 'translateY(-20px) rotate(-3deg) scale(1.02)' }),
      T({ transform: 'translateY(0) scale(.99)' }), T({ transform: 'translateY(-14px) rotate(3deg) scale(1.02)' }),
      T({ transform: 'translateY(0) scale(1)' })
    ];
    if (name === 'headpat') return [
      T({ transform: 'scale(1,1)' }), T({ transform: 'scale(1.04,.93) translateY(3px)' }),
      T({ transform: 'scale(.985,1.025)' }), T({ transform: 'scale(1.02,.97)' }), T({ transform: 'scale(1,1)' })
    ];
    if (name === 'stretch') return [
      T({ transform: 'scale(1,1)' }), T({ transform: 'scale(.98,1.05) translateY(-8px)' }),
      T({ transform: 'scale(1.02,.985)' }), T({ transform: 'scale(1,1)' })
    ];
    if (name === 'walk') return [
      T({ transform: 'translateX(0) rotate(0deg)' }), T({ transform: 'translateX(-10px) rotate(-2.5deg)' }),
      T({ transform: 'translateY(-4px) rotate(0deg)' }), T({ transform: 'translateX(10px) rotate(2.5deg)' }),
      T({ transform: 'translateX(0) rotate(0deg)' })
    ];
    if (name === 'run') return [
      T({ transform: 'translateY(0) scale(1)' }), T({ transform: 'translateY(-12px) rotate(-3deg) scale(1.03,.97)' }),
      T({ transform: 'translateY(0) rotate(3deg)' }), T({ transform: 'translateY(-12px) rotate(-3deg) scale(1.03,.97)' }),
      T({ transform: 'translateY(0) rotate(0deg)' })
    ];
    if (name === 'sleep') return [
      T({ transform: 'rotate(0deg) scale(1)' }), T({ transform: 'rotate(-2deg) scale(.985,.97) translateY(4px)' }),
      T({ transform: 'rotate(0deg) scale(1)' })
    ];
    if (name === 'idleShy' || name === 'idleQuestion' || name === 'lookAround') return [
      T({ transform: 'rotate(0deg)' }), T({ transform: 'rotate(-4deg)' }),
      T({ transform: 'rotate(0deg)' }), T({ transform: 'rotate(4deg)' }), T({ transform: 'rotate(0deg)' })
    ];
    if (name === 'eatCake' || name === 'cook' || name === 'tea') return [
      T({ transform: 'translateY(0) scale(1)' }), T({ transform: 'translateY(3px) scale(1.015,.985)' }),
      T({ transform: 'translateY(0) scale(1)' }), T({ transform: 'translateY(3px) scale(1.015,.985)' }), T({ transform: 'translateY(0)' })
    ];
    return [T({ transform: 'translateY(0) scale(1)' }), T({ transform: 'translateY(-8px) scale(1.012)' }), T({ transform: 'translateY(0) scale(1)' })];
  }

  function playSimpleAction(name, onComplete) {
    const dur = name === 'cheer' ? 1200 : name === 'walk' ? 1400 : name === 'run' ? 1100 : name === 'sleep' ? 1800 : name === 'stretch' ? 1200 : 1000;
    try {
      if (simpleAnim) simpleAnim.cancel();
      simpleAnim = pet.animate(simpleFrames(name), { duration: dur, easing: 'ease-in-out' });
    } catch (err) {}
    const mine = ++serial;
    clearTimeout(frameTimer);
    currentAction = name;
    frameTimer = setTimeout(() => {
      if (mine !== serial) return;
      if (onComplete) onComplete(); else returnToIdle();
    }, dur);
  }

  function onceAction(name, onComplete) {
    const a = MOTION[state.char] && MOTION[state.char][name];
    if (!a) {
      if (SIMPLE_CHARS.has(state.char)) { playSimpleAction(name, onComplete); return; }
      if (onComplete) onComplete(); return;
    }
    const frames = [].concat(a.start || [], a.loop || [], a.end || []);
    if (!frames.length) { if (onComplete) onComplete(); return; }
    const mine = ++serial;
    clearTimeout(frameTimer);
    currentAction = name;
    let i = 0;
    const step = () => {
      if (mine !== serial) return;
      if (i >= frames.length) {
        if (onComplete) onComplete();
        else returnToIdle();
        return;
      }
      setSrc(frames[i][0]);
      const ms = frames[i][1];
      i++;
      frameTimer = setTimeout(step, ms);
    };
    step();
  }

  const SIMPLE_POOL = ['cheer', 'headpat', 'idleShock', 'idleShy', 'idleQuestion', 'idleComfort'];
  const SIMPLE_CLICK = ['cheer', 'headpat', 'idleShock', 'idleShy']; 
  const DELIGHT_POOL = {
    pyra: ['lookAround', 'stretch', 'idleQuestion', 'idleSpark', 'idleShock', 'idleComfort', 'idleShy', 'tea', 'walk', 'run', 'book', 'cook', 'eatCake', 'music'],
    mythra: ['lookAround', 'stretch', 'idleTsundere', 'idleConfident', 'idleCoverEars', 'eatDessert', 'angryStomp', 'idleSeason', 'tea', 'walk', 'run', 'book', 'music'],
    nia: SIMPLE_POOL, tora: SIMPLE_POOL, dromarch: SIMPLE_POOL, poppi: SIMPLE_POOL
  };
  const CLICK_ACTS = {
    pyra: ['cheer', 'idleSpark', 'idleShy', 'idleComfort', 'idleQuestion'],
    mythra: ['cheer', 'idleConfident', 'idleTsundere', 'angryStomp', 'idleCoverEars'],
    nia: SIMPLE_CLICK, tora: SIMPLE_CLICK, dromarch: SIMPLE_CLICK, poppi: SIMPLE_CLICK
  };

  let delightTimer = 0;
  function returnToIdle() {
    loopAction('idle');
    scheduleDelight();
  }

  function scheduleDelight(ms) {
    clearTimeout(delightTimer);
    delightTimer = setTimeout(() => {
      if (state.locked || state.sleeping || currentAction !== 'idle') {
        scheduleDelight(5000);
        return;
      }
      const pool = DELIGHT_POOL[state.char] || DELIGHT_POOL.pyra;
      const name = pool[Math.floor(Math.random() * pool.length)];
      onceAction(name, returnToIdle);
      if (Math.random() < 0.55) {
        setTimeout(() => { if (!state.locked && !state.sleeping) sayGroup('idle'); }, 500);
      }
    }, ms === undefined ? (24000 + Math.random() * 26000) : ms);
  }

  // ---------- voice ----------
  let audio = null;
  let speechTimer = 0;
  const lastPick = {};

  function pickLine(group) {
    const g = VOICE.groups && VOICE.groups[state.char] && VOICE.groups[state.char][group];
    if (!g || !g.length) return null;
    let id = g[Math.floor(Math.random() * g.length)];
    if (g.length > 1 && id === lastPick[group]) {
      id = g[(g.indexOf(id) + 1 + Math.floor(Math.random() * (g.length - 1))) % g.length];
    }
    lastPick[group] = id;
    return VOICE.lines[id] || null;
  }

  function applyLang() {
    document.body.classList.toggle('lang-zh', state.lang === 'zh');
  }

  function showSpeech(line) {
    $('#speechName').textContent = INFO[state.char].name;
    $('#speechCn').textContent = line.cn;
    $('#speechJp').textContent = state.lang === 'zh' ? '' : '「' + line.jp + '」';
    speech.classList.add('show');
    clearTimeout(speechTimer);
    speechTimer = setTimeout(() => speech.classList.remove('show'), Math.max(2600, line.sec * 1000 + 1500));
  }

  function playAudio(file) {
    try {
      if (audio) { audio.pause(); audio.currentTime = 0; }
      audio = new Audio(file);
      window.__lastAudio = file;
      window.__lastAudioError = '';
      window.__audioEl = audio;
      audio.addEventListener('error', () => { window.__lastAudioError = audio.error ? String(audio.error.code) : 'error'; });
      audio.volume = 0.92;
      audio.play().catch((err) => { window.__lastAudioError = String(err); });
    } catch (e) {}
  }

  function sayGroup(group) {
    const line = pickLine(group);
    if (!line) return null;
    showSpeech(line);
    const file = (state.lang === 'zh' && line.file_zh) ? line.file_zh : line.file;
    if (!state.muted) playAudio(file);
    return line;
  }

  function silenceAudio() { if (audio) { try { audio.pause(); } catch (e) {} } }

  // ---------- keyboard graphics ----------
  const KEY_LABEL = {
    0: 'A', 1: 'S', 2: 'D', 3: 'F', 4: 'H', 5: 'G', 6: 'Z', 7: 'X', 8: 'C', 9: 'V', 11: 'B',
    12: 'Q', 13: 'W', 14: 'E', 15: 'R', 16: 'Y', 17: 'T',
    18: '1', 19: '2', 20: '3', 21: '4', 22: '6', 23: '5', 24: '=', 25: '9', 26: '7', 27: '-',
    28: '8', 29: '0', 30: ']', 31: 'O', 32: 'U', 33: '[', 34: 'I', 35: 'P', 36: 'Enter',
    37: 'L', 38: 'J', 39: "'", 40: 'K', 41: ';', 42: '\\', 43: ',', 44: '/', 45: 'N', 46: 'M',
    47: '.', 48: 'Tab', 49: '空格', 50: '__BT__', 51: '⌫', 53: 'Esc', 54: '⌘', 55: '⌘', 56: 'Shift',
    57: 'Caps', 58: 'opt', 59: 'ctrl', 60: 'Shift', 61: 'opt', 62: 'ctrl',
    96: 'F5', 97: 'F6', 98: 'F7', 99: 'F3', 100: 'F8', 101: 'F9', 103: 'F11', 109: 'F10',
    111: 'F12', 118: 'F4', 120: 'F2', 122: 'F1', 123: '←', 124: '→', 125: '↓', 126: '↑'
  };
  KEY_LABEL[50] = String.fromCharCode(96);

  const KB_ROWS = [
    [[50,1],[18,1],[19,1],[20,1],[21,1],[23,1],[22,1],[17,1],[16,1],[32,1],[34,1],[31,1],[35,1],[27,1],[24,1],[51,1.7]],
    [[48,1.4],[12,1],[13,1],[14,1],[15,1],[17,1],[16,1],[32,1],[34,1],[31,1],[35,1],[33,1],[30,1],[42,1]],
    [[57,1.6],[0,1],[1,1],[2,1],[3,1],[5,1],[4,1],[38,1],[40,1],[37,1],[41,1],[39,1],[36,1.9]],
    [[56,2.1],[6,1],[7,1],[8,1],[9,1],[11,1],[45,1],[46,1],[43,1],[47,1],[44,1],[60,2.1]],
    [[59,1.2],[58,1.1],[55,1.2],[49,5.6],[55,1.2],[58,1.1],[59,1.2]]
  ];
  const WARM_KEYS = new Set([13, 0, 1, 2, 49, 36]);

  function buildKeyboard() {
    const kb = $('#keyboard');
    for (const row of KB_ROWS) {
      const r = document.createElement('div');
      r.className = 'krow';
      for (const [code, weight] of row) {
        const k = document.createElement('div');
        k.className = 'key' + (WARM_KEYS.has(code) ? ' warm' : '') + (String(KEY_LABEL[code] || '').length > 3 ? ' special' : '');
        k.dataset.code = String(code);
        k.style.flexGrow = String(weight);
        k.textContent = KEY_LABEL[code] || '';
        r.appendChild(k);
      }
      kb.appendChild(r);
    }
  }

  const keyTimers = new WeakMap();
  function highlightKey(code) {
    const els = document.querySelectorAll('.key[data-code="' + code + '"]');
    els.forEach((el) => {
      el.classList.add('is-down');
      const old = keyTimers.get(el);
      if (old) clearTimeout(old);
      keyTimers.set(el, setTimeout(() => el.classList.remove('is-down'), 140));
    });
  }

  let tapTimer = 0;
  function tap() {
    pet.classList.remove('tap');
    void pet.offsetWidth;
    pet.classList.add('tap');
    clearTimeout(tapTimer);
    tapTimer = setTimeout(() => pet.classList.remove('tap'), 190);
  }

  function spawnKeyBubble(label) {
    if (keyLayer.children.length > 12) return;
    const el = document.createElement('div');
    el.className = 'keybubble';
    el.textContent = label;
    if (label.length > 3) el.style.fontSize = '10.5px';
    el.style.left = (110 + Math.random() * 210) + 'px';
    el.style.top = (300 + Math.random() * 120) + 'px';
    keyLayer.appendChild(el);
    setTimeout(() => { if (el.parentNode === keyLayer) keyLayer.removeChild(el); }, 1000);
  }

  // ---------- keyboard input from Swift ----------
  let keyStreak = 0;
  let lastKeyAt = 0;
  let lastPraise = 0;

  function praise() {
    lastPraise = Date.now();
    if (state.locked || state.sleeping) return;
    sayGroup('praise');
    if (currentAction === 'idle') onceAction('cheer', returnToIdle);
  }

  window.petOnKey = function (code, repeating) {
    code = Number(code) || 0;
    noteActivity();
    if (state.locked) return;
    highlightKey(code);
    tap();
    if (repeating) return;
    const label = KEY_LABEL[code];
    if (label) spawnKeyBubble(label);
    const now = Date.now();
    if (now - lastKeyAt > 1600) keyStreak = 0;
    lastKeyAt = now;
    keyStreak++;
    if (keyStreak >= 32) {
      keyStreak = 0;
      if (now - lastPraise > 45000) praise();
    }
  };

  // ---------- gaze ----------
  let gazeX = 0, gazeY = 0;
  let lastGazeCall = 0;
  window.petOnGaze = function (nx, ny) {
    nx = Math.max(-1, Math.min(1, Number(nx) || 0));
    ny = Math.max(-1, Math.min(1, Number(ny) || 0));
    if (Math.abs(nx - gazeX) > 0.01 || Math.abs(ny - gazeY) > 0.01) {
      gazeX = nx; gazeY = ny;
      petWrap.style.transform = 'translateX(' + (gazeX * 7).toFixed(1) + 'px) rotate(' + (gazeX * 1.1).toFixed(2) + 'deg) translateY(' + (-gazeY * 4).toFixed(1) + 'px)';
      applyGazeShift();
    }
    if (Date.now() - lastGazeCall > 1200) {
      lastGazeCall = Date.now();
      noteActivity();
    }
  };

  // ---------- sleep ----------
  function enterSleep() {
    if (state.sleeping || state.locked) return;
    state.sleeping = true;
    document.body.classList.add('sleeping');
    clearTimeout(delightTimer);
    loopAction('sleep');
  }
  function wakeUp() {
    if (!state.sleeping) return;
    state.sleeping = false;
    document.body.classList.remove('sleeping');
    state.lastActivity = Date.now();
    if (!state.locked) onceAction('stretch', returnToIdle);
  }
  function noteActivity() {
    state.lastActivity = Date.now();
    if (state.sleeping) wakeUp();
  }

  // ---------- clicking / dragging ----------
  let drag = null;
  let lastDragSent = 0;

  function onPointerDown(e) {
    if (e.button !== 0) return;
    if (e.target.closest && e.target.closest('#ctxmenu')) return;
    hideMenu();
    drag = { id: e.pointerId, x: e.clientX, y: e.clientY, moved: false };
    try { petWrap.setPointerCapture(e.pointerId); } catch (err) {}
    noteActivity();
  }
  function onPointerMove(e) {
    if (!drag || e.pointerId !== drag.id) return;
    const dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.moved && Math.hypot(dx, dy) > 4) {
      drag.moved = true;
      petWrap.classList.add('dragging');
      post('dragBegan');
    }
    if (drag.moved) {
      const now = Date.now();
      if (now - lastDragSent > 14) { lastDragSent = now; post('dragMove'); }
    }
  }
  function onPointerUp(e) {
    if (!drag || e.pointerId !== drag.id) return;
    const wasMoved = drag.moved;
    drag = null;
    try { petWrap.releasePointerCapture(e.pointerId); } catch (err) {}
    petWrap.classList.remove('dragging');
    if (wasMoved) post('dragEnd'); else clickPet(e);
  }

  function clickPet(e) {
    noteActivity();
    if (state.locked) return;
    const y = e.clientY / state.scale;
    let act;
    if (y < 260) act = 'headpat';
    else {
      const choices = CLICK_ACTS[state.char] || CLICK_ACTS.pyra;
      act = choices[Math.floor(Math.random() * choices.length)];
    }
    sayGroup('click');
    onceAction(act, returnToIdle);
  }

  // ---------- switching ----------
  const AUTO_SWITCH_MS = 30 * 60 * 1000;
  function flash() {
    const f = $('#flash');
    f.classList.remove('on');
    void f.offsetWidth;
    f.classList.add('on');
  }

  function finishSwitch(next, trigger) {
    state.char = next;
    state.lastSwitch = Date.now();
    state.locked = false;
    applyChar(next);
    persist();
    returnToIdle();
    sayGroup('switch');
    if (trigger === 'manual') toast('已切换为 ' + INFO[next].name);
  }

  function switchChar(next, trigger) {
    if (state.locked || next === state.char || !ROSTER.includes(next)) return;
    if (state.sleeping) { state.sleeping = false; document.body.classList.remove('sleeping'); }
    state.locked = true;
    hideMenu();
    speech.classList.remove('show');
    flash();
    const pmFrom = state.char === 'pyra' || state.char === 'mythra';
    const pmTo = next === 'pyra' || next === 'mythra';
    if (pmFrom && pmTo) {
      const action = next === 'mythra' ? 'transformToMythra' : 'transformToPyra';
      onceAction(action, () => finishSwitch(next, trigger));
    } else {
      setTimeout(() => finishSwitch(next, trigger), 420);
    }
  }

  window.petSwitch = function () { switchChar(otherChar(), 'manual'); };
  window.petTalk = function () { if (!state.locked) { noteActivity(); sayGroup('idle'); if (currentAction === 'idle') onceAction(SIMPLE_CHARS.has(state.char) ? 'idleQuestion' : 'lookAround', returnToIdle); } };
  window.petTouch = function () { if (!state.locked) { noteActivity(); sayGroup('click'); onceAction('headpat', returnToIdle); } };
  window.petPlay = function () {
    if (state.locked || state.sleeping) return;
    noteActivity();
    const pool = DELIGHT_POOL[state.char] || DELIGHT_POOL.pyra;
    const name = pool[Math.floor(Math.random() * pool.length)];
    if (name) { onceAction(name, returnToIdle); sayGroup(Math.random() < 0.65 ? 'idle' : 'click'); }
  };
  window.petWalk = function () {
    if (state.locked || state.sleeping) return;
    noteActivity();
    onceAction(Math.random() < 0.65 ? 'walk' : 'run', returnToIdle);
  };
  window.petToggleMute = function () { toggleMute(); };
  window.petSetAutoSwitch = function (on) { state.autoSwitch = !!on; persist(); };
  let greeted = false;
  function greetOnce() {
    if (greeted) return;
    greeted = true;
    const h = new Date().getHours();
    sayGroup(h >= 5 && h < 11 ? 'morning' : 'greet');
  }
  window.petOnPermission = function (ok) {
    state.permission = !!ok;
    $('#permission').classList.toggle('hidden', !!ok);
    if (ok && !greeted) setTimeout(greetOnce, 350);
  };

  // ---------- camera vision ----------
  let lastVisionSpokeState = '';
  let lastVisionSpokeAt = 0;
  window.petOnCamera = function (s) {
    if (!s) return;
    state.camera = s;
    if (s.toast) toast(s.toast);
    if (s.last) state.lastVision = s.last;
  };
  const VISION_ACT = { typing: '打字', reading: '阅读', phone: '看手机', drinking: '喝水', eating: '吃东西', video: '看视频', gaming: '打游戏', thinking: '思考', stretching: '伸懒腰', yawning: '打哈欠', rubbing_eyes: '揉眼睛', touching_face: '摸脸/扶额', leaning_back: '往后靠', looking_away: '看向别处', talking: '说话', listening: '在听', laughing: '笑', smiling: '微笑', frowning: '皱眉', sneezing: '打喷嚏', covering_mouth: '捂嘴', resting_chin: '托腮', head_down: '低头', head_prone: '趴着', wearing_headphones: '戴耳机', none: '' };
  const VISION_EMO = { neutral: '平静', calm: '放松', happy: '开心', excited: '兴奋', content: '满足', amused: '被逗乐', focused: '专注', tired: '疲惫', sleepy: '困倦', stressed: '压力大', frustrated: '烦躁', sad: '难过', bored: '无聊', surprised: '惊讶', anxious: '焦虑', confused: '困惑', annoyed: '恼火', thoughtful: '若有所思' };
  function visionSpeakGroup(v) {
    const e = (v.emotion || '').toLowerCase();
    if (['tired', 'sleepy', 'stressed', 'frustrated', 'sad', 'anxious'].includes(e)) return 'rest';
    if (['happy', 'excited', 'content', 'amused'].includes(e)) return 'praise';
    if (['bored', 'confused', 'surprised', 'annoyed'].includes(e)) return 'idle';
    if (v.state === 'tired' || v.state === 'stressed') return 'rest';
    if (v.state === 'happy') return 'praise';
    if (v.state === 'distracted') return 'idle';
    return null;
  }
  window.petOnVision = function (v) {
    if (!v) return;
    state.lastVision = v;
    const acts = Array.isArray(v.activities) ? v.activities : (v.activity ? [v.activity] : []);
    const actTxt = acts.filter(a => a && a !== 'none').map(a => VISION_ACT[a] || a).join('、');
    const emoTxt = VISION_EMO[v.emotion] || '';
    if (v.summary) toast('👀 ' + [actTxt, emoTxt, v.summary].filter(Boolean).join(' · '));
    if (state.sleeping) return;
    const group = visionSpeakGroup(v);
    if (group) {
      const now = Date.now();
      const key = (v.state || '') + '/' + (v.emotion || '');
      const conf = (v.emotionConfidence || v.confidence || 0) >= 0.4;
      if (conf && (v.manual || key !== lastVisionSpokeState || now - lastVisionSpokeAt > 180000)) {
        lastVisionSpokeState = key;
        lastVisionSpokeAt = now;
        sayGroup(group);
      }
    } else if (v.manual && (v.state === 'focus' || v.state === 'away')) {
      sayGroup('idle');
    }
  };

  // ---------- toggles ----------
  function toast(msg) {
    toastEl.textContent = msg;
    toastEl.classList.add('show');
    clearTimeout(toast._t);
    toast._t = setTimeout(() => toastEl.classList.remove('show'), 1400);
  }
  window.petToast = toast;
  function toggleMute() {
    state.muted = !state.muted;
    if (state.muted) silenceAudio();
    persist();
    toast(state.muted ? '声音：关' : '声音：开');
    if (!ctxmenu.classList.contains('hidden')) showMenu(lastMenuX, lastMenuY);
  }
  function toggleLang() {
    state.lang = state.lang === 'zh' ? 'ja' : 'zh';
    applyLang();
    persist();
    toast(state.lang === 'zh' ? '语音：中文' : '语音：日文');
    if (!ctxmenu.classList.contains('hidden')) showMenu(lastMenuX, lastMenuY);
  }
  function toggleAutoSwitch() {
    state.autoSwitch = !state.autoSwitch;
    persist();
    toast(state.autoSwitch ? '自动换班：开（30 分钟）' : '自动换班：关');
    if (!ctxmenu.classList.contains('hidden')) showMenu(lastMenuX, lastMenuY);
  }

  // ---------- context menu ----------
  let lastMenuX = 0, lastMenuY = 0;
  function menuButton(label, act, key) {
    return '<button data-act="' + act + '">' + label + (key ? '<span class="hint-key">' + key + '</span>' : '') + '</button>';
  }
  function showMenu(x, y) {
    lastMenuX = x; lastMenuY = y;
    const pct = Math.round(state.scale * 100);
    let h = '';
    h += '<div class="char-grid">' + ROSTER.map(c =>
      '<button class="charbtn' + (c === state.char ? ' current' : '') + '" data-char="' + c + '">' + INFO[c].name + '</button>').join('') + '</div>';
    h += menuButton('下一位：' + INFO[otherChar()].name, 'switch', '⇄');
    h += menuButton('摸摸头', 'touch');
    h += menuButton('逗逗她', 'play');
    h += menuButton('走两步', 'walk');
    h += menuButton('说句话', 'talk');
    h += '<div class="sep"></div>';
    h += '<div class="size-row"><span>大小</span><input type="range" id="sizeRange" min="70" max="150" step="5" value="' + pct + '" aria-label="桌宠大小"><span class="size-val" id="sizeVal">' + pct + '%</span></div>';
    h += menuButton('语音：' + (state.lang === 'zh' ? '中文' : '日文'), 'lang');
    h += menuButton('声音：' + (state.muted ? '关' : '开'), 'mute');
    h += menuButton('自动换班：' + (state.autoSwitch ? '开' : '关'), 'auto');
    h += menuButton('输入监控设置…', 'permission');
    h += '<div class="sep"></div>';
    h += menuButton('摄像头：' + (state.camera && state.camera.enabled ? '开' : '关'), 'camera');
    h += menuButton(state.camera && state.camera.enrolled ? '重新录入主人' : '这是主人（录入）', 'enroll');
    h += menuButton('现在看看我', 'look');
    h += menuButton('切换摄像头', 'cameranext');
    h += '<div class="sep"></div>';
    h += menuButton('退出', 'quit', '⌘Q');
    ctxmenu.innerHTML = h;
    ctxmenu.classList.remove('hidden');
    const sr = $('#sizeRange');
    if (sr) sr.addEventListener('input', () => { setScale(Number(sr.value) / 100, true); });
    positionMenu(x, y);
  }
  function positionMenu(x, y) {
    const r = ctxmenu.getBoundingClientRect();
    ctxmenu.style.left = Math.max(4, Math.min(x, window.innerWidth - r.width - 4)) + 'px';
    ctxmenu.style.top = Math.max(4, Math.min(y, window.innerHeight - r.height - 4)) + 'px';
  }
  function clampMenuToWindow() {
    if (ctxmenu.classList.contains('hidden')) return;
    const left = parseFloat(ctxmenu.style.left) || 0;
    const top = parseFloat(ctxmenu.style.top) || 0;
    positionMenu(left, top);
  }
  function hideMenu() { ctxmenu.classList.add('hidden'); }

  ctxmenu.addEventListener('click', (e) => {
    const cb = e.target.closest('button[data-char]');
    if (cb) {
      hideMenu();
      if (cb.dataset.char !== state.char) switchChar(cb.dataset.char, 'manual');
      return;
    }
    const b = e.target.closest('button[data-act]');
    if (!b) return;
    hideMenu();
    const act = b.dataset.act;
    if (act === 'switch') switchChar(otherChar(), 'manual');
    else if (act === 'touch') window.petTouch();
    else if (act === 'talk') window.petTalk();
    else if (act === 'play') window.petPlay();
    else if (act === 'walk') window.petWalk();
    else if (act === 'mute') toggleMute();
    else if (act === 'lang') toggleLang();
    else if (act === 'auto') toggleAutoSwitch();
    else if (act === 'permission') post('openPermissionSettings');
    else if (act === 'camera') post('cameraToggle');
    else if (act === 'enroll') post('cameraEnroll');
    else if (act === 'look') post('cameraLook');
    else if (act === 'cameranext') post('cameraNext');
    else if (act === 'quit') post('quit');
  });

  document.addEventListener('contextmenu', (e) => { e.preventDefault(); showMenu(e.clientX, e.clientY); });
  document.addEventListener('pointerdown', (e) => {
    if (!ctxmenu.classList.contains('hidden') && !e.target.closest('#ctxmenu')) hideMenu();
  }, true);

  let lastScaleWheel = 0;
  window.addEventListener('wheel', (e) => {
    if (!(e.ctrlKey || e.metaKey || e.altKey)) return;
    e.preventDefault();
    const now = Date.now();
    if (now - lastScaleWheel < 35) return;
    lastScaleWheel = now;
    const step = e.deltaY > 0 ? -0.05 : 0.05;
    setScale(state.scale + step, true);
    toast('大小：' + Math.round(state.scale * 100) + '%');
  }, { passive: false });

  $('#permOpen').addEventListener('click', (e) => { e.stopPropagation(); post('openPermissionSettings'); });
  $('#permCheck').addEventListener('click', (e) => { e.stopPropagation(); post('relaunch'); });

  // ---------- init ----------
  buildKeyboard();
  applyChar(state.char);
  applyLang();
  setScale(state.scale, false);
  petWrap.style.transform = 'translateX(0px) rotate(0deg) translateY(0px)';

  petWrap.addEventListener('pointerdown', onPointerDown);
  petWrap.addEventListener('pointermove', onPointerMove);
  petWrap.addEventListener('pointerup', onPointerUp);
  petWrap.addEventListener('pointercancel', onPointerUp);
  petWrap.addEventListener('lostpointercapture', () => {
    if (drag) { drag = null; petWrap.classList.remove('dragging'); post('dragEnd'); }
  });

  const keep = [];
  for (const ch of ['pyra', 'mythra']) {
    const loop = (MOTION[ch] && MOTION[ch].idle && MOTION[ch].idle.loop) || [];
    const seen = new Set();
    for (const f of loop) if (!seen.has(f[0])) { seen.add(f[0]); const im = new Image(); im.src = f[0]; keep.push(im); }
  }

  loopAction('idle');
  setTimeout(() => { if (state.permission !== false) greetOnce(); }, 800);
  scheduleDelight(26000);
  setTimeout(() => document.body.classList.add('hint-off'), 10000);
  if (query.has('nohint')) document.body.classList.add('hint-off');
  post('checkPermission');
  post('ready');
  post('cameraState');
  post('setScale', { scale: state.scale });

  setInterval(() => {
    const now = Date.now();
    if (!state.sleeping && !state.locked && currentAction === 'idle' && now - state.lastActivity > 180000) enterSleep();
    if (state.autoSwitch && !state.locked && !state.sleeping && now - state.lastSwitch > AUTO_SWITCH_MS) switchChar(otherChar(), 'auto');
  }, 1000);

  if (query.get('gaze') !== null) {
    const qg = Number(query.get('gaze')) || 0;
    const qgy = Number(query.get('gazey')) || 0;
    setTimeout(() => window.petOnGaze(qg, qgy), 250);
  }
  if (query.has('menu')) setTimeout(() => showMenu(150, 110), 200);
  if (query.has('act')) setTimeout(() => {
    const qa = query.get('act');
    if (qa && MOTION[state.char] && MOTION[state.char][qa]) onceAction(qa, returnToIdle);
  }, 300);

  if (query.has('switch')) {
    setTimeout(() => switchChar(otherChar(), 'manual'), 150);
  }

  if (query.has('demo')) {
    setTimeout(() => {
      window.petOnKey(13, false);
      window.petOnKey(0, false);
      window.petOnKey(49, false);
      sayGroup('praise');
      setTimeout(() => window.petOnKey(14, false), 330);
    }, 300);
  }
})();
