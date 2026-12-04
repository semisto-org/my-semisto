import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../api/client";
import { useDeprogrammerBrouillon, useMesBrouillons, useSupprimerBrouillon, type MonBrouillon } from "../api/myDrafts";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { dateLongue, heure, jourDe } from "../lib/dates";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { carte, focus } from "./academy/CadreAcademy";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mes brouillons » (v2), d'après la v1 `/drafts` : mes messages et documents
// pas encore publiés, tous hubs fusionnés, le plus récent d'abord. Chacun se
// rouvre dans le composeur v2 de son genre quand il existe (v2: true), sinon
// dans l'éditeur v1. Un brouillon se supprime, et un brouillon programmé se
// déprogramme (il reste alors un brouillon). Le partage pour relecture reste
// en v1.

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const nom = (b: MonBrouillon) => b.title?.trim() || (b.kind === "message" ? "Message sans titre" : "Document sans titre");
const genre = (b: MonBrouillon) => (b.kind === "message" ? "Message" : "Document");
const ou = (b: MonBrouillon) => (b.destination ? [b.destination.project, b.destination.place].filter(Boolean).join(" › ") : "Destination disparue");
const quand = (iso: string) => {
  const jour = dateLongue(jourDe(iso));
  return `le ${jour.charAt(0).toLowerCase()}${jour.slice(1)} à ${heure(iso)}`;
};

const pastille = "inline-flex items-center rounded-full bg-loam-900/5 px-2 py-0.5 text-xs font-bold text-loam-700";
const secondaire = `inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-loam-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60 ${focus}`;

