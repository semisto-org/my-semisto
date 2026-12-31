import { useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useCancelPaymentLink,
  useCreatePayment,
  useRefundPayment,
  useRegistration,
  useResendConfirmation,
  useSendPaymentLink,
  useUpdateContact,
  useUpdateRegistration,
  type Registration as RecordView,
  type PendingStripe,
  type RegistrationPayment,
} from "../../api/academyRegistration";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { DocumentEditor } from "../messaging/RichEditor";
import { sanitize } from "../messaging/rich";
import { useFocusAfter, useRefusal } from "../hub/SettingsLayout";
import { button as buttonClass, card as cardClass, focus } from "./AcademyLayout";
import { AppLink, euros } from "./SessionHeader";
import { SessionThread } from "./Attendances";
import { editableNotes } from "./TypePage";
import { Breadcrumb } from "../meetings/Common";

// La fiche d'une inscription, d'après l'écran v1 `participants#edit` : les
// coordonnées du contact (celles du CRM), l'inscription (statut, tarif,
// covoiturage et départ, consentement photo, note interne), les paiements et
// leur remboursement, le lien de paiement du solde, les e-mails reçus avec le
// renvoi de la confirmation, et les réponses au formulaire, en lecture.

const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const sectionTitleClass = "m-0 text-lg font-extrabold text-encre outline-none";
const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:opacity-60`;
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre aria-disabled:opacity-60`;

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso));
const moment = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

function codeOf(e: unknown) {
  return e instanceof ApiError ? e.code : null;
}

function detailOf(e: unknown): Record<string, unknown> {
  return e instanceof ApiError ? ((e.details as { error?: Record<string, unknown> }).error ?? {}) : {};
}

// Le refus commun à tous les gestes de la fiche, sinon le repli du geste.
// `outil` : dans l'outil d'un projet on parle de la liste, pas de la session.
const IMPERSONATION_REFUSAL = "En prise d'identité, tu regardes les paiements sans pouvoir encaisser, rembourser, envoyer un lien, relancer l'acompte ni poser, envoyer ou retirer l'échéancier au nom de la personne.";
function sharedMessage(e: unknown, fallback: string, tool = false): string {
  const code = codeOf(e);
  if (code === "impersonation_refused") {
    const m = detailOf(e).message;
    return typeof m === "string" && m ? m : IMPERSONATION_REFUSAL;
  }
  if (code === "read_only_project") return `Tu ne fais que lire ${tool ? "cette liste" : "cette session"} : rien ne se modifie d'ici.`;
  if (e instanceof ApiError && e.status === 404) return "Cette inscription est introuvable, ou tu n'y as plus accès.";
  const messages = detailOf(e).messages;
  if (Array.isArray(messages) && messages.length > 0) return messages.join(" ");
  return fallback;
}

// `outil` : la fiche d'une inscription d'un ancien outil Participants posé sur un projet qui n'est pas une session
// (`/projects/:id/participants/:listeId/registrations/:registrationId`). Mêmes cartes, mêmes gestes (ils passent par les
// mêmes points d'API) ; seuls le fil d'Ariane et la lecture de la fiche changent.
export function Registration({ tool: tool = false }: { tool?: boolean }) {
  const params = useParams();
  const { registrationId } = params;
  const id = tool ? params.listId : params.id;
  const record = useRegistration(id, registrationId, tool);
  const notFound = record.error instanceof ApiError && (record.error.status === 404 || record.error.status === 403);
  const page = record.data?.contact.name ?? "Inscription";
  // Le projet vient de la réponse ; l'adresse ne sert que le temps du chargement.
  const projectId = record.data?.tool?.project.id ?? params.id;

  return (
    <div className="flex max-w-[960px] flex-col gap-6">
      {tool ? (
        <Breadcrumb
          steps={[
            { label: record.data?.tool?.project.name ?? "Projet", to: `/projects/${projectId}` },
            { label: record.data?.tool?.title ?? "Participants", to: `/projects/${projectId}/participants/${id}` },
          ]}
          current={page}
        />
      ) : (
        <SessionThread full id={id} name={record.data?.session.name} page={page} />
      )}
      {record.isPending && record.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'inscription…
        </p>
      ) : notFound || !record.data ? (
        record.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'inscription.</p>
            <button type="button" onClick={() => void record.refetch()} className={primaryClass}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette inscription est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <Content record_sheet={record.data} />
      )}
    </div>
  );
}

