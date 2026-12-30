import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  downloadCsv,
  useToggleForm,
  useUnregister,
  useEventRegistrations,
  useOpenForm,
  usePointer,
  useThank,
  type Attendance,
  type EventRegistrations,
  type RegistrationDetails,
} from "../../api/eventRegistrations";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusAfterRender } from "../member/notebooksShared";
import { messageOf } from "../member/SharedProfile";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// Les inscriptions publiques d'un événement, côté équipe (/events/:eventId/registrations),
// d'après la v1 : la section « Inscriptions » de la fiche (`schedule_entries/registrations/_section`)
// et le pointage du jour J (`registrations#index`, `_check_in_row`). Le lien
// public et l'état du formulaire, « Copier les e-mails », l'export CSV, la
// liste avec la présence (présent·e, excusé·e, absent·e) et « Désinscrire »,
// les désinscriptions, puis le remerciement aux présent·es et aux excusé·es.
// « Configurer le formulaire » ouvre l'éditeur React (/events/:eventId/registration-form) : les pages v1 des
// inscriptions et du formulaire y redirigent (`RedirectionReact`).

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const targetClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold no-underline aria-disabled:opacity-60 ${focus}`;
const lightClass = `${targetClass} text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const fullClass = `${targetClass} bg-encre px-5 text-white hover:bg-encre-douce`;
const cardClass = "rounded-2xl border border-encre/10 bg-white p-4 shadow-sm sm:p-5";
const fieldClass = `mt-1 w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${focus}`;

type Key = "liste" | "statut" | "sujet" | "texte";

