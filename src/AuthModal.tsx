import { useState, type FormEvent } from "react";
import { supabase, isSupabaseConfigured } from "./lib/supabase";
import { X, Lock, UserRound, Phone, LoaderCircle, GraduationCap, BookOpen, Scissors } from "lucide-react";

type Props = { lang: "ar"|"en"; onClose: () => void; onAuthenticated: () => void; initialMode?: "login"|"signup"|"reset"|"recovery" };
type Mode = "login"|"signup"|"verify"|"reset"|"recovery";
const normalizePhone=(value:string)=>{const raw=value.replace(/[\s()-]/g,"");if(/^01[0125]\d{8}$/.test(raw))return `+20${raw.slice(1)}`;if(/^20[1][0125]\d{8}$/.test(raw))return `+${raw}`;return raw.startsWith("+")?raw:raw};
export default function AuthModal({lang,onClose,onAuthenticated,initialMode="login"}:Props) {
  const ar = lang === "ar";
  const [mode,setMode] = useState<Mode>(initialMode);
  const [name,setName] = useState("");
  const [phone,setPhone] = useState("");
  const [password,setPassword] = useState("");
  const [otp,setOtp] = useState("");
  const [accountType,setAccountType] = useState<"student"|"trainer">("student");
  const [otpPurpose,setOtpPurpose] = useState<"signup"|"login">("signup");
  const [resetAfterOtp,setResetAfterOtp] = useState(false);
  const [trainerType,setTrainerType] = useState<"theory"|"practical">("theory");
  const [experience,setExperience] = useState("0");
  const [qualifications,setQualifications] = useState("");
  const [message,setMessage] = useState("");
  const [busy,setBusy] = useState(false);

  async function submit(e: FormEvent) {
    e.preventDefault(); setMessage("");
    if (!isSupabaseConfigured || !supabase) { setMessage(ar ? "النظام يحتاج إلى ربط Supabase وتفعيل تسجيل الدخول برقم الهاتف والرسائل النصية." : "Connect Supabase and enable phone authentication with SMS first."); return; }
    setBusy(true);
    try {
      if (mode === "signup") {
        const cleanPhone = normalizePhone(phone);
        if (!/^\+[1-9]\d{7,14}$/.test(cleanPhone)) throw new Error(ar ? "اكتب رقم هاتف مصري صحيح مثل 010xxxxxxxx أو +2010xxxxxxxx" : "Enter an Egyptian mobile number or international format, e.g. 010xxxxxxxx or +2010xxxxxxxx");
        const { error } = await supabase.auth.signUp({ phone:cleanPhone, password, options:{ data:{ full_name_ar:name.trim(), full_name_en:name.trim(), phone:cleanPhone, requested_account_type:accountType, requested_trainer_type:trainerType, experience_years:Number(experience), qualifications_ar:qualifications.trim() } } });
        if(error) throw error;
        setOtpPurpose("signup");setMode("verify");
        setMessage(ar?"أرسلنا رمز تحقق برسالة SMS. أدخله لتفعيل الحساب.":"We sent an SMS verification code. Enter it to activate your account.");
      } else if (mode === "verify") {
        const cleanPhone = normalizePhone(phone);
        const { data, error } = await supabase.auth.verifyOtp({ phone:cleanPhone, token:otp.trim(), type:"sms" });
        if(error) throw error;
        if(data.user && otpPurpose === "signup" && accountType === "trainer"){
          const {error:appError}=await supabase.from("trainer_applications").upsert({user_id:data.user.id,trainer_type:trainerType,experience_years:Number(experience),qualifications_ar:qualifications.trim(),message_ar:"طلب انضمام كمدرب جديد"},{onConflict:"user_id"});
          if(appError) throw appError;
          setMessage(ar?"تم تفعيل الحساب وإرسال طلب المدرب للإدارة للمراجعة. لن تفتح بوابة المدرب قبل الموافقة.":"Account verified. Your trainer application is pending administrator approval.");
        } else if(data.user && otpPurpose === "signup") {
          const {error:appError}=await supabase.from("student_applications").upsert({user_id:data.user.id,status:"pending"},{onConflict:"user_id"});
          if(appError) throw appError;
          setMessage(ar?"تم تفعيل الحساب وإرسال طلب تسجيل الطالب للإدارة. ستتمكن من طلب المسار بعد الموافقة.":"Account verified. Your student registration is pending administrator approval.");
        }
        if(otpPurpose === "login" && resetAfterOtp){setMode("recovery");setMessage(ar?"تم التحقق. أدخل كلمة المرور الجديدة الآن.":"Verified. Enter your new password now.");}
        else onAuthenticated();
      } else if (mode === "reset") {
        const cleanPhone = normalizePhone(phone);
        const {error}=await supabase.auth.signInWithOtp({phone:cleanPhone,options:{shouldCreateUser:false}});
        if(error) throw error;
        setOtpPurpose("login");setResetAfterOtp(true);setMode("verify");setMessage(ar?"أرسلنا رمز دخول للهاتف. بعد الدخول يمكنك تغيير كلمة المرور من إعدادات الحساب.":"A sign-in code was sent. Sign in, then change your password in account settings.");
      } else if (mode === "recovery") {
        const { error } = await supabase.auth.updateUser({ password }); if(error) throw error;
        setMessage(ar ? "تم تحديث كلمة المرور." : "Password updated successfully."); onAuthenticated();
      } else {
        const cleanPhone = normalizePhone(phone);
        const { error } = await supabase.auth.signInWithPassword({ phone:cleanPhone, password }); if(error) throw error;
        onAuthenticated();
      }
    } catch (err) { setMessage(err instanceof Error ? err.message : (ar ? "حدث خطأ غير متوقع." : "An unexpected error occurred.")); }
    finally { setBusy(false); }
  }

  return <div className="modal-backdrop" onMouseDown={e=>{if(e.target===e.currentTarget)onClose()}}>
    <section className="auth-modal" role="dialog" aria-modal="true">
      <button className="modal-close" onClick={onClose} aria-label={ar?"إغلاق":"Close"}><X size={18}/></button>
      <span className="kicker">CAPTAIN HALIM ACADEMY</span>
      <h2>{mode==="login"?(ar?"دخول برقم الهاتف":"Phone sign in"):mode==="signup"?(ar?"إنشاء حساب جديد":"Create account"):mode==="verify"?(ar?"تأكيد رقم الهاتف":"Verify phone number"):mode==="reset"?(ar?"استعادة الدخول":"Recover access"):(ar?"تعيين كلمة مرور جديدة":"Set a new password")}</h2>
      <p>{mode==="verify"?(ar?"أدخل رمز SMS المرسل إلى رقمك. لا تشارك الرمز مع أي شخص.":"Enter the SMS code sent to your phone. Never share the code."):mode==="signup"?(ar?"سجّل باسمك ورقم هاتفك. طلب المدرب يظل قيد مراجعة الإدارة.":"Register with your name and phone. Trainer access requires administrator approval."):(ar?"الدخول آمن بكلمة مرور الحساب، والصلاحيات تحددها الإدارة من قاعدة البيانات.":"Sign in with your account password. Roles are controlled by the database administrator.")}</p>
      <form onSubmit={submit}>
        {mode==="signup"&&<>
          <label><span><UserRound size={15}/>{ar?"الاسم الكامل":"Full name"}</span><input required minLength={3} value={name} onChange={e=>setName(e.target.value)}/></label>
          <label><span><GraduationCap size={15}/>{ar?"نوع الحساب":"Account type"}</span><select value={accountType} onChange={e=>setAccountType(e.target.value as "student"|"trainer")}><option value="student">{ar?"طالب":"Student"}</option><option value="trainer">{ar?"مدرب – طلب انضمام":"Trainer – apply to join"}</option></select></label>
          {accountType==="trainer"&&<>
            <label><span><BookOpen size={15}/>{ar?"تخصص التدريب":"Trainer specialisation"}</span><select value={trainerType} onChange={e=>setTrainerType(e.target.value as "theory"|"practical")}><option value="theory">{ar?"مدرب نظري":"Theory trainer"}</option><option value="practical">{ar?"مدرب عملي":"Practical trainer"}</option></select></label>
            <label><span>{ar?"سنوات الخبرة":"Years of experience"}</span><input type="number" min="0" max="60" value={experience} onChange={e=>setExperience(e.target.value)}/></label>
            <label><span>{ar?"المؤهلات والخبرات":"Qualifications and experience"}</span><textarea rows={3} value={qualifications} onChange={e=>setQualifications(e.target.value)}/></label>
          </>}
        </>}
        {mode!=="recovery"&&mode!=="verify"&&<label><span><Phone size={15}/>{ar?"رقم الهاتف":"Phone number"}</span><input required type="tel" autoComplete="tel" placeholder="010xxxxxxxx أو +2010xxxxxxxx" value={phone} onChange={e=>setPhone(e.target.value)}/></label>}
        {mode==="verify"&&<><label><span><Phone size={15}/>{ar?"رقم الهاتف":"Phone"}</span><input required type="tel" value={phone} onChange={e=>setPhone(e.target.value)}/></label><label><span>{ar?"رمز التحقق":"Verification code"}</span><input required inputMode="numeric" autoComplete="one-time-code" value={otp} onChange={e=>setOtp(e.target.value)}/></label></>}
        {mode!=="verify"&&mode!=="reset"&&<label><span><Lock size={15}/>{mode==="recovery"?(ar?"كلمة المرور الجديدة":"New password"):(ar?"كلمة المرور":"Password")}</span><input required minLength={8} type="password" autoComplete={mode==="login"?"current-password":"new-password"} value={password} onChange={e=>setPassword(e.target.value)}/></label>}
        <button className="btn btn-gold auth-submit" disabled={busy}>{busy?<LoaderCircle className="spin" size={17}/>:null}{mode==="login"?(ar?"دخول":"Sign in"):mode==="signup"?(ar?"إرسال رمز التحقق":"Send verification code"):mode==="verify"?(ar?"تأكيد وتفعيل الحساب":"Verify and activate"):mode==="reset"?(ar?"إرسال رمز الدخول":"Send sign-in code"):(ar?"حفظ كلمة المرور":"Update password")}</button>
      </form>
      {message&&<div className="auth-message" role="status">{message}</div>}
      {mode==="login"&&<button className="auth-toggle" onClick={()=>{setMode("reset");setMessage("")}}>{ar?"نسيت كلمة المرور؟":"Forgot password?"}</button>}
      {(mode==="login"||mode==="signup")&&<button className="auth-toggle" onClick={()=>{setMode(mode==="signup"?"login":"signup");setMessage("")}}>{mode==="signup"?(ar?"العودة إلى الدخول":"Back to sign in"):(ar?"مستخدم جديد؟ أنشئ حسابًا":"New user? Create an account")}</button>}
      {mode==="verify"&&<button className="auth-toggle" onClick={()=>{setMode("signup");setMessage("")}}>{ar?"العودة لبيانات التسجيل":"Back to registration"}</button>}
    </section>
  </div>;
}
