import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { useClassSessionAction, useClassSession, type ClassSessionAction, type ClassSessionPage, type Reach } from "../../api/academyClassSession";
import { ApiError } from "../../api/client";
import { sanitize } from "../messaging/rich";
import { DocumentEditor } from "../messaging/RichEditor";
import { SessionHeader, AppLink } from "./SessionHeader";
import { SessionThread } from "./Attendances";
import { PeopleChoice } from "./Settings";
import { editableNotes } from "./TypePage";

// Ajouter ou modifier une séance d'une session, d'après le composer v1
// (`schedule_entries/_form`) sur un projet Academy : titre, début, fin, journée
// entière, sur plusieurs jours, la logistique (point de rendez-vous,
// hébergement, repas, à emporter, animateurs) et, sur une série, la portée de
// la modification. La répétition, le mode et le type de réunion, les
// organisateurs et les participants restent dans le composer de l'agenda
// (`/events/:id/edit`, « Plus d'options »). Une séance existante s'annule (avec un motif), se rétablit et
// se supprime, comme depuis le ··· de la fiche v1.
// Rien ne s'enregistre au changement d'un champ : « Enregistrer » le fait.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
const mainClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border border-encre/20 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`;
const danger = `${buttonClass} border-2 border-alerte bg-white text-alerte aria-disabled:cursor-wait aria-disabled:opacity-70`;
const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const cardClass = "rounded-[22px] bg-white p-4 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] sm:p-6";
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] font-normal text-encre ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre";
const helpClass = "m-0 text-sm font-normal text-texte-discret";
const sectionTitleClass = "m-0 text-[19px] font-black text-encre";

export const ANNOUNCEMENTS = { added: "Séance ajoutée.", edited: "Séance mise à jour.", deleted: "Séance supprimée." } as const;

export function classSessionMessage(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : ses séances ne se changent pas d'ici.";
    if (e.code === "meeting_state") {
      const reason = (e.details as { error?: { reason?: string } }).error?.reason;
      return reason ? `Impossible : ${reason}.` : "La séance a changé d'état entre-temps. Recharge la page.";
    }
    if (e.code === "organizers_only") return "Seul·e un·e organisateur·rice de la séance peut faire ça.";
    if (e.code === "invalid") {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages ?? [];
      return messages.length ? `Pas enregistré : ${messages.join(", ")}.` : "Pas enregistré : un champ n'est pas valide.";
    }
    if (e.status === 404) return "Cette séance est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

export function ClassSession() {
  const { id, classSessionId } = useParams();
  const page = useClassSession(id, classSessionId);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);
  const fresh = classSessionId === undefined;
  const pageTitle = fresh ? "Nouvelle séance" : "Modifier la séance";

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <SessionThread id={id} name={page.data?.header.session.name} page={pageTitle} parent={{ label: "Vue d'ensemble", to: `/academy/sessions/${id}/overview` }} />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de la séance…
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la séance.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">
            Cette séance est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={`/academy/sessions/${id}/overview`} className={linkClass}>
              Revenir à l'aperçu
            </Link>
          </p>
        )
      ) : (
        <>
          <SessionHeader header={page.data.header} active="overview" />
          {/* La clé remet le formulaire à zéro quand on passe d'une séance à l'autre. */}
          <Content key={`${page.data.id ?? "new"}`} page={page.data} pageTitle={pageTitle} />
        </>
      )}
    </div>
  );
}

// ── Les dates : chaînes locales (AAAA-MM-JJ, HH:MM), comme les champs v1 ─────

const minutes = (date: string, hour: string) => {
  const [a = 0, m = 1, j = 1] = date.split("-").map(Number);
  const [h = 0, mi = 0] = (hour || "00:00").split(":").map(Number);
  return Date.UTC(a, m - 1, j, h, mi) / 60000;
};
const toFields = (total: number) => {
  const d = new Date(total * 60000);
  const p = (n: number) => String(n).padStart(2, "0");
  return { date: `${d.getUTCFullYear()}-${p(d.getUTCMonth() + 1)}-${p(d.getUTCDate())}`, hour: `${p(d.getUTCHours())}:${p(d.getUTCMinutes())}` };
};
const validDate = (s: string) => /^\d{4}-\d{2}-\d{2}$/.test(s);
const validHour = (s: string) => /^\d{2}:\d{2}$/.test(s);

function Content({ page, pageTitle }: { page: ClassSessionPage; pageTitle: string }) {
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(timer.current), []);
  // Vider puis remplir : la même phrase deux fois de suite se redit.
  const announce = (m: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(m), 50);
  };

  return (
    <div className="flex flex-col gap-6">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <h2 className="m-0 text-[clamp(1.4rem,4vw,1.75rem)] font-black text-encre">{pageTitle}</h2>
      {page.cancellation?.canceled && (
        <div className="rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur ring-1 ring-inset ring-alerte/30" data-testid="seance-annulee">
          <p className="m-0 font-bold">Cette séance est annulée.</p>
          {page.cancellation.reason && <p className="m-0 mt-1 [overflow-wrap:anywhere]">Motif : {page.cancellation.reason}</p>}
        </div>
      )}
      {page.reading ? (
        <p className="m-0 text-encre-douce">
          Tu ne fais que lire cette session : ses séances ne se changent pas d'ici.{" "}
          {page.links.record_sheet && (
            <AppLink url={page.links.record_sheet} className={linkClass}>
              Voir la séance dans le Calendrier
            </AppLink>
          )}
        </p>
      ) : (
        <>
          <Form page={page} />
          {page.id !== null && <Actions page={page} id={page.id} announce={announce} />}
        </>
      )}
    </div>
  );
}

// ── Le formulaire ───────────────────────────────────────────────────────────

function Form({ page }: { page: ClassSessionPage }) {
  const c = page.fields;
  const navigate = useNavigate();
  const action = useClassSessionAction();
  const ident = useId();
  const [title, setTitle] = useState(c.title);
  const [dateStart, setDateStart] = useState(c.start_date ?? "");
  const [hourStart, setHourStart] = useState(c.start_time ?? "");
  const [endDate, setEndDate] = useState(c.end_date ?? "");
  const [hourEnd, setHourEnd] = useState(c.end_time ?? "");
  const [day, setDay] = useState(c.all_day);
  // Comme en v1 : la date de fin se cache tant que la séance tient sur une journée.
  const [severalDays, setSeveralDays] = useState(!!c.end_date && c.end_date !== c.start_date);
  const [pointAppointment, setPointAppointment] = useState(c.meeting_point);
  const [toTake, setToTake] = useState(c.to_take);
  const [facilitators, setFacilitators] = useState(c.facilitators);
  const unrolled = useRef(c.unrolled);
  const accommodation = useRef(c.accommodation);
  const meal = useRef(c.meal);
  // Le serveur dit si l'éditeur sait relire le texte (vidéos, cadres intégrés et pièces jointes sont gardés intacts) ;
  // sans son avis, l'écran en juge d'après le texte.
  const unrolledEditable = useMemo(() => c.unrolled_editable ?? editableNotes(c.unrolled), [c.unrolled, c.unrolled_editable]);
  const editableAccommodation = useMemo(() => c.accommodation_editable ?? editableNotes(c.accommodation), [c.accommodation, c.accommodation_editable]);
  const editableMeal = useMemo(() => c.meal_editable ?? editableNotes(c.meal), [c.meal, c.meal_editable]);
  const moreOptions = page.links.more_options;
  const [reach, setReach] = useState<Reach>(page.rule ? "all" : "this");
  const [errors, setErrors] = useState<{ title?: string; start?: string }>({});
  const [refusal, setRefusal] = useState<string | null>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const startField = useRef<HTMLInputElement>(null);
  const dateEndField = useRef<HTMLInputElement>(null);
  const refusalZone = useRef<HTMLParagraphElement>(null);
  // Le refus rendu, il prend le focus : l'effet passe après le rendu.
  useEffect(() => {
    if (refusal) refusalZone.current?.focus();
  }, [refusal]);

  // La fin suit le début en gardant la durée (v1 `schedule_form_controller#syncEnd`).
  // La durée se mesure depuis le dernier début VALABLE : un champ vidé puis
  // retapé déplace encore la fin.
  const lastStart = useRef({ date: c.start_date ?? "", hour: c.start_time ?? "" });
  const moveStart = (date: string, hour: string) => {
    const base = lastStart.current;
    if (validDate(base.date) && validDate(date) && validDate(endDate)) {
      const duration = minutes(endDate, hourEnd) - minutes(base.date, base.hour);
      if (duration >= 0) {
        const end = toFields(minutes(date, hour) + duration);
        setEndDate(end.date);
        if (validHour(hourEnd) || validHour(hour)) setHourEnd(end.hour);
      }
    }
    if (validDate(date)) lastStart.current = { date, hour: hour };
    setDateStart(date);
    setHourStart(hour);
  };

  const fields = () => {
    const end = severalDays && validDate(endDate) ? endDate : dateStart;
    const starts_at = day ? dateStart : `${dateStart}T${validHour(hourStart) ? hourStart : "00:00"}`;
    const ends_at = day ? end : validHour(hourEnd) ? `${end}T${hourEnd}` : "";
    return {
      title: title.trim(),
      starts_at,
      ends_at,
      all_day: day,
      meeting_point: pointAppointment,
      packing_list: toTake,
      facilitator_ids: facilitators,
      ...(unrolledEditable ? { day_program: unrolled.current } : {}),
      ...(editableAccommodation ? { accommodation_info: accommodation.current } : {}),
      ...(editableMeal ? { meals_info: meal.current } : {}),
    };
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (action.isPending) return;
    const missing: { title?: string; start?: string } = {};
    if (!title.trim()) missing.title = "Donne un titre à la séance.";
    if (!validDate(dateStart)) missing.start = "Choisis la date de la séance.";
    setErrors(missing);
    setRefusal(null);
    if (missing.title) return titleField.current?.focus();
    if (missing.start) return startField.current?.focus();

    const g: ClassSessionAction =
      page.id === null
        ? { gesture: "ajouter", calendar: page.calendar_id, fields: fields() }
        : { gesture: "modifier", id: page.id, fields: fields(), ...(page.series ? { scope: reach } : {}) };
    action.mutate(g, {
      onSuccess: () => navigate(page.return_to.replace(/^\/app/, ""), { state: { announcement: page.id === null ? ANNOUNCEMENTS.added : ANNOUNCEMENTS.edited } }),
      onError: (err) => setRefusal(classSessionMessage(err)),
    });
  };

  const busy = action.isPending;

  return (
    <form onSubmit={send} noValidate className={`${cardClass} flex flex-col gap-5`} aria-label={page.id === null ? "Nouvelle séance" : "Modifier la séance"}>
      <div className={labelClass}>
        <label htmlFor={`${ident}-titre-champ`}>Titre</label>
        <input
          id={`${ident}-titre-champ`}
          ref={titleField}
          value={title}
          onChange={(e) => {
            setTitle(e.target.value);
            setErrors((x) => ({ ...x, title: undefined }));
          }}
          required
          autoComplete="off"
          placeholder="Titre de la séance"
          aria-invalid={errors.title ? true : undefined}
          aria-describedby={errors.title ? `${ident}-titre` : undefined}
          className={`${fieldClass} text-lg`}
        />
        {errors.title && (
          <span id={`${ident}-titre`} className="font-semibold text-alerte">
            {errors.title}
          </span>
        )}
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-3 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre">Quand</legend>
        <div className="grid grid-cols-1 gap-3 min-[400px]:grid-cols-2">
          <div className={labelClass}>
            <label htmlFor={`${ident}-debut-champ`}>Début</label>
            <input
              id={`${ident}-debut-champ`}
              ref={startField}
              type="date"
              value={dateStart}
              onChange={(e) => moveStart(e.target.value, hourStart)}
              required
              aria-invalid={errors.start ? true : undefined}
              aria-describedby={errors.start ? `${ident}-debut` : undefined}
              className={fieldClass}
            />
            {errors.start && (
              <span id={`${ident}-debut`} className="font-semibold text-alerte">
                {errors.start}
              </span>
            )}
          </div>
          {!day && (
            <label className={labelClass}>
              Heure de début
              <input type="time" value={hourStart} onChange={(e) => moveStart(dateStart, e.target.value)} className={fieldClass} />
            </label>
          )}
          {severalDays && (
            <label className={labelClass}>
              Fin
              <input ref={dateEndField} type="date" value={endDate} min={dateStart || undefined} onChange={(e) => setEndDate(e.target.value)} className={fieldClass} />
            </label>
          )}
          {!day && (
            <label className={labelClass}>
              Heure de fin
              <input type="time" value={hourEnd} onChange={(e) => setHourEnd(e.target.value)} className={fieldClass} />
            </label>
          )}
        </div>
        <div className="flex flex-wrap items-center gap-x-5 gap-y-1">
          <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
            <input type="checkbox" checked={day} onChange={(e) => setDay(e.target.checked)} className="h-5 w-5 accent-prune" />
            Toute la journée
          </label>
          {!severalDays && (
            <button
              type="button"
              onClick={() => {
                if (!validDate(endDate)) setEndDate(dateStart);
                setSeveralDays(true);
                requestAnimationFrame(() => dateEndField.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center text-[15px] text-prune underline ${focus}`}
            >
              + Sur plusieurs jours
            </button>
          )}
        </div>
      </fieldset>

      <fieldset className="m-0 flex min-w-0 flex-col gap-4 rounded-xl border border-encre/10 p-3 sm:p-4">
        <legend className="px-1 text-sm font-bold text-encre">Logistique (facultatif)</legend>
        <label className={labelClass}>
          Point de rendez-vous
          <input value={pointAppointment} onChange={(e) => setPointAppointment(e.target.value)} placeholder="ex. 8h30 au parking de la ferme" className={fieldClass} />
        </label>
        <Rich
          id={`${ident}-deroule`}
          label="Déroulé de la journée"
          textHelp="Heure par heure : accueil, ateliers, pauses, repas, clôture. Les participant·es le retrouvent sur leur page d'activité."
          initial={c.unrolled}
          editable={unrolledEditable}
          onChange={(h) => (unrolled.current = h)}
        />
        <div className="grid grid-cols-1 gap-4 md:grid-cols-2">
          <Rich id={`${ident}-hebergement`} label="Hébergement" initial={c.accommodation} editable={editableAccommodation} onChange={(h) => (accommodation.current = h)} />
          <Rich id={`${ident}-repas`} label="Repas" initial={c.meal} editable={editableMeal} onChange={(h) => (meal.current = h)} />
        </div>
        <div className={labelClass}>
          <label htmlFor={`${ident}-a-emporter`}>À emporter</label>
          <textarea
            id={`${ident}-a-emporter`}
            value={toTake}
            onChange={(e) => setToTake(e.target.value)}
            rows={3}
            placeholder="Une entrée par ligne"
            aria-describedby={`${ident}-emporter`}
            className={`${fieldClass} py-2`}
          />
          <span id={`${ident}-emporter`} className={helpClass}>
            Une entrée par ligne.
          </span>
        </div>
        <PeopleChoice
          title="Animateurs"
          textHelp="Les contacts du Réseau Academy qui animent cette séance."
          proposable={page.offerable_facilitators}
          chosen={facilitators}
          onChange={setFacilitators}
        />
      </fieldset>

      {page.id !== null && page.series && (
        <fieldset className="m-0 flex min-w-0 flex-col gap-1 rounded-xl border border-prune/20 bg-tuile-lavande/50 p-3">
          <legend className="px-1 text-sm font-bold text-encre">Appliquer la modification à</legend>
          {(
            [
              ["this", "Cet événement"],
              ["following", "Cet événement et les suivants"],
              ["all", "Toute la série"],
            ] as [Reach, string][]
          ).map(([value, label]) => (
            <label key={value} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
              <input type="radio" name={`${ident}-portee`} value={value} checked={reach === value} onChange={() => setReach(value)} className="h-5 w-5 accent-prune" />
              {label}
            </label>
          ))}
        </fieldset>
      )}

      {refusal && (
        <p ref={refusalZone} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte outline-none">
          {refusal}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={busy || undefined} className={mainClass}>
          {busy ? "Enregistrement…" : page.id === null ? "Ajouter la séance" : "Enregistrer"}
        </button>
        <Link to={page.return_to.replace(/^\/app/, "")} className={secondaryClass}>
          Annuler
        </Link>
        <AppLink url={moreOptions} className={`${linkClass} sm:ml-auto`}>
          Plus d'options{" "}
          <span className="sr-only">: répétition, réunion, organisateurs et participants, dans le Calendrier</span>
        </AppLink>
      </div>
    </form>
  );
}

// Hébergement / repas: same document chrome as meeting notes. Unreadable rich
// content stays read-only here; events still point to the calendar (`moreOptions`).
export function Rich({
  id,
  label: label,
  initial,
  editable,
  moreOptions,
  textHelp,
  onChange,
}: {
  id: string;
  label: string;
  initial: string;
  editable: boolean;
  // Un texte non relisible se modifie là, s'il y a un lieu où le faire (l'écran d'un événement).
  moreOptions?: string;
  // Une phrase d'aide sous le libellé (ex. ce que le déroulé contient).
  textHelp?: string;
  onChange: (html: string) => void;
}) {
  return (
    <div className="flex min-w-0 flex-col gap-1">
      <span id={`${id}-libelle`} className="text-sm font-bold text-encre">
        {label}
      </span>
      {textHelp && <p className={helpClass}>{textHelp}</p>}
      {editable ? (
        <DocumentEditor id={id} label={label} labelledBy={`${id}-libelle`} initial={initial} onChange={onChange} />
      ) : (
        <>
          <div
            role="group"
            aria-labelledby={`${id}-libelle`}
            className="break-words rounded-lg border border-encre/10 bg-fond-vide/60 px-3 py-2 text-[15px] text-encre"
            dangerouslySetInnerHTML={{ __html: sanitize(initial) }}
          />
          {moreOptions ? (
            <p className={helpClass}>
              Ce texte porte des pièces jointes, des images ou des tableaux que cet écran ne sait pas encore garder.{" "}
              <AppLink url={moreOptions} className={linkClass}>
                Le modifier dans le Calendrier
              </AppLink>
            </p>
          ) : (
            <p className={helpClass}>Ce texte porte un élément que cet écran ne sait pas garder : il reste tel quel.</p>
          )}
        </>
      )}
    </div>
  );
}

// ── Annuler, rétablir, supprimer ────────────────────────────────────────────

type Panel = null | "annuler" | "retablir" | "supprimer";

function Actions({ page, id, announce }: { page: ClassSessionPage; id: number; announce: (m: string) => void }) {
  const navigate = useNavigate();
  const action = useClassSessionAction();
  const [isOpen, setOpen] = useState<Panel>(null);
  const [reason, setReason] = useState("");
  const [deletionReach, setDeletionReach] = useState<Reach>(page.rule ? "all" : "this");
  const [refusal, setRefusal] = useState<string | null>(null);
  const triggers = useRef<Record<string, HTMLButtonElement | null>>({});
  const ident = useId();
  // Le geste fait, le bouton d'en face prend le focus (annuler ↔ rétablir).
  const [focusOn, setFocusOn] = useState<string | null>(null);
  const a = page.cancellation;

  useEffect(() => {
    if (focusOn && triggers.current[focusOn]) {
      triggers.current[focusOn]?.focus();
      setFocusOn(null);
    }
  }, [focusOn, a?.canceled]);

  const open = (p: Panel) => {
    setRefusal(null);
    setReason("");
    setOpen(p);
  };
  const close = (p: Exclude<Panel, null>) => {
    setOpen(null);
    setRefusal(null);
    requestAnimationFrame(() => triggers.current[p]?.focus());
  };
  const act = (g: ClassSessionAction, after: () => void) => {
    if (action.isPending) return;
    setRefusal(null);
    action.mutate(g, { onSuccess: after, onError: (e) => setRefusal(classSessionMessage(e)) });
  };
  const busy = action.isPending;

  const panel = (p: Exclude<Panel, null>, title: string, body: ReactNode, yes: string, perform: () => void, style = danger) => (
    <div id={`${ident}-${p}`} role="group" aria-labelledby={`${ident}-${p}-titre`} className="flex flex-col gap-3 rounded-xl bg-fond-vide p-3 ring-1 ring-inset ring-encre/10">
      <h4 id={`${ident}-${p}-titre`} className="m-0 text-[15px] font-bold text-encre">
        {title}
      </h4>
      {body}
      {refusal && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {refusal}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={perform} aria-disabled={busy || undefined} className={style}>
          {yes}
        </button>
        <button type="button" onClick={() => close(p)} className={secondaryClass}>
          {p === "retablir" ? "Non, la laisser annulée" : "Non, la garder"}
        </button>
      </div>
    </div>
  );

  const trigger = (p: Exclude<Panel, null>, label: string, classe = secondaryClass) => (
    <button
      ref={(n) => void (triggers.current[p] = n)}
      type="button"
      aria-expanded={isOpen === p}
      aria-controls={isOpen === p ? `${ident}-${p}` : undefined}
      onClick={() => (isOpen === p ? close(p) : open(p))}
      className={classe}
    >
      {label}
    </button>
  );

  return (
    <section aria-labelledby={`${ident}-titre`} className={`${cardClass} flex flex-col gap-4`}>
      <h3 id={`${ident}-titre`} className={sectionTitleClass}>
        Annuler ou supprimer
      </h3>
      {/* Annuler d'abord : le geste réversible avant celui qui efface (v1 `_menu`). */}
      {a?.possible && (
        <div className="flex flex-col gap-2">
          <div>{trigger("annuler", "Annuler la séance…")}</div>
          {isOpen === "annuler" &&
            panel(
              "annuler",
              "Annuler cette séance ?",
              <>
                <p className="m-0 text-sm text-encre-douce">
                  La séance reste au calendrier, marquée annulée. Les rappels se taisent, les participants et les organisateurs sont prévenus. On peut la rétablir à
                  tout moment.
                </p>
                <label className={labelClass}>
                  Motif (facultatif)
                  <input value={reason} onChange={(e) => setReason(e.target.value)} maxLength={200} placeholder="Reporté, trop peu d'inscrits, météo…" className={fieldClass} />
                </label>
              </>,
              "Oui, annuler la séance",
              () =>
                act({ gesture: "annuler", id, reason: reason.trim() }, () => {
                  setOpen(null);
                  announce("Séance annulée.");
                  setFocusOn("retablir");
                }),
            )}
        </div>
      )}
      {a?.restore && (
        <div className="flex flex-col gap-2">
          <div>{trigger("retablir", "Rétablir la séance")}</div>
          {isOpen === "retablir" &&
            panel(
              "retablir",
              "Rétablir cette séance ?",
              <p className="m-0 text-sm text-encre-douce">Les rappels repartiront.</p>,
              "Oui, rétablir",
              () =>
                act({ gesture: "retablir", id }, () => {
                  setOpen(null);
                  announce("Séance rétablie.");
                  setFocusOn("annuler");
                }),
              `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`,
            )}
        </div>
      )}
      <div className="flex flex-col gap-2">
        <div>{trigger("supprimer", "Supprimer la séance…", `${buttonClass} border-2 border-alerte bg-white text-alerte`)}</div>
        {isOpen === "supprimer" &&
          panel(
            "supprimer",
            page.series && deletionReach === "all" ? "Supprimer toute la série ?" : "Supprimer cette séance ?",
            page.series ? (
              <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
                <legend className="mb-1 p-0 text-sm font-bold text-encre">Supprimer</legend>
                {(
                  [
                    ["this", "Cet événement"],
                    ["following", "Cet événement et les suivants"],
                    ["all", "Toute la série"],
                  ] as [Reach, string][]
                ).map(([value, label]) => (
                  <label key={value} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
                    <input
                      type="radio"
                      name={`${ident}-suppression`}
                      value={value}
                      checked={deletionReach === value}
                      onChange={() => setDeletionReach(value)}
                      className="h-5 w-5 accent-prune"
                    />
                    {label}
                  </label>
                ))}
              </fieldset>
            ) : (
              <p className="m-0 text-sm text-encre-douce">Elle part à la corbeille du projet.</p>
            ),
            "Oui, supprimer",
            () =>
              act({ gesture: "supprimer", id, ...(page.series ? { scope: deletionReach } : {}) }, () =>
                navigate(page.return_to.replace(/^\/app/, ""), { state: { announcement: ANNOUNCEMENTS.deleted } }),
              ),
          )}
      </div>
    </section>
  );
}
