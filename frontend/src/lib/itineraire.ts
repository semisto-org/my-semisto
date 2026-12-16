// « Itinéraire » vers un lieu saisi en texte (demande de la coordination Academy) : le même lien Google Maps que
// celui des coordonnées du lieu de formation (CarteLieu), mais avec le texte comme destination. Un simple lien :
// rien n'est envoyé à Google tant qu'on ne clique pas. Un lien de visio ou un « à définir » n'est pas un lieu.

const PAS_UN_LIEU = /^(à définir|a definir|à préciser|en ligne|visio|visioconférence|sur place|à distance|distanciel|tbd|\?+|-+)$/i;

export function lieuAVisiter(texte: string | null | undefined): string | null {
  // L'API retire déjà le lien de visio du lieu affiché ; on retire ce qui en resterait.
  const propre = (texte ?? "")
    .replace(/https?:\/\/\S+/gi, "")
    .replace(/\s*·\s*$/, "")
    .replace(/\s+/g, " ")
    .trim();
  if (propre.length < 3 || PAS_UN_LIEU.test(propre)) return null;
  return propre;
}

export function lienItineraireTexte(lieu: string): string {
  return `https://www.google.com/maps/dir/?api=1&destination=${encodeURIComponent(lieu)}`;
}
