import mermaid from 'mermaid';
import katex from 'katex';
import { Plugin } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';
import { isMathBlock } from './fenced-code.js';

mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
  flowchart: { htmlLabels: false }, secure: ['secure', 'securityLevel', 'startOnLoad', 'suppressErrorRendering', 'maxTextSize', 'maxEdges'] });
let serial = 0;
const pending = new WeakMap();

export function equationCounter() {
  let number = 0;
  return value => {
    const code = value.replace(/\\[\\%]|%[^\n]*/g, '');
    return /\\(?:tag|notag|nonumber)\b/.test(code) ? '' : '(' + ++number + ')';
  };
}

export function renderFormula(value, displayMode, label, output) {
  const host = document.createElement(displayMode ? 'div' : 'span');
  if (displayMode) host.className = 'rea-math';
  try {
    katex.render(value, host, { displayMode, output, trust: false, throwOnError: true });
  } catch (error) {
    const message = (displayMode ? '块公式' : '行内公式') + '语法有误，请检查源码。';
    if (output === 'mathml') throw Error(message);
    host.dataset.error = 'true';
    host.textContent = message;
    host.title = error.message;
  }
  if (label) {
    const number = document.createElement('span');
    number.className = 'rea-equation-number'; number.textContent = label; host.append(number);
  }
  return host;
}

export function extensionPreviews() {
  return new Plugin({ props: { decorations(state) {
    const decorations = [], nextNumber = equationCounter();
    state.doc.descendants((node, pos) => {
      if (node.type.name !== 'code_block') return;
      const language = node.attrs.language.toLowerCase(), content = node.textContent;
      const math = isMathBlock(node.attrs);
      if (!math && language !== 'mermaid') return;
      const label = math ? nextNumber(content) : '';
      decorations.push(Decoration.node(pos, pos + node.nodeSize, { class: 'rea-rendered-block' }));
      decorations.push(Decoration.widget(pos + node.nodeSize, () => {
        if (math) {
          const host = renderFormula(content, true, label, 'htmlAndMathml');
          host.setAttribute('aria-label', '公式预览');
          return host;
        }
        const host = document.createElement('div'); host.className = 'rea-diagram';
        host.setAttribute('aria-label', '图表预览');
        host.textContent = '正在绘制图表…';
        pending.set(host, mermaid.render(`rea-diagram-${++serial}`, content).then(({ svg }) => {
          host.innerHTML = svg;
        }).catch(error => {
          const line = /(?:parse|lexical) error on line (\d+)/i.exec(error.message)?.[1];
          host.textContent = line ? '图表语法有误，请检查第 ' + line + ' 行。' : '图表语法有误，请检查上方源码。';
          host.dataset.error = 'true';
        }));
        return host;
      }, { side: 1, key: `${pos}:${language}:${label}:${content}` }));
    });
    return DecorationSet.create(state.doc, decorations);
  } } });
}
export async function waitForDiagrams(view) {
  const doc = view.state.doc;
  await Promise.all([...view.dom.querySelectorAll('.rea-diagram')].map(host => pending.get(host)));
  await document.fonts.ready;
  if (doc !== view.state.doc) throw Error('预览期间文稿已变化，请重新导出');
  if (view.dom.querySelector('.rea-diagram[data-error]')) throw Error('图表尚未成功渲染，请修正后再导出');
}
