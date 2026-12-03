// A small CSS reader for Tailwind's compiled output: a tree of at-rules and
// rules with their declarations, nesting included. Enough for the generators;
// not a general CSS parser.

/** Parses CSS text into { type: 'root', children }. Each node is
 *  { type: 'rule' | 'at', prelude, decls: [[prop, value]], children }. */
export function parseCss(text) {
  text = text.replace(/\/\*[\s\S]*?\*\//g, '');
  let i = 0;
  const root = { type: 'root', prelude: '', decls: [], children: [] };

  function readBlock(node) {
    let buf = '';
    while (i < text.length) {
      const ch = text[i];
      if (ch === '"' || ch === "'") {
        const end = text.indexOf(ch, i + 1);
        buf += text.slice(i, end + 1);
        i = end + 1;
        continue;
      }
      if (ch === '(') {
        // Keep parenthesised text whole: it can hold ; and { in strings or urls.
        let depth = 0;
        const start = i;
        while (i < text.length) {
          if (text[i] === '(') depth++;
          if (text[i] === ')') depth--;
          i++;
          if (depth === 0) break;
        }
        buf += text.slice(start, i);
        continue;
      }
      if (ch === '{') {
        i++;
        const prelude = buf.trim();
        buf = '';
        const child = {
          type: prelude.startsWith('@') ? 'at' : 'rule',
          prelude,
          decls: [],
          children: [],
        };
        node.children.push(child);
        readBlock(child);
        continue;
      }
      if (ch === '}') {
        i++;
        pushDecl(node, buf);
        return;
      }
      if (ch === ';') {
        i++;
        if (buf.trim().startsWith('@')) {
          node.children.push({ type: 'at', prelude: buf.trim(), decls: [], children: [] });
        } else pushDecl(node, buf);
        buf = '';
        continue;
      }
      buf += ch;
      i++;
    }
    pushDecl(node, buf);
  }

  function pushDecl(node, raw) {
    const s = raw.trim();
    if (!s) return;
    const c = s.indexOf(':');
    if (c < 0) return;
    node.decls.push([s.slice(0, c).trim(), s.slice(c + 1).trim()]);
  }

  readBlock(root);
  return root;
}

/** Undoes CSS escapes in a class selector: `.h-9\.5` → `h-9.5`. */
export const unescapeClass = (sel) => sel.replace(/\\(.)/g, '$1');
