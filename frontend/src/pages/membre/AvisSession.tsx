import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useDonnerAvis, type AvisSession as Avis } from "../../api/memberActivities";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { IconeMembre } from "./iconesMembre";

// « Ton avis sur cette session » (v1 `academy/_session_feedback`, ISC-270) :
// une note de 1 à 5, la recommandation (requise) et un mot facultatif. Une fois
// donné, l'avis se relit et ne se modifie plus. Les étoiles et le oui/non sont
// des boutons radio : le clavier les parcourt comme un seul choix.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";
const etiquette = "m-0 p-0 text-xs font-semibold uppercase tracking-wide text-loam-600";

function Etoile({ pleine, size }: { pleine: boolean; size: number }) {
  return (
    <svg
      aria-hidden="true"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill={pleine ? "#EF9B0D" : "none"}
      stroke="#B86E00"
      strokeWidth="1.6"
      strokeLinejoin="round"
    >
      <polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2" />
    </svg>
  );
}

export function AvisSession({ activityId, sessionId, avis }: { activityId: number; sessionId: number; avis: Avis | null }) {
  const merci = useRef<HTMLDivElement>(null);
  const [vientDEtreDonne, setVientDEtreDonne] = useState(false);
  const [annonce, annoncer] = useAnnouncer();
  useEffect(() => {
    if (vientDEtreDonne && avis?.state === "done") merci.current?.focus();
  }, [vientDEtreDonne, avis?.state]);

  if (!avis) return null;
  if (avis.state === "done")
    return (
      <div ref={merci} tabIndex={-1} className="mt-4 rounded-xl border border-brand-600/20 bg-brand-600/5 p-4 focus:outline-none" data-testid="avis-donne">
        <p className="m-0 text-sm font-semibold text-brand-800">Merci pour ton avis</p>
        <p className="m-0 mt-2 flex items-center gap-0.5" role="img" aria-label={`${avis.rating} sur 5`}>
          {[1, 2, 3, 4, 5].map((i) => (
            <Etoile key={i} pleine={i <= avis.rating} size={18} />
          ))}
        </p>
        {avis.would_recommend !== null && (
          <p className={`m-0 mt-2 text-sm font-medium ${avis.would_recommend ? "text-brand-700" : "text-[#B01A19]"}`}>
            {avis.would_recommend ? "Recommande" : "Ne recommande pas"}
          </p>
        )}
        {avis.comment && <p className="m-0 mt-1.5 text-sm italic text-loam-700">« {avis.comment} »</p>}
        <p role="status" className="sr-only">
          {annonce}
        </p>
      </div>
    );

  return (
    <Formulaire
      activityId={activityId}
      sessionId={sessionId}
      onDonne={(notice) => {
        setVientDEtreDonne(true);
        annoncer(notice);
      }}
    />
  );
}

