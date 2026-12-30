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
  type Registration as Fiche,
  type PendingStripe,
  type RegistrationPayment,
} from "../../api/academyRegistration";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { EditeurDocument } from "../messagerie/EditeurRiche";
import { assainir } from "../messagerie/riche";
import { useFocusApres, useRefus } from "../hub/CadreReglages";
import { bouton, carte, focus } from "./CadreAcademy";
import { Lien, euros } from "./EnteteSession";
import { FilSession } from "./Presences";
import { notesEditables } from "./TypeFiche";
import { Breadcrumb } from "../meetings/Common";

// La fiche d'une inscription, d'après l'écran v1 `participants#edit` : les
// coordonnées du contact (celles du CRM), l'inscription (statut, tarif,
// covoiturage et départ, consentement photo, note interne), les paiements et
// leur remboursement, le lien de paiement du solde, les e-mails reçus avec le
// renvoi de la confirmation, et les réponses au formulaire, en lecture.

const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const etiquette = "text-sm font-bold text-encre";
const titreSection = "m-0 text-lg font-extrabold text-encre outline-none";
const primaire = `${bouton} bg-encre text-white aria-disabled:opacity-60`;
const secondaire = `${bouton} border border-encre/20 bg-white text-encre aria-disabled:opacity-60`;

const jour = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(new Date(iso));
const moment = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));

function codeDe(e: unknown) {
  return e instanceof ApiError ? e.code : null;
}

function detailDe(e: unknown): Record<string, unknown> {
  return e instanceof ApiError ? ((e.details as { error?: Record<string, unknown> }).error ?? {}) : {};
}

// Le refus commun à tous les gestes de la fiche, sinon le repli du geste.
// `outil` : dans l'outil d'un projet on parle de la liste, pas de la session.
const REFUS_PRISE_D_IDENTITE = "En prise d'identité, tu regardes les paiements sans pouvoir encaisser, rembourser, envoyer un lien, relancer l'acompte ni poser, envoyer ou retirer l'échéancier au nom de la personne.";
function messageCommun(e: unknown, repli: string, outil = false): string {
  const code = codeDe(e);
  if (code === "impersonation_refused") {
    const m = detailDe(e).message;
    return typeof m === "string" && m ? m : REFUS_PRISE_D_IDENTITE;
  }
  if (code === "read_only_project") return `Tu ne fais que lire ${outil ? "cette liste" : "cette session"} : rien ne se modifie d'ici.`;
  if (e instanceof ApiError && e.status === 404) return "Cette inscription est introuvable, ou tu n'y as plus accès.";
  const messages = detailDe(e).messages;
  if (Array.isArray(messages) && messages.length > 0) return messages.join(" ");
  return repli;
}

// `outil` : la fiche d'une inscription d'un ancien outil Participants posé sur un projet qui n'est pas une session
// (`/projects/:id/participants/:listeId/registrations/:registrationId`). Mêmes cartes, mêmes gestes (ils passent par les
// mêmes points d'API) ; seuls le fil d'Ariane et la lecture de la fiche changent.
export function Registration({ outil = false }: { outil?: boolean }) {
  const params = useParams();
  const { registrationId } = params;
  const id = outil ? params.listeId : params.id;
  const fiche = useRegistration(id, registrationId, outil);
  const introuvable = fiche.error instanceof ApiError && (fiche.error.status === 404 || fiche.error.status === 403);
  const page = fiche.data?.contact.name ?? "Inscription";
  // Le projet vient de la réponse ; l'adresse ne sert que le temps du chargement.
  const projetId = fiche.data?.outil?.projet.id ?? params.id;

  return (
    <div className="flex max-w-[960px] flex-col gap-6">
      {outil ? (
        <Breadcrumb
          steps={[
            { label: fiche.data?.outil?.projet.nom ?? "Projet", to: `/projects/${projetId}` },
            { label: fiche.data?.outil?.titre ?? "Participants", to: `/projects/${projetId}/participants/${id}` },
          ]}
          current={page}
        />
      ) : (
        <FilSession full id={id} nom={fiche.data?.session.name} page={page} />
      )}
      {fiche.isPending && fiche.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'inscription…
        </p>
      ) : introuvable || !fiche.data ? (
        fiche.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger l'inscription.</p>
            <button type="button" onClick={() => void fiche.refetch()} className={primaire}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette inscription est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <Contenu fiche={fiche.data} />
      )}
    </div>
  );
}

