import type { TableOfContents } from "../api/messaging";

// La colonne vide de la Messagerie, pour les bancs d'écrans qui passent par le
// Shell : l'entrée Messagerie y lit son compte de non-lus (`/my/messaging`).
export const EMPTY_TABLE_OF_CONTENTS: { messagerie: TableOfContents } = {
  messagerie: {
    hub: { id: 1, name: "Semisto Wallonie" },
    non_lus: [],
    favoris: [],
    qg: null,
    sections: [],
    directs: [],
    aucun_canal: true,
    aucun_direct: true,
    gardes_a_traiter: 0,
    fils_non_lus: null,
  },
};

export const answerEmptyTableOfContents = (url: string) =>
  url.includes("/my/messaging") ? Promise.resolve(new Response(JSON.stringify(EMPTY_TABLE_OF_CONTENTS), { status: 200 })) : null;
