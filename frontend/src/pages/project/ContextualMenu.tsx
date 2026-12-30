import { useEffect, useRef, type KeyboardEvent, type ReactNode, type RefObject } from "react";

// Un menu contextuel au clavier (motif « menu » de l'ARIA APG) : le déclencheur
// est rendu par l'appelant (bouton ···, poignée d'une tâche) ; ici, la boîte qui
// s'ouvre dessous, le focus sur le premier article, les flèches, Échap et Tab
// qui referment, le clic dehors aussi.

export const contextualMenuItem =
  "flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:cursor-not-allowed aria-disabled:opacity-40 aria-disabled:hover:bg-transparent";

export function ContextualMenu({
  id,
  ouvert: open,
  libelle: label,
  triggerRef,
  onClose,
  hasLeft = false,
  children,
}: {
  id: string;
  ouvert: boolean;
  libelle: string;
  triggerRef: RefObject<HTMLElement | null>;
  // `renderFocus` : faux quand un article ouvre autre chose qui prend le focus.
  onClose: (renderFocus: boolean) => void;
  // Ancré à gauche du déclencheur (la poignée d'une tâche) plutôt qu'à droite (···).
  hasLeft?: boolean;
  children: ReactNode;
}) {
  const menu = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!menu.current?.contains(target) && !triggerRef.current?.contains(target)) onClose(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open, triggerRef, onClose]);

  useEffect(() => {
    if (!open) return;
    menu.current?.querySelector<HTMLElement>('[role="menuitem"]:not([aria-disabled="true"])')?.focus();
  }, [open]);

  if (!open) return null;

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      onClose(true);
    }
  };

  return (
    <div
      ref={menu}
      id={id}
      role="menu"
      aria-label={label}
      onKeyDown={onKey}
      className={`absolute top-full z-30 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg ${hasLeft ? "left-0" : "right-0"}`}
    >
      {children}
    </div>
  );
}
