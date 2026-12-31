import { useEffect, useState } from "react";
import { useLocation, useNavigate } from "react-router";

// La phrase laissée par la page d'avant (« Rangé dans la Bibliothèque : … »),
// lue une fois puis retirée de l'historique : un rechargement ne la redit pas.
export function useReceivedAnnouncement(): string | null {
  const location = useLocation();
  const navigate = useNavigate();
  const received = (location.state as { announcement?: unknown } | null)?.announcement;
  const [announcement, setAnnouncement] = useState<string | null>(typeof received === "string" && received ? received : null);
  useEffect(() => {
    if (typeof received !== "string" || !received) return;
    setAnnouncement(received);
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [received, navigate, location.pathname, location.search]);
  return announcement;
}

export function AnnouncementBanner({ text: text }: { text: string | null }) {
  if (!text) return null;
  return (
    <p role="status" className="mb-4 rounded-xl border border-encre/10 bg-tuile-pousse px-4 py-3 text-sm font-bold text-encre">
      {text}
    </p>
  );
}
