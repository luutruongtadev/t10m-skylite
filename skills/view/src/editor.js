// The editor of page.html: CodeMirror with the languages below, as window.CM.
// To rebuild assets/editor.min.js, in this folder: npm install && npm run build
import { EditorState, Compartment } from '@codemirror/state';
import { EditorView, keymap, lineNumbers, highlightActiveLine, highlightActiveLineGutter, drawSelection } from '@codemirror/view';
import { history, historyKeymap, defaultKeymap, indentWithTab, undo, redo, indentMore, indentLess, cursorCharLeft, cursorCharRight } from '@codemirror/commands';
import { StreamLanguage, HighlightStyle, syntaxHighlighting, indentOnInput, bracketMatching, indentUnit } from '@codemirror/language';
import { closeBrackets, closeBracketsKeymap } from '@codemirror/autocomplete';
import { search, searchKeymap, highlightSelectionMatches } from '@codemirror/search';
import { tags as t } from '@lezer/highlight';
import { javascript } from '@codemirror/lang-javascript';
import { json } from '@codemirror/lang-json';
import { css } from '@codemirror/lang-css';
import { html } from '@codemirror/lang-html';
import { markdown } from '@codemirror/lang-markdown';
import { python } from '@codemirror/lang-python';
import { yaml } from '@codemirror/lang-yaml';
import { shell } from '@codemirror/legacy-modes/mode/shell';
import { properties } from '@codemirror/legacy-modes/mode/properties';
import { toml } from '@codemirror/legacy-modes/mode/toml';
import { dockerFile } from '@codemirror/legacy-modes/mode/dockerfile';
import { go } from '@codemirror/legacy-modes/mode/go';
import { rust } from '@codemirror/legacy-modes/mode/rust';
import { ruby } from '@codemirror/legacy-modes/mode/ruby';
import { c, cpp, java, csharp, kotlin } from '@codemirror/legacy-modes/mode/clike';
import { swift } from '@codemirror/legacy-modes/mode/swift';
import { lua } from '@codemirror/legacy-modes/mode/lua';
import { standardSQL } from '@codemirror/legacy-modes/mode/sql';

