import { useState, useEffect } from "react";
import AuthModal from "./AuthModal";
import { supabase } from "./lib/supabase";
import AdminConsole from "./AdminConsole";
import StudentPortal from "./StudentPortal";
import TrainerPortal from "./TrainerPortal";
import CertificateVerify from "./CertificateVerify";
import {
  GraduationCap, ShieldCheck, Users, Languages, Menu, X, ChevronLeft, ChevronRight,
  LockKeyhole, LayoutDashboard, CircleHelp, Scissors, Sparkles
} from "lucide-react";

type Lang = "ar" | "en";
type Role = "student" | "trainer" | "admin";

const copy = {
  ar: {
    brandSub: "أكاديمية الحلاقة وإدارة الصالونات",
    home: "الرئيسية", paths: "المسارات التعليمية", about: "عن الأكاديمية",
    login: "تسجيل الدخول", apply: "طلب الالتحاق", heroTag: "من التأسيس إلى الاحتراف",
    heroTitle: "اصنع مهارتك. ابنِ مستقبلك المهني.",
    heroText: "منهج تدريبي منظم لتعلّم حلاقة الرجال، وتطوير المهارات الفنية، وفهم إدارة وتشغيل الصالونات.",
    explore: "استكشف المسارات", how: "كيف تبدأ؟", tracksTitle: "المسارات التعليمية",
    tracksText: "ثلاث مراحل مستقلة؛ اختر المسار الذي يناسب مستواك وهدفك.",
    standard: "الكورس العادي", standardSub: "المرحلة الأولى · أساسيات الحلاقة والتشغيل",
    pro: "الكورس الاحترافي", proSub: "المرحلة الثانية · الاحتراف الفني",
    management: "الكورس الاحترافي الإداري", managementSub: "المرحلة الثالثة · إدارة الصالون",
    chapters: "فصلًا", details: "ابدأ التقديم", priceAdmin: "المسار قيد الإعداد",
    processTitle: "رحلتك داخل الأكاديمية", processText: "تقديم ومراجعة وموافقة، ثم تبدأ الدراسة في المسار المعتمد لك.",
    step1: "قدّم طلب الالتحاق", step1d: "أنشئ حسابك واختر مسارًا واحدًا.",
    step2: "انتظر مراجعة الإدارة", step2d: "يظل الطلب قيد المراجعة حتى صدور القرار.",
    step3: "ابدأ التعلّم", step3d: "بعد الموافقة، تفتح لك دروس واختبارات مسارك فقط.",
    noteTitle: "نظام قبول واضح", noteText: "لا تُفتح الدروس أو الاختبارات قبل موافقة الإدارة. طلب مسار إضافي يحتاج موافقة مستقلة.",
    footer: "تأليف وإشراف: محمود محمد عبد الحليم – كابتن حليم",
    dashboard: "لوحة التحكم", student: "بوابة الطالب", trainer: "بوابة المدرب", admin: "لوحة الإدارة",
    overview: "نظرة عامة", curriculum: "المناهج والدروس", exams: "الاختبارات", assignments: "التكليفات العملية",
    library: "مكتبة المراجع", certificates: "الشهادات", trainees: "المتدربون", applications: "طلبات الالتحاق",
    pricing: "إدارة الأسعار", users: "الحسابات والصلاحيات", audit: "سجل الإجراءات",
    pending: "قيد المراجعة", draft: "مسودة", approved: "معتمد", locked: "مغلق حتى الموافقة",
    demo: "واجهة استرشادية", demoText: "سجّل الدخول بحسابك المعتمد لفتح بوابة الطالب أو المدرب أو الإدارة.",
    roleLabel: "معاينة الدور", chooseRole: "اختر واجهة الدور",
    studentWelcome: "مرحبًا بك في بوابة الطالب", studentDesc: "ستظهر هنا بيانات مسارك وحالة طلبك وتقدمك بعد تفعيل حسابك واعتماد طلبك.",
    trainerWelcome: "مساحة المدرب", trainerDesc: "إدارة المتدربين والتسليمات المصرح بها وتقديم التقييمات والملاحظات.",
    adminWelcome: "مركز إدارة الأكاديمية", adminDesc: "إدارة القبول والمناهج والأسعار والحسابات والتقارير من مكان واحد.",
    statStudents: "إجمالي المتدربين", statPending: "طلبات معلّقة", statCourses: "المسارات", statLessons: "الدروس المنشورة",
    draftNotice: "الفصول التفصيلية غير المعتمدة ستظل مسودات حتى مراجعة المحتوى وإقراره.",
    language: "English", close: "إغلاق", menu: "القائمة"
  },
  en: {
    brandSub: "Barbering & Salon Management Academy",
    home: "Home", paths: "Learning Tracks", about: "About", login: "Log in", apply: "Apply",
    heroTag: "From foundation to mastery",
    heroTitle: "Build your skill. Shape your professional future.",
    heroText: "A structured learning journey covering men's barbering, advanced technical skills, and salon operations and management.",
    explore: "Explore tracks", how: "How it works", tracksTitle: "Learning Tracks",
    tracksText: "Three independent stages. Choose the track that matches your level and goal.",
    standard: "Foundation Course", standardSub: "Stage 1 · Barbering & operations fundamentals",
    pro: "Professional Course", proSub: "Stage 2 · Advanced technical mastery",
    management: "Professional Management Course", managementSub: "Stage 3 · Salon management",
    chapters: "chapters", details: "Apply now", priceAdmin: "Track in preparation",
    processTitle: "Your academy journey", processText: "Apply, get reviewed and approved, then study your assigned track.",
    step1: "Submit your application", step1d: "Create an account and select one track.",
    step2: "Wait for review", step2d: "Your application remains pending until a decision is made.",
    step3: "Start learning", step3d: "After approval, only your assigned track becomes accessible.",
    noteTitle: "A clear admission process", noteText: "Lessons and exams remain locked until approval. Additional tracks require separate approval.",
    footer: "Authored and supervised by Mahmoud Mohamed Abdel Halim – Captain Halim",
    dashboard: "Dashboard", student: "Student Portal", trainer: "Trainer Portal", admin: "Admin Panel",
    overview: "Overview", curriculum: "Curriculum & Lessons", exams: "Exams", assignments: "Practical Assignments",
    library: "Reference Library", certificates: "Certificates", trainees: "Trainees", applications: "Applications",
    pricing: "Pricing", users: "Accounts & Roles", audit: "Audit Log",
    pending: "Pending review", draft: "Draft", approved: "Approved", locked: "Locked until approval",
    demo: "Preview interface", demoText: "Sign in with your verified account to access the student, trainer, or administrator portal.",
    roleLabel: "Role preview", chooseRole: "Preview a portal",
    studentWelcome: "Welcome to the Student Portal", studentDesc: "Your track, application status, and progress will appear here after account activation and approval.",
    trainerWelcome: "Trainer workspace", trainerDesc: "Review assigned trainees and submissions, then provide assessments and feedback.",
    adminWelcome: "Academy Control Center", adminDesc: "Manage admissions, curriculum, pricing, accounts, and reporting in one place.",
    statStudents: "Total trainees", statPending: "Pending applications", statCourses: "Learning tracks", statLessons: "Published lessons",
    draftNotice: "Unapproved detailed chapters remain drafts until the content is reviewed and approved.",
    language: "العربية", close: "Close", menu: "Menu"
  }
};

