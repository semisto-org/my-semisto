import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import { useEncodeFees, useExperienceFees, useRemoveFees, type ExperienceExpenses } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { NotFound } from "../NotFound";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import "../../styles/herbarium.css";

// Les frais du formateur pour une session, d'après l'écran My Semisto
// (my_semisto/experience/expenses) : ses frais encodés (un frais se retire tant
// que la comptabilité ne l'a pas traité), les frais prévus de sa proposition,
// et le formulaire pour en encoder un avec son justificatif.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const fieldClass = `mt-1.5 block min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm text-encre ${focus}`;
const buttonClass = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;

// La borne de la v1 (`ExperienceController#create_expense`) : une image ou un PDF de 15 Mo au plus.
const MAX_RECEIPT = 15 * 1024 * 1024;
const validReceipt = (f: File) => f.size <= MAX_RECEIPT && (f.type.startsWith("image/") || f.type === "application/pdf");

const SENTENCES = {
  planned_cost: "Dis à quel frais prévu il correspond, ou choisis « Un frais non prévu ».",
  amount: "Indique le montant payé.",
  document: "Joins le justificatif (photo ou PDF).",
  document_invalid: "Le justificatif doit être une image ou un PDF de 15 Mo au plus.",
};

function refusalOf(err: unknown, fallback: string) {
  const e = err instanceof ApiError ? (err.details.error as { message?: unknown; fields?: unknown } | undefined) : undefined;
  return {
    texte: typeof e?.message === "string" ? e.message : fallback,
    champs: Array.isArray(e?.fields) ? (e.fields as string[]) : [],
  };
}

