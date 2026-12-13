import type { ButtonHTMLAttributes, ReactNode } from "react";

// Les boutons du guide de style (DESIGN.md, « Buttons »). Un seul `primary` par
// zone. Tous les boutons d'une ligne font 38 px ; dans la barre d'actions de
// l'en-tête de page (`enTete`), 29 px, la hauteur des boutons icône.

export type VarianteBouton = "primary" | "secondary" | "danger" | "create";

const FOCUS = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600";
const DESACTIVE = "disabled:cursor-not-allowed disabled:opacity-50 aria-disabled:cursor-not-allowed aria-disabled:opacity-50";

const BASE: Record<VarianteBouton, string> = {
  primary: "rounded-full bg-encre font-bold text-white hover:bg-encre-douce",
  secondary: "rounded-full border border-encre/15 bg-white font-bold text-encre hover:bg-canevas",
  danger: "rounded-full border-2 border-alerte bg-white font-black text-alerte hover:bg-tuile-rose",
  create: "rounded-lg bg-vert-action font-bold text-white hover:bg-vert-action-fort",
};

const TAILLE: Record<VarianteBouton, { ligne: string; enTete: string }> = {
  primary: { ligne: "h-[38px] gap-2.5 pl-4 pr-1 text-[13.5px]", enTete: "h-[29px] gap-2 pl-3 pr-[3px] text-[12.5px]" },
  secondary: { ligne: "h-[38px] gap-[7px] px-[13px] text-[13px]", enTete: "h-[29px] gap-1.5 px-[11px] text-[12.5px]" },
  danger: { ligne: "h-[38px] px-[13px] text-[13px]", enTete: "h-[29px] px-[11px] text-[12.5px]" },
  create: { ligne: "h-[38px] gap-1.5 px-3 text-[13px]", enTete: "h-[29px] gap-1.5 px-3 text-[13px]" },
};

// Les classes d'un bouton, pour un lien de React Router qui doit en avoir l'air.
export function classesBouton(variante: VarianteBouton = "secondary", enTete = false) {
  const taille = TAILLE[variante][enTete ? "enTete" : "ligne"];
  return `inline-flex shrink-0 items-center justify-center whitespace-nowrap no-underline transition-colors ${BASE[variante]} ${taille} ${FOCUS} ${DESACTIVE}`;
}

// La pastille bourgeon et sa flèche, à droite du bouton principal.
export function PastilleFleche({ enTete = false }: { enTete?: boolean }) {
  const cote = enTete ? 23 : 30;
  return (
    <span
      aria-hidden="true"
      className="inline-flex shrink-0 items-center justify-center rounded-full bg-bourgeon text-encre"
      style={{ width: cote, height: cote }}
    >
      <svg width={enTete ? 13 : 16} height={enTete ? 13 : 16} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round">
        <path d="M5 12h14M12 5l7 7-7 7" />
      </svg>
    </span>
  );
}

// Le contenu d'un bouton : icône facultative à gauche, « + » devant une
// création, pastille flèche derrière le principal.
export function ContenuBouton({ variante, enTete = false, icone, children }: { variante: VarianteBouton; enTete?: boolean; icone?: ReactNode; children: ReactNode }) {
  return (
    <>
      {variante === "create" && <span aria-hidden="true">+</span>}
      {icone && <span aria-hidden="true" className="inline-flex">{icone}</span>}
      <span>{children}</span>
      {variante === "primary" && <PastilleFleche enTete={enTete} />}
    </>
  );
}

type PropsBouton = ButtonHTMLAttributes<HTMLButtonElement> & {
  variant?: VarianteBouton;
  enTete?: boolean;
  icone?: ReactNode;
};

export function Button({ variant = "secondary", enTete = false, icone, className = "", children, type = "button", ...reste }: PropsBouton) {
  return (
    <button type={type} className={`${classesBouton(variant, enTete)} ${className}`} {...reste}>
      <ContenuBouton variante={variant} enTete={enTete} icone={icone}>
        {children}
      </ContenuBouton>
    </button>
  );
}

// Un bouton icône seule : 29 px (au-dessus des 24 px de WCAG 2.5.8 ; pas de marge
// invisible, qui chevaucherait le voisin), et toujours un nom, que l'infobulle affiche.
type PropsIcone = Omit<ButtonHTMLAttributes<HTMLButtonElement>, "aria-label" | "title"> & { label: string; children: ReactNode };

export function IconButton({ label, className = "", children, type = "button", ...reste }: PropsIcone) {
  return (
    <button
      type={type}
      aria-label={label}
      className={`group relative inline-flex h-[29px] w-[29px] shrink-0 items-center justify-center rounded-icone border border-[#1a1a1a]/20 bg-white text-brand-600 transition-colors hover:bg-canevas hover:text-encre-douce ${FOCUS} ${DESACTIVE} ${className}`}
      {...reste}
    >
      <span aria-hidden="true" className="inline-flex [&_svg]:h-[13px] [&_svg]:w-[13px]">{children}</span>
      <span
        aria-hidden="true"
        className="pointer-events-none absolute left-1/2 top-[calc(100%+8px)] z-50 hidden -translate-x-1/2 whitespace-nowrap rounded-md bg-[#1a1a1a] px-[9px] py-1.5 text-xs font-bold leading-tight text-white shadow-[0_4px_12px_rgba(26,26,26,.2)] group-hover:block group-focus-visible:block"
      >
        {label}
      </span>
    </button>
  );
}

// La barre d'actions de l'en-tête de page : tout y fait 29 px.
export function PageHeaderActions({ children }: { children: ReactNode }) {
  return <div className="flex flex-wrap items-center gap-2">{children}</div>;
}