const tracks = [
  { key: "standard", code: "foundation", count: 7, icon: Scissors, color: "bronze" },
  { key: "pro", code: "professional", count: 13, icon: Sparkles, color: "gold" },
  { key: "management", code: "management", count: 7, icon: LayoutDashboard, color: "ivory" }
] as const;

export default function App() {
  const [lang, setLang] = useState<Lang>("ar");
  const [page, setPage] = useState<"home" | "portal">("home");
  const [role, setRole] = useState<Role | null>(null);
  const [mobileOpen, setMobileOpen] = useState(false);
  const [authOpen, setAuthOpen] = useState(false);
  const [authMode, setAuthMode] = useState<"login"|"signup"|"reset"|"recovery">("login");
  const [sessionEmail, setSessionEmail] = useState<string | null>(null);
  const [applyTrack, setApplyTrack] = useState("foundation");
  const [availableTracks, setAvailableTracks] = useState<Array<{code:string;title_ar:string;title_en:string;price:number|null;chapter_count:number}>>([]);
  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({data}) => setSessionEmail(data.session?.user.phone ?? data.session?.user.email ?? null));
    const { data } = supabase.auth.onAuthStateChange((event, session) => { setSessionEmail(session?.user.phone ?? session?.user.email ?? null); if(event==="PASSWORD_RECOVERY"){setAuthMode("recovery");setAuthOpen(true);setPage("portal");} });
    return () => data.subscription.unsubscribe();
  }, []);
  useEffect(() => {
    if (!supabase) return;
    supabase.from("learning_tracks").select("code,title_ar,title_en,price,chapter_count").eq("is_published",true).then(({data})=>setAvailableTracks((data||[]) as any));
  }, [sessionEmail]);
  useEffect(() => {
    let active = true;
    async function loadRole() {
      if (!supabase || !sessionEmail) { setRole(null); return; }
      const { data: userData } = await supabase.auth.getUser();
      if (!userData.user) { if (active) setRole(null); return; }
      const { data } = await supabase.from("profiles").select("role,account_state").eq("id", userData.user.id).maybeSingle();
      if(data?.account_state==="suspended") { await supabase.auth.signOut(); if(active){setSessionEmail(null);setRole(null);window.alert(rtl?"تم إيقاف الحساب من الإدارة. تواصل مع الأكاديمية.":"This account has been suspended by the academy administrator.");} return; }
      if (active) setRole((data?.role as Role | undefined) ?? "student");
    }
    loadRole();
    return () => { active = false; };
  }, [sessionEmail]);
  const t = copy[lang];
  const rtl = lang === "ar";
  const Arrow = rtl ? ChevronLeft : ChevronRight;

  function switchLanguage() {
    const next = lang === "ar" ? "en" : "ar";
    setLang(next);
    document.documentElement.lang = next;
    document.documentElement.dir = next === "ar" ? "rtl" : "ltr";
  }

  return (
    <div className="app" dir={rtl ? "rtl" : "ltr"}>
      <header className="topbar">
        <div className="nav-wrap">
          <button className="brand" onClick={() => setPage("home")} aria-label="Home">
            <span className="brand-mark"><Scissors size={23}/></span>
            <span><strong>CAPTAIN HALIM</strong><small>ACADEMY</small></span>
          </button>
          <nav className="desktop-nav">
            <button onClick={() => setPage("home")}>{t.home}</button>
            <a href="#tracks">{t.paths}</a>
            <a href="#about">{t.about}</a>
          </nav>
          <div className="nav-actions">
            <button className="lang-btn" onClick={switchLanguage}><Languages size={16}/>{t.language}</button>
            <button className="btn btn-outline small" onClick={() => {if(sessionEmail){setPage("portal")}else{setAuthMode("login");setAuthOpen(true)}}}>{sessionEmail ? (rtl ? "حسابي" : "My account") : t.login}</button>
            <button className="btn btn-gold small" onClick={() => {if(sessionEmail){setPage("portal")}else{setAuthMode("signup");setAuthOpen(true)}}}>{t.apply}</button>
            <button className="mobile-menu" onClick={() => setMobileOpen(!mobileOpen)} aria-label={t.menu}>{mobileOpen ? <X/> : <Menu/>}</button>
          </div>
        </div>
        {mobileOpen && <div className="mobile-panel"><button onClick={() => {setPage("home");setMobileOpen(false)}}>{t.home}</button><a href="#tracks" onClick={() => setMobileOpen(false)}>{t.paths}</a><button onClick={() => {if(sessionEmail){setPage("portal")}else{setAuthMode("login");setAuthOpen(true)}setMobileOpen(false)}}>{sessionEmail?(rtl?"حسابي":"My account"):t.login}</button></div>}
      </header>

      {page === "home" ? <>
        <main>
          <section className="hero">
            <div className="hero-content">
              <div className="eyebrow"><span className="eyebrow-line"/>{t.heroTag}</div>
              <h1>{t.heroTitle}</h1>
              <p>{t.heroText}</p>
              <div className="hero-actions">
                <a className="btn btn-gold" href="#tracks">{t.explore}<Arrow size={17}/></a>
                <a className="btn btn-ghost" href="#journey">{t.how}</a>
              </div>
              <div className="hero-meta"><span><ShieldCheck size={16}/> Structured learning</span><span><GraduationCap size={17}/> 3 learning stages</span></div>
            </div>
            <div className="hero-art" aria-label="Barber academy visual">
              <div className="art-ring ring-one"/><div className="art-ring ring-two"/>
              <div className="art-center"><Scissors size={72} strokeWidth={1}/><span>CH</span></div>
              <div className="art-caption">CRAFT · DISCIPLINE · EXCELLENCE</div>
              <div className="art-number">01 / 03</div>
            </div>
          </section>

          <section className="section tracks-section" id="tracks">
            <div className="section-heading"><div><span className="kicker">THE LEARNING PATH</span><h2>{t.tracksTitle}</h2><p>{t.tracksText}</p></div><span className="section-index">01 — 03</span></div>
            <div className="track-grid">
              {tracks.map((track, i) => {
                const Icon = track.icon;
                const name = t[track.key as keyof typeof t] as string;
                const sub = t[`${track.key}Sub` as keyof typeof t] as string;
                return <article className={`track-card ${track.color}`} key={track.key}>
                  <div className="track-top"><span className="track-icon"><Icon size={23}/></span><span className="track-no">0{i+1}</span></div>
                  <h3>{name}</h3><p>{sub}</p>
                  <div className="track-bottom"><span>{availableTracks.find(x=>x.code===track.code)?.chapter_count ?? track.count} {t.chapters}</span><button disabled={!availableTracks.some(x=>x.code===track.code)} onClick={() => {setApplyTrack(track.code);if(sessionEmail){setPage("portal")}else{setAuthMode("signup");setAuthOpen(true)}}}>{availableTracks.some(x=>x.code===track.code)?t.details:(rtl?"قيد الإعداد":"Coming soon")}<Arrow size={16}/></button></div>
                  <small className="price-note">{availableTracks.find(x=>x.code===track.code)?.price!=null ? `${availableTracks.find(x=>x.code===track.code)?.price} EGP` : t.priceAdmin}</small>
                </article>;
              })}
            </div>
            <div className="draft-note"><CircleHelp size={18}/><span>{t.draftNotice}</span></div>
          </section>

          <section className="journey-section" id="journey">
            <div className="section-heading"><div><span className="kicker">YOUR NEXT CHAPTER</span><h2>{t.processTitle}</h2><p>{t.processText}</p></div></div>
            <div className="steps">
              {[[ "01", t.step1, t.step1d ], ["02", t.step2, t.step2d], ["03", t.step3, t.step3d]].map(([n, title, desc]) =>
                <div className="step" key={n}><span>{n}</span><h3>{title}</h3><p>{desc}</p></div>
              )}
            </div>
            <div className="admission-callout"><LockKeyhole size={23}/><div><strong>{t.noteTitle}</strong><p>{t.noteText}</p></div></div>
          </section>
          <section className="about-strip" id="about"><div className="about-symbol"><GraduationCap size={28}/></div><div><span className="kicker">CAPTAIN HALIM ACADEMY</span><h2>Knowledge. Practice. Professionalism.</h2><p>{t.footer}</p></div></section>
          <CertificateVerify lang={lang}/>
        </main>
      </> : <main className="portal-page">
        <div className="portal-head"><div><span className="kicker">{t.dashboard}</span><h1>{t.dashboard}</h1><p>{sessionEmail ? (rtl ? "تم تحديد صلاحيات البوابة من حسابك المعتمد." : "Portal access is determined by your verified account role.") : t.demoText}</p></div><span className="preview-pill">{sessionEmail || t.demo}</span></div>
        {!sessionEmail && <div className="locked-panel"><LockKeyhole size={25}/><strong>{rtl ? "سجّل الدخول لفتح بوابتك" : "Sign in to access your portal"}</strong><p>{rtl ? "لا يمكن اختيار دور أو معاينة صلاحيات غير مرتبطة بحساب معتمد." : "You cannot select or preview a role without an authenticated account."}</p><button className="btn btn-gold" onClick={() => {setAuthMode("login");setAuthOpen(true)}}>{t.login}</button></div>}
        {sessionEmail && !role && <div className="locked-panel"><LockKeyhole size={25}/><strong>{rtl ? "جارٍ تحميل صلاحيات الحساب" : "Loading account permissions"}</strong></div>}
        <div className="portal-layout">
          {sessionEmail && role && <aside className="portal-sidebar">
            <div className="sidebar-brand"><span className="brand-mark"><Scissors size={19}/></span><strong>CAPTAIN HALIM</strong></div>
            <span className="sidebar-bottom"><ShieldCheck size={17}/>{role.toUpperCase()} · {rtl ? "مساحة آمنة" : "Secure workspace"}</span>
            <button className="side-link" onClick={async()=>{await supabase?.auth.signOut();setPage("home")}}>{rtl ? "تسجيل الخروج" : "Sign out"}</button>
          </aside>}
          <section className="portal-main">
            {sessionEmail && role && <><div className="welcome-card"><div><span className="kicker">{role.toUpperCase()} PORTAL</span><h2>{role==="student"?t.studentWelcome:role==="trainer"?t.trainerWelcome:t.adminWelcome}</h2><p>{role==="student"?t.studentDesc:role==="trainer"?t.trainerDesc:t.adminDesc}</p></div><div className="welcome-icon">{role==="student"?<GraduationCap/>:role==="trainer"?<Users/>:<ShieldCheck/>}</div></div>
            {role==="admin" ? <AdminConsole lang={lang}/> : null}
            {role==="trainer" ? <TrainerPortal lang={lang}/> : null}
            {role==="student" ? <StudentPortal lang={lang} initialTrack={applyTrack}/> : null}

</>}
          </section>
        </div>
      </main>}

      {authOpen && <AuthModal lang={lang} initialMode={authMode} onClose={() => setAuthOpen(false)} onAuthenticated={() => {setAuthOpen(false);setPage("portal")}} />}
      <footer className="footer"><div className="footer-inner"><div className="footer-brand"><strong>CAPTAIN HALIM ACADEMY</strong><span>{t.brandSub}</span></div><p>{t.footer}</p><span>© 2026 CAPTAIN HALIM ACADEMY</span></div></footer>
    </div>
  );
}