export function ExperienceExpensesPage() {
  const { id } = useParams();
  const query = useExperienceFees(id);
  const title = useRef<HTMLHeadingElement>(null);
  const f = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  const [announcement, announce] = useAnnouncer();
  useFocusToArrival(f ? `frais-${id}` : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (refusal?.status === 404 && refusal.code !== "no_member" && !f) return <NotFound />;

  const sessionTo = f ? f.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const back = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: f?.back.label ?? "Session", to: sessionTo },
        { libelle: "Frais" },
      ]}
    />
  );

  if (!f)
    return (
      <div className="hb-page mx-auto flex max-w-5xl flex-col gap-4 pb-10">
        {back}
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Frais
        </h1>
        {refusal?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refusal?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${cardClass}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="tes frais" query={query} testId="experience-frais-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des frais…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-5xl flex-col gap-5 pb-10" data-testid="experience-frais">
      {back}
      <header>
        <h1 ref={title} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          {f.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{f.subtitle}</p>
      </header>
      <div className="grid items-start gap-5 lg:grid-cols-[1fr_22rem]">
        <MyFees f={f} announce={announce} />
        <Encoder f={f} announce={announce} />
      </div>
      <p role="status" className="sr-only" data-testid="experience-frais-annonce">
        {announcement}
      </p>
    </div>
  );
}

function MyFees({ f, announce }: { f: ExperienceExpenses; announce: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const buttons = useRef(new Map<number, HTMLButtonElement>());
  const [open, setOpen] = useState<number | null>(null);
  const [error, setError, nError] = useAlertText();
  const remove = useRemoveFees(id);

  const confirm = async (expenseId: number) => {
    if (remove.isPending) return;
    setError(null);
    try {
      const r = await remove.mutateAsync(expenseId);
      setOpen(null);
      announce(r.notice);
      title.current?.focus();
    } catch (err) {
      setOpen(null);
      setError(refusalOf(err, "Le frais n'est pas retiré : réessaie dans un instant.").texte);
      buttons.current.get(expenseId)?.focus();
    }
  };

  return (
    <section className={`${cardClass} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-mes-frais">
      <div className="flex flex-wrap items-baseline justify-between gap-2">
        <h2 ref={title} id={`${uid}-titre`} tabIndex={-1} className={`m-0 text-xl focus:outline-none ${serif}`}>
          {f.mine_title}
        </h2>
        <p className="m-0 text-sm text-texte-discret" data-testid="experience-frais-total">
          {f.total}
        </p>
      </div>
      {error && (
        <p key={nError} role="alert" className="m-0 mt-3 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}
      {f.items.length > 0 ? (
        <ul className="m-0 mt-4 list-none divide-y divide-encre/7 p-0 text-sm">
          {f.items.map((e) => (
            <li key={e.id} className="flex flex-col gap-2 py-3" data-testid="experience-frais-ligne">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0">
                  <p className="m-0 font-medium text-encre [overflow-wrap:anywhere]">
                    {e.name}
                    {e.unplanned && (
                      <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-[#B01A19]" data-testid="experience-frais-non-prevu">
                        {e.unplanned}
                      </span>
                    )}
                  </p>
                  <p className="m-0 mt-0.5 text-xs text-texte-discret [overflow-wrap:anywhere]">{e.meta}</p>
                </div>
                <div className="flex items-center gap-3">
                  <span className="font-semibold text-encre">{e.amount}</span>
                  {e.can_destroy && (
                    <button
                      ref={(b) => {
                        if (b) buttons.current.set(e.id, b);
                        else buttons.current.delete(e.id);
                      }}
                      type="button"
                      aria-expanded={open === e.id}
                      aria-label={`${f.destroy_label} « ${e.name} »`}
                      onClick={() => setOpen(open === e.id ? null : e.id)}
                      className={`inline-flex min-h-11 items-center rounded-lg px-2 text-xs font-semibold text-encre-douce hover:text-[#B01A19] ${focus}`}
                    >
                      {f.destroy_label}
                    </button>
                  )}
                </div>
              </div>
              {open === e.id && (
                <ConfirmationOnline
                  texte={f.destroy_confirm}
                  libelle={f.destroy_label}
                  danger
                  envoi={remove.isPending}
                  namedByQuestion
                  onConfirm={() => void confirm(e.id)}
                  onCancel={() => {
                    setOpen(null);
                    buttons.current.get(e.id)?.focus();
                  }}
                  testId="experience-frais-confirmation"
                />
              )}
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 mt-4 text-sm text-texte-discret">{f.none}</p>
      )}
      {f.planned.length > 0 && (
        <>
          <h3 className="m-0 mt-6 text-xs font-semibold uppercase tracking-[0.13em] text-texte-discret">{f.planned_title}</h3>
          <ul className="m-0 mt-2 list-none space-y-1 p-0 text-sm text-encre-douce">
            {f.planned.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
        </>
      )}
      <p className="m-0 mt-4 text-xs text-texte-discret">{f.cap_hint}</p>
    </section>
  );
}

function Encoder({ f, announce }: { f: ExperienceExpenses; announce: (t: string) => void }) {
  const { id } = useParams();
  const uid = useId();
  const form = f.form;
  const empty = { planned_cost: "", name: "", supplier: "", invoice_date: form.date_default, amount: "" };
  const [v, setV] = useState(empty);
  const [file, setFile] = useState<File | null>(null);
  const [fileSending, setFileSending] = useState(false);
  const [invalid, setInvalid] = useState<string[]>([]);
  const [error, setError, nError] = useAlertText();
  const fields = {
    planned_cost: useRef<HTMLSelectElement>(null),
    amount: useRef<HTMLInputElement>(null),
    invoice_date: useRef<HTMLInputElement>(null),
    document: useRef<HTMLInputElement>(null),
  };
  const sendButton = useRef<HTMLButtonElement>(null);
  const encoder = useEncodeFees(id);
  const busy = fileSending || encoder.isPending;

  const refuse = (text: string, names: string[]) => {
    setInvalid(names);
    setError(text);
    const first = (["planned_cost", "invoice_date", "amount", "document"] as const).find((n) => names.includes(n));
    (first ? fields[first] : sendButton).current?.focus();
  };

  const send = async (ev: FormEvent) => {
    ev.preventDefault();
    if (busy) return;
    const refusal: [string, string][] = [];
    if (!v.planned_cost) refusal.push(["planned_cost", SENTENCES.planned_cost]);
    if (!v.amount.trim()) refusal.push(["amount", SENTENCES.amount]);
    if (!file) refusal.push(["document", SENTENCES.document]);
    else if (!validReceipt(file)) refusal.push(["document", SENTENCES.document_invalid]);
    if (refusal.length)
      return refuse(
        refusal.map(([, t]) => t).join(" "),
        refusal.map(([n]) => n),
      );

    setInvalid([]);
    setError(null);
    try {
      setFileSending(true);
      const document = await sendFile(file!, { hubId: null, usage: "expense_receipt" });
      setFileSending(false);
      const r = await encoder.mutateAsync({ ...v, amount: v.amount.trim(), document });
      setV(empty);
      setFile(null);
      if (fields.document.current) fields.document.current.value = "";
      announce(r.notice);
      sendButton.current?.focus();
    } catch (err) {
      setFileSending(false);
      const { texte: text, champs: names } = refusalOf(err, "Le frais n'est pas encodé : réessaie dans un instant.");
      refuse(text, names);
    }
  };

  const described = (name: string) => (invalid.includes(name) && error ? `${uid}-erreur` : undefined);
  const update = (name: keyof typeof empty) => (e: { target: { value: string } }) => setV((before) => ({ ...before, [name]: e.target.value }));
  const label = "text-sm font-medium text-encre-douce";

  return (
    <section className={`${cardClass} p-6`} aria-labelledby={`${uid}-titre`} data-testid="experience-encoder-frais">
      <h2 id={`${uid}-titre`} className={`m-0 text-xl ${serif}`}>
        {form.title}
      </h2>
      <form className="mt-4 flex flex-col gap-3" onSubmit={send} noValidate>
        <div>
          <label htmlFor={`${uid}-prevu`} className={label}>
            {form.planned_label} <span aria-hidden="true">*</span>
          </label>
          <select
            ref={fields.planned_cost}
            id={`${uid}-prevu`}
            value={v.planned_cost}
            onChange={update("planned_cost")}
            required
            aria-invalid={invalid.includes("planned_cost") || undefined}
            aria-describedby={described("planned_cost")}
            className={fieldClass}
          >
            <option value="">{form.choose}</option>
            {form.options.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </div>
        <div>
          <label htmlFor={`${uid}-libelle`} className={label}>
            {form.name_label}
          </label>
          <input
            id={`${uid}-libelle`}
            value={v.name}
            onChange={update("name")}
            maxLength={120}
            placeholder={form.name_placeholder}
            aria-invalid={invalid.includes("name") || undefined}
            className={fieldClass}
          />
        </div>
        <div>
          <label htmlFor={`${uid}-fournisseur`} className={label}>
            {form.supplier_label}
          </label>
          <input id={`${uid}-fournisseur`} value={v.supplier} onChange={update("supplier")} maxLength={120} className={fieldClass} />
        </div>
        <div className="grid grid-cols-1 gap-3">
          <div>
            <label htmlFor={`${uid}-date`} className={label}>
              {form.date_label}
            </label>
            <input
              ref={fields.invoice_date}
              id={`${uid}-date`}
              type="date"
              value={v.invoice_date}
              onChange={update("invoice_date")}
              aria-invalid={invalid.includes("invoice_date") || undefined}
              aria-describedby={described("invoice_date")}
              className={fieldClass}
            />
          </div>
          <div>
            <label htmlFor={`${uid}-montant`} className={label}>
              {form.amount_label} <span aria-hidden="true">*</span>
            </label>
            <input
              ref={fields.amount}
              id={`${uid}-montant`}
              value={v.amount}
              onChange={update("amount")}
              inputMode="decimal"
              placeholder="0,00"
              required
              aria-invalid={invalid.includes("amount") || undefined}
              aria-describedby={described("amount")}
              className={fieldClass}
            />
          </div>
        </div>
        <div>
          <label htmlFor={`${uid}-justificatif`} className={label}>
            {form.document_label} <span aria-hidden="true">*</span>
          </label>
          <input
            ref={fields.document}
            id={`${uid}-justificatif`}
            type="file"
            accept="image/*,application/pdf"
            required
            onChange={(e) => setFile(e.target.files?.[0] ?? null)}
            aria-invalid={invalid.includes("document") || undefined}
            aria-describedby={described("document")}
            className={`mt-1.5 block min-h-11 w-full rounded-lg text-sm text-encre-douce file:mr-3 file:min-h-11 file:cursor-pointer file:rounded-lg file:border-0 file:bg-tuile-lavande file:px-4 file:font-semibold file:text-encre-douce ${focus}`}
          />
        </div>
        <p className="m-0 text-xs text-texte-discret">{form.unplanned_hint}</p>
        {error && (
          <p key={nError} id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-semibold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button ref={sendButton} type="submit" aria-disabled={busy || undefined} className={buttonClass}>
            {form.submit_label}
          </button>
          <span role="status" className="text-sm text-texte-discret" data-testid="experience-frais-envoi">
            {fileSending ? "Envoi du justificatif…" : ""}
          </span>
        </div>
      </form>
    </section>
  );
}
