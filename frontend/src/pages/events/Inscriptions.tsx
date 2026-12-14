import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  telechargerCsv,
  useBasculerFormulaire,
  useDesinscrire,
  useEventRegistrations,
  useOuvrirFormulaire,
  usePointer,
  useRemercier,
  type Attendance,
  type EventRegistrations,
  type Inscription,
} from "../../api/eventRegistrations";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusApresRendu } from "../membre/carnetsCommun";
import { messageDe } from "../membre/ProfilCommun";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// Les inscriptions publiques d'un événement, côté équipe (/events/:eventId/registrations),
// d'après la v1 : la section « Inscriptions » de la fiche (`schedule_entries/registrations/_section`)
// et le pointage du jour J (`registrations#index`, `_check_in_row`). Le lien
// public et l'état du formulaire, « Copier les e-mails », l'export CSV, la
// liste avec la présence (présent·e, excusé·e, absent·e) et « Désinscrire »,
// les désinscriptions, puis le remerciement aux présent·es et aux excusé·es.
// « Configurer le formulaire » ouvre l'éditeur React (/events/:eventId/registration-form) : les pages v1 des
// inscriptions et du formulaire y redirigent (`RedirectionReact`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const cible = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold no-underline aria-disabled:opacity-60 ${focus}`;
const clair = `${cible} text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const plein = `${cible} bg-encre px-5 text-white hover:bg-encre-douce`;
const carte = "rounded-2xl border border-encre/10 bg-white p-4 shadow-sm sm:p-5";
const champ = `mt-1 w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${focus}`;

type Cle = "liste" | "statut" | "sujet" | "texte";

export function InscriptionsEvenement() {
  const { eventId = "" } = useParams();
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const requete = useEventRegistrations(eventId, hubId);
  const d = requete.data;
  const echec = echecInitial(requete);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(d ? "inscriptions" : echec ? "inscriptions-echec" : null, h1);
  const introuvable = requete.error instanceof ApiError && (requete.error.status === 404 || requete.error.status === 403);

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-3xl flex-col gap-5 pb-10" data-testid="event-registrations-page">
      {d && (
        <a href={d.event.url} className={`inline-flex min-h-11 items-center gap-1.5 self-start text-sm font-medium text-texte-discret hover:text-encre ${focus}`}>
          <span aria-hidden="true">‹</span>
          <span className="[overflow-wrap:anywhere]">{d.event.title}</span>
        </a>
      )}
      <h1 ref={h1} tabIndex={-1} className="m-0 font-display text-[clamp(1.75rem,5vw,2.25rem)] font-extrabold leading-tight text-encre outline-none">
        Inscriptions
        {d && <span className="sr-only">, {d.event.title}</span>}
      </h1>
      {echec ? (
        introuvable ? (
          <p className="m-0 text-encre-douce">Cet événement est introuvable, ou tu n'y as pas accès.</p>
        ) : (
          <Echec quoi="les inscriptions" requete={requete} testId="event-registrations-echec" />
        )
      ) : !d ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des inscriptions…
        </p>
      ) : (
        <Page d={d} eventId={eventId} hubId={hubId} />
      )}
    </div>
  );
}

function Page({ d, eventId, hubId }: { d: EventRegistrations; eventId: string; hubId: number | null }) {
  const [annonce, annoncer] = useAnnouncer();
  const { lier, focaliser } = useFocusApresRendu<Cle>();
  const gestes = !d.impersonation;
  return (
    <>
      <p role="status" className={annonce ? "m-0 rounded-xl bg-tuile-lavande px-3 py-2 text-sm font-semibold text-prune [overflow-wrap:anywhere]" : "sr-only"} data-testid="event-registrations-notice">
        {annonce}
      </p>
      {d.impersonation && (
        <p className="m-0 rounded-xl bg-tuile-ble px-3 py-2 text-sm text-ton-attention" data-testid="event-registrations-impersonation">
          En prise d'identité, les inscriptions se lisent mais aucun geste ne se fait au nom de la personne.
        </p>
      )}
      <Statut d={d} eventId={eventId} hubId={hubId} gestes={gestes} annoncer={annoncer} lier={lier} focaliser={focaliser} />
      {d.form && (
        <>
          <Liste d={d} eventId={eventId} hubId={hubId} gestes={gestes} annoncer={annoncer} lier={lier} focaliser={focaliser} />
          {d.cancelled.length > 0 && (
            <details className="text-sm text-texte-discret" data-testid="event-registrations-cancelled">
              <summary className={`inline-flex min-h-11 cursor-pointer items-center ${focus}`}>
                {d.cancelled.length === 1 ? "1 désinscription" : `${d.cancelled.length} désinscriptions`}
              </summary>
              <ul className="m-0 mt-1 list-none space-y-1 p-0 pl-4">
                {d.cancelled.map((c) => (
                  <li key={c.id} className="[overflow-wrap:anywhere]">
                    <span className="line-through">{c.full_name}</span> · {c.email} · {c.cancelled_label}
                  </li>
                ))}
              </ul>
            </details>
          )}
          {gestes && <Remercier d={d} eventId={eventId} hubId={hubId} annoncer={annoncer} lier={lier} focaliser={focaliser} />}
        </>
      )}
    </>
  );
}

type Commun = {
  d: EventRegistrations;
  eventId: string;
  hubId: number | null;
  annoncer: (t: string) => void;
  lier: (c: Cle) => (el: HTMLElement | null) => void;
  focaliser: (c: Cle) => void;
};

// Le refus d'un geste, redit à chaque fois (clé sur le tour), focalisé.
function useRefus() {
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (refus) ref.current?.focus();
  }, [refus]);
  const dire = (texte: string | null) => setRefus((r) => (texte === null ? null : { texte, n: (r?.n ?? 0) + 1 }));
  const alerte = refus && (
    <p key={refus.n} ref={ref} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte [overflow-wrap:anywhere] focus:outline-none" data-testid="event-registrations-error">
      {refus.texte}
    </p>
  );
  return [alerte, dire] as const;
}

const ECHEC_GESTE = "Ça n'a pas abouti. Réessaie dans un instant.";

function Statut({ d, eventId, hubId, gestes, annoncer, lier, focaliser }: Commun & { gestes: boolean }) {
  const titre = useId();
  const ouvrir = useOuvrirFormulaire(eventId, hubId);
  const basculer = useBasculerFormulaire(eventId, hubId);
  const [alerte, dire] = useRefus();
  // useAnnouncer vide la région puis la remplit : un même texte, redit à chaque clic.
  const [copie, setCopie] = useAnnouncer();
  const form = d.form;

  const copierLien = async () => {
    if (!form) return;
    try {
      await navigator.clipboard.writeText(form.public_url);
      setCopie("Lien copié.");
    } catch {
      setCopie("La copie n'a pas abouti : sélectionne le lien pour le copier.");
    }
  };

  return (
    <section className={carte} aria-labelledby={titre} data-testid="event-registrations-status">
      <h2 ref={lier("statut")} tabIndex={-1} id={titre} className="m-0 text-lg font-semibold text-encre focus:outline-none">
        Le formulaire public
      </h2>
      {!form ? (
        <div className="mt-2 flex flex-col items-start gap-3">
          <p className="m-0 text-sm text-encre-douce">
            {d.can_open
              ? "Les inscriptions publiques ne sont pas ouvertes : un formulaire à partager pour les chantiers participatifs et les journées bénévoles."
              : "Événement annulé : les inscriptions publiques ne s'ouvrent pas."}
          </p>
          {gestes && d.can_open && (
            <button
              type="button"
              className={plein}
              aria-disabled={ouvrir.isPending || undefined}
              data-testid="event-registrations-open"
              onClick={() => {
                if (ouvrir.isPending) return;
                dire(null);
                ouvrir.mutate(undefined, {
                  onSuccess: (r) => {
                    focaliser("statut");
                    if (r.notice) annoncer(r.notice);
                  },
                  onError: (e) => dire(messageDe(e, ECHEC_GESTE)),
                });
              }}
            >
              {ouvrir.isPending ? "Ouverture…" : "Ouvrir les inscriptions publiques"}
            </button>
          )}
        </div>
      ) : (
        <div className="mt-2 flex flex-col gap-3">
          <p className={`m-0 inline-flex items-center gap-1.5 text-sm font-semibold ${form.open ? "text-ton-succes" : "text-texte-discret"}`} data-testid="event-registrations-state">
            <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${form.open ? "bg-ton-succes" : "bg-texte-discret"}`} />
            {form.status_label}
          </p>
          {form.open && (
            <div className="flex min-w-0 flex-wrap items-center gap-2">
              <a
                href={form.public_url}
                target="_blank"
                rel="noopener"
                className={`inline-flex min-h-11 min-w-0 max-w-full items-center break-all py-2 text-sm text-prune underline ${focus}`}
                data-testid="event-registrations-public-link"
              >
                {form.public_url}
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
              <button type="button" onClick={() => void copierLien()} className={clair} data-testid="event-registrations-copy-link">
                Copier le lien
              </button>
            </div>
          )}
          <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only">
            {copie}
          </p>
          <div className="flex flex-wrap gap-2">
            {gestes && form.can_toggle && (
              <button
                type="button"
                className={clair}
                aria-disabled={basculer.isPending || undefined}
                data-testid="event-registrations-toggle"
                onClick={() => {
                  if (basculer.isPending) return;
                  dire(null);
                  basculer.mutate(!form.enabled, {
                    onSuccess: (r) => r.notice && annoncer(r.notice),
                    onError: (e) => dire(messageDe(e, ECHEC_GESTE)),
                  });
                }}
              >
                {form.enabled ? "Fermer les inscriptions" : "Rouvrir les inscriptions"}
              </button>
            )}
            <Link to={`/events/${eventId}/registration-form${hubId ? `?hub=${hubId}` : ""}`} className={clair} data-testid="event-registrations-configure">
              Configurer le formulaire
            </Link>
          </div>
        </div>
      )}
      {alerte}
    </section>
  );
}

