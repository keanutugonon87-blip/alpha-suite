/* Shared page header: breadcrumb trail, page title and one line saying what the page is for.
   trail: ['Admin', 'Student access'] (last item is the current page). Everything is escaped. */
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
export function pageHead({ trail = [], title = '', desc = '' } = {}) {
  const t = trail.filter(Boolean);
  const crumbs = t.length > 1
    ? `<nav class="ph-crumbs" aria-label="Breadcrumb"><ol>${t.map((x, i) => i === t.length - 1 ? `<li aria-current="page">${esc(x)}</li>` : `<li>${esc(x)}</li>`).join('')}</ol></nav>` : '';
  return `<header class="pagehead">${crumbs}<h2 class="ph-title">${esc(title)}</h2>${desc ? `<p class="ph-desc">${esc(desc)}</p>` : ''}</header>`;
}
