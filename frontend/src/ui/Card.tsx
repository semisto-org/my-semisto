import type { HTMLAttributes, ReactNode } from "react";

// Cartes et tuiles (DESIGN.md, « Cards ») : la carte blanche porte une section,
// la tuile pastel un chiffre clé, la carte sombre le seul point fort de l'écran.

// `niveau` suit la hiérarchie de l'écran (h2 sous le h1 de la page par défaut).
// Other attributes (id, aria-*, data-*) pass to the section; `as` makes it an article or a list item.
type CardProps = Omit<HTMLAttributes<HTMLElement>, "title"> & {
  titre?: ReactNode;
  compteur?: ReactNode;
  niveau?: 2 | 3 | 4;
  as?: "section" | "article" | "li";
  children: ReactNode;
};

export function Card({ titre, compteur, niveau = 2, as: Tag = "section", children, className = "", ...rest }: CardProps) {
  const Titre = `h${niveau}` as "h2" | "h3" | "h4";
  return (
    <Tag className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${className}`} {...rest}>
      {titre && (
        <Titre className="m-0 mb-3 flex items-center gap-2 text-h3-carte font-black leading-[1.2] text-encre">
          {titre}
          {compteur && <small className="ml-auto text-libelle font-bold text-texte-discret">{compteur}</small>}
        </Titre>
      )}
      {children}
    </Tag>
  );
}

// Les pastels dans l'ordre : lavande, blé, rose, pousse.
const TUILES = ["bg-tuile-lavande", "bg-tuile-ble", "bg-tuile-rose", "bg-tuile-pousse"] as const;

export function StatTile({ valeur, legende, rang = 1 }: { valeur: ReactNode; legende: ReactNode; rang?: 1 | 2 | 3 | 4 }) {
  return (
    <div className={`rounded-carte px-[18px] py-4 ${TUILES[rang - 1]}`}>
      <b className="block text-chiffre font-black leading-none tabular-nums text-encre">{valeur}</b>
      <span className="text-libelle text-encre-douce">{legende}</span>
    </div>
  );
}

// Fond encre : `sur-encre` passe l'anneau de focus de ce qu'elle contient au bourgeon.
export function HighlightCard({ surtitre, valeur, legende, children }: { surtitre: ReactNode; valeur: ReactNode; legende?: ReactNode; children?: ReactNode }) {
  return (
    <div className="sur-encre rounded-carte bg-encre p-[18px] text-white">
      <span className="text-libelle text-texte-sur-encre">{surtitre}</span>
      <b className="block text-chiffre-sombre font-black leading-[1.1] tabular-nums">{valeur}</b>
      {legende && <span className="text-libelle text-texte-sur-encre">{legende}</span>}
      {children}
    </div>
  );
}
