import { matchFiles } from './quick-open.js';
import { destinationSpan } from './move-references.js';
import { sourceHeadings } from './outline.js';
import { referenceEntries, relatedEntries } from './references.js';

export function headingTargets(headings) {
  const used = new Set(), counts = new Map();
  return headings.map(heading => {
    const base = heading.title.normalize().trim().toLowerCase().replace(/[^\p{L}\p{M}\p{N}_\s-]/gu,'').replace(/\s+/g,'-') || 'heading';
    let id = base, n = counts.get(base) || 0;
    while (used.has(id)) id = base + '-' + ++n;
    counts.set(base,n);
    used.add(id);
    return { ...heading, id };
  });
}

export function relativeAddress(from, to) {
  const parts = from.split('/').slice(0,-1), target = to.split('/');
  let i = 0;
  while (i < parts.length && parts[i] === target[i]) i++;
  const encode = name => encodeURIComponent(name).replace(/[!'()*]/g, ch => '%' + ch.charCodeAt(0).toString(16).toUpperCase());
  return [...Array(parts.length - i).fill('..'), ...target.slice(i).map(encode)].join('/');
}

export function splitAddress(address) {
  if (!address || /^(?:\/|[a-z][a-z\d+.-]*:)/i.test(address) || /[\\\u0000-\u001f]/.test(address)) {
    throw Error('仅支持相对文档地址和标题链接');
  }
  const index = address.indexOf('#');
  const path = (index < 0 ? address : address.slice(0,index)).split('?')[0];
  let fragment;
  try { fragment = index < 0 ? '' : decodeURIComponent(address.slice(index+1)); }
  catch { throw Error('标题片段编码无效'); }
  if (!path && !fragment) throw Error('链接缺少文件名或标题');
  return { path, fragment };
}

export function linkAt(text, tree, start, end) {
  const entries = referenceEntries(text, tree);
  const entry = entries.filter(e => ['link','linkReference','definition'].includes(e.type) &&
    e.start <= start && e.end >= end).at(-1);
  if (!entry) return null;
  return entry.type === 'linkReference' ? relatedEntries(entries,entry).definition : entry;
}

export function linkEdit(text, tree, start, end, label, address, parse) {
  const entry = linkAt(text, tree, start, end);
  // The parser decodes escapes and entities. Accepting its displayed URL must not reserialize the source.
  if (entry && address === entry.url) return { next:text };
  if (!address || /[\s<>\\]/.test(address) || /^(?!https?:|mailto:)[a-z][a-z\d+.-]*:/i.test(address)) {
    throw Error('请填写有效链接，路径中的空格请使用 %20');
  }
  let value = address;
  if (entry) {
    let span;
    function find(node) {
      if (node.type === entry.type && node.position.start.offset === entry.start) span = destinationSpan(node);
      else node.children?.forEach(find);
    }
    find(tree);
    if (!span && entry.type === 'link' && entry.url === '' && entry.fragment.endsWith(']()')) {
      span = [entry.end-1,entry.end-1];
    }
    if (!span) throw Error('无法定位地址，请在源码模式编辑');
    [start,end] = span;
    if (text[start] === '<') { start++; end--; }
  } else {
    if (!label.trim() || /[\r\n]/.test(label) || text.slice(start,end).includes('\n')) throw Error('请使用单行链接文字');
    value = '[' + label + '](' + address + ')';
  }
  const next = text.slice(0,start) + value + text.slice(end);
  const check = referenceEntries(next,parse(next)).find(e => e.type === (entry?.type ?? 'link') &&
    e.start === (entry?.start ?? start) && e.end === (entry ? entry.end + value.length - (end-start) : start+value.length));
  if (check?.url !== address) throw Error('该位置或地址无法生成有效链接，请核对 Markdown');
  return { next, start, end, value };
}

export function showLinkEditor({dialog, api, text, start, end, parse, apply, current}) {
  const address = dialog.querySelector('#link-address'), label = dialog.querySelector('#link-label');
  const list = dialog.querySelector('#link-options'), headings = dialog.querySelector('select');
  const status = dialog.querySelector('[role=status]'), form = dialog.querySelector('form');
  const tree = parse(text), entry = linkAt(text,tree,start,end);
  let options = [], path, version = 0, closed = false;
  label.readOnly = !!entry;
  label.value = entry ? entry.fragment : text.slice(start,end);
  address.value = entry?.url || '';
  status.textContent = '';
  function outline(body) {
    const items = headingTargets(sourceHeadings(body,parse));
    headings.replaceChildren(new Option('不指定标题',''),...items.map(h =>
      new Option(h.title + '  ·  #' + h.id, h.id)));
    headings.disabled = !items.length;
  }
  function render() {
    list.replaceChildren();
    for (const row of matchFiles(options,address.value.split('#')[0]).slice(0,6)) {
      const button = document.createElement('button');
      button.type = 'button';
      button.textContent = decodeURIComponent(row.relative);
      button.title = row.path + '/' + row.name;
      button.onclick = async () => {
        const request = ++version;
        address.value = path = row.relative;
        if (!label.value && !entry) label.value = row.name.replace(/\.[^.]+$/, '');
        list.replaceChildren(); headings.disabled = true;
        status.textContent = '正在读取已保存的标题…';
        try {
          const body = await api.linkHeadings(row.id);
          if (closed || request !== version) return;
          outline(body);
          status.textContent = headings.disabled ? '目标文档没有标题' : '可选择目标文档中已保存的标题';
        } catch (error) { if (!closed && request === version) status.textContent = error.message; }
      };
      list.append(button);
    }
  }
  address.oninput = () => {
    version++; status.textContent = ''; path = '';
    if (!address.value || address.value.startsWith('#')) outline(text);
    else { headings.replaceChildren(new Option('选择候选文档以读取标题','')); headings.disabled = true; }
    render();
  };
  headings.onchange = () => {
    address.value = (path || '') + (headings.value ? '#' + encodeURIComponent(headings.value) : '');
  };
  form.onsubmit = event => {
    event.preventDefault();
    try {
      if (!current()) throw Error('文档或输入状态已变化，请重新选择');
      const change = linkEdit(text,tree,start,end,label.value,address.value,parse);
      if (change.next !== text) apply(change);
      dialog.close();
    } catch (error) { status.textContent = error.message; }
  };
  dialog.querySelector('[data-cancel]').onclick = () => dialog.close();
  dialog.addEventListener('close', () => {
    closed = true;
    if (dialog.open) return;
    list.replaceChildren();
    headings.replaceChildren();
    form.onsubmit = address.oninput = headings.onchange = null;
    api.quickCancel();
  }, {once:true});
  dialog.showModal();
  address.oninput();
  address.focus(); address.select();
  api.linkStart().then(async from => {
    if (closed || !from) return;
    const result = await api.quickFiles();
    if (closed || !result) return;
    options = result.rows.map(row => ({...row, relative:relativeAddress(from,row.path+'/'+row.name)}));
    if (!path) render();
    if (result.notice) status.textContent = result.notice;
  }).catch(error => { if (!closed) status.textContent = error.message; });
}
