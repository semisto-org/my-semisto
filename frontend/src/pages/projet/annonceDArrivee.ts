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

// Une page qui arrive par un lien (la liste, puis une rétro) ne laisse pas le
// focus sur BODY : le H1 le prend, une fois par contenu (`cle`), à l'arrivée des
// données. Le focus déjà posé ailleurs par la personne n'est pas repris.
export function useFocusALArrivee(cle: string | number | null, h1: React.RefObject<HTMLElement | null>) {
  const vu = useRef<string | number | null>(null);
  useEffect(() => {
    if (cle === null || vu.current === cle) return;
    vu.current = cle;
    const actif = document.activeElement;
    if (!actif || actif === document.body || !actif.isConnected) h1.current?.focus();
  }, [cle, h1]);
}
