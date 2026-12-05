/* Timon's drafting agent: reads a DRAFT block out of an AI reply. Pure, so it can be tested.
   The AI is only ever asked to write text; nothing is saved until the officer taps Save on the card. */
export const DRAFT_KINDS = { minutes: 'Minutes', resolution: 'Resolution', letter_out: 'Letter' };
const clean = (s, n) => String(s ?? '').replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, '').replace(/\r\n?/g, '\n').slice(0, n);

export function parseDraft(text) {
  const t = String(text ?? '');
  const at = t.search(/^[ \t]*DRAFT_KIND:/im);
  if (at < 0) return { text: t, draft: null };
  const end = /^[ \t]*END_DRAFT[ \t]*$/im.exec(t.slice(at));
  const block = t.slice(at, end ? at + end.index : undefined);
  const after = end ? t.slice(at + end.index + end[0].length) : '';
  const kind = (/^[ \t]*DRAFT_KIND:[ \t]*([a-z_]+)/im.exec(block) || [])[1];
  const title = clean((/^[ \t]*DRAFT_TITLE:[ \t]*(.+)$/im.exec(block) || [])[1] || '', 120).trim();
  const bi = block.search(/^[ \t]*DRAFT_BODY:/im);
  const body = bi < 0 ? '' : clean(block.slice(bi).replace(/^[ \t]*DRAFT_BODY:[ \t]*\n?/i, ''), 3000).replace(/\n{3,}/g, '\n\n').trim();
  const rest = (t.slice(0, at) + after).replace(/\n{3,}/g, '\n\n').trim();
  if (!DRAFT_KINDS[kind] || !title || body.length < 20) return { text: t, draft: null };   // unknown kind or too thin: show it as plain text, never as a saveable draft
  return { text: rest, draft: { kind, title, body } };
}
