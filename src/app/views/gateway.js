import { esc } from '../core.js';
import { getLang, setLang } from '../i18n.js';
import { RULES } from './welcome.js';
import { gateSkipped, setGateSkip, markGateSeen, GATE_SUBTITLE } from '../gatelogic.js';

/* The gateway: what a visitor sees after the loading screen and before the sign-in.
   A formal front door for SAILS ’28: who we are, a Continue button, and three information pages (About, Officers, Rules and privacy).
   Frequent users tick "Skip this next time" and go straight to the sign-in, and can still open this from the link under the sign-in (#/about). */
const L = (en, ceb) => (getLang() === 'ceb' ? ceb : en);

const ABOUT = () => [
  [L('What it is', 'Unsa kini'), L('SAILS ’28 is the governance system of Batch 28 at PIT-COMED, College of Maritime Education. It keeps the student list, the funds, the calendar, discipline records and official documents in one place, so the officers and every student work from the same records.', 'Ang SAILS ’28 mao ang sistema sa pagdumala sa Batch 28 sa PIT-COMED, College of Maritime Education. Naa dinhi ang lista sa estudyante, pondo, kalendaryo, rekord sa disiplina ug opisyal nga dokumento, aron parehas ang rekord nga gigamit sa mga officer ug sa matag estudyante.')],
  [L('Who it serves', 'Kinsa ang gisilbihan'), L('Every student has a personal page that shows only their own balance, payments, violations and requests, plus announcements and the approved calendar. Officers work from the screens their role allows.', 'Ang matag estudyante adunay personal nga panid nga nagpakita lang sa iyang balanse, bayad, violation ug hangyo, dugang ang mga pahibalo ug inaprobahan nga kalendaryo. Ang mga officer mogamit sa mga screen nga gitugot sa ilang tahas.')],
  [L('How it is led', 'Giunsa pagdumala'), L('SAILS is the organization-wide body. Each class section is a smaller body that answers to SAILS. The SAILS President alone gives access to the app, and a Class Mayor never acts as the SAILS President. Money collected for SAILS is collected only by the SAILS Treasurer.', 'Ang SAILS mao ang lawas sa tibuok organisasyon. Ang matag seksyon sa klase mao ang gamay nga lawas nga mitubag sa SAILS. Ang SAILS President lang ang naghatag og access sa app, ug ang Class Mayor dili gayud molihok isip SAILS President. Ang kuwarta nga kolektahon para sa SAILS kay ang SAILS Treasurer lang ang mokolekta.')],
  [L('Accountability', 'Pagkamananagutan'), L('Every change is recorded with who made it and when, and any student may ask to see where the funds went.', 'Ang matag pagbag-o gitala kung kinsa ang naghimo ug kanus-a, ug ang bisan kinsa nga estudyante mahimong mangayo nga makita kung asa gigamit ang pondo.')],
];

const OFFICERS = () => [
  [L('SAILS President', 'SAILS President'), L('Top authority. Gives all access and approves budgets, reports, the calendar and official documents.', 'Labing taas nga awtoridad. Naghatag sa tanang access ug mo-aprobar sa budget, report, kalendaryo ug opisyal nga dokumento.')],
  [L('SAILS VP Internal', 'SAILS VP Internal'), L('Internal affairs: student access, Class Mayors, discipline and the meetings.', 'Internal affairs: access sa estudyante, Class Mayors, disiplina ug mga miting.')],
  [L('SAILS VP External', 'SAILS VP External'), L('External affairs: events, attendance and partners.', 'External affairs: mga event, attendance ug partners.')],
  [L('SAILS Secretary', 'SAILS Secretary'), L('Records and documents, QR cards and record requests.', 'Mga rekord ug dokumento, QR card ug hangyo sa rekord.')],
  [L('SAILS Treasurer', 'SAILS Treasurer'), L('The funds: opens collections, issues official receipts and keeps the books.', 'Ang pondo: mo-abli sa koleksyon, nag-isyu og opisyal nga resibo ug nagtipig sa libro.')],
  [L('SAILS Auditor', 'SAILS Auditor'), L('Checks the books, reports and records.', 'Nag-susi sa libro, report ug rekord.')],
  [L('SAILS PIO', 'SAILS PIO'), L('Announcements and public information.', 'Mga pahibalo ug impormasyon sa publiko.')],
  [L('SAILS Marshals', 'SAILS Marshals'), L('Discipline and inspection of the blocks.', 'Disiplina ug inspeksyon sa mga block.')],
  [L('Class Mayor', 'Class Mayor'), L('Leads one section, manages its students and reports up to SAILS.', 'Nangulo sa usa ka seksyon, nagdumala sa mga estudyante ug mo-report sa SAILS.')],
  [L('Class Treasurer', 'Class Treasurer'), L('Collects payments in the section, only on collections the SAILS Treasurer has opened.', 'Mokolekta og bayad sa seksyon, sa mga koleksyon lang nga giabli sa SAILS Treasurer.')],
];