export function EventRegistrationsPage() {
  const { eventId = "" } = useParams();
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const query = useEventRegistrations(eventId, hubId);
  const d = query.data;
  const failure = initialFailure(query);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(d ? "inscriptions" : failure ? "inscriptions-echec" : null, h1);
  const notFound = query.error instanceof ApiError && (query.error.status === 404 || query.error.status === 403);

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
      {failure ? (
        notFound ? (
          <p className="m-0 text-encre-douce">Cet événement est introuvable, ou tu n'y as pas accès.</p>
        ) : (
          <Failure quoi="les inscriptions" query={query} testId="event-registrations-echec" />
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
  const [announcement, announce] = useAnnouncer();
  const { lier: link, focus: focusOn } = useFocusAfterRender<Key>();
  const actions = !d.impersonation;
  return (
    <>
      <p role="status" className={announcement ? "m-0 rounded-xl bg-tuile-lavande px-3 py-2 text-sm font-semibold text-prune [overflow-wrap:anywhere]" : "sr-only"} data-testid="event-registrations-notice">
        {announcement}
      </p>
      {d.impersonation && (
        <p className="m-0 rounded-xl bg-tuile-ble px-3 py-2 text-sm text-ton-attention" data-testid="event-registrations-impersonation">
          En prise d'identité, les inscriptions se lisent mais aucun geste ne se fait au nom de la personne.
        </p>
      )}
      <Status d={d} eventId={eventId} hubId={hubId} gestes={actions} announce={announce} lier={link} focus={focusOn} />
      {d.form && (
        <>
          <List d={d} eventId={eventId} hubId={hubId} gestes={actions} announce={announce} lier={link} focus={focusOn} />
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
          {actions && <Thank d={d} eventId={eventId} hubId={hubId} announce={announce} lier={link} focus={focusOn} />}
        </>
      )}
    </>
  );
}

type Shared = {
  d: EventRegistrations;
  eventId: string;
  hubId: number | null;
  announce: (t: string) => void;
  lier: (c: Key) => (el: HTMLElement | null) => void;
  focus: (c: Key) => void;
};

// Le refus d'un geste, redit à chaque fois (clé sur le tour), focalisé.
function useRefusal() {
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (refusal) ref.current?.focus();
  }, [refusal]);
  const say = (text: string | null) => setRefusal((r) => (text === null ? null : { texte: text, n: (r?.n ?? 0) + 1 }));
  const alert = refusal && (
    <p key={refusal.n} ref={ref} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte [overflow-wrap:anywhere] focus:outline-none" data-testid="event-registrations-error">
      {refusal.texte}
    </p>
  );
  return [alert, say] as const;
}

const ACTION_FAILURE = "Ça n'a pas abouti. Réessaie dans un instant.";

function Status({ d, eventId, hubId, gestes: actions, announce, lier: link, focus: focusOn }: Shared & { gestes: boolean }) {
  const title = useId();
  const open = useOpenForm(eventId, hubId);
  const toggle = useToggleForm(eventId, hubId);
  const [alert, say] = useRefusal();
  // useAnnouncer vide la région puis la remplit : un même texte, redit à chaque clic.
  const [copy, setCopy] = useAnnouncer();
  const form = d.form;

  const copyLink = async () => {
    if (!form) return;
    try {
      await navigator.clipboard.writeText(form.public_url);
      setCopy("Lien copié.");
    } catch {
      setCopy("La copie n'a pas abouti : sélectionne le lien pour le copier.");
    }
  };

  return (
    <section className={cardClass} aria-labelledby={title} data-testid="event-registrations-status">
      <h2 ref={link("statut")} tabIndex={-1} id={title} className="m-0 text-lg font-semibold text-encre focus:outline-none">
        Le formulaire public
      </h2>
      {!form ? (
        <div className="mt-2 flex flex-col items-start gap-3">
          <p className="m-0 text-sm text-encre-douce">
            {d.can_open
              ? "Les inscriptions publiques ne sont pas ouvertes : un formulaire à partager pour les chantiers participatifs et les journées bénévoles."
              : "Événement annulé : les inscriptions publiques ne s'ouvrent pas."}
          </p>
          {actions && d.can_open && (
            <button
              type="button"
              className={fullClass}
              aria-disabled={open.isPending || undefined}
              data-testid="event-registrations-open"
              onClick={() => {
                if (open.isPending) return;
                say(null);
                open.mutate(undefined, {
                  onSuccess: (r) => {
                    focusOn("statut");
                    if (r.notice) announce(r.notice);
                  },
                  onError: (e) => say(messageOf(e, ACTION_FAILURE)),
                });
              }}
            >
              {open.isPending ? "Ouverture…" : "Ouvrir les inscriptions publiques"}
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
              <button type="button" onClick={() => void copyLink()} className={lightClass} data-testid="event-registrations-copy-link">
                Copier le lien
              </button>
            </div>
          )}
          <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only">
            {copy}
          </p>
          <div className="flex flex-wrap gap-2">
            {actions && form.can_toggle && (
              <button
                type="button"
                className={lightClass}
                aria-disabled={toggle.isPending || undefined}
                data-testid="event-registrations-toggle"
                onClick={() => {
                  if (toggle.isPending) return;
                  say(null);
                  toggle.mutate(!form.enabled, {
                    onSuccess: (r) => r.notice && announce(r.notice),
                    onError: (e) => say(messageOf(e, ACTION_FAILURE)),
                  });
                }}
              >
                {form.enabled ? "Fermer les inscriptions" : "Rouvrir les inscriptions"}
              </button>
            )}
            <Link to={`/events/${eventId}/registration-form${hubId ? `?hub=${hubId}` : ""}`} className={lightClass} data-testid="event-registrations-configure">
              Configurer le formulaire
            </Link>
          </div>
        </div>
      )}
      {alert}
    </section>
  );
}

function List({ d, eventId, hubId, gestes: actions, announce, lier: link, focus: focusOn }: Shared & { gestes: boolean }) {
  const title = useId();
  // useAnnouncer vide la région puis la remplit : un même texte, redit à chaque clic.
  const [copy, setCopy] = useAnnouncer();
  const [csv, setCsv] = useState<{ etat: "idle" | "pending" | "echec"; n: number }>({ etat: "idle", n: 0 });
  const { total, present, excused } = d.counts;

  const copyEmails = async () => {
    try {
      await navigator.clipboard.writeText(d.emails);
      setCopy("E-mails copiés.");
    } catch {
      setCopy("La copie n'a pas abouti. Réessaie.");
    }
  };
  const exporting = () => {
    if (csv.etat === "pending") return;
    setCsv((c) => ({ etat: "pending", n: c.n }));
    downloadCsv(eventId, hubId).then(
      () => setCsv((c) => ({ etat: "idle", n: c.n })),
      () => setCsv((c) => ({ etat: "echec", n: c.n + 1 })),
    );
  };

  return (
    <section aria-labelledby={title} className="flex flex-col gap-3" data-testid="event-registrations">
      <div className="flex flex-wrap items-end justify-between gap-3">
        <div className="min-w-0">
          <h2 ref={link("liste")} tabIndex={-1} id={title} className="m-0 text-lg font-semibold text-encre focus:outline-none">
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
            <button type="button" className={lightClass} onClick={() => void copyEmails()} data-testid="event-registrations-copy-emails">
              {total === 1 ? "Copier l'e-mail" : `Copier les ${total} e-mails`}
            </button>
            <button type="button" className={lightClass} aria-disabled={csv.etat === "pending" || undefined} onClick={exporting} data-testid="event-registrations-csv">
              {csv.etat === "pending" ? "Export…" : "Exporter (CSV)"}
            </button>
          </div>
        )}
      </div>
      <p role="status" className="m-0 text-sm font-semibold text-ton-succes empty:sr-only" data-testid="event-registrations-copied">
        {copy}
      </p>
      {csv.etat === "echec" && (
        <p key={csv.n} role="alert" className="m-0 text-sm font-semibold text-alerte">
          L'export n'a pas abouti. Réessaie.
        </p>
      )}
      {total === 0 ? (
        <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret" data-testid="event-registrations-empty">
          Personne ne s'est encore inscrit. Partage le lien public ci-dessus.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="check-in-list">
          {d.registrations.map((r) => (
            <Row key={r.id} r={r} eventId={eventId} hubId={hubId} gestes={actions} announce={announce} toList={() => focusOn("liste")} />
          ))}
        </ul>
      )}
    </section>
  );
}

