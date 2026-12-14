import { tailleLisible } from "../../api/envoiDirect";
import { GENRES_BLOC, TYPE_CONTENU } from "./riche";

// Les pièces jointes dans l'éditeur riche : chaque `<action-text-attachment>` y est
// un bloc atomique (non éditable) qui montre le fichier et son bouton « Retirer ».
// Cette parure n'existe que dans l'éditeur : `depouiller` rend le HTML sans elle,
// c'est lui qui part au serveur.

export const SELECTEUR_PIECE = "action-text-attachment, bloc-garde";

// Un bloc gardé intact (vidéo, cadre intégré, bloc dépliable…) : un bloc atomique, jamais
// un aperçu actif (ni lecteur, ni cadre). On peut le retirer ou le déplacer, pas le modifier.
export const estBloc = (el: Element) => el.tagName.toLowerCase() === "bloc-garde";
export const libelleDuBloc = (el: Element) => GENRES_BLOC[el.getAttribute("genre") ?? ""] ?? "Bloc";

const PARURE = "my-1 mr-2 inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 bg-fond-vide px-2 align-middle text-sm text-encre-douce";
const BOUTON = "inline-flex h-11 min-w-11 flex-none items-center justify-center rounded-md px-2 text-base font-bold text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

// Ce qu'est une pièce : un fichier (image, son, document), ou un contenu d'une autre
// nature de l'éditeur v1 (un filet horizontal…), qui n'a ni nom ni fichier.
export const contenuDeLEditeur = (piece: Element) => !piece.getAttribute("sgid") && !piece.getAttribute("signed-id") && TYPE_CONTENU.test(piece.getAttribute("content-type") ?? "");

// Le nom que dit un lecteur d'écran, et que porte le bouton « Retirer ».
export const nomDeLaPiece = (piece: Element) => {
  if (estBloc(piece)) return libelleDuBloc(piece);
  const nom = piece.getAttribute("filename")?.trim();
  if (nom) return nom;
  if (contenuDeLEditeur(piece)) return /horizontal-divider/i.test(piece.getAttribute("content-type") ?? "") ? "Filet horizontal" : "Contenu joint";
  return /^audio\//i.test(piece.getAttribute("content-type") ?? "") ? "Note vocale" : "Fichier";
};

function habillerBloc(bloc: Element) {
  const nom = libelleDuBloc(bloc);
  bloc.setAttribute("contenteditable", "false");
  bloc.setAttribute("data-piece", "");
  bloc.setAttribute("role", "group");
  bloc.setAttribute("aria-label", `${nom}, conservé tel quel`);
  bloc.setAttribute("class", PARURE);
  bloc.replaceChildren();
  const doc = bloc.ownerDocument;
  const icone = doc.createElement("span");
  icone.setAttribute("aria-hidden", "true");
  icone.textContent = "▣";
  bloc.appendChild(icone);
  const libelle = doc.createElement("span");
  libelle.setAttribute("class", "min-w-0 truncate font-bold");
  libelle.textContent = nom;
  bloc.appendChild(libelle);
  const note = doc.createElement("span");
  note.setAttribute("class", "min-w-0 truncate");
  note.textContent = "conservé tel quel";
  bloc.appendChild(note);
  const retirer = doc.createElement("button");
  retirer.setAttribute("type", "button");
  retirer.setAttribute("data-retirer", "");
  retirer.setAttribute("aria-label", `Retirer : ${nom}`);
  retirer.setAttribute("class", BOUTON);
  retirer.textContent = "×";
  bloc.appendChild(retirer);
}

export function habiller(piece: Element) {
  if (estBloc(piece)) return habillerBloc(piece);
  const nom = nomDeLaPiece(piece);
  const type = piece.getAttribute("content-type") ?? "";
  const contenu = contenuDeLEditeur(piece);
  const url = piece.getAttribute("url");
  const taille = Number(piece.getAttribute("filesize"));
  piece.setAttribute("contenteditable", "false");
  piece.setAttribute("data-piece", "");
  piece.setAttribute("role", "group");
  piece.setAttribute("aria-label", contenu ? nom : `Fichier joint : ${nom}`);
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
    icone.textContent = contenu ? "▬" : type.startsWith("audio/") ? "🎙" : "📎";
    piece.appendChild(icone);
  }
  const libelle = doc.createElement("span");
  libelle.setAttribute("class", "min-w-0 truncate font-bold");
  libelle.textContent = Number.isFinite(taille) && taille > 0 ? `${nom} (${tailleLisible(taille)})` : nom;
  piece.appendChild(libelle);
  if (url && type.startsWith("audio/")) {
    const son = doc.createElement("audio");
    son.setAttribute("controls", "");
    son.setAttribute("preload", "none");
    son.setAttribute("src", url);
    son.setAttribute("aria-label", nom);
    piece.appendChild(son);
  }
  const retirer = doc.createElement("button");
  retirer.setAttribute("type", "button");
  retirer.setAttribute("data-retirer", "");
  retirer.setAttribute("aria-label", contenu ? `Retirer : ${nom}` : `Retirer le fichier ${nom}`);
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
    for (const a of ["contenteditable", "class", "data-piece", "role", "aria-label"]) p.removeAttribute(a);
  });
  return copie.innerHTML;
}

// Une pièce neuve : le fichier est déjà parti par l'envoi direct, `signed-id` le
// désigne ; le serveur le joint à l'enregistrement.
export function nouvellePiece(fichier: File, signedId: string): HTMLElement {
  const piece = document.createElement("action-text-attachment");
  piece.setAttribute("signed-id", signedId);
  piece.setAttribute("filename", fichier.name);
  piece.setAttribute("content-type", fichier.type || "application/octet-stream");
  piece.setAttribute("filesize", String(fichier.size));
  habiller(piece);
  return piece;
}
