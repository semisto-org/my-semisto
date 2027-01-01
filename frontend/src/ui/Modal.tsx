import { useEffect, useLayoutEffect, useRef, type ReactNode } from "react";

// La modale (DESIGN.md, « Modale ») : la sœur centrée du Tiroir. Un `<dialog>`
// modal, posé au milieu de l'écran sur grand écran (760 px au plus), et qui
// monte du bas en prenant tout l'écran sur téléphone. Il garde le focus en lui,
// se ferme par Échap, par un clic sur le voile ou par le bouton de l'en-tête,
// et rend le focus à ce qui l'avait ouvert. Son contenu peut changer sans qu'il
// se referme (une liste, puis une de ses tâches) : seul `onClose` le ferme.
// Né pour la section « Tâches » du collectif (une carte par liste, la liste et
// ses tâches en modale).

export function Modal({
  titleId,
  onClose,
  bar: bar,
  wide = false,
  flush = false,
  children,
}: {
  titleId?: string;
  onClose: () => void;
  // La barre du haut (retour, navigation, fermer), collée en haut quand on défile.
  bar?: ReactNode;
  // Une modale qui pose plusieurs colonnes côte à côte (la clôture d'une réunion) : 1000 px au plus.
  wide?: boolean;
  // Le contenu va jusqu'aux bords et pose ses propres marges (un mini-projet, ses deux colonnes).
  flush?: boolean;
  children: ReactNode;
}) {
  const ref = useRef<HTMLDialogElement>(null);
  const opener = useRef<Element | null>(null);
  const close = useRef(onClose);
  close.current = onClose;

  useLayoutEffect(() => {
    opener.current = document.activeElement;
    const d = ref.current;
    if (!d) return;
    if (typeof d.showModal === "function") {
      if (!d.open) d.showModal();
    } else {
      d.setAttribute("open", "");
    }
    // `showModal` donne le focus au premier lien de la barre ; la modale le
    // reprend, et le contenu le pose sur son titre une fois chargé.
    d.focus();
    // Sous la modale, la page ne défile plus.
    const before = document.documentElement.style.overflow;
    document.documentElement.style.overflow = "hidden";
    return () => {
      document.documentElement.style.overflow = before;
      if (d.open && typeof d.close === "function") d.close();
      const back = opener.current;
      requestAnimationFrame(() => {
        const active = document.activeElement;
        if (active instanceof HTMLElement && active.isConnected && active.closest("dialog[open]")) return;
        if (back instanceof HTMLElement && back.isConnected && back !== document.body) back.focus();
        else document.querySelector<HTMLElement>("main h1")?.focus();
      });
    };
  }, []);

  useEffect(() => {
    const d = ref.current;
    if (!d) return;
    const cancel = (e: Event) => {
      e.preventDefault();
      close.current();
    };
    d.addEventListener("cancel", cancel);
    return () => d.removeEventListener("cancel", cancel);
  }, []);

  return (
    <dialog
      ref={ref}
      aria-labelledby={titleId}
      tabIndex={-1}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          close.current();
        }
      }}
      onClick={(e) => {
        if (e.target === ref.current) close.current();
      }}
      className={`m-0 mt-auto h-[calc(100dvh-24px)] max-h-none w-full max-w-none overflow-y-auto overscroll-contain rounded-t-carte bg-surface p-0 shadow-modal backdrop:bg-encre/40 focus:outline-none sm:m-auto sm:h-fit sm:max-h-[calc(100dvh-80px)] sm:rounded-carte ${wide ? "sm:max-w-[1000px]" : "sm:max-w-[760px]"}`}
    >
      {bar && <div className="sticky top-0 z-10 border-b border-encre/8 bg-surface/95 backdrop-blur-sm">{bar}</div>}
      {/* Dans la modale, les cartes d'une page (`carte-page`) s'aplatissent : la modale est déjà la carte. */}
      <div className={flush ? "" : "px-4 pt-4 sm:px-7 sm:pt-5 [&_.carte-page]:rounded-none [&_.carte-page]:border-0 [&_.carte-page]:bg-transparent [&_.carte-page]:p-0 [&_.carte-page]:shadow-none sm:[&_.carte-page]:p-0 [&_h1]:text-[length:clamp(1.375rem,3.6vw,1.625rem)]!"}>
        {children}
      </div>
    </dialog>
  );
}
