import { useEffect, type RefObject } from "react";

// While someone writes, the composer grows and the conversation above shrinks:
// the browser keeps its scroll position, so the last messages slide out of
// sight. Whoever was reading the bottom stays there. `ready`: the scroll area
// is on screen (it only appears once the conversation is loaded).
export function useStayAtBottom(area: RefObject<HTMLElement | null>, atBottom: RefObject<boolean>, ready: boolean) {
  useEffect(() => {
    const el = area.current;
    if (!ready || !el || typeof ResizeObserver === "undefined") return;
    const observer = new ResizeObserver(() => {
      if (atBottom.current) el.scrollTop = el.scrollHeight;
    });
    observer.observe(el);
    return () => observer.disconnect();
  }, [area, atBottom, ready]);
}