function Row({
  r,
  eventId,
  hubId,
  gestes: actions,
  announce,
  toList,
}: {
  r: RegistrationDetails;
  eventId: string;
  hubId: number | null;
  gestes: boolean;
  announce: (t: string) => void;
  toList: () => void;
}) {
  const pointer = usePointer(eventId, hubId);
  const unregister = useUnregister(eventId, hubId);
  const [confirm, setConfirm] = useState(false);
  const removeButton = useRef<HTMLButtonElement>(null);
  const [alert, say] = useRefusal();
  const present = r.attendance === "present";
  const excuse = r.attendance === "excused";

  const set = (status: Attendance) => {
    if (pointer.isPending) return;
    say(null);
    pointer.mutate({ registrationId: r.id, status }, { onError: (e) => say(messageOf(e, ACTION_FAILURE)) });
  };
  const close = () => {
    setConfirm(false);
    removeButton.current?.focus();
  };

  const state = present ? `Présent·e · ${r.checked_in_label ?? ""}` : excuse ? "Excusé·e" : "Pas encore là";
  return (
    <li
      className={`rounded-2xl border p-3 sm:p-4 ${present ? "border-ton-succes/20 bg-tuile-pousse" : excuse ? "border-ton-attention/20 bg-tuile-ble" : "border-encre/10 bg-white"}`}
      data-testid="check-in-row"
      data-attendance={r.attendance}
    >
      <div className="flex min-w-0 flex-wrap items-start justify-between gap-x-3 gap-y-1">
        <h3 className="m-0 min-w-0 text-base font-semibold text-encre [overflow-wrap:anywhere]">{r.full_name}</h3>
        <span className={`text-sm font-medium ${present ? "text-ton-succes" : excuse ? "text-ton-attention" : "text-texte-discret"}`} data-testid="check-in-status">
          {state}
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
      {actions && (
        <div className="mt-3 flex flex-wrap gap-2">
          <button
            type="button"
            aria-pressed={present}
            aria-disabled={pointer.isPending || undefined}
            onClick={() => set(present ? "absent" : "present")}
            className={`${targetClass} ${present ? "bg-vert-action text-white" : "text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
            data-testid="check-in-toggle"
          >
            <span aria-hidden="true">{present ? "✓" : "○"}</span> Présent·e<span className="sr-only">, {r.full_name}</span>
          </button>
          <button
            type="button"
            aria-pressed={excuse}
            aria-disabled={pointer.isPending || undefined}
            onClick={() => set(excuse ? "absent" : "excused")}
            title={excuse ? "Retirer l'excuse" : "Absent·e mais a prévenu : reçoit le remerciement comme les présent·es"}
            className={`${targetClass} ${excuse ? "bg-tuile-ble text-ton-attention ring-1 ring-inset ring-ton-attention/20" : "text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
            data-testid="check-in-excuse"
          >
            Excusé·e<span className="sr-only">, {r.full_name}</span>
          </button>
          <button
            ref={removeButton}
            type="button"
            aria-label={`Désinscrire ${r.full_name}`}
            aria-expanded={confirm}
            onClick={() => setConfirm((c) => !c)}
            className={`${targetClass} text-texte-discret hover:text-alerte`}
            data-testid="event-registration-remove"
          >
            Désinscrire
          </button>
        </div>
      )}
      {confirm && (
        <div className="mt-2">
          <ConfirmationOnline
            texte={`Désinscrire ${r.full_name} ? La personne ne recevra plus les e-mails de cet événement.`}
            libelle="Désinscrire"
            danger
            envoi={unregister.isPending}
            testId="event-registration-remove-confirm"
            onCancel={close}
            onConfirm={() =>
              unregister.mutate(r.id, {
                onSuccess: (x) => {
                  toList();
                  if (x.notice) announce(x.notice);
                },
                onError: (e) => {
                  setConfirm(false);
                  say(messageOf(e, ACTION_FAILURE));
                },
              })
            }
          />
        </div>
      )}
      {alert && <div className="mt-2">{alert}</div>}
    </li>
  );
}

function Thank({ d, eventId, hubId, announce, lier: link, focus: focusOn }: Shared) {
  const id = useId();
  const send = useThank(eventId, hubId);
  const [topic, setTopic] = useState(d.thanks.default_subject);
  const [text, setText] = useState(d.thanks.default_body);
  const [missing, setMissing] = useState<{ subject: boolean; body: boolean } | null>(null);
  const [confirm, setConfirm] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const [alert, say] = useRefusal();
  const n = d.counts.to_thank;
  const inactive = n === 0 || send.isPending;

  const request = (ev: FormEvent) => {
    ev.preventDefault();
    if (inactive) return;
    const empty = { subject: !topic.trim(), body: !text.trim() };
    if (empty.subject || empty.body) {
      setMissing(empty);
      focusOn(empty.subject ? "sujet" : "texte");
      return;
    }
    setMissing(null);
    say(null);
    setConfirm(true);
  };
  const close = () => {
    setConfirm(false);
    button.current?.focus();
  };

  const fieldError = "Le message de remerciement a besoin d'un objet et d'un texte.";
  return (
    <section id="remercier" className={cardClass} aria-labelledby={`${id}-titre`} data-testid="thank-attendees">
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
      <form onSubmit={request} noValidate className="mt-4 flex flex-col gap-4" data-testid="thank-form">
        <div>
          <label htmlFor={`${id}-sujet`} className="block text-sm font-medium text-encre-douce">
            Objet
          </label>
          <input
            ref={link("sujet")}
            id={`${id}-sujet`}
            value={topic}
            maxLength={200}
            onChange={(e) => setTopic(e.target.value)}
            aria-invalid={missing?.subject || undefined}
            aria-describedby={missing?.subject ? `${id}-sujet-erreur` : undefined}
            className={`${fieldClass} min-h-11 ${missing?.subject ? "border-alerte" : "border-filet-champ"}`}
            data-testid="thank-subject"
          />
          {missing?.subject && (
            <p id={`${id}-sujet-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
              {fieldError}
            </p>
          )}
        </div>
        <div>
          <label htmlFor={`${id}-texte`} className="block text-sm font-medium text-encre-douce">
            Message
          </label>
          <textarea
            ref={link("texte")}
            id={`${id}-texte`}
            rows={6}
            value={text}
            maxLength={5000}
            onChange={(e) => setText(e.target.value)}
            aria-invalid={missing?.body || undefined}
            aria-describedby={missing?.body ? `${id}-texte-erreur` : undefined}
            className={`${fieldClass} ${missing?.body ? "border-alerte" : "border-filet-champ"}`}
            data-testid="thank-body"
          />
          {missing?.body && (
            <p id={`${id}-texte-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
              {fieldError}
            </p>
          )}
        </div>
        {alert}
        <div>
          <button
            ref={button}
            type="submit"
            aria-disabled={inactive || undefined}
            aria-describedby={`${id}-aide`}
            aria-expanded={confirm}
            className={fullClass}
            data-testid="thank-send"
          >
            {n === 0 ? "Envoyer" : n === 1 ? "Envoyer à 1 personne" : `Envoyer aux ${n} personnes`}
          </button>
        </div>
      </form>
      {confirm && (
        <div className="mt-3">
          <ConfirmationOnline
            texte={n === 1 ? "Envoyer le message à 1 personne ?" : `Envoyer le message aux ${n} personnes ?`}
            libelle="Envoyer"
            envoi={send.isPending}
            testId="thank-confirm"
            onCancel={close}
            onConfirm={() =>
              send.mutate(
                { subject: topic, body: text },
                {
                  onSuccess: (r) => {
                    close();
                    if (r.notice) announce(r.notice);
                  },
                  onError: (e) => {
                    setConfirm(false);
                    const fields = e instanceof ApiError ? (e.details as { error?: { fields?: { subject?: boolean; body?: boolean } } }).error?.fields : undefined;
                    if (fields && (fields.subject || fields.body)) {
                      setMissing({ subject: Boolean(fields.subject), body: Boolean(fields.body) });
                      focusOn(fields.subject ? "sujet" : "texte");
                    } else {
                      say(messageOf(e, ACTION_FAILURE));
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