function Formulaire({ activityId, sessionId, onDonne }: { activityId: number; sessionId: number; onDonne: (notice: string) => void }) {
  const id = useId();
  const [note, setNote] = useState(0);
  const [recommande, setRecommande] = useState<boolean | null>(null);
  const [mot, setMot] = useState("");
  const [erreur, setErreur, erreurN] = useAlertText();
  // Le groupe à compléter : ses boutons radio portent l'erreur, le premier prend le focus.
  const [manque, setManque] = useState<"note" | "recommande" | null>(null);
  const premiereEtoile = useRef<HTMLInputElement>(null);
  const premierChoix = useRef<HTMLInputElement>(null);
  const donner = useDonnerAvis(activityId);
  const erreurId = `${id}-erreur`;
  const invalide = (groupe: "note" | "recommande") => (manque === groupe && erreur ? { "aria-invalid": true as const, "aria-describedby": erreurId } : {});

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (donner.isPending) return;
    if (note < 1) {
      setManque("note");
      setErreur("Donne une note de 1 à 5.");
      return premiereEtoile.current?.focus();
    }
    if (recommande === null) {
      setManque("recommande");
      setErreur("Dis-nous si tu recommanderais cette session.");
      return premierChoix.current?.focus();
    }
    setManque(null);
    setErreur(null);
    donner.mutate(
      { sessionId, rating: note, would_recommend: recommande, comment: mot },
      {
        onSuccess: ({ notice }) => onDonne(notice),
        onError: (err) => {
          setManque(null);
          const message = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined)?.message : null;
          // Déjà donné (409) : la fiche relue montre l'avis rendu, qui prend le focus et dit pourquoi.
          if (err instanceof ApiError && err.status === 409 && typeof message === "string") return onDonne(message);
          setErreur(typeof message === "string" ? message : "Ton avis n'a pas pu être envoyé. Réessaie dans un instant.");
        },
      },
    );
  };

  return (
    <form onSubmit={envoyer} noValidate className="mt-4 flex flex-col gap-4 rounded-xl border border-loam-200 bg-white p-4" data-testid="avis-formulaire">
      <p className="m-0 inline-flex items-center gap-1.5 text-sm font-semibold text-brand-800">
        <IconeMembre name="message_circle" className="text-[#B01A19]" />
        Ton avis sur cette session
      </p>
      <fieldset className="m-0 border-0 p-0">
        <legend className={etiquette}>Note globale</legend>
        <div className="mt-1.5 flex items-center gap-1">
          {[1, 2, 3, 4, 5].map((i) => (
            <label
              key={i}
              className="relative inline-flex h-11 w-11 cursor-pointer items-center justify-center rounded-lg has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600"
            >
              <input
                ref={i === 1 ? premiereEtoile : undefined}
                type="radio"
                name={`${id}-note`}
                value={i}
                checked={note === i}
                onChange={() => setNote(i)}
                className="sr-only"
                {...invalide("note")}
              />
              <span className="sr-only">{i === 1 ? "1 étoile" : `${i} étoiles`}</span>
              <Etoile pleine={i <= note} size={26} />
            </label>
          ))}
        </div>
      </fieldset>
      <fieldset className="m-0 border-0 p-0">
        <legend className={etiquette}>Recommanderais-tu cette session ?</legend>
        <div className="mt-1.5 flex items-center gap-2">
          {[
            { v: true, libelle: "Oui" },
            { v: false, libelle: "Non" },
          ].map(({ v, libelle }) => (
            <label
              key={libelle}
              className={`inline-flex min-h-11 cursor-pointer items-center rounded-lg border px-4 text-sm font-medium has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600 ${
                recommande === v ? "border-brand-600 bg-brand-600/10 text-brand-800" : "border-loam-200 text-loam-700"
              }`}
            >
              <input
                ref={v ? premierChoix : undefined}
                type="radio"
                name={`${id}-recommande`}
                checked={recommande === v}
                onChange={() => setRecommande(v)}
                className="sr-only"
                {...invalide("recommande")}
              />
              {libelle}
            </label>
          ))}
        </div>
      </fieldset>
      <div>
        <label htmlFor={`${id}-mot`} className={`block ${etiquette}`}>
          Un commentaire ? (facultatif)
        </label>
        <textarea
          id={`${id}-mot`}
          rows={3}
          maxLength={5000}
          value={mot}
          onChange={(e) => setMot(e.target.value)}
          placeholder="Ce qui t'a plu, ce qu'on pourrait améliorer…"
          className={`mt-1.5 block w-full rounded-lg border border-loam-200 bg-white px-3 py-2 text-sm text-loam-800 ${focus}`}
        />
      </div>
      {erreur && (
        <p key={erreurN} id={erreurId} role="alert" className="m-0 text-sm font-medium text-[#B01A19]" data-testid="avis-erreur">
          {erreur}
        </p>
      )}
      <div>
        <button
          type="submit"
          aria-disabled={donner.isPending || undefined}
          className={`inline-flex min-h-11 items-center rounded-full bg-[#B01A19] px-4 text-sm font-semibold text-white hover:bg-[#8f1514] ${focus}`}
        >
          {donner.isPending ? "Envoi…" : "Envoyer mon avis"}
        </button>
      </div>
    </form>
  );
}
