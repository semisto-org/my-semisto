import type { ScheduleDelay } from "../../api/academySession";

// Le suivi d'un échéancier en retard, dit en une phrase par la ligne d'inscription
// et par l'accueil Academy : depuis quand, combien de relances, la prochaine.
// La règle (J+3 puis chaque semaine) vit au serveur, `Academio::InstallmentFollowUp`.

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export const from = (r: ScheduleDelay) => (r.jours <= 1 ? "en retard depuis hier" : `en retard depuis ${r.jours} jours`);

export function followUps(r: ScheduleDelay): string {
  const done =
    r.relances === 0
      ? "pas encore relancé·e"
      : `relancé·e ${r.relances === 1 ? "1 fois" : `${r.relances} fois`}${r.derniere_relance ? `, dernière le ${day(r.derniere_relance)}` : ""}`;
  if (r.relance_coupee) return `${done} · relances automatiques coupées`;
  return r.prochaine_relance ? `${done} · prochaine relance le ${day(r.prochaine_relance)}` : done;
}
