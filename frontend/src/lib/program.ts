// How a programme says its days and hours, for the team and for participants.

// « 8h30 », « 17h ».
export function shortHour(time: string): string {
  const [h, m] = time.split(":");
  return `${Number(h)}h${m === "00" ? "" : m}`;
}

export function timeSpan(starts: string | null, ends: string | null): string {
  if (!starts) return "Toute la journée";
  return ends ? `${shortHour(starts)} à ${shortHour(ends)}` : shortHour(starts);
}

// « Lundi 15 mars »
export function dayName(iso: string): string {
  const t = new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${iso}T12:00:00Z`));
  return (t.charAt(0).toUpperCase() + t.slice(1)).replace(/ 1 /, " 1er ");
}