export function MesBrouillons() {
  const requete = useMesBrouillons();
  const supprimer = useSupprimerBrouillon();
  const deprogrammer = useDeprogrammerBrouillon();
  const [texte, setTexte] = useState("");
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus, refusKey] = useAlertText();
  const [aSupprimer, setASupprimer] = useState<number | null>(null);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [cible, setCible] = useState<{ id: string; n: number } | null>(null);
  const idFiltre = useId();
  useFocusALArrivee(requete.data ? "mes-brouillons" : null, h1);

  // Le focus suit le geste, dans un effet (l'élément visé existe alors).
  useEffect(() => {
    if (!cible) return;
    (document.getElementById(cible.id) ?? h1.current)?.focus();
  }, [cible]);
  const focaliser = (id: string) => setCible((c) => ({ id, n: (c?.n ?? 0) + 1 }));

  const donnees = requete.data;
  const brouillons = donnees?.brouillons;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const hubs = donnees?.hubs;
  const nomDuHub = (id: number) => hubs?.find((h) => h.id === id)?.name ?? "";

  const visibles = useMemo(() => {
    if (!brouillons) return [];
    const cherche = sansAccents(texte.trim());
    if (!cherche) return brouillons;
    const hub = (id: number) => hubs?.find((h) => h.id === id)?.name ?? "";
    return brouillons.filter((b) => sansAccents(`${nom(b)} ${genre(b)} ${ou(b)} ${b.extrait ?? ""} ${hub(b.hub_id)}`).includes(cherche));
  }, [brouillons, hubs, texte]);

  const lien = (b: MonBrouillon) => `brouillon-${b.id}`;
  const idSupprimer = (b: MonBrouillon) => `brouillon-${b.id}-supprimer`;

  const confirmerSuppression = (b: MonBrouillon) => {
    if (supprimer.isPending) return;
    // La ligne va disparaître : le focus ira au brouillon voisin, sinon au
    // filtre (affiché à partir de deux brouillons), sinon au titre.
    const i = visibles.findIndex((x) => x.id === b.id);
    const voisin = visibles[i + 1] ?? visibles[i - 1];
    const apres = voisin ? lien(voisin) : brouillons && brouillons.length - 1 > 1 ? idFiltre : "";
    supprimer.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefus(null);
          setASupprimer(null);
          annoncer(`« ${nom(b)} » est supprimé.`);
          focaliser(apres);
        },
        onError: (x) => {
          annoncer("");
          setASupprimer(null);
          if (x instanceof ApiError && x.status === 404) {
            setRefus("Ce brouillon n'existe plus.");
            focaliser(apres);
          } else {
            setRefus("Le brouillon n'a pas pu être supprimé. Réessaie dans un instant.");
            focaliser(idSupprimer(b));
          }
        },
      },
    );
  };

  const deprogrammerBrouillon = (b: MonBrouillon) => {
    if (deprogrammer.isPending) return;
    deprogrammer.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefus(null);
          annoncer(`« ${nom(b)} » n'est plus programmé. Il reste dans tes brouillons.`);
          // Le bouton disparaît avec la programmation : le focus va au brouillon.
          focaliser(lien(b));
        },
        onError: (x) => {
          annoncer("");
          setRefus(
            x instanceof ApiError && x.status === 404
              ? "Ce brouillon n'existe plus."
              : "La programmation n'a pas pu être retirée. Réessaie dans un instant.",
          );
          focaliser(lien(b));
        },
      },
    );
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Mes brouillons
      </h1>
      <p role="status" className="m-0 text-[15px] font-bold text-lichen-700 empty:sr-only" data-testid="brouillons-annonce">
        {annonce}
      </p>
      {refus && (
        <p key={refusKey} role="alert" className="m-0 font-bold text-danger-700">
          {refus}
        </p>
      )}

      {requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      ) : !brouillons ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes brouillons.</p>
          <button
            type="button"
            onClick={() => void requete.refetch()}
            className={`inline-flex min-h-11 items-center rounded-full bg-brand-600 px-4 font-bold text-white ${focus}`}
          >
            Réessayer
          </button>
        </div>
      ) : brouillons.length === 0 ? (
        <p className={`${carte} m-0 p-5 text-loam-700`} data-testid="brouillons-vide">
          Aucun brouillon. Quand tu écris un message ou un document sans le publier, il t'attend ici.
        </p>
      ) : (
        <>
          {brouillons.length > 1 && (
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor={idFiltre} className="text-sm font-bold text-loam-800">
                Chercher dans mes brouillons
              </label>
              <input
                id={idFiltre}
                type="search"
                value={texte}
                onChange={(e) => setTexte(e.target.value)}
                aria-describedby={`${idFiltre}-compte`}
                className={`min-h-11 w-full rounded-xl border border-loam-900/20 bg-white px-3 text-[15px] text-loam-900 ${focus}`}
                data-testid="brouillons-filtre"
              />
              <p id={`${idFiltre}-compte`} className="m-0 text-sm text-loam-600" aria-live="polite">
                {texte.trim()
                  ? `${visibles.length} brouillon${visibles.length > 1 ? "s" : ""} sur ${brouillons.length}`
                  : `${brouillons.length} brouillons`}
              </p>
            </div>
          )}
          {visibles.length === 0 ? (
            <p className="m-0 text-loam-700">Aucun brouillon ne correspond à « {texte.trim()} ».</p>
          ) : (
            <ul className={`${carte} m-0 flex list-none flex-col p-1`} aria-label="Mes brouillons" data-testid="brouillons-liste">
              {visibles.map((b) => {
                const corps = (
                  <>
                    <span className="break-words font-bold text-loam-900 [overflow-wrap:anywhere]">{nom(b)}</span>
                    <span className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-loam-600">
                      <span className={pastille}>{genre(b)}</span>
                      {plusieursHubs && <span className={pastille}>{nomDuHub(b.hub_id)}</span>}
                      <span className="[overflow-wrap:anywhere]">{ou(b)}</span>
                      {!b.v2 && <span>(ancienne version)</span>}
                    </span>
                    {b.extrait && <span className="break-words text-sm text-loam-700 [overflow-wrap:anywhere]">{b.extrait}</span>}
                  </>
                );
                const classesLien = `flex min-h-11 min-w-0 flex-col gap-1 rounded-xl px-2 py-1 no-underline hover:bg-loam-900/5 ${focus}`;
                return (
                  <li key={b.id} className="flex min-w-0 flex-col gap-2 border-b border-loam-900/5 px-2 py-2 last:border-0" data-testid="brouillon">
                    {b.v2 ? (
                      <Link id={lien(b)} to={b.url} className={classesLien}>
                        {corps}
                      </Link>
                    ) : (
                      <a id={lien(b)} href={b.url} className={classesLien}>
                        {corps}
                      </a>
                    )}
                    {b.scheduled && b.publish_at && (
                      <p className="m-0 px-2 text-sm font-bold text-lichen-700">Publication programmée {quand(b.publish_at)}</p>
                    )}
                    {aSupprimer === b.id ? (
                      <ConfirmationEnLigne
                        texte={`Supprimer « ${nom(b)} » ? Ce brouillon disparaît pour de bon.`}
                        libelle="Supprimer"
                        danger
                        envoi={supprimer.isPending}
                        nommeeParLaQuestion
                        testId="confirmer-supprimer-brouillon"
                        onConfirmer={() => confirmerSuppression(b)}
                        onAnnuler={() => {
                          setASupprimer(null);
                          focaliser(idSupprimer(b));
                        }}
                      />
                    ) : (
                      <div className="flex flex-wrap gap-2 px-2">
                        {b.scheduled && (
                          <button
                            type="button"
                            onClick={() => deprogrammerBrouillon(b)}
                            aria-disabled={deprogrammer.isPending}
                            aria-label={`Ne plus programmer « ${nom(b)} »`}
                            className={secondaire}
                          >
                            Ne plus programmer
                          </button>
                        )}
                        <button
                          id={idSupprimer(b)}
                          type="button"
                          onClick={() => setASupprimer(b.id)}
                          aria-label={`Supprimer « ${nom(b)} »`}
                          className={`${secondaire} hover:text-danger-700`}
                        >
                          Supprimer
                        </button>
                      </div>
                    )}
                  </li>
                );
              })}
            </ul>
          )}
        </>
      )}
      <p className="m-0 text-sm text-loam-600">
        Pour faire relire un brouillon avant de le publier, partage-le depuis{" "}
        <a href="/drafts" className={`font-bold text-brand-700 underline ${focus}`}>
          les brouillons de l'ancienne version
        </a>
        .
      </p>
    </div>
  );
}
