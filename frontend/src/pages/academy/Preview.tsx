import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { usePreview, type PreviewPage } from "../../api/academyPreview";
import { useSettingsAction, type SettingsAction } from "../../api/academySettings";
import { ApiError } from "../../api/client";
import { Card } from "../../ui/Card";
import { CardHead, homeCard } from "../home/parts";
import { dates, SessionHeader, euros, AppLink } from "./SessionHeader";
import { RemainingCard } from "./overview/RemainingCard";
import { ClassSessionsCard } from "./overview/ClassSessionsCard";
import { EmailsCard, Gauges } from "./overview/Side";
import { SessionThread } from "./Attendances";
import { PeopleChoice, failureMessage } from "./Settings";

// « Vue d'ensemble » d'une session (maquette du 2026-12-30) : ce qu'il reste à faire pour l'étape en cours, les
// prochaines séances, les deux jauges, les infos pratiques et les e-mails qui partiront seuls. « Modifier » ouvre la
// fiche ligne à ligne et la note, écrites par les portes des Réglages : PATCH /projects/:id (nom, dates) et PATCH
// /projects/:id/training (le reste). Une séance s'ajoute et se modifie dans son écran (`/academy/sessions/:id/classes/…`),
// d'où l'on revient ici avec une annonce ; qui ne fait que lire l'ouvre dans la fiche de l'agenda (`/events/:id`).
// Rien ne s'enregistre au changement d'un champ : « Enregistrer » le fait.
// Pas de texte d'intro sur les pages Academy.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const mainClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre`;
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
const editClass = `inline-flex min-h-11 flex-none items-center rounded-full px-2 text-sm font-bold text-prune underline ${focus}`;

// Le message de la v1 après une écriture de la fiche (`flash.academio_activities.updated`).
const UPDATED = "Activité mise à jour.";
const NOT_FILLED = "Non renseigné";

export function Preview() {
  const { id } = useParams();
  const page = usePreview(id);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <SessionThread id={id} name={page.data?.header.session.name} page="Vue d'ensemble" />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la session…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la session.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <SessionHeader header={page.data.header} active="overview" />
          <Content page={page.data} />
        </>
      )}
    </div>
  );
}

// Un geste de la page : la ligne (ou la note) qui agit, ce qu'on envoie.
type Act = (key: string, g: SettingsAction, after: () => void) => void;

function Content({ page }: { page: PreviewPage }) {
  const action = useSettingsAction(page.project_id);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<{ key: string; message: string } | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  // De retour d'une séance (ajoutée, modifiée, supprimée) : l'annonce est dite,
  // et le focus va au titre « Séances », jamais au corps de la page.
  // L'annonce se lit UNE fois puis s'efface de l'historique : un rechargement
  // ou un retour arrière ne la redit pas.
  const location = useLocation();
  const navigate = useNavigate();
  const back = (location.state as { announcement?: string } | null)?.announcement;
  const classSessionTitle = useRef<HTMLSpanElement>(null);
  useEffect(() => {
    if (!back) return;
    setAnnouncement(back);
    classSessionTitle.current?.focus();
    navigate(location.pathname + location.search, { replace: true, state: null });
  }, [back, navigate, location.pathname, location.search]);

  const act: Act = (key, g, after) => {
    if (action.isPending) return;
    setError(null);
    action.mutate(g, {
      onSuccess: () => {
        // Vider puis remplir : la même phrase deux fois de suite se redit.
        setAnnouncement("");
        clearTimeout(timer.current);
        timer.current = setTimeout(() => setAnnouncement(UPDATED), 50);
        after();
      },
      onError: (e) => setError({ key: key, message: failureMessage(e, g) }),
    });
  };
  const tools = { can_act: act, busy: action.isPending, refusal: (key: string) => (error?.key === key ? error.message : null), forget: () => setError(null) };

  return (
    <>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {/* On a phone, one column with the gauges first; the two columns dissolve (`contents`). */}
      <div className="flex flex-col gap-4 lg:grid lg:grid-cols-[minmax(0,1.75fr)_minmax(0,1fr)] lg:items-start lg:gap-5">
        <div className="contents lg:flex lg:min-w-0 lg:flex-col lg:gap-5">
          {!page.reading && <RemainingCard lines={page.remaining} otherTasks={page.other_tasks} tasksUrl={page.header.tabs.find((o) => o.key === "tasks")?.url} />}
          <ClassSessionsCard class_sessions={page.class_sessions} addUrl={page.add_class_session} programTo={`/academy/sessions/${page.id}/program`} heading={classSessionTitle} />
        </div>
        <div className="contents lg:flex lg:min-w-0 lg:flex-col lg:gap-5">
          <Gauges page={page} />
          <Infos page={page} tools={tools} />
          <EmailsCard emails={page.emails_auto} />
        </div>
      </div>
    </>
  );
}