function Liste({ d, eventId, hubId, gestes, annoncer, lier, focaliser }: Commun & { gestes: boolean }) {
  const titre = useId();
  // useAnnouncer vide la région puis la remplit : un même texte, redit à chaque clic.
  const [copie, setCopie] = useAnnouncer();
  const [csv, setCsv] = useState<{ etat: "idle" | "pending" | "echec"; n: number }>({ etat: "idle", n: 0 });
  const { total, present, excused } = d.counts;

  const copierEmails = async () => {
    try {
      await navigator.clipboard.writeText(d.emails);
      setCopie("E-mails copiés.");
    } catch {
      setCopie("La copie n'a pas abouti. Réessaie.");
    }
  };
  const exporter = () => {
    if (csv.etat === "pending") return;
    setCsv((c) => ({ etat: "pending", n: c.n }));
    telechargerCsv(eventId, hubId).then(
      () => setCsv((c) => ({ etat: "idle", n: c.n })),
      () => setCsv((c) => ({ etat: "echec", n: c.n + 1 })),
    );
  };

  return (
    <section aria-labelledby={titre} className="flex flex-col gap-3" data-testid="event-registrations">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 ref={lier("liste")} tabIndex={-1} id={titre} className="m-0 text-lg font-semibold text-encre focus:outline-none">
            Présences{" "}
            <span className="ml-1 rounded-full bg-encre/7 px-2 py-0.5 text-sm font-medium text-encre-douce" data-testid="event-registrations-count">
              {total}
            </span>
          </h2>
          <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="check-in-counter">
            <span className="font-semibold text-ton-succes">{present}</span> présent·es sur {total} inscrit·es
            {excused > 0 && ` · ${excused === 1 ? "1 excusé·e" : `${excused} excusé·es`}`}
          </p>
        </div>
        {total > 0 && (
          <div className="flex flex-wrap gap-2">
            <button type="button" className={clair} onClick={() => void copierEmails()} data-testid="event-registrations-copy-emails">
              {total === 1 ? "Copier l'e-mail" : `Copier les ${total} e-mails`}
            </button>
            <button type="button" className={clair} aria-disabled={csv.etat === "pending" || undefined} onClick={exporter} data-testid="event-registrations-csv">
              {csv.etat === "pending" ? "Export…" : "Exporter (CSV)"}
            </button>
          </div>
        )}
      </div>
      <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only" data-testid="event-registrations-copied">
        {copie}
      </p>
      {csv.etat === "echec" && (
        <p key={csv.n} role="alert" className="m-0 text-sm font-semibold text-alerte">
          L'export n'a pas abouti. Réessaie.
        </p>
      )}
      {total === 0 ? (
        <p className="m-0 rounded-xl border border-dashed border-encre/10 px-4 py-6 text-center text-sm text-texte-discret" data-testid="event-registrations-empty">
          Personne ne s'est encore inscrit. Partage le lien public ci-dessus.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="check-in-list">
          {d.registrations.map((r) => (
            <Ligne key={r.id} r={r} eventId={eventId} hubId={hubId} gestes={gestes} annoncer={annoncer} versListe={() => focaliser("liste")} />
          ))}
        </ul>
      )}
    </section>
  );
}

