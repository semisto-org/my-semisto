import { useEffect, useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { lienDuDocument } from "../../api/projectDocument";
import { useLancerTranscription, useTranscriptionDuFichier, type Transcription } from "../../api/uploadTranscript";
import { useAnnouncer } from "../../lib/announce";
import { dateEtHeure } from "./FilDuRecording";
import { boutonSecondaire, focus } from "./ecriture";

// « Transcrire ce fichier audio » (v1 `uploads/transcripts`, ISC-1293 à 1300) :
// lancer la transcription sur le serveur, suivre son état, ouvrir le document
// produit, relancer après un échec, retranscrire (une NOUVELLE transcription,
// jamais un écrasement). Un fichier peut porter plusieurs transcriptions : celles
// qui sont prêtes se listent, la plus récente en premier.

const duree = (s: number) => {
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  return h > 0 ? `${h} h ${String(m).padStart(2, "0")} min` : m > 0 ? `${m} min ${String(sec).padStart(2, "0")} s` : `${sec} s`;
};

// Les pastilles d'état de la v1, mot pour mot.
function etat(t: Transcription): string {
  switch (t.status) {
    case "pending":
      return "en attente de transcription";
    case "processing":
      return t.slices_total > 0
        ? `transcription en cours… · tranche ${Math.min(t.slices_done + 1, t.slices_total)} sur ${t.slices_total}`
        : "transcription en cours…";
    case "ready":
      return t.duration_seconds ? `transcrit sur le serveur · ${duree(Math.round(t.duration_seconds))}` : "transcrit sur le serveur";
    case "failed":
      return "la transcription a échoué";
    case "unavailable":
      return "transcription serveur indisponible";
  }
}

const refus = (e: unknown) => {
  if (e instanceof ApiError) {
    if (e.code === "transcript_processing") return "Une transcription est déjà en cours pour ce fichier.";
    if (e.code === "not_transcribable") return "Ce fichier n'a pas de piste sonore lisible : il n'y a rien à transcrire.";
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "transcript_not_found") return "Il n'y a pas encore de transcription à relancer.";
  }
  return "La transcription n'a pas pu être lancée. Réessaie dans un instant.";
};

