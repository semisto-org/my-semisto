import { useEffect, useRef } from "react";
import { useLocation, useNavigate } from "react-router";

// L'annonce laissée par l'écran d'avant (« Message publié. ») dans l'état de
// navigation : dite une fois, le focus posé sur le titre de la page dès que la
// page est prête, puis effacée de l'historique pour qu'un rechargement ou un
// retour arrière ne la redise pas.
export function useAnnonceDArrivee(pret: boolean, h1: React.RefObject<HTMLElement | null>, annoncer: (t: string) => void) {
  const location = useLocation();
  const navigate = useNavigate();
  const annonce = (location.state as { annonce?: unknown } | null)?.annonce;
  const fait = useRef(false);
  useEffect(() => {
    if (!pret || fait.current || typeof annonce !== "string" || !annonce) return;
    fait.current = true;
    annoncer(annonce);
    h1.current?.focus();
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [pret, annonce, h1, annoncer, navigate, location.pathname, location.search]);
}
