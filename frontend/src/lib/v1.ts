// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
// La page v1 d'un fichier, que `?ancienne=1` garde servie (`UploadsController#show`) : les notes qui
// portent une pièce jointe et le remplacement d'un fichier de plus de 100 Mo n'ont pas d'écran React.
export const ouvrirFichierAncienneVersion = (id: number) => `/ouvrir/recording/${id}?ancienne=1`;
// Une mention : la suivre la marque lue (comme `notifications#open` en v1).
export const ouvrirMention = (id: number) => `/ouvrir/notification/${id}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;

export const V1 = {
  mesTaches: "/my/tasks",
  agenda: "/calendar",
  projets: "/projects",
  // « Mes heures » v1 : la plage de dates et le ratio sur n'importe quelle période.
  mesHeures: "/my/timesheets",
} as const;
