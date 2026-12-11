(() => {
  "use strict";

  const SVG_NS = "http://www.w3.org/2000/svg";
  const root = document.getElementById("afk-icons");

  const safeColor = (value, fallback) => {
    const str = String(value || "").trim();
    return /^#[0-9a-f]{6}([0-9a-f]{2})?$/i.test(str) ? str : fallback;
  };

  const clamp = (value, low, high) => Math.max(low, Math.min(high, value));

  const finite = value => typeof value === "number" && Number.isFinite(value);

  const ICONS = {
    "keyboard-off": [
      { tag: "rect", attrs: { x: "2.5", y: "6.5", width: "19", height: "11", rx: "2.2", class: "icon-stroke" } },
      { tag: "rect", attrs: { x: "5.2", y: "9.3", width: "2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "8.4", y: "9.3", width: "2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "11.6", y: "9.3", width: "2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "14.8", y: "9.3", width: "2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "17.6", y: "9.3", width: "1.4", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "5.2", y: "12.9", width: "2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "8.4", y: "12.9", width: "7.2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "rect", attrs: { x: "16.8", y: "12.9", width: "2.2", height: "1.8", rx: "0.4", class: "icon-key" } },
      { tag: "line", attrs: { x1: "3", y1: "3", x2: "21", y2: "21", class: "icon-slash-cut" } },
      { tag: "line", attrs: { x1: "3", y1: "3", x2: "21", y2: "21", class: "icon-slash" } },
    ],
    "headphones-off": [
      { tag: "path", attrs: { d: "M4 14v-2a8 8 0 0 1 16 0v2", class: "icon-stroke" } },
      { tag: "rect", attrs: { x: "3", y: "13", width: "3.8", height: "6.5", rx: "1.6", class: "icon-stroke" } },
      { tag: "rect", attrs: { x: "17.2", y: "13", width: "3.8", height: "6.5", rx: "1.6", class: "icon-stroke" } },
      { tag: "line", attrs: { x1: "3", y1: "3", x2: "21", y2: "21", class: "icon-slash-cut" } },
      { tag: "line", attrs: { x1: "3", y1: "3", x2: "21", y2: "21", class: "icon-slash" } },
    ],
  };

  function buildSvg(iconName) {
    const spec = ICONS[iconName] || ICONS["keyboard-off"];
    const svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("viewBox", "0 0 24 24");
    svg.setAttribute("aria-hidden", "true");
    for (const shape of spec) {
      const el = document.createElementNS(SVG_NS, shape.tag);
      for (const [key, val] of Object.entries(shape.attrs)) {
        el.setAttribute(key, val);
      }
      svg.append(el);
    }
    return svg;
  }

  let scaleConfig = {
    refDistance: 1.6,
    minDepth: 0.5,
    minScale: 0.25,
    maxScale: 2.5,
    fovFactor: 1.0,
  };

  let metaByAnchor = new Map();
  const anchorFrames = new Map();
  const nodes = new Map();
  let rafId = 0;

  function schedule() {
    if (rafId) return;
    rafId = requestAnimationFrame(() => {
      rafId = 0;
      render();
    });
  }

  function removeNode(anchorId) {
    const entry = nodes.get(anchorId);
    if (!entry) return;
    entry.el.remove();
    nodes.delete(anchorId);
  }

  function ensureNode(anchorId, meta) {
    let entry = nodes.get(anchorId);
    const iconName = ICONS[meta.icon] ? meta.icon : "keyboard-off";
    const reasonText = typeof meta.reason === "string" ? meta.reason.slice(0, 64) : "";
    const color = safeColor(meta.color, "#FCEE0A");
    const accent = safeColor(meta.accent, "#FCEE0A");
    const background = safeColor(meta.background, "#0A1220D9");

    if (!entry) {
      const el = document.createElement("div");
      el.className = "afk-marker";

      const badge = document.createElement("div");
      badge.className = "afk-badge";
      badge.append(buildSvg(iconName));

      const reason = document.createElement("span");
      reason.className = "afk-reason";
      reason.textContent = reasonText;

      el.append(badge, reason);
      root.append(el);

      entry = { el, badge, reason, iconName, reasonText, color, accent, background };
      nodes.set(anchorId, entry);
    } else {
      if (entry.iconName !== iconName) {
        entry.iconName = iconName;
        entry.badge.replaceChildren(buildSvg(iconName));
      }
      if (entry.reasonText !== reasonText) {
        entry.reasonText = reasonText;
        entry.reason.textContent = reasonText;
      }
      entry.color = color;
      entry.accent = accent;
      entry.background = background;
    }

    entry.el.style.setProperty("--afk-color", color);
    entry.el.style.setProperty("--afk-accent", accent);
    entry.el.style.setProperty("--afk-bg", background);
    return entry;
  }

  function computeScale(depth) {
    const refDistance = finite(scaleConfig.refDistance) ? scaleConfig.refDistance : 1.6;
    const minDepth = finite(scaleConfig.minDepth) ? scaleConfig.minDepth : 0.5;
    const minScale = finite(scaleConfig.minScale) ? scaleConfig.minScale : 0.25;
    const maxScale = finite(scaleConfig.maxScale) ? scaleConfig.maxScale : 2.5;
    const fovFactor = finite(scaleConfig.fovFactor) && scaleConfig.fovFactor > 0
      ? scaleConfig.fovFactor : 1.0;

    if (!finite(depth) || depth <= 0) return maxScale;
    const effectiveDepth = Math.max(depth, minDepth);
    const raw = (refDistance / effectiveDepth) * fovFactor;
    return clamp(raw, minScale, maxScale);
  }

  function render() {
    if (metaByAnchor.size === 0) {
      for (const anchorId of [...nodes.keys()]) removeNode(anchorId);
      return;
    }

    const vw = window.innerWidth || 1920;
    const vh = window.innerHeight || 1080;

    for (const [anchorId, meta] of metaByAnchor) {
      const anchor = anchorFrames.get(anchorId);
      if (!anchor || anchor.onScreen === false) {
        removeNode(anchorId);
        continue;
      }

      const x = Number(anchor.x);
      const y = Number(anchor.y);
      const depth = Number(anchor.depth);
      if (!Number.isFinite(x) || !Number.isFinite(y) || !Number.isFinite(depth) || depth <= 0) {
        removeNode(anchorId);
        continue;
      }

      const entry = ensureNode(anchorId, meta);
      const px = clamp(x, -0.25, 1.25) * vw;
      const py = clamp(y, -0.25, 1.25) * vh;
      const scale = computeScale(depth);

      entry.el.style.setProperty("--anchor-x", `${px.toFixed(2)}px`);
      entry.el.style.setProperty("--anchor-y", `${py.toFixed(2)}px`);
      entry.el.style.setProperty("--icon-scale", scale.toFixed(3));
      entry.el.classList.add("visible");
    }

    for (const anchorId of [...nodes.keys()]) {
      if (!metaByAnchor.has(anchorId)) {
        removeNode(anchorId);
      }
    }
  }

  function onSync(payload = {}) {
    if (payload && typeof payload.config === "object" && payload.config !== null) {
      scaleConfig = {
        refDistance: Number(payload.config.refDistance) || 1.6,
        minDepth: Number(payload.config.minDepth) || 0.5,
        minScale: Number(payload.config.minScale) || 0.25,
        maxScale: Number(payload.config.maxScale) || 2.5,
        fovFactor: Number(payload.config.fovFactor) || 1.0,
      };
    }

    const next = new Map();
    const players = payload && typeof payload.players === "object" && payload.players !== null
      ? payload.players : {};
    for (const [anchorId, meta] of Object.entries(players)) {
      if (anchorId && meta && typeof meta === "object") {
        next.set(String(anchorId), meta);
      }
    }
    metaByAnchor = next;
    schedule();
  }

  function onClear() {
    metaByAnchor = new Map();
    anchorFrames.clear();
    for (const anchorId of [...nodes.keys()]) removeNode(anchorId);
  }

  function onAnchors(payload = {}) {
    anchorFrames.clear();
    for (const anchor of Array.isArray(payload.anchors) ? payload.anchors : []) {
      const id = String(anchor && anchor.id || "");
      if (id) anchorFrames.set(id, anchor);
    }
    schedule();
  }

  Open77.on("afk:sync", onSync);
  Open77.on("afk:clear", onClear);
  Open77.on("open77:anchors", onAnchors);
  Open77.ready();
  Open77.emit("afk:uiReady", {});
})();
