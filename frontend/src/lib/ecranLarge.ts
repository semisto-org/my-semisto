import { useEffect, useState } from "react";

// From md up the week is an hourly grid; on a phone it stays a list by day (#381, as the mobile mockup).
const ECRAN_LARGE = "(min-width: 48rem)";

export function useEcranLarge(): boolean {
  const lire = () => typeof window.matchMedia === "function" && window.matchMedia(ECRAN_LARGE).matches;
  const [large, setLarge] = useState(lire);
  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const requete = window.matchMedia(ECRAN_LARGE);
    const suivre = () => setLarge(requete.matches);
    requete.addEventListener("change", suivre);
    return () => requete.removeEventListener("change", suivre);
  }, []);
  return large;
}