function Contenu({ fiche }: { fiche: Fiche }) {
  const [annonce, setAnnonce] = useState("");
  const ecrit = fiche.writable;
  return (
    <>
      <header className="flex flex-col gap-1">
        <h1 className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre">{fiche.contact.name}</h1>
        {fiche.contact.email && <p className="m-0 break-words text-texte-discret">{fiche.contact.email}</p>}
        <p className="m-0">
          <Link to={fiche.session.url.slice(4)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Retour aux inscrit·es
          </Link>
        </p>
      </header>
      <p role="status" className="sr-only" data-testid="fiche-annonce">
        {annonce}
      </p>
      <Coordonnees fiche={fiche} ecrit={ecrit} annoncer={setAnnonce} />
      <Inscription fiche={fiche} ecrit={ecrit} annoncer={setAnnonce} />
      <Paiements fiche={fiche} ecrit={ecrit} annoncer={setAnnonce} />
      <LienPaiement fiche={fiche} ecrit={ecrit} annoncer={setAnnonce} />
      <Emails fiche={fiche} ecrit={ecrit} annoncer={setAnnonce} />
      <Reponses fiche={fiche} />
    </>
  );
}

type Section = { fiche: Fiche; ecrit: boolean; annoncer: (texte: string) => void };

function Carte({ titre, id, children, testId }: { titre: string; id: string; children: ReactNode; testId: string }) {
  return (
    <section aria-labelledby={id} className={`${carte} flex flex-col gap-4 p-5 sm:p-6`} data-testid={testId}>
      <h2 id={id} tabIndex={-1} className={titreSection}>
        {titre}
      </h2>
      {children}
    </section>
  );
}

function Champ({ id, libelle, children }: { id: string; libelle: string; children?: ReactNode }) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <label htmlFor={id} className={etiquette}>
        {libelle}
      </label>
      {children}
    </div>
  );
}

