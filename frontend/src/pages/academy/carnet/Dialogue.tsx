import { useEffect, useId, useRef, type KeyboardEvent, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { focus } from "../CadreAcademy";

// Une modale (v1 : `tn-modal`) : titre, contenu, Échap et un clic à côté la
// ferment, le focus y reste enfermé et part sur le premier champ (sinon le
// titre). À la fermeture, l'appelant rend le focus à ce qui l'a ouverte.
export function Dialogue({ titre, onFermer, children }: { titre: string; onFermer: () => void; children: ReactNode }) {
  const idTitre = useId();
  const boite = useRef<HTMLDivElement>(null);
  const entete = useRef<HTMLHeadingElement>(null);

  useEffect(() => {
    const champ = boite.current?.querySelector<HTMLElement>("input, textarea");
    (champ ?? entete.current)?.focus();
  }, []);

  const clavier = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === "Escape") {
      e.preventDefault();
      onFermer();
    } else if (e.key === "Tab" && boite.current) {
      const pris = [...boite.current.querySelectorAll<HTMLElement>('button, input, textarea, select, a[href], [tabindex]:not([tabindex="-1"])')];
      const premier = pris[0];
      const dernier = pris[pris.length - 1];
      const actif = document.activeElement as HTMLElement | null;
      // Le focus peut être hors de la liste (le titre, focusable par script
      // seulement) : Maj+Tab irait alors hors de la modale.
      const dehors = !actif || !pris.includes(actif);
      if (e.shiftKey && (dehors || actif === premier)) {
        e.preventDefault();
        dernier?.focus();
      } else if (!e.shiftKey && (dehors || actif === dernier)) {
        e.preventDefault();
        premier?.focus();
      }
    }
  };

  return createPortal(
    <div
      className="fixed inset-0 z-[60] flex items-center justify-center bg-loam-900/40 p-4"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onFermer();
      }}
    >
      <div
        ref={boite}
        role="dialog"
        aria-modal="true"
        aria-labelledby={idTitre}
        onKeyDown={clavier}
        className="flex max-h-[90dvh] w-full max-w-md flex-col gap-3 overflow-y-auto rounded-2xl bg-white p-5 shadow-2xl"
      >
        <h2 id={idTitre} ref={entete} tabIndex={-1} className={`m-0 text-xl font-black text-brand-800 [overflow-wrap:anywhere] focus:outline-none ${focus}`}>
          {titre}
        </h2>
        {children}
      </div>
    </div>,
    document.body,
  );
}
