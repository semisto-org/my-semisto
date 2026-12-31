import type { ScheduleDelay } from "../../api/academySession";

// Le suivi d'un échéancier en retard, dit en une phrase par la ligne d'inscription
// et par l'accueil Academy : depuis quand, combien de relances, la prochaine.
// La règle (J+3 puis chaque semaine) vit au serveur, `Academio::InstallmentFollowUp`.

const day = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export const from = (r: ScheduleDelay) => (r.jours <= 1 ? "en retard depuis hier" : `en retard depuis ${r.jours} jours`);

export function followUps(r: ScheduleDelay): string {
  const done =
    r.follow_ups === 0
      ? "pas encore relancé·e"
      : `relancé·e ${r.follow_ups === 1 ? "1 fois" : `${r.follow_ups} fois`}${r.last_follow_up ? `, dernière le ${day(r.last_follow_up)}` : ""}`;
  if (r.reminder_off) return `${done} · relances automatiques coupées`;
  return r.next_follow_up ? `${done} · prochaine relance le ${day(r.next_follow_up)}` : done;
}
