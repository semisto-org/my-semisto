import { useLayoutEffect, type RefObject } from "react";

const MARGIN = 8;

// A popover anchored with `absolute right-0` can stick out of the screen on a
// phone when its trigger sits away from the right edge. Once it is laid out,
// shift it horizontally so it stays at least MARGIN px inside the viewport.
export function useKeepInViewport(ref: RefObject<HTMLElement | null>, open: boolean) {
  useLayoutEffect(() => {
    const el = ref.current;
    if (!open || !el) return;
    const fit = () => {
      el.style.translate = "";
      const box = el.getBoundingClientRect();
      const vw = document.documentElement.clientWidth || window.innerWidth;
      let shift = 0;
      if (box.left < MARGIN) shift = MARGIN - box.left;
      else if (box.right > vw - MARGIN) shift = vw - MARGIN - box.right;
      if (shift) el.style.translate = `${Math.round(shift)}px 0`;
    };
    fit();
    window.addEventListener("resize", fit);
    return () => window.removeEventListener("resize", fit);
  }, [ref, open]);
}
