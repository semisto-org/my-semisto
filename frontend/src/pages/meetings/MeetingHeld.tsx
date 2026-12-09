import { useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useRecordHeld, type MeetingPage } from "../../api/meetings";
import { bouton, focus } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";

// « Cette réunion a eu lieu » (v1 `meeting_held`, T10) : le rattrapage d'une
// réunion passée que personne n'a démarrée, sans quoi elle ne pourrait jamais
// atteindre « terminée » (compte rendu, tri des tâches, « La dernière fois »).
// Discret : la carte n'existe que pour un organisateur, sur une réunion passée
// jamais démarrée. Les horaires prévus préremplissent le début et la fin réels ;
// on ne prétend pas connaître les présents.

const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 aria-[invalid=true]:border-danger-600 ${focus}`;
const primaire = `${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutre = `${bouton} border border-loam-900/15 bg-white text-loam-700`;

type Erreur = { champ: "debut" | "fin" | "general"; texte: string };

// Les refus de l'horloge, dits au champ qui les cause ; le reste est une panne de la page.
function lire(err: unknown): Erreur {
  if (err instanceof ApiError && err.code === "meeting_state") {
    const raison = String((err.details as { error?: { reason?: unknown } }).error?.reason ?? "");
    if (/fin précède|dans le futur/.test(raison)) return { champ: "fin", texte: "La fin doit venir après le début et ne peut pas être dans le futur." };
    if (/horaires/.test(raison)) return { champ: "debut", texte: "Indique l'heure de début de la réunion." };
  }
  return { champ: "general", texte: refusal(err) };
}

export function MeetingHeld({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const [ouvert, setOuvert] = useState(false);
  const refocus = useRefocus();
  if (!m.can_record_past_meeting) return null;
  return (
    <div className="flex flex-col gap-3 rounded-xl bg-humus-50 px-4 py-3.5" data-testid="meeting-held">
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
        <p className="m-0 text-sm text-loam-700">
          Personne n'a démarré la réunion sur le moment. Enregistre-la comme tenue pour ouvrir le compte rendu et le tri des tâches : les horaires prévus sont pré-remplis, corrige-les si besoin.
        </p>
        {!ouvert && (
          <button
            type="button"
            data-focus="meeting-held-open"
            aria-expanded={false}
            onClick={() => {
              setOuvert(true);
              refocus("meeting-held-title");
            }}
            className={`${bouton} border-2 border-brand-600 bg-white text-brand-700`}
            data-testid="meeting-held-open"
          >
            Cette réunion a eu lieu
          </button>
        )}
      </div>
      {ouvert && (
        <Formulaire
          m={m}
          feedback={feedback}
          onClose={() => {
            setOuvert(false);
            refocus("meeting-held-open");
          }}
        />
      )}
    </div>
  );
}

function Formulaire({ m, feedback, onClose }: { m: MeetingPage; feedback: Feedback; onClose: () => void }) {
  const id = useId();
  const envoyer = useRecordHeld(m.id);
  const refocus = useRefocus();
  const [debut, setDebut] = useState(m.held_defaults?.started_at ?? "");
  const [fin, setFin] = useState(m.held_defaults?.ended_at ?? "");
  const [erreur, setErreur] = useState<Erreur | null>(null);
  const debutRef = useRef<HTMLInputElement>(null);
  const finRef = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);

  const montrer = (e: Erreur) => {
    setErreur(e);
    if (e.champ === "debut") debutRef.current?.focus();
    else if (e.champ === "fin") finRef.current?.focus();
    else window.setTimeout(() => alerte.current?.focus(), 0);
  };
  const soumettre = (ev: FormEvent) => {
    ev.preventDefault();
    if (envoyer.isPending) return;
    feedback.clear();
    if (!debut) return montrer({ champ: "debut", texte: "Indique l'heure de début de la réunion." });
    setErreur(null);
    envoyer.mutate(
      { meeting_started_at: debut, meeting_ended_at: fin },
      {
        onSuccess: () => {
          feedback.announce("Réunion enregistrée comme tenue : place au compte rendu et au tri des tâches.");
          refocus("meeting-title");
        },
        onError: (err) => montrer(lire(err)),
      },
    );
  };
  const sur = (champ: "debut" | "fin") => (erreur?.champ === champ ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {});
  return (
    <form onSubmit={soumettre} noValidate aria-labelledby={`${id}-titre`} className="flex flex-col gap-3" data-testid="meeting-held-form">
      <h3 id={`${id}-titre`} data-focus="meeting-held-title" tabIndex={-1} className="m-0 text-lg font-extrabold text-loam-900 outline-none">
        Cette réunion a eu lieu ?
      </h3>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
          Début réel
          <input
            ref={debutRef}
            type="datetime-local"
            required
            value={debut}
            onChange={(e) => {
              setDebut(e.target.value);
              setErreur(null);
            }}
            className={champ}
            data-testid="meeting-held-start"
            {...sur("debut")}
          />
        </label>
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
          Fin réelle
          <input
            ref={finRef}
            type="datetime-local"
            value={fin}
            onChange={(e) => {
              setFin(e.target.value);
              setErreur(null);
            }}
            className={champ}
            data-testid="meeting-held-end"
            {...sur("fin")}
          />
        </label>
      </div>
      {erreur && erreur.champ !== "general" && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700" data-testid="meeting-held-error">
          {erreur.texte}
        </p>
      )}
      {erreur?.champ === "general" && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 rounded-lg bg-danger-50 px-3 py-2 text-sm font-bold text-danger-700 outline-none" data-testid="meeting-held-error">
          {erreur.texte}
        </p>
      )}
      <p className="m-0 text-xs text-loam-600" data-testid="meeting-held-no-attendees">
        Les présents ne seront pas connus : personne n'était sur la page pendant la réunion.
      </p>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={envoyer.isPending || undefined} className={primaire} data-testid="meeting-held-confirm">
          {envoyer.isPending ? "Enregistrement…" : "Enregistrer comme tenue"}
        </button>
        <button type="button" onClick={onClose} className={neutre}>
          Annuler
        </button>
      </div>
    </form>
  );
}