const old = (mode) => () => StreamLanguage.define(mode);
const js = () => javascript(), ts = () => javascript({ typescript: true }), clike = old(c);
const LANGUAGES = {
  js, mjs: js, cjs: js, jsx: () => javascript({ jsx: true }), ts, mts: ts, cts: ts,
  tsx: () => javascript({ jsx: true, typescript: true }), json, jsonc: json, css, scss: css, less: css,
  html, vue: html, svelte: html, xml: html, svg: html, md: markdown, mdx: markdown, py: python, yml: yaml, yaml,
  sh: old(shell), bash: old(shell), zsh: old(shell), bashrc: old(shell), profile: old(shell),
  ini: old(properties), conf: old(properties), service: old(properties), timer: old(properties),
  example: old(properties), properties: old(properties), toml: old(toml), dockerfile: old(dockerFile),
  go: old(go), rs: old(rust), rb: old(ruby), c: clike, h: clike, cpp: old(cpp), cc: old(cpp), hpp: old(cpp),
  java: old(java), cs: old(csharp), kt: old(kotlin), swift: old(swift), lua: old(lua), sql: old(standardSQL),
};
function language(path, text) {
  const bang = text.match(/^#!.*\b(python|bash|sh|zsh|node)/);
  const key = bang ? { python: 'py', node: 'js' }[bang[1]] ?? 'sh' : path.split('/').pop().split('.').pop().toLowerCase();
  return Object.hasOwn(LANGUAGES, key) ? LANGUAGES[key]() : [];
}

const colors = HighlightStyle.define([
  { tag: t.comment, color: 'var(--c-comment)' },
  { tag: [t.keyword, t.operatorKeyword, t.modifier, t.bool, t.null, t.atom, t.self, t.tagName, t.heading, t.meta], color: 'var(--c-key)' },
  { tag: [t.controlKeyword, t.moduleKeyword], color: 'var(--c-flow)' },
  { tag: [t.string, t.monospace, t.quote], color: 'var(--c-str)' },
  { tag: [t.regexp, t.escape], color: 'var(--c-re)' },
  { tag: t.number, color: 'var(--c-num)' },
  { tag: [t.function(t.variableName), t.function(t.propertyName), t.function(t.definition(t.variableName)), t.standard(t.name)], color: 'var(--c-fn)' },
  { tag: [t.typeName, t.className, t.namespace], color: 'var(--c-type)' },
  { tag: [t.variableName, t.propertyName, t.attributeName, t.definition(t.variableName), t.special(t.variableName), t.link, t.url], color: 'var(--c-var)' },
  { tag: [t.heading, t.strong], fontWeight: '600' },
  { tag: t.emphasis, fontStyle: 'italic' },
]);
const theme = EditorView.theme({
  '&': { height: '100%', color: 'var(--text)', backgroundColor: 'transparent', fontSize: 'var(--size)' },
  '&.cm-focused': { outline: 'none' },
  '.cm-scroller': { fontFamily: 'var(--mono)', lineHeight: '1.55', fontVariantLigatures: 'none', overscrollBehavior: 'contain' },
  '.cm-content': { padding: '6px 0 40vh', caretColor: 'var(--caret)' },
  '.cm-gutters': { backgroundColor: 'var(--editor)', color: 'var(--gutter)', border: '0' },
  '.cm-lineNumbers .cm-gutterElement': { minWidth: '40px', padding: '0 12px 0 6px' },
  '.cm-activeLine': { backgroundColor: 'transparent', boxShadow: 'inset 0 1px var(--active), inset 0 -1px var(--active)' },
  '.cm-activeLineGutter': { backgroundColor: 'transparent', color: 'var(--text)' },
  '.cm-cursor': { borderLeftColor: 'var(--caret)', borderLeftWidth: '2px' },
  '&.cm-focused .cm-matchingBracket': { backgroundColor: 'var(--bracket)', outline: '1px solid var(--gutter)' },
  '&.cm-focused > .cm-scroller > .cm-selectionLayer .cm-selectionBackground, .cm-selectionBackground': { backgroundColor: 'var(--sel)' },
  '.cm-content ::selection': { backgroundColor: 'var(--sel)' },
  '.cm-selectionMatch': { backgroundColor: 'var(--match)' },
  '.cm-panels': { backgroundColor: 'var(--side)', color: 'var(--text)', borderColor: 'var(--line)' },
  '.cm-panels input, .cm-panels button': { fontSize: '14px' },
});

const wrap = new Compartment();
const touch = matchMedia('(pointer: coarse)').matches;

window.CM = {
  /** One editor. onChange runs after edits only, never when a file is opened. */
  create(parent, { onChange, onSave, onMove }) {
    const view = new EditorView({ parent });
    let wrapped = true;
    return {
      view,
      /** The state of a file as first opened. Keep it to come back with the undo history. */
      state: (path, text, readOnly) => EditorState.create({
        doc: text,
        extensions: [
          lineNumbers(), highlightActiveLine(), highlightActiveLineGutter(), history(), indentOnInput(),
          bracketMatching(), closeBrackets(), highlightSelectionMatches(), search({ top: true }),
          // The phone's own selection handles work better than drawn ones.
          touch ? [] : drawSelection(),
          indentUnit.of(/^\t/m.test(text) ? '\t' : /^ {4}\S/m.test(text) && !/^ {2}\S/m.test(text) ? '    ' : '  '),
          EditorState.readOnly.of(readOnly), EditorView.editable.of(!readOnly),
          EditorView.contentAttributes.of({ 'aria-label': 'Nội dung ' + path }),
          keymap.of([{ key: 'Mod-s', preventDefault: true, run: () => (onSave(), true) },
            ...closeBracketsKeymap, ...defaultKeymap, ...searchKeymap, ...historyKeymap, indentWithTab]),
          text.length < 400_000 ? language(path, text) : [], syntaxHighlighting(colors), theme,
          wrap.of(wrapped ? EditorView.lineWrapping : []),
          EditorView.updateListener.of((u) => { if (u.docChanged) onChange(); if (u.docChanged || u.selectionSet) onMove(); }),
        ],
      }),
      show(state) {
        view.setState(state);
        this.wrap(wrapped);
      },
      wrap(on) {
        wrapped = on;
        view.dispatch({ effects: wrap.reconfigure(on ? EditorView.lineWrapping : []) });
      },
      text: () => view.state.doc.toString(),
      goTo(line) {
        const at = view.state.doc.line(Math.min(Math.max(line, 1), view.state.doc.lines));
        view.dispatch({ selection: { anchor: at.from }, effects: EditorView.scrollIntoView(at.from, { y: 'center' }) });
      },
      /** The cursor as people count: line and column from 1. */
      cursor() {
        const at = view.state.selection.main.head, line = view.state.doc.lineAt(at);
        return [line.number, at - line.from + 1];
      },
      selection() {
        const { from, to } = view.state.selection.main, { doc } = view.state;
        const a = doc.lineAt(from), b = doc.lineAt(to);
        return { from: a.number, to: b.number, quote: doc.sliceString(a.from, b.to), empty: from === to };
      },
      key(name) {
        const run = { undo, redo, tab: indentMore, untab: indentLess, left: cursorCharLeft, right: cursorCharRight }[name];
        if (run) run(view);
        else view.dispatch(view.state.replaceSelection(name), { scrollIntoView: true, userEvent: 'input.type' });
        view.focus();
      },
    };
  },
};
