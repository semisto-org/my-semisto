import { createContext, useCallback, useContext, useEffect, useRef, useState, type ReactNode } from "react";
import { classesBouton, ContenuBouton } from "./Button";

// Retours et états (DESIGN.md, « Feedback ») : chaque geste a une réponse
// visible, chaque liste un état vide qui invite à agir, chaque chargement un squelette.

type Toast = { id: number; message: string; annuler?: () => void };
type Annoncer = (message: string, annuler?: () => void) => void;

const ContexteToast = createContext<Annoncer | null>(null);

// Sans action : 5 s, en pause sous la souris ou le focus. Avec « Annuler » : il
// reste jusqu'à ce qu'on le ferme (WCAG 2.2.1), sans jamais prendre le focus.
const DUREE = 5000;

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<Toast[]>([]);
  const suivant = useRef(1);
  const annoncer = useCallback<Annoncer>((message, annuler) => {
    const id = suivant.current++;
    setToasts((t) => [...t.slice(-2), { id, message, annuler }]);
  }, []);
  const retirer = useCallback((id: number) => setToasts((t) => t.filter((x) => x.id !== id)), []);
  return (
    <ContexteToast.Provider value={annoncer}>
      {children}
      <div role="status" aria-live="polite" className="pointer-events-none fixed inset-x-0 bottom-24 z-50 flex flex-col items-center gap-2 px-4">
        {toasts.map((t) => (
          <ToastVisible key={t.id} toast={t} onFin={() => retirer(t.id)} />
        ))}
      </div>
    </ContexteToast.Provider>
  );
}

function ToastVisible({ toast, onFin }: { toast: Toast; onFin: () => void }) {
  const [pause, setPause] = useState(false);
  useEffect(() => {
    if (pause || toast.annuler) return;
    const t = window.setTimeout(onFin, DUREE);
    return () => window.clearTimeout(t);
  }, [pause, onFin, toast.annuler]);
  return (
    <div
      onMouseEnter={() => setPause(true)}
      onMouseLeave={() => setPause(false)}
      onFocus={() => setPause(true)}
      onBlur={() => setPause(false)}
      className="pointer-events-auto inline-flex items-center gap-3.5 rounded-menu bg-encre px-4 py-3 text-[13.5px] text-white shadow-toast"
    >
      <span>{toast.message}</span>
      {toast.annuler && (
        <button
          type="button"
          onClick={() => {
            toast.annuler?.();
            onFin();
          }}
          className="min-h-6 font-black text-bourgeon focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-bourgeon"
        >
          Annuler
        </button>
      )}
      {toast.annuler && (
        <button
          type="button"
          onClick={onFin}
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
      <span className="inline-flex h-[46px] w-[46px] items-center justify-center rounded-full bg-tuile-lavande text-brand-600">{icone}</span>
      <p className="mb-1 mt-2.5 font-black text-encre">{titre}</p>
      <p className="m-0 mb-3 text-[13px] text-texte-discret">{phrase}</p>
      {action && (
        <button type="button" onClick={action.onClick} className={classesBouton("primary")}>
          <ContenuBouton variante="primary">{action.libelle}</ContenuBouton>
        </button>
      )}
    </div>
  );
}

// Des barres pâles pendant un chargement ; le lecteur d'écran entend `label`.
export function Skeleton({ lignes = 3, label = "Chargement…" }: { lignes?: number; label?: string }) {
  const largeurs = ["60%", "100%", "80%", "90%", "70%"];
  return (
    <div role="status" aria-live="polite" className="flex flex-col gap-[9px]">
      <span className="sr-only">{label}</span>
      {Array.from({ length: lignes }, (_, i) => (
        <i
          key={i}
          aria-hidden="true"
          className="block h-3 rounded-[9px] bg-[linear-gradient(90deg,#efedf5,#f7f6fa,#efedf5)]"
          style={{ width: largeurs[i % largeurs.length] }}
        />
      ))}
    </div>
  );
}
