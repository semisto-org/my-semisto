// La puce d'un pôle : teinte + texte du trio, la même dans toute l'app.
export const POLES = {
  design: "Design Labs",
  academy: "Academy",
  nursery: "Nursery",
  heroes: "Food Forest Heroes",
  asso: "Vie associative",
} as const;

export type Pole = keyof typeof POLES;

// Canonical keys of Pole::CANONICAL_KEYS (app/models/pole.rb) mapped to their colour trio; any other pole
// (Transversal, a hub's own) takes the association trio.
const TRIO_BY_KEY: Record<string, Pole> = { design_lab: "design", academy: "academy", nursery: "nursery", in_situ: "heroes" };
export function poleFromKey(key: string | null | undefined): Pole {
  return (key && TRIO_BY_KEY[key]) || "asso";
}

export function PoleChip({ pole, label }: { pole: Pole; label?: string }) {
  return (
    <span
      className="inline-flex items-center whitespace-nowrap rounded-full px-2.5 py-1 text-xs font-bold"
      style={{
        background: `var(--color-pole-${pole}-teinte)`,
        color: `var(--color-pole-${pole}-texte)`,
      }}
    >
      {label ?? POLES[pole]}
    </span>
  );
}
