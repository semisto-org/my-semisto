// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;

export const V1 = {
  messagerie: "/messaging",
  mesTaches: "/my/tasks",
  agenda: "/calendar",
  projets: "/projects",
  semos: "/my/semos",
} as const;