export function TranscriptionDuFichier({
  projetId,
  uploadId,
  hubId,
  writable,
  annoncer,
}: {
  projetId: number;
  uploadId: number;
  hubId: number;
  writable: boolean;
  annoncer: (message: string) => void;
}) {
  const requete = useTranscriptionDuFichier(uploadId, hubId);
  const lancer = useLancerTranscription(uploadId, hubId);
  const [alerte, dire] = useAnnouncer();
  const etatRef = useRef<HTMLParagraphElement>(null);
  const courante = requete.data?.transcript ?? null;
  const documents = requete.data?.documents ?? [];
  const occupe = courante?.status === "pending" || courante?.status === "processing";

  // L'état change tout seul (le serveur avance) : on le dit, sans voler le focus.
  const dernier = useRef<string | null>(null);
  useEffect(() => {
    if (!courante) return;
    const phrase = etat(courante);
    const marque = `${courante.id}:${courante.status}`;
    if (dernier.current !== null && dernier.current !== marque) annoncer(`Transcription : ${phrase}.`);
    dernier.current = marque;
  }, [courante, annoncer]);

  const geste = () => {
    if (lancer.isPending || occupe) return;
    const relancer = courante?.status === "failed" || courante?.status === "unavailable";
    lancer.mutate(
      { relancer },
      {
        onSuccess: () => {
          annoncer(relancer ? "Transcription relancée : le serveur s'en occupe." : "Transcription lancée : le serveur s'en occupe.");
          // Le bouton change de rôle : le focus passe à l'état, jamais au corps de la page.
          window.setTimeout(() => etatRef.current?.focus());
        },
        onError: (e) => dire(refus(e)),
      },
    );
  };

  const libelle = occupe
    ? "Transcrire ce fichier audio"
    : courante?.status === "failed" || courante?.status === "unavailable"
      ? "Relancer la transcription"
      : courante?.status === "ready"
        ? "Retranscrire"
        : "Transcrire ce fichier audio";

  return (
    <section aria-labelledby={`transcription-${uploadId}`} className="mt-4 flex flex-col gap-2 border-t border-encre/7 pt-3" data-testid="upload-transcription">
      <h2 id={`transcription-${uploadId}`} className="m-0 text-base font-black text-encre">
        Transcription
      </h2>
      {requete.isPending ? (
        <p className="m-0 text-sm text-texte-discret">Chargement de la transcription…</p>
      ) : requete.isError ? (
        <p role="alert" className="m-0 flex flex-wrap items-center gap-2 text-sm font-bold text-alerte">
          La transcription n'a pas pu être lue.
          <button type="button" onClick={() => void requete.refetch()} className={boutonSecondaire}>
            Réessayer
          </button>
        </p>
      ) : (
        <>
          <div className="flex flex-wrap items-center gap-2.5" data-status={courante?.status ?? "aucune"}>
            {courante?.status === "ready" && courante.document_recording_id ? (
              <Link
                to={lienDuDocument(projetId, courante.document_recording_id)}
                className={`inline-flex min-h-11 items-center gap-2 rounded-xl border border-encre/10 px-3.5 text-sm text-encre hover:border-loam-300 ${focus}`}
              >
                Transcription : voir le document
                <span className="text-xs text-texte-discret">{etat(courante)}</span>
              </Link>
            ) : (
              courante && (
                <p ref={etatRef} tabIndex={-1} data-testid="upload-transcript-status" className={`m-0 inline-flex min-h-11 items-center rounded-xl border border-encre/10 px-3.5 text-sm text-encre-douce ${focus}`}>
                  {etat(courante)}
                </p>
              )
            )}
            {writable && (
              <button
                type="button"
                onClick={geste}
                aria-disabled={occupe || lancer.isPending || undefined}
                aria-describedby={occupe ? `transcription-${uploadId}-attente` : undefined}
                className={`${boutonSecondaire} ${occupe ? "opacity-60" : ""}`}
              >
                {lancer.isPending ? "Envoi…" : libelle}
              </button>
            )}
          </div>

          {courante?.status === "processing" && courante.processing_elapsed_seconds !== null && (
            <p id={`transcription-${uploadId}-attente`} className="m-0 text-sm text-texte-discret">
              En cours depuis {duree(courante.processing_elapsed_seconds)}. La page se met à jour toute seule à mesure que le serveur avance.
            </p>
          )}
          {courante?.status === "pending" && (
            <p id={`transcription-${uploadId}-attente`} className="m-0 text-sm text-texte-discret">
              Le serveur va s'en occuper : la page se met à jour toute seule.
            </p>
          )}
          {courante?.status === "unavailable" && (
            <p className="m-0 text-sm text-texte-discret">La chaîne de transcription n'est pas installée sur ce serveur. Relance quand elle le sera : le fichier reste là.</p>
          )}
          {courante?.status === "failed" && courante.failure_message && (
            <p data-testid="upload-transcript-failed-reason" className="m-0 text-sm text-encre-douce">
              {courante.failure_message}
            </p>
          )}
          {!courante && writable && <p className="m-0 text-sm text-texte-discret">Ce fichier n'a pas encore été transcrit.</p>}
          {!courante && !writable && <p className="m-0 text-sm text-texte-discret">Ce fichier n'a pas été transcrit.</p>}

          {documents.length > 1 && (
            <ul aria-label="Transcriptions prêtes" className="m-0 flex list-none flex-col gap-0.5 p-0 text-sm">
              {documents.map((d) => (
                <li key={d.id}>
                  <Link to={lienDuDocument(projetId, d.document_recording_id)} className={`inline-flex min-h-11 items-center text-prune underline ${focus}`}>
                    Transcription du <time dateTime={d.created_at}>{dateEtHeure(d.created_at)}</time>
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      <div role="alert" className={alerte ? "m-0 text-sm font-bold text-alerte" : "sr-only"}>
        {alerte}
      </div>
    </section>
  );
}
