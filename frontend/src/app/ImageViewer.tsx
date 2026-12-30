import { useEffect, useState } from "react";
import type { FileItem } from "../api/messaging";
import { Viewer } from "../pages/messaging/Records";

// Demande de Mohammad (2026-12-15) : une image posée dans un texte (la photo de l'ordre du
// jour, un document, un commentaire) s'ouvrait en pleine page, et revenir en arrière était
// compliqué. Partout dans l'app, elle s'ouvre maintenant dans la visionneuse de la
// Messagerie : clic à côté, ✕ ou Échap la ferment, les flèches passent aux autres images du
// même texte, le focus revient à ce qu'on avait cliqué.
//
// Un seul écouteur, posé par la coquille, plutôt qu'un branchement dans chacun des écrans
// qui injectent du HTML riche. Deux formes d'image sont reconnues :
//   · la pièce jointe rendue par le serveur (`_blob.html.erb`) : `a.attachment__preview-link`
//     autour de `img.attachment__image` ; le lien mène au fichier en taille réelle ;
//   · l'image d'un texte assaini côté écran (`RichText`) : `img[data-enlarge]`.
// L'aperçu d'un PDF (`img.attachment__pdf-page`) garde son lien. Cmd/Ctrl/Maj+clic et le
// clic du milieu gardent le comportement du navigateur (nouvel onglet).

const SELECTOR = "a.attachment__preview-link, img[data-enlarge]";

type Image = { trigger: HTMLElement; fichier: FileItem };

function describe(el: HTMLElement, i: number): Image | null {
  if (el instanceof HTMLAnchorElement) {
    const img = el.querySelector("img.attachment__image");
    if (!img) return null;
    const url = el.getAttribute("href") ?? "";
    // Le nom du fichier seul (sans sa taille), ou la légende écrite s'il y en a une.
    const figure = el.closest("figure");
    const caption = (figure?.querySelector(".attachment__name") ?? figure?.querySelector("figcaption"))?.textContent?.trim();
    const name = img.getAttribute("alt")?.trim() || caption || `Image ${i + 1}`;
    return { trigger: el, fichier: { id: i, nom: name, type: "image", taille: 0, genre: "image", url, telechargement: url } };
  }
  const url = el.getAttribute("src") ?? "";
  if (!url) return null;
  return { trigger: el, fichier: { id: i, nom: el.getAttribute("alt")?.trim() || `Image ${i + 1}`, type: "image", taille: 0, genre: "image", url, telechargement: url } };
}

// Les images « sœurs » : celles du même texte, c'est-à-dire du plus proche ancêtre qui
// contient tout le corps (le parent de la figure, ou du paragraphe pour une image en ligne).
function neighbours(trigger: HTMLElement): Image[] {
  const block = trigger.closest("figure") ?? trigger;
  const text = block.parentElement?.closest("div, article, section") ?? document.body;
  return [...text.querySelectorAll<HTMLElement>(SELECTOR)].map(describe).filter((x): x is Image => x !== null).map((x, i) => ({ ...x, fichier: { ...x.fichier, id: i } }));
}

export function ImageViewer() {
  const [view, setView] = useState<{ images: Image[]; courant: FileItem; trigger: HTMLElement } | null>(null);

  useEffect(() => {
    const open = (target: EventTarget | null): boolean => {
      if (!(target instanceof Element)) return false;
      const trigger = target.closest<HTMLElement>(SELECTOR);
      if (!trigger || trigger.closest("[role=dialog]")) return false;
      const images = neighbours(trigger);
      const i = images.findIndex((x) => x.trigger === trigger);
      if (i < 0) return false;
      setView({ images, courant: images[i]!.fichier, trigger });
      return true;
    };
    const click = (e: MouseEvent) => {
      if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      if (open(e.target)) e.preventDefault();
    };
    const keyboard = (e: KeyboardEvent) => {
      if (e.defaultPrevented || (e.key !== "Enter" && e.key !== " ")) return;
      if (!(e.target instanceof HTMLImageElement) || !e.target.hasAttribute("data-enlarge")) return;
      if (open(e.target)) e.preventDefault();
    };
    document.addEventListener("click", click);
    document.addEventListener("keydown", keyboard);
    return () => {
      document.removeEventListener("click", click);
      document.removeEventListener("keydown", keyboard);
    };
  }, []);

  if (!view) return null;
  return (
    <Viewer
      elements={view.images.map((x) => x.fichier)}
      courant={view.courant}
      change={(current) => setView((v) => (v ? { ...v, courant: current } : v))}
      fermer={() => {
        const d = view.trigger;
        setView(null);
        if (d.isConnected) d.focus({ preventScroll: true });
      }}
    />
  );
}
