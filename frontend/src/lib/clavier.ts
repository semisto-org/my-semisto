import { useEffect, useState } from "react";

// The on-screen keyboard of a phone. iOS Safari keeps `position: fixed`
// elements laid out against the layout viewport, so with the keyboard up the
// mobile tab bar floats right above it and a bottom sheet hides behind it
// (Éric's captures, 2026-12-16). Two small signals fix both.

const SAISIE = new Set(["text", "search", "email", "url", "tel", "password", "number", ""]);
const tactile = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;

// Does this element raise the keyboard when it has the focus?
export function ouvreLeClavier(el: Element | null): boolean {
  if (!(el instanceof HTMLElement)) return false;
  if (el.isContentEditable) return true;
  if (el instanceof HTMLTextAreaElement) return !el.readOnly;
  if (el instanceof HTMLInputElement) return !el.readOnly && SAISIE.has(el.type);
  return false;
}

// True while a text field has the focus on a touch screen.
export function useClavierOuvert(): boolean {
  const [ouvert, setOuvert] = useState(false);
  useEffect(() => {
    if (!tactile()) return;
    const lire = () => setOuvert(ouvreLeClavier(document.activeElement));
    // focusout fires before the next focusin: wait one tick so moving from a
    // field to another does not flash the tab bar.
    let t = 0;
    const sortie = () => {
      window.clearTimeout(t);
      t = window.setTimeout(lire, 50);
    };
    document.addEventListener("focusin", lire);
    document.addEventListener("focusout", sortie);
    return () => {
      window.clearTimeout(t);
      document.removeEventListener("focusin", lire);
      document.removeEventListener("focusout", sortie);
    };
  }, []);
  return ouvert;
}

// How many pixels the keyboard covers at the bottom of the layout viewport
// (0 without a keyboard, or without `visualViewport`). A bottom sheet adds it
// to its `bottom` so it sits on top of the keyboard.
export function useHauteurClavier(): number {
  const [hauteur, setHauteur] = useState(0);
  useEffect(() => {
    const vv = window.visualViewport;
    if (!vv) return;
    const lire = () => setHauteur(Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)));
    lire();
    vv.addEventListener("resize", lire);
    vv.addEventListener("scroll", lire);
    return () => {
      vv.removeEventListener("resize", lire);
      vv.removeEventListener("scroll", lire);
    };
  }, []);
  return hauteur;
}
