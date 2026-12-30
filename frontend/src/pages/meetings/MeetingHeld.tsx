import { useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useRecordHeld, type MeetingPage } from "../../api/meetings";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { refusal, useRefocus, type Feedback } from "./Common";

// « Cette réunion a eu lieu » (v1 `meeting_held`, T10) : le rattrapage d'une
// réunion passée que personne n'a démarrée, sans quoi elle ne pourrait jamais
// atteindre « terminée » (compte rendu, tri des tâches, « La dernière fois »).
// Discret : la carte n'existe que pour un organisateur, sur une réunion passée
// jamais démarrée. Les horaires prévus préremplissent le début et la fin réels ;
// on ne prétend pas connaître les présents.

const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutralClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;

type Error = { champ: "debut" | "fin" | "general"; texte: string };

// Les refus de l'horloge, dits au champ qui les cause ; le reste est une panne de la page.
function read(err: unknown): Error {
  if (err instanceof ApiError && err.code === "meeting_state") {
    const reason = String((err.details as { error?: { reason?: unknown } }).error?.reason ?? "");
    if (/fin précède|dans le futur/.test(reason)) return { champ: "fin", texte: "La fin doit venir après le début et ne peut pas être dans le futur." };
    if (/horaires/.test(reason)) return { champ: "debut", texte: "Indique l'heure de début de la réunion." };
  }
  return { champ: "general", texte: refusal(err) };
}

export function MeetingHeld({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const [open, setOpen] = useState(false);
  const refocus = useRefocus();
  if (!m.can_record_past_meeting) return null;
  return (
    <div className="flex flex-col gap-3 rounded-xl bg-tuile-ble px-4 py-3.5" data-testid="meeting-held">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <p className="m-0 text-sm text-encre-douce">
          Personne n'a démarré la réunion sur le moment. Enregistre-la comme tenue pour ouvrir le compte rendu et le tri des tâches : les horaires prévus sont pré-remplis, corrige-les si besoin.
        </p>
        {!open && (
          <button
            type="button"
            data-focus="meeting-held-open"
            aria-expanded={false}
            onClick={() => {
              setOpen(true);
              refocus("meeting-held-title");
            }}
            className={`${buttonClass} border-2 border-prune bg-white text-prune`}
            data-testid="meeting-held-open"
          >
            Cette réunion a eu lieu
          </button>
        )}
      </div>
      {open && (
        <Form
          m={m}
          feedback={feedback}
          onClose={() => {
            setOpen(false);
            refocus("meeting-held-open");
          }}
        />
      )}
    </div>
  );
}

function Form({ m, feedback, onClose }: { m: MeetingPage; feedback: Feedback; onClose: () => void }) {
  const id = useId();
  const send = useRecordHeld(m.id);
  const refocus = useRefocus();
  const [start, setStart] = useState(m.held_defaults?.started_at ?? "");
  const [end, setEnd] = useState(m.held_defaults?.ended_at ?? "");
  const [error, setError] = useState<Error | null>(null);
  const startRef = useRef<HTMLInputElement>(null);
  const endRef = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);

  const show = (e: Error) => {
    setError(e);
    if (e.champ === "debut") startRef.current?.focus();
    else if (e.champ === "fin") endRef.current?.focus();
    else window.setTimeout(() => alert.current?.focus(), 0);
  };
  const submit = (ev: FormEvent) => {
    ev.preventDefault();
    if (send.isPending) return;
    feedback.clear();
    if (!start) return show({ champ: "debut", texte: "Indique l'heure de début de la réunion." });
    setError(null);
    send.mutate(
      { meeting_started_at: start, meeting_ended_at: end },
      {
        onSuccess: () => {
          feedback.announce("Réunion enregistrée comme tenue : place au compte rendu et au tri des tâches.");
          refocus("meeting-title");
        },
        onError: (err) => show(read(err)),
      },
    );
  };
  const on = (field: "debut" | "fin") => (error?.champ === field ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {});
  return (
    <form onSubmit={submit} noValidate aria-labelledby={`${id}-titre`} className="flex flex-col gap-3" data-testid="meeting-held-form">
      <h3 id={`${id}-titre`} data-focus="meeting-held-title" tabIndex={-1} className="m-0 text-lg font-extrabold text-encre outline-none">
        Cette réunion a eu lieu ?
      </h3>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          Début réel
          <input
            ref={startRef}
            type="datetime-local"
            required
            value={start}
            onChange={(e) => {
              setStart(e.target.value);
              setError(null);
            }}
            className={fieldClass}
            data-testid="meeting-held-start"
            {...on("debut")}
          />
        </label>
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
          Fin réelle
          <input
            ref={endRef}
            type="datetime-local"
            value={end}
            onChange={(e) => {
              setEnd(e.target.value);
              setError(null);
            }}
            className={fieldClass}
            data-testid="meeting-held-end"
            {...on("fin")}
          />
        </label>
      </div>
      {error && error.champ !== "general" && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte" data-testid="meeting-held-error">
          {error.texte}
        </p>
      )}
      {error?.champ === "general" && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur outline-none" data-testid="meeting-held-error">
          {error.texte}
        </p>
      )}
      <p className="m-0 text-xs text-texte-discret" data-testid="meeting-held-no-attendees">
        Les présents ne seront pas connus : personne n'était sur la page pendant la réunion.
      </p>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={send.isPending || undefined} className={primaryClass} data-testid="meeting-held-confirm">
          {send.isPending ? "Enregistrement…" : "Enregistrer comme tenue"}
        </button>
        <button type="button" onClick={onClose} className={neutralClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