const HISTORY = () => [
  [L('How Batch 28 began', 'Giunsa nagsugod ang Batch 28'), L('The story of the batch and how its student leadership was formed.', 'Ang sugilanon sa batch ug giunsa pagporma ang pagpangulo sa mga estudyante.')],
  [L('The crest and the motto', 'Ang crest ug ang motto'), L('What the symbols mean, and who designed them.', 'Unsa ang gipasabot sa mga simbolo, ug kinsa ang nagdesinyo niini.')],
  [L('Our milestones', 'Atong mga milestone'), L('The activities and achievements of the batch, in order.', 'Ang mga kalihokan ug nakab-ot sa batch, sunod-sunod.')],
  [L('Our advisers and school', 'Atong mga adviser ug eskwelahan'), L('The people and the college that guide the batch.', 'Ang mga tawo ug ang kolehiyo nga naggiya sa batch.')],
];

const PRIVACY = () => [
  L('We keep your name, Student ID, class section, payments and records only to run the organization.', 'Gitipigan namo ang imong ngalan, Student ID, seksyon, bayad ug rekord aron lang modagan ang organisasyon.'),
  L('Each student sees only their own records. Officers see only what their role needs.', 'Ang matag estudyante nakakita lang sa iyang kaugalingong rekord. Ang mga officer nakakita lang sa gikinahanglan sa ilang tahas.'),
  L('Records are kept while you are a student and for two years after you leave. Then they are reviewed, and personal details are removed only when the SAILS President approves.', 'Ang rekord gitipigan samtang estudyante ka ug sulod sa duha ka tuig human ka mobiya. Unya susihon kini, ug tangtangon ang personal nga detalye kung aprobahan lang sa SAILS President.'),
  L('This follows the Data Privacy Act of 2012 (Republic Act 10173).', 'Kini nagsunod sa Data Privacy Act of 2012 (Republic Act 10173).'),
];

const rows = list => `<dl style="margin:0;text-align:left">${list.map(([h, p]) => `<dt style="font-family:var(--head);font-weight:700;color:var(--navy);margin:14px 0 2px">${esc(h)}</dt><dd style="margin:0;color:var(--ink)">${esc(p)}</dd>`).join('')}</dl>`;

