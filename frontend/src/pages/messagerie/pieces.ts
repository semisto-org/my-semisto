import { tailleLisible } from "../../api/envoiDirect";

// Les pièces jointes dans l'éditeur riche : chaque `<action-text-attachment>` y est
// un bloc atomique (non éditable) qui montre le fichier et son bouton « Retirer ».
// Cette parure n'existe que dans l'éditeur : `depouiller` rend le HTML sans elle,
// c'est lui qui part au serveur.

export const SELECTEUR_PIECE = "action-text-attachment";

const PARURE = "my-1 mr-2 inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-loam-200 bg-loam-50 px-2 align-middle text-sm text-loam-800";
const BOUTON = "inline-flex h-11 min-w-11 flex-none items-center justify-center rounded-md px-2 text-base font-bold text-loam-800 hover:bg-loam-900/5 focus-visible:outline-2 focus-visible:outline-brand-600";

export const nomDeLaPiece = (piece: Element) => piece.getAttribute("filename")?.trim() || "Fichier";

export function habiller(piece: Element) {
  const nom = nomDeLaPiece(piece);
  const type = piece.getAttribute("content-type") ?? "";
  const url = piece.getAttribute("url");
  const taille = Number(piece.getAttribute("filesize"));
  piece.setAttribute("contenteditable", "false");
  piece.setAttribute("data-piece", "");
  piece.setAttribute("class", PARURE);
  piece.replaceChildren();
  const doc = piece.ownerDocument;
  if (url && type.startsWith("image/")) {
    const img = doc.createElement("img");
    img.setAttribute("src", url);
    img.setAttribute("alt", "");
    img.setAttribute("class", "h-10 w-10 flex-none rounded object-cover");
    piece.appendChild(img);
  } else {
    const icone = doc.createElement("span");
    icone.setAttribute("aria-hidden", "true");
    icone.textContent = "📎";
    piece.appendChild(icone);
  }
  const libelle = doc.createElement("span");
  libelle.setAttribute("class", "min-w-0 truncate font-bold");
  libelle.textContent = Number.isFinite(taille) && taille > 0 ? `${nom} (${tailleLisible(taille)})` : nom;
  piece.appendChild(libelle);
  const retirer = doc.createElement("button");
  retirer.setAttribute("type", "button");
  retirer.setAttribute("data-retirer", "");
  retirer.setAttribute("aria-label", `Retirer le fichier ${nom}`);
  retirer.setAttribute("class", BOUTON);
  retirer.textContent = "×";
  piece.appendChild(retirer);
}

export const habillerTout = (racine: Element) => racine.querySelectorAll(SELECTEUR_PIECE).forEach(habiller);

// Le HTML de l'éditeur sans la parure des pièces : celui qu'on envoie.
export function depouiller(racine: HTMLElement): string {
  const copie = racine.cloneNode(true) as HTMLElement;
  copie.querySelectorAll(SELECTEUR_PIECE).forEach((p) => {
    p.replaceChildren();
    for (const a of ["contenteditable", "class", "data-piece"]) p.removeAttribute(a);
  });
  return copie.innerHTML;
}

// Une pièce neuve : le fichier est déjà parti par l'envoi direct, `signed-id` le
// désigne ; le serveur le joint à l'enregistrement.
export function nouvellePiece(fichier: File, signedId: string): HTMLElement {
  const piece = document.createElement(SELECTEUR_PIECE);
  piece.setAttribute("signed-id", signedId);
  piece.setAttribute("filename", fichier.name);
  piece.setAttribute("content-type", fichier.type || "application/octet-stream");
  piece.setAttribute("filesize", String(fichier.size));
  habiller(piece);
  return piece;
}
