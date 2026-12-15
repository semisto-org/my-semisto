import { useEffect, useState } from "react";
import type { Fichier } from "../api/messagerie";
import { Visionneuse } from "../pages/messagerie/Pieces";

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
//   · l'image d'un texte assaini côté écran (`RichText`) : `img[data-agrandir]`.
// L'aperçu d'un PDF (`img.attachment__pdf-page`) garde son lien. Cmd/Ctrl/Maj+clic et le
// clic du milieu gardent le comportement du navigateur (nouvel onglet).

const SELECTEUR = "a.attachment__preview-link, img[data-agrandir]";

type Image = { declencheur: HTMLElement; fichier: Fichier };

function decrire(el: HTMLElement, i: number): Image | null {
  if (el instanceof HTMLAnchorElement) {
    const img = el.querySelector("img.attachment__image");
    if (!img) return null;
    const url = el.getAttribute("href") ?? "";
    // Le nom du fichier seul (sans sa taille), ou la légende écrite s'il y en a une.
    const figure = el.closest("figure");
    const legende = (figure?.querySelector(".attachment__name") ?? figure?.querySelector("figcaption"))?.textContent?.trim();
    const nom = img.getAttribute("alt")?.trim() || legende || `Image ${i + 1}`;
    return { declencheur: el, fichier: { id: i, nom, type: "image", taille: 0, genre: "image", url, telechargement: url } };
  }
  const url = el.getAttribute("src") ?? "";
  if (!url) return null;
  return { declencheur: el, fichier: { id: i, nom: el.getAttribute("alt")?.trim() || `Image ${i + 1}`, type: "image", taille: 0, genre: "image", url, telechargement: url } };
}

// Les images « sœurs » : celles du même texte, c'est-à-dire du plus proche ancêtre qui
// contient tout le corps (le parent de la figure, ou du paragraphe pour une image en ligne).
function voisines(declencheur: HTMLElement): Image[] {
  const bloc = declencheur.closest("figure") ?? declencheur;
  const texte = bloc.parentElement?.closest("div, article, section") ?? document.body;
  return [...texte.querySelectorAll<HTMLElement>(SELECTEUR)].map(decrire).filter((x): x is Image => x !== null).map((x, i) => ({ ...x, fichier: { ...x.fichier, id: i } }));
}

export function VisionneuseImages() {
  const [vue, setVue] = useState<{ images: Image[]; courant: Fichier; declencheur: HTMLElement } | null>(null);

  useEffect(() => {
    const ouvrir = (cible: EventTarget | null): boolean => {
      if (!(cible instanceof Element)) return false;
      const declencheur = cible.closest<HTMLElement>(SELECTEUR);
      if (!declencheur || declencheur.closest("[role=dialog]")) return false;
      const images = voisines(declencheur);
      const i = images.findIndex((x) => x.declencheur === declencheur);
      if (i < 0) return false;
      setVue({ images, courant: images[i]!.fichier, declencheur });
      return true;
    };
    const clic = (e: MouseEvent) => {
      if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      if (ouvrir(e.target)) e.preventDefault();
    };
    const clavier = (e: KeyboardEvent) => {
      if (e.defaultPrevented || (e.key !== "Enter" && e.key !== " ")) return;
      if (!(e.target instanceof HTMLImageElement) || !e.target.hasAttribute("data-agrandir")) return;
      if (ouvrir(e.target)) e.preventDefault();
    };
    document.addEventListener("click", clic);
    document.addEventListener("keydown", clavier);
    return () => {
      document.removeEventListener("click", clic);
      document.removeEventListener("keydown", clavier);
    };
  }, []);

  if (!vue) return null;
  return (
    <Visionneuse
      elements={vue.images.map((x) => x.fichier)}
      courant={vue.courant}
      changer={(courant) => setVue((v) => (v ? { ...v, courant } : v))}
      fermer={() => {
        const d = vue.declencheur;
        setVue(null);
        if (d.isConnected) d.focus({ preventScroll: true });
      }}
    />
  );
}
