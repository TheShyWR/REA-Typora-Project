import mermaid from 'mermaid';
import katex from 'katex';
import { Plugin } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';

mermaid.initialize({ startOnLoad: false, securityLevel: 'strict', suppressErrorRendering: true,
  flowchart: { htmlLabels: false }, secure: ['secure', 'securityLevel', 'startOnLoad', 'suppressErrorRendering', 'maxTextSize', 'maxEdges'] });
let serial = 0;
const pending = new Set();
export function extensionPreviews() {
  return new Plugin({ props: { decorations(state) {
    const decorations = [];
    state.doc.descendants((node, pos) => {
      if (node.type.name !== 'code_block') return;
      const language = node.attrs.language.toLowerCase(), content = node.textContent;
      if (!['mermaid', 'latex'].includes(language)) return;
      decorations.push(Decoration.node(pos, pos + node.nodeSize, { class: 'rea-rendered-block' }));
      decorations.push(Decoration.widget(pos + node.nodeSize, () => {
        const host = document.createElement('div'); host.className = language === 'mermaid' ? 'rea-diagram' : 'rea-math';
        host.setAttribute('aria-label', language === 'mermaid' ? '图表预览' : '公式预览');
        if (language === 'latex') {
          host.innerHTML = katex.renderToString(content, { displayMode: true, throwOnError: false, trust: false });
        } else {
          host.textContent = '正在绘制图表…';
          const job = mermaid.render(`rea-diagram-${++serial}`, content).then(({ svg }) => {
            host.innerHTML = svg;
          }).catch(() => { host.textContent = '图表语法有误，请检查上方源码。'; host.dataset.error = 'true'; });
          pending.add(job); job.finally(() => pending.delete(job));
        }
        return host;
      }, { side: 1, key: `${pos}:${language}:${content}` }));
    });
    return DecorationSet.create(state.doc, decorations);
  } } });
}
export async function waitForDiagrams() {
  await Promise.all([...pending]);
  if (document.querySelector('.rea-diagram[data-error]')) throw new Error('图表尚未成功渲染，请修正后再导出');
  await document.fonts.ready;
}
