// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
// Une mention : la suivre la marque lue (comme `notifications#open` en v1).
export const ouvrirMention = (id: number) => `/ouvrir/notification/${id}`;
// « Voir le message » d'un rappel né d'un message gardé de côté : la porte pose le hub du rappel, puis ouvre le canal.
export const ouvrirMessageGarde = (id: number) => `/ouvrir/message_garde/${id}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;
// La page v1 du gabarit d'un type d'activité : elle reste servie quand ses notes portent un élément
// que l'éditeur React ne sait pas garder (vidéo, cadre intégré), pour qu'on puisse encore les modifier.
export const pageV1DuType = (id: number) => `/academio/types/${id}/edit`;
// La page v1 des réglages d'un projet : elle reste servie quand sa description porte un élément que l'éditeur React
// ne sait pas garder (vidéo, cadre intégré). `?ancienne=1` la garde servie quoi qu'il arrive : jamais de boucle.
export const pageV1DuProjet = (id: number) => `/projects/${id}/edit?ancienne=1`;

export const V1 = {
  agenda: "/calendar",
  // « Mes heures » v1 : la plage de dates et le ratio sur n'importe quelle période.
  mesHeures: "/my/timesheets",
  // « Tout » : les écrans Fichiers et Commentaires du lanceur React ne sont pas à parité (lightbox, menu réagir,
  // modifier, corbeille...) ; leurs cartes mènent à la v1, qui reste servie.
  toutFichiers: "/everything/files",
  toutCommentaires: "/everything/comments",
} as const;
