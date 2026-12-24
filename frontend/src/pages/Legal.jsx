import { Link } from 'react-router-dom';
import { ArrowLeft } from 'lucide-react';
import { Logo } from '../components/ui/Logo';

// Operator details are configuration, not code: set them per deployment.
const COMPANY = import.meta.env.VITE_COMPANY_NAME || 'PharmaTrack Pro';
const EMAIL = import.meta.env.VITE_CONTACT_EMAIL || '';
const UPDATED = '24 December 2026';

function Contact() {
  return EMAIL
    ? <a className="font-medium text-primary hover:underline" href={`mailto:${EMAIL}`}>{EMAIL}</a>
    : <span>the contact details given with your subscription</span>;
}

function Section({ title, children }) {
  return (
    <section className="mt-8">
      <h2 className="display text-[22px] text-ink">{title}</h2>
      <div className="mt-2 space-y-3 text-[15px] leading-relaxed text-ink-2">{children}</div>
    </section>
  );
}

function Privacy() {
  return (
    <>
      <Section title="What we store">
        <p><strong className="text-ink">Your account:</strong> name, email address and (optionally) mobile number.</p>
        <p><strong className="text-ink">Your pharmacy’s records:</strong> products, batches, suppliers, purchases, bills, returns, stock movements and the audit log that you and your staff create.</p>
        <p><strong className="text-ink">Patient details on bills:</strong> the patient’s name and mobile, and the prescribing doctor for Schedule H, H1 and X medicines, when your staff enter them. You decide what is entered; for prescription medicines the prescriber must be recorded.</p>
      </Section>
      <Section title="How it is protected">
        <p>Each pharmacy is a separate tenant. Access is enforced inside the database with Row Level Security, so one pharmacy can never read another’s records, and staff only see what their role allows. Data travels over HTTPS and is stored with our database provider (Supabase, on PostgreSQL).</p>
        <p>Stock and money changes are written to an append-only ledger and audit log, so every change can be traced to the person who made it.</p>
      </Section>
      <Section title="The AI assistant">
        <p>The assistant is optional. When you use it, your question and the read-only figures needed to answer it are sent from our server to the AI provider we have configured (for example Google Gemini). On free tiers the provider may use what is sent to improve its services. Customer names and phone numbers are removed first, the assistant cannot change any record, and we store only usage counts — not the text of your questions.</p>
      </Section>
      <Section title="Cookies and tracking">
        <p>We use your browser’s storage only to keep you signed in and to remember preferences such as the light or dark theme. There are no advertising or third-party tracking cookies.</p>
      </Section>
      <Section title="Your choices">
        <p>Inventory and reports can be exported as CSV at any time. To correct or delete your account or your pharmacy’s data, contact <Contact />. We do not sell personal data.</p>
      </Section>
    </>
  );
}

function Terms() {
  return (
    <>
      <Section title="The service">
        <p>{COMPANY} provides PharmaTrack Pro, software for running a pharmacy: billing, inventory, purchases, alerts and reports. By creating an account you agree to these terms on behalf of yourself and your pharmacy.</p>
      </Section>
      <Section title="Your responsibilities">
        <p>You are responsible for the accuracy of the products, prices, batches and patient details you enter; for complying with the Drugs and Cosmetics Act and Rules, GST law and any other law that applies to your pharmacy; and for the actions of staff you invite. Keep your password private.</p>
        <p>PharmaTrack Pro helps you record and check — for example by blocking expired stock and requiring prescriber details — but it does not give medical advice and does not replace a pharmacist’s professional judgement.</p>
      </Section>
      <Section title="Your data">
        <p>Your pharmacy’s records belong to you. We process them only to provide the service, as described in the <Link to="/privacy" className="font-medium text-primary hover:underline">Privacy Policy</Link>.</p>
      </Section>
      <Section title="Availability and changes">
        <p>We work to keep the service available and your data safe, but we cannot promise it will be uninterrupted or error-free. We may improve or change features; for material changes to these terms we will notify account owners in advance.</p>
      </Section>
      <Section title="Fees">
        <p>Plans, prices and billing terms are those agreed with you when you subscribe. We may suspend accounts that are unpaid or that misuse the service, after notice where practical.</p>
      </Section>
      <Section title="Liability">
        <p>To the extent permitted by law, our total liability for any claim is limited to the fees you paid for the service in the twelve months before the claim. We are not liable for indirect or consequential losses.</p>
      </Section>
      <Section title="Contact">
        <p>Questions about these terms: <Contact />.</p>
      </Section>
    </>
  );
}

/** Public legal pages: /terms and /privacy. */
export default function Legal({ kind }) {
  const privacy = kind === 'privacy';
  return (
    <div className="min-h-screen bg-bg">
      <header className="border-b border-line bg-surface/70">
        <div className="mx-auto flex h-16 max-w-3xl items-center justify-between px-4 sm:px-6">
          <Link to="/" className="rounded-lg" aria-label="PharmaTrack Pro home"><Logo size={28} /></Link>
          <Link to="/" className="inline-flex items-center gap-1 text-sm font-medium text-ink-3 hover:text-ink"><ArrowLeft size={14} aria-hidden /> Home</Link>
        </div>
      </header>
      <main className="mx-auto max-w-3xl px-4 pb-20 pt-10 sm:px-6">
        <div className="eyebrow">Last updated {UPDATED}</div>
        <h1 className="display mt-2 text-[40px] leading-tight text-ink">{privacy ? 'Privacy Policy' : 'Terms of Service'}</h1>
        <p className="mt-3 text-[15px] text-ink-3">{privacy
            ? 'What data PharmaTrack Pro keeps, how it is protected, and the choices you have.'
            : `The agreement for using PharmaTrack Pro${COMPANY !== 'PharmaTrack Pro' ? `, provided by ${COMPANY}` : ''}.`}</p>
        {privacy ? <Privacy /> : <Terms />}
        <p className="mt-12 border-t border-line pt-6 text-sm text-ink-3">
          See also: {privacy
            ? <Link to="/terms" className="font-medium text-primary hover:underline">Terms of Service</Link>
            : <Link to="/privacy" className="font-medium text-primary hover:underline">Privacy Policy</Link>}
        </p>
      </main>
    </div>
  );
}
