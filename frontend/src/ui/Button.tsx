import { createContext, useContext, useState, type ButtonHTMLAttributes, type ReactNode, type Ref } from "react";
import { CountBadge } from "./Chip";

// Les boutons du guide de style (DESIGN.md, « Buttons »). Un seul `primary` par
// zone. Tous les boutons d'une ligne font 38 px ; dans la barre d'actions de
// l'en-tête de page (`PageHeaderActions`), 29 px, la hauteur des boutons icône.

export type ButtonVariant = "primary" | "secondary" | "danger" | "create";

export const FOCUS = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const DISABLED = "disabled:cursor-not-allowed disabled:opacity-50 aria-disabled:cursor-not-allowed aria-disabled:opacity-50";

const BASE: Record<ButtonVariant, string> = {
  primary: "rounded-full bg-encre font-bold text-white hover:bg-encre-douce",
  secondary: "rounded-full border border-encre/15 bg-white font-bold text-encre hover:bg-canevas",
  danger: "rounded-full border-2 border-alerte bg-white font-black text-alerte hover:bg-canevas",
  create: "rounded-icone bg-vert-action font-bold text-white hover:bg-vert-action-fort",
};

const SIZE: Record<ButtonVariant, { ligne: string; enTete: string }> = {
  primary: { ligne: "h-[38px] gap-2.5 pl-4 pr-1 text-bouton", enTete: "h-[29px] gap-2 pl-3 pr-[3px] text-libelle" },
  secondary: { ligne: "h-[38px] gap-[7px] px-[13px] text-secondaire", enTete: "h-[29px] gap-1.5 px-[11px] text-libelle" },
  danger: { ligne: "h-[38px] gap-[7px] px-[13px] text-secondaire", enTete: "h-[29px] gap-1.5 px-[11px] text-libelle" },
  create: { ligne: "h-[38px] gap-1.5 px-3 text-secondaire", enTete: "h-[29px] gap-1.5 px-[11px] text-libelle" },
};

// Vrai sous `PageHeaderActions` : tout bouton qui y entre prend la taille d'en-tête.
const HeaderContext = createContext(false);
export const useHeader = () => useContext(HeaderContext);

// Les classes d'un bouton, pour un lien de React Router qui doit en avoir l'air.
export function classesButton(variant: ButtonVariant = "secondary", header = false) {
  const size = SIZE[variant][header ? "enTete" : "ligne"];
  return `inline-flex shrink-0 items-center justify-center whitespace-nowrap no-underline transition-colors ${BASE[variant]} ${size} ${FOCUS} ${DISABLED}`;
}

// La pastille bourgeon et sa flèche, à droite du bouton principal.
export function ArrowBadge({ enTete: header = false }: { enTete?: boolean }) {
  const side = header ? 23 : 30;
  return (
    <span
      aria-hidden="true"
      className="inline-flex shrink-0 items-center justify-center rounded-full bg-bourgeon text-encre"
      style={{ width: side, height: side }}
    >
      <svg width={header ? 13 : 16} height={header ? 13 : 16} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round">
        <path d="M5 12h14M12 5l7 7-7 7" />
      </svg>
    </span>
  );
}

// Le contenu d'un bouton : icône facultative à gauche, « + » devant une
// création, pastille flèche derrière le principal.
export function ButtonContent({ variant, enTete: header = false, icon, children }: { variant: ButtonVariant; enTete?: boolean; icon?: ReactNode; children: ReactNode }) {
  return (
    <>
      {variant === "create" && <span aria-hidden="true">+</span>}
      {icon && <span aria-hidden="true" className="inline-flex">{icon}</span>}
      <span>{children}</span>
      {variant === "primary" && <ArrowBadge enTete={header} />}
    </>
  );
}

type ButtonProps = ButtonHTMLAttributes<HTMLButtonElement> & {
  ref?: Ref<HTMLButtonElement>;
  variant?: ButtonVariant;
  enTete?: boolean;
  icon?: ReactNode;
};

export function Button({ variant = "secondary", enTete: header, icon, className = "", children, type = "button", ...remainder }: ButtonProps) {
  const inHeader = useHeader();
  const small = header ?? inHeader;
  return (
    <button type={type} className={`${classesButton(variant, small)} ${className}`} {...remainder}>
      <ButtonContent variant={variant} enTete={small} icon={icon}>
        {children}
      </ButtonContent>
    </button>
  );
}

// Un bouton icône seule : 29 px (au-dessus des 24 px de WCAG 2.5.8 ; pas de marge
// invisible, qui chevaucherait le voisin), et toujours un nom, que l'infobulle
// affiche. L'infobulle reste tant qu'on la survole et se ferme par Échap (1.4.13).
// `compteur` pose un CountBadge et entre dans le nom lu.
type IconProps = Omit<ButtonHTMLAttributes<HTMLButtonElement>, "aria-label" | "title"> & {
  label: string;
  compteur?: { nombre: number; libelle: string };
  children: ReactNode;
};

export function IconButton({ label, compteur: counter, className = "", children, type = "button", onKeyDown, onBlur, onMouseLeave, ...remainder }: IconProps) {
  const [hidden, setHidden] = useState(false);
  const name = counter && counter.nombre > 0 ? `${label}, ${counter.nombre} ${counter.libelle}` : label;
  return (
    <button
      type={type}
      aria-label={name}
      onKeyDown={(e) => {
        if (e.key === "Escape") setHidden(true);
        onKeyDown?.(e);
      }}
      onBlur={(e) => {
        setHidden(false);
        onBlur?.(e);
      }}
      onMouseLeave={(e) => {
        setHidden(false);
        onMouseLeave?.(e);
      }}
      className={`group relative inline-flex h-[29px] w-[29px] shrink-0 items-center justify-center rounded-icone border border-encre/20 bg-white text-prune transition-colors hover:bg-canevas hover:text-encre-douce ${FOCUS} ${DISABLED} ${className}`}
      {...remainder}
    >
      <span aria-hidden="true" className="inline-flex [&_svg]:h-[13px] [&_svg]:w-[13px]">{children}</span>
      {counter && counter.nombre > 0 && (
        <span aria-hidden="true" className="absolute -right-1.5 -top-1.5">
          <CountBadge count={counter.nombre} label={counter.libelle} />
        </span>
      )}
      {/* Le pont transparent (pt-2) garde l'infobulle ouverte quand la souris y descend. */}
      <span
        aria-hidden="true"
        className={`absolute left-1/2 top-full z-50 -translate-x-1/2 pt-2 ${hidden ? "hidden" : "hidden group-hover:block group-focus-visible:block"}`}
      >
        <span className="block whitespace-nowrap rounded-md bg-encre px-[9px] py-1.5 text-pastille font-bold leading-tight text-white shadow-infobulle">{label}</span>
      </span>
    </button>
  );
}

// La barre d'actions de l'en-tête de page : tout bouton qui y entre fait 29 px.
export function PageHeaderActions({ children }: { children: ReactNode }) {
  return (
    <HeaderContext.Provider value={true}>
      <div data-help="page-actions" className="flex flex-wrap items-center gap-2">{children}</div>
    </HeaderContext.Provider>
  );
}
