import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useDepositAudio, useDepositTranscript, useRetryTranscript, useTranscript, type MeetingPage } from "../../api/meetings";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { refusal, type Feedback } from "./Common";

// « Enregistrement et transcript », after the v1 `transcripts/_section` and its
// reading modal: what was deposited, where the server is with it, how many
// voices are named, and the transcript itself, line by line, opened here. Here
// too, as in v1 where anyone who sees the event does it: depositing the
// recording (the server transcribes it) or a transcript already made (a JSON
// file or its pasted text), starting the transcription again after a failure,
// and naming the voices (their own screen, `/meetings/:id/voices`).

const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;
const pastille = "inline-flex min-h-11 items-center gap-2 rounded-xl border border-loam-200 bg-white px-3.5 text-sm text-loam-800";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-300 bg-white px-3 py-2 text-sm aria-[invalid=true]:border-danger-600 ${focus}`;
const primaire = `${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;

const plural = (n: number, one: string, other: string) => `${n} ${n > 1 ? other : one}`;

export function MeetingTranscript({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.transcript;
  const [lire, setLire] = useState(false);
  const panneau = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const relancer = useRetryTranscript(m.id);
  if (!t) return null;
  const relance = () => {
    if (relancer.isPending) return;
    feedback.clear();
    relancer.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("La transcription est relancée.");
        titre.current?.focus();
      },
      onError: feedback.fail,
    });
  };
  return (
    <section aria-labelledby="meeting-transcript" className="flex flex-col gap-3" data-testid="meeting-transcript">
      <h2 id="meeting-transcript" ref={titre} tabIndex={-1} className="m-0 text-xl font-extrabold text-loam-800 outline-none">
        Enregistrement et transcript
      </h2>
      {!t.present ? (
        <p className="m-0 italic text-loam-600">Rien de déposé pour l'instant.</p>
      ) : (
        <>
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0" data-testid="meeting-transcript-chips">
            {t.audio_name && (
              <li className={`${pastille} min-w-0 break-all`}>
                {t.audio_name}
                {t.duration_label && <span className="whitespace-nowrap text-xs text-loam-600">{t.duration_label}</span>}
              </li>
            )}
            <li className={pastille}>
              <span>
                <span className="sr-only">État :</span> {t.status_label}
              </span>
            </li>
            {t.voices_total > 0 && (
              <li className={`${pastille} font-bold ${t.voices_attributed === t.voices_total ? "border-success-200 text-success-700" : ""}`}>
                Voix attribuées · {t.voices_attributed}/{t.voices_total}
              </li>
            )}
          </ul>
          {t.processing_since && <p className="m-0 text-sm text-loam-600">En cours depuis {t.processing_since}. Recharge la page pour suivre l'avancement.</p>}
          {t.unavailable && <p className="m-0 text-sm text-loam-600">La chaîne de transcription n'est pas installée sur ce serveur. Le dépôt d'un transcript déjà fait reste ouvert.</p>}
          {t.failure && (
            <div className="flex flex-col gap-1 text-sm">
              <p className="m-0 text-loam-800">{t.failure}</p>
              <p className="m-0 text-loam-600">Relance quand tu veux : l'enregistrement est toujours là.</p>
            </div>
          )}
          {t.can_retry && m.can_write && (
            <div>
              <button type="button" aria-disabled={relancer.isPending || undefined} onClick={relance} className={`${bouton} border-2 border-brand-600 bg-white text-brand-700 aria-disabled:cursor-wait aria-disabled:opacity-70`} data-testid="transcript-retry">
                {relancer.isPending ? "Relance…" : "Relancer la transcription"}
              </button>
            </div>
          )}
          {t.error_detail && (
            <details data-testid="transcript-error-detail">
              <summary className={`inline-flex min-h-11 cursor-pointer items-center text-sm font-bold text-loam-700 ${focus}`}>Détail technique de l'échec</summary>
              <p className="m-0 text-xs text-loam-600">Réservé aux administrateurs du hub : la sortie brute du serveur de transcription.</p>
              <pre className="mt-2 overflow-x-auto whitespace-pre-wrap break-words rounded-xl bg-loam-50 p-3 text-xs text-loam-800">{t.error_detail}</pre>
            </details>
          )}
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
            {t.ready && (
              <button
                type="button"
                aria-expanded={lire}
                aria-controls={panneau}
                onClick={() => setLire((x) => !x)}
                className={`${bouton} border-2 border-brand-600 bg-white text-brand-700`}
              >
                {lire ? "Refermer le transcript" : "Lire le transcript"}
              </button>
            )}
            {t.download_url && (
              <a href={t.download_url} download className={lien}>
                Télécharger le fichier
              </a>
            )}
            {t.voices_total > 0 && (
              <Link to={`/meetings/${m.id}/voices`} className={lien}>
                Attribuer les voix
              </Link>
            )}
          </div>
          {t.ready && (
            <div id={panneau} hidden={!lire}>
              {lire && <Lines id={m.id} />}
            </div>
          )}
        </>
      )}
      <Depot m={m} feedback={feedback} />
    </section>
  );
}

