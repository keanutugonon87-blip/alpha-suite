import { esc } from './core.js';
import { parseDraft, DRAFT_KINDS } from './draft.js';
import { getLang, setLang } from './i18n.js';

/* SAILS Help Desk: a floating button that opens a small chat. It answers from a built-in list of questions and answers
   (English and Bisaya) with no server and no cost. It finds the best match for what the person types.
   It is not a generative AI: it cannot make things up, and it never sees anyone's private records.
   To add or fix an answer, edit the KB list below. a: who it is for ('student', 'officer' or 'both'); r: officer roles it matters most to; k: words people may type (English and Bisaya). */
const FB = 'https://www.facebook.com/profile.php?id=61593577524416';
const OFFICER_ROLES = ['sails_president', 'vp_internal', 'vp_external', 'secretary', 'treasurer', 'auditor', 'pio', 'marshall', 'mayor', 'class_treasurer', 'class_secretary', 'class_marshal'];

const KB = [
  // ---------- students ----------
  { id: 'what', a: 'both', k: 'what sails system about purpose why unsa kini gamit ngano',
    q: ['What is SAILS ’28?', 'Unsa ang SAILS ’28?'],
    t: ['SAILS ’28 is the SAILS Governance System of Batch 28 at PIT-COMED. It runs the organization’s funds and calendar in one place, so the officers and every student work from the same records.', 'Ang SAILS ’28 mao ang SAILS Governance System sa Batch 28 sa PIT-COMED. Gidumala niini ang pondo ug kalendaryo sa organisasyon sa usa ka lugar, aron parehas ang rekord nga gigamit sa mga officer ug sa matag estudyante.'] },
  { id: 'access', a: 'student', k: 'access sign register signup start new account qr scan approval how join enter mosulod pag-sign rehistro bag-o',
    q: ['How do I get access?', 'Unsaon pag-access?'],
    t: ['1. Your Class Mayor sends your name and Student ID to the SAILS officers.\n2. The officers add you and give you your personal QR card.\n3. You read the rules and scan your QR card on this page.\n4. The SAILS VP Internal and then the SAILS President approve you. You can see where your request is.\n5. You choose a 6-digit PIN. After that you only need your Student ID and PIN.', '1. Ipadala sa imong Class Mayor ang imong ngalan ug Student ID sa mga SAILS officer.\n2. Ibutang ka sa mga officer ug hatagan ka sa imong personal nga QR card.\n3. Basaha ang mga lagda ug i-scan ang imong QR card dinhi.\n4. Aprobahan ka sa SAILS VP Internal ug dayon sa SAILS President. Makita nimo kung asa na ang imong hangyo.\n5. Mopili ka og 6-ka-numero nga PIN. Human niana Student ID ug PIN na lang.'] },
  { id: 'waiting', a: 'student', k: 'waiting pending approval approve long how days stuck wait naghulat gihulat dugay aprobar giaprobahan',
    q: ['Why am I still waiting for approval?', 'Ngano naghulat pa ko og aprobar?'],
    t: ['The SAILS VP Internal approves first, then the SAILS President. The waiting screen shows which step you are at. If it takes more than a few days, tell your Class Mayor so the officers can check.', 'Ang SAILS VP Internal ang mo-aprobar una, dayon ang SAILS President. Ipakita sa waiting screen kung asa ka na. Kung molapas na og pipila ka adlaw, ipahibalo sa imong Class Mayor aron ma-check sa mga officer.'] },
  { id: 'pin', a: 'student', k: 'pin forgot forget reset locked password code login sign wrong nakalimtan limot gi-lock sayop',
    q: ['I forgot my PIN or it is locked', 'Nakalimot ko sa PIN o na-lock'],
    t: ['Tell your Class Mayor. He sends your request to a SAILS VP or the SAILS Treasurer, who resets your PIN. Then scan your QR card again and choose a new 6-digit PIN. After several wrong tries the PIN locks for a while, so wait a few minutes before trying again.', 'Isulti sa imong Class Mayor. Ipadala niya ang imong hangyo sa SAILS VP o sa SAILS Treasurer, nga mo-reset sa imong PIN. Dayon i-scan pag-usab ang imong QR card ug pili og bag-ong 6-ka-numero nga PIN. Kung makadaghan og sayop, ma-lock ang PIN sa makadiyot, busa paghulat og pipila ka minuto una.'] },
  { id: 'signin', a: 'student', k: 'sign login student id format number cannot cant unable error invalid not found ayaw makasulod dili ID',
    q: ['I cannot sign in', 'Dili ko makasulod'],
    t: ['Use your Student ID exactly like 26-0124-891 and your 6-digit PIN. If it says you are not found, your name may not be on the list yet: tell your Class Mayor. If it says you are waiting, see “Why am I still waiting for approval?”.', 'Gamita ang imong Student ID sama sa 26-0124-891 ug ang imong 6-ka-numero nga PIN. Kung wala ka makit-i, basin wala pa ka sa listahan: ipahibalo sa imong Class Mayor. Kung naghulat ka pa og aprobar, tan-awa ang “Ngano naghulat pa ko og aprobar?”.'] },
  { id: 'lostcard', a: 'both', k: 'lost damaged broken qr card replace new missing nawala nadaot bag-o card',
    q: ['I lost my QR card or it is damaged', 'Nawala o nadaot ang akong QR card'],
    t: ['Ask the SAILS Secretary or the SAILS VP Internal for a new one. The old card stops working once a new one is made. Never post a photo of your card.', 'Pangayo og bag-o sa SAILS Secretary o sa SAILS VP Internal. Mohunong na ang daan nga card kung naa nay bag-o. Ayaw i-post ang litrato sa imong card.'] },
  { id: 'fund', a: 'student', k: 'fund funds money transparency see where went spent collection request pondo kuwarta asa gigamit makita hangyo',
    q: ['How do I ask to see where the money went?', 'Unsaon pagpangayo nga makita asa gigamit ang pondo?'],
    t: ['Open Records and tap “Request fund transparency”. Say what you want to see. The SAILS Treasurer answers, the SAILS Auditor verifies it, and only then do you see the answer. The SAILS Secretary and VP Internal sign as witnesses. You can have up to 5 open requests.', 'Ablihi ang Records ug i-tap ang “Request fund transparency”. Isulti unsay gusto nimong makita. Motubag ang SAILS Treasurer, i-verify sa SAILS Auditor, ug human lang kana makita nimo ang tubag. Mopirma isip saksi ang SAILS Secretary ug VP Internal. Hangtod 5 ka bukas nga hangyo ang pwede.'] },
  { id: 'record', a: 'student', k: 'record document copy request ask minutes resolution archive rekord dokumento hangyo kopya',
    q: ['How do I ask for a record or document?', 'Unsaon pagpangayo og rekord o dokumento?'],
    t: ['Open Records, find the kind of record and tap “Request”, or use “Ask for a record”. The SAILS Secretary answers: they grant it or decline with a reason. You can follow your request under My requests.', 'Ablihi ang Records, pangitaa ang matang sa rekord ug i-tap ang “Request”, o gamita ang “Ask for a record”. Motubag ang SAILS Secretary: ihatag o dili ihatag uban ang rason. Masubay nimo ang imong hangyo sa My requests.'] },
  { id: 'receipt', a: 'both', k: 'receipt official proof payment resibo bayad pamatuod',
    q: ['How do I get a receipt for my payment?', 'Unsaon pagkuha og resibo sa akong bayad?'],
    t: ['Ask from Records and choose the receipt request. Official receipts come only from the SAILS Treasurer.', 'Mangayo sa Records ug pilia ang hangyo sa resibo. Ang opisyal nga resibo gikan ra sa SAILS Treasurer.'] },
  { id: 'status', a: 'student', k: 'my status balance payments paid owe violations fines standing utang bayad balanse paglapas multa',
    q: ['Where do I see my balance, payments and violations?', 'Asa nako makita ang akong balanse, bayad ug paglapas?'],
    t: ['Open My Status. It shows only your own balance, payments, violations and requests. The class balance is not shown on the home screen: use a fund transparency request for that.', 'Ablihi ang My Status. Ang imong balanse, bayad, paglapas ug hangyo ra ang makita. Ang balanse sa klase wala ipakita sa home screen: gamita ang fund transparency request alang niana.'] },
  { id: 'wrong', a: 'student', k: 'wrong error mistake incorrect fix correct name amount sayop ayo usba',
    q: ['Something in my record is wrong', 'Naay sayop sa akong rekord'],
    t: ['Tell your Class Mayor so it can be corrected, or use “Fix my record” on the Privacy page. The official record is what the officers have signed.', 'Ipahibalo sa imong Class Mayor aron ma-ayo, o gamita ang “Fix my record” sa Privacy nga panid. Ang opisyal nga rekord mao ang gipirmahan sa mga officer.'] },
  { id: 'alerts', a: 'student', k: 'alerts notifications push notify announcement turn on pahibalo notification i-on',
    q: ['How do I turn on alerts?', 'Unsaon pag-on sa alerts?'],
    t: ['On the Home screen tap “Turn on alerts” and allow notifications. You will hear about your balance, announcements and answers to your requests. On iPhone, add the page to your Home Screen first.', 'Sa Home screen i-tap ang “Turn on alerts” ug i-allow ang notifications. Makabalo ka sa imong balanse, pahibalo ug tubag sa imong mga hangyo. Sa iPhone, ibutang una ang panid sa Home Screen.'] },
  { id: 'install', a: 'both', k: 'install home screen app add phone shortcut icon i-install home screen telepono',
    q: ['How do I add this to my phone like an app?', 'Unsaon pagbutang niini sa telepono sama sa app?'],
    t: ['Android (Chrome): open the menu and choose “Install app” or “Add to Home screen”. iPhone (Safari): tap Share, then “Add to Home Screen”. It then opens like an app.', 'Android (Chrome): ablihi ang menu ug pilia ang “Install app” o “Add to Home screen”. iPhone (Safari): i-tap ang Share, dayon “Add to Home Screen”. Mo-abli na kini sama sa app.'] },
  { id: 'calendar', a: 'both', k: 'calendar events schedule activity date bulletin kalendaryo hitabo iskedyul',
    q: ['Where is the calendar of activities?', 'Asa ang kalendaryo sa mga kalihokan?'],
    t: ['Open Bulletin (or Calendar). It lists the activities the SAILS President has approved.', 'Ablihi ang Bulletin (o Calendar). Naa didto ang mga kalihokan nga giaprobahan sa SAILS President.'] },
  { id: 'docs', a: 'both', k: 'documents minutes archive resolution official posted documents records transparency dokumento minutes arkibo',
    q: ['Where are the official minutes and documents?', 'Asa ang opisyal nga minutes ug dokumento?'],
    t: ['Open Records, then Documents. These are written by the SAILS Secretary, reviewed by the SAILS VP Internal and approved by the SAILS President before they are published. Confidential documents are never posted.', 'Ablihi ang Records, dayon Documents. Gisulat kini sa SAILS Secretary, gi-review sa SAILS VP Internal ug giaprobahan sa SAILS President sa wala pa i-publish. Dili gyud i-post ang confidential nga dokumento.'] },
  { id: 'officers', a: 'both', k: 'officers who contact president secretary treasurer auditor officer list kinsa opisyal',
    q: ['Who are the SAILS officers?', 'Kinsa ang mga SAILS officer?'],
    t: ['Open Officers to see them and their roles.', 'Ablihi ang Officers aron makita sila ug ang ilang tahas.'] },
  { id: 'privacy', a: 'student', k: 'privacy private data safe secure share who sees personal pribado datos luwas',
    q: ['Is my information private?', 'Pribado ba ang akong impormasyon?'],
    t: ['Yes. You see only your own balance, payments and requests. Do not lend your QR card or PIN, and do not share other students’ information. The Privacy page explains how your data is used.', 'Oo. Ang imong balanse, bayad ug hangyo ra ang imong makita. Ayaw pahulama ang imong QR card o PIN, ug ayaw ipakaylap ang impormasyon sa uban. Ang Privacy nga panid nagpatin-aw kung unsaon paggamit ang imong datos.'] },
  { id: 'rules', a: 'student', k: 'rules regulations terms allowed agree lagda balaod pagtuman',
    q: ['What are the rules of use?', 'Unsa ang mga lagda sa paggamit?'],
    t: ['This account is only for you; do not lend your QR card or PIN. What you see is private. Use the system honestly and do not send false or repeated requests. Your requests are logged with your name and time. The officers can remove access if the rules are broken.', 'Ang account para nimo ra; ayaw pahulama ang QR card o PIN. Pribado ang imong makita. Gamita ang sistema nga matinud-anon ug ayaw magpadala og bakak o balik-balik nga hangyo. Gitala ang imong mga hangyo uban ang ngalan ug oras. Mahimong tangtangon sa mga officer ang access kung malapas ang lagda.'] },
  { id: 'language', a: 'both', k: 'language english bisaya cebuano tagalog translate pinulongan',
    q: ['How do I change the language?', 'Unsaon pag-usab sa pinulongan?'],
    t: ['Tap the EN / CEB button at the top of the page.', 'I-tap ang EN / CEB nga button sa taas sa panid.'] },
  { id: 'guest', a: 'student', k: 'guest parent visitor code bisita ginikanan',
    q: ['I am a parent or visitor', 'Ginikanan ko o bisita'],
    t: ['Ask the officers for a guest code. A guest can read public information but cannot see any student’s records.', 'Pangayo sa mga officer og guest code. Ang bisita makabasa sa publiko nga impormasyon pero dili makakita sa rekord sa bisan unsang estudyante.'] },
  { id: 'contact', a: 'both', k: 'contact message facebook page help officer reach talk kontak mensahe tabang',
    q: ['How do I contact the officers?', 'Unsaon pag-kontak sa mga officer?'],
    t: ['Ask your Class Mayor first. You can also message the SAILS page on Facebook (link below).', 'Pangutana una sa imong Class Mayor. Pwede usab ka mag-message sa SAILS page sa Facebook (link sa ubos).'] },

  // ---------- officers ----------
  { id: 'o-access', a: 'officer', r: ['vp_internal', 'sails_president', 'secretary'], k: 'student access approve approval queue pending decline revoke new students',
    q: ['How do I approve a new student?', 'Unsaon pag-aprobar sa bag-ong estudyante?'],
    t: ['Open Student access. The SAILS VP Internal approves first, then the SAILS President (who can also approve directly, decline with a reason, or revoke later). “Approve all” clears a batch once you have checked the names against the Class Mayor’s list. The Secretary can read the queue.', 'Ablihi ang Student access. Una mo-aprobar ang SAILS VP Internal, dayon ang SAILS President (pwede usab mo-aprobar diretso, mo-decline uban ang rason, o mo-revoke human). Ang “Approve all” mag-clear sa usa ka batch kung na-check na ang mga ngalan sa listahan sa Class Mayor. Ang Secretary makabasa sa queue.'], go: 'access' },
  { id: 'o-alerts', a: 'officer', r: ['vp_internal', 'mayor', 'sails_president', 'secretary', 'treasurer', 'auditor'], k: 'alert alerts notification notifications buzz vibrate vibration push bell not working no sound test',
    q: ['Why do I get no notifications, and how do I make my phone buzz?', 'Nganong wala koy notification, ug unsaon pag-vibrate sa phone?'],
    t: ['Tap the 🔔 bell at the top of the screen, then Turn on alerts and allow notifications. Tap Send me a test to check it. Android buzzes for every alert (longer for urgent ones). On iPhone, first Add to Home Screen, then open the app from its icon and turn alerts on; iPhone shows the banner and sound but does not allow web vibration. If the browser blocked notifications, allow them in the site settings and try again.', 'I-tap ang 🔔 sa taas, dayon Turn on alerts ug i-allow ang notifications. I-tap ang Send me a test aron masusi. Ang Android mo-vibrate; ang iPhone dili gyud mo-vibrate sa web apan makakita og banner ug sound kon naka Add to Home Screen.'] },
  { id: 'o-draft', a: 'officer', r: ['secretary', 'mayor'], k: 'draft write minutes resolution letter timon ai help write agenda',
    q: ['Can Timon write my minutes, resolution or letter?', 'Mahimo ba ni Timon nga mag-draft sa minutes, resolution o letter?'],
    t: ['Yes. Ask for it with the facts, for example: Draft a resolution approving the Foundation Day budget, passed 12-0 on December 3. Timon writes a draft and shows it on a card. Nothing is saved until you tap Save draft + make Google Doc. It then makes the record on the Secretary desk and opens the Google Doc, where you finish it. Timon never invents names, votes or dates; check every [fill in] gap.', 'Oo. Pangayo uban sa mga detalye, pananglitan: Draft a resolution approving the Foundation Day budget. Magsulat si Timon og draft ug ipakita sa card. Walay ma-save hangtod i-tap nimo ang Save draft + make Google Doc. Dayon himoon ang record sa Secretary desk ug mo-abli ang Google Doc para tapuson nimo.'] },
  { id: 'o-gdocs', a: 'officer', r: ['secretary', 'mayor', 'sails_president'], k: 'google docs doc drive minutes resolution letter type typing write sync gdoc',
    q: ['How do I type minutes and resolutions in Google Docs?', 'Unsaon pag-type og minutes ug resolution sa Google Docs?'],
    t: ['On the Secretary desk tap Add, pick the type, give it a title and your Google email, then Save. The Google Doc opens already set up (WHEREAS and RESOLVED for a resolution, Present and Agenda for minutes). Type everything there. It comes back into the app by itself about every 2 minutes and whenever you open the record, so it stays a draft you can send for approval from the record. After you send it, the record is locked and the Doc is only a copy. Confidential records are not copied. The SAILS President must link Google Drive first, under Documents.', 'Sa Secretary desk i-tap ang Add, pili og type, butangi og title ug imong Google email, dayon Save. Mo-abli ang Google Doc nga andam na. Dinhi ka mag-type. Mobalik kini sa app kada mga 2 ka minuto ug kon abliha nimo ang record, busa draft gihapon nga imong ipadala para approval. Human ipadala, locked na ang record ug kopya na lang ang Doc. Dili kopyahon ang confidential. Kinahanglan unang i-link sa SAILS President ang Google Drive.'] },
  { id: 'o-waiting', a: 'officer', r: ['vp_internal', 'mayor'], k: 'waiting what needs me today pending to do first start where begin inbox',
    q: ['Where do I see what is waiting for me?', 'Asa nako makita ang naghulat nako?'],
    t: ['Open Today. The “Waiting for you” list is at the top, one row per item, and tapping a row opens the exact screen. Red numbers on the menu buttons show how many items wait in that section.', 'Ablihi ang Today. Naa sa taas ang “Waiting for you”; i-tap ang usa ka row aron moabli ang saktong screen.'], go: 'home' },
  { id: 'o-report-up', a: 'officer', r: ['mayor'], k: 'report weekly vp internal send class mayor submit requests ask where report up',
    q: ['Where does the Class Mayor send the weekly report or a request?', 'Asa mag-send ang Class Mayor og weekly report o request?'],
    t: ['Open Report up. Build the weekly report, send it to the SAILS VP Internal, and use the same screen for requests and the monthly pack.', 'Ablihi ang Report up. Himoa ang weekly report ug i-send sa SAILS VP Internal; didto pud ang requests ug monthly pack.'], go: 'report' },
  { id: 'o-class-mayors', a: 'officer', r: ['vp_internal'], k: 'class mayors reports review requests decide weekly where class reports asks',
    q: ['Where do I review the Class Mayors’ reports and requests?', 'Asa nako i-review ang reports ug requests sa Class Mayors?'],
    t: ['Open Class Mayors. Weekly reports and requests from each class are listed there. Open one to mark it reviewed, or approve or decline a request.', 'Ablihi ang Class Mayors. Naa didto ang weekly reports ug requests sa matag klase.'], go: 'classup' },
  { id: 'o-money-where', a: 'officer', r: ['vp_internal', 'mayor'], k: 'money cash batches statements budget fund requests collect treasury balances where tools more',
    q: ['Where are the money screens?', 'Asa makita ang mga screen sa kuwarta?'],
    t: ['Open Money. Class Mayor: Treasury, Balances and Collect. SAILS VP Internal: Cash batches, Statements, Budget and Fund requests. Less-used items sit under More tools (Class Mayor) or Records (VP Internal).', 'Ablihi ang Money. Ang uban nga dili kanunay gamiton naa sa More tools o Records.'], go: 'money' },
  { id: 'o-cards', a: 'officer', r: ['secretary', 'vp_internal', 'vp_external'], k: 'make print qr cards import students batch csv roster add encode',
    q: ['How do I make QR cards or add students?', 'Unsaon paghimo og QR card o pagdugang og estudyante?'],
    t: ['Open Students and choose to make QR codes. Use Batch to paste a list or upload a CSV (Student ID, Name, Section). A header row is skipped. Tick “Add to the roster only” to add names now and make cards later. Only the SAILS President, VP Internal, VP External and Secretary can make cards. Hand each card only to its owner.', 'Ablihi ang Students ug pilia ang paghimo og QR codes. Gamita ang Batch sa pag-paste og listahan o pag-upload og CSV (Student ID, Name, Section). Ang unang laray nga header laktawan. I-tick ang “Add to the roster only” aron idugang ang mga ngalan karon ug mohimo og card unya. Ang SAILS President, VP Internal, VP External ug Secretary ra ang makahimo og card. Ihatag ang card sa tag-iya ra.'], go: 'students' },
  { id: 'o-batch', a: 'officer', r: ['treasurer', 'vp_internal', 'class_treasurer'], k: 'cash batch count hand turn in countersign verify submit remit',
    q: ['How do cash batches work?', 'Unsaon pagtrabaho sa cash batches?'],
    t: ['The Class Treasurer submits the batch with the counted total. The SAILS VP Internal checks the count and countersigns. The SAILS Treasurer verifies and the batch is closed. Count the cash in front of the other officer before anyone signs.', 'Ang Class Treasurer mo-submit sa batch uban ang gisubay nga total. Ang SAILS VP Internal mo-check sa ihap ug mopirma. Ang SAILS Treasurer mo-verify ug masira ang batch. Ihapa ang kuwarta atubangan sa lain nga officer una mopirma.'], go: 'batches' },
  { id: 'o-fundreq', a: 'officer', r: ['treasurer', 'auditor', 'secretary', 'vp_internal'], k: 'fund transparency request answer verify witness release',
    q: ['How do I answer a fund transparency request?', 'Unsaon pagtubag sa fund transparency request?'],
    t: ['SAILS Treasurer: open Fund requests, Write the answer, then Grant (say where the figures can be seen) or Decline (with a reason). SAILS Auditor: Verify and release, or Send back with a note. After release, the SAILS Secretary and VP Internal each Sign as witness.', 'SAILS Treasurer: ablihi ang Fund requests, Write the answer, dayon Grant (isulti asa makita ang mga numero) o Decline (uban ang rason). SAILS Auditor: Verify and release, o Send back uban ang note. Human ma-release, ang SAILS Secretary ug VP Internal mopirma isip saksi.'], go: 'fundreq' },
  { id: 'o-budget', a: 'officer', r: ['treasurer', 'sails_president', 'secretary', 'auditor'], k: 'budget request liquidation spend approve draft sign receipts expense',
    q: ['How do budget requests and liquidation work?', 'Unsaon pagtrabaho sa budget request ug liquidation?'],
    t: ['The Treasurer drafts the request in Budget and signs. The President approves or returns it. The Secretary files an approved request. Spend and link the expense in Treasury. Then the Treasurer submits the liquidation with receipts; the President approves it, the Auditor audits it, and it is filed. Class-level officers do not use Budget.', 'Ang Treasurer mo-draft sa hangyo sa Budget ug mopirma. Ang President mo-aprobar o mobalik niini. Ang Secretary mo-file sa giaprobahan. Gasto ug i-link ang expense sa Treasury. Dayon ang Treasurer mo-submit sa liquidation uban ang resibo; aprobahan sa President, i-audit sa Auditor, ug i-file. Ang class-level officer wala mogamit sa Budget.'] },
  { id: 'o-archives', a: 'officer', r: ['secretary', 'vp_internal', 'sails_president', 'class_secretary'], k: 'archives archive minutes documents publish approve review appeal write secretary',
    q: ['How do Archives work?', 'Unsaon pagtrabaho sa Archives?'],
    t: ['The SAILS Secretary writes the document (text or a link) and sends it for review. The SAILS VP Internal reviews it and sends it to the SAILS President or returns it with a reason. The SAILS President gives the final decision: approving publishes it to students in Records; returning sends it back with a reason. The President can take a published document down. The Class Secretary only reads, and can use “Appeal a problem” if something is wrong. Never post a confidential document.', 'Ang SAILS Secretary mosulat sa dokumento (text o link) ug i-send para sa review. Ang SAILS VP Internal mo-review ug i-send sa SAILS President o ibalik uban ang rason. Ang SAILS President ang katapusang desisyon: ang pag-aprobar mo-publish niini sa mga estudyante sa Records; ang pagbalik mobalik niini uban ang rason. Ang President makakuha pag-usab sa published nga dokumento. Ang Class Secretary mobasa ra, ug pwede mogamit sa “Appeal a problem” kung naay sayop. Ayaw i-post ang confidential nga dokumento.'], go: 'archives' },
  { id: 'o-mayorfunds', a: 'officer', r: ['mayor', 'treasurer'], k: 'class funds request mayor ask money treasurer release amount receipt photo',
    q: ['How does a Class Mayor ask for class funds?', 'Unsaon pagpangayo sa Class Mayor og pondo sa klase?'],
    t: ['In SAILS Report the Class Mayor taps “Send a report or request”, chooses “Request for class funds”, and can attach a photo (quote or receipt). It goes to the SAILS Treasurer, who approves or declines and records the amount released under Mayor fund requests. Other reports and requests go to the SAILS VP Internal.', 'Sa SAILS Report i-tap sa Class Mayor ang “Send a report or request”, pilia ang “Request for class funds”, ug pwede mag-attach og litrato (quote o resibo). Moadto kini sa SAILS Treasurer, nga mo-aprobar o mo-decline ug mo-tala sa gi-release nga kantidad sa Mayor fund requests. Ang ubang report ug hangyo moadto sa SAILS VP Internal.'] },
  { id: 'o-initiatives', a: 'officer', r: ['vp_internal', 'vp_external', 'mayor'], k: 'initiatives activity update procurement siglakas nameplate progress project post stage',
    q: ['How do I post an update on an initiative or activity?', 'Unsaon pag-post og update sa inisyatiba o kalihokan?'],
    t: ['SAILS VP Internal: open Initiatives and tap New update. Pick Nameplate, Siglakas, another item, or “Another SAILS initiative or activity” and type its name. Purchases show stages and payments; other initiatives show Planning, Preparing, Happening now or Done. The VP External and the Class Mayors read the updates.', 'SAILS VP Internal: ablihi ang Initiatives ug i-tap ang New update. Pilia ang Nameplate, Siglakas, ubang item, o “Another SAILS initiative or activity” ug i-type ang ngalan. Ang pagpalit nagpakita og stage ug bayad; ang ubang inisyatiba nagpakita og Planning, Preparing, Happening now o Done. Mobasa ang VP External ug mga Class Mayor.'], go: 'procurement' },
  { id: 'o-directives', a: 'officer', k: 'directive task instruction assign order issue send',
    q: ['How do directives work?', 'Unsaon pagtrabaho sa directives?'],
    t: ['Instructions between officers arrive in Directives; check it every day. The VPs, Secretary, Treasurer, Auditor, PIO and General Marshal can issue them. Class Mayors receive them from the SAILS VP Internal only. The Class Secretary is directed by the SAILS Secretary, and the President oversees every officer.', 'Ang mga sugo tali sa mga officer moabot sa Directives; susiha kini matag adlaw. Ang mga VP, Secretary, Treasurer, Auditor, PIO ug General Marshal makahatag niini. Ang Class Mayors makadawat ra gikan sa SAILS VP Internal. Ang Class Secretary gitahasan sa SAILS Secretary, ug ang President ang nagdumala sa tanang officer.'], go: 'directives' },
  { id: 'o-pin', a: 'officer', r: ['vp_internal', 'vp_external', 'treasurer', 'sails_president'], k: 'reset pin student forgot locked',
    q: ['How do I reset a student’s PIN?', 'Unsaon pag-reset sa PIN sa estudyante?'],
    t: ['Only the SAILS President, VP Internal, VP External and SAILS Treasurer can reset a student’s PIN. A Class Mayor cannot: he sends the request up. Open Students, find the student and tap Reset PIN. After the reset the student scans their QR card again and chooses a new PIN.', 'Ang SAILS President, VP Internal, VP External ug SAILS Treasurer ra ang makapa-reset sa PIN sa estudyante. Dili ang Class Mayor: ipadala niya ang hangyo sa taas. Ablihi ang Students, pangitaa ang estudyante ug i-tap ang Reset PIN. Human ma-reset, i-scan pag-usab sa estudyante ang QR card ug mopili og bag-ong PIN.'], go: 'students' },
  { id: 'o-roles', a: 'officer', k: 'role assign account officer link pending missing tab give role who',
    q: ['Who assigns roles and accounts?', 'Kinsa ang nag-assign sa role ug account?'],
    t: ['Only the SAILS President gives or changes SAILS officer roles and removes accounts. A Class Mayor can link their own class officers (Class Treasurer, Class Secretary, Class Marshal) to students of their class, and the SAILS VP Internal can also link officers. A role log records every change.', 'Ang SAILS President ra ang mohatag o mo-usab sa role sa SAILS officer ug mo-tangtang sa account. Ang Class Mayor makapang-link sa iyang class officers (Class Treasurer, Class Secretary, Class Marshal) sa estudyante sa iyang klase, ug ang SAILS VP Internal makapang-link usab. Gitala sa role log ang matag pagbag-o.'], go: 'accounts' },
  { id: 'o-chain', a: 'officer', k: 'chain command authority report who answers to boss class secretary mayor treasurer line',
    q: ['Who answers to whom?', 'Kinsa ang motubag kang kinsa?'],
    t: ['The Class Mayor answers to the SAILS VP Internal. The Class Secretary answers to the SAILS Secretary, and sends attendance to the SAILS VP External. The Class Treasurer works with the SAILS Treasurer. The SAILS President oversees every officer.', 'Ang Class Mayor motubag sa SAILS VP Internal. Ang Class Secretary motubag sa SAILS Secretary, ug magpadala og attendance sa SAILS VP External. Ang Class Treasurer mo-trabaho uban sa SAILS Treasurer. Ang SAILS President nagdumala sa tanang officer.'] },
  { id: 'o-void', a: 'officer', r: ['treasurer', 'class_treasurer', 'auditor'], k: 'void delete entry mistake correct wrong collection treasury',
    q: ['I recorded a payment by mistake', 'Nasayop ko og tala sa bayad'],
    t: ['Never delete a money entry. Void it and record the correction. Many voids are visible to the Auditor.', 'Ayaw i-delete ang entry sa kuwarta. I-void kini ug itala ang pagtul-id. Makita sa Auditor ang daghang void.'], go: 'treasury' },
  { id: 'o-missing', a: 'officer', k: 'tab missing button refused cannot allowed not permission hidden disabled',
    q: ['A tab is missing or a button is refused', 'Nawala ang tab o gi-refuse ang button'],
    t: ['Your screen shows only the tabs your role can use. A refused button means the step belongs to another role, or the request is not at your stage yet. Read the message. If you think a tab should be yours, ask the SAILS President.', 'Ang imong screen nagpakita ra sa mga tab nga mahimo sa imong role. Ang gi-refuse nga button nagpasabot nga ang lakang iya sa lain nga role, o wala pa sa imong yugto ang hangyo. Basaha ang mensahe. Kung kinahanglan nimo ang usa ka tab, pangutana sa SAILS President.'] },
  { id: 'o-update', a: 'both', k: 'old screen update refresh new version cached stuck reload outdated',
    q: ['I see an old screen after an update', 'Daan pa ang akong makita human sa update'],
    t: ['Refresh the page. On a phone, close the app completely and open it again. If a “new version is ready” bar appears, tap Refresh.', 'I-refresh ang panid. Sa telepono, sirhi ang app ug abli pag-usab. Kung makita ang “new version is ready”, i-tap ang Refresh.'] },
];

