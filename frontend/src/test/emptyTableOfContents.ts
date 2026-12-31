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
    no_channel: true,
    no_direct_message: true,
    guards_to_process: 0,
    unread_threads: null,
  },
};

export const answerEmptyTableOfContents = (url: string) =>
  url.includes("/my/messaging") ? Promise.resolve(new Response(JSON.stringify(EMPTY_TABLE_OF_CONTENTS), { status: 200 })) : null;