function Ligne({
  r,
  eventId,
  hubId,
  gestes,
  annoncer,
  versListe,
}: {
  r: Inscription;
  eventId: string;
  hubId: number | null;
  gestes: boolean;
  annoncer: (t: string) => void;
  versListe: () => void;
}) {
  const pointer = usePointer(eventId, hubId);
  const desinscrire = useDesinscrire(eventId, hubId);
  const [confirmer, setConfirmer] = useState(false);
  const boutonRetirer = useRef<HTMLButtonElement>(null);
  const [alerte, dire] = useRefus();
  const present = r.attendance === "present";
  const excuse = r.attendance === "excused";

  const poser = (status: Attendance) => {
    if (pointer.isPending) return;
    dire(null);
    pointer.mutate({ registrationId: r.id, status }, { onError: (e) => dire(messageDe(e, ECHEC_GESTE)) });
  };
  const fermer = () => {
    setConfirmer(false);
    boutonRetirer.current?.focus();
  };

  const etat = present ? `Présent·e · ${r.checked_in_label ?? ""}` : excuse ? "Excusé·e" : "Pas encore là";
  return (
    <li
      className={`rounded-2xl border p-3 sm:p-4 ${present ? "border-ton-succes/20 bg-tuile-pousse" : excuse ? "border-ton-attention/20 bg-tuile-ble" : "border-encre/10 bg-white"}`}
      data-testid="check-in-row"
      data-attendance={r.attendance}
    >
      <div className="flex min-w-0 flex-wrap items-start justify-between gap-x-3 gap-y-1">
        <h3 className="m-0 min-w-0 text-base font-semibold text-encre [overflow-wrap:anywhere]">{r.full_name}</h3>
        <span className={`text-sm font-medium ${present ? "text-ton-succes" : excuse ? "text-ton-attention" : "text-texte-discret"}`} data-testid="check-in-status">
          {etat}
        </span>
      </div>
      <p className="m-0 mt-0.5 flex min-w-0 flex-wrap items-center gap-x-1 text-sm text-texte-discret [overflow-wrap:anywhere]">
        <a href={`mailto:${r.email}`} className={`inline-flex min-h-11 max-w-full items-center break-all py-2 text-prune underline ${focus}`}>
          {r.email}
        </a>
        {r.phone && <span>· {r.phone}</span>}
      </p>
      {r.answers.some((a) => a.text) && (
        <dl className="m-0 mt-2 grid gap-x-3 gap-y-1 text-sm sm:grid-cols-[auto_1fr]">
          {r.answers
            .filter((a) => a.text)
            .map((a) => (
              <div key={a.field_id} className="contents">
                <dt className="font-medium text-encre-douce [overflow-wrap:anywhere]">{a.label}</dt>
                <dd className="m-0 text-texte-discret [overflow-wrap:anywhere]">{a.text}</dd>
              </div>
            ))}
        </dl>
      )}
      <p className="m-0 mt-1 text-xs text-texte-discret">Inscrit·e le {r.registered_label}</p>
      {gestes && (
        <div className="mt-3 flex flex-wrap gap-2">
          <button
            type="button"
            aria-pressed={present}
            aria-disabled={pointer.isPending || undefined}
            onClick={() => poser(present ? "absent" : "present")}
            className={`${cible} ${present ? "bg-vert-action text-white" : "text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
            data-testid="check-in-toggle"
          >
            <span aria-hidden="true">{present ? "✓" : "○"}</span> Présent·e<span className="sr-only">, {r.full_name}</span>
          </button>
          <button
            type="button"
            aria-pressed={excuse}
            aria-disabled={pointer.isPending || undefined}
            onClick={() => poser(excuse ? "absent" : "excused")}
            title={excuse ? "Retirer l'excuse" : "Absent·e mais a prévenu : reçoit le remerciement comme les présent·es"}
            className={`${cible} ${excuse ? "bg-tuile-ble text-ton-attention ring-1 ring-inset ring-ton-attention/20" : "text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
            data-testid="check-in-excuse"
          >
            Excusé·e<span className="sr-only">, {r.full_name}</span>
          </button>
          <button
            ref={boutonRetirer}
            type="button"
            aria-label={`Désinscrire ${r.full_name}`}
            aria-expanded={confirmer}
            onClick={() => setConfirmer((c) => !c)}
            className={`${cible} text-texte-discret hover:text-alerte`}
            data-testid="event-registration-remove"
          >
            Désinscrire
          </button>
        </div>
      )}
      {confirmer && (
        <div className="mt-2">
          <ConfirmationEnLigne
            texte={`Désinscrire ${r.full_name} ? La personne ne recevra plus les e-mails de cet événement.`}
            libelle="Désinscrire"
            danger
            envoi={desinscrire.isPending}
            testId="event-registration-remove-confirm"
            onAnnuler={fermer}
            onConfirmer={() =>
              desinscrire.mutate(r.id, {
                onSuccess: (x) => {
                  versListe();
                  if (x.notice) annoncer(x.notice);
                },
                onError: (e) => {
                  setConfirmer(false);
                  dire(messageDe(e, ECHEC_GESTE));
                },
              })
            }
          />
        </div>
      )}
      {alerte && <div className="mt-2">{alerte}</div>}
    </li>
  );
}

function Remercier({ d, eventId, hubId, annoncer, lier, focaliser }: Commun) {
  const id = useId();
  const envoyer = useRemercier(eventId, hubId);
  const [sujet, setSujet] = useState(d.thanks.default_subject);
  const [texte, setTexte] = useState(d.thanks.default_body);
  const [manque, setManque] = useState<{ subject: boolean; body: boolean } | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const [alerte, dire] = useRefus();
  const n = d.counts.to_thank;
  const inactif = n === 0 || envoyer.isPending;

  const demander = (ev: FormEvent) => {
    ev.preventDefault();
    if (inactif) return;
    const vides = { subject: !sujet.trim(), body: !texte.trim() };
    if (vides.subject || vides.body) {
      setManque(vides);
      focaliser(vides.subject ? "sujet" : "texte");
      return;
    }
    setManque(null);
    dire(null);
    setConfirmer(true);
  };
  const fermer = () => {
    setConfirmer(false);
    bouton.current?.focus();
  };

  const erreurChamp = "Le message de remerciement a besoin d'un objet et d'un texte.";
  return (
    <section id="remercier" className={carte} aria-labelledby={`${id}-titre`} data-testid="thank-attendees">
      <h2 id={`${id}-titre`} className="m-0 text-lg font-semibold text-encre">
        Remercier les présent·es et les excusé·es
      </h2>
      <p className="m-0 mt-1 text-sm text-texte-discret" id={`${id}-aide`}>
        {n === 0
          ? "Pointe les présent·es et les excusé·es ci-dessus : le message part à chacun·e, une seule fois."
          : n === 1
            ? "Le message part à la personne pointée, une seule fois."
            : `Le message part aux ${n} personnes pointées, une seule fois.`}
      </p>
      <form onSubmit={demander} noValidate className="mt-4 flex flex-col gap-4" data-testid="thank-form">
        <div>
          <label htmlFor={`${id}-sujet`} className="block text-sm font-medium text-encre-douce">
            Objet
          </label>
          <input
            ref={lier("sujet")}
            id={`${id}-sujet`}
            value={sujet}
            maxLength={200}
            onChange={(e) => setSujet(e.target.value)}
            aria-invalid={manque?.subject || undefined}
            aria-describedby={manque?.subject ? `${id}-sujet-erreur` : undefined}
            className={`${champ} min-h-11 ${manque?.subject ? "border-alerte" : "border-filet-champ"}`}
            data-testid="thank-subject"
          />
          {manque?.subject && (
            <p id={`${id}-sujet-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
              {erreurChamp}
            </p>
          )}
        </div>
        <div>
          <label htmlFor={`${id}-texte`} className="block text-sm font-medium text-encre-douce">
            Message
          </label>
          <textarea
            ref={lier("texte")}
            id={`${id}-texte`}
            rows={6}
            value={texte}
            maxLength={5000}
            onChange={(e) => setTexte(e.target.value)}
            aria-invalid={manque?.body || undefined}
            aria-describedby={manque?.body ? `${id}-texte-erreur` : undefined}
            className={`${champ} ${manque?.body ? "border-alerte" : "border-filet-champ"}`}
            data-testid="thank-body"
          />
          {manque?.body && (
            <p id={`${id}-texte-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
              {erreurChamp}
            </p>
          )}
        </div>
        {alerte}
        <div>
          <button
            ref={bouton}
            type="submit"
            aria-disabled={inactif || undefined}
            aria-describedby={`${id}-aide`}
            aria-expanded={confirmer}
            className={plein}
            data-testid="thank-send"
          >
            {n === 0 ? "Envoyer" : n === 1 ? "Envoyer à 1 personne" : `Envoyer aux ${n} personnes`}
          </button>
        </div>
      </form>
      {confirmer && (
        <div className="mt-3">
          <ConfirmationEnLigne
            texte={n === 1 ? "Envoyer le message à 1 personne ?" : `Envoyer le message aux ${n} personnes ?`}
            libelle="Envoyer"
            envoi={envoyer.isPending}
            testId="thank-confirm"
            onAnnuler={fermer}
            onConfirmer={() =>
              envoyer.mutate(
                { subject: sujet, body: texte },
                {
                  onSuccess: (r) => {
                    fermer();
                    if (r.notice) annoncer(r.notice);
                  },
                  onError: (e) => {
                    setConfirmer(false);
                    const champs = e instanceof ApiError ? (e.details as { error?: { fields?: { subject?: boolean; body?: boolean } } }).error?.fields : undefined;
                    if (champs && (champs.subject || champs.body)) {
                      setManque({ subject: Boolean(champs.subject), body: Boolean(champs.body) });
                      focaliser(champs.subject ? "sujet" : "texte");
                    } else {
                      dire(messageDe(e, ECHEC_GESTE));
                    }
                  },
                },
              )
            }
          />
        </div>
      )}
    </section>
  );
}
