// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
// Une mention : la suivre la marque lue (comme `notifications#open` en v1).
export const ouvrirMention = (id: number) => `/ouvrir/notification/${id}`;
// « Voir le message » d'un rappel né d'un message gardé de côté : la porte pose le hub du rappel, puis ouvre le canal.
export const ouvrirMessageGarde = (id: number) => `/ouvrir/message_garde/${id}`;
// A conversation of the Mail space, in the hub of its mailbox.
export const openMailConversation = (id: number, kind: string) => `/ouvrir/mail/${id}${kind === "mention" || kind === "comment" ? "?to=comments" : ""}`;
export const openMailReview = (id: number) => `/ouvrir/mail-review/${id}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;
// La page v1 du gabarit d'un type d'activité : elle reste servie quand ses notes portent un élément
// que l'éditeur React ne sait pas garder (vidéo, cadre intégré), pour qu'on puisse encore les modifier.
export const pageV1DuType = (id: number) => `/academio/types/${id}/edit`;