const STOP = new Set('the a an and or of to in on for is are was were be do does did i me my we you your it this that how what where who why when can could should would please with at from by as ang ug o sa nga ni na ko ka ako nako nimo imo unsa unsaon kinsa asa ngano kanus-a pwede ba kini kana mao naa wala'.split(' '));
const stem = w => w.replace(/(ing|ed|es|s)$/, '');
const toks = s => (String(s).toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}\s-]/gu, ' ').split(/\s+/).filter(w => w.length > 1 && !STOP.has(w)).map(stem));

const INDEX = KB.map(e => ({ e, kw: new Set(toks(e.k)), qt: new Set([...toks(e.q[0]), ...toks(e.q[1])]), at: new Set([...toks(e.t[0]), ...toks(e.t[1])]) }));
export function search(text, audience, role) {
  const q = toks(text); if (!q.length) return [];
  return INDEX.filter(x => x.e.a === 'both' || x.e.a === audience).map(x => {
    let s = 0;
    for (const w of q) {
      if (x.kw.has(w)) s += 3; else if (w.length >= 4 && [...x.kw].some(k => k.startsWith(w) || w.startsWith(k) && k.length >= 4)) s += 2;
      if (x.qt.has(w)) s += 2;
      if (x.at.has(w)) s += .5;
    }
    if (audience === 'officer' && x.e.r?.includes(role)) s += s ? 1.5 : 0;
    return { e: x.e, s };
  }).filter(x => x.s >= 3).sort((a, b) => b.s - a.s).slice(0, 3);
}

