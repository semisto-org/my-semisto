import { useEffect, useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { linkOfDocument } from "../../api/projectDocument";
import { useLaunchTranscription, useFileTranscription, type Transcription } from "../../api/uploadTranscript";
import { useAnnouncer } from "../../lib/announce";
import { dateAndHour } from "./RecordingThread";
import { secondaryButton as secondaryButtonClass, focus } from "./editing";

// « Transcrire ce fichier audio » (v1 `uploads/transcripts`, ISC-1293 à 1300) :
// lancer la transcription sur le serveur, suivre son état, ouvrir le document
// produit, relancer après un échec, retranscrire (une NOUVELLE transcription,
// jamais un écrasement). Un fichier peut porter plusieurs transcriptions : celles
// qui sont prêtes se listent, la plus récente en premier.

const duration = (s: number) => {
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  return h > 0 ? `${h} h ${String(m).padStart(2, "0")} min` : m > 0 ? `${m} min ${String(sec).padStart(2, "0")} s` : `${sec} s`;
};

// Les pastilles d'état de la v1, mot pour mot.
function state(t: Transcription): string {
  switch (t.status) {
    case "pending":
      return "en attente de transcription";
    case "processing":
      return t.slices_total > 0
        ? `transcription en cours… · tranche ${Math.min(t.slices_done + 1, t.slices_total)} sur ${t.slices_total}`
        : "transcription en cours…";
    case "ready":
      return t.duration_seconds ? `transcrit sur le serveur · ${duration(Math.round(t.duration_seconds))}` : "transcrit sur le serveur";
    case "failed":
      return "la transcription a échoué";
    case "unavailable":
      return "transcription serveur indisponible";
  }
}

const refusal = (e: unknown) => {
  if (e instanceof ApiError) {
    if (e.code === "transcript_processing") return "Une transcription est déjà en cours pour ce fichier.";
    if (e.code === "not_transcribable") return "Ce fichier n'a pas de piste sonore lisible : il n'y a rien à transcrire.";
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "transcript_not_found") return "Il n'y a pas encore de transcription à relancer.";
  }
  return "La transcription n'a pas pu être lancée. Réessaie dans un instant.";
};