type Tools = { can_act: Act; busy: boolean; refusal: (key: string) => string | null; forget: () => void };

function Refusal({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 w-full text-sm font-semibold text-alerte">
      {message}
    </p>
  );
}

// Les boutons d'un petit formulaire : « Enregistrer » reste un vrai bouton
// pendant l'envoi (le focus ne tombe pas), signalé occupé.
function Buttons({ busy, cancel }: { busy: boolean; cancel: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={busy || undefined} className={mainClass}>
        {busy ? "Enregistrement…" : "Enregistrer"}
      </button>
      <button type="button" onClick={cancel} className={secondaryClass}>
        Annuler
      </button>
    </div>
  );
}

// ── La note du coordinateur ─────────────────────────────────────────────────

function Note({ page, tools }: { page: PreviewPage; tools: Tools }) {
  const [open, setOpen] = useState(false);
  const [text, setText] = useState(page.note);
  const toggle = useRef<HTMLButtonElement>(null);
  const zone = useRef<HTMLTextAreaElement>(null);
  const idForm = useId();

  useEffect(() => {
    if (open) zone.current?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    tools.forget();
    requestAnimationFrame(() => toggle.current?.focus());
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (tools.busy) return;
    tools.can_act("note", { gesture: "formation", fields: { coordinator_note: text } }, close);
  };

  return (
    <section aria-labelledby="note-titre" data-testid="note" className="border-t border-encre/7 py-3">
      <div className="flex items-center justify-between gap-3">
        <h3 id="note-titre" className="m-0 text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">
          Note du coordinateur
        </h3>
        {!page.reading && (
          <button
            ref={toggle}
            type="button"
            aria-expanded={open}
            aria-controls={idForm}
            onClick={() => {
              if (open) close();
              else {
                setText(page.note);
                setOpen(true);
              }
            }}
            className={editClass}
          >
            Modifier{" "}
            <span className="sr-only">la note</span>
          </button>
        )}
      </div>
      {page.note ? (
        <p className="m-0 mt-2 whitespace-pre-line rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre ring-1 ring-inset ring-ton-attention/20 [overflow-wrap:anywhere]">{page.note}</p>
      ) : (
        <p className="m-0 mt-2 text-sm text-texte-discret">Aucune note pour l'instant. Une ligne pour l'équipe : ce qu'il ne faut pas oublier.</p>
      )}
      {open && (
        <form id={idForm} onSubmit={send} className="mt-3 flex flex-col gap-2">
          <label className={labelClass}>
            Note du coordinateur
            <textarea
              ref={zone}
              value={text}
              onChange={(e) => setText(e.target.value)}
              rows={3}
              placeholder="Ce qu'il ne faut pas oublier pour cette session…"
              className={`${fieldClass} py-2`}
            />
          </label>
          <Refusal message={tools.refusal("note")} />
          <Buttons busy={tools.busy} cancel={close} />
        </form>
      )}
    </section>
  );
}

// ── Les infos pratiques ─────────────────────────────────────────────────────

function Infos({ page, tools }: { page: PreviewPage; tools: Tools }) {
  const [editing, setEditing] = useState(false);
  const f = page.record_sheet;
  const channels = page.header.session.rooms ?? [];
  const price = page.price;
  const rows: { label: string; value: ReactNode; mobileOnly?: boolean }[] = [
    { label: "Activité", value: page.header.session.type ? <AppLink url={page.header.session.type.url} className={`text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-encre ${focus}`}>{page.header.session.type.name}</AppLink> : (f.type?.name ?? NOT_FILLED) },
    { label: "Prix", value: price ? `${euros(price.cents)}${price.deposit_cents ? `, acompte ${euros(price.deposit_cents)}` : ""}` : "Pas encore fixé" },
    { label: "Inscriptions", value: f.mode_label },
    ...(page.note ? [{ label: "Note", value: <span className="whitespace-pre-line">{page.note}</span> }] : []),
    ...channels.map((channel) => ({
      label: "Salon",
      mobileOnly: true,
      value: (
        <AppLink url={channel.url} className={`text-prune underline underline-offset-2 ${focus}`}>
          {channel.name}
        </AppLink>
      ),
    })),
  ];
  return (
    <Card className={homeCard} aria-labelledby="infos-titre" data-testid="infos">
      <CardHead id="infos-titre" title="Infos pratiques">
        {!page.reading && (
          <button
            type="button"
            aria-expanded={editing}
            onClick={() => {
              tools.forget();
              setEditing((x) => !x);
            }}
            className={`inline-flex min-h-11 cursor-pointer items-center border-0 bg-transparent p-0 text-courant font-bold text-prune underline underline-offset-2 hover:text-encre md:min-h-8 ${focus}`}
          >
            {editing ? "Terminer" : "Modifier"} <span className="sr-only">les infos pratiques</span>
          </button>
        )}
      </CardHead>
      {editing ? (
        <>
          <RecordView page={page} tools={tools} />
          <Note page={page} tools={tools} />
          {page.header.settings && (
            <p className="m-0 text-courant">
              <Link to={page.header.settings.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                Prix, packs, accès et checklist : dans les Réglages.
              </Link>
            </p>
          )}
        </>
      ) : (
        <dl className="m-0 mb-2 flex flex-col gap-2.5 text-courant">
          {rows.map((l) => (
            <div key={`${l.label}-${l.mobileOnly ? "m" : ""}`} className={`grid grid-cols-[6.5rem_minmax(0,1fr)] ${l.mobileOnly ? "md:hidden" : ""}`}>
              <dt className="text-texte-discret">{l.label}</dt>
              <dd className="m-0 font-bold text-encre [overflow-wrap:anywhere]">{l.value}</dd>
            </div>
          ))}
        </dl>
      )}
    </Card>
  );
}

// ── La fiche ────────────────────────────────────────────────────────────────

type Row = { key: string; label: string; value: ReactNode };

function RecordView({ page, tools }: { page: PreviewPage; tools: Tools }) {
  const f = page.record_sheet;
  const [isOpen, setOpen] = useState<string | null>(null);
  const rows: Row[] = [
    { key: "nom", label: "Nom", value: f.name },
    { key: "dates", label: "Dates", value: dates(f.from, f.until) ?? NOT_FILLED },
    {
      key: "type",
      label: "Activité",
      value: f.type ? (
        <span className="inline-flex items-center gap-1.5">
          <span aria-hidden="true" className="inline-block h-2 w-2 flex-none rounded-full" style={{ background: f.type.color ?? "var(--color-pole-academy)" }} />
          {f.type.name}
        </span>
      ) : (
        NOT_FILLED
      ),
    },
    { key: "lieu", label: "Lieu", value: f.location?.name ?? NOT_FILLED },
    { key: "places", label: "Places", value: f.places > 0 ? String(f.places) : "Sans limite" },
    { key: "inscriptions", label: "Inscriptions", value: f.mode_label },
    { key: "statut", label: "Statut", value: f.status_label },
    { key: "formateurs", label: "Formateur·rices", value: f.trainers.length ? f.trainers.map((p) => p.name).join(", ") : NOT_FILLED },
  ];

  return (
    <dl className="m-0 border-t border-encre/10" data-testid="fiche">
      {rows.map((l) => (
        <RecordRow
          key={l.key}
          row={l}
          page={page}
          tools={tools}
          open={isOpen === l.key}
          open_action={() => {
            tools.forget();
            setOpen(l.key);
          }}
          close={() => setOpen(null)}
        />
      ))}
    </dl>
  );
}

function RecordRow({
  row,
  page,
  tools,
  open: isOpen,
  open_action: open,
  close,
}: {
  row: Row;
  page: PreviewPage;
  tools: Tools;
  open: boolean;
  open_action: () => void;
  close: () => void;
}) {
  const toggle = useRef<HTMLButtonElement>(null);
  const idForm = useId();
  const returnFocus = () => {
    close();
    tools.forget();
    requestAnimationFrame(() => toggle.current?.focus());
  };

  return (
    // dl > div ne porte que dt et dd : le bouton et le formulaire vivent dans le dd.
    <div className="border-b border-encre/7 py-3 last:border-0" data-testid={`fiche-${row.key}`}>
      <dt className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{row.label}</dt>
      <dd className="m-0 mt-0.5">
        <div className="flex items-start justify-between gap-3">
          <span className="min-w-0 text-sm text-encre [overflow-wrap:anywhere]">{row.value}</span>
          {!page.reading && page.form && (
            <button
              ref={toggle}
              type="button"
              aria-expanded={isOpen}
              aria-controls={idForm}
              onClick={() => (isOpen ? returnFocus() : open())}
              className={`${editClass} -my-2.5`}
            >
              Modifier{" "}
              <span className="sr-only">{`: ${row.label}`}</span>
            </button>
          )}
        </div>
        {isOpen && page.form && (
          <RowForm id={idForm} itemKey={row.key} label={row.label} page={page} tools={tools} cancel={returnFocus} />
        )}
      </dd>
    </div>
  );
}

function RowForm({
  id,
  itemKey: key,
  label,
  page,
  tools,
  cancel,
}: {
  id: string;
  itemKey: string;
  label: string;
  page: PreviewPage;
  tools: Tools;
  cancel: () => void;
}) {
  const f = page.record_sheet;
  const fo = page.form!;
  const [name, setName] = useState(f.name);
  const [from, setFrom] = useState(f.from ?? "");
  const [to, setTo] = useState(f.until ?? "");
  const [type, setType] = useState(f.type ? String(f.type.id) : "");
  const [venue, setVenue] = useState(f.location ? String(f.location.id) : "");
  const [seats, setSeats] = useState(String(f.places));
  const [mode, setMode] = useState(f.mode);
  const [status, setStatus] = useState(f.status);
  const [trainers, setTrainers] = useState(f.trainers.map((p) => p.id));
  const [empty, setEmpty] = useState(false);
  // « Places » est un champ texte au clavier numérique, et non `type="number"` :
  // en fr-BE, un nombre tapé « 12,5 » y devient 125 sans rien dire.
  const [invalidSeats, setInvalidSeats] = useState(false);
  const first = useRef<HTMLElement | null>(null);
  const help = useId();

  useEffect(() => {
    (first.current ?? document.getElementById(id)?.querySelector<HTMLElement>("input, select, textarea"))?.focus();
  }, [id]);

  const action = (): SettingsAction | null => {
    switch (key) {
      case "nom":
        return { gesture: "session", fields: { name: name.trim() } };
      case "dates":
        return { gesture: "session", fields: { starts_on: from, ends_on: to } };
      case "type":
        return { gesture: "formation", fields: { training_type_id: type ? Number(type) : null } };
      case "lieu":
        return { gesture: "formation", fields: { training_location_id: venue ? Number(venue) : null } };
      case "places":
        return { gesture: "formation", fields: { max_participants: Number(seats.trim() || 0) } };
      case "inscriptions":
        return { gesture: "formation", fields: { registration_mode: mode } };
      case "statut":
        return { gesture: "formation", fields: { academy_status: status } };
      case "formateurs":
        return { gesture: "formation", fields: { facilitator_ids: trainers } };
      default:
        return null;
    }
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (tools.busy) return;
    // Vide vaut 0 (sans limite), comme en v1 ; seul un nombre non entier est refusé.
    if (key === "places" && !/^\d*$/.test(seats.trim())) {
      setInvalidSeats(true);
      first.current?.focus();
      return;
    }
    if (key === "nom" && !name.trim()) {
      setEmpty(true);
      first.current?.focus();
      return;
    }
    const g = action();
    if (g) tools.can_act(key, g, cancel);
  };

  const choice = (value: string, change: (v: string) => void, options: { value: string; label: string }[], no?: boolean) => (
    <label className={labelClass}>
      {label}
      <select ref={(n) => void (first.current = n)} value={value} onChange={(e) => change(e.target.value)} className={fieldClass}>
        {no && <option value="">Aucun</option>}
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
    </label>
  );

  return (
    <form id={id} onSubmit={send} noValidate className="mt-3 flex flex-col gap-3" aria-label={`Modifier : ${label}`}>
      {key === "nom" && (
        <div className={labelClass}>
          <label htmlFor={`${id}-nom`}>Nom</label>
          <input
            id={`${id}-nom`}
            ref={(n) => void (first.current = n)}
            value={name}
            onChange={(e) => {
              setName(e.target.value);
              setEmpty(false);
            }}
            required
            aria-invalid={empty || undefined}
            aria-describedby={empty ? `${id}-vide` : undefined}
            className={fieldClass}
          />
          {empty && (
            <span id={`${id}-vide`} className="font-semibold text-alerte">
              Donne un nom à la session.
            </span>
          )}
        </div>
      )}
      {key === "dates" && (
        <div className="grid grid-cols-1 gap-2 min-[360px]:grid-cols-2">
          <label className={labelClass}>
            Début
            <input ref={(n) => void (first.current = n)} type="date" value={from} onChange={(e) => setFrom(e.target.value)} className={fieldClass} />
          </label>
          <label className={labelClass}>
            Fin
            <input type="date" value={to} onChange={(e) => setTo(e.target.value)} className={fieldClass} />
          </label>
        </div>
      )}
      {key === "type" && choice(type, setType, fo.types.map((t) => ({ value: String(t.id), label: t.name })), true)}
      {key === "lieu" && choice(venue, setVenue, fo.locations.map((l) => ({ value: String(l.id), label: l.name })), true)}
      {key === "places" && (
        <div className={labelClass}>
          <label htmlFor={`${id}-places`}>Places</label>
          <input
            id={`${id}-places`}
            ref={(n) => void (first.current = n)}
            type="text"
            inputMode="numeric"
            autoComplete="off"
            value={seats}
            onChange={(e) => {
              setSeats(e.target.value);
              setInvalidSeats(false);
            }}
            aria-invalid={invalidSeats || undefined}
            aria-describedby={invalidSeats ? `${help} ${id}-places-erreur` : help}
            className={`${fieldClass} max-w-[8rem]`}
          />
          <span id={help} className="font-normal text-texte-discret">
            0 = sans limite (ou la somme des quotas des tarifs).
          </span>
          {invalidSeats && (
            <span id={`${id}-places-erreur`} className="font-semibold text-alerte">
              Écris un nombre entier de places, sans virgule.
            </span>
          )}
        </div>
      )}
      {key === "inscriptions" && choice(mode, setMode, fo.modes.map((m) => ({ value: m.key, label: m.label })))}
      {key === "statut" && choice(status, setStatus, fo.statuses.map((s) => ({ value: s.key, label: s.label })))}
      {key === "formateurs" && (
        <PeopleChoice
          title="Formateur·rices"
          textHelp="Les contacts du Réseau Academy. Un animateur qui a un compte My Semisto y voit l'activité et peut y déposer des documents."
          proposable={fo.offerable_trainers}
          chosen={trainers}
          onChange={setTrainers}
        />
      )}
      <Refusal message={tools.refusal(key)} />
      <Buttons busy={tools.busy} cancel={cancel} />
    </form>
  );
}
