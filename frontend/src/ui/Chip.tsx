import type { ReactNode } from "react";

// Les pastilles disent un état ou une catégorie, jamais une action (DESIGN.md, « Chips »).

export type TonPastille = "neutral" | "success" | "warning" | "danger" | "info";

const TONS: Record<TonPastille, string> = {
  neutral: "bg-encre/7 text-encre-douce",
  success: "bg-tuile-pousse text-ton-succes",
  warning: "bg-tuile-ble text-ton-attention",
  danger: "bg-tuile-rose text-ton-erreur",
  info: "bg-tuile-lavande text-encre-douce",
};

export function Chip({ tone = "neutral", children, className = "" }: { tone?: TonPastille; children: ReactNode; className?: string }) {
  return <span className={`inline-flex items-center gap-[5px] rounded-full px-2.5 py-1 text-pastille font-bold ${TONS[tone]} ${className}`}>{children}</span>;
}

// Le compteur rouge posé sur une icône de navigation. `label` dit ce qu'il compte.
export function CountBadge({ count, label }: { count: number; label: string }) {
  if (count <= 0) return null;
  return (
    <span className="inline-flex h-[18px] min-w-[18px] items-center justify-center rounded-full bg-alerte px-[5px] text-compteur font-black text-white">
      <span aria-hidden="true">{count > 99 ? "99+" : count}</span>
      <span className="sr-only">{`${count} ${label}`}</span>
    </span>
  );
}

// « Quelque chose approche », sans chiffre. Le point seul ne se lit pas : `label` le dit.
// Sur fond clair, le miel seul ne fait que 1,8:1 : il y est cerclé d'encre.
export function Dot({ label, surFonce = false }: { label: string; surFonce?: boolean }) {
  return (
    <span className="inline-flex">
      <span
        aria-hidden="true"
        className={`inline-block h-[9px] w-[9px] rounded-full bg-point-miel ${surFonce ? "shadow-[0_0_0_2px_var(--color-surface)]" : "shadow-[0_0_0_1.5px_var(--color-encre)]"}`}
      />
      <span className="sr-only">{label}</span>
    </span>
  );
}
