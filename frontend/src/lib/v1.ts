// Les écrans pas encore refaits en React s'ouvrent dans la v1. Un élément de la
// couche perso peut venir de n'importe lequel de mes hubs : la porte /ouvrir
// pose son hub dans la session avant de rediriger (OuvrirController).
export const ouvrirRecording = (id: number) => `/ouvrir/recording/${id}`;
// Une rétrospective, ouverte dans la v1 sur l'étape où l'on est en v2.
export const ouvrirRetrospective = (id: number, step: string) => `/ouvrir/recording/${id}?step=${encodeURIComponent(step)}`;
// Une mention : la suivre la marque lue (comme `notifications#open` en v1).
export const ouvrirMention = (id: number) => `/ouvrir/notification/${id}`;
// Les « Nouvelles du mois » s'ouvrent dans l'espace membre, comme sur l'accueil v1.
export const nouvelle = (recordingId: number) => `/my/news/${recordingId}`;
export const ouvrirProjet = (id: number) => `/ouvrir/projet/${id}`;
// Mon brouillon, rouvert dans l'éditeur v1 de son hub.
export const ouvrirBrouillon = (id: number) => `/ouvrir/brouillon/${id}`;

export const V1 = {
  messagerie: "/messaging",
  mesTaches: "/my/tasks",
  agenda: "/calendar",
  projets: "/projects",
  // « Mes Semos » v1 : l'activation et l'accord à une nouvelle charte s'y font.
  semos: "/my/semos",
  semosCharte: "/my/semos/charter",
  semosDepenser: "/app/marketplace?filter=semisto",
  semosGuide: "/my/semos/guide",
  notifications: "/notifications",
  // « Mes heures » v1 : la plage de dates et le ratio sur n'importe quelle période.
  mesHeures: "/my/timesheets",
} as const;
