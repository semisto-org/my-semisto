import type { ReactNode } from "react";

// #747 : le bloc « Facturé vs bénévole » (shared/_timesheet_ratio en v1), écrit
// une fois pour les écrans v2 qui le portent. La part d'abord, puis les trois
// volumes qui s'additionnent au total, puis la valorisation s'il y a des taux.
// Une période sans heure le dit (et non « 0 % »).

export type Ratio = {
  share: number | null;
  total_hours: number;
  within_package_hours: number;
  beyond_package_hours: number;
  volunteer_hours: number;
  billable_hours: number;
  value_cents: number | null;
  valued_hours: number | null;
};

const espaces = (t: string) => t.replace(/[  ]/g, " ");
export const heures = (h: number) => `${espaces(h.toLocaleString("fr-BE", { maximumFractionDigits: 2 }))} h`;
export const euros = (cents: number) =>
  `${espaces((cents / 100).toLocaleString("fr-BE", { minimumFractionDigits: 2, maximumFractionDigits: 2 }))} €`;

// `niveau` : le titre du bloc, h2 sur une page (« Mes heures »), h3 sous une
// section déjà titrée (le profil de « Compte et réglages »).
export function RatioHeures({
  r,
  titre,
  intro,
  pied,
  testId,
  niveau = 2,
}: {
  r: Ratio;
  titre: string;
  intro?: ReactNode;
  pied?: ReactNode;
  testId?: string;
  niveau?: 2 | 3;
}) {
  const Titre = niveau === 3 ? "h3" : "h2";
  const volumes: [string, number, string][] = [
    ["Facturable · dans le forfait", r.within_package_hours, "text-brand-700"],
    ["Hors forfait", r.beyond_package_hours, "text-brand-700"],
    ["Bénévole", r.volunteer_hours, "text-loam-700"],
  ];
  return (
    <section
      aria-label={titre}
      className="flex min-w-0 flex-col gap-4 rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] sm:p-6"
      data-testid={testId}
    >
      <div className="flex flex-col gap-1">
        <Titre className="m-0 text-lg font-black text-loam-900">{titre}</Titre>
        {intro && <p className="m-0 text-sm text-loam-600">{intro}</p>}
      </div>
      {r.share === null ? (
        <p className="m-0 text-loam-600" data-testid="ratio-vide">
          Aucune heure sur cette période.
        </p>
      ) : (
        <>
          <p className="m-0 flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <span className="text-3xl font-black text-brand-700" data-testid="ratio-part">
              {r.share} % facturé
            </span>
            <span className="text-sm text-loam-600">sur {heures(r.total_hours)}</span>
          </p>
          {/* La barre redit la part : décorative, le texte au-dessus la porte. */}
          <div className="flex h-2.5 overflow-hidden rounded-full bg-loam-900/10" aria-hidden="true">
            <span className="block bg-brand-600" style={{ width: `${r.share}%` }} />
            <span className="block bg-humus-300" style={{ width: `${100 - r.share}%` }} />
          </div>
          <dl className="m-0 grid gap-3 sm:grid-cols-3">
            {volumes.map(([libelle, h, teinte]) => (
              <div key={libelle} className="min-w-0">
                <dt className="text-sm text-loam-600">{libelle}</dt>
                <dd className={`m-0 text-lg font-bold ${teinte}`}>{heures(h)}</dd>
              </div>
            ))}
          </dl>
          {r.value_cents !== null && (
            <p className="m-0 flex flex-col border-t border-loam-900/10 pt-3">
              <span className="text-lg font-bold text-loam-900" data-testid="ratio-valeur">
                {euros(r.value_cents)}
              </span>
              <span className="text-sm text-loam-600">
                {r.valued_hours === r.billable_hours ? "Valorisation des heures facturables" : `Valorisation de ${heures(r.valued_hours ?? 0)} tarifées`}
              </span>
            </p>
          )}
        </>
      )}
      {pied}
    </section>
  );
}
