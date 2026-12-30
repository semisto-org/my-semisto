// « Itinéraire » vers un lieu saisi en texte (demande de la coordination Academy) : le même lien Google Maps que
// celui des coordonnées du lieu de formation (CarteLieu), mais avec le texte comme destination. Un simple lien :
// rien n'est envoyé à Google tant qu'on ne clique pas. Un lien de visio ou un « à définir » n'est pas un lieu.

const NOT_A_VENUE = /^(à définir|a definir|à préciser|en ligne|visio|visioconférence|sur place|à distance|distanciel|tbd|\?+|-+)$/i;

export function venueToVisit(text: string | null | undefined): string | null {
  // L'API retire déjà le lien de visio du lieu affiché ; on retire ce qui en resterait.
  const own = (text ?? "")
    .replace(/https?:\/\/\S+/gi, "")
    .replace(/\s*·\s*$/, "")
    .replace(/\s+/g, " ")
    .trim();
  if (own.length < 3 || NOT_A_VENUE.test(own)) return null;
  return own;
}

export function textDirectionsLink(venue: string): string {
  return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(venue)}`;
}
