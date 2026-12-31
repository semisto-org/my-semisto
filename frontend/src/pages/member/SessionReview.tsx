import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useGiveReview, type SessionReview as Review } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { MemberIcon } from "./memberIcons";

// « Ton avis sur cette session » (v1 `academy/_session_feedback`, ISC-270) :
// une note de 1 à 5, la recommandation (requise) et un mot facultatif. Une fois
// donné, l'avis se relit et ne se modifie plus. Les étoiles et le oui/non sont
// des boutons radio : le clavier les parcourt comme un seul choix.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const labelClass = "m-0 p-0 text-xs font-semibold uppercase tracking-wide text-texte-discret";

function Star({ full, size }: { full: boolean; size: number }) {
  return (
    <svg
      aria-hidden="true"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={full ? "#EF9B0D" : "none"}
      stroke="#B86E00"
      strokeWidth="1.6"
      strokeLinejoin="round"
    >
      <polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2" />
    </svg>
  );
}

export function SessionReview({ activityId, sessionId, review: review }: { activityId: number; sessionId: number; review: Review | null }) {
  const thanks = useRef<HTMLDivElement>(null);
  const [comesBeGiven, setBeGivenComes] = useState(false);
  const [announcement, announce] = useAnnouncer();
  useEffect(() => {
    if (comesBeGiven && review?.state === "done") thanks.current?.focus();
  }, [comesBeGiven, review?.state]);

  if (!review) return null;
  if (review.state === "done")
    return (
      <div ref={thanks} tabIndex={-1} className="mt-4 rounded-xl border border-prune/20 bg-tuile-lavande/50 p-4 focus:outline-none" data-testid="avis-donne">
        <p className="m-0 text-sm font-semibold text-encre">Merci pour ton avis</p>
        <p className="m-0 mt-2 flex items-center gap-0.5" role="img" aria-label={`${review.rating} sur 5`}>
          {[1, 2, 3, 4, 5].map((i) => (
            <Star key={i} full={i <= review.rating} size={18} />
          ))}
        </p>
        {review.would_recommend !== null && (
          <p className={`m-0 mt-2 text-sm font-medium ${review.would_recommend ? "text-prune" : "text-[#B01A19]"}`}>
            {review.would_recommend ? "Recommande" : "Ne recommande pas"}
          </p>
        )}
        {review.comment && <p className="m-0 mt-1.5 text-sm italic text-encre-douce">« {review.comment} »</p>}
        <p role="status" className="sr-only">
          {announcement}
        </p>
      </div>
    );

  return (
    <Form
      activityId={activityId}
      sessionId={sessionId}
      onGiven={(notice) => {
        setBeGivenComes(true);
        announce(notice);
      }}
    />
  );
}

function Form({ activityId, sessionId, onGiven }: { activityId: number; sessionId: number; onGiven: (notice: string) => void }) {
  const id = useId();
  const [note, setNote] = useState(0);
  const [recommended, setRecommended] = useState<boolean | null>(null);
  const [word, setWord] = useState("");
  const [error, setError, nError] = useAlertText();
  // Le groupe à compléter : ses boutons radio portent l'erreur, le premier prend le focus.
  const [missing, setMissing] = useState<"note" | "recommande" | null>(null);
  const firstStar = useRef<HTMLInputElement>(null);
  const firstChoice = useRef<HTMLInputElement>(null);
  const give = useGiveReview(activityId);
  const errorId = `${id}-erreur`;
  const invalid = (group: "note" | "recommande") => (missing === group && error ? { "aria-invalid": true as const, "aria-describedby": errorId } : {});

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (give.isPending) return;
    if (note < 1) {
      setMissing("note");
      setError("Donne une note de 1 à 5.");
      return firstStar.current?.focus();
    }
    if (recommended === null) {
      setMissing("recommande");
      setError("Dis-nous si tu recommanderais cette session.");
      return firstChoice.current?.focus();
    }
    setMissing(null);
    setError(null);
    give.mutate(
      { sessionId, rating: note, would_recommend: recommended, comment: word },
      {
        onSuccess: ({ notice }) => onGiven(notice),
        onError: (err) => {
          setMissing(null);
          const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
          // Déjà donné (409) : la fiche relue montre l'avis rendu, qui prend le focus et dit pourquoi.
          if (err instanceof ApiError && err.status === 409 && typeof message === "string") return onGiven(message);
          setError(typeof message === "string" ? message : "Ton avis n'a pas pu être envoyé. Réessaie dans un instant.");
        },
      },
    );
  };

  return (
    <form onSubmit={send} noValidate className="mt-4 flex flex-col gap-4 rounded-xl border border-encre/10 bg-white p-4" data-testid="avis-formulaire">
      <p className="m-0 inline-flex items-center gap-1.5 text-sm font-semibold text-encre">
        <MemberIcon name="message_circle" className="text-[#B01A19]" />
        Ton avis sur cette session
      </p>
      <fieldset className="m-0 border-0 p-0">
        <legend className={labelClass}>Note globale</legend>
        <div className="mt-1.5 flex items-center gap-1">
          {[1, 2, 3, 4, 5].map((i) => (
            <label
              key={i}
              className="relative inline-flex h-11 w-11 cursor-pointer items-center justify-center rounded-lg has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune"
            >
              <input
                ref={i === 1 ? firstStar : undefined}
                type="radio"
                name={`${id}-note`}
                value={i}
                checked={note === i}
                onChange={() => setNote(i)}
                className="sr-only"
                {...invalid("note")}
              />
              <span className="sr-only">{i === 1 ? "1 étoile" : `${i} étoiles`}</span>
              <Star full={i <= note} size={26} />
            </label>
          ))}
        </div>
      </fieldset>
      <fieldset className="m-0 border-0 p-0">
        <legend className={labelClass}>Recommanderais-tu cette session ?</legend>
        <div className="mt-1.5 flex items-center gap-2">
          {[
            { v: true, libelle: "Oui" },
            { v: false, libelle: "Non" },
          ].map(({ v, libelle: label }) => (
            <label
              key={label}
              className={`inline-flex min-h-11 cursor-pointer items-center rounded-lg border px-4 text-sm font-medium has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
                recommended === v ? "border-prune bg-tuile-lavande text-encre" : "border-encre/10 text-encre-douce"
              }`}
            >
              <input
                ref={v ? firstChoice : undefined}
                type="radio"
                name={`${id}-recommande`}
                checked={recommended === v}
                onChange={() => setRecommended(v)}
                className="sr-only"
                {...invalid("recommande")}
              />
              {label}
            </label>
          ))}
        </div>
      </fieldset>
      <div>
        <label htmlFor={`${id}-mot`} className={`block ${labelClass}`}>
          Un commentaire ? (facultatif)
        </label>
        <textarea
          id={`${id}-mot`}
          rows={3}
          maxLength={5000}
          value={word}
          onChange={(e) => setWord(e.target.value)}
          placeholder="Ce qui t'a plu, ce qu'on pourrait améliorer…"
          className={`mt-1.5 block w-full rounded-lg border border-encre/10 bg-white px-3 py-2 text-sm text-encre ${focus}`}
        />
      </div>
      {error && (
        <p key={nError} id={errorId} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="avis-erreur">
          {error}
        </p>
      )}
      <div>
        <button
          type="submit"
          aria-disabled={give.isPending || undefined}
          className={`inline-flex min-h-11 items-center rounded-full bg-[#B01A19] px-4 text-sm font-semibold text-white hover:bg-[#8f1514] ${focus}`}
        >
          {give.isPending ? "Envoi…" : "Envoyer mon avis"}
        </button>
      </div>
    </form>
  );
}
