import { useEffect, useRef, type KeyboardEvent, type ReactNode, type RefObject } from "react";

// Un menu contextuel au clavier (motif « menu » de l'ARIA APG) : le déclencheur
// est rendu par l'appelant (bouton ···, poignée d'une tâche) ; ici, la boîte qui
// s'ouvre dessous, le focus sur le premier article, les flèches, Échap et Tab
// qui referment, le clic dehors aussi.

export const itemMenuContextuel =
  "flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:cursor-not-allowed aria-disabled:opacity-40 aria-disabled:hover:bg-transparent";

export function MenuContextuel({
  id,
  ouvert,
  libelle,
  declencheurRef,
  onFermer,
  aGauche = false,
  children,
}: {
  id: string;
  ouvert: boolean;
  libelle: string;
  declencheurRef: RefObject<HTMLElement | null>;
  // `rendreLeFocus` : faux quand un article ouvre autre chose qui prend le focus.
  onFermer: (rendreLeFocus: boolean) => void;
  // Ancré à gauche du déclencheur (la poignée d'une tâche) plutôt qu'à droite (···).
  aGauche?: boolean;
  children: ReactNode;
}) {
  const menu = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      const cible = e.target as Node;
      if (!menu.current?.contains(cible) && !declencheurRef.current?.contains(cible)) onFermer(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert, declencheurRef, onFermer]);

  useEffect(() => {
    if (!ouvert) return;
    menu.current?.querySelector<HTMLElement>('[role="menuitem"]:not([aria-disabled="true"])')?.focus();
  }, [ouvert]);

  if (!ouvert) return null;

  const surTouche = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];
    const i = l.indexOf(document.activeElement as HTMLElement);
    const aller = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") aller(i + 1);
    else if (e.key === "ArrowUp") aller(i - 1);
    else if (e.key === "Home") aller(0);
    else if (e.key === "End") aller(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      onFermer(true);
    }
  };

  return (
    <div
      ref={menu}
      id={id}
      role="menu"
      aria-label={libelle}
      onKeyDown={surTouche}
      className={`absolute top-full z-30 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${aGauche ? "left-0" : "right-0"}`}
    >
      {children}
    </div>
  );
}
