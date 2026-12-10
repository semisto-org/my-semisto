import { useEffect, useRef } from "react";
import { useLocation } from "react-router";

// Une adresse « …#ancre » vient d'un lien profond ou d'une redirection de la v1
// (par exemple `hill_charts#settings` vers `#colline-reglages`). Le navigateur ne
// trouve pas l'élément au chargement : le contenu arrive après coup, par l'API.
// Ce hook attend que l'écran soit prêt (`pret`), puis fait défiler jusqu'à
// l'élément de ce nom ; si c'est un titre, il y met aussi le focus (tabindex -1
// posé au besoin), pour que clavier et lecteur d'écran arrivent au bon endroit.
// Une fois par navigation : un rechargement des données ne le rejoue pas, et
// ne vole jamais le focus pendant une saisie. À appeler APRÈS l'effet qui
// donne le focus au titre de la page, pour que l'ancre l'emporte.
export function useDefilerVersLeHash(pret: boolean) {
  const { hash, key } = useLocation();
  const fait = useRef<string | null>(null);
  useEffect(() => {
    if (!pret || !hash) return;
    const cle = `${key}${hash}`;
    if (fait.current === cle) return;
    let id: string;
    try {
      id = decodeURIComponent(hash.slice(1));
    } catch {
      return;
    }
    if (!id) return;
    const rejoindre = (el: HTMLElement) => {
      fait.current = cle;
      el.scrollIntoView?.({ block: "start" });
      if (/^H[1-6]$/.test(el.tagName)) {
        if (!el.hasAttribute("tabindex")) el.tabIndex = -1;
        el.focus({ preventScroll: true });
      }
    };
    const deja = document.getElementById(id);
    if (deja) {
      rejoindre(deja);
      return;
    }
    // L'élément peut venir d'une requête à lui (un bloc qui se charge après la
    // page) : on le guette un moment, puis on laisse tomber.
    const guet = new MutationObserver(() => {
      const el = document.getElementById(id);
      if (!el) return;
      guet.disconnect();
      window.clearTimeout(abandon);
      rejoindre(el);
    });
    const abandon = window.setTimeout(() => guet.disconnect(), 8000);
    guet.observe(document.body, { childList: true, subtree: true });
    return () => {
      guet.disconnect();
      window.clearTimeout(abandon);
    };
  }, [pret, hash, key]);
}
