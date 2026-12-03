import { useEffect, useId, useRef, useState } from "react";
import { useTranscript, type MeetingPage } from "../../api/meetings";
import { bouton, carte, focus } from "../academy/CadreAcademy";

// « Enregistrement et transcript », read only, after the v1
// `transcripts/_stream` and its reading modal: what was deposited, where the
// server is with it, how many voices are named, and the transcript itself,
// line by line, opened here. Depositing a recording or a transcript, naming
// the voices and starting the transcription again stay on the v1 screen.

const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;
const pastille = "inline-flex min-h-11 items-center gap-2 rounded-xl border border-loam-200 bg-white px-3.5 text-sm text-loam-800";

const plural = (n: number, one: string, other: string) => `${n} ${n > 1 ? other : one}`;

export function MeetingTranscript({ m }: { m: MeetingPage }) {
  const t = m.transcript;
  const [lire, setLire] = useState(false);
  const panneau = useId();
  if (!t) return null;
  return (
    <section aria-labelledby="meeting-transcript" className="flex flex-col gap-3" data-testid="meeting-transcript">
      <h2 id="meeting-transcript" className="m-0 text-xl font-extrabold text-loam-800">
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
              <a href={t.download_url} className={lien}>
                Télécharger le fichier
              </a>
            )}
            {t.voices_total > 0 && (
              <a href={t.voices_url} className={lien}>
                Attribuer les voix
              </a>
            )}
          </div>
          {t.ready && (
            <div id={panneau} hidden={!lire}>
              {lire && <Lines id={m.id} />}
            </div>
          )}
        </>
      )}
      <p className="m-0 text-sm text-loam-600">
        Pour déposer un enregistrement ou un transcript déjà fait :{" "}
        <a href={m.url_v1} className={lien}>
          Ouvrir l'écran complet
        </a>
      </p>
    </section>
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