// The two deposits, side by side and never one as a fallback of the other: the
// recording (the server transcribes it, which takes about as long as the
// meeting) and a transcript already made, which works the same when the
// transcription chain is not installed. Closed when a transcript exists (one
// does not redeposit every day), open when there is nothing yet.
function Depot({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.transcript;
  // Déposer est un geste d'écriture : qui ne fait que lire le projet lit, sans dépôt.
  if (!m.can_write) return null;
  const vide = !t || !t.present;
  return (
    <details open={vide || undefined} className="flex flex-col gap-3" data-testid="meeting-transcript-depots">
      <summary className={`inline-flex min-h-11 cursor-pointer items-center text-[15px] font-bold text-brand-700 ${focus}`}>Déposer un enregistrement ou un transcript</summary>
      {t?.present && t.busy ? (
        <p className="m-0 mt-2 text-sm text-loam-600">La transcription est en cours : attends qu'elle finisse avant de redéposer.</p>
      ) : (
        <div className="mt-2 grid gap-5 sm:grid-cols-2">
          <DepotAudio m={m} feedback={feedback} />
          <DepotTranscript m={m} feedback={feedback} />
        </div>
      )}
    </details>
  );
}

function DepotAudio({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const id = useId();
  const depot = useDepositAudio(m.id);
  const champRef = useRef<HTMLInputElement>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  const envoyer = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (depot.isPending) return;
    const fichier = champRef.current?.files?.[0];
    if (!fichier) {
      setErreur(refusal(new ApiError(422, "audio_missing")));
      champRef.current?.focus();
      return;
    }
    setErreur(null);
    feedback.clear();
    // `currentTarget` est nul une fois l'événement rendu : on garde le formulaire.
    const form = e.currentTarget;
    depot.mutate(fichier, {
      onSuccess: () => {
        form.reset();
        feedback.announce("Enregistrement déposé : le serveur le transcrit.");
        document.getElementById("meeting-transcript")?.focus();
      },
      onError: (err) => {
        setErreur(refusal(err));
        champRef.current?.focus();
      },
    });
  };
  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-2" data-testid="transcript-audio-form">
      <label htmlFor={`${id}-fichier`} className="text-sm font-bold text-loam-800">
        Déposer l'enregistrement
      </label>
      <input
        ref={champRef}
        id={`${id}-fichier`}
        type="file"
        accept="audio/*,video/*"
        aria-invalid={erreur ? true : undefined}
        aria-describedby={`${id}-aide${erreur ? ` ${id}-erreur` : ""}`}
        className={champ}
        onChange={() => setErreur(null)}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-loam-600">
        Le serveur le transcrit et sépare les voix. Une réunion de 3 h demande environ 3 h de traitement.
      </p>
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700">
          {erreur}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={depot.isPending || undefined} className={primaire}>
          {depot.isPending ? "Envoi…" : "Déposer l'enregistrement"}
        </button>
      </div>
    </form>
  );
}

