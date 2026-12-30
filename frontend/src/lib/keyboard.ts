import { useEffect, useState } from "react";

// The on-screen keyboard of a phone. iOS Safari keeps `position: fixed`
// elements laid out against the layout viewport, so with the keyboard up the
// mobile tab bar floats right above it and a bottom sheet hides behind it
// (Éric's captures, 2026-12-16). Two small signals fix both.

const INPUT = new Set(["text", "search", "email", "url", "tel", "password", "number", ""]);
const touch = () => typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches;

// Does this element raise the keyboard when it has the focus?
export function opensKeyboard(el: Element | null): boolean {
  if (!(el instanceof HTMLElement)) return false;
  if (el.isContentEditable) return true;
  if (el instanceof HTMLTextAreaElement) return !el.readOnly;
  if (el instanceof HTMLInputElement) return !el.readOnly && INPUT.has(el.type);
  return false;
}

// True while a text field has the focus on a touch screen.
export function useOpenKeyboard(): boolean {
  const [open, setOpen] = useState(false);
  useEffect(() => {
    if (!touch()) return;
    const read = () => setOpen(opensKeyboard(document.activeElement));
    // focusout fires before the next focusin: wait one tick so moving from a
    // field to another does not flash the tab bar.
    let t = 0;
    const output = () => {
      window.clearTimeout(t);
      t = window.setTimeout(read, 50);
    };
    document.addEventListener("focusin", read);
    document.addEventListener("focusout", output);
    return () => {
      window.clearTimeout(t);
      document.removeEventListener("focusin", read);
      document.removeEventListener("focusout", output);
    };
  }, []);
  return open;
}

// How many pixels the keyboard covers at the bottom of the layout viewport
// (0 without a keyboard, or without `visualViewport`). A bottom sheet adds it
// to its `bottom` so it sits on top of the keyboard.
export function useKeyboardHeight(): number {
  const [height, setHeight] = useState(0);
  useEffect(() => {
    const vv = window.visualViewport;
    if (!vv) return;
    const read = () => setHeight(Math.max(0, Math.round(window.innerHeight - vv.height - vv.offsetTop)));
    read();
    vv.addEventListener("resize", read);
    vv.addEventListener("scroll", read);
    return () => {
      vv.removeEventListener("resize", read);
      vv.removeEventListener("scroll", read);
    };
  }, []);
  return height;
}
