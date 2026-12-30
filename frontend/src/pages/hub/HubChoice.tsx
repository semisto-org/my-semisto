import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useChooseHub, useMe } from "../../api/me";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";

// « Mes hubs » : le sélecteur de hub de la v1 (`/hubs`, `HubsController#index`). La couche perso de la v2 n'a pas de
// hub courant (une tâche de Catalunya s'affiche à côté d'une tâche de Wallonie), mais les écrans d'UN hub (Réglages
// du hub, Administratif, Academy, Contacts…) lisent celui de la session : c'est lui qu'on choisit ici. Seuls les hubs
// dont on est membre sont proposés, et le serveur le revérifie.

export function HubChoice() {
  const me = useMe();
  const choose = useChooseHub();
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [inProgress, setInProgress] = useState<number | null>(null);
  const [focusAfter, setFocusAfter] = useState(0);
  const hubs = me.data?.hubs ?? [];
  const current = me.data?.current_hub?.id ?? null;
  const ready = me.isSuccess;

  // Arrivée sur la page : le titre prend le focus, une fois les hubs lus.
  const arrived = useRef(false);
  useEffect(() => {
    if (!ready || arrived.current) return;
    arrived.current = true;
    const active = document.activeElement;
    if (!active || active === document.body) title.current?.focus();
  }, [ready]);

  // Le bouton « Choisir » cliqué devient la pastille « Hub courant » : le focus revient au titre, jamais sur BODY.
  useEffect(() => {
    if (focusAfter > 0) title.current?.focus();
  }, [focusAfter]);

  const change = (id: number, name: string) => {
    if (choose.isPending) return;
    setError(null);
    setAnnouncement("");
    setInProgress(id);
    choose.mutate(id, {
      onSuccess: () => {
        setAnnouncement(`Hub courant : ${name}.`);
        setFocusAfter((n) => n + 1);
      },
      onError: (e) => {
        setError(e instanceof ApiError && e.status === 404 ? `Tu n'es plus membre de « ${name} ».` : `Le hub n'a pas changé : réessaie dans un instant.`);
      },
      onSettled: () => setInProgress(null),
    });
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
        Mes hubs
      </h1>
      <p className="m-0 text-encre-douce">
        Le hub courant est celui que lisent les écrans d'un hub : Réglages du hub, Administratif, Academy, Contacts. Tes projets, tes tâches et ton agenda réunissent
        déjà tous tes hubs.
      </p>
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>
      {error && (
        <p role="alert" className="m-0 font-bold text-alerte" data-testid="hubs-erreur">
          {error}
        </p>
      )}
      {me.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : me.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes hubs.</p>
          <button type="button" onClick={() => void me.refetch()} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : hubs.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucun hub</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="hub-list">
          {hubs
            .slice()
            .sort((a, b) => a.name.localeCompare(b.name, "fr"))
            .map((h) => (
              <li key={h.id} className={`${cardClass} flex flex-wrap items-center justify-between gap-3 px-4 py-3`}>
                <span className="flex min-w-0 flex-wrap items-center gap-2">
                  <span className="break-words font-bold text-encre">{h.name}</span>
                  {h.id === current && (
                    <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune ring-1 ring-inset ring-prune/20">Hub courant</span>
                  )}
                </span>
                {h.id !== current && (
                  <button
                    type="button"
                    onClick={() => change(h.id, h.name)}
                    aria-disabled={choose.isPending || undefined}
                    aria-label={`Choisir le hub ${h.name}`}
                    className={`${buttonClass} border border-encre/20 bg-white text-encre`}
                  >
                    {inProgress === h.id ? "Changement…" : "Choisir"}
                  </button>
                )}
              </li>
            ))}
        </ul>
      )}
      <p className="m-0">
        <Link to="/projects" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Voir mes projets
        </Link>
      </p>
    </div>
  );
}
