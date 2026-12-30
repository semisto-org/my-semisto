import { useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { useGroupTimesheet, type GroupTimesheet, type MeetingPage } from "../../api/meetings";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { ApiError } from "../../api/client";
import { sectionTitle as sectionTitleClass, refusal, useRefocus, type Feedback } from "./Common";

// « Remplir les timesheets » at the end of a meeting, after the v1 group
// timesheet modal (#1140, ISC-1449): one duration and one note for everyone,
// kilometers and nature (Facturable / Semos, and « Heures hors forfait client »)
// per person. The organizers see it once the meeting is behind us. As long as no
// line exists for the meeting it logs a new batch; as soon as one exists, the
// same form corrects it: the people already logged are ticked, and unticking
// one trashes their line (reversible). The day is the meeting's, not editable.

const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutralClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;

type Row = { checked: boolean; km: string; billable: boolean; beyond: boolean };

export function MeetingTimesheet({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.group_timesheet;
  const [open, setOpen] = useState(false);
  const [confirmation, setConfirmation] = useState("");
  const say: Feedback = { ...feedback, announce: (text) => { setConfirmation(text); feedback.announce(text); } };
  const refocus = useRefocus();
  if (!t) return null;
  return (
    <section aria-labelledby="meeting-timesheet-title" className="flex flex-col gap-3" data-testid="group-timesheets">
      <h2 id="meeting-timesheet-title" className={sectionTitleClass}>
        {t.scope === "self" ? "Mes heures" : m.meeting_mode ? "Heures de la réunion" : "Heures de l'événement"}
      </h2>
      {confirmation && (
        <p className="m-0 rounded-lg bg-tuile-lavande px-3 py-2 text-sm font-bold text-prune" data-testid="group-timesheets-confirmation">
          {confirmation}
        </p>
      )}
      {!open && (
        <div>
          <button type="button" data-focus="timesheet-open" aria-expanded={false} onClick={() => {
              setConfirmation("");
              setOpen(true);
              refocus("timesheet-form");
            }} className={`${buttonClass} border-2 border-prune bg-white text-prune`} data-testid="group-timesheets-open">
            {t.scope === "self" ? (t.correction ? "Corriger mes heures" : "Pointer mes heures") : t.correction ? "Corriger les heures" : "Remplir les timesheets"}
          </button>
        </div>
      )}
      {open && (
        <Form
          m={m}
          t={t}
          feedback={say}
          onClose={() => {
            setOpen(false);
            refocus("timesheet-open");
          }}
        />
      )}
    </section>
  );
}

// Les refus propres au pointage : la phrase du serveur pour « invalid », et sa
// propre phrase quand la réunion n'est pas terminée (les autres gestes de la
// page lisent « meeting_state » comme « la page a changé »).
function clockingRefusal(err: unknown): string {
  if (err instanceof ApiError) {
    if (err.code === "meeting_state") return "La réunion n'est pas encore terminée.";
    if (err.code === "invalid") {
      const messages = (err.details as { error?: { messages?: unknown } }).error?.messages;
      if (Array.isArray(messages) && typeof messages[0] === "string") return messages[0];
    }
  }
  return refusal(err);
}

function formTitle(t: GroupTimesheet, meeting: boolean): string {
  if (t.scope === "self") return t.correction ? "Corriger mes heures" : "Pointer mes heures";
  const what = meeting ? "de la réunion" : "de l'événement";
  return t.correction ? `Corriger les heures ${what}` : `Remplir les timesheets ${what}`;
}

const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

function Form({ m, t, feedback, onClose }: { m: MeetingPage; t: GroupTimesheet; feedback: Feedback; onClose: () => void }) {
  const send = useGroupTimesheet(m.id);
  const id = useId();
  const [hours, setHours] = useState(t.hours === null ? "" : String(t.hours).replace(".", ","));
  const [note, setNote] = useState(t.note);
  const [rows, setRows] = useState<Record<number, Row>>(() =>
    Object.fromEntries(t.people.map((p) => [p.id, { checked: p.checked, km: p.kilometers ? String(p.kilometers) : "", billable: p.billable, beyond: p.billable && p.beyond_package }])),
  );
  const [error, setError] = useState<{ champ: "hours" | "people" | "server"; texte: string } | null>(null);
  const hourField = useRef<HTMLInputElement>(null);
  const first = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);

  const single = t.scope === "self";
  const update = (pid: number, v: Partial<Row>) => setRows((l) => ({ ...l, [pid]: { ...l[pid]!, ...v } }));

  if (!t.tracking_enabled)
    return (
      <div className={`${cardClass} flex flex-col items-start gap-3 p-4`} data-testid="group-timesheets-tracking-off">
        <p data-focus="timesheet-form" tabIndex={-1} className="m-0 text-encre outline-none">Le suivi du temps est désactivé sur « {t.project_name} » : rien ne peut être pointé ici.</p>
        {t.can_open_settings && m.project && (
          <Link to={m.project.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Ouvrir les réglages du projet
          </Link>
        )}
        <button type="button" data-focus="timesheet-close" onClick={onClose} className={neutralClass}>
          Fermer
        </button>
      </div>
    );

  const submit = (ev: FormEvent) => {
    ev.preventDefault();
    if (send.isPending) return;
    feedback.clear();
    const duration = Number(hours.replace(",", "."));
    const chosen = t.people.filter((p) => rows[p.id]!.checked);
    if (!(duration > 0)) {
      setError({ champ: "hours", texte: "Indique une durée supérieure à zéro." });
      hourField.current?.focus();
      return;
    }
    if (chosen.length === 0) {
      setError({ champ: "people", texte: "Coche au moins une personne." });
      first.current?.focus();
      return;
    }
    setError(null);
    send.mutate(
      {
        correction: t.correction,
        hours: duration,
        description: note.trim(),
        people: chosen.map((p) => {
          const l = rows[p.id]!;
          return { user_id: p.id, kilometers: Number(l.km) || 0, billable: l.billable, beyond_package: l.billable && l.beyond };
        }),
      },
      {
        onSuccess: (r) => {
          if (single) {
            feedback.announce(t.correction ? "Ta ligne est mise à jour." : "Ta ligne est pointée.");
          } else if (t.correction) {
            const chunks = [
              r.updated ? plural(r.updated, "ligne mise à jour", "lignes mises à jour") : null,
              r.created ? plural(r.created, "ajoutée", "ajoutées") : null,
              r.trashed ? plural(r.trashed, "mise à la corbeille", "mises à la corbeille") : null,
            ].filter(Boolean);
            feedback.announce(`${chunks.join(", ") || "Rien n'a changé"}.`);
          } else {
            feedback.announce(`${plural(r.recordings?.length ?? chosen.length, "ligne pointée", "lignes pointées")}.`);
          }
          onClose();
        },
        onError: (err) => {
          setError({ champ: "server", texte: clockingRefusal(err) });
          window.setTimeout(() => alert.current?.focus(), 0);
        },
      },
    );
  };

  const hourError = error?.champ === "hours" ? error.texte : null;
  const peopleError = error?.champ === "people" ? error.texte : null;
  return (
    <form onSubmit={submit} noValidate className={`${cardClass} flex flex-col gap-4 p-4`} aria-labelledby={`${id}-titre`} data-testid="group-timesheets-form">
      <div>
        <h3 id={`${id}-titre`} data-focus="timesheet-form" tabIndex={-1} className="m-0 text-lg font-extrabold text-encre outline-none">
          {formTitle(t, m.meeting_mode)}
        </h3>
        <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="group-timesheets-day">
          Journée du {t.day_label} : les heures s'inscrivent à cette date.
        </p>
        {t.correction && !single && (
          <p className="m-0 mt-2 text-sm text-encre-douce" data-testid="group-timesheets-correction-hint">
            Les lignes déjà pointées sont reprises ci-dessous : corrige-les, ajoute quelqu'un, ou décoche une personne pour mettre sa ligne à la corbeille.
          </p>
        )}
      </div>
      {error?.champ === "server" && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur outline-none" data-testid="group-timesheets-error">
          {error.texte}
        </p>
      )}
      <div className="grid gap-4 sm:grid-cols-[14rem_1fr]">
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          {single ? "Durée (h)" : "Durée (h), pour tout le monde"}
          <input
            ref={hourField}
            type="text"
            inputMode="decimal"
            value={hours}
            onChange={(c) => setHours(c.target.value)}
            aria-invalid={hourError ? true : undefined}
            aria-describedby={hourError ? `${id}-heures-err` : undefined}
            className={`${fieldClass} tabular-nums`}
            data-testid="group-timesheets-hours"
          />
          {hourError && (
            <span id={`${id}-heures-err`} className="font-bold text-alerte">
              {hourError}
            </span>
          )}
        </label>
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          Note
          <input value={note} onChange={(c) => setNote(c.target.value)} maxLength={t.note_max} autoComplete="off" className={fieldClass} data-testid="group-timesheets-note" />
        </label>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={peopleError ? `${id}-people-err` : undefined}>
        <legend className="p-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">{single ? "Trajet et nature" : "Qui pointe"}</legend>
        {peopleError && (
          <p id={`${id}-people-err`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {peopleError}
          </p>
        )}
        {t.people.length === 0 && (
          <p className="m-0 rounded-lg bg-fond-vide px-3 py-2.5 text-sm text-texte-discret" data-testid="group-timesheets-empty">
            Ni invité ni présent relevé sur cette réunion : il n'y a personne à pointer.
          </p>
        )}
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="group-timesheets-people">
          {t.people.map((p, i) => {
            const l = rows[p.id]!;
            return (
              <li key={p.id} className="flex flex-col gap-2 py-2.5" data-testid="group-timesheets-person" data-user-id={p.id}>
                {!single && (
                  <label className="inline-flex min-h-11 min-w-0 items-center gap-2">
                    <input
                      ref={i === 0 ? first : undefined}
                      type="checkbox"
                      checked={l.checked}
                      onChange={(c) => update(p.id, { checked: c.target.checked })}
                      className="h-5 w-5 flex-none"
                      data-testid={`group-timesheets-check-${p.id}`}
                    />
                    <span className="min-w-0 flex-1 break-words text-sm font-bold text-encre" data-testid="group-timesheets-name">
                      {p.name}
                    </span>
                    {p.logged && (
                      <span className="flex-none rounded-full bg-encre/7 px-2 py-0.5 text-xs font-medium text-encre-douce" data-testid="group-timesheets-already">
                        déjà pointé
                      </span>
                    )}
                  </label>
                )}
                <div className={`flex flex-wrap items-center gap-x-4 gap-y-2 ${single ? "" : "pl-7"}`}>
                  <label className="flex items-center gap-1.5 whitespace-nowrap text-xs font-medium text-texte-discret">
                    Trajet · km
                    <input
                      type="text"
                      inputMode="numeric"
                      value={l.km}
                      onChange={(c) => update(p.id, { km: c.target.value.replace(/[^0-9]/g, "") })}
                      placeholder="0"
                      className={`${fieldClass.replace("w-full ", "")} w-24 tabular-nums`}
                      data-testid={`group-timesheets-km-${p.id}`}
                    />
                  </label>
                  <fieldset className="m-0 flex items-center gap-1 border-0 p-0">
                    <legend className="sr-only">Nature de la prestation de {p.name}</legend>
                    {[
                      [true, "Facturable"],
                      [false, "Semos"],
                    ].map(([value, label]) => (
                      <label key={String(value)} className={`inline-flex min-h-11 min-w-11 cursor-pointer items-center justify-center rounded-full border px-3 text-xs font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${l.billable === value ? "border-encre bg-encre text-white" : "border-encre/20 text-encre-douce"}`}>
                        <input
                          type="radio"
                          name={`${id}-nature-${p.id}`}
                          checked={l.billable === value}
                          onChange={() => update(p.id, { billable: value as boolean, beyond: value ? l.beyond : false })}
                          className="sr-only"
                          data-testid={`group-timesheets-${value ? "billable" : "volunteer"}-${p.id}`}
                        />
                        {label}
                      </label>
                    ))}
                  </fieldset>
                  {l.billable && (
                    <label className="inline-flex min-h-11 items-center gap-2 text-xs text-encre-douce">
                      <input type="checkbox" checked={l.beyond} onChange={(c) => update(p.id, { beyond: c.target.checked })} className="h-5 w-5 flex-none" data-testid={`group-timesheets-beyond-${p.id}`} />
                      Heures hors forfait client
                    </label>
                  )}
                </div>
              </li>
            );
          })}
        </ul>
        {t.people.length > 0 && (
          <p className="m-0 text-xs text-texte-discret" data-testid="group-timesheets-km-help">
            {single ? "Kilomètres aller-retour, pas des heures." : "Kilomètres aller-retour, pas des heures : la durée se règle une fois, en haut, pour tout le monde."}
          </p>
        )}
      </fieldset>

      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={send.isPending || undefined} className={primaryClass} data-testid="group-timesheets-submit">
          {send.isPending ? "Envoi…" : t.correction ? "Enregistrer les corrections" : single ? "Pointer mes heures" : "Remplir les timesheets"}
        </button>
        <button type="button" data-focus="timesheet-close" onClick={onClose} className={neutralClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
