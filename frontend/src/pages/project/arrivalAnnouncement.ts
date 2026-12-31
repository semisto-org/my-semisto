import { useEffect, useRef } from "react";
import { useLocation, useNavigate } from "react-router";

// L'annonce laissée par l'écran d'avant (« Message publié. ») dans l'état de
// navigation : dite une fois, le focus posé sur le titre de la page dès que la
// page est prête, puis effacée de l'historique pour qu'un rechargement ou un
// retour arrière ne la redise pas.
export function useArrivalAnnouncement(ready: boolean, h1: React.RefObject<HTMLElement | null>, announce: (t: string) => void) {
  const location = useLocation();
  const navigate = useNavigate();
  const announcement = (location.state as { announcement?: unknown } | null)?.announcement;
  const done = useRef(false);
  useEffect(() => {
    if (!ready || done.current || typeof announcement !== "string" || !announcement) return;
    done.current = true;
    announce(announcement);
    h1.current?.focus();
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [ready, announcement, h1, announce, navigate, location.pathname, location.search]);
}

// Une page qui arrive par un lien (la liste, puis une rétro) ne laisse pas le
// focus sur BODY : le H1 le prend, une fois par contenu (`cle`), à l'arrivée des
// données. Le focus déjà posé ailleurs par la personne n'est pas repris.
export function useFocusToArrival(key: string | number | null, h1: React.RefObject<HTMLElement | null>) {
  const seen = useRef<string | number | null>(null);
  useEffect(() => {
    if (key === null || seen.current === key) return;
    seen.current = key;
    const active = document.activeElement;
    if (!active || active === document.body || !active.isConnected) h1.current?.focus();
  }, [key, h1]);
}
