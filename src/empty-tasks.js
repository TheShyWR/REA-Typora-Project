import { $remark } from '@milkdown/kit/utils';
import { extendListItemSchemaForTask } from '@milkdown/kit/preset/gfm';

// GFM requires text after a checkbox. Typora uses one trailing space for an empty task.
export function parseEmptyTasks(node, source) {
  if (node.type === 'listItem' && node.checked == null && node.children.length === 1) {
    const p = node.children[0];
    if (p.type === 'paragraph' && p.position && p.children.length === 1 && p.children[0].type === 'text') {
      const { start, end } = p.position;
      const match = /^\[([ x])\] $/.exec(source.slice(start.offset, end.offset));
      if (match) {
        node.checked = match[1] === 'x';
        p.children = [];
        p.position = { start: end, end };
      }
    }
  }
  node.children?.forEach(child => parseEmptyTasks(child, source));
  return node;
}

export const emptyTasks = $remark('reaEmptyTasks', () => () => (tree, file) => parseEmptyTasks(tree, String(file)));

export function configureEmptyTasks(ctx) {
  ctx.update(extendListItemSchemaForTask.key, previous => context => {
    const spec = previous(context);
    return { ...spec, toMarkdown: { ...spec.toMarkdown, runner(state, node) {
      if (node.attrs.checked == null || node.childCount !== 1 || node.firstChild.content.size) {
        return spec.toMarkdown.runner(state, node);
      }
      state.openNode('listItem', undefined, { spread: node.attrs.spread });
      state.openNode('paragraph');
      state.addNode('html', undefined, node.attrs.checked ? '[x] ' : '[ ] ');
      state.closeNode();
      state.closeNode();
    } } };
  });
}
