// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
// Une mention : la suivre la marque lue (comme `notifications#open` en v1).
export const ouvrirMention = (id: number) => `/ouvrir/notification/${id}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;

export const V1 = {
  messagerie: "/messaging",
  mesTaches: "/my/tasks",
  agenda: "/calendar",
  projets: "/projects",
  notifications: "/notifications",
  // « Mes heures » v1 : la plage de dates et le ratio sur n'importe quelle période.
  mesHeures: "/my/timesheets",
} as const;
