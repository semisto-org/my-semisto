// Dates de l'accueil, en français, relatives au jour affiché par le serveur.
const JOUR = 24 * 60 * 60 * 1000;

function jourLocal(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}

export function ecartEnJours(iso: string, aujourdhui: string): number {
  return Math.round((jourLocal(iso).getTime() - jourLocal(aujourdhui).getTime()) / JOUR);
}

// « Lundi 30 novembre »
export function dateLongue(iso: string): string {
  const texte = new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long" }).format(jourLocal(iso));
  return texte.charAt(0).toUpperCase() + texte.slice(1);
}

// L'échéance d'une tâche : « Aujourd'hui », « Hier », « Il y a 3 jours ».
export function echeance(dueOn: string, aujourdhui: string): string {
  const ecart = ecartEnJours(dueOn, aujourdhui);
  if (ecart === 0) return "Aujourd'hui";
  if (ecart === -1) return "Hier";
  if (ecart < 0) return `Il y a ${-ecart} jours`;
  if (ecart === 1) return "Demain";
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" }).format(jourLocal(dueOn));
}

// Le jour d'un événement dans la colonne de gauche : « Auj. », « Demain », « Mer. ».
export function jourCourt(startsAt: string, aujourdhui: string): string {
  const debut = new Date(startsAt);
  const ecart = Math.round((new Date(debut.getFullYear(), debut.getMonth(), debut.getDate()).getTime() - jourLocal(aujourdhui).getTime()) / JOUR);
  if (ecart === 0) return "Auj.";
  if (ecart === 1) return "Demain";
  const jour = new Intl.DateTimeFormat("fr-BE", { weekday: "short" }).format(debut);
  return jour.charAt(0).toUpperCase() + jour.slice(1);
}

export function heure(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
}

// « il y a 2 h », « il y a 3 jours », « à l'instant »
export function ilYa(iso: string, maintenant: Date = new Date()): string {
  const minutes = Math.max(0, Math.round((maintenant.getTime() - new Date(iso).getTime()) / 60000));
  if (minutes < 1) return "à l'instant";
  if (minutes < 60) return `il y a ${minutes} min`;
  const heures = Math.round(minutes / 60);
  if (heures < 24) return `il y a ${heures} h`;
  const jours = Math.round(heures / 24);
  return jours === 1 ? "hier" : `il y a ${jours} jours`;
}

// Les Semos sont en centi-Semos, affichés comme la v1 (Semos.amount) : « 27 », « 0,5 ».
export function semos(cents: number): string {
  const n = Math.abs(cents) / 100;
  const texte = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(n).replace(/ | /g, " ");
  return cents < 0 ? `−${texte}` : texte;
}
