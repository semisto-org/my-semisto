import { useEffect, useState } from "react";
import { useLocation, useNavigate } from "react-router";

// La phrase laissée par la page d'avant (« Rangé dans la Bibliothèque : … »),
// lue une fois puis retirée de l'historique : un rechargement ne la redit pas.
export function useAnnonceRecue(): string | null {
  const location = useLocation();
  const navigate = useNavigate();
  const recue = (location.state as { annonce?: unknown } | null)?.annonce;
  const [annonce, setAnnonce] = useState<string | null>(typeof recue === "string" && recue ? recue : null);
  useEffect(() => {
    if (typeof recue !== "string" || !recue) return;
    setAnnonce(recue);
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [recue, navigate, location.pathname, location.search]);
  return annonce;
}

export function BandeauAnnonce({ texte }: { texte: string | null }) {
  if (!texte) return null;
  return (
    <p role="status" className="mb-4 rounded-xl border border-encre/10 bg-tuile-pousse px-4 py-3 text-sm font-bold text-encre">
      {texte}
    </p>
  );
}