function Content({ record_sheet: record }: { record_sheet: RecordView }) {
  const [announcement, setAnnouncement] = useState("");
  const written = record.writable;
  return (
    <>
      <header className="flex flex-col gap-1">
        <h1 className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre">{record.contact.name}</h1>
        {record.contact.email && <p className="m-0 break-words text-texte-discret">{record.contact.email}</p>}
        <p className="m-0">
          <Link to={record.session.url.slice(4)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Retour aux inscrit·es
          </Link>
        </p>
      </header>
      <p role="status" className="sr-only" data-testid="fiche-annonce">
        {announcement}
      </p>
      <Coordinates record_sheet={record} written={written} announce={setAnnouncement} />
      <RegistrationDetails record_sheet={record} written={written} announce={setAnnouncement} />
      <Payments record_sheet={record} written={written} announce={setAnnouncement} />
      <PaymentLink record_sheet={record} written={written} announce={setAnnouncement} />
      <Emails record_sheet={record} written={written} announce={setAnnouncement} />
      <Answers record_sheet={record} />
    </>
  );
}

type Section = { record_sheet: RecordView; written: boolean; announce: (text: string) => void };

function Card({ title: title, id, children, testId }: { title: string; id: string; children: ReactNode; testId: string }) {
  return (
    <section aria-labelledby={id} className={`${cardClass} flex flex-col gap-4 p-5 sm:p-6`} data-testid={testId}>
      <h2 id={id} tabIndex={-1} className={sectionTitleClass}>
        {title}
      </h2>
      {children}
    </section>
  );
}

function Field({ id, label: label, children }: { id: string; label: string; children?: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      {children}
    </div>
  );
}

// ── Coordonnées : celles du contact dans le CRM ──────────────────────────────
function Coordinates({ record_sheet: record, written, announce }: Section) {
  const c = record.contact;
  const [v, setV] = useState({ first_name: c.first_name ?? "", last_name: c.last_name ?? "", email: c.email ?? "", phone: c.phone ?? "", region: c.region ?? "" });
  const [duplicate, setDuplicate] = useState(false);
  const refusal = useRefusal("coordonnees-refus");
  const save = useUpdateContact(record.session.id, record.id);
  const update = (k: keyof typeof v) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    refusal.set(null);
    setDuplicate(false);
    announce("");
    save.mutate(v, {
      onSuccess: () => announce("Coordonnées enregistrées."),
      onError: (x) => {
        const twin = detailOf(x).duplicate_contact_id;
        setDuplicate(Boolean(twin));
        refusal.set(sharedMessage(x, "Les coordonnées n'ont pas été enregistrées. Réessaie dans un instant.", !!record.tool), twin ? "coord-email" : null);
      },
    });
  };

  return (
    <Card title="Coordonnées" id="coordonnees-titre" testId="coordonnees">
      <p className="m-0 text-sm text-texte-discret">Ce sont celles du contact dans le CRM : les corriger ici les corrige partout.</p>
      {c.contacts_url && (
        <p className="m-0">
          <Link to={c.contacts_url.slice(4)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Ouvrir dans Contacts
          </Link>
        </p>
      )}
      <form onSubmit={send} className="flex flex-col gap-4" noValidate>
        <fieldset disabled={!written} className="m-0 grid min-w-0 gap-4 border-0 p-0 sm:grid-cols-2">
          <legend className="sr-only">Coordonnées de {c.name}</legend>
          <Field id="coord-first-name" label="Prénom">
            <input id="coord-first-name" className={fieldClass} value={v.first_name} onChange={update("first_name")} autoComplete="off" />
          </Field>
          <Field id="coord-last-name" label="Nom">
            <input id="coord-last-name" className={fieldClass} value={v.last_name} onChange={update("last_name")} autoComplete="off" />
          </Field>
          <Field id="coord-email" label="E-mail">
            <input id="coord-email" type="email" className={fieldClass} value={v.email} onChange={update("email")} autoComplete="off" {...refusal.mark("coord-email")} />
          </Field>
          <Field id="coord-phone" label="Téléphone">
            <input id="coord-phone" type="tel" className={fieldClass} value={v.phone} onChange={update("phone")} autoComplete="off" />
          </Field>
          <Field id="coord-region" label="Région">
            <input id="coord-region" className={fieldClass} value={v.region} onChange={update("region")} autoComplete="off" />
          </Field>
          {c.organisations.length > 0 && (
            <div className="flex min-w-0 flex-col gap-1">
              <span className={labelClass}>Organisation</span>
              <p className="m-0 break-words py-2 text-[15px] text-encre-douce" data-testid="coord-organisation">
                {c.organisations.join(", ")}
              </p>
            </div>
          )}
        </fieldset>
        {refusal.message}
        {duplicate && (
          <p className="m-0 text-sm text-encre-douce" data-testid="coord-doublon">
            {c.can_merge ? (
              <Link to={`/contacts/merge?contact_id=${c.id}`} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Fusionner les deux contacts
              </Link>
            ) : (
              "Demande la fusion des deux fiches à quelqu'un qui a accès à Contacts."
            )}
          </p>
        )}
        {written && (
          <div>
            <button type="submit" aria-disabled={save.isPending || undefined} className={secondaryClass}>
              {save.isPending ? "Enregistrement…" : "Enregistrer les coordonnées"}
            </button>
          </div>
        )}
      </form>
    </Card>
  );
}

// ── L'inscription : statut, tarif, covoiturage, consentement, note ──────────
function RegistrationDetails({ record_sheet: record, written, announce }: Section) {
  const f = record.fields;
  const [v, setV] = useState({
    status: f.status,
    participant_category_id: f.participant_category_id,
    carpooling: f.carpooling,
    departure_postal_code: f.departure_postal_code ?? "",
    departure_city: f.departure_city ?? "",
    departure_country: f.departure_country ?? "",
    photo_consent: f.photo_consent,
  });
  const noteEditable = useMemo(() => editableNotes(f.internal_note_html), [f.internal_note_html]);
  const note = useRef(f.internal_note_html);
  const refusal = useRefusal("inscription-refus");
  const save = useUpdateRegistration(record.session.id, record.id);
  const rates = useMemo(
    () => [{ value: "", label: "Aucun" }, ...record.options.categories.map((c) => ({ value: String(c.id), label: c.label }))],
    [record.options.categories],
  );

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    refusal.set(null);
    announce("");
    save.mutate(
      { ...v, ...(noteEditable ? { internal_note: note.current } : {}) },
      {
        onSuccess: () => announce("Inscription enregistrée."),
        onError: (x) => refusal.set(sharedMessage(x, "L'inscription n'a pas été enregistrée. Réessaie dans un instant.", !!record.tool)),
      },
    );
  };

  return (
    <Card title="Inscription" id="inscription-titre" testId="inscription">
      <form onSubmit={send} className="flex flex-col gap-4" noValidate>
        <fieldset disabled={!written} className="m-0 flex min-w-0 flex-col gap-4 border-0 p-0">
          <legend className="sr-only">Inscription de {record.contact.name}</legend>
          <div className="grid gap-4 sm:grid-cols-2">
            <Field id="reg-status" label="Statut">
              <select id="reg-status" className={fieldClass} value={v.status} onChange={(e) => setV((x) => ({ ...x, status: e.target.value }))}>
                {record.options.statuses.map((s) => (
                  <option key={s.value} value={s.value}>
                    {s.label}
                  </option>
                ))}
              </select>
            </Field>
            <div className="flex min-w-0 flex-col gap-1">
              <span aria-hidden="true" className={labelClass}>
                Tarif
              </span>
              {written ? (
                <SearchableList
                  label="Tarif"
                  options={rates}
                  value={v.participant_category_id ? String(v.participant_category_id) : ""}
                  onChoose={(x) => setV((y) => ({ ...y, participant_category_id: x ? Number(x) : null }))}
                  testId="reg-tarif"
                />
              ) : (
                <p className="m-0 py-2 text-[15px] text-encre-douce">{rates.find((t) => t.value === String(v.participant_category_id ?? ""))?.label}</p>
              )}
            </div>
          </div>

          <fieldset className="m-0 grid min-w-0 gap-4 rounded-xl border border-encre/10 p-4 sm:grid-cols-2">
            <legend className="px-1 text-sm font-bold text-encre">Covoiturage et départ</legend>
            <Field id="reg-carpooling" label="Covoiturage">
              <select id="reg-carpooling" className={fieldClass} value={v.carpooling} onChange={(e) => setV((x) => ({ ...x, carpooling: e.target.value }))}>
                {record.options.carpoolings.map((c) => (
                  <option key={c.value} value={c.value}>
                    {c.label}
                  </option>
                ))}
              </select>
            </Field>
            <Field id="reg-postal" label="Code postal">
              <input id="reg-postal" className={fieldClass} value={v.departure_postal_code} onChange={(e) => setV((x) => ({ ...x, departure_postal_code: e.target.value }))} autoComplete="off" />
            </Field>
            <Field id="reg-city" label="Ville de départ">
              <input id="reg-city" className={fieldClass} value={v.departure_city} onChange={(e) => setV((x) => ({ ...x, departure_city: e.target.value }))} autoComplete="off" />
            </Field>
            <Field id="reg-country" label="Pays">
              <input id="reg-country" className={fieldClass} value={v.departure_country} onChange={(e) => setV((x) => ({ ...x, departure_country: e.target.value }))} autoComplete="off" />
            </Field>
          </fieldset>

          <label className="inline-flex min-h-11 items-center gap-3 text-[15px] text-encre">
            <input
              type="checkbox"
              className={`h-5 w-5 flex-none accent-prune ${focus}`}
              checked={v.photo_consent}
              onChange={(e) => setV((x) => ({ ...x, photo_consent: e.target.checked }))}
            />
            Consent à l'usage de sa photo (RGPD)
          </label>

          <div className="flex min-w-0 flex-col gap-1">
            <span id="reg-note-libelle" className={labelClass}>
              Note interne
            </span>
            {written && noteEditable ? (
              <DocumentEditor id="reg-note" label="Note interne" labelledBy="reg-note-libelle" initial={f.internal_note_html} onChange={(h) => (note.current = h)} />
            ) : (
              <>
                <div
                  role="group"
                  aria-labelledby="reg-note-libelle"
                  className="min-h-11 break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                  dangerouslySetInnerHTML={{ __html: sanitize(f.internal_note_html) }}
                />
                {written && <p className="m-0 text-sm text-texte-discret">Cette note porte une pièce jointe ou une mise en page que l'éditeur ne garde pas : elle reste telle quelle.</p>}
              </>
            )}
          </div>
        </fieldset>
        {refusal.message}
        {written && (
          <div>
            <button type="submit" aria-disabled={save.isPending || undefined} className={primaryClass}>
              {save.isPending ? "Enregistrement…" : "Enregistrer l'inscription"}
            </button>
          </div>
        )}
      </form>
    </Card>
  );
}

// ── Paiements et remboursement (irréversible, confirmé dans la page) ────────
export function refundErrorText(e: unknown, tool = false): string {
  const code = codeOf(e);
  if (code === "amount_changed") return "Le montant de ce paiement a changé depuis l'ouverture de la fiche : relis-le avant de rembourser.";
  if (code === "not_refundable") {
    const m = detailOf(e).message;
    if (typeof m === "string" && m) return m;
  }
  return sharedMessage(e, "Le remboursement n'a pas été fait. Réessaie dans un instant.", tool);
}

function Payments({ record_sheet: record, written, announce }: Section) {
  const [open, setOpen] = useState<number | null>(null);
  const refund = useRefundPayment(record.session.id, record.id);
  const refusal = useRefusal("paiements-refus");
  const focusAfter = useFocusAfter();

  const confirm = (p: RegistrationPayment) => {
    if (refund.isPending) return;
    refusal.set(null);
    announce("");
    refund.mutate(
      { paymentId: p.id, amountCents: p.amount_cents, manual: p.refund === "manual" },
      {
        onSuccess: (r) => {
          setOpen(null);
          announce(r.already_refunded ? `Ce paiement de ${euros(p.amount_cents)} était déjà remboursé.` : `${euros(p.amount_cents)} remboursé.`);
          focusAfter("paiements-titre");
        },
        onError: (x) => {
          setOpen(null);
          refusal.set(refundErrorText(x, !!record.tool));
        },
      },
    );
  };

  return (
    <Card title="Paiements" id="paiements-titre" testId="paiements">
      <p className="m-0 text-[15px] text-encre-douce">
        Payé {euros(record.money.paid_cents)} sur {euros(record.money.expected_cents)}
      </p>
      <PaymentChoice record_sheet={record} />
      {record.payments.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun paiement.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {record.payments.map((p) => {
            const date = p.status === "refunded" && p.refunded_at ? p.refunded_at : p.paid_at;
            const stripe = p.refund === "stripe";
            return (
              <li key={p.id} className="flex flex-col gap-2 py-3" data-testid="payment-row" data-payment-status={p.status}>
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="m-0 min-w-0 text-[15px] text-encre">
                    <span className="font-bold">{euros(p.amount_cents)}</span> · {p.kind_label} · {p.status_label}
                    {date && <span className="text-texte-discret"> · {day(date)}</span>}
                    {p.stripe && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-encre-douce">Stripe</span>}
                  </p>
                  {written && p.refund && open !== p.id && (
                    <button
                      type="button"
                      id={`rembourser-${p.id}`}
                      onClick={() => {
                        refusal.set(null);
                        setOpen(p.id);
                      }}
                      className={secondaryClass}
                    >
                      {stripe ? "Rembourser via Stripe" : "Marquer remboursé"}
                    </button>
                  )}
                </div>
                {open === p.id && (
                  <ConfirmationOnline
                    testId="confirmer-remboursement"
                    danger
                    sending={refund.isPending}
                    label={stripe ? `Rembourser ${euros(p.amount_cents)}` : "Marquer remboursé"}
                    text={
                      stripe
                        ? `Rembourser ${euros(p.amount_cents)} à ${record.contact.name} ? Le remboursement part chez Stripe vers le moyen de paiement d'origine : c'est irréversible.`
                        : `Marquer ce paiement de ${euros(p.amount_cents)} comme remboursé ? Il n'est pas passé par Stripe : le virement de retour se fait depuis la banque.`
                    }
                    onConfirm={() => confirm(p)}
                    onCancel={() => {
                      setOpen(null);
                      focusAfter(`rembourser-${p.id}`);
                    }}
                  />
                )}
              </li>
            );
          })}
        </ul>
      )}
      {refusal.message}
    </Card>
  );
}

// ── Le moyen choisi au formulaire, et où il en est chez Stripe (2026-12-22) ──
// « Virement ou bug ? » ne se lisait nulle part : la fiche le dit en clair.
export function stripeState(method: string | null, stripe: PendingStripe | undefined): { tone: "attente" | "action" | "neutre"; text: string } | null {
  if (!stripe) return null;
  const bankTransfer = (stripe.method ?? method) === "transfer";
  switch (stripe.status) {
    case "awaiting_transfer":
      return { tone: "attente", text: "Virement validé chez Stripe : la personne a reçu l'IBAN et la communication. Le paiement passera à « Payé » tout seul dès que les fonds arrivent (1 à 3 jours ouvrables en général)." };
    case "none":
      return {
        tone: "action",
        text: bankTransfer
          ? "Virement choisi, mais la personne n'est jamais arrivée sur la page Stripe, donc pas d'IBAN reçu. Envoie-lui le lien de paiement ci-dessous."
          : "Le paiement en ligne n'a pas démarré. Envoie-lui le lien de paiement ci-dessous.",
      };
    case "open":
      return { tone: "neutre", text: "La page de paiement Stripe est ouverte mais pas encore validée par la personne." };
    case "expired":
      return {
        tone: "action",
        text: bankTransfer
          ? "La personne a ouvert la page Stripe sans la valider, donc pas d'IBAN reçu. Envoie-lui le lien de paiement ci-dessous."
          : "La page de paiement Stripe a été fermée sans payer. Envoie-lui le lien de paiement ci-dessous.",
      };
    case "complete":
      return { tone: "attente", text: "Paiement validé chez Stripe, en cours de confirmation." };
    default:
      return { tone: "neutre", text: "Stripe ne répond pas : impossible de dire pour l'instant où en est ce paiement." };
  }
}

const TONES = {
  attente: "bg-tuile-ble/60 text-encre",
  action: "bg-tuile-rose/70 text-encre",
  neutre: "bg-tuile-lavande/70 text-encre",
} as const;

function PaymentChoice({ record_sheet: record }: { record_sheet: RecordView }) {
  const choice = record.payment_choice;
  const waiting = record.pending_payment;
  const state = waiting ? stripeState(choice?.method ?? null, waiting.stripe) : null;
  const instructions = waiting?.stripe?.status === "awaiting_transfer" ? waiting.stripe.instructions : null;
  const label = [choice?.method_label, choice?.type_label].filter(Boolean).join(" · ");
  if (!label && !state) return null;
  return (
    <div className="flex flex-col gap-2" data-testid="choix-paiement">
      {label && (
        <p className="m-0 text-[15px] text-encre">
          <span className="text-texte-discret">Choisi au formulaire : </span>
          <span className="font-bold" data-testid="choix-paiement-libelle">{label}</span>
        </p>
      )}
      {state && (
        <div className={`flex flex-col gap-2 rounded-xl px-4 py-3 text-[15px] ${TONES[state.tone]}`} data-testid="etat-stripe" data-condition={waiting?.stripe?.status}>
          <p className="m-0">{state.text}</p>
          {instructions && (instructions.iban || instructions.reference) && (
            <dl className="m-0 grid gap-x-4 gap-y-1 text-sm sm:grid-cols-[auto_1fr]">
              {instructions.iban && (
                <>
                  <dt className="text-texte-discret">IBAN</dt>
                  <dd className="m-0 break-all font-semibold tabular-nums tracking-wide">{instructions.iban.replace(/\s+/g, "").replace(/(.{4})(?=.)/g, "$1 ")}</dd>
                </>
              )}
              {instructions.reference && (
                <>
                  <dt className="text-texte-discret">Communication</dt>
                  <dd className="m-0 break-all font-semibold tabular-nums tracking-wide" data-testid="etat-stripe-reference">{instructions.reference}</dd>
                </>
              )}
            </dl>
          )}
        </div>
      )}
    </div>
  );
}

// Les refus nommés du lien de paiement (créer, annuler), dits en français.
const LINK_REFUSAL: Record<string, string> = {
  pending_payment_exists: "Un lien de paiement est déjà ouvert : envoie-le, ou annule-le avant d'en créer un autre.",
  payment_plan_exists: "Cette inscription a un échéancier : chaque échéance a déjà son lien de paiement.",
  transfer_in_flight: "La personne a déjà lancé un virement par ce lien : les fonds peuvent encore arriver, le lien reste ouvert.",
  stripe_unreachable: "Stripe ne répond pas : le lien n'a pas été annulé. Réessaie dans un instant.",
  not_pending: "Ce lien n'est plus en attente : il a déjà été payé ou annulé.",
  checkout_in_progress: "La personne vient d'ouvrir ce lien pour payer : il n'a pas été annulé. Réessaie dans un instant.",
};
const linkMessage = (x: unknown, defaultValue: string, tool = false) =>
  codeOf(x) === "installment_payment"
    ? `Ce lien porte une échéance : gère-le depuis l'échéancier de ${tool ? "la liste" : "la session"}.`
    : (LINK_REFUSAL[codeOf(x) ?? ""] ?? sharedMessage(x, defaultValue, tool));

// ── Le lien de paiement du solde ─────────────────────────────────────────────
function PaymentLink({ record_sheet: record, written, announce }: Section) {
  const create = useCreatePayment(record.session.id, record.id);
  const send = useSendPaymentLink(record.session.id, record.id);
  const cancelLink = useCancelPaymentLink(record.session.id, record.id);
  const [confirmCancellation, setConfirmCancellation] = useState(false);
  const cancelButton = useRef<HTMLButtonElement>(null);
  const [nFeedback, setNFeedback] = useState(0);
  // Le focus revient au bouton quand la confirmation se replie sans annuler.
  useEffect(() => {
    if (nFeedback > 0) cancelButton.current?.focus();
  }, [nFeedback]);
  // Le lien annulé disparaît avec son bouton : le focus va au titre de la carte.
  const [nCancelled, setNCancelled] = useState(0);
  useEffect(() => {
    if (nCancelled > 0) document.getElementById("lien-titre")?.focus();
  }, [nCancelled]);
  const refusal = useRefusal("lien-refus");
  const pending = record.pending_payment;
  const link = useRef<HTMLInputElement>(null);
  // Le lien créé prend le focus quand il apparaît, après la relecture de la fiche.
  const [aimLink, setAimLink] = useState(false);
  useEffect(() => {
    if (aimLink && link.current) {
      link.current.focus();
      setAimLink(false);
    }
  }, [aimLink, pending?.id]);

  // L'annonce se vide d'abord, puis revient un instant plus tard : copier deux
  // fois de suite poserait sinon le même texte, et le lecteur d'écran se tairait.
  const copy = async () => {
    if (!pending) return;
    announce("");
    let text: string;
    try {
      await navigator.clipboard.writeText(pending.url);
      text = "Lien copié.";
    } catch {
      link.current?.select();
      text = "Le lien est sélectionné : copie-le.";
    }
    window.setTimeout(() => announce(text), 100);
  };

  return (
    <Card title="Lien de paiement" id="lien-titre" testId="lien-paiement">
      {pending ? (
        <>
          <p className="m-0 text-[15px] text-encre-douce">Paiement en attente : {euros(pending.amount_cents)}. Partage ce lien pour un règlement en ligne.</p>
          <div className="flex flex-col gap-2 sm:flex-row sm:items-end">
            <div className="flex min-w-0 flex-1 flex-col gap-1">
              <label htmlFor="lien-url" className={labelClass}>
                Adresse du lien
              </label>
              <input id="lien-url" ref={link} readOnly value={pending.url} className={`${fieldClass} font-mono text-sm`} onFocus={(e) => e.currentTarget.select()} />
            </div>
            <button type="button" onClick={() => void copy()} className={secondaryClass}>
              Copier
            </button>
          </div>
          {written && (
            <div>
              <button
                type="button"
                aria-disabled={send.isPending || undefined}
                onClick={() => {
                  if (send.isPending) return;
                  refusal.set(null);
                  announce("");
                  send.mutate(undefined, {
                    onSuccess: (r) => announce(`Lien de paiement envoyé à ${r.sent_to}.`),
                    onError: (x) =>
                      refusal.set(
                        codeOf(x) === "no_pending_payment"
                          ? "Rien à envoyer : aucun paiement en attente, ou pas d'adresse e-mail."
                          : sharedMessage(x, "Le lien n'est pas parti. Réessaie dans un instant.", !!record.tool),
                      ),
                  });
                }}
                className={primaryClass}
              >
                {send.isPending ? "Envoi…" : "Envoyer le lien de paiement"}
              </button>
            </div>
          )}
          {written && pending.cancellable && (
            <div className="flex flex-col gap-1">
              <p className="m-0 text-sm text-encre-douce">L'argent est arrivé autrement ? Annule le lien, sinon la personne peut payer deux fois.</p>
              {confirmCancellation ? (
                <ConfirmationOnline
                  text={`Annuler le lien de paiement de ${euros(pending.amount_cents)} ? Il ne pourra plus être payé.`}
                  label="Annuler le lien"
                  sending={cancelLink.isPending}
                  danger
                  namedByQuestion
                  backLabel="Garder le lien"
                  onConfirm={() => {
                    if (cancelLink.isPending) return;
                    refusal.set(null);
                    announce("");
                    cancelLink.mutate(pending.id, {
                      onSuccess: () => {
                        setConfirmCancellation(false);
                        setNCancelled((n) => n + 1);
                        announce("Lien de paiement annulé.");
                      },
                      onError: (x) => {
                        setConfirmCancellation(false);
                        refusal.set(linkMessage(x, "Le lien n'a pas été annulé. Réessaie dans un instant.", !!record.tool));
                      },
                    });
                  }}
                  onCancel={() => {
                    setConfirmCancellation(false);
                    setNFeedback((n) => n + 1);
                  }}
                />
              ) : (
                <button ref={cancelButton} type="button" onClick={() => setConfirmCancellation(true)} className={`${secondaryClass} self-start`}>
                  Annuler le lien
                </button>
              )}
            </div>
          )}
        </>
      ) : (
        <>
          <p className="m-0 text-[15px] text-encre-douce">Aucun paiement en attente.</p>
          {written && (
            <div>
              <button
                type="button"
                aria-disabled={create.isPending || undefined}
                onClick={() => {
                  if (create.isPending) return;
                  refusal.set(null);
                  announce("");
                  create.mutate(undefined, {
                    onSuccess: () => {
                      announce("Lien de paiement créé.");
                      setAimLink(true);
                    },
                    onError: (x) =>
                      refusal.set(codeOf(x) === "nothing_due" ? "Rien à régler : l'inscription est à jour." : linkMessage(x, "Le lien n'a pas été créé. Réessaie dans un instant.", !!record.tool)),
                  });
                }}
                className={secondaryClass}
              >
                {create.isPending ? "Création…" : "Créer un lien de paiement"}
              </button>
            </div>
          )}
        </>
      )}
      {refusal.message}
    </Card>
  );
}

// ── Les e-mails reçus et le renvoi de la confirmation ───────────────────────
function Emails({ record_sheet: record, written, announce }: Section) {
  const [open, setOpen] = useState(false);
  const resend = useResendConfirmation(record.session.id, record.id);
  const refusal = useRefusal("emails-refus");
  const focusAfter = useFocusAfter();
  const e = record.emails;

  return (
    <Card title="E-mails reçus" id="emails-titre" testId="emails">
      {e.journal_url && (
        <p className="m-0">
          <AppLink url={e.journal_url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Voir ses e-mails dans le journal de la formation
          </AppLink>
        </p>
      )}
      {e.sent.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun e-mail ne lui a encore été envoyé.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {e.sent.map((d) => (
            <li key={d.id} className="flex flex-wrap items-baseline justify-between gap-2 py-2 text-[15px]" data-testid="email-row">
              <span className="min-w-0 text-encre">
                <span className="font-bold">{d.label}</span>
                {d.class_session && <span className="text-texte-discret"> · {d.class_session}</span>}
                {d.manual && <span className="ml-2 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-semibold text-ton-attention">À la main</span>}
              </span>
              <span className="tabular-nums text-texte-discret">{d.sent_at ? moment(d.sent_at) : "Pas encore parti"}</span>
            </li>
          ))}
        </ul>
      )}
      {written && e.can_resend && record.contact.email && (
        <div className="flex flex-col gap-2">
          {!open && (
            <div>
              <button
                id="renvoyer-confirmation"
                type="button"
                onClick={() => {
                  refusal.set(null);
                  setOpen(true);
                }}
                className={secondaryClass}
              >
                Renvoyer la confirmation
              </button>
            </div>
          )}
          {open && (
            <ConfirmationOnline
              testId="confirmer-renvoi"
              sending={resend.isPending}
              label="Renvoyer la confirmation"
              text={`Renvoyer la confirmation d'inscription à ${record.contact.name} (${record.contact.email}) ? L'e-mail part tout de suite.`}
              onConfirm={() => {
                announce("");
                resend.mutate(undefined, {
                  onSuccess: (r) => {
                    setOpen(false);
                    announce(`Confirmation d'inscription renvoyée à ${r.sent_to}.`);
                    focusAfter("renvoyer-confirmation");
                  },
                  onError: (x) => {
                    setOpen(false);
                    refusal.set(
                      codeOf(x) === "no_email"
                        ? "Cette inscription n'a pas d'adresse e-mail : corrige les coordonnées avant d'envoyer."
                        : sharedMessage(x, "La confirmation n'est pas partie. Réessaie dans un instant.", !!record.tool),
                    );
                  },
                });
              }}
              onCancel={() => {
                setOpen(false);
                focusAfter("renvoyer-confirmation");
              }}
            />
          )}
        </div>
      )}
      {refusal.message}
    </Card>
  );
}

// ── Les réponses au formulaire, en lecture ──────────────────────────────────
function Answers({ record_sheet: record }: { record_sheet: RecordView }) {
  const a = record.answers;
  const yes = (b: boolean) => (b ? "Oui" : "Non");
  const rows: [string, string][] = [
    ["Source de l'inscription", a.source_label],
    ["Souhaite devenir membre", yes(a.membership_opt_in)],
    ["Accepte la newsletter", yes(a.newsletter_opt_in)],
    ["Conditions acceptées le", a.terms_accepted_at ? moment(a.terms_accepted_at) : "Non acceptées"],
  ];
  return (
    <Card title="Inscription et réponses au formulaire" id="reponses-titre" testId="reponses">
      <dl className="m-0 flex flex-col divide-y divide-encre/7">
        {rows.map(([dt, dd]) => (
          <div key={dt} className="flex flex-wrap justify-between gap-x-4 py-2 text-[15px]">
            <dt className="text-texte-discret">{dt}</dt>
            <dd className="m-0 text-encre">{dd}</dd>
          </div>
        ))}
        {a.question && (
          <div className="py-2 text-[15px]">
            <dt className="text-texte-discret">{a.question}</dt>
            <dd className="m-0 mt-0.5 whitespace-pre-line break-words text-encre">{a.answer ?? "Pas de réponse"}</dd>
          </div>
        )}
        {a.referral && (
          <div className="py-2 text-[15px]" data-testid="registration-referral">
            <dt className="text-texte-discret">{a.referral_question}</dt>
            <dd className="m-0 mt-0.5 break-words text-encre">{a.referral.join(", ") || "Pas de réponse"}</dd>
          </div>
        )}
        {a.fields.map((f) => (
          <div key={f.label} className="flex flex-wrap justify-between gap-x-4 py-2 text-[15px]" data-testid="form-answer">
            <dt className="text-texte-discret">{f.label}</dt>
            <dd className="m-0 min-w-0 break-words text-encre">{f.value}</dd>
          </div>
        ))}
      </dl>
      {a.form_empty && <p className="m-0 text-sm text-texte-discret">Aucune réponse enregistrée : inscription encodée à la main.</p>}
    </Card>
  );
}
