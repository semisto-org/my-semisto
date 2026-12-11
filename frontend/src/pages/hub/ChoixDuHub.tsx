import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useChoisirHub, useMe } from "../../api/me";
import { bouton, carte, focus } from "../academy/CadreAcademy";

// « Mes hubs » : le sélecteur de hub de la v1 (`/hubs`, `HubsController#index`). La couche perso de la v2 n'a pas de
// hub courant (une tâche de Catalunya s'affiche à côté d'une tâche de Wallonie), mais les écrans d'UN hub (Réglages
// du hub, Administratif, Academy, Contacts…) lisent celui de la session : c'est lui qu'on choisit ici. Seuls les hubs
// dont on est membre sont proposés, et le serveur le revérifie.

export function ChoixDuHub() {
  const me = useMe();
  const choisir = useChoisirHub();
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [enCours, setEnCours] = useState<number | null>(null);
  const [focusApres, setFocusApres] = useState(0);
  const hubs = me.data?.hubs ?? [];
  const courant = me.data?.current_hub?.id ?? null;
  const pret = me.isSuccess;

  // Arrivée sur la page : le titre prend le focus, une fois les hubs lus.
  const arrive = useRef(false);
  useEffect(() => {
    if (!pret || arrive.current) return;
    arrive.current = true;
    const actif = document.activeElement;
    if (!actif || actif === document.body) titre.current?.focus();
  }, [pret]);

  // Le bouton « Choisir » cliqué devient la pastille « Hub courant » : le focus revient au titre, jamais sur BODY.
  useEffect(() => {
    if (focusApres > 0) titre.current?.focus();
  }, [focusApres]);

  const changer = (id: number, nom: string) => {
    if (choisir.isPending) return;
    setErreur(null);
    setAnnonce("");
    setEnCours(id);
    choisir.mutate(id, {
      onSuccess: () => {
        setAnnonce(`Hub courant : ${nom}.`);
        setFocusApres((n) => n + 1);
      },
      onError: (e) => {
        setErreur(e instanceof ApiError && e.status === 404 ? `Tu n'es plus membre de « ${nom} ».` : `Le hub n'a pas changé : réessaie dans un instant.`);
      },
      onSettled: () => setEnCours(null),
    });
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-brand-800 focus:outline-none">
        Mes hubs
      </h1>
      <p className="m-0 text-loam-700">
        Le hub courant est celui que lisent les écrans d'un hub : Réglages du hub, Administratif, Academy, Contacts. Tes projets, tes tâches et ton agenda réunissent
        déjà tous tes hubs.
      </p>
      <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
        {annonce}
      </p>
      {erreur && (
        <p role="alert" className="m-0 font-bold text-red-700" data-testid="hubs-erreur">
          {erreur}
        </p>
      )}
      {me.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : me.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes hubs.</p>
          <button type="button" onClick={() => void me.refetch()} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : hubs.length === 0 ? (
        <p className="m-0 text-loam-700">Aucun hub</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="hub-list">
          {hubs
            .slice()
            .sort((a, b) => a.name.localeCompare(b.name, "fr"))
            .map((h) => (
              <li key={h.id} className={`${carte} flex flex-wrap items-center justify-between gap-3 px-4 py-3`}>
                <span className="flex min-w-0 flex-wrap items-center gap-2">
                  <span className="break-words font-bold text-loam-900">{h.name}</span>
                  {h.id === courant && (
                    <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700 ring-1 ring-inset ring-brand-200">Hub courant</span>
                  )}
                </span>
                {h.id !== courant && (
                  <button
                    type="button"
                    onClick={() => changer(h.id, h.name)}
                    aria-disabled={choisir.isPending || undefined}
                    aria-label={`Choisir le hub ${h.name}`}
                    className={`${bouton} border border-loam-300 bg-white text-loam-800`}
                  >
                    {enCours === h.id ? "Changement…" : "Choisir"}
                  </button>
                )}
              </li>
            ))}
        </ul>
      )}
      <p className="m-0">
        <Link to="/projets" className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
          Voir mes projets
        </Link>
      </p>
    </div>
  );
}
