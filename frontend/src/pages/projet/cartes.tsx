import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import type { Colonne, Personne } from "../../api/projectCardTable";
import { Avatar } from "../../ui/Avatar";

// Les pièces communes aux trois écrans du tableau de cartes (le tableau, une
// colonne, une carte) : les teintes de colonne, les dates, les refus du
// serveur et les avatars d'une carte.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const bouton = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const principal = `${bouton} bg-encre text-white aria-disabled:opacity-60`;
export const secondaire = `${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`;
export const discret = `inline-flex min-h-11 items-center px-2 text-sm text-encre-douce underline ${focus}`;
export const champ = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
export const etiquette = "text-sm font-bold text-encre";

// Les teintes de la palette de colonne, comme la v1 (ApplicationHelper#COLUMN_HEX).
const TEINTES: Record<string, string> = {
  gray: "#9b9384",
  red: "#b0453c",
  orange: "#c17a3a",
  amber: "#c2992f",
  green: "#5a8f57",
  teal: "#4f8a7e",
  blue: "#4f6f93",
  indigo: "#6a6592",
  purple: "#8a6a93",
  pink: "#b56b86",
};
export const NOMS_DE_COULEUR: Record<string, string> = {
  gray: "Gris",
  red: "Rouge",
  orange: "Orange",
  amber: "Ambre",
  green: "Vert",
  teal: "Sarcelle",
  blue: "Bleu",
  indigo: "Indigo",
  purple: "Violet",
  pink: "Rose",
};
export const teinte = (couleur: string | null) => (couleur ? TEINTES[couleur] : undefined);

// Triage reste nu ; Pas maintenant est gris, Terminé vert, une colonne de
// travail prend sa couleur ou un gris neutre (v1 `card_column_accent`).
export function accent(c: Pick<Colonne, "kind" | "color">): string | null {
  if (c.kind === "triage") return null;
  if (c.kind === "not_now") return "#9b9384";
  if (c.kind === "done") return "#5a8f57";
  return teinte(c.color) ?? "#9b9384";
}

// Un liseré de 4 px, puis le fond légèrement teinté.
export function surface(c: Pick<Colonne, "kind" | "color">, direction?: string): React.CSSProperties | undefined {
  const a = accent(c);
  if (!a) return undefined;
  const fond = `color-mix(in srgb, ${a} 7%, white)`;
  const arrets = [a, `${a} 4px`, `${fond} 4px`, fond];
  return { backgroundImage: `linear-gradient(${[direction, ...arrets].filter(Boolean).join(", ")})` };
}

export const sansAccents = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// « 20/12 » : l'échéance d'une carte sur le tableau, comme la v1.
export const echeanceCourte = (iso: string) => {
  const [, m, j] = iso.split("-");
  return `${j}/${m}`;
};

export const echeanceLongue = (iso: string) => {
  const [a, m, j] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(Date.UTC(a!, m! - 1, j)));
};

export const enRetard = (iso: string, aujourdhui: string) => iso < aujourdhui;

export const nomsDe = (personnes: Personne[]) => personnes.map((p) => p.name).join(", ");

// Les assignés d'une carte : trois avatars, puis « +2 ». Le nom de chacun est dit.
export function Assignes({ personnes, max = 3 }: { personnes: Personne[]; max?: number }) {
  if (personnes.length === 0) return null;
  return (
    <span className="inline-flex items-center">
      <span className="sr-only">Assignée à {nomsDe(personnes)}</span>
      <span aria-hidden="true" className="inline-flex -space-x-1">
        {personnes.slice(0, max).map((p, i) => (
          <Avatar key={p.id ?? i} name={p.name} size={22} />
        ))}
        {personnes.length > max && <span className="ml-2 self-center text-xs text-encre-douce">+{personnes.length - max}</span>}
      </span>
    </span>
  );
}

// Un refus que l'écran sait dire ; le reste reçoit la phrase du geste.
export function refus(e: unknown, defaut: string) {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "column_locked") return "Cette colonne ne peut pas être réglée ainsi.";
    if (e.code === "column_not_empty") return "Vide la colonne avant de la mettre à la corbeille.";
    if (e.code === "column_of_same_table_required") return "Cette carte ne peut pas aller dans cette colonne.";
    if (e.code === "invalid_signed_id" || e.code === "upload_incomplete") return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    if (e.status === 404) return "Cet élément n'existe plus, ou tu n'y as plus accès.";
  }
  return defaut;
}

// Le focus se pose APRÈS le rendu qui fait apparaître sa cible : jamais sur un
// nœud que le rechargement vient de remplacer (le focus tomberait sur BODY).
export function useFocusApres() {
  const [n, setN] = useState(0);
  const cible = useRef<() => HTMLElement | null | undefined>(() => null);
  useEffect(() => {
    if (!n) return;
    cible.current()?.focus();
    // Le rechargement du serveur peut arriver après ce rendu : le nœud focalisé
    // est alors remplacé et le focus tombe sur BODY. Un second passage, la cible
    // relue sur l'écran à jour, le rattrape.
    const t = window.setTimeout(() => {
      const a = document.activeElement;
      if (!a || a === document.body) cible.current()?.focus();
    }, 80);
    return () => window.clearTimeout(t);
  }, [n]);
  return (get: () => HTMLElement | null | undefined) => {
    cible.current = get;
    setN((x) => x + 1);
  };
}

// L'index d'insertion d'une carte lâchée à `y` parmi les cartes d'une zone.
export function indexDeDepot(zone: HTMLElement, y: number, exclure: number | null) {
  const cartes = Array.from(zone.querySelectorAll<HTMLElement>("[data-carte-id]")).filter((el) => Number(el.dataset.carteId) !== exclure);
  let i = 0;
  for (const el of cartes) {
    const r = el.getBoundingClientRect();
    if (y > r.top + r.height / 2) i += 1;
  }
  return i;
}
