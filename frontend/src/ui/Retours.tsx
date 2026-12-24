import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { classesBouton, ContenuBouton } from "./Button";

// Retours et états (DESIGN.md, « Feedback ») : chaque geste a une réponse
// visible, chaque liste un état vide qui invite à agir, chaque chargement un squelette.

type Toast = { id: number; message: string; annuler?: () => void; topic?: string };
// `topic`: a new toast replaces the one already shown on the same topic, for
// the gestures one repeats down a list.
type Annoncer = (message: string, annuler?: () => void, topic?: string) => void;

const ContexteToast = createContext<Annoncer | null>(null);

// Five seconds, eight with « Annuler », waiting under the mouse or the focus; it
// never takes the focus itself. What it undoes can always be undone elsewhere.
const DUREE = 5000;
const DUREE_ANNULER = 8000;

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<Toast[]>([]);
  const suivant = useRef(1);
  const annoncer = useCallback<Annoncer>((message, annuler, topic) => {
    const id = suivant.current++;
    // Trois au plus ; on n'évince jamais un toast qui porte « Annuler » (2.2.1).
    setToasts((t) => {
      const suite = [...t.filter((x) => !topic || x.topic !== topic), { id, message, annuler, topic }];
      while (suite.length > 3) {
        const i = suite.findIndex((x) => !x.annuler && x.id !== id);
        if (i < 0) break;
        suite.splice(i, 1);
      }
      return suite;
    });
  }, []);
  const retirer = useCallback((id: number) => setToasts((t) => t.filter((x) => x.id !== id)), []);
  return (
    <ContexteToast.Provider value={annoncer}>
      {children}
      {/* On a phone, above a floating « new » button. */}
      <div role="status" aria-live="polite" className="pointer-events-none fixed inset-x-0 bottom-38 z-50 flex flex-col items-center gap-2 px-4 md:bottom-24">
        {toasts.map((t) => (
          <ToastVisible key={t.id} toast={t} onFin={retirer} />
        ))}
      </div>
    </ContexteToast.Provider>
  );
}

// `onFin` est stable (useCallback) : ajouter un toast ne relance pas le minuteur des autres.
// `stays`: for a page that shows it without announcing anything.
export function ToastVisible({ toast, onFin, stays = false }: { toast: Toast; onFin: (id: number) => void; stays?: boolean }) {
  const fin = () => onFin(toast.id);
  const [pause, setPause] = useState(false);
  useEffect(() => {
    if (pause || stays) return;
    const t = window.setTimeout(() => onFin(toast.id), toast.annuler ? DUREE_ANNULER : DUREE);
    return () => window.clearTimeout(t);
  }, [pause, stays, onFin, toast.id, toast.annuler]);
  return (
    <div
      // A finger never leaves: only a mouse holds it.
      onPointerEnter={(e) => e.pointerType === "mouse" && setPause(true)}
      onPointerLeave={() => setPause(false)}
      onFocus={() => setPause(true)}
      onBlur={() => setPause(false)}
      className="sur-encre pointer-events-auto inline-flex items-center gap-3.5 rounded-menu bg-encre px-4 py-3 text-bouton text-white shadow-toast"
    >
      <span>{toast.message}</span>
      {toast.annuler && (
        <button
          type="button"
          onClick={() => {
            toast.annuler?.();
            fin();
          }}
          className="min-h-6 font-black text-bourgeon focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          Annuler
        </button>
      )}
      {toast.annuler && (
        <button
          type="button"
          onClick={fin}
          aria-label="Fermer le message"
          className="inline-flex h-6 w-6 items-center justify-center rounded-full text-texte-sur-encre hover:text-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          <span aria-hidden="true">×</span>
        </button>
      )}
    </div>
  );
}

export function useToast(): Annoncer {
  const annoncer = useContext(ContexteToast);
  if (!annoncer) throw new Error("useToast doit vivre sous <ToastProvider>.");
  return annoncer;
}

const POUSSE = (
  <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    <path d="M11 20A7 7 0 0 1 9.8 6.1C15.5 5 17 4.5 19 2c1 2 2 4.2 2 8 0 5.5-4.8 10-10 10z" />
    <path d="M2 21c0-3 1.9-5.4 5.1-6" />
  </svg>
);

// Ton « Viens, on te montre » : un titre, une phrase qui invite, l'action principale.
export function EmptyState({ titre, phrase, action, icone = POUSSE }: { titre: string; phrase: ReactNode; action?: { libelle: string; onClick: () => void }; icone?: ReactNode }) {
  return (
    <div className="rounded-vide bg-fond-vide p-[22px] text-center">
      <span className="inline-flex h-[46px] w-[46px] items-center justify-center rounded-full bg-tuile-lavande text-prune">{icone}</span>
      <p className="mb-1 mt-2.5 font-black text-encre">{titre}</p>
      <p className="m-0 mb-3 text-secondaire text-texte-discret">{phrase}</p>
      {action && (
        <button type="button" onClick={action.onClick} className={classesBouton("primary")}>
          <ContenuBouton variante="primary">{action.libelle}</ContenuBouton>
        </button>
      )}
    </div>
  );
}

// Des barres pâles pendant un chargement. `label` dit quoi (« Chargement des
// carnets ») ; la région vivante est montée vide puis remplie, sinon les
// lecteurs d'écran ne l'annoncent pas. La zone porte `aria-busy`.
export function Skeleton({ lignes = 3, label }: { lignes?: number; label: string }) {
  const largeurs = ["60%", "100%", "80%", "90%", "70%"];
  const [annonce, setAnnonce] = useState("");
  useEffect(() => {
    const t = window.setTimeout(() => setAnnonce(label), 50);
    return () => window.clearTimeout(t);
  }, [label]);
  return (
    <>
      <span role="status" aria-live="polite" className="sr-only">{annonce}</span>
      <div aria-busy="true" className="flex flex-col gap-[9px]">
      {Array.from({ length: lignes }, (_, i) => (
        <i
          key={i}
          aria-hidden="true"
          className="block h-3 rounded-ligne bg-[linear-gradient(90deg,var(--color-squelette),var(--color-squelette-clair),var(--color-squelette))]"
          style={{ width: largeurs[i % largeurs.length] }}
        />
      ))}
    </div>
    </>
  );
}
