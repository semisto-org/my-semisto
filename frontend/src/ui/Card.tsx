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

export function Card({ titre: title, compteur: counter, niveau: level = 2, as: Tag = "section", children, className = "", ...rest }: CardProps) {
  const Title = `h${level}` as "h2" | "h3" | "h4";
  return (
    <Tag className={`rounded-carte bg-white px-carte-x py-carte-y shadow-carte-douce ${className}`} {...rest}>
      {title && (
        <Title className="m-0 mb-3 flex items-center gap-2 text-h3-carte font-black leading-[1.2] text-encre">
          {title}
          {counter && <small className="ml-auto text-libelle font-bold text-texte-discret">{counter}</small>}
        </Title>
      )}
      {children}
    </Tag>
  );
}

// Les pastels dans l'ordre : lavande, blé, rose, pousse.
const TILES = ["bg-tuile-lavande", "bg-tuile-ble", "bg-tuile-rose", "bg-tuile-pousse"] as const;

export function StatTile({ valeur: value, legende: caption, rang: rank = 1 }: { valeur: ReactNode; legende: ReactNode; rang?: 1 | 2 | 3 | 4 }) {
  return (
    <div className={`rounded-carte px-[18px] py-4 ${TILES[rank - 1]}`}>
      <b className="block text-chiffre font-black leading-none tabular-nums text-encre">{value}</b>
      <span className="text-libelle text-encre-douce">{caption}</span>
    </div>
  );
}

// Fond encre : `sur-encre` passe l'anneau de focus de ce qu'elle contient au bourgeon.
export function HighlightCard({ eyebrow, valeur: value, legende: caption, children }: { eyebrow: ReactNode; valeur: ReactNode; legende?: ReactNode; children?: ReactNode }) {
  return (
    <div className="sur-encre rounded-carte bg-encre p-[18px] text-white">
      <span className="text-libelle text-texte-sur-encre">{eyebrow}</span>
      <b className="block text-chiffre-sombre font-black leading-[1.1] tabular-nums">{value}</b>
      {caption && <span className="text-libelle text-texte-sur-encre">{caption}</span>}
      {children}
    </div>
  );
}
