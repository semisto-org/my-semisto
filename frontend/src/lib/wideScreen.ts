import { useEffect, useState } from "react";

// From md up the week is an hourly grid; on a phone it stays a list by day (#381, as the mobile mockup).
const WIDE_SCREEN = "(min-width: 48rem)";

export function useWideScreen(): boolean {
  const read = () => typeof window.matchMedia === "function" && window.matchMedia(WIDE_SCREEN).matches;
  const [wide, setWide] = useState(read);
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const query = window.matchMedia(WIDE_SCREEN);
    const follow = () => setWide(query.matches);
    query.addEventListener("change", follow);
    return () => query.removeEventListener("change", follow);
  }, []);
  return wide;
}
