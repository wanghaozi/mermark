(() => {
  'use strict';

  const article = document.getElementById('markdown-body');
  const emptyState = document.getElementById('empty-state');
  const findBar = document.getElementById('find-bar');
  const findInput = document.getElementById('find-input');
  const findStatus = document.getElementById('find-status');
  const findPreviousButton = document.getElementById('find-previous');
  const findNextButton = document.getElementById('find-next');
  const findCaseButton = document.getElementById('find-case');
  const findRegexButton = document.getElementById('find-regex');
  const findCloseButton = document.getElementById('find-close');
  const nativeBridge = window.webkit?.messageHandlers?.mermark;
  const media = window.matchMedia('(prefers-color-scheme: dark)');
  let currentPayload = { markdown: '', baseDirectory: '' };
  let currentTheme = null;
  let themeMermaidTimer = null;
  let diagramSequence = 0;
  let diagramRecords = [];
  let diagramTimer = null;
  let activeDiagramDialog = null;
  let bodyBlocks = null;
  let runtimeErrorBox = null;
  let currentPageID = null;
  let latestRevision = 0;
  let activeRender = null;
  let completedPayload = null;
  let diagramWork = Promise.resolve();
  let findCaseSensitive = false;
  let findRegexEnabled = false;
  let findMatches = [];
  let activeFindIndex = -1;
  let findError = '';
  let findResultsTruncated = false;
  const sourceScrollInset = 24;
  let sourceScrollEnabled = false;
  let sourceScrollGeometry = null;
  let sourceScrollFrame = 0;
  let sourceScrollSuppressedUntil = 0;
  let editorScrollAnchor = null;
  let programmaticScrollY = null;
  let lastReportedPosition = null;

  const maxFindResults = 5000;

  const { diagramIcons, clamp, post, makeIconButton, makeGridButton, readSVGSize, attachDiagramNavigation, showDiagram } = window.mermarkDiagrams;

  function documentScrollElement() {
    return document.scrollingElement || document.documentElement;
  }

  function sourceGeometry() {
    if (sourceScrollGeometry) return sourceScrollGeometry;
    const root = documentScrollElement();
    const scrollTop = root.scrollTop;
    const byLine = [];
    for (const node of article.children) {
      const start = Number(node.dataset.sourceLineStart);
      const end = Number(node.dataset.sourceLineEnd);
      if (!Number.isInteger(start) || !Number.isInteger(end) || start < 1 || end < start) continue;
      const rect = node.getBoundingClientRect();
      const top = rect.top + scrollTop;
      const height = Math.max(rect.height, 1);
      byLine.push({ start, end, top, height });
    }
    byLine.sort((a, b) => a.start - b.start);
    const byY = [...byLine].sort((a, b) => (a.top + a.height) - (b.top + b.height));
    sourceScrollGeometry = { byLine, byY, maxY: Math.max(0, root.scrollHeight - root.clientHeight) };
    return sourceScrollGeometry;
  }

  // Return the first entry whose sort key is at least the requested position.
  function lowerBound(items, threshold, key) {
    let lo = 0;
    let hi = items.length;
    while (lo < hi) {
      const mid = lo + Math.floor((hi - lo) / 2);
      if (key(items[mid]) < threshold) lo = mid + 1;
      else hi = mid;
    }
    return lo;
  }

  function invalidateSourceGeometry() {
    sourceScrollGeometry = null;
    if (editorScrollAnchor) scheduleSourceScrollFrame();
  }

  function suppressSourceScrollReportsFor(milliseconds) {
    sourceScrollSuppressedUntil = performance.now() + milliseconds;
    editorScrollAnchor = null;
    lastReportedPosition = null;
  }

  function releaseEditorScrollAnchor() {
    editorScrollAnchor = null;
    programmaticScrollY = null;
    sourceScrollSuppressedUntil = 0;
  }

  function applyEditorScrollAnchor() {
    const { line, fraction } = editorScrollAnchor;
    const { byLine, maxY } = sourceGeometry();
    if (!byLine.length) return;

    // In a gap (for example a blank line), stay at the preceding block.
    const index = Math.max(0, lowerBound(byLine, line + 1, block => block.start) - 1);
    const block = byLine[index];
    const span = block.end - block.start + 1;
    const offset = clamp(line - block.start + fraction, 0, span);
    const scrollElement = documentScrollElement();
    const desiredY = clamp(block.top + offset / span * block.height - sourceScrollInset, 0, maxY);
    if (Math.abs(scrollElement.scrollTop - desiredY) >= 0.5) {
      scrollElement.scrollTo({ top: desiredY, behavior: 'instant' });
    }
    programmaticScrollY = scrollElement.scrollTop;
    lastReportedPosition = null;
  }

  function updateSourceScroll() {
    sourceScrollFrame = 0;
    if (!sourceScrollEnabled || article.hidden || activeDiagramDialog?.open) return;
    if (editorScrollAnchor) {
      // An incoming editor position or a layout change can move the preview.
      // Neither should scroll the editor back.
      applyEditorScrollAnchor();
      return;
    }

    const y = documentScrollElement().scrollTop;
    if (performance.now() < sourceScrollSuppressedUntil) return;
    if (programmaticScrollY !== null && Math.abs(y - programmaticScrollY) < 1) return;
    programmaticScrollY = null;

    const { byY } = sourceGeometry();
    if (!byY.length) return;
    const pageY = y + sourceScrollInset;
    const block = byY[Math.min(lowerBound(byY, pageY, item => item.top + item.height), byY.length - 1)];
    const span = block.end - block.start + 1;
    const sourceOffset = clamp((pageY - block.top) / block.height, 0, 1) * span;
    const lineOffset = Math.min(Math.floor(sourceOffset), span - 1);
    const line = block.start + lineOffset;
    const fraction = sourceOffset - lineOffset;
    if (lastReportedPosition?.line === line && Math.abs(lastReportedPosition.fraction - fraction) < 0.005) return;
    lastReportedPosition = { line, fraction };
    post('previewScrolled', { ...lastReportedPosition, revision: currentPayload.revision, pageID: currentPageID });
  }

  function scheduleSourceScrollFrame() {
    if (sourceScrollEnabled && !sourceScrollFrame) sourceScrollFrame = requestAnimationFrame(updateSourceScroll);
  }

  function onPreviewScroll() {
    if (editorScrollAnchor && programmaticScrollY !== null
        && Math.abs(documentScrollElement().scrollTop - programmaticScrollY) < 1) return;
    // Dragging the scrollbar and keyboard scrolling can move without a wheel event.
    if (editorScrollAnchor && programmaticScrollY !== null && sourceScrollGeometry) releaseEditorScrollAnchor();
    scheduleSourceScrollFrame();
  }

  const sourceResizeObserver = new ResizeObserver(invalidateSourceGeometry);

  function setScrollSync(enabled) {
    const next = Boolean(enabled);
    if (sourceScrollEnabled === next) return;
    sourceScrollEnabled = next;
    if (next) {
      sourceResizeObserver.observe(article);
      window.addEventListener('scroll', onPreviewScroll, { passive: true });
      window.addEventListener('wheel', releaseEditorScrollAnchor, { passive: true });
    } else {
      sourceResizeObserver.disconnect();
      window.removeEventListener('scroll', onPreviewScroll);
      window.removeEventListener('wheel', releaseEditorScrollAnchor);
      if (sourceScrollFrame) cancelAnimationFrame(sourceScrollFrame);
      sourceScrollFrame = 0;
      releaseEditorScrollAnchor();
      lastReportedPosition = null;
      sourceScrollGeometry = null;
    }
  }

  function scrollToSourcePosition(request) {
    if (!sourceScrollEnabled || activeDiagramDialog?.open) return;
    editorScrollAnchor = {
      line: Math.max(1, Math.floor(Number(request?.line) || 1)),
      fraction: clamp(Number(request?.fraction) || 0, 0, 1)
    };
    programmaticScrollY = null;
    scheduleSourceScrollFrame();
  }

  window.addEventListener('resize', invalidateSourceGeometry, { passive: true });
  article.addEventListener('load', invalidateSourceGeometry, true);
  article.addEventListener('error', invalidateSourceGeometry, true);
  document.fonts?.addEventListener('loadingdone', invalidateSourceGeometry);

  function escapeAttribute(value) {
    return String(value)
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
  }

  function escapeRegExp(value) {
    return String(value).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  function clearFindHighlights() {
    article.querySelectorAll('mark.mermark-find-match').forEach(mark => {
      mark.replaceWith(document.createTextNode(mark.textContent || ''));
    });
    article.normalize();
  }

  function findTextNodes() {
    const nodes = [];
    const walker = document.createTreeWalker(article, NodeFilter.SHOW_TEXT, {
      acceptNode(node) {
        const parent = node.parentElement;
        if (!node.nodeValue
            || !parent
            || parent.closest('script, style, svg, .diagram-tools, .diagram-navigation, .diagram-interaction-hint')) {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });

    let offset = 0;
    while (walker.nextNode()) {
      const node = walker.currentNode;
      const text = node.nodeValue || '';
      nodes.push({ node, text, start: offset, end: offset + text.length });
      offset += text.length;
    }
    return { nodes, text: nodes.map(entry => entry.text).join('') };
  }

  function advanceRegexAfterEmptyMatch(regex, text, index) {
    const codePoint = text.codePointAt(index);
    regex.lastIndex = index + (codePoint > 0xffff ? 2 : 1);
  }

  function searchFindText(text, query) {
    const source = findRegexEnabled ? query : escapeRegExp(query);
    const flags = `gu${findCaseSensitive ? '' : 'i'}`;
    const regex = new RegExp(source, flags);
    const matches = [];
    let match;

    while ((match = regex.exec(text)) !== null) {
      matches.push({
        start: match.index,
        end: match.index + match[0].length
      });
      if (match[0].length === 0) {
        advanceRegexAfterEmptyMatch(regex, text, match.index);
      }
      if (matches.length >= maxFindResults) {
        findResultsTruncated = regex.exec(text) !== null;
        break;
      }
    }
    return matches;
  }

  function highlightFindMatches(nodes, matches) {
    let matchOffset = 0;
    nodes.forEach(entry => {
      while (matchOffset < matches.length && matches[matchOffset].end <= entry.start) {
        matchOffset += 1;
      }
      const overlapping = [];
      for (let index = matchOffset; index < matches.length; index += 1) {
        const match = matches[index];
        if (match.start >= entry.end) break;
        if (match.end > entry.start) overlapping.push({ match, index });
      }
      if (overlapping.length === 0) return;

      const fragment = document.createDocumentFragment();
      let cursor = 0;
      for (const { match, index } of overlapping) {
        const start = Math.max(match.start, entry.start) - entry.start;
        const end = Math.min(match.end, entry.end) - entry.start;
        if (end <= start) continue;

        if (start > cursor) {
          fragment.append(document.createTextNode(entry.text.slice(cursor, start)));
        }
        const mark = document.createElement('mark');
        mark.className = 'mermark-find-match';
        mark.dataset.findIndex = String(index);
        mark.textContent = entry.text.slice(start, end);
        fragment.append(mark);
        cursor = end;
      }
      if (cursor < entry.text.length) {
        fragment.append(document.createTextNode(entry.text.slice(cursor)));
      }
      entry.node.parentNode?.replaceChild(fragment, entry.node);
    });
  }

  function updateFindStatus() {
    if (!findStatus) return;
    const query = findInput.value;
    if (findError) {
      findStatus.textContent = findError;
      findStatus.classList.add('has-error');
    } else if (!query) {
      findStatus.textContent = '';
      findStatus.classList.remove('has-error');
    } else if (findMatches.length === 0) {
      findStatus.textContent = '无结果';
      findStatus.classList.remove('has-error');
    } else {
      const suffix = findResultsTruncated ? '+' : '';
      findStatus.textContent = `${activeFindIndex + 1}/${findMatches.length}${suffix}`;
      findStatus.classList.remove('has-error');
    }
    findPreviousButton.disabled = findMatches.length === 0;
    findNextButton.disabled = findMatches.length === 0;
  }

  function setActiveFindMatch(index, shouldScroll = true) {
    article.querySelectorAll('mark.mermark-find-active').forEach(mark => {
      mark.classList.remove('mermark-find-active');
    });
    activeFindIndex = index;
    const activeMarks = [...article.querySelectorAll('mark.mermark-find-match')]
      .filter(mark => Number(mark.dataset.findIndex) === index);
    activeMarks.forEach(mark => mark.classList.add('mermark-find-active'));
    if (shouldScroll) {
      activeMarks[0]?.scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
    updateFindStatus();
  }

  function refreshFind(resetIndex = true) {
    const previousIndex = activeFindIndex;
    clearFindHighlights();
    findMatches = [];
    findError = '';
    findResultsTruncated = false;
    activeFindIndex = -1;

    const query = findInput.value;
    if (!query || article.hidden) {
      updateFindStatus();
      return;
    }

    const { nodes, text } = findTextNodes();
    try {
      findMatches = searchFindText(text, query);
    } catch (error) {
      findError = findRegexEnabled ? '正则表达式无效' : String(error.message || error);
      updateFindStatus();
      return;
    }

    highlightFindMatches(nodes, findMatches);
    if (findMatches.length > 0) {
      const nextIndex = resetIndex
        ? 0
        : Math.min(Math.max(previousIndex, 0), findMatches.length - 1);
      setActiveFindMatch(nextIndex, true);
    } else {
      updateFindStatus();
    }
  }

  function stepFind(direction) {
    if (findMatches.length === 0) return;
    const nextIndex = activeFindIndex < 0
      ? 0
      : (activeFindIndex + direction + findMatches.length) % findMatches.length;
    setActiveFindMatch(nextIndex);
  }

  function showFindBar() {
    const wasHidden = findBar.hidden;
    findBar.hidden = false;
    if (wasHidden && !findInput.value) {
      const selection = window.getSelection()?.toString().trim() || '';
      if (selection && selection.length <= 200) findInput.value = selection;
    }
    refreshFind();
    findInput.focus({ preventScroll: true });
    findInput.select();
  }

  function hideFindBar() {
    findBar.hidden = true;
    clearFindHighlights();
    findMatches = [];
    activeFindIndex = -1;
    findError = '';
    findResultsTruncated = false;
    updateFindStatus();
  }

  findInput.addEventListener('input', () => refreshFind());
  findInput.addEventListener('keydown', event => {
    if (event.key === 'Enter') {
      event.preventDefault();
      stepFind(event.shiftKey ? -1 : 1);
    } else if (event.key === 'Escape') {
      event.preventDefault();
      hideFindBar();
    }
  });
  findPreviousButton.addEventListener('click', () => stepFind(-1));
  findNextButton.addEventListener('click', () => stepFind(1));
  findCaseButton.addEventListener('click', () => {
    findCaseSensitive = !findCaseSensitive;
    findCaseButton.setAttribute('aria-pressed', String(findCaseSensitive));
    refreshFind();
  });
  findRegexButton.addEventListener('click', () => {
    findRegexEnabled = !findRegexEnabled;
    findRegexButton.setAttribute('aria-pressed', String(findRegexEnabled));
    refreshFind();
  });
  findCloseButton.addEventListener('click', hideFindBar);

  document.addEventListener('keydown', event => {
    const key = event.key.toLowerCase();
    if ((event.metaKey || event.ctrlKey) && key === 'f') {
      event.preventDefault();
      showFindBar();
      return;
    }
    if ((event.metaKey || event.ctrlKey) && key === 'g' && !findBar.hidden) {
      event.preventDefault();
      stepFind(event.shiftKey ? -1 : 1);
      return;
    }
    if (event.key === 'Escape' && !findBar.hidden) {
      event.preventDefault();
      hideFindBar();
    }
  });

  window.mermarkShowFind = showFindBar;
  window.mermarkHideFind = hideFindBar;
  window.mermarkFindNext = () => stepFind(1);
  window.mermarkFindPrevious = () => stepFind(-1);

  function createSlugger(environment) {
    const occurrences = new Map();
    return text => {
      const base = String(text)
        .toLowerCase()
        .trim()
        .replace(/[^\p{L}\p{N}\p{M}\- _]/gu, '')
        .replaceAll(' ', '-');
      const count = occurrences.get(base) || 0;
      occurrences.set(base, count + 1);
      if (count) environment.duplicateHeading = true;
      return count === 0 ? base : `${base}-${count}`;
    };
  }

  function taskListPlugin(md) {
    md.core.ruler.after('inline', 'mermark_task_lists', state => {
      for (let index = 2; index < state.tokens.length; index += 1) {
        const token = state.tokens[index];
        if (token.type !== 'inline' || !token.children?.length) continue;
        const first = token.children[0];
        if (first.type !== 'text') continue;
        const match = first.content.match(/^\[([ xX])\]\s+/);
        if (!match) continue;

        first.content = first.content.slice(match[0].length);
        const checkbox = new state.Token('html_inline', '', 0);
        const checked = match[1].toLowerCase() === 'x' ? ' checked' : '';
        checkbox.content = `<input type="checkbox" disabled${checked}>`;
        token.children.unshift(checkbox);

        for (let parent = index - 1; parent >= 0; parent -= 1) {
          if (state.tokens[parent].type === 'list_item_open') {
            state.tokens[parent].attrJoin('class', 'task-list-item');
            break;
          }
        }
      }
    });
  }

  function buildMarkdownRenderer() {
    const md = window.markdownit({
      html: false,
      breaks: false,
      linkify: true,
      typographer: false,
      highlight(code, language) {
        if (!window.hljs || !language) return '';
        const normalized = language.trim().toLowerCase();
        if (!normalized || normalized === 'mermaid' || !hljs.getLanguage(normalized)) return '';
        try {
          return hljs.highlight(code, { language: normalized, ignoreIllegals: true }).value;
        } catch (_) {
          return '';
        }
      }
    });

    const originalRenderToken = md.renderer.renderToken.bind(md.renderer);
    md.renderer.renderToken = (tokens, index, options) => {
      const token = tokens[index];
      if (token.nesting === 1 && token.map?.length === 2) {
        token.attrSet('data-source-line-start', String(token.map[0] + 1));
        token.attrSet('data-source-line-end', String(token.map[1]));
      }
      return originalRenderToken(tokens, index, options);
    };

    for (const ruleName of ['fence', 'code_block']) {
      const originalBlockRenderer = md.renderer.rules[ruleName];
      if (!originalBlockRenderer) continue;
      md.renderer.rules[ruleName] = (tokens, index, options, env, self) => {
        const token = tokens[index];
        const rendered = originalBlockRenderer(tokens, index, options, env, self);
        if (!token.map?.length || !rendered.startsWith('<pre')) return rendered;
        const start = String(token.map[0] + 1);
        const end = String(token.map[1]);
        return rendered.replace(
          '<pre',
          `<pre data-source-line-start="${start}" data-source-line-end="${end}"`
        );
      };
    }

    if (window.markdownitFootnote) md.use(window.markdownitFootnote);
    md.use(taskListPlugin);
    // Allow explicit line breaks without enabling raw HTML in Markdown.
    md.inline.ruler.before('html_inline', 'mermark_break', (state, silent) => {
      if (state.src.charCodeAt(state.pos) !== 60) return false;
      const match = /^<br\s*\/?>/i.exec(state.src.slice(state.pos, state.posMax));
      if (!match) return false;
      if (!silent) state.push('hardbreak', 'br', 0);
      state.pos += match[0].length;
      return true;
    });

    const originalHeadingOpen = md.renderer.rules.heading_open
      || ((tokens, index, options, env, self) => self.renderToken(tokens, index, options));
    md.renderer.rules.heading_open = (tokens, index, options, env, self) => {
      const inline = tokens[index + 1];
      const title = inline?.content || '';
      const slug = env.mermarkSlug ||= createSlugger(env);
      const id = slug(title) || `section-${index}`;
      tokens[index].attrSet('id', id);
      const sourceLine = Number.isInteger(tokens[index].map?.[0])
        ? tokens[index].map[0] + 1
        : null;
      if (sourceLine) tokens[index].attrSet('data-line', String(sourceLine));
      return `${originalHeadingOpen(tokens, index, options, env, self)}<a class="anchor" href="#${escapeAttribute(id)}" aria-label="链接到 ${escapeAttribute(title)}">#</a>`;
    };

    return md;
  }

  function sanitizeHTML(html) {
    return DOMPurify.sanitize(html, {
      USE_PROFILES: { html: true },
      RETURN_DOM_FRAGMENT: true,
      ADD_TAGS: ['input'],
      ADD_ATTR: [
        'checked',
        'disabled',
        'type',
        'class',
        'id',
        'aria-label',
        'data-line',
        'data-source-line-start',
        'data-source-line-end'
      ]
    });
  }

  function isExternal(value) {
    return /^(?:[a-z][a-z0-9+.-]*:|\/\/|#)/i.test(value);
  }

  function rewriteRelativeResources(root) {
    root.querySelectorAll('img[src]').forEach(image => {
      const original = image.getAttribute('src') || '';
      if (!original || isExternal(original) || original.startsWith('/')) return;
      const [path, fragment = ''] = original.split('#', 2);
      const suffix = fragment ? `#${fragment}` : '';
      image.src = `mermark-resource://local/${encodeURIComponent(path)}${suffix}`;
      image.loading = 'lazy';
    });
  }

  function wrapTables(root) {
    for (const table of root.querySelectorAll('table')) {
      const frame = document.createElement('div');
      frame.className = 'table-scroll';
      frame.setAttribute('role', 'region');
      frame.setAttribute('aria-label', '表格');
      frame.tabIndex = 0;
      Object.assign(frame.dataset, table.dataset);
      table.replaceWith(frame);
      frame.append(table);
    }
  }

  function normalizeMermaidError(error) {
    const text = error?.str || error?.message || String(error || 'Unknown Mermaid error');
    return text
      .replace(/^Error:\s*/i, '')
      .replace(/\n\s*at\s+.*$/gs, '')
      .trim();
  }

  const codeCopyTimers = new WeakMap();

  function makeCodeCopyButton() {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'code-copy-button';
    button.setAttribute('aria-label', '复制代码');
    button.title = '复制代码';
    button.innerHTML = diagramIcons.copy;
    return button;
  }

  function handleCodeCopyClick(button) {
    const code = button.closest('pre.code-block')?.querySelector(':scope > code');
    const source = code?.textContent || '';
    post('copyText', { text: source });
    button.classList.add('is-copied');
    button.setAttribute('aria-label', '已复制代码');
    button.title = '已复制代码';
    button.innerHTML = diagramIcons.check;
    clearTimeout(codeCopyTimers.get(button));
    codeCopyTimers.set(button, setTimeout(() => {
      button.classList.remove('is-copied');
      button.setAttribute('aria-label', '复制代码');
      button.title = '复制代码';
      button.innerHTML = diagramIcons.copy;
      codeCopyTimers.delete(button);
    }, 1400));
  }

  function addCodeCopyButtons() {
    article.querySelectorAll('pre').forEach(pre => {
      if (pre.classList.contains('code-block')) return;
      const code = pre.querySelector(':scope > code');
      if (!code) return;

      pre.classList.add('code-block');
      pre.append(makeCodeCopyButton());
    });
  }

  function makeDiagramCard() {
    const card = document.createElement('div');
    card.className = 'diagram-card';

    const tools = document.createElement('div');
    tools.className = 'diagram-tools';
    tools.setAttribute('aria-label', 'Mermaid 图表工具');

    const copySourceButton = document.createElement('button');
    copySourceButton.type = 'button';
    copySourceButton.textContent = '复制源码';

    const copySVGButton = document.createElement('button');
    copySVGButton.type = 'button';
    copySVGButton.textContent = '复制 SVG';
    copySVGButton.disabled = true;

    const saveSVGButton = document.createElement('button');
    saveSVGButton.type = 'button';
    saveSVGButton.textContent = '导出 SVG';
    saveSVGButton.disabled = true;

    const openButton = makeIconButton('放大查看', 'expand');
    openButton.disabled = true;

    tools.append(makeGridButton(), copySourceButton, copySVGButton, saveSVGButton, openButton);

    const stage = document.createElement('div');
    stage.className = 'diagram-stage';
    stage.setAttribute('role', 'img');
    card.append(tools, stage);

    return { card, stage, openButton, copySourceButton, copySVGButton, saveSVGButton };
  }

  function diagramConfig() {
    const isDark = currentTheme ? Boolean(currentTheme.isDark) : media.matches;
    const themeMermaid = currentTheme?.mermaid;
    const p = {
      background: themeMermaid?.background || (isDark ? '#0d1117' : '#ffffff'),
      mainBkg: themeMermaid?.mainBkg || (isDark ? '#161b22' : '#ffffff'),
      textColor: themeMermaid?.textColor || (isDark ? '#e6edf3' : '#0f172a'),
      nodeBorder: themeMermaid?.nodeBorder || (isDark ? '#3d444d' : '#cbd5e1'),
      secondaryBkg: themeMermaid?.secondaryBkg || (isDark ? '#1c2128' : '#f8fafc'),
      secondaryBorder: themeMermaid?.secondaryBorder || (isDark ? '#3d444d' : '#cbd5e1'),
      clusterBkg: themeMermaid?.clusterBkg || (isDark ? '#12171e' : '#f8fafc'),
      clusterBorder: themeMermaid?.clusterBorder || (isDark ? '#30363d' : '#cbd5e1'),
      noteBkg: themeMermaid?.noteBkg || (isDark ? '#1c232d' : '#f1f5f9'),
      noteBorder: themeMermaid?.noteBorder || (isDark ? '#3d444d' : '#cbd5e1'),
      noteText: themeMermaid?.noteText || (isDark ? '#c9d1d9' : '#334155'),
      lineColor: themeMermaid?.lineColor || (isDark ? '#8b949e' : '#64748b'),
      actorLineColor: themeMermaid?.actorLineColor || (isDark ? '#3d444d' : '#cbd5e1'),
      edgeLabelBackground: themeMermaid?.edgeLabelBackground || (isDark ? '#0d1117' : '#ffffff')
    };
    const themeCSS = [
      '.node rect, .node .basic.label-container, .node .label-container { rx: 8px; ry: 8px; stroke-width: 1.5px; }',
      '.node polygon { stroke-width: 1.5px; }',
      '.cluster rect { rx: 12px; ry: 12px; stroke-width: 1.25px; stroke-dasharray: 5 4; }',
      '.cluster-label text, .cluster-label span { font-weight: 600; font-size: 13px; }',
      '.edgePath .path, .flowchart-link { stroke-width: 1.5px; }',
      '.edgeLabel rect { rx: 4px; ry: 4px; opacity: 0.96; }',
      '.actor { rx: 8px; ry: 8px; stroke-width: 1.4px; }',
      '.actor-line { stroke-dasharray: 4 4; }',
      '.note { rx: 8px; ry: 8px; stroke-width: 1.3px; }',
      '.labelBox { rx: 6px; ry: 6px; stroke-width: 1.2px; }',
      '.messageLine0, .messageLine1 { stroke-width: 1.5px; }',
      '.statediagram-state rect.basic, .classGroup rect, .er.entityBox { rx: 8px; ry: 8px; stroke-width: 1.4px; }',
      '.nodeLabel, .node text, .actor text { font-weight: 500; }'
    ].join('\n');
    return {
      startOnLoad: false,
      securityLevel: 'strict',
      suppressErrorRendering: true,
      theme: themeMermaid?.theme || 'base',
      htmlLabels: false,
      themeVariables: {
        darkMode: isDark,
        fontFamily: '-apple-system, BlinkMacSystemFont, "PingFang SC", "Hiragino Sans GB", sans-serif',
        fontSize: '14px',
        background: p.background,
        mainBkg: p.mainBkg,
        primaryColor: p.mainBkg,
        primaryTextColor: p.textColor,
        primaryBorderColor: p.nodeBorder,
        secondaryColor: p.secondaryBkg,
        secondaryTextColor: p.textColor,
        secondaryBorderColor: p.secondaryBorder,
        tertiaryColor: p.clusterBkg,
        tertiaryTextColor: p.textColor,
        tertiaryBorderColor: p.clusterBorder,
        nodeBkg: p.mainBkg,
        nodeBorder: p.nodeBorder,
        nodeTextColor: p.textColor,
        textColor: p.textColor,
        titleColor: p.textColor,
        lineColor: p.lineColor,
        arrowheadColor: p.lineColor,
        edgeLabelBackground: p.edgeLabelBackground,
        clusterBkg: p.clusterBkg,
        clusterBorder: p.clusterBorder,
        noteBkgColor: p.noteBkg,
        noteTextColor: p.noteText,
        noteBorderColor: p.noteBorder,
        actorBkg: p.mainBkg,
        actorBorder: p.nodeBorder,
        actorTextColor: p.textColor,
        actorLineColor: p.actorLineColor,
        signalColor: p.lineColor,
        signalTextColor: p.textColor,
        labelBoxBkgColor: p.secondaryBkg,
        labelBoxBorderColor: p.secondaryBorder,
        labelTextColor: p.textColor,
        loopTextColor: p.textColor,
        activationBkgColor: p.secondaryBkg,
        activationBorderColor: p.nodeBorder,
        attributeBackgroundColorOdd: p.mainBkg,
        attributeBackgroundColorEven: p.secondaryBkg
      },
      flowchart: {
        useMaxWidth: true,
        wrappingWidth: 360,
        padding: 20,
        nodeSpacing: 52,
        rankSpacing: 60,
        diagramPadding: 24,
        curve: 'basis'
      },
      sequence: {
        useMaxWidth: true,
        diagramMarginX: 32,
        diagramMarginY: 20,
        actorMargin: 64,
        width: 150,
        height: 52,
        boxMargin: 14,
        boxTextMargin: 8,
        noteMargin: 14,
        messageMargin: 44,
        mirrorActors: true
      },
      state: { padding: 14 },
      er: { layoutDirection: 'TB', entityPadding: 16, fontSize: 13 },
      gantt: { barHeight: 26, barGap: 8, topPadding: 44, fontSize: 12 },
      themeCSS
    };
  }

  const mermaidScript = 'vendor/mermaid.min.js';
  let mermaidReady = null;
  let initializedMermaidKey = null;

  function ensureMermaid() {
    if (!mermaidReady) {
      const script = document.createElement('script');
      script.src = mermaidScript;
      mermaidReady = new Promise((resolve, reject) => {
        script.addEventListener('load', () => {
          if (window.mermaid?.render) resolve(window.mermaid);
          else reject(new Error('Mermaid runtime failed to initialize'));
        }, { once: true });
        script.addEventListener('error', () => reject(new Error('Mermaid runtime failed to load')), { once: true });
        document.head.append(script);
      }).catch(error => {
        script.remove();
        mermaidReady = null;
        throw error;
      });
    }
    return mermaidReady;
  }

  function makeDiagramRecord() {
    const record = makeDiagramCard();
    record.source = '';
    record.renderedSource = null;
    record.configKey = null;
    record.attemptedSource = null;
    record.attemptedConfig = null;
    record.status = document.createElement('div');
    record.status.className = 'diagram-error';
    record.status.setAttribute('aria-live', 'polite');
    record.status.hidden = true;
    record.card.append(record.status);

    record.copySourceButton.addEventListener('click', () => post('copyText', { text: record.source }));
    record.copySVGButton.addEventListener('click', () => {
      if (!record.copySVGButton.disabled) post('copyText', { text: record.svgMarkup });
    });
    record.saveSVGButton.addEventListener('click', () => {
      if (!record.saveSVGButton.disabled) post('saveSVG', { text: record.svgMarkup, name: `diagram-${record.index + 1}` });
    });
    record.openButton.addEventListener('click', () => {
      if (record.openButton.disabled) return;
      record.openButton.focus({ preventScroll: true });
      if (nativeBridge) {
        post('openDiagram', { svg: record.svgMarkup, number: record.index + 1 });
      } else {
        activeDiagramDialog = showDiagram(record.svgMarkup, record.index + 1, () => { activeDiagramDialog = null; });
      }
    });
    return record;
  }

  function setDiagramStatus(record, message = '') {
    record.status.textContent = message;
    record.status.hidden = !message;
    const enabled = Boolean(record.svgMarkup) && !message;
    record.openButton.disabled = !enabled;
    record.copySVGButton.disabled = !enabled;
    record.saveSVGButton.disabled = !enabled;
  }

  function reconcileDiagrams(fragment, configKey) {
    const items = [...fragment.querySelectorAll(diagramSelector)].map(code => ({
      placeholder: code.parentElement,
      source: code.textContent || '',
      start: code.parentElement.dataset.sourceLineStart,
      end: code.parentElement.dataset.sourceLineEnd,
      record: null
    }));
    const unused = new Set(diagramRecords);
    const byLine = new Map(diagramRecords.map(record => [record.card.dataset.sourceLineStart, record]));
    const bySource = new Map();
    for (const record of [...diagramRecords].reverse()) {
      if (!bySource.has(record.source)) bySource.set(record.source, []);
      bySource.get(record.source).push(record);
    }

    // Match the common ends first. An edit can shift the source lines of
    // identical siblings, so line numbers alone cannot select the instance.
    const match = (item, record) => {
      if (record?.source !== item.source || !unused.delete(record)) return false;
      item.record = record;
      return true;
    };
    let start = 0;
    while (start < items.length && match(items[start], diagramRecords[start])) start++;
    let nextEnd = items.length;
    let priorEnd = diagramRecords.length;
    while (nextEnd > start && priorEnd > start && match(items[nextEnd - 1], diagramRecords[priorEnd - 1])) {
      nextEnd--;
      priorEnd--;
    }
    for (const item of items) {
      if (!item.record) match(item, byLine.get(item.start));
    }
    for (const item of items) {
      if (item.record) continue;
      const matches = bySource.get(item.source);
      while (matches?.length) {
        const record = matches.pop();
        if (unused.delete(record)) {
          item.record = record;
          break;
        }
      }
    }
    if (items.length === diagramRecords.length) {
      items.forEach((item, index) => {
        if (item.record) return;
        const sameLine = byLine.get(item.start);
        const previous = unused.has(sameLine) ? sameLine : diagramRecords[index];
        if (unused.delete(previous)) item.record = previous;
      });
    }

    const pending = [];
    diagramRecords = items.map((item, index) => {
      const record = item.record ?? makeDiagramRecord();
      record.source = item.source;
      record.index = index;
      record.card.dataset.diagramIndex = String(index + 1);
      record.stage.setAttribute('aria-label', `Mermaid 图表 ${index + 1}`);
      for (const [key, value] of [['sourceLineStart', item.start], ['sourceLineEnd', item.end]]) {
        if (value) record.card.dataset[key] = value;
        else delete record.card.dataset[key];
      }
      if (record.renderedSource === item.source && record.configKey === configKey) {
        record.error = null;
        setDiagramStatus(record);
      } else if (record.attemptedSource === item.source && record.attemptedConfig === configKey && record.error) {
        setDiagramStatus(record, record.error);
      } else {
        record.error = null;
        setDiagramStatus(record, record.svgMarkup ? '图表更新中，暂显示上次成功结果。' : '图表渲染中…');
        pending.push(record);
      }
      item.placeholder.replaceWith(record.card);
      return record;
    });
    for (const record of unused) {
      record.navigation?.destroy();
      record.svgMarkup = '';
      record.source = '';
      record.renderedSource = null;
      record.attemptedSource = null;
    }
    return pending;
  }

  async function renderMermaidBlocks(job, pending, config, configKey) {
    const runtime = await ensureMermaid();
    if (!isCurrent(job)) return;
    if (initializedMermaidKey !== configKey) {
      runtime.initialize(config);
      initializedMermaidKey = configKey;
    }

    for (const record of pending) {
      if (!isCurrent(job)) return;
      const source = record.source;
      try {
        const id = `mermark-diagram-${Date.now()}-${diagramSequence++}`;
        const rendered = await runtime.render(id, source);
        if (!isCurrent(job)) return;
        const fragment = DOMPurify.sanitize(rendered.svg, {
          USE_PROFILES: { svg: true, svgFilters: true },
          ADD_TAGS: ['foreignObject'],
          RETURN_DOM_FRAGMENT: true
        });
        const svg = fragment.querySelector('svg');
        if (!svg) throw new Error('Mermaid did not return SVG output');
        const markup = svg.outerHTML;
        record.navigation?.destroy();
        record.navigation = attachDiagramNavigation(record.stage, svg);
        rendered.bindFunctions?.(record.stage);
        record.svgMarkup = markup;
        record.renderedSource = source;
        record.configKey = configKey;
        record.error = null;
        setDiagramStatus(record);
      } catch (error) {
        if (!isCurrent(job)) return;
        const stale = record.svgMarkup ? '暂显示上次成功结果。' : '';
        record.error = `Mermaid 渲染失败。${stale}${normalizeMermaidError(error)}`;
        setDiagramStatus(record, record.error);
      }
      record.attemptedSource = source;
      record.attemptedConfig = configKey;
      invalidateSourceGeometry();
    }
  }
  function hashString128(value) {
    let h1 = 0x811c9dc5;
    let h2 = 0x9e3779b1;
    let h3 = 0x85ebca77;
    let h4 = 0xc2b2ae3d;
    for (let i = 0; i < value.length; i += 1) {
      const code = value.charCodeAt(i);
      h1 = Math.imul(h1 ^ code, 0x01000193);
      h2 = Math.imul(h2 ^ (code + i), 0x85ebca6b);
      h3 = Math.imul(h3 ^ (code ^ (i & 0xff)), 0xc2b2ae35);
      h4 = Math.imul(h4 ^ ((code << 5) | (i & 0x1f)), 0x27d4eb2f);
    }
    return `${value.length}:${h1 >>> 0}:${h2 >>> 0}:${h3 >>> 0}:${h4 >>> 0}`;
  }

  function blockSignature(node) {
    const raw = node.nodeType === Node.ELEMENT_NODE ? node.outerHTML : (node.nodeValue || '');
    if (raw.length <= 128) return `=${raw}`;
    return `#${hashString128(raw)}:${raw.slice(0, 24)}:${raw.slice(-24)}`;
  }

  function reconcileBody(fragment, canReuse) {
    if (!canReuse) {
      article.replaceChildren(fragment);
      bodyBlocks = null;
      return;
    }

    const next = [...fragment.childNodes].map(node => ({
      node,
      signature: blockSignature(node)
    }));
    if (!bodyBlocks) {
      article.replaceChildren(fragment);
    } else {
      // Compare the sanitized top-level blocks. Their signatures include all
      // generated source ranges, so moved lines can never keep a stale map.
      let start = 0;
      while (start < Math.min(bodyBlocks.length, next.length)
          && bodyBlocks[start].signature === next[start].signature) {
        next[start] = bodyBlocks[start];
        start++;
      }

      let oldEnd = bodyBlocks.length;
      let newEnd = next.length;
      while (oldEnd > start && newEnd > start
          && bodyBlocks[oldEnd - 1].signature === next[newEnd - 1].signature) {
        next[--newEnd] = bodyBlocks[--oldEnd];
      }

      const anchor = bodyBlocks[oldEnd]?.node || null;
      let cursor = bodyBlocks[start]?.node || anchor;
      for (let index = start; index < newEnd; index++) {
        const prior = index < oldEnd ? bodyBlocks[index] : null;
        if (prior && prior.signature === next[index].signature) {
          next[index] = prior;
        } else {
          article.insertBefore(next[index].node, cursor);
          prior?.node.remove();
        }
        cursor = prior ? bodyBlocks[index + 1]?.node || anchor : anchor;
      }
      for (let index = newEnd; index < oldEnd; index++) bodyBlocks[index].node.remove();
    }
    bodyBlocks = next;
  }

  const markdownRenderer = buildMarkdownRenderer();
  const diagramSelector = 'pre > code:is([class~="language-mermaid" i], [class~="lang-mermaid" i], [class~="mermaid" i])';

  function renderBody(job, configKey) {
    const directoryChanged = currentPayload.baseDirectory !== job.baseDirectory;
    if (activeDiagramDialog?.open) activeDiagramDialog.close();
    clearFindHighlights();
    runtimeErrorBox?.remove();
    runtimeErrorBox = null;
    currentPayload = job;
    invalidateSourceGeometry();
    const source = job.markdown;

    if (!source.trim()) {
      for (const record of diagramRecords) {
        record.navigation?.destroy();
        record.svgMarkup = '';
        record.source = '';
        record.renderedSource = null;
        record.attemptedSource = null;
      }
      diagramRecords = [];
      article.replaceChildren();
      bodyBlocks = null;
      article.hidden = true;
      emptyState.hidden = false;
      refreshFind();
      return [];
    }

    article.hidden = false;
    emptyState.hidden = true;
    // Parse the full document first. Reference resolution and headings must
    // see the surrounding text even when the resulting DOM block is reused.
    const environment = {};
    const html = markdownRenderer.render(source, environment);
    const fragment = sanitizeHTML(html);
    wrapTables(fragment);
    rewriteRelativeResources(fragment);
    const pending = reconcileDiagrams(fragment, configKey);
    const canReuse = !diagramRecords.length && !environment.references && !environment.footnotes && !environment.duplicateHeading;
    if (directoryChanged) bodyBlocks = null;
    reconcileBody(fragment, canReuse);
    addCodeCopyButtons();
    if (!findBar.hidden && findInput.value) refreshFind();
    return pending;
  }

  function expectRevision(revision, pageID = '') {
    if (currentPageID === null) currentPageID = pageID;
    if (pageID !== currentPageID || !Number.isSafeInteger(revision) || revision < latestRevision) return false;
    if (revision > latestRevision) {
      clearTimeout(diagramTimer);
      diagramTimer = null;
    }
    latestRevision = revision;
    return true;
  }

  function isCurrent(job) {
    return activeRender === job && job.revision === latestRevision && job.pageID === currentPageID;
  }

  function renderCompleted(job) {
    if (!isCurrent(job)) return;
    completedPayload = job;
    const diagramError = diagramRecords.some(record => record.error)
      ? '部分 Mermaid 图表渲染失败，请修正图表后再导出。'
      : null;
    post('previewRendered', { revision: job.revision, pageID: job.pageID, diagramError });
  }

  function requestRender(payload, force = false) {
    const job = {
      markdown: String(payload?.markdown ?? ''),
      baseDirectory: String(payload?.baseDirectory ?? ''),
      revision: Number(payload?.revision),
      pageID: String(payload?.pageID ?? ''),
      diagramDelayMilliseconds: force ? 0 : Math.max(0, Math.min(300, Number(payload?.diagramDelayMilliseconds) || 0))
    };
    if (!expectRevision(job.revision, job.pageID)) return;
    if (!force && activeRender?.revision === job.revision) return;
    activeRender = job;
    clearTimeout(diagramTimer);
    diagramTimer = null;
    if (force) post('previewRendering', { revision: job.revision, pageID: job.pageID });
    const config = diagramConfig();
    // The bundled asset is fixed for the lifetime of this preview page.
    const configKey = JSON.stringify([mermaidScript, config]);
    job.configKey = configKey;
    if (!force && completedPayload?.markdown === job.markdown && completedPayload.baseDirectory === job.baseDirectory
        && (!diagramRecords.length || completedPayload.configKey === configKey)) {
      currentPayload = job;
      renderCompleted(job);
      return;
    }

    completedPayload = null;
    try {
      const pending = renderBody(job, configKey);
      if (!pending.length) {
        renderCompleted(job);
        return;
      }

      // Mermaid's renderer is shared. Serialize diagram work while allowing
      // the latest HTML to replace the visible body immediately.
      const draw = () => {
        diagramTimer = null;
        diagramWork = diagramWork.then(async () => {
          if (!isCurrent(job)) return;
          try {
            await renderMermaidBlocks(job, pending, config, configKey);
            invalidateSourceGeometry();
            if (isCurrent(job) && !findBar.hidden && findInput.value) refreshFind();
            renderCompleted(job);
          } catch (error) {
            if (isCurrent(job)) showPreviewError(error, job);
          }
        });
      };
      if (job.diagramDelayMilliseconds > 0) diagramTimer = setTimeout(draw, job.diagramDelayMilliseconds);
      else draw();
    } catch (error) {
      showPreviewError(error, job);
    }
  }

  function isRenderedRevision(revision, pageID) {
    return completedPayload?.revision === revision && latestRevision === revision && currentPageID === pageID
      && diagramRecords.every(record => !record.error);
  }

  function showPreviewError(error, job) {
    const errorBox = runtimeErrorBox ??= document.createElement('div');
    errorBox.className = 'diagram-error preview-runtime-error';
    errorBox.textContent = `预览渲染失败：${normalizeMermaidError(error)}`;
    article.hidden = false;
    emptyState.hidden = true;
    article.prepend(errorBox);
    invalidateSourceGeometry();
    post('previewError', { revision: job.revision, pageID: job.pageID, message: normalizeMermaidError(error) });
  }

  article.addEventListener('click', event => {
    const copyButton = event.target.closest('button.code-copy-button');
    if (copyButton) {
      event.preventDefault();
      handleCodeCopyClick(copyButton);
      return;
    }

    const link = event.target.closest('a[href]');
    if (!link) return;
    const href = link.getAttribute('href') || '';

    if (href.startsWith('#')) {
      event.preventDefault();
      const target = document.getElementById(decodeURIComponent(href.slice(1)));
      suppressSourceScrollReportsFor(450);
      target?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      return;
    }

    event.preventDefault();
    post('openLink', { href });
  });

  window.mermarkRender = requestRender;
  window.mermarkExpectRevision = expectRevision;
  window.mermarkIsRenderedRevision = isRenderedRevision;

  window.mermarkScrollToHeading = request => {
    const line = Number(request?.line);
    const title = String(request?.title || '').trim().toLowerCase();
    const headings = [...article.querySelectorAll('h1, h2, h3, h4, h5, h6')];
    const heading = headings.find(node => Number(node.dataset.line) === line)
      || headings.find(node => node.textContent.replace(/^#/, '').trim().toLowerCase() === title);
    if (!heading) return;

    headings.forEach(node => node.classList.remove('navigation-target'));
    heading.classList.remove('navigation-target');
    void heading.offsetWidth;
    heading.classList.add('navigation-target');
    suppressSourceScrollReportsFor(450);
    heading.scrollIntoView({ behavior: 'smooth', block: 'start' });
  };

  window.mermarkScrollToSourcePosition = scrollToSourcePosition;
  window.mermarkSetScrollSync = setScrollSync;

  window.mermarkExportHTML = (stylesheets = {}) => {
    if (!completedPayload || !isRenderedRevision(completedPayload.revision, completedPayload.pageID)) {
      throw new Error('Preview or Mermaid diagrams are not ready for export');
    }
    const clone = article.cloneNode(true);
    clone.querySelectorAll('mark.mermark-find-match').forEach(mark => {
      mark.replaceWith(document.createTextNode(mark.textContent || ''));
    });
    clone.querySelectorAll('.code-copy-button, .diagram-tools, .diagram-navigation, .diagram-interaction-hint')
      .forEach(node => node.remove());
    clone.querySelectorAll('pre.code-block').forEach(pre => pre.classList.remove('code-block'));
    clone.querySelectorAll('.diagram-viewport').forEach(stage => {
      const svg = stage.querySelector('.diagram-canvas > svg');
      if (!svg) return;
      const cleanSVG = svg.cloneNode(true);
      cleanSVG.removeAttribute('width');
      cleanSVG.removeAttribute('height');
      cleanSVG.style.width = '100%';
      cleanSVG.style.height = 'auto';
      cleanSVG.style.maxWidth = `min(100%, ${readSVGSize(svg).width * 1.25}px)`;
      stage.classList.remove('diagram-viewport', 'is-dragging');
      stage.classList.add('diagram-export-stage');
      stage.removeAttribute('style');
      stage.style.backgroundColor = getComputedStyle(article.querySelector('.diagram-stage')).backgroundColor;
      stage.removeAttribute('tabindex');
      stage.replaceChildren(cleanSVG);
    });
    const styles = [...document.styleSheets].map(sheet => {
      try {
        const mediaQuery = sheet.media?.mediaText?.trim();
        if (sheet.disabled || mediaQuery === 'not all') return '';
        const rules = stylesheets[sheet.ownerNode?.getAttribute('href')]
          ?? [...sheet.cssRules].map(rule => rule.cssText).join('\n');
        return mediaQuery && mediaQuery !== 'all' ? `@media ${mediaQuery} {\n${rules}\n}` : rules;
      } catch (_) {
        return '';
      }
    }).filter(Boolean).join('\n');
    const activeThemeID = escapeAttribute(document.documentElement.dataset.theme || (media.matches ? 'github-dark' : 'github-light'));
    const activeAppearance = document.documentElement.dataset.appearance || (media.matches ? 'dark' : 'light');
    return `<!doctype html>
<html lang="zh-CN" data-theme="${activeThemeID}" data-appearance="${activeAppearance}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Markdown Document</title>
<style>${styles}</style>
</head>
<body>${clone.outerHTML}</body>
</html>`;
  };


  function applyFontSizeToPreview(size) {
    const px = Math.max(8, Math.min(32, Number(size) || 13));
    // Apply the size to the Markdown container itself. Changing the document
    // root would also resize every rem-based margin and padding in the
    // GitHub stylesheet while leaving its fixed article font-size unchanged.
    article.style.fontSize = px + 'px';
    invalidateSourceGeometry();
  }

  function escapeAttribute(value) {
    return String(value).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  }

  function applyThemeToPreview(theme, options = {}) {
    if (!theme || typeof theme !== 'object') return;
    const isDark = Boolean(theme.isDark);
    const id = typeof theme.id === 'string' && theme.id ? theme.id : (isDark ? 'github-dark' : 'github-light');
    const previousMermaidKey = JSON.stringify(diagramConfig());
    currentTheme = {
      id,
      isDark,
      mermaid: theme.mermaid && typeof theme.mermaid === 'object' ? { ...theme.mermaid } : null
    };

    const lightLink = document.getElementById('gh-light-css');
    const darkLink = document.getElementById('gh-dark-css');
    if (lightLink) {
      lightLink.disabled = isDark;
      lightLink.media = isDark ? 'not all' : 'all';
    }
    if (darkLink) {
      darkLink.disabled = !isDark;
      darkLink.media = isDark ? 'all' : 'not all';
    }

    document.documentElement.dataset.theme = id;
    document.documentElement.dataset.appearance = isDark ? 'dark' : 'light';
    document.documentElement.style.colorScheme = isDark ? 'dark' : 'light';

    const nextMermaidKey = JSON.stringify(diagramConfig());
    const hasDiagrams = Boolean(article.querySelector('.diagram-stage') || article.querySelector(diagramSelector));
    const hasRenderedRevision = currentPayload && Number.isSafeInteger(currentPayload.revision);

    clearTimeout(themeMermaidTimer);
    themeMermaidTimer = null;

    if (hasDiagrams && hasRenderedRevision && previousMermaidKey !== nextMermaidKey) {
      if (options.isPreview) {
        themeMermaidTimer = setTimeout(() => {
          themeMermaidTimer = null;
          requestRender(currentPayload, true);
        }, 220);
      } else {
        requestRender(currentPayload, true);
      }
    }
    invalidateSourceGeometry();
  }

  window.mermarkSetFontSize = size => {
    applyFontSizeToPreview(size);
  };

  window.mermarkSetTheme = (theme, options = {}) => {
    applyThemeToPreview(theme, options);
  };

  media.addEventListener('change', () => {
    if (currentTheme) return;
    if (article.querySelector('.diagram-stage') || article.querySelector(diagramSelector)) {
      requestRender(currentPayload, true);
    } else {
      invalidateSourceGeometry();
    }
  });
  post('previewReady');
})();