export function FileTranscription({
  projetId: projectId,
  uploadId,
  hubId,
  writable,
  announce,
}: {
  projetId: number;
  uploadId: number;
  hubId: number;
  writable: boolean;
  announce: (message: string) => void;
}) {
  const query = useFileTranscription(uploadId, hubId);
  const launch = useLaunchTranscription(uploadId, hubId);
  const [alert, say] = useAnnouncer();
  const stateRef = useRef<HTMLParagraphElement>(null);
  const current = query.data?.transcript ?? null;
  const documents = query.data?.documents ?? [];
  const busy = current?.status === "pending" || current?.status === "processing";

  // L'état change tout seul (le serveur avance) : on le dit, sans voler le focus.
  const last = useRef<string | null>(null);
  useEffect(() => {
    if (!current) return;
    const sentence = state(current);
    const mark = `${current.id}:${current.status}`;
    if (last.current !== null && last.current !== mark) announce(`Transcription : ${sentence}.`);
    last.current = mark;
  }, [current, announce]);

  const action = () => {
    if (launch.isPending || busy) return;
    const remind = current?.status === "failed" || current?.status === "unavailable";
    launch.mutate(
      { relancer: remind },
      {
        onSuccess: () => {
          announce(remind ? "Transcription relancée : le serveur s'en occupe." : "Transcription lancée : le serveur s'en occupe.");
          // Le bouton change de rôle : le focus passe à l'état, jamais au corps de la page.
          window.setTimeout(() => stateRef.current?.focus());
        },
        onError: (e) => say(refusal(e)),
      },
    );
  };

  const label = busy
    ? "Transcrire ce fichier audio"
    : current?.status === "failed" || current?.status === "unavailable"
      ? "Relancer la transcription"
      : current?.status === "ready"
        ? "Retranscrire"
        : "Transcrire ce fichier audio";

  return (
    <section aria-labelledby={`transcription-${uploadId}`} className="mt-4 flex flex-col gap-2 border-t border-encre/7 pt-3" data-testid="upload-transcription">
      <h2 id={`transcription-${uploadId}`} className="m-0 text-base font-black text-encre">
        Transcription
      </h2>
      {query.isPending ? (
        <p className="m-0 text-sm text-texte-discret">Chargement de la transcription…</p>
      ) : query.isError ? (
        <p role="alert" className="m-0 flex flex-wrap items-center gap-2 text-sm font-bold text-alerte">
          La transcription n'a pas pu être lue.
          <button type="button" onClick={() => void query.refetch()} className={secondaryButtonClass}>
            Réessayer
          </button>
        </p>
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-2.5" data-status={current?.status ?? "aucune"}>
            {current?.status === "ready" && current.document_recording_id ? (
              <Link
                to={linkOfDocument(projectId, current.document_recording_id)}
                className={`inline-flex min-h-11 items-center gap-2 rounded-xl border border-encre/10 px-3.5 text-sm text-encre hover:border-encre/30 ${focus}`}
              >
                Transcription : voir le document
                <span className="text-xs text-texte-discret">{state(current)}</span>
              </Link>
            ) : (
              current && (
                <p ref={stateRef} tabIndex={-1} data-testid="upload-transcript-status" className={`m-0 inline-flex min-h-11 items-center rounded-xl border border-encre/10 px-3.5 text-sm text-encre-douce ${focus}`}>
                  {state(current)}
                </p>
              )
            )}
            {writable && (
              <button
                type="button"
                onClick={action}
                aria-disabled={busy || launch.isPending || undefined}
                aria-describedby={busy ? `transcription-${uploadId}-attente` : undefined}
                className={`${secondaryButtonClass} ${busy ? "opacity-60" : ""}`}
              >
                {launch.isPending ? "Envoi…" : label}
              </button>
            )}
          </div>

          {current?.status === "processing" && current.processing_elapsed_seconds !== null && (
            <p id={`transcription-${uploadId}-attente`} className="m-0 text-sm text-texte-discret">
              En cours depuis {duration(current.processing_elapsed_seconds)}. La page se met à jour toute seule à mesure que le serveur avance.
            </p>
          )}
          {current?.status === "pending" && (
            <p id={`transcription-${uploadId}-attente`} className="m-0 text-sm text-texte-discret">
              Le serveur va s'en occuper : la page se met à jour toute seule.
            </p>
          )}
          {current?.status === "unavailable" && (
            <p className="m-0 text-sm text-texte-discret">La chaîne de transcription n'est pas installée sur ce serveur. Relance quand elle le sera : le fichier reste là.</p>
          )}
          {current?.status === "failed" && current.failure_message && (
            <p data-testid="upload-transcript-failed-reason" className="m-0 text-sm text-encre-douce">
              {current.failure_message}
            </p>
          )}
          {!current && writable && <p className="m-0 text-sm text-texte-discret">Ce fichier n'a pas encore été transcrit.</p>}
          {!current && !writable && <p className="m-0 text-sm text-texte-discret">Ce fichier n'a pas été transcrit.</p>}

          {documents.length > 1 && (
            <ul aria-label="Transcriptions prêtes" className="m-0 flex list-none flex-col gap-0.5 p-0 text-sm">
              {documents.map((d) => (
                <li key={d.id}>
                  <Link to={linkOfDocument(projectId, d.document_recording_id)} className={`inline-flex min-h-11 items-center text-prune underline ${focus}`}>
                    Transcription du <time dateTime={d.created_at}>{dateAndHour(d.created_at)}</time>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      <div role="alert" className={alert ? "m-0 text-sm font-bold text-alerte" : "sr-only"}>
        {alert}
      </div>
    </section>
  );
}