// ── Coordonnées : celles du contact dans le CRM ──────────────────────────────
function Coordonnees({ fiche, ecrit, annoncer }: Section) {
  const c = fiche.contact;
  const [v, setV] = useState({ first_name: c.first_name ?? "", last_name: c.last_name ?? "", email: c.email ?? "", phone: c.phone ?? "", region: c.region ?? "" });
  const [doublon, setDoublon] = useState(false);
  const refus = useRefus("coordonnees-refus");
  const enregistrer = useUpdateContact(fiche.session.id, fiche.id);
  const maj = (k: keyof typeof v) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    refus.poser(null);
    setDoublon(false);
    annoncer("");
    enregistrer.mutate(v, {
      onSuccess: () => annoncer("Coordonnées enregistrées."),
      onError: (x) => {
        const twin = detailDe(x).duplicate_contact_id;
        setDoublon(Boolean(twin));
        refus.poser(messageCommun(x, "Les coordonnées n'ont pas été enregistrées. Réessaie dans un instant.", !!fiche.outil), twin ? "coord-email" : null);
      },
    });
  };

  return (
    <Carte titre="Coordonnées" id="coordonnees-titre" testId="coordonnees">
      <p className="m-0 text-sm text-texte-discret">Ce sont celles du contact dans le CRM : les corriger ici les corrige partout.</p>
      {c.contacts_url && (
        <p className="m-0">
          <Link to={c.contacts_url.slice(4)} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Ouvrir dans Contacts
          </Link>
        </p>
      )}
      <form onSubmit={envoyer} className="flex flex-col gap-4" noValidate>
        <fieldset disabled={!ecrit} className="m-0 grid min-w-0 gap-4 border-0 p-0 sm:grid-cols-2">
          <legend className="sr-only">Coordonnées de {c.name}</legend>
          <Champ id="coord-first-name" libelle="Prénom">
            <input id="coord-first-name" className={champ} value={v.first_name} onChange={maj("first_name")} autoComplete="off" />
          </Champ>
          <Champ id="coord-last-name" libelle="Nom">
            <input id="coord-last-name" className={champ} value={v.last_name} onChange={maj("last_name")} autoComplete="off" />
          </Champ>
          <Champ id="coord-email" libelle="E-mail">
            <input id="coord-email" type="email" className={champ} value={v.email} onChange={maj("email")} autoComplete="off" {...refus.marque("coord-email")} />
          </Champ>
          <Champ id="coord-phone" libelle="Téléphone">
            <input id="coord-phone" type="tel" className={champ} value={v.phone} onChange={maj("phone")} autoComplete="off" />
          </Champ>
          <Champ id="coord-region" libelle="Région">
            <input id="coord-region" className={champ} value={v.region} onChange={maj("region")} autoComplete="off" />
          </Champ>
          {c.organisations.length > 0 && (
            <div className="flex min-w-0 flex-col gap-1">
              <span className={etiquette}>Organisation</span>
              <p className="m-0 break-words py-2 text-[15px] text-encre-douce" data-testid="coord-organisation">
                {c.organisations.join(", ")}
              </p>
            </div>
          )}
        </fieldset>
        {refus.message}
        {doublon && (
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
        {ecrit && (
          <div>
            <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={secondaire}>
              {enregistrer.isPending ? "Enregistrement…" : "Enregistrer les coordonnées"}
            </button>
          </div>
        )}
      </form>
    </Carte>
  );
}

// ── L'inscription : statut, tarif, covoiturage, consentement, note ──────────
function Inscription({ fiche, ecrit, annoncer }: Section) {
  const f = fiche.fields;
  const [v, setV] = useState({
    status: f.status,
    participant_category_id: f.participant_category_id,
    carpooling: f.carpooling,
    departure_postal_code: f.departure_postal_code ?? "",
    departure_city: f.departure_city ?? "",
    departure_country: f.departure_country ?? "",
    photo_consent: f.photo_consent,
  });
  const noteEditable = useMemo(() => notesEditables(f.internal_note_html), [f.internal_note_html]);
  const note = useRef(f.internal_note_html);
  const refus = useRefus("inscription-refus");
  const enregistrer = useUpdateRegistration(fiche.session.id, fiche.id);
  const tarifs = useMemo(
    () => [{ valeur: "", libelle: "Aucun" }, ...fiche.options.categories.map((c) => ({ valeur: String(c.id), libelle: c.label }))],
    [fiche.options.categories],
  );

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    refus.poser(null);
    annoncer("");
    enregistrer.mutate(
      { ...v, ...(noteEditable ? { internal_note: note.current } : {}) },
      {
        onSuccess: () => annoncer("Inscription enregistrée."),
        onError: (x) => refus.poser(messageCommun(x, "L'inscription n'a pas été enregistrée. Réessaie dans un instant.", !!fiche.outil)),
      },
    );
  };

  return (
    <Carte titre="Inscription" id="inscription-titre" testId="inscription">
      <form onSubmit={envoyer} className="flex flex-col gap-4" noValidate>
        <fieldset disabled={!ecrit} className="m-0 flex min-w-0 flex-col gap-4 border-0 p-0">
          <legend className="sr-only">Inscription de {fiche.contact.name}</legend>
          <div className="grid gap-4 sm:grid-cols-2">
            <Champ id="reg-status" libelle="Statut">
              <select id="reg-status" className={champ} value={v.status} onChange={(e) => setV((x) => ({ ...x, status: e.target.value }))}>
                {fiche.options.statuses.map((s) => (
                  <option key={s.value} value={s.value}>
                    {s.label}
                  </option>
                ))}
              </select>
            </Champ>
            <div className="flex min-w-0 flex-col gap-1">
              <span aria-hidden="true" className={etiquette}>
                Tarif
              </span>
              {ecrit ? (
                <ListeCherchable
                  etiquette="Tarif"
                  options={tarifs}
                  valeur={v.participant_category_id ? String(v.participant_category_id) : ""}
                  onChoisir={(x) => setV((y) => ({ ...y, participant_category_id: x ? Number(x) : null }))}
                  testId="reg-tarif"
                />
              ) : (
                <p className="m-0 py-2 text-[15px] text-encre-douce">{tarifs.find((t) => t.valeur === String(v.participant_category_id ?? ""))?.libelle}</p>
              )}
            </div>
          </div>

          <fieldset className="m-0 grid min-w-0 gap-4 rounded-xl border border-encre/10 p-4 sm:grid-cols-2">
            <legend className="px-1 text-sm font-bold text-encre">Covoiturage et départ</legend>
            <Champ id="reg-carpooling" libelle="Covoiturage">
              <select id="reg-carpooling" className={champ} value={v.carpooling} onChange={(e) => setV((x) => ({ ...x, carpooling: e.target.value }))}>
                {fiche.options.carpoolings.map((c) => (
                  <option key={c.value} value={c.value}>
                    {c.label}
                  </option>
                ))}
              </select>
            </Champ>
            <Champ id="reg-postal" libelle="Code postal">
              <input id="reg-postal" className={champ} value={v.departure_postal_code} onChange={(e) => setV((x) => ({ ...x, departure_postal_code: e.target.value }))} autoComplete="off" />
            </Champ>
            <Champ id="reg-city" libelle="Ville de départ">
              <input id="reg-city" className={champ} value={v.departure_city} onChange={(e) => setV((x) => ({ ...x, departure_city: e.target.value }))} autoComplete="off" />
            </Champ>
            <Champ id="reg-country" libelle="Pays">
              <input id="reg-country" className={champ} value={v.departure_country} onChange={(e) => setV((x) => ({ ...x, departure_country: e.target.value }))} autoComplete="off" />
            </Champ>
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
            <span id="reg-note-libelle" className={etiquette}>
              Note interne
            </span>
            {ecrit && noteEditable ? (
              <EditeurDocument id="reg-note" label="Note interne" labelledBy="reg-note-libelle" initial={f.internal_note_html} onChange={(h) => (note.current = h)} />
            ) : (
              <>
                <div
                  role="group"
                  aria-labelledby="reg-note-libelle"
                  className="min-h-11 break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
                  dangerouslySetInnerHTML={{ __html: assainir(f.internal_note_html) }}
                />
                {ecrit && <p className="m-0 text-sm text-texte-discret">Cette note porte une pièce jointe ou une mise en page que l'éditeur ne garde pas : elle reste telle quelle.</p>}
              </>
            )}
          </div>
        </fieldset>
        {refus.message}
        {ecrit && (
          <div>
            <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={primaire}>
              {enregistrer.isPending ? "Enregistrement…" : "Enregistrer l'inscription"}
            </button>
          </div>
        )}
      </form>
    </Carte>
  );
}

// ── Paiements et remboursement (irréversible, confirmé dans la page) ────────
export function refundErrorText(e: unknown, outil = false): string {
  const code = codeDe(e);
  if (code === "amount_changed") return "Le montant de ce paiement a changé depuis l'ouverture de la fiche : relis-le avant de rembourser.";
  if (code === "not_refundable") {
    const m = detailDe(e).message;
    if (typeof m === "string" && m) return m;
  }
  return messageCommun(e, "Le remboursement n'a pas été fait. Réessaie dans un instant.", outil);
}

function Paiements({ fiche, ecrit, annoncer }: Section) {
  const [ouvert, setOuvert] = useState<number | null>(null);
  const rembourser = useRefundPayment(fiche.session.id, fiche.id);
  const refus = useRefus("paiements-refus");
  const focusApres = useFocusApres();

  const confirmer = (p: RegistrationPayment) => {
    if (rembourser.isPending) return;
    refus.poser(null);
    annoncer("");
    rembourser.mutate(
      { paymentId: p.id, amountCents: p.amount_cents, manual: p.refund === "manual" },
      {
        onSuccess: (r) => {
          setOuvert(null);
          annoncer(r.already_refunded ? `Ce paiement de ${euros(p.amount_cents)} était déjà remboursé.` : `${euros(p.amount_cents)} remboursé.`);
          focusApres("paiements-titre");
        },
        onError: (x) => {
          setOuvert(null);
          refus.poser(refundErrorText(x, !!fiche.outil));
        },
      },
    );
  };

  return (
    <Carte titre="Paiements" id="paiements-titre" testId="paiements">
      <p className="m-0 text-[15px] text-encre-douce">
        Payé {euros(fiche.money.paid_cents)} sur {euros(fiche.money.expected_cents)}
      </p>
      <ChoixPaiement fiche={fiche} />
      {fiche.payments.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun paiement.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {fiche.payments.map((p) => {
            const date = p.status === "refunded" && p.refunded_at ? p.refunded_at : p.paid_at;
            const stripe = p.refund === "stripe";
            return (
              <li key={p.id} className="flex flex-col gap-2 py-3" data-testid="payment-row" data-payment-status={p.status}>
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <p className="m-0 min-w-0 text-[15px] text-encre">
                    <span className="font-bold">{euros(p.amount_cents)}</span> · {p.kind_label} · {p.status_label}
                    {date && <span className="text-texte-discret"> · {jour(date)}</span>}
                    {p.stripe && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-semibold text-encre-douce">Stripe</span>}
                  </p>
                  {ecrit && p.refund && ouvert !== p.id && (
                    <button
                      type="button"
                      id={`rembourser-${p.id}`}
                      onClick={() => {
                        refus.poser(null);
                        setOuvert(p.id);
                      }}
                      className={secondaire}
                    >
                      {stripe ? "Rembourser via Stripe" : "Marquer remboursé"}
                    </button>
                  )}
                </div>
                {ouvert === p.id && (
                  <ConfirmationEnLigne
                    testId="confirmer-remboursement"
                    danger
                    envoi={rembourser.isPending}
                    libelle={stripe ? `Rembourser ${euros(p.amount_cents)}` : "Marquer remboursé"}
                    texte={
                      stripe
                        ? `Rembourser ${euros(p.amount_cents)} à ${fiche.contact.name} ? Le remboursement part chez Stripe vers le moyen de paiement d'origine : c'est irréversible.`
                        : `Marquer ce paiement de ${euros(p.amount_cents)} comme remboursé ? Il n'est pas passé par Stripe : le virement de retour se fait depuis la banque.`
                    }
                    onConfirmer={() => confirmer(p)}
                    onAnnuler={() => {
                      setOuvert(null);
                      focusApres(`rembourser-${p.id}`);
                    }}
                  />
                )}
              </li>
            );
          })}
        </ul>
      )}
      {refus.message}
    </Carte>
  );
}

// ── Le moyen choisi au formulaire, et où il en est chez Stripe (2026-12-22) ──
// « Virement ou bug ? » ne se lisait nulle part : la fiche le dit en clair.
export function etatStripe(methode: string | null, stripe: PendingStripe | undefined): { ton: "attente" | "action" | "neutre"; texte: string } | null {
  if (!stripe) return null;
  const virement = (stripe.method ?? methode) === "transfer";
  switch (stripe.status) {
    case "awaiting_transfer":
      return { ton: "attente", texte: "Virement validé chez Stripe : la personne a reçu l'IBAN et la communication. Le paiement passera à « Payé » tout seul dès que les fonds arrivent (1 à 3 jours ouvrables en général)." };
    case "none":
      return {
        ton: "action",
        texte: virement
          ? "Virement choisi, mais la personne n'est jamais arrivée sur la page Stripe, donc pas d'IBAN reçu. Envoie-lui le lien de paiement ci-dessous."
          : "Le paiement en ligne n'a pas démarré. Envoie-lui le lien de paiement ci-dessous.",
      };
    case "open":
      return { ton: "neutre", texte: "La page de paiement Stripe est ouverte mais pas encore validée par la personne." };
    case "expired":
      return {
        ton: "action",
        texte: virement
          ? "La personne a ouvert la page Stripe sans la valider, donc pas d'IBAN reçu. Envoie-lui le lien de paiement ci-dessous."
          : "La page de paiement Stripe a été fermée sans payer. Envoie-lui le lien de paiement ci-dessous.",
      };
    case "complete":
      return { ton: "attente", texte: "Paiement validé chez Stripe, en cours de confirmation." };
    default:
      return { ton: "neutre", texte: "Stripe ne répond pas : impossible de dire pour l'instant où en est ce paiement." };
  }
}

const TONS = {
  attente: "bg-tuile-ble/60 text-encre",
  action: "bg-tuile-rose/70 text-encre",
  neutre: "bg-tuile-lavande/70 text-encre",
} as const;

function ChoixPaiement({ fiche }: { fiche: Fiche }) {
  const choix = fiche.payment_choice;
  const attente = fiche.pending_payment;
  const etat = attente ? etatStripe(choix?.method ?? null, attente.stripe) : null;
  const consignes = attente?.stripe?.status === "awaiting_transfer" ? attente.stripe.instructions : null;
  const libelle = [choix?.method_label, choix?.type_label].filter(Boolean).join(" · ");
  if (!libelle && !etat) return null;
  return (
    <div className="flex flex-col gap-2" data-testid="choix-paiement">
      {libelle && (
        <p className="m-0 text-[15px] text-encre">
          <span className="text-texte-discret">Choisi au formulaire : </span>
          <span className="font-bold" data-testid="choix-paiement-libelle">{libelle}</span>
        </p>
      )}
      {etat && (
        <div className={`flex flex-col gap-2 rounded-xl px-4 py-3 text-[15px] ${TONS[etat.ton]}`} data-testid="etat-stripe" data-etat={attente?.stripe?.status}>
          <p className="m-0">{etat.texte}</p>
          {consignes && (consignes.iban || consignes.reference) && (
            <dl className="m-0 grid gap-x-4 gap-y-1 text-sm sm:grid-cols-[auto_1fr]">
              {consignes.iban && (
                <>
                  <dt className="text-texte-discret">IBAN</dt>
                  <dd className="m-0 break-all font-semibold tabular-nums tracking-wide">{consignes.iban.replace(/\s+/g, "").replace(/(.{4})(?=.)/g, "$1 ")}</dd>
                </>
              )}
              {consignes.reference && (
                <>
                  <dt className="text-texte-discret">Communication</dt>
                  <dd className="m-0 break-all font-semibold tabular-nums tracking-wide" data-testid="etat-stripe-reference">{consignes.reference}</dd>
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
const REFUS_LIEN: Record<string, string> = {
  pending_payment_exists: "Un lien de paiement est déjà ouvert : envoie-le, ou annule-le avant d'en créer un autre.",
  payment_plan_exists: "Cette inscription a un échéancier : chaque échéance a déjà son lien de paiement.",
  transfer_in_flight: "La personne a déjà lancé un virement par ce lien : les fonds peuvent encore arriver, le lien reste ouvert.",
  stripe_unreachable: "Stripe ne répond pas : le lien n'a pas été annulé. Réessaie dans un instant.",
  not_pending: "Ce lien n'est plus en attente : il a déjà été payé ou annulé.",
  checkout_in_progress: "La personne vient d'ouvrir ce lien pour payer : il n'a pas été annulé. Réessaie dans un instant.",
};
const messageLien = (x: unknown, defaut: string, outil = false) =>
  codeDe(x) === "installment_payment"
    ? `Ce lien porte une échéance : gère-le depuis l'échéancier de ${outil ? "la liste" : "la session"}.`
    : (REFUS_LIEN[codeDe(x) ?? ""] ?? messageCommun(x, defaut, outil));

// ── Le lien de paiement du solde ─────────────────────────────────────────────
function LienPaiement({ fiche, ecrit, annoncer }: Section) {
  const creer = useCreatePayment(fiche.session.id, fiche.id);
  const envoyer = useSendPaymentLink(fiche.session.id, fiche.id);
  const annulerLien = useCancelPaymentLink(fiche.session.id, fiche.id);
  const [confirmerAnnulation, setConfirmerAnnulation] = useState(false);
  const boutonAnnuler = useRef<HTMLButtonElement>(null);
  const [nRetours, setNRetours] = useState(0);
  // Le focus revient au bouton quand la confirmation se replie sans annuler.
  useEffect(() => {
    if (nRetours > 0) boutonAnnuler.current?.focus();
  }, [nRetours]);
  // Le lien annulé disparaît avec son bouton : le focus va au titre de la carte.
  const [nAnnules, setNAnnules] = useState(0);
  useEffect(() => {
    if (nAnnules > 0) document.getElementById("lien-titre")?.focus();
  }, [nAnnules]);
  const refus = useRefus("lien-refus");
  const enAttente = fiche.pending_payment;
  const lien = useRef<HTMLInputElement>(null);
  // Le lien créé prend le focus quand il apparaît, après la relecture de la fiche.
  const [viserLien, setViserLien] = useState(false);
  useEffect(() => {
    if (viserLien && lien.current) {
      lien.current.focus();
      setViserLien(false);
    }
  }, [viserLien, enAttente?.id]);

  // L'annonce se vide d'abord, puis revient un instant plus tard : copier deux
  // fois de suite poserait sinon le même texte, et le lecteur d'écran se tairait.
  const copier = async () => {
    if (!enAttente) return;
    annoncer("");
    let texte: string;
    try {
      await navigator.clipboard.writeText(enAttente.url);
      texte = "Lien copié.";
    } catch {
      lien.current?.select();
      texte = "Le lien est sélectionné : copie-le.";
    }
    window.setTimeout(() => annoncer(texte), 100);
  };

  return (
    <Carte titre="Lien de paiement" id="lien-titre" testId="lien-paiement">
      {enAttente ? (
        <>
          <p className="m-0 text-[15px] text-encre-douce">Paiement en attente : {euros(enAttente.amount_cents)}. Partage ce lien pour un règlement en ligne.</p>
          <div className="flex flex-col gap-2 sm:flex-row sm:items-end">
            <div className="flex min-w-0 flex-1 flex-col gap-1">
              <label htmlFor="lien-url" className={etiquette}>
                Adresse du lien
              </label>
              <input id="lien-url" ref={lien} readOnly value={enAttente.url} className={`${champ} font-mono text-sm`} onFocus={(e) => e.currentTarget.select()} />
            </div>
            <button type="button" onClick={() => void copier()} className={secondaire}>
              Copier
            </button>
          </div>
          {ecrit && (
            <div>
              <button
                type="button"
                aria-disabled={envoyer.isPending || undefined}
                onClick={() => {
                  if (envoyer.isPending) return;
                  refus.poser(null);
                  annoncer("");
                  envoyer.mutate(undefined, {
                    onSuccess: (r) => annoncer(`Lien de paiement envoyé à ${r.sent_to}.`),
                    onError: (x) =>
                      refus.poser(
                        codeDe(x) === "no_pending_payment"
                          ? "Rien à envoyer : aucun paiement en attente, ou pas d'adresse e-mail."
                          : messageCommun(x, "Le lien n'est pas parti. Réessaie dans un instant.", !!fiche.outil),
                      ),
                  });
                }}
                className={primaire}
              >
                {envoyer.isPending ? "Envoi…" : "Envoyer le lien de paiement"}
              </button>
            </div>
          )}
          {ecrit && enAttente.cancellable && (
            <div className="flex flex-col gap-1">
              <p className="m-0 text-sm text-encre-douce">L'argent est arrivé autrement ? Annule le lien, sinon la personne peut payer deux fois.</p>
              {confirmerAnnulation ? (
                <ConfirmationEnLigne
                  texte={`Annuler le lien de paiement de ${euros(enAttente.amount_cents)} ? Il ne pourra plus être payé.`}
                  libelle="Annuler le lien"
                  envoi={annulerLien.isPending}
                  danger
                  nommeeParLaQuestion
                  libelleRetour="Garder le lien"
                  onConfirmer={() => {
                    if (annulerLien.isPending) return;
                    refus.poser(null);
                    annoncer("");
                    annulerLien.mutate(enAttente.id, {
                      onSuccess: () => {
                        setConfirmerAnnulation(false);
                        setNAnnules((n) => n + 1);
                        annoncer("Lien de paiement annulé.");
                      },
                      onError: (x) => {
                        setConfirmerAnnulation(false);
                        refus.poser(messageLien(x, "Le lien n'a pas été annulé. Réessaie dans un instant.", !!fiche.outil));
                      },
                    });
                  }}
                  onAnnuler={() => {
                    setConfirmerAnnulation(false);
                    setNRetours((n) => n + 1);
                  }}
                />
              ) : (
                <button ref={boutonAnnuler} type="button" onClick={() => setConfirmerAnnulation(true)} className={`${secondaire} self-start`}>
                  Annuler le lien
                </button>
              )}
            </div>
          )}
        </>
      ) : (
        <>
          <p className="m-0 text-[15px] text-encre-douce">Aucun paiement en attente.</p>
          {ecrit && (
            <div>
              <button
                type="button"
                aria-disabled={creer.isPending || undefined}
                onClick={() => {
                  if (creer.isPending) return;
                  refus.poser(null);
                  annoncer("");
                  creer.mutate(undefined, {
                    onSuccess: () => {
                      annoncer("Lien de paiement créé.");
                      setViserLien(true);
                    },
                    onError: (x) =>
                      refus.poser(codeDe(x) === "nothing_due" ? "Rien à régler : l'inscription est à jour." : messageLien(x, "Le lien n'a pas été créé. Réessaie dans un instant.", !!fiche.outil)),
                  });
                }}
                className={secondaire}
              >
                {creer.isPending ? "Création…" : "Créer un lien de paiement"}
              </button>
            </div>
          )}
        </>
      )}
      {refus.message}
    </Carte>
  );
}

// ── Les e-mails reçus et le renvoi de la confirmation ───────────────────────
function Emails({ fiche, ecrit, annoncer }: Section) {
  const [ouvert, setOuvert] = useState(false);
  const renvoyer = useResendConfirmation(fiche.session.id, fiche.id);
  const refus = useRefus("emails-refus");
  const focusApres = useFocusApres();
  const e = fiche.emails;

  return (
    <Carte titre="E-mails reçus" id="emails-titre" testId="emails">
      {e.journal_url && (
        <p className="m-0">
          <Lien url={e.journal_url} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Voir ses e-mails dans le journal de la formation
          </Lien>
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
                {d.seance && <span className="text-texte-discret"> · {d.seance}</span>}
                {d.manual && <span className="ml-2 rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-semibold text-ton-attention">À la main</span>}
              </span>
              <span className="tabular-nums text-texte-discret">{d.sent_at ? moment(d.sent_at) : "Pas encore parti"}</span>
            </li>
          ))}
        </ul>
      )}
      {ecrit && e.can_resend && fiche.contact.email && (
        <div className="flex flex-col gap-2">
          {!ouvert && (
            <div>
              <button
                id="renvoyer-confirmation"
                type="button"
                onClick={() => {
                  refus.poser(null);
                  setOuvert(true);
                }}
                className={secondaire}
              >
                Renvoyer la confirmation
              </button>
            </div>
          )}
          {ouvert && (
            <ConfirmationEnLigne
              testId="confirmer-renvoi"
              envoi={renvoyer.isPending}
              libelle="Renvoyer la confirmation"
              texte={`Renvoyer la confirmation d'inscription à ${fiche.contact.name} (${fiche.contact.email}) ? L'e-mail part tout de suite.`}
              onConfirmer={() => {
                annoncer("");
                renvoyer.mutate(undefined, {
                  onSuccess: (r) => {
                    setOuvert(false);
                    annoncer(`Confirmation d'inscription renvoyée à ${r.sent_to}.`);
                    focusApres("renvoyer-confirmation");
                  },
                  onError: (x) => {
                    setOuvert(false);
                    refus.poser(
                      codeDe(x) === "no_email"
                        ? "Cette inscription n'a pas d'adresse e-mail : corrige les coordonnées avant d'envoyer."
                        : messageCommun(x, "La confirmation n'est pas partie. Réessaie dans un instant.", !!fiche.outil),
                    );
                  },
                });
              }}
              onAnnuler={() => {
                setOuvert(false);
                focusApres("renvoyer-confirmation");
              }}
            />
          )}
        </div>
      )}
      {refus.message}
    </Carte>
  );
}

// ── Les réponses au formulaire, en lecture ──────────────────────────────────
function Reponses({ fiche }: { fiche: Fiche }) {
  const a = fiche.answers;
  const oui = (b: boolean) => (b ? "Oui" : "Non");
  const lignes: [string, string][] = [
    ["Source de l'inscription", a.source_label],
    ["Souhaite devenir membre", oui(a.membership_opt_in)],
    ["Accepte la newsletter", oui(a.newsletter_opt_in)],
    ["Conditions acceptées le", a.terms_accepted_at ? moment(a.terms_accepted_at) : "Non acceptées"],
  ];
  return (
    <Carte titre="Inscription et réponses au formulaire" id="reponses-titre" testId="reponses">
      <dl className="m-0 flex flex-col divide-y divide-encre/7">
        {lignes.map(([dt, dd]) => (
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
    </Carte>
  );
}
