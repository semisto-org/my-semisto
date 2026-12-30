import { useEffect, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import type { Column, Person } from "../../api/projectCardTable";
import { Avatar } from "../../ui/Avatar";

// Les pièces communes aux trois écrans du tableau de cartes (le tableau, une
// colonne, une carte) : les teintes de colonne, les dates, les refus du
// serveur et les avatars d'une carte.

export const focus = "focus-visible:outline-2 focus-visible:outline-prune";
export const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focus}`;
export const main = `${button} bg-encre text-white aria-disabled:opacity-60`;
export const secondary = `${button} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`;
export const subtle = `inline-flex min-h-11 items-center px-2 text-sm text-encre-douce underline ${focus}`;
export const field = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
export const label = "text-sm font-bold text-encre";

// Les teintes de la palette de colonne, comme la v1 (ApplicationHelper#COLUMN_HEX).
const TINTS: Record<string, string> = {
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
export const COLOR_NAMES: Record<string, string> = {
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
export const tint = (color: string | null) => (color ? TINTS[color] : undefined);

// Triage reste nu ; Pas maintenant est gris, Terminé vert, une colonne de
// travail prend sa couleur ou un gris neutre (v1 `card_column_accent`).
export function accent(c: Pick<Column, "kind" | "color">): string | null {
  if (c.kind === "triage") return null;
  if (c.kind === "not_now") return "#9b9384";
  if (c.kind === "done") return "#5a8f57";
  return tint(c.color) ?? "#9b9384";
}

// Un liseré de 4 px, puis le fond légèrement teinté.
export function surface(c: Pick<Column, "kind" | "color">, direction?: string): React.CSSProperties | undefined {
  const a = accent(c);
  if (!a) return undefined;
  const background = `color-mix(in srgb, ${a} 7%, white)`;
  const stops = [a, `${a} 4px`, `${background} 4px`, background];
  return { backgroundImage: `linear-gradient(${[direction, ...stops].filter(Boolean).join(", ")})` };
}

export const withoutAccents = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

// « 20/12 » : l'échéance d'une carte sur le tableau, comme la v1.
export const shortDueDate = (iso: string) => {
  const [, m, j] = iso.split("-");
  return `${j}/${m}`;
};

export const longDueDate = (iso: string) => {
  const [a, m, j] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(Date.UTC(a!, m! - 1, j)));
};

export const overdue = (iso: string, today: string) => iso < today;

export const namesOf = (people: Person[]) => people.map((p) => p.name).join(", ");

// Les assignés d'une carte : trois avatars, puis « +2 ». Le nom de chacun est dit.
export function Assigned({ personnes: people, max = 3 }: { personnes: Person[]; max?: number }) {
  if (people.length === 0) return null;
  return (
    <span className="inline-flex items-center">
      <span className="sr-only">Assignée à {namesOf(people)}</span>
      <span aria-hidden="true" className="inline-flex -space-x-1">
        {people.slice(0, max).map((p, i) => (
          <Avatar key={p.id ?? i} name={p.name} size={22} />
        ))}
        {people.length > max && <span className="ml-2 self-center text-xs text-encre-douce">+{people.length - max}</span>}
      </span>
    </span>
  );
}

// Un refus que l'écran sait dire ; le reste reçoit la phrase du geste.
export function refusal(e: unknown, defaultValue: string) {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "column_locked") return "Cette colonne ne peut pas être réglée ainsi.";
    if (e.code === "column_not_empty") return "Vide la colonne avant de la mettre à la corbeille.";
    if (e.code === "column_of_same_table_required") return "Cette carte ne peut pas aller dans cette colonne.";
    if (e.code === "invalid_signed_id" || e.code === "upload_incomplete") return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
    if (e.status === 404) return "Cet élément n'existe plus, ou tu n'y as plus accès.";
  }
  return defaultValue;
}

// Le focus se pose APRÈS le rendu qui fait apparaître sa cible : jamais sur un
// nœud que le rechargement vient de remplacer (le focus tomberait sur BODY).
export function useFocusAfter() {
  const [n, setN] = useState(0);
  const target = useRef<() => HTMLElement | null | undefined>(() => null);
  useEffect(() => {
    if (!n) return;
    target.current()?.focus();
    // Le rechargement du serveur peut arriver après ce rendu : le nœud focalisé
    // est alors remplacé et le focus tombe sur BODY. Un second passage, la cible
    // relue sur l'écran à jour, le rattrape.
    const t = window.setTimeout(() => {
      const a = document.activeElement;
      if (!a || a === document.body) target.current()?.focus();
    }, 80);
    return () => window.clearTimeout(t);
  }, [n]);
  return (get: () => HTMLElement | null | undefined) => {
    target.current = get;
    setN((x) => x + 1);
  };
}

// L'index d'insertion d'une carte lâchée à `y` parmi les cartes d'une zone.
export function uploadIndex(zone: HTMLElement, y: number, exclude: number | null) {
  const cards = Array.from(zone.querySelectorAll<HTMLElement>("[data-card-id]")).filter((el) => Number(el.dataset.cardId) !== exclude);
  let i = 0;
  for (const el of cards) {
    const r = el.getBoundingClientRect();
    if (y > r.top + r.height / 2) i += 1;
  }
  return i;
}
