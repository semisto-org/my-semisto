// La puce d'un pôle : teinte + texte du trio, la même dans toute l'app.
export const POLES = {
  design: "Design Labs",
  academy: "Academy",
  nursery: "Nursery",
  heroes: "Food Forest Heroes",
  asso: "Vie associative",
} as const;

export type Pole = keyof typeof POLES;

export function PoleChip({ pole }: { pole: Pole }) {
  return (
    <span
      className="inline-flex items-center rounded-md px-2 py-0.5 text-xs font-bold"
      style={{
        background: `var(--color-pole-${pole}-teinte)`,
        color: `var(--color-pole-${pole}-texte)`,
      }}
    >
      {POLES[pole]}
    </span>
  );
}