function DepotTranscript({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const id = useId();
  const depot = useDepositTranscript(m.id);
  const fichierRef = useRef<HTMLInputElement>(null);
  const collerRef = useRef<HTMLTextAreaElement>(null);
  // L'erreur se rattache au champ d'où vient le contenu : le fichier, ou le JSON collé.
  const [erreur, setErreur] = useState<{ champ: "fichier" | "coller"; texte: string } | null>(null);
  const envoyer = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (depot.isPending) return;
    const form = e.currentTarget;
    const fichier = fichierRef.current?.files?.[0];
    // The file comes first, as in v1; the pasted text otherwise.
    const texte = fichier ? await fichier.text() : (collerRef.current?.value ?? "");
    const champ: "fichier" | "coller" = fichier ? "fichier" : "coller";
    if (!texte.trim()) {
      setErreur({ champ: "fichier", texte: "Choisis un fichier JSON, ou colle son contenu." });
      fichierRef.current?.focus();
      return;
    }
    setErreur(null);
    feedback.clear();
    depot.mutate(texte, {
      onSuccess: () => {
        form.reset();
        feedback.announce("Transcript déposé : les voix sont à attribuer.");
        document.getElementById("meeting-transcript")?.focus();
      },
      onError: (err) => {
        setErreur({ champ, texte: refusal(err) });
        (champ === "coller" ? collerRef : fichierRef).current?.focus();
      },
    });
  };
  return (
    <form onSubmit={envoyer} noValidate className="flex flex-col gap-2" data-testid="transcript-json-form">
      <label htmlFor={`${id}-fichier`} className="text-sm font-bold text-loam-800">
        Déposer un transcript déjà fait
      </label>
      <input
        ref={fichierRef}
        id={`${id}-fichier`}
        type="file"
        accept="application/json,.json"
        aria-invalid={erreur?.champ === "fichier" ? true : undefined}
        aria-describedby={`${id}-aide${erreur?.champ === "fichier" ? ` ${id}-erreur` : ""}`}
        className={champ}
        onChange={() => setErreur(null)}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-loam-600">
        Un JSON au format {"{ speaker, text }"}, celui qu'exporte MacWhisper. Ce chemin marche toujours, même serveur indisponible.
      </p>
      <label htmlFor={`${id}-coller`} className="text-sm font-bold text-loam-800">
        …ou colle le JSON ici
      </label>
      <textarea
        ref={collerRef}
        id={`${id}-coller`}
        rows={3}
        aria-invalid={erreur?.champ === "coller" ? true : undefined}
        aria-describedby={erreur?.champ === "coller" ? `${id}-erreur` : undefined}
        className={`${champ} font-mono text-xs`}
        onChange={() => setErreur(null)}
      />
      {erreur && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700">
          {erreur.texte}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={depot.isPending || undefined} className={primaire}>
          {depot.isPending ? "Envoi…" : "Déposer le transcript"}
        </button>
      </div>
    </form>
  );
}

// The transcript itself, each line under the name of the voice that speaks.
// It takes the focus once read, so the reader starts on its first line.
function Lines({ id }: { id: number }) {
  const q = useTranscript(id, true);
  const titre = useRef<HTMLHeadingElement>(null);
  const pret = !!q.data;
  useEffect(() => {
    if (pret) titre.current?.focus();
  }, [pret]);
  // Lines already read stay on screen when a later reread fails.
  if (!q.data) {
    if (q.error)
      return (
        <p role="alert" className="m-0 font-bold text-danger-700">
          Le transcript n'a pas pu être lu. Réessaie dans un instant.
        </p>
      );
    return (
      <p role="status" className="m-0 text-loam-600">
        Chargement du transcript…
      </p>
    );
  }
  const lignes = q.data.lines;
  return (
    <div className={`${carte} p-5`} data-testid="transcript-lines">
      <h3 ref={titre} tabIndex={-1} className="m-0 text-base font-bold text-loam-800 outline-none">
        Le transcript · {plural(lignes.length, "réplique", "répliques")} · {plural(q.data.voices_total, "voix", "voix")}
      </h3>
      <ol className={`m-0 mt-3 flex max-h-[70vh] list-none flex-col gap-4 overflow-y-auto p-0 ${focus}`} tabIndex={0} aria-label="Les répliques">
        {lignes.map((l, i) => (
          <li key={i}>
            <p className="m-0 text-sm font-bold text-loam-900">{l.speaker_name}</p>
            <p className="m-0 mt-0.5 break-words text-sm leading-relaxed text-loam-800">{l.text}</p>
          </li>
        ))}
      </ol>
    </div>
  );
}