// The AI gets the whole guide for this audience (it is small), so it never misses a topic.
function navList() {
  if (me().audience !== 'officer') return [];
  return [...document.querySelectorAll('.tabs button[data-t]')].map(b => [b.dataset.t, (b.title || b.textContent || '').trim()]).filter(x => x[0] && x[1]);
}
export const guideFor = audience => INDEX.filter(x => x.e.a === 'both' || x.e.a === audience).map(x => x.e.q[0] + '\n' + x.e.t[0]);   // public guide text, for SAILS AI's Policy mode
function context(audience) {
  const g = INDEX.filter(x => x.e.a === 'both' || x.e.a === audience).map(x => x.e.q[0] + '\n' + x.e.t[0]);
  const nav = navList();
  if (nav.length) g.push('SCREENS THIS OFFICER CAN OPEN RIGHT NOW (id = name)\n' + nav.map(([id, l]) => `${id} = ${l}`).join('\n') + '\nWhen the person asks where something is or wants to go somewhere, answer briefly and add a line exactly like: GO: <id> using one id from this list. Only add it when it clearly fits.');
  return g;
}
const AI_URL = 'https://gxwgkbplscsduscoeoph.supabase.co/functions/v1/help-ai';
const HIST = [];   // last few turns, so follow-up questions like "and then?" make sense
let QUOTA = null;   // { left, limit } for today; shown at the top of the chat
async function callAI(body) {
  const r = await fetch(AI_URL, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(22000) });
  const d = await r.json().catch(() => ({}));
  return { r, d };
}
const SCREEN = { home: 'Today (what is waiting for me)', directives: 'Directives', report: 'Report up (weekly report to the VP Internal)', classup: 'Class Mayors (reports and requests)', office: 'Desk / Meetings', treasury: 'Treasury', balances: 'Balances', desk: 'Collect', money: 'Money', class: 'Class', tools: 'More tools', records: 'Records', vp: 'VP Desk', procurement: 'Initiatives', access: 'Student access', students: 'Students', watch: 'Watch', attendance: 'Attendance', archives: 'Archives', helplog: 'Help Desk log', accounts: 'Accounts', system: 'System' };
const screen = () => { const m = location.hash.match(/^#\/staff\/?([a-z-]*)/); return m ? (SCREEN[m[1] || 'home'] || m[1] || 'Today') : /^#\/welcome/.test(location.hash) ? 'Welcome page' : 'Public page'; };
async function askAI(text, audience, role) {
  const { r, d } = await callAI({ q: text, audience, role, screen: screen(), lang: getLang(), ctx: context(audience), hist: HIST.slice(-6) });
  if (typeof d.left === 'number') QUOTA = { left: d.left, limit: d.limit };
  if (r.status === 429 && (d.error === 'daily' || d.error === 'full')) { const e = new Error(d.error); e.quota = d.error; throw e; }
  if (!r.ok || !d.text) throw new Error(d.error || 'fail');
  return d;
}
function sendFeedback(q, a, up) {
  const { audience } = me();
  callAI({ fb: up ? 'up' : 'down', q, a, audience, lang: getLang() }).catch(() => {});
}
async function loadQuota() {
  try { const { d } = await callAI({ check: true }); if (typeof d.left === 'number') QUOTA = { left: d.left, limit: d.limit }; } catch { /* leave as is */ }
}

const me = () => { const h = window.__sailsHelp; return h ? { audience: 'officer', role: h.real === 'sails_president' ? 'sails_president' : h.role } : { audience: 'student', role: null }; };
const L = (en, ceb) => getLang() === 'ceb' ? ceb : en;
const SUGGEST = { student: ['access', 'waiting', 'pin', 'lostcard', 'fund', 'record', 'status', 'alerts'], officer: ['o-waiting', 'o-alerts', 'o-access', 'o-cards', 'o-archives', 'o-fundreq', 'o-chain', 'o-roles'] };

const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
const WAIT = /\b(waiting|pending|to ?do|need(s|ed)? (me|my)|my tasks?|inbox|naghulat|unsay (akong )?buhaton|asa na)\b/i;
const ROLE_SUGGEST = {
  vp_internal: ['o-waiting', 'o-class-mayors', 'o-alerts', 'o-access', 'o-money-where', 'o-chain'],
  mayor: ['o-waiting', 'o-report-up', 'o-alerts', 'o-money-where', 'o-roles', 'o-chain'],
  sails_president: ['o-waiting', 'o-alerts', 'o-access', 'o-roles', 'o-chain', 'o-fundreq'],
};

/* Timon: a round little whale in a sailor cap. The mood changes the face; "think" also rocks the whale. */
const BODY = '<path d="M150 40q18-16 30-2-6 14-22 16z" fill="#5ED1AF"/><path d="M100 14v-8M100 14q-10-8-18-2M100 14q10-8 18-2" stroke="#8FE3C9" stroke-width="4" stroke-linecap="round" fill="none" transform="translate(0 4)"/><ellipse cx="100" cy="116" rx="74" ry="60" fill="#2DB48F"/><path d="M52 150Q100 196 148 150Q150 176 100 182Q50 176 52 150Z" fill="#E4FAF3"/><path d="M168 112q22-6 26-30-18 4-30 14z" fill="#2DB48F"/><ellipse cx="60" cy="130" rx="9" ry="6" fill="#1F9A78" transform="rotate(-20 60 130)"/><circle cx="70" cy="126" r="9" fill="#ff9fb0" opacity=".7"/><circle cx="130" cy="126" r="9" fill="#ff9fb0" opacity=".7"/><path d="M76 62Q100 38 124 62Q100 54 76 62Z" fill="#fff" stroke="#0A3D1B" stroke-width="3"/><rect x="74" y="60" width="52" height="8" rx="4" fill="#0A3D1B"/><circle cx="100" cy="50" r="4" fill="#ffd36b"/>';
const FACES = {
  happy: '<g class="wh-eye" fill="#0A3D1B"><ellipse cx="78" cy="98" rx="8" ry="10"/><ellipse cx="122" cy="98" rx="8" ry="10"/></g><circle cx="81" cy="94" r="3.4" fill="#fff"/><circle cx="125" cy="94" r="3.4" fill="#fff"/><circle cx="75" cy="102" r="1.6" fill="#fff"/><circle cx="119" cy="102" r="1.6" fill="#fff"/><path d="M92 114Q100 124 108 114" fill="none" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/>',
  think: '<g class="wh-eye" fill="#0A3D1B"><ellipse cx="80" cy="96" rx="8" ry="10"/><ellipse cx="124" cy="96" rx="8" ry="10"/></g><circle cx="83" cy="91" r="3.4" fill="#fff"/><circle cx="127" cy="91" r="3.4" fill="#fff"/><path d="M92 118h16" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/><path d="M66 82Q76 76 86 82" fill="none" stroke="#0A3D1B" stroke-width="3" stroke-linecap="round"/>',
  unsure: '<g fill="#0A3D1B"><ellipse cx="78" cy="98" rx="8" ry="10"/><ellipse cx="122" cy="98" rx="8" ry="10"/></g><circle cx="81" cy="94" r="3.4" fill="#fff"/><circle cx="125" cy="94" r="3.4" fill="#fff"/><path d="M66 84L88 90M134 84L112 90" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/><path d="M90 120Q100 112 110 120" fill="none" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/>',
  sleepy: '<g fill="none" stroke="#0A3D1B" stroke-width="4" stroke-linecap="round"><path d="M68 100Q78 108 88 100"/><path d="M112 100Q122 108 132 100"/></g><path d="M94 116Q100 121 106 116" fill="none" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/><text x="150" y="52" font-size="26" font-weight="700" fill="#8FE3C9">z</text>',
  worried: '<g fill="#0A3D1B"><ellipse cx="78" cy="98" rx="8" ry="10"/><ellipse cx="122" cy="98" rx="8" ry="10"/></g><circle cx="81" cy="94" r="3.4" fill="#fff"/><circle cx="125" cy="94" r="3.4" fill="#fff"/><path d="M66 86L88 80M134 86L112 80" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/><path d="M90 120Q100 112 110 120" fill="none" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/>',
  wink: '<g fill="#0A3D1B"><ellipse cx="78" cy="98" rx="8" ry="10"/></g><circle cx="81" cy="94" r="3.4" fill="#fff"/><path d="M112 100Q122 90 132 100" fill="none" stroke="#0A3D1B" stroke-width="4" stroke-linecap="round"/><path d="M92 114Q100 124 108 114" fill="none" stroke="#0A3D1B" stroke-width="3.5" stroke-linecap="round"/>',
  cheer: '<g fill="none" stroke="#0A3D1B" stroke-width="4" stroke-linecap="round"><path d="M68 100Q78 88 88 100"/><path d="M112 100Q122 88 132 100"/></g><path d="M88 112Q100 134 112 112Z" fill="#0A3D1B"/><path d="M95 122Q100 118 105 122Q100 128 95 122z" fill="#ff8f86"/><g stroke="#ffd36b" stroke-width="5" stroke-linecap="round"><path d="M176 20v14M169 27h14"/><path d="M22 24v10M17 29h10"/><path d="M170 150v10M165 155h10"/></g>',
  listen: '<g class="wh-eye" fill="#0A3D1B"><ellipse cx="78" cy="98" rx="9" ry="11"/><ellipse cx="122" cy="98" rx="9" ry="11"/></g><circle cx="81" cy="94" r="3.8" fill="#fff"/><circle cx="125" cy="94" r="3.8" fill="#fff"/><ellipse cx="100" cy="118" rx="5" ry="4.5" fill="#0A3D1B"/>',
};
const hourPH = () => (new Date().getUTCHours() + 8) % 24;
const baseMood = () => { const h = hourPH(); return h >= 22 || h < 5 ? 'sleepy' : 'happy'; };
const hello = () => { const h = hourPH(); return h < 5 ? ['Still up?', 'Wala pa ka natulog?'] : h < 12 ? ['Good morning!', 'Maayong buntag!'] : h < 18 ? ['Good afternoon!', 'Maayong hapon!'] : ['Good evening!', 'Maayong gabii!']; };
const THINK = [['Checking the logbook…', 'Nagtan-aw sa logbook…'], ['Charting a course…', 'Nag-chart og kurso…'], ['Asking the crew…', 'Nangutana sa crew…'], ['Reading the guide…', 'Nagbasa sa guide…']];
const QUIPS = [['Wheel spinning, answers coming! Ask me anything.', 'Naglanog ang wheel! Pangutana lang.'], ['Steady as she goes. What do you need?', 'Hinay-hinay lang. Unsay kinahanglan nimo?'], ['I never sleep… okay, only after 10 PM.', 'Dili ko matulog… okay, pagkahuman lang sa alas-10.']];
function wheel(mood = 'happy') {
  return `<svg viewBox="0 0 200 200" aria-hidden="true"><g class="wh-spin">${BODY}${FACES[mood] || FACES.happy}</g></svg>`;
}
const WHEEL = wheel(baseMood());
/* Bot text: keep line breaks, turn "1. step" lines into a real numbered list. */
function rich(text) {
  const out = []; let list = null;
  for (const line of String(text).split('\n')) {
    const m = line.match(/^\s*\d+[.)]\s+(.*)$/);
    if (m) { (list = list || []).push(m[1]); continue; }
    if (list) { out.push(`<ol class="hd-ol">${list.map(x => `<li>${esc(x)}</li>`).join('')}</ol>`); list = null; }
    if (line.trim()) out.push(`<p>${esc(line)}</p>`);
  }
  if (list) out.push(`<ol class="hd-ol">${list.map(x => `<li>${esc(x)}</li>`).join('')}</ol>`);
  return out.join('');
}

export function mountHelpDesk() {
  if (document.getElementById('hd-fab')) return;
  const fab = document.createElement('button');
  fab.id = 'hd-fab'; fab.type = 'button'; fab.className = 'hd-fab'; fab.setAttribute('aria-label', 'Help Desk');
  fab.innerHTML = `<span aria-hidden="true">${WHEEL}</span><b>${esc(L('Ask Timon', 'Pangutana kay Timon'))}</b>`;
  document.body.appendChild(fab);
  let panel = null, log = null, kept = null, moodT = 0;
  function mood(m, back = 0) {
    clearTimeout(moodT);
    const av = panel?.querySelector('.hd-av'); if (av) { av.innerHTML = wheel(m); av.classList.toggle('think', m === 'think'); }
    if (back) moodT = setTimeout(() => mood(baseMood()), back);
  }   // kept: the chat survives closing the panel

  const ans = (e, go) => {
    const idx = getLang() === 'ceb' ? 1 : 0;
    return `<div class="hd-a"><b>${esc(e.q[idx])}</b><div class="hd-t">${esc(e.t[idx]).replace(/\n/g, '<br>')}</div>
      ${e.go && me().audience === 'officer' ? `<a class="btn ghost sm" href="#/staff/${e.go}">${esc(L('Open it', 'Ablihi'))}</a>` : ''}</div>`;
  };
  const draftCard = dr => `<div class="hd-draft"><b>${esc(L('Draft ready: ', 'Draft andam na: ') + DRAFT_KINDS[dr.kind])}</b><div class="hd-dt">${esc(dr.title)}</div><pre class="hd-db">${esc(dr.body)}</pre>
    <label>${esc(L('Your Google email (so you can edit the Doc)', 'Imong Google email (aron ka maka-edit sa Doc)'))}</label><input type="email" class="hd-em" maxlength="120" placeholder="you@gmail.com" autocomplete="email">
    <div class="hd-dact"><button type="button" class="btn gold sm" data-dsave>${esc(L('Save draft + make Google Doc', 'I-save ang draft + himoa ang Google Doc'))}</button><button type="button" class="btn ghost sm" data-dcopy>${esc(L('Copy text', 'Kopyaha'))}</button></div>
    <p class="hd-s">${esc(L('Nothing is saved until you tap Save. You can change everything in Google Docs afterwards.', 'Walay ma-save hangtod i-tap nimo ang Save. Mausab nimo tanan sa Google Docs human.'))}</p><div class="hd-dr" aria-live="polite"></div></div>`;
  async function wireDraft(card, dr) {
    if (!card) return;
    const res = card.querySelector('.hd-dr'), btn = card.querySelector('[data-dsave]');
    import('./views/office.js').then(o => o.driveAct('status')).then(j => { const em = card.querySelector('.hd-em'); if (em && !em.value && j.editors?.length) em.value = j.editors[0]; }).catch(() => {});
    card.querySelector('[data-dcopy]').onclick = e => { try { navigator.clipboard.writeText(dr.title + '\n\n' + dr.body).then(() => { e.target.textContent = '✓'; }, () => {}); } catch { /* clipboard unavailable */ } };
    btn.onclick = async () => {
      btn.disabled = true; btn.textContent = L('Saving…', 'Nag-save…'); res.textContent = '';
      try {
        const [o, core] = await Promise.all([import('./views/office.js'), import('./core.js')]);
        const gm = card.querySelector('.hd-em').value.trim().toLowerCase();
        try { const st = await o.driveAct('status'); if (gm && st.editors && !st.editors.includes(gm)) await o.driveAct('editors', { emails: [...st.editors, gm] }); } catch { /* Drive not linked: the draft is still saved */ }
        const row = await core.db(core.sb.from('v2_office_records').insert({ kind: dr.kind, title: dr.title, body: dr.body, on_date: core.todayISO(), status: 'draft' }).select('id').single());
        let url = '', why = '';
        try { url = (await o.makeGdoc(row.id)).url || ''; } catch (x) { why = x.message; }
        btn.remove();
        res.innerHTML = `<p><b>${esc(L('Saved as a draft on the Secretary desk.', 'Na-save isip draft sa Secretary desk.'))}</b></p><div class="hd-dact">${url ? `<a class="btn gold sm" href="${esc(url)}" target="_blank" rel="noopener">${esc(L('Open Google Doc', 'Ablihi ang Google Doc'))}</a>` : ''}<a class="btn ghost sm" href="#/staff/office">${esc(L('Open the record', 'Ablihi ang record'))}</a></div>${why ? `<p class="hd-s">${esc(L('The Google Doc was not made: ', 'Wala nahimo ang Google Doc: ') + why)}</p>` : ''}`;
        mood('cheer', 2600);
      } catch (x) { btn.disabled = false; btn.textContent = L('Try again', 'Sulayi pag-usab'); res.textContent = x.message || 'Could not save'; }
    };
  }
  function say(html, who) { const d = document.createElement('div'); d.className = 'hd-m ' + who; d.innerHTML = html; log.appendChild(d); log.scrollTop = log.scrollHeight; return d; }
  function chips() {
    const { audience } = me(), idx = getLang() === 'ceb' ? 1 : 0;
    const ids = audience === 'officer' ? (ROLE_SUGGEST[me().role] || SUGGEST.officer) : SUGGEST[audience];
    return ids.slice(0, 6).map(id => KB.find(e => e.id === id)).filter(Boolean).map(e => `<button type="button" class="hd-chip" data-id="${e.id}">${esc(e.q[idx])}</button>`).join('');
  }
  function welcome() {
    log.innerHTML = '';
    say(`<b>${esc(`${L(hello()[0], hello()[1])} ${L('I’m Timon. Where are you stuck?', 'Ako si Timon. Asa ka nasamok?')}`)}</b><br>${esc(L('Ask me anything about SAILS ’28 and I will answer right here. English, Bisaya or Tagalog is fine.', 'Pangutana ko bahin sa SAILS ’28 ug motubag ko dinhi mismo. Pwede ang English, Bisaya o Tagalog.'))}<div class="hd-chips">${chips()}</div>`, 'bot');
    wire(log);
  }
  function showQuota() {
    const el = panel?.querySelector('#hd-quota'); if (!el) return;
    if (!QUOTA) { el.hidden = true; return; }
    el.hidden = false; el.classList.toggle('low', QUOTA.left <= 3);
    el.textContent = QUOTA.left > 0
      ? L(`AI questions left today: ${QUOTA.left} of ${QUOTA.limit}`, `Mga pangutana sa AI nga nahabilin karon: ${QUOTA.left} sa ${QUOTA.limit}`)
      : L(`You used all ${QUOTA.limit} AI questions for today. They reset at midnight. The built-in guide still works.`, `Naubos na ang ${QUOTA.limit} ka pangutana sa AI karon. Mo-reset sa tungang gabii. Mugana pa ang built-in nga guide.`);
  }
  function wireAll() { wire(log); }
  function wire(scope) { scope.querySelectorAll('[data-id]').forEach(b => b.onclick = () => { const e = KB.find(x => x.id === b.dataset.id); const idx = getLang() === 'ceb' ? 1 : 0; say(esc(e.q[idx]), 'me'); say(ans(e), 'bot'); }); }
  const fallback = () => say(`${esc(L('I could not find an answer to that. Try other words, or pick a topic:', 'Wala koy nakitang tubag. Sulayi ang lain nga pulong, o pili og topic:'))}<div class="hd-chips">${chips()}</div><p class="hd-s"><a href="${FB}" target="_blank" rel="noopener noreferrer">${esc(L('Message the SAILS page on Facebook', 'Mag-message sa SAILS page sa Facebook'))}</a></p>`, 'bot');
  async function ask(text) {
    const t = text.trim(); if (!t) return;
    const { audience, role } = me();
    say(esc(t), 'me');
    if (audience === 'officer' && WAIT.test(t) && window.__sailsHelp?.ctx) {
      try {
        const items = await (await import('./views/inbox.js')).deskItems(window.__sailsHelp.ctx);
        say(items.length ? `<b>${esc(L(`${items.length} thing${items.length === 1 ? '' : 's'} waiting for you:`, `${items.length} ka butang ang naghulat nimo:`))}</b>${items.slice(0, 8).map(([ic, tx, sub, tab]) => `<a class="hd-wait" href="#/staff/${esc(tab)}"><span>${ic}</span><span>${esc(tx)}<small>${esc(sub)}</small></span></a>`).join('')}<p class="hd-s">${esc(L('This list was made on your phone from your own screens. Nothing was sent to the AI.', 'Gihimo kini sa imong phone gikan sa imong mga screen. Walay gipadala sa AI.'))}</p>`
          : esc(L('Nothing is waiting for you right now. 🎉 New items will show on Today and buzz your phone if alerts are on.', 'Walay naghulat nimo karon. 🎉 Makita ang bag-o sa Today.')), 'bot');
        return;
      } catch { /* fall through to the normal answer */ }
    }
    mood('think');
    const tk = THINK[Math.floor(Math.random() * THINK.length)];
    const w = say(`<span class="hd-dots" aria-label="Typing"><i></i><i></i><i></i></span> <span class="hd-think">${esc(L(tk[0], tk[1]))}</span>`, 'bot');
    try {
      if (QUOTA && QUOTA.left <= 0) { const e = new Error('daily'); e.quota = 'daily'; throw e; }
      const d = await askAI(t, audience, role);
      showQuota();
      mood(d.unsure ? 'unsure' : (QUOTA && QUOTA.left <= 2 ? 'worried' : baseMood()), d.unsure ? 4000 : 0);
      let goId = null;
      if (audience === 'officer') { const gm = d.text.match(/^\s*GO:\s*([a-z-]+)\s*$/im); if (gm) { d.text = d.text.replace(gm[0], '').replace(/\n{3,}/g, '\n\n').trim(); if (navList().some(x => x[0] === gm[1])) goId = gm[1]; } }
      let draft = null;
      if (audience === 'officer' && ['secretary', 'mayor'].includes(role)) { const pd = parseDraft(d.text); d.text = pd.text; draft = pd.draft; }
      const top = audience === 'officer' && !goId && !draft ? search(t, audience, role).find(h => h.e.go && h.s >= 5) : null;
      const goLabel = goId ? (navList().find(x => x[0] === goId) || [])[1] : '';
      const openBtn = goId ? `<a class="btn ghost sm hd-open" href="#/staff/${goId}">${esc(L('Open ', 'Ablihi ') + goLabel)} →</a>` : top ? `<a class="btn ghost sm hd-open" href="#/staff/${top.e.go}">${esc(L('Open it', 'Ablihi'))} →</a>` : '';
      const nx = (d.next || []).map(x => `<button type="button" class="hd-chip hd-nx" data-q="${esc(x)}">${esc(x)}</button>`).join('');
      const src = !draft && !d.unsure ? search(t, audience, role).find(h => h.s >= 6) : null;   // the guide entry this answer most likely rests on, so it can be checked
      w.innerHTML = `${rich(d.text)}
        ${draft ? draftCard(draft) : ''}
        ${openBtn}
        ${src ? `<details class="hd-src"><summary>📖 ${esc(L('From the guide: ', 'Gikan sa guide: ') + src.e.q[getLang() === 'ceb' ? 1 : 0])}</summary>${ans(src.e)}</details>` : ''}
        ${d.unsure ? `<p class="hd-s">${esc(L('I have noted this question so the officers can add a proper answer.', 'Gi-tala nako kini nga pangutana aron makadugang ang mga officer og husto nga tubag.'))}</p>` : ''}
        ${nx ? `<div class="hd-chips">${nx}</div>` : ''}
        <div class="hd-fb"><button type="button" data-fb="up" aria-label="Helpful">👍</button><button type="button" data-fb="down" aria-label="Not helpful">👎</button><button type="button" data-copy aria-label="Copy">📋</button><span class="hd-ai">${esc(L('AI answer', 'Tubag sa AI'))}</span></div>`;
      if (draft) wireDraft(w.querySelector('.hd-draft'), draft);
      w.querySelectorAll('.hd-nx').forEach(bt => bt.onclick = () => { w.querySelectorAll('.hd-nx').forEach(x => { x.disabled = true; }); ask(bt.dataset.q); });
      w.querySelector('[data-copy]')?.addEventListener('click', e => { try { navigator.clipboard.writeText(d.text).then(() => { e.target.textContent = '✓'; }, () => {}); } catch { /* clipboard unavailable */ } });
      w.querySelectorAll('[data-fb]').forEach(bt => bt.onclick = () => { sendFeedback(t, d.text, bt.dataset.fb === 'up'); if (bt.dataset.fb === 'up') mood('cheer', 2600); w.querySelector('.hd-fb').innerHTML = `<span class="hd-ai">${esc(L('Thanks for the feedback!', 'Salamat sa feedback!'))}</span>`; });
      HIST.push({ r: 'm', t }, { r: 'b', t: d.text });
      log.scrollTop = log.scrollHeight;
      return;
    } catch (e) {
      mood('unsure', 4000);
      if (e.quota === 'daily') QUOTA = { left: 0, limit: QUOTA?.limit ?? 20 };
      if (e.quota === 'full') QUOTA = QUOTA || null;
      showQuota();
      if (e.quota) say(esc(e.quota === 'full'
        ? L('The AI has reached its limit for today for everyone. I will use the built-in guide.', 'Naabot na sa AI ang limit karon alang sa tanan. Gamiton nako ang built-in nga guide.')
        : L('You used all your AI questions for today. I will answer from the built-in guide.', 'Naubos na ang imong pangutana sa AI karon. Motubag ko gikan sa built-in nga guide.')), 'bot');
    }
    w.remove();
    const hits = search(t, audience, role);
    if (!hits.length) { fallback(); wire(log.lastElementChild); return; }
    say(hits.map(h => ans(h.e)).join(''), 'bot');
    say(`<p class="hd-s">${esc(L('The AI is not available right now, so this answer comes from the built-in guide.', 'Wala pa ang AI karon, busa ang tubag gikan sa built-in nga guide.'))} <a href="${FB}" target="_blank" rel="noopener noreferrer">${esc(L('Message the SAILS page', 'Mag-message sa SAILS page'))}</a></p>`, 'bot');
  }
  function open() {
    if (panel) return close();
    panel = document.createElement('div'); panel.className = 'hd-panel'; panel.setAttribute('role', 'dialog'); panel.setAttribute('aria-label', 'SAILS Help Desk');
    panel.innerHTML = `<div class="hd-grab" aria-hidden="true"></div><div class="hd-h"><span class="hd-who"><span class="hd-av">${WHEEL}</span><span><b>Timon</b><small><i class="hd-on"></i>${esc(L('SAILS ’28 helper · online', 'Katabang sa SAILS ’28 · online'))}</small></span></span><span><button type="button" class="hd-x" id="hd-lang" aria-label="Language">${getLang() === 'ceb' ? 'EN' : 'CEB'}</button><button type="button" class="hd-x" id="hd-new" aria-label="New chat" title="New chat">↺</button><button type="button" class="hd-x" id="hd-close" aria-label="Close">✕</button></span></div>
      <div class="hd-q" id="hd-quota" hidden></div>
      <div class="hd-log" id="hd-log" aria-live="polite"></div>
      <form class="hd-f" id="hd-f"><input id="hd-q" autocomplete="off" maxlength="200" placeholder="${esc(L('Ask anything about SAILS…', 'Pangutana bahin sa SAILS…'))}">${SR ? `<button class="hd-mic" type="button" id="hd-mic" aria-label="Speak">🎤</button>` : ''}<button class="btn gold" type="submit">${esc(L('Ask', 'Ipangutana'))}</button></form>
      <p class="hd-note">${esc(L('Answers come from the SAILS guide, sometimes with AI. I never see your private records. Do not type your PIN.', 'Ang mga tubag gikan sa SAILS guide, usahay uban ang AI. Dili ko makakita sa imong pribado nga rekord. Ayaw i-type ang imong PIN.'))}</p>`;
    document.body.appendChild(panel); log = panel.querySelector('#hd-log'); if (kept) { log.replaceChildren(...kept); log.scrollTop = log.scrollHeight; kept = null; wireAll(); } else welcome(); showQuota(); loadQuota().then(showQuota);
    panel.querySelector('#hd-mic')?.addEventListener('click', e => {
      const r = new SR(); r.lang = getLang() === 'ceb' ? 'fil-PH' : 'en-PH'; r.interimResults = false; const b = e.currentTarget; b.classList.add('on'); mood('listen'); window.dispatchEvent(new CustomEvent('sails:mic', { detail: true }));
      r.onresult = ev => { const v = ev.results[0][0].transcript; panel?.querySelector('#hd-q') && (panel.querySelector('#hd-q').value = ''); ask(v); };
      r.onend = r.onerror = () => { b.classList.remove('on'); mood(baseMood()); window.dispatchEvent(new CustomEvent('sails:mic', { detail: false })); }; try { r.start(); } catch { b.classList.remove('on'); window.dispatchEvent(new CustomEvent('sails:mic', { detail: false })); }
    });
    panel.querySelector('.hd-av').onclick = () => { const q = QUIPS[Math.floor(Math.random() * QUIPS.length)]; mood('wink', 2200); panel.querySelector('.hd-av').classList.add('spin1'); setTimeout(() => panel?.querySelector('.hd-av')?.classList.remove('spin1'), 900); say(esc(L(q[0], q[1])), 'bot'); };
    let typeT = 0; panel.querySelector('#hd-q').addEventListener('input', () => { if (!panel.querySelector('.hd-av.think')) mood('listen'); clearTimeout(typeT); typeT = setTimeout(() => { if (!panel?.querySelector('.hd-av.think')) mood(baseMood()); }, 1500); });
    panel.querySelector('#hd-new').onclick = () => { HIST.length = 0; kept = null; welcome(); };
    panel.querySelector('#hd-close').onclick = close;
    panel.querySelector('#hd-lang').onclick = () => { setLang(getLang() === 'ceb' ? 'en' : 'ceb'); close(); open(); };
    panel.querySelector('#hd-f').onsubmit = e => { e.preventDefault(); const i = panel.querySelector('#hd-q'); const v = i.value; i.value = ''; ask(v); };
    fab.setAttribute('aria-expanded', 'true'); setTimeout(() => panel?.querySelector('#hd-q')?.focus(), 50);
  }
  function close() { if (log && log.children.length > 1) kept = [...log.childNodes]; panel?.remove(); panel = null; log = null; fab.removeAttribute('aria-expanded'); }
  fab.onclick = open;
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && panel) close(); });
  window.addEventListener('hashchange', () => { if (panel) close(); });
}
