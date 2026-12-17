import { useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { useGroupTimesheet, type GroupTimesheet, type MeetingPage } from "../../api/meetings";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { ApiError } from "../../api/client";
import { titreSection, refusal, useRefocus, type Feedback } from "./Common";

// « Remplir les timesheets » at the end of a meeting, after the v1 group
// timesheet modal (#1140, ISC-1449): one duration and one note for everyone,
// kilometers and nature (Facturable / Semos, and « Heures hors forfait client »)
// per person. The organizers see it once the meeting is behind us. As long as no
// line exists for the meeting it logs a new batch; as soon as one exists, the
// same form corrects it: the people already logged are ticked, and unticking
// one trashes their line (reversible). The day is the meeting's, not editable.

const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const primaire = `${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutre = `${bouton} border border-encre/14 bg-white text-encre-douce`;

type Ligne = { checked: boolean; km: string; billable: boolean; beyond: boolean };

export function MeetingTimesheet({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.group_timesheet;
  const [ouvert, setOuvert] = useState(false);
  const [confirmation, setConfirmation] = useState("");
  const dire: Feedback = { ...feedback, announce: (texte) => { setConfirmation(texte); feedback.announce(texte); } };
  const refocus = useRefocus();
  if (!t) return null;
  return (
    <section aria-labelledby="meeting-timesheet-title" className="flex flex-col gap-3" data-testid="group-timesheets">
      <h2 id="meeting-timesheet-title" className={titreSection}>
        {t.scope === "self" ? "Mes heures" : m.meeting_mode ? "Heures de la réunion" : "Heures de l'événement"}
      </h2>
      {confirmation && (
        <p className="m-0 rounded-lg bg-tuile-lavande px-3 py-2 text-sm font-bold text-prune" data-testid="group-timesheets-confirmation">
          {confirmation}
        </p>
      )}
      {!ouvert && (
        <div>
          <button type="button" data-focus="timesheet-open" aria-expanded={false} onClick={() => {
              setConfirmation("");
              setOuvert(true);
              refocus("timesheet-form");
            }} className={`${bouton} border-2 border-prune bg-white text-prune`} data-testid="group-timesheets-open">
            {t.scope === "self" ? (t.correction ? "Corriger mes heures" : "Pointer mes heures") : t.correction ? "Corriger les heures" : "Remplir les timesheets"}
          </button>
        </div>
      )}
      {ouvert && (
        <Formulaire
          m={m}
          t={t}
          feedback={dire}
          onClose={() => {
            setOuvert(false);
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
function refusPointage(err: unknown): string {
  if (err instanceof ApiError) {
    if (err.code === "meeting_state") return "La réunion n'est pas encore terminée.";
    if (err.code === "invalid") {
      const messages = (err.details as { error?: { messages?: unknown } }).error?.messages;
      if (Array.isArray(messages) && typeof messages[0] === "string") return messages[0];
    }
  }
  return refusal(err);
}

function titreFormulaire(t: GroupTimesheet, reunion: boolean): string {
  if (t.scope === "self") return t.correction ? "Corriger mes heures" : "Pointer mes heures";
  const quoi = reunion ? "de la réunion" : "de l'événement";
  return t.correction ? `Corriger les heures ${quoi}` : `Remplir les timesheets ${quoi}`;
}

const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

function Formulaire({ m, t, feedback, onClose }: { m: MeetingPage; t: GroupTimesheet; feedback: Feedback; onClose: () => void }) {
  const envoyer = useGroupTimesheet(m.id);
  const id = useId();
  const [heures, setHeures] = useState(t.hours === null ? "" : String(t.hours).replace(".", ","));
  const [note, setNote] = useState(t.note);
  const [lignes, setLignes] = useState<Record<number, Ligne>>(() =>
    Object.fromEntries(t.people.map((p) => [p.id, { checked: p.checked, km: p.kilometers ? String(p.kilometers) : "", billable: p.billable, beyond: p.billable && p.beyond_package }])),
  );
  const [erreur, setErreur] = useState<{ champ: "hours" | "people" | "server"; texte: string } | null>(null);
  const champHeures = useRef<HTMLInputElement>(null);
  const premiere = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);

  const seul = t.scope === "self";
  const maj = (pid: number, v: Partial<Ligne>) => setLignes((l) => ({ ...l, [pid]: { ...l[pid]!, ...v } }));

  if (!t.tracking_enabled)
    return (
      <div className={`${carte} flex flex-col items-start gap-3 p-4`} data-testid="group-timesheets-tracking-off">
        <p data-focus="timesheet-form" tabIndex={-1} className="m-0 text-encre outline-none">Le suivi du temps est désactivé sur « {t.project_name} » : rien ne peut être pointé ici.</p>
        {t.can_open_settings && m.project && (
          <Link to={m.project.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
            Ouvrir les réglages du projet
          </Link>
        )}
        <button type="button" data-focus="timesheet-close" onClick={onClose} className={neutre}>
          Fermer
        </button>
      </div>
    );

  const soumettre = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoyer.isPending) return;
    feedback.clear();
    const duree = Number(heures.replace(",", "."));
    const choisies = t.people.filter((p) => lignes[p.id]!.checked);
    if (!(duree > 0)) {
      setErreur({ champ: "hours", texte: "Indique une durée supérieure à zéro." });
      champHeures.current?.focus();
      return;
    }
    if (choisies.length === 0) {
      setErreur({ champ: "people", texte: "Coche au moins une personne." });
      premiere.current?.focus();
      return;
    }
    setErreur(null);
    envoyer.mutate(
      {
        correction: t.correction,
        hours: duree,
        description: note.trim(),
        people: choisies.map((p) => {
          const l = lignes[p.id]!;
          return { user_id: p.id, kilometers: Number(l.km) || 0, billable: l.billable, beyond_package: l.billable && l.beyond };
        }),
      },
      {
        onSuccess: (r) => {
          if (seul) {
            feedback.announce(t.correction ? "Ta ligne est mise à jour." : "Ta ligne est pointée.");
          } else if (t.correction) {
            const morceaux = [
              r.updated ? pluriel(r.updated, "ligne mise à jour", "lignes mises à jour") : null,
              r.created ? pluriel(r.created, "ajoutée", "ajoutées") : null,
              r.trashed ? pluriel(r.trashed, "mise à la corbeille", "mises à la corbeille") : null,
            ].filter(Boolean);
            feedback.announce(`${morceaux.join(", ") || "Rien n'a changé"}.`);
          } else {
            feedback.announce(`${pluriel(r.recordings?.length ?? choisies.length, "ligne pointée", "lignes pointées")}.`);
          }
          onClose();
        },
        onError: (err) => {
          setErreur({ champ: "server", texte: refusPointage(err) });
          window.setTimeout(() => alerte.current?.focus(), 0);
        },
      },
    );
  };

  const erreurHeures = erreur?.champ === "hours" ? erreur.texte : null;
  const erreurPersonnes = erreur?.champ === "people" ? erreur.texte : null;
  return (
    <form onSubmit={soumettre} noValidate className={`${carte} flex flex-col gap-4 p-4`} aria-labelledby={`${id}-titre`} data-testid="group-timesheets-form">
      <div>
        <h3 id={`${id}-titre`} data-focus="timesheet-form" tabIndex={-1} className="m-0 text-lg font-extrabold text-encre outline-none">
          {titreFormulaire(t, m.meeting_mode)}
        </h3>
        <p className="m-0 mt-1 text-sm text-texte-discret" data-testid="group-timesheets-day">
          Journée du {t.day_label} : les heures s'inscrivent à cette date.
        </p>
        {t.correction && !seul && (
          <p className="m-0 mt-2 text-sm text-encre-douce" data-testid="group-timesheets-correction-hint">
            Les lignes déjà pointées sont reprises ci-dessous : corrige-les, ajoute quelqu'un, ou décoche une personne pour mettre sa ligne à la corbeille.
          </p>
        )}
      </div>
      {erreur?.champ === "server" && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur outline-none" data-testid="group-timesheets-error">
          {erreur.texte}
        </p>
      )}
      <div className="grid gap-4 sm:grid-cols-[14rem_1fr]">
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          {seul ? "Durée (h)" : "Durée (h), pour tout le monde"}
          <input
            ref={champHeures}
            type="text"
            inputMode="decimal"
            value={heures}
            onChange={(c) => setHeures(c.target.value)}
            aria-invalid={erreurHeures ? true : undefined}
            aria-describedby={erreurHeures ? `${id}-heures-err` : undefined}
            className={`${champ} tabular-nums`}
            data-testid="group-timesheets-hours"
          />
          {erreurHeures && (
            <span id={`${id}-heures-err`} className="font-bold text-alerte">
              {erreurHeures}
            </span>
          )}
        </label>
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          Note
          <input value={note} onChange={(c) => setNote(c.target.value)} maxLength={t.note_max} autoComplete="off" className={champ} data-testid="group-timesheets-note" />
        </label>
      </div>

      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={erreurPersonnes ? `${id}-people-err` : undefined}>
        <legend className="p-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">{seul ? "Trajet et nature" : "Qui pointe"}</legend>
        {erreurPersonnes && (
          <p id={`${id}-people-err`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreurPersonnes}
          </p>
        )}
        {t.people.length === 0 && (
          <p className="m-0 rounded-lg bg-fond-vide px-3 py-2.5 text-sm text-texte-discret" data-testid="group-timesheets-empty">
            Ni invité ni présent relevé sur cette réunion : il n'y a personne à pointer.
          </p>
        )}
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="group-timesheets-people">
          {t.people.map((p, i) => {
            const l = lignes[p.id]!;
            return (
              <li key={p.id} className="flex flex-col gap-2 py-2.5" data-testid="group-timesheets-person" data-user-id={p.id}>
                {!seul && (
                  <label className="inline-flex min-h-11 min-w-0 items-center gap-2">
                    <input
                      ref={i === 0 ? premiere : undefined}
                      type="checkbox"
                      checked={l.checked}
                      onChange={(c) => maj(p.id, { checked: c.target.checked })}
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
                <div className={`flex flex-wrap items-center gap-x-4 gap-y-2 ${seul ? "" : "pl-7"}`}>
                  <label className="flex items-center gap-1.5 whitespace-nowrap text-xs font-medium text-texte-discret">
                    Trajet · km
                    <input
                      type="text"
                      inputMode="numeric"
                      value={l.km}
                      onChange={(c) => maj(p.id, { km: c.target.value.replace(/[^0-9]/g, "") })}
                      placeholder="0"
                      className={`${champ.replace("w-full ", "")} w-24 tabular-nums`}
                      data-testid={`group-timesheets-km-${p.id}`}
                    />
                  </label>
                  <fieldset className="m-0 flex items-center gap-1 border-0 p-0">
                    <legend className="sr-only">Nature de la prestation de {p.name}</legend>
                    {[
                      [true, "Facturable"],
                      [false, "Semos"],
                    ].map(([valeur, libelle]) => (
                      <label key={String(valeur)} className={`inline-flex min-h-11 min-w-11 cursor-pointer items-center justify-center rounded-full border px-3 text-xs font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${l.billable === valeur ? "border-encre bg-encre text-white" : "border-encre/20 text-encre-douce"}`}>
                        <input
                          type="radio"
                          name={`${id}-nature-${p.id}`}
                          checked={l.billable === valeur}
                          onChange={() => maj(p.id, { billable: valeur as boolean, beyond: valeur ? l.beyond : false })}
                          className="sr-only"
                          data-testid={`group-timesheets-${valeur ? "billable" : "volunteer"}-${p.id}`}
                        />
                        {libelle}
                      </label>
                    ))}
                  </fieldset>
                  {l.billable && (
                    <label className="inline-flex min-h-11 items-center gap-2 text-xs text-encre-douce">
                      <input type="checkbox" checked={l.beyond} onChange={(c) => maj(p.id, { beyond: c.target.checked })} className="h-5 w-5 flex-none" data-testid={`group-timesheets-beyond-${p.id}`} />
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
            {seul ? "Kilomètres aller-retour, pas des heures." : "Kilomètres aller-retour, pas des heures : la durée se règle une fois, en haut, pour tout le monde."}
          </p>
        )}
      </fieldset>

      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoyer.isPending || undefined} className={primaire} data-testid="group-timesheets-submit">
          {envoyer.isPending ? "Envoi…" : t.correction ? "Enregistrer les corrections" : seul ? "Pointer mes heures" : "Remplir les timesheets"}
        </button>
        <button type="button" data-focus="timesheet-close" onClick={onClose} className={neutre}>
          Annuler
        </button>
      </div>
    </form>
  );
}
