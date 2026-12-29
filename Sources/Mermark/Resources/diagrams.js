(() => {
  'use strict';

  const nativeBridge = window.webkit?.messageHandlers?.mermark;
  const diagramIcons = {
    grid: '<svg viewBox="0 0 16 16" aria-hidden="true"><rect x="2" y="2" width="12" height="12" rx="2"/><path d="M6 2v12M10 2v12M2 6h12M2 10h12"/></svg>',
    expand: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M2.75 6V2.75H6M10 2.75h3.25V6M13.25 10v3.25H10M6 13.25H2.75V10"/></svg>',
    zoomIn: '<svg viewBox="0 0 16 16" aria-hidden="true"><circle cx="6.75" cy="6.75" r="4.25"/><path d="M10 10l3.5 3.5M6.75 4.75v4M4.75 6.75h4"/></svg>',
    zoomOut: '<svg viewBox="0 0 16 16" aria-hidden="true"><circle cx="6.75" cy="6.75" r="4.25"/><path d="M10 10l3.5 3.5M4.75 6.75h4"/></svg>',
    reset: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3.1 5.2A5.25 5.25 0 1 1 2.75 9M3.1 5.2V1.9M3.1 5.2H6.4"/></svg>',
    close: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M3 3l10 10M13 3L3 13"/></svg>',
    copy: '<svg viewBox="0 0 16 16" aria-hidden="true"><rect x="5.25" y="5.25" width="7.5" height="8" rx="1.25"/><path d="M10.75 5.25V3.5A1.25 1.25 0 0 0 9.5 2.25h-5A1.25 1.25 0 0 0 3.25 3.5v6A1.25 1.25 0 0 0 4.5 10.75h.75"/></svg>',
    check: '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="m3.25 8.25 3 3 6.5-6.5"/></svg>'
  };

  function post(action, payload = {}) {
    nativeBridge?.postMessage({ action, ...payload });
  }

  function clamp(value, minimum, maximum) {
    return Math.min(Math.max(value, minimum), maximum);
  }

  function makeIconButton(label, icon) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'diagram-icon-button';
    button.setAttribute('aria-label', label);
    button.title = label;
    button.innerHTML = diagramIcons[icon];
    return button;
  }

  function setDiagramGrid(visible) {
    document.documentElement.classList.toggle('diagram-grid-visible', visible);
    document.querySelectorAll('.diagram-grid-button').forEach(button => {
      button.setAttribute('aria-pressed', String(visible));
    });
  }

  function applyTheme(theme) {
    if (!theme || typeof theme !== 'object') return;
    const isDark = Boolean(theme.isDark);
    const id = typeof theme.id === 'string' && theme.id ? theme.id : (isDark ? 'github-dark' : 'github-light');
    document.documentElement.dataset.theme = id;
    document.documentElement.dataset.appearance = isDark ? 'dark' : 'light';
    document.documentElement.style.colorScheme = isDark ? 'dark' : 'light';
  }

  window.mermarkSetDiagramGrid = setDiagramGrid;
  window.mermarkSetTheme = applyTheme;

  function makeGridButton() {
    const button = makeIconButton('显示网格', 'grid');
    button.classList.add('diagram-grid-button');
    button.append('网格');
    button.setAttribute('aria-pressed', String(document.documentElement.classList.contains('diagram-grid-visible')));
    button.addEventListener('click', () => {
      const visible = button.getAttribute('aria-pressed') !== 'true';
      setDiagramGrid(visible);
      post('setDiagramGrid', { visible });
    });
    return button;
  }

  function readSVGSize(svg) {
    const viewBox = svg.viewBox?.baseVal;
    if (viewBox?.width > 0 && viewBox?.height > 0) {
      return { width: viewBox.width, height: viewBox.height };
    }

    const width = Number.parseFloat(svg.getAttribute('width')) || 800;
    const height = Number.parseFloat(svg.getAttribute('height')) || 480;
    return { width, height };
  }

  function attachDiagramNavigation(stage, svg, toolbar = null) {
    const size = readSVGSize(svg);
    const state = {
      x: 0,
      y: 0,
      scale: 1,
      fitScale: 1,
      touched: false,
      dragging: false,
      lastX: 0,
      lastY: 0
    };

    stage.classList.add('diagram-viewport');
    stage.setAttribute('role', 'group');
    stage.setAttribute('aria-label', stage.getAttribute('aria-label') || '可缩放 Mermaid 图表');
    stage.tabIndex = 0;

    const inset = 32;
    const controlsHeight = toolbar ? 0 : 12;
    const scaleLimit = toolbar ? Infinity : 1.15;
    if (!toolbar) {
      stage.style.aspectRatio = `${size.width + 2 * inset} / ${size.height + 2 * inset + controlsHeight}`;
      stage.style.maxHeight = `min(92vh, ${size.height * scaleLimit + 2 * inset + controlsHeight}px)`;
    }

    const canvas = document.createElement('div');
    canvas.className = 'diagram-canvas';
    svg.removeAttribute('width');
    svg.removeAttribute('height');
    svg.style.width = `${size.width}px`;
    svg.style.height = `${size.height}px`;
    svg.style.maxWidth = 'none';
    canvas.append(svg);

    const navigation = document.createElement('div');
    navigation.className = 'diagram-navigation';
    navigation.setAttribute('aria-label', '图表缩放控件');

    const zoomOutButton = makeIconButton('缩小图表', 'zoomOut');
    const zoomLabel = document.createElement('output');
    zoomLabel.className = 'diagram-zoom-label';
    zoomLabel.setAttribute('aria-live', 'polite');
    const zoomInButton = makeIconButton('放大图表', 'zoomIn');
    const resetButton = makeIconButton('重置视图', 'reset');
    navigation.append(zoomOutButton, zoomLabel, zoomInButton, resetButton);

    const hint = document.createElement('div');
    hint.className = 'diagram-interaction-hint';
    hint.textContent = '滚轮缩放 · 拖拽移动';

    stage.replaceChildren(canvas, hint);
    const navigationHost = toolbar || stage;
    navigationHost.append(navigation);

    const update = () => {
      canvas.style.transform = `translate(${state.x}px, ${state.y}px) scale(${state.scale})`;
      zoomLabel.value = `${Math.round(state.scale * 100)}%`;
      zoomLabel.textContent = zoomLabel.value;
    };

    const fitView = () => {
      const bounds = stage.getBoundingClientRect();
      if (bounds.width <= 0 || bounds.height <= 0) return;
      const availableWidth = Math.max(bounds.width - inset * 2, 1);
      const availableHeight = Math.max(bounds.height - inset * 2 - controlsHeight, 1);
      state.fitScale = Math.min(availableWidth / size.width, availableHeight / size.height, scaleLimit);
      state.scale = state.fitScale;
      state.x = (bounds.width - size.width * state.scale) / 2;
      state.y = (bounds.height - controlsHeight - size.height * state.scale) / 2;
      state.touched = false;
      update();
    };

    const zoomAt = (nextScale, clientX, clientY) => {
      const bounds = stage.getBoundingClientRect();
      const minimum = Math.max(state.fitScale * 0.25, 0.05);
      const maximum = Math.max(state.fitScale * 12, 4);
      const scale = clamp(nextScale, minimum, maximum);
      const pointX = clientX - bounds.left;
      const pointY = clientY - bounds.top;
      const diagramX = (pointX - state.x) / state.scale;
      const diagramY = (pointY - state.y) / state.scale;
      state.x = pointX - diagramX * scale;
      state.y = pointY - diagramY * scale;
      state.scale = scale;
      state.touched = true;
      update();
    };

    const zoomFromCenter = factor => {
      const bounds = stage.getBoundingClientRect();
      zoomAt(state.scale * factor, bounds.left + bounds.width / 2, bounds.top + bounds.height / 2);
    };

    const pan = (deltaX, deltaY) => {
      state.x += deltaX;
      state.y += deltaY;
      state.touched = true;
      update();
    };

    const onWheel = event => {
      event.preventDefault();
      const factor = Math.exp(-event.deltaY * 0.002);
      zoomAt(state.scale * factor, event.clientX, event.clientY);
    };

    const onPointerDown = event => {
      if (event.button !== 0 || event.target.closest('button')) return;
      state.dragging = true;
      state.lastX = event.clientX;
      state.lastY = event.clientY;
      stage.classList.add('is-dragging');
      stage.focus({ preventScroll: true });
      stage.setPointerCapture(event.pointerId);
    };

    const onPointerMove = event => {
      if (!state.dragging) return;
      pan(event.clientX - state.lastX, event.clientY - state.lastY);
      state.lastX = event.clientX;
      state.lastY = event.clientY;
    };

    const endDrag = event => {
      if (!state.dragging) return;
      state.dragging = false;
      stage.classList.remove('is-dragging');
      if (stage.hasPointerCapture(event.pointerId)) stage.releasePointerCapture(event.pointerId);
    };

    const onKeyDown = event => {
      const step = event.shiftKey ? 96 : 42;
      switch (event.key) {
      case '+':
      case '=':
        event.preventDefault();
        zoomFromCenter(1.25);
        break;
      case '-':
      case '_':
        event.preventDefault();
        zoomFromCenter(0.8);
        break;
      case '0':
        event.preventDefault();
        fitView();
        break;
      case 'ArrowUp':
        event.preventDefault();
        pan(0, step);
        break;
      case 'ArrowDown':
        event.preventDefault();
        pan(0, -step);
        break;
      case 'ArrowLeft':
        event.preventDefault();
        pan(step, 0);
        break;
      case 'ArrowRight':
        event.preventDefault();
        pan(-step, 0);
        break;
      default:
        break;
      }
    };

    zoomOutButton.addEventListener('click', () => zoomFromCenter(0.8));
    zoomInButton.addEventListener('click', () => zoomFromCenter(1.25));
    resetButton.addEventListener('click', fitView);
    stage.addEventListener('wheel', onWheel, { passive: false });
    stage.addEventListener('pointerdown', onPointerDown);
    stage.addEventListener('pointermove', onPointerMove);
    stage.addEventListener('pointerup', endDrag);
    stage.addEventListener('pointercancel', endDrag);
    stage.addEventListener('keydown', onKeyDown);

    const resizeObserver = new ResizeObserver(() => {
      if (!state.touched) fitView();
    });
    resizeObserver.observe(stage);
    requestAnimationFrame(fitView);

    return {
      fitView,
      destroy() {
        resizeObserver.disconnect();
        stage.removeEventListener('wheel', onWheel);
        stage.removeEventListener('pointerdown', onPointerDown);
        stage.removeEventListener('pointermove', onPointerMove);
        stage.removeEventListener('pointerup', endDrag);
        stage.removeEventListener('pointercancel', endDrag);
        stage.removeEventListener('keydown', onKeyDown);
      }
    };
  }

  function parseSVG(markup) {
    const wrapper = document.createElement('div');
    wrapper.innerHTML = DOMPurify.sanitize(markup, {
      USE_PROFILES: { svg: true, svgFilters: true },
      ADD_TAGS: ['foreignObject']
    });
    return wrapper.querySelector('svg');
  }


  function showDiagram(markup, number, onClose) {
    const svg = parseSVG(markup);
    if (!svg) { onClose(); return; }
    const dialog = document.createElement('dialog');
    dialog.className = 'diagram-dialog';
    dialog.setAttribute('aria-label', `Mermaid 图表 ${number}`);
    const toolbar = document.createElement('div');
    toolbar.className = 'diagram-dialog-header';
    toolbar.setAttribute('role', 'group');
    toolbar.setAttribute('aria-label', '图表工具');
    const close = makeIconButton('关闭大图（Esc）', 'close');
    close.classList.add('diagram-close');
    const stage = document.createElement('div');
    stage.className = 'diagram-dialog-stage';
    stage.setAttribute('aria-label', `Mermaid 图表 ${number}`);
    dialog.append(toolbar, stage);
    document.body.append(dialog);
    dialog.showModal();
    const navigation = attachDiagramNavigation(stage, svg, toolbar);
    toolbar.append(makeGridButton(), close);
    close.addEventListener('click', () => dialog.close());
    dialog.addEventListener('click', event => {
      if (event.target === dialog) dialog.close();
    });
    dialog.addEventListener('close', () => {
      navigation.destroy();
      dialog.remove();
      onClose();
    }, { once: true });
    stage.focus({ preventScroll: true });
    return dialog;
  }

  window.mermarkDiagrams = { diagramIcons, clamp, post, makeIconButton, makeGridButton, readSVGSize, attachDiagramNavigation, showDiagram };
})();
