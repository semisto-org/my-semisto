import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useDepositAudio, useDepositTranscript, useRetryTranscript, useTranscript, type MeetingPage } from "../../api/meetings";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { EmptyState, sectionTitle as sectionTitleClass, refusal, type Feedback } from "./Common";

// « Enregistrement et transcript », after the v1 `transcripts/_section` and its
// reading modal: what was deposited, where the server is with it, how many
// voices are named, and the transcript itself, line by line, opened here. Here
// too, as in v1 where anyone who sees the event does it: depositing the
// recording (the server transcribes it) or a transcript already made (a JSON
// file or its pasted text), starting the transcription again after a failure,
// and naming the voices (their own screen, `/meetings/:id/voices`).

const linkClass = `inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`;
const badgeClass = "inline-flex min-h-11 items-center gap-2 rounded-xl border border-encre/10 bg-white px-3.5 text-sm text-encre";
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-sm aria-[invalid=true]:border-alerte ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;

const plural = (n: number, one: string, other: string) => `${n} ${n > 1 ? other : one}`;

export function MeetingTranscript({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.transcript;
  const [read, setRead] = useState(false);
  const panel = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const remind = useRetryTranscript(m.id);
  if (!t) return null;
  const followUp = () => {
    if (remind.isPending) return;
    feedback.clear();
    remind.mutate(undefined, {
      onSuccess: () => {
        feedback.announce("La transcription est relancée.");
        title.current?.focus();
      },
      onError: feedback.fail,
    });
  };
  return (
    <section aria-labelledby="meeting-transcript" className="flex flex-col gap-3" data-testid="meeting-transcript">
      <h2 id="meeting-transcript" ref={title} tabIndex={-1} className={`${sectionTitleClass} outline-none`}>
        Enregistrement et transcript
      </h2>
      {!t.present ? (
        <EmptyState>Rien de déposé pour l'instant.</EmptyState>
      ) : (
        <>
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0" data-testid="meeting-transcript-chips">
            {t.audio_name && (
              <li className={`${badgeClass} min-w-0 break-all`}>
                {t.audio_name}
                {t.duration_label && <span className="whitespace-nowrap text-xs text-texte-discret">{t.duration_label}</span>}
              </li>
            )}
            <li className={badgeClass}>
              <span>
                <span className="sr-only">État :</span> {t.status_label}
              </span>
            </li>
            {t.voices_total > 0 && (
              <li className={`${badgeClass} font-bold ${t.voices_attributed === t.voices_total ? "border-ton-succes/20 text-ton-succes" : ""}`}>
                Voix attribuées · {t.voices_attributed}/{t.voices_total}
              </li>
            )}
          </ul>
          {t.processing_since && <p className="m-0 text-sm text-texte-discret">En cours depuis {t.processing_since}. Recharge la page pour suivre l'avancement.</p>}
          {t.unavailable && <p className="m-0 text-sm text-texte-discret">La chaîne de transcription n'est pas installée sur ce serveur. Le dépôt d'un transcript déjà fait reste ouvert.</p>}
          {t.failure && (
            <div className="flex flex-col gap-1 text-sm">
              <p className="m-0 text-encre">{t.failure}</p>
              <p className="m-0 text-texte-discret">Relance quand tu veux : l'enregistrement est toujours là.</p>
            </div>
          )}
          {t.can_retry && m.can_write && (
            <div>
              <button type="button" aria-disabled={remind.isPending || undefined} onClick={followUp} className={`${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`} data-testid="transcript-retry">
                {remind.isPending ? "Relance…" : "Relancer la transcription"}
              </button>
            </div>
          )}
          {t.error_detail && (
            <details data-testid="transcript-error-detail">
              <summary className={`inline-flex min-h-11 cursor-pointer items-center text-sm font-bold text-encre-douce ${focus}`}>Détail technique de l'échec</summary>
              <p className="m-0 text-xs text-texte-discret">Réservé aux administrateurs du hub : la sortie brute du serveur de transcription.</p>
              <pre className="mt-2 overflow-x-auto whitespace-pre-wrap break-words rounded-xl bg-fond-vide p-3 text-xs text-encre">{t.error_detail}</pre>
            </details>
          )}
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
            {t.ready && (
              <button
                type="button"
                aria-expanded={read}
                aria-controls={panel}
                onClick={() => setRead((x) => !x)}
                className={`${buttonClass} border-2 border-prune bg-white text-prune`}
              >
                {read ? "Refermer le transcript" : "Lire le transcript"}
              </button>
            )}
            {t.download_url && (
              <a href={t.download_url} download className={linkClass}>
                Télécharger le fichier
              </a>
            )}
            {t.voices_total > 0 && (
              <Link to={`/meetings/${m.id}/voices`} className={linkClass}>
                Attribuer les voix
              </Link>
            )}
          </div>
          {t.ready && (
            <div id={panel} hidden={!read}>
              {read && <Lines id={m.id} />}
            </div>
          )}
        </>
      )}
      <Upload m={m} feedback={feedback} />
    </section>
  );
}

// The two deposits, side by side and never one as a fallback of the other: the
// recording (the server transcribes it, which takes about as long as the
// meeting) and a transcript already made, which works the same when the
// transcription chain is not installed. Closed when a transcript exists (one
// does not redeposit every day), open when there is nothing yet.
function Upload({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const t = m.transcript;
  // Déposer est un geste d'écriture : qui ne fait que lire le projet lit, sans dépôt.
  if (!m.can_write) return null;
  const empty = !t || !t.present;
  return (
    <details open={empty || undefined} className="flex flex-col gap-3" data-testid="meeting-transcript-depots">
      <summary className={`inline-flex min-h-11 cursor-pointer items-center text-[15px] font-bold text-prune ${focus}`}>Déposer un enregistrement ou un transcript</summary>
      {t?.present && t.busy ? (
        <p className="m-0 mt-2 text-sm text-texte-discret">La transcription est en cours : attends qu'elle finisse avant de redéposer.</p>
      ) : (
        <div className="mt-2 grid gap-5 sm:grid-cols-2">
          <AudioUpload m={m} feedback={feedback} />
          <TranscriptUpload m={m} feedback={feedback} />
        </div>
      )}
    </details>
  );
}

function AudioUpload({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const id = useId();
  const upload = useDepositAudio(m.id);
  const fieldRef = useRef<HTMLInputElement>(null);
  const [error, setError] = useState<string | null>(null);
  const send = (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (upload.isPending) return;
    const file = fieldRef.current?.files?.[0];
    if (!file) {
      setError(refusal(new ApiError(422, "audio_missing")));
      fieldRef.current?.focus();
      return;
    }
    setError(null);
    feedback.clear();
    // `currentTarget` est nul une fois l'événement rendu : on garde le formulaire.
    const form = e.currentTarget;
    upload.mutate(file, {
      onSuccess: () => {
        form.reset();
        feedback.announce("Enregistrement déposé : le serveur le transcrit.");
        document.getElementById("meeting-transcript")?.focus();
      },
      onError: (err) => {
        setError(refusal(err));
        fieldRef.current?.focus();
      },
    });
  };
  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-2" data-testid="transcript-audio-form">
      <label htmlFor={`${id}-fichier`} className="text-sm font-bold text-encre">
        Déposer l'enregistrement
      </label>
      <input
        ref={fieldRef}
        id={`${id}-fichier`}
        type="file"
        accept="audio/*,video/*"
        aria-invalid={error ? true : undefined}
        aria-describedby={`${id}-aide${error ? ` ${id}-erreur` : ""}`}
        className={fieldClass}
        onChange={() => setError(null)}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
        Le serveur le transcrit et sépare les voix. Une réunion de 3 h demande environ 3 h de traitement.
      </p>
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={upload.isPending || undefined} className={primaryClass}>
          {upload.isPending ? "Envoi…" : "Déposer l'enregistrement"}
        </button>
      </div>
    </form>
  );
}

function TranscriptUpload({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const id = useId();
  const upload = useDepositTranscript(m.id);
  const fileRef = useRef<HTMLInputElement>(null);
  const pasteRef = useRef<HTMLTextAreaElement>(null);
  // L'erreur se rattache au champ d'où vient le contenu : le fichier, ou le JSON collé.
  const [error, setError] = useState<{ champ: "fichier" | "coller"; texte: string } | null>(null);
  const send = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (upload.isPending) return;
    const form = e.currentTarget;
    const file = fileRef.current?.files?.[0];
    // The file comes first, as in v1; the pasted text otherwise.
    const text = file ? await file.text() : (pasteRef.current?.value ?? "");
    const field: "fichier" | "coller" = file ? "fichier" : "coller";
    if (!text.trim()) {
      setError({ champ: "fichier", texte: "Choisis un fichier JSON, ou colle son contenu." });
      fileRef.current?.focus();
      return;
    }
    setError(null);
    feedback.clear();
    upload.mutate(text, {
      onSuccess: () => {
        form.reset();
        feedback.announce("Transcript déposé : les voix sont à attribuer.");
        document.getElementById("meeting-transcript")?.focus();
      },
      onError: (err) => {
        setError({ champ: field, texte: refusal(err) });
        (field === "coller" ? pasteRef : fileRef).current?.focus();
      },
    });
  };
  return (
    <form onSubmit={send} noValidate className="flex flex-col gap-2" data-testid="transcript-json-form">
      <label htmlFor={`${id}-fichier`} className="text-sm font-bold text-encre">
        Déposer un transcript déjà fait
      </label>
      <input
        ref={fileRef}
        id={`${id}-fichier`}
        type="file"
        accept="application/json,.json"
        aria-invalid={error?.champ === "fichier" ? true : undefined}
        aria-describedby={`${id}-aide${error?.champ === "fichier" ? ` ${id}-erreur` : ""}`}
        className={fieldClass}
        onChange={() => setError(null)}
      />
      <p id={`${id}-aide`} className="m-0 text-xs text-texte-discret">
        Un JSON au format {"{ speaker, text }"}, celui qu'exporte MacWhisper. Ce chemin marche toujours, même serveur indisponible.
      </p>
      <label htmlFor={`${id}-coller`} className="text-sm font-bold text-encre">
        …ou colle le JSON ici
      </label>
      <textarea
        ref={pasteRef}
        id={`${id}-coller`}
        rows={3}
        aria-invalid={error?.champ === "coller" ? true : undefined}
        aria-describedby={error?.champ === "coller" ? `${id}-erreur` : undefined}
        className={`${fieldClass} font-mono text-xs`}
        onChange={() => setError(null)}
      />
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error.texte}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={upload.isPending || undefined} className={primaryClass}>
          {upload.isPending ? "Envoi…" : "Déposer le transcript"}
        </button>
      </div>
    </form>
  );
}

// The transcript itself, each line under the name of the voice that speaks.
// It takes the focus once read, so the reader starts on its first line.
function Lines({ id }: { id: number }) {
  const q = useTranscript(id, true);
  const title = useRef<HTMLHeadingElement>(null);
  const ready = !!q.data;
  useEffect(() => {
    if (ready) title.current?.focus();
  }, [ready]);
  // Lines already read stay on screen when a later reread fails.
  if (!q.data) {
    if (q.error)
      return (
        <p role="alert" className="m-0 font-bold text-alerte">
          Le transcript n'a pas pu être lu. Réessaie dans un instant.
        </p>
      );
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement du transcript…
      </p>
    );
  }
  const rows = q.data.lines;
  return (
    <div className={`${cardClass} p-5`} data-testid="transcript-lines">
      <h3 ref={title} tabIndex={-1} className="m-0 text-h3-carte font-black text-encre outline-none">
        Le transcript · {plural(rows.length, "réplique", "répliques")} · {plural(q.data.voices_total, "voix", "voix")}
      </h3>
      <ol className={`m-0 mt-3 flex max-h-[70vh] list-none flex-col gap-4 overflow-y-auto p-0 ${focus}`} tabIndex={0} aria-label="Les répliques">
        {rows.map((l, i) => (
          <li key={i}>
            <p className="m-0 text-sm font-bold text-encre">{l.speaker_name}</p>
            <p className="m-0 mt-0.5 break-words text-sm leading-relaxed text-encre">{l.text}</p>
          </li>
        ))}
      </ol>
    </div>
  );
}