export function renderGateway(root, onContinue) {
  let page = '';
  const bar = () => `<div class="top"><span class="crest-ring"><img src="assets/wolf-crest.png" alt=""></span><div class="t"><b>SAILS ’28</b><small>PIT-COMED · Batch 28</small></div>
    <button class="btn ghost sm" id="gw-lang" aria-label="Language">${getLang() === 'ceb' ? 'EN' : 'CEB'}</button></div>`;
  const draw = () => {
    if (page) {
      const pg = {
        about: [L('About SAILS ’28', 'Bahin sa SAILS ’28'), rows(ABOUT())],
        officers: [L('Officers and their roles', 'Mga Officer ug ilang tahas'), `${rows(OFFICERS())}<p class="muted" style="text-align:left;margin:14px 0 0">${esc(L('The names and profiles of your officers are shown inside the app after you sign in.', 'Ang mga ngalan ug profile sa imong mga officer makita sulod sa app human ka mag-sign in.'))}</p>`],
        history: [L('Our history', 'Atong kasaysayan'), `<p style="text-align:left;margin:4px 0 0;color:var(--ink)">${esc(L('Our history is still being written. Please check back for updates.', 'Gisulat pa ang atong kasaysayan. Balika na lang para sa mga update.'))}</p><p class="muted" style="text-align:left;margin:14px 0 0">${esc(L('Coming to this page:', 'Moabot sa kini nga panid:'))}</p>${rows(HISTORY())}`],
        rules: [L('Rules and privacy', 'Mga lagda ug privacy'), `<h3 style="font-family:var(--head);color:var(--navy);text-align:left;margin:10px 0 4px">${esc(L('Rules of use', 'Mga lagda sa paggamit'))}</h3><ol style="text-align:left;padding-left:20px;margin:0 0 6px">${RULES().map(r => `<li style="margin-bottom:8px">${esc(r)}</li>`).join('')}</ol>
          <h3 style="font-family:var(--head);color:var(--navy);text-align:left;margin:14px 0 4px">${esc(L('Your data', 'Imong datos'))}</h3><ul style="text-align:left;padding-left:20px;margin:0">${PRIVACY().map(r => `<li style="margin-bottom:8px">${esc(r)}</li>`).join('')}</ul>`],
      }[page];
      root.innerHTML = `${bar()}<main style="max-width:480px;margin:0 auto;padding:0 16px 40px"><div class="card pad" style="margin-top:16px"><h2 style="margin:0 0 4px;text-align:left;font-family:var(--head);color:var(--navy)">${esc(pg[0])}</h2>${pg[1]}
        <button class="btn gold" id="gw-back" style="width:100%;margin-top:18px">${esc(L('Back', 'Balik'))}</button></div></main>`;
      root.querySelector('#gw-back').onclick = () => { page = ''; draw(); window.scrollTo({ top: 0 }); };
    } else {
      const card = (id, h, s) => `<button class="btn" id="${id}" style="display:flex;flex-direction:column;justify-content:flex-start;align-items:flex-start;width:100%;height:100%;text-align:left;padding:12px 14px;background:rgba(255,255,255,.10);border:1px solid rgba(255,255,255,.22);color:#fff;border-radius:12px"><span style="display:block;font-weight:700;color:var(--brass);font-family:var(--head)">${esc(h)}</span><span style="display:block;font-size:.8rem;opacity:.85;text-align:left">${esc(s)}</span></button>`;
      root.innerHTML = `${bar()}<main style="max-width:480px;margin:0 auto;padding:0 16px 40px">
        <section style="margin-top:16px;border-radius:18px;background:var(--navy);color:#fff;padding:22px 18px 16px;text-align:center" aria-label="SAILS ’28">
          <img src="assets/wolf-crest.png" alt="" width="84" height="84" style="border-radius:50%">
          <h1 style="font-family:var(--head);letter-spacing:.14em;margin:10px 0 2px;font-size:1.6rem;color:#fff">SAILS ’28</h1>
          <div style="color:var(--brass);font-size:.74rem;letter-spacing:.12em;text-transform:uppercase">${esc(GATE_SUBTITLE.tagline)}</div>
          <p style="margin:10px 0 0;color:#dbeadf">${esc(L('Student leadership and governance of Batch 28', 'Pagpangulo ug pagdumala sa mga estudyante sa Batch 28'))}</p>
          <p style="margin:2px 0 16px;color:#b9d6c4;font-size:.85rem">${esc(GATE_SUBTITLE.school)}</p>
          <button class="btn gold" id="gw-go" style="width:100%;font-size:1.05rem;padding:13px">${esc(L('Continue to SAILS ’28', 'Padayon sa SAILS ’28'))} →</button>
          <div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;margin-top:12px">
            ${card('gw-about', L('About SAILS ’28', 'Bahin sa SAILS ’28'), L('What it is and how it is led', 'Unsa kini ug giunsa pagdumala'))}
            ${card('gw-hist', L('Our history', 'Atong kasaysayan'), L('Coming soon', 'Moabot na'))}
            ${card('gw-off', L('Officers', 'Mga Officer'), L('Roles and duties', 'Mga tahas ug katungdanan'))}
            ${card('gw-rules', L('Rules and privacy', 'Mga lagda ug privacy'), L('How your information is used', 'Unsaon paggamit sa imong impormasyon'))}
          </div>
          <label style="display:flex;gap:8px;align-items:center;justify-content:center;margin-top:14px;color:#b9d6c4;font-size:.85rem;cursor:pointer"><input type="checkbox" id="gw-skip" ${gateSkipped() ? 'checked' : ''} style="width:18px;height:18px">${esc(L('Skip this page next time', 'Laktawan kini nga panid sa sunod'))}</label>
        </section></main>`;
      root.querySelector('#gw-about').onclick = () => { page = 'about'; draw(); window.scrollTo({ top: 0 }); };
      root.querySelector('#gw-hist').onclick = () => { page = 'history'; draw(); window.scrollTo({ top: 0 }); };
      root.querySelector('#gw-off').onclick = () => { page = 'officers'; draw(); window.scrollTo({ top: 0 }); };
      root.querySelector('#gw-rules').onclick = () => { page = 'rules'; draw(); window.scrollTo({ top: 0 }); };
      root.querySelector('#gw-go').onclick = () => { setGateSkip(root.querySelector('#gw-skip').checked); markGateSeen(); onContinue(); };
    }
    root.querySelector('#gw-lang').onclick = () => { setLang(getLang() === 'ceb' ? 'en' : 'ceb'); draw(); };
  };
  draw();
  return () => {};
}
