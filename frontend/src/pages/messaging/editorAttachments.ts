import { readableSize } from "../../api/directUpload";
import { BLOCK_KINDS, CONTENT_TYPE } from "./rich";

// Les pièces jointes dans l'éditeur riche : chaque `<action-text-attachment>` y est
// un bloc atomique (non éditable) qui montre le fichier et son bouton « Retirer ».
// Cette parure n'existe que dans l'éditeur : `depouiller` rend le HTML sans elle,
// c'est lui qui part au serveur.

export const RECORD_SELECTOR = "action-text-attachment, bloc-garde";

// Un bloc gardé intact (vidéo, cadre intégré, bloc dépliable…) : un bloc atomique, jamais
// un aperçu actif (ni lecteur, ni cadre). On peut le retirer ou le déplacer, pas le modifier.
export const isBlock = (el: Element) => el.tagName.toLowerCase() === "bloc-garde";
export const blockLabel = (el: Element) => BLOCK_KINDS[el.getAttribute("genre") ?? ""] ?? "Bloc";

const ORNAMENT_CLASS = "my-1 mr-2 inline-flex min-h-11 max-w-full items-center gap-2 rounded-lg border border-encre/10 bg-fond-vide px-2 align-middle text-sm text-encre-douce";
const BUTTON_CLASS = "inline-flex h-11 min-w-11 flex-none items-center justify-center rounded-md px-2 text-base font-bold text-encre-douce hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune";

// Ce qu'est une pièce : un fichier (image, son, document), ou un contenu d'une autre
// nature de l'éditeur v1 (un filet horizontal…), qui n'a ni nom ni fichier.
export const editorContent = (record: Element) => !record.getAttribute("sgid") && !record.getAttribute("signed-id") && CONTENT_TYPE.test(record.getAttribute("content-type") ?? "");

// Le nom que dit un lecteur d'écran, et que porte le bouton « Retirer ».
export const recordName = (record: Element) => {
  if (isBlock(record)) return blockLabel(record);
  const name = record.getAttribute("filename")?.trim();
  if (name) return name;
  if (editorContent(record)) return /horizontal-divider/i.test(record.getAttribute("content-type") ?? "") ? "Filet horizontal" : "Contenu joint";
  return /^audio\//i.test(record.getAttribute("content-type") ?? "") ? "Note vocale" : "Fichier";
};

function dressBlock(block: Element) {
  const name = blockLabel(block);
  block.setAttribute("contenteditable", "false");
  block.setAttribute("data-piece", "");
  block.setAttribute("role", "group");
  block.setAttribute("aria-label", `${name}, conservé tel quel`);
  block.setAttribute("class", ORNAMENT_CLASS);
  block.replaceChildren();
  const doc = block.ownerDocument;
  const icon = doc.createElement("span");
  icon.setAttribute("aria-hidden", "true");
  icon.textContent = "▣";
  block.appendChild(icon);
  const label = doc.createElement("span");
  label.setAttribute("class", "min-w-0 truncate font-bold");
  label.textContent = name;
  block.appendChild(label);
  const note = doc.createElement("span");
  note.setAttribute("class", "min-w-0 truncate");
  note.textContent = "conservé tel quel";
  block.appendChild(note);
  const remove = doc.createElement("button");
  remove.setAttribute("type", "button");
  remove.setAttribute("data-remove", "");
  remove.setAttribute("aria-label", `Retirer : ${name}`);
  remove.setAttribute("class", BUTTON_CLASS);
  remove.textContent = "×";
  block.appendChild(remove);
}

export function dress(record: Element) {
  if (isBlock(record)) return dressBlock(record);
  const name = recordName(record);
  const type = record.getAttribute("content-type") ?? "";
  const content = editorContent(record);
  const url = record.getAttribute("url");
  const size = Number(record.getAttribute("filesize"));
  record.setAttribute("contenteditable", "false");
  record.setAttribute("data-piece", "");
  record.setAttribute("role", "group");
  record.setAttribute("aria-label", content ? name : `Fichier joint : ${name}`);
  record.setAttribute("class", ORNAMENT_CLASS);
  record.replaceChildren();
  const doc = record.ownerDocument;
  if (url && type.startsWith("image/")) {
    const img = doc.createElement("img");
    img.setAttribute("src", url);
    img.setAttribute("alt", "");
    img.setAttribute("class", "h-10 w-10 flex-none rounded object-cover");
    record.appendChild(img);
  } else {
    const icon = doc.createElement("span");
    icon.setAttribute("aria-hidden", "true");
    icon.textContent = content ? "▬" : type.startsWith("audio/") ? "🎙" : "📎";
    record.appendChild(icon);
  }
  const label = doc.createElement("span");
  label.setAttribute("class", "min-w-0 truncate font-bold");
  label.textContent = Number.isFinite(size) && size > 0 ? `${name} (${readableSize(size)})` : name;
  record.appendChild(label);
  if (url && type.startsWith("audio/")) {
    const son = doc.createElement("audio");
    son.setAttribute("controls", "");
    son.setAttribute("preload", "none");
    son.setAttribute("src", url);
    son.setAttribute("aria-label", name);
    record.appendChild(son);
  }
  const remove = doc.createElement("button");
  remove.setAttribute("type", "button");
  remove.setAttribute("data-remove", "");
  remove.setAttribute("aria-label", content ? `Retirer : ${name}` : `Retirer le fichier ${name}`);
  remove.setAttribute("class", BUTTON_CLASS);
  remove.textContent = "×";
  record.appendChild(remove);
}

export const dressAll = (root: Element) => root.querySelectorAll(RECORD_SELECTOR).forEach(dress);

// Le HTML de l'éditeur sans la parure des pièces : celui qu'on envoie.
export function strip(root: HTMLElement): string {
  const copy = root.cloneNode(true) as HTMLElement;
  copy.querySelectorAll(RECORD_SELECTOR).forEach((p) => {
    p.replaceChildren();
    for (const a of ["contenteditable", "class", "data-piece", "role", "aria-label"]) p.removeAttribute(a);
  });
  return copy.innerHTML;
}

// Une pièce neuve : le fichier est déjà parti par l'envoi direct, `signed-id` le
// désigne ; le serveur le joint à l'enregistrement.
export function newRecord(file: File, signedId: string): HTMLElement {
  const record = document.createElement("action-text-attachment");
  record.setAttribute("signed-id", signedId);
  record.setAttribute("filename", file.name);
  record.setAttribute("content-type", file.type || "application/octet-stream");
  record.setAttribute("filesize", String(file.size));
  dress(record);
  return record;
}
