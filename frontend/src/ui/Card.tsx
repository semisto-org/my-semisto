import type { ReactNode } from "react";

// Cartes et tuiles (DESIGN.md, « Cards ») : la carte blanche porte une section,
// la tuile pastel un chiffre clé, la carte sombre le seul point fort de l'écran.

export function Card({ titre, compteur, children, className = "" }: { titre?: ReactNode; compteur?: ReactNode; children: ReactNode; className?: string }) {
  return (
    <section className={`rounded-carte bg-white px-[22px] py-5 shadow-carte-douce ${className}`}>
      {titre && (
        <h2 className="m-0 mb-3 flex items-center gap-2 text-[17px] font-black leading-tight text-encre">
          {titre}
          {compteur && <small className="ml-auto text-[12.5px] font-bold text-texte-discret">{compteur}</small>}
        </h2>
      )}
      {children}
    </section>
  );
}

// Les pastels dans l'ordre : lavande, blé, rose, pousse.
const TUILES = ["bg-tuile-lavande", "bg-tuile-ble", "bg-tuile-rose", "bg-tuile-pousse"] as const;

export function StatTile({ valeur, legende, rang = 1 }: { valeur: ReactNode; legende: ReactNode; rang?: 1 | 2 | 3 | 4 }) {
  return (
    <div className={`rounded-carte px-[18px] py-4 ${TUILES[rang - 1]}`}>
      <b className="block text-[30px] font-black leading-none tabular-nums text-encre">{valeur}</b>
      <span className="text-[12.5px] text-encre-douce">{legende}</span>
    </div>
  );
}

export function HighlightCard({ surtitre, valeur, legende }: { surtitre: ReactNode; valeur: ReactNode; legende?: ReactNode }) {
  return (
    <div className="rounded-carte bg-encre p-[18px] text-white">
      <span className="text-[12.5px] text-texte-sur-encre">{surtitre}</span>
      <b className="block text-[28px] font-black leading-[1.1] tabular-nums">{valeur}</b>
      {legende && <span className="text-[12.5px] text-texte-sur-encre">{legende}</span>}
    </div>
  );
}
