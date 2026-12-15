import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../api/client";
import { useDeprogrammerBrouillon, useMesBrouillons, usePartagerBrouillon, usePublierBrouillon, useSupprimerBrouillon, type MonBrouillon } from "../api/myDrafts";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { dateLongue, heure, jourDe } from "../lib/dates";
import { ConfirmationEnLigne } from "../ui/ConfirmationEnLigne";
import { Breadcrumb } from "../ui/Navigation";
import { carte, focus } from "./academy/CadreAcademy";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Mes brouillons » (v2), d'après la v1 `/drafts` : mes messages et documents
// pas encore publiés, tous hubs fusionnés, le plus récent d'abord. Chacun se
// rouvre dans le composeur v2 de son genre quand il existe (v2: true), sinon
// dans l'éditeur v1 (y compris quand son corps porte ce que l'éditeur React
// ne relit pas : pièce jointe, filet, tableau…). Comme en v1, chaque ligne se
// continue, se publie (`Draft#publish!`) ou se supprime ; un brouillon
// programmé se déprogramme (il reste alors un brouillon). Le partage pour
// relecture se demande ici (le lien se copie, il s'ouvre en React). Seule la
// page « Nouveau brouillon » (sans destination) et la reprise d'un brouillon
// sans destination ont leur page ici (`/brouillons/nouveau`, `/brouillons/:id`).

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const nom = (b: MonBrouillon) => b.title?.trim() || (b.kind === "message" ? "Message sans titre" : "Document sans titre");
const genre = (b: MonBrouillon) => (b.kind === "message" ? "Message" : "Document");
const ou = (b: MonBrouillon) => (b.destination ? [b.destination.project, b.destination.place].filter(Boolean).join(" › ") : "Sans destination");
const quand = (iso: string) => {
  const jour = dateLongue(jourDe(iso));
  return `le ${jour.charAt(0).toLowerCase()}${jour.slice(1)} à ${heure(iso)}`;
};

const pastille = "inline-flex items-center rounded-full bg-encre/5 px-2 py-0.5 text-xs font-bold text-encre-douce";
const secondaire = `inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

export function MesBrouillons() {
  const requete = useMesBrouillons();
  const supprimer = useSupprimerBrouillon();
  const deprogrammer = useDeprogrammerBrouillon();
  const publier = usePublierBrouillon();
  const partager = usePartagerBrouillon();
  const [texte, setTexte] = useState("");
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus, refusKey] = useAlertText();
  const [lienACopier, setLienACopier] = useState<string | null>(null);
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
  const idPublier = (b: MonBrouillon) => `brouillon-${b.id}-publier`;
  const idPartager = (b: MonBrouillon) => `brouillon-${b.id}-partager`;

  // La ligne va disparaître : le focus ira au brouillon voisin, sinon au
  // filtre (affiché à partir de deux brouillons), sinon au titre.
  const apresDisparition = (b: MonBrouillon) => {
    const i = visibles.findIndex((x) => x.id === b.id);
    const voisin = visibles[i + 1] ?? visibles[i - 1];
    return voisin ? lien(voisin) : brouillons && brouillons.length - 1 > 1 ? idFiltre : "";
  };

  // « Publier », comme en v1 : un geste, sans confirmation ; les refus de
  // `drafts#publish` se disent tels quels.
  const publierBrouillon = (b: MonBrouillon) => {
    if (publier.isPending) return;
    const apres = apresDisparition(b);
    publier.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefus(null);
          annoncer(`« ${nom(b)} » est publié.`);
          focaliser(apres);
        },
        onError: (x) => {
          annoncer("");
          const code = x instanceof ApiError ? x.code : null;
          if (x instanceof ApiError && x.status === 404) {
            setRefus("Ce brouillon n'existe plus.");
            focaliser(apres);
            return;
          }
          setRefus(
            code === "needs_destination"
              ? "Ce brouillon n'a pas de destination : ouvre-le pour en choisir une."
              : code === "destination_gone"
                ? "Sa destination ne t'est plus accessible : le brouillon est gardé."
                : x instanceof ApiError && x.status === 403
                  ? "Tu ne peux pas publier dans cette destination."
                  : "Le brouillon n'a pas pu être publié. Réessaie dans un instant.",
          );
          focaliser(idPublier(b));
        },
      },
    );
  };

  const adresse = (chemin: string) => `${window.location.origin}${chemin}`;

  // « Partager pour relecture » : le lien naît sur ce geste (le même est
  // redonné ensuite), puis se copie. Le focus reste sur le bouton, devenu
  // « Copier le lien ».
  const copier = async (b: MonBrouillon, chemin: string) => {
    try {
      await navigator.clipboard.writeText(adresse(chemin));
      setRefus(null);
      setLienACopier(null);
      annoncer(`Le lien de relecture de « ${nom(b)} » est copié.`);
    } catch {
      annoncer("");
      setLienACopier(adresse(chemin));
      setRefus("Le lien n'a pas pu être copié : sélectionne-le dans le champ ci-dessous.");
    }
    focaliser(idPartager(b));
  };
  const partagerBrouillon = (b: MonBrouillon) => {
    if (partager.isPending) return;
    partager.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: (r) => {
          setRefus(null);
          void copier(b, new URL(r.url).pathname + new URL(r.url).search);
        },
        onError: (x) => {
          annoncer("");
          setRefus(
            x instanceof ApiError && x.status === 404
              ? "Ce brouillon n'existe plus."
              : "Le lien de relecture n'a pas pu être créé. Réessaie dans un instant.",
          );
          focaliser(idPartager(b));
        },
      },
    );
  };

  const confirmerSuppression = (b: MonBrouillon) => {
    if (supprimer.isPending) return;
    const apres = apresDisparition(b);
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
      <Breadcrumb items={[{ libelle: "Mes brouillons" }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Mes brouillons
      </h1>
      <p role="status" className="m-0 text-[15px] font-bold text-ton-succes empty:sr-only" data-testid="brouillons-annonce">
        {annonce}
      </p>
      {refus && (
        <p key={refusKey} role="alert" className="m-0 font-bold text-alerte">
          {refus}
        </p>
      )}
      {lienACopier && (
        <input
          readOnly
          value={lienACopier}
          aria-label="Lien de relecture à copier"
          onFocus={(e) => e.currentTarget.select()}
          className="min-h-11 w-full max-w-xl rounded-lg border border-filet-champ bg-white px-3 text-sm text-encre"
          data-testid="lien-a-copier"
        />
      )}

      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !brouillons ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes brouillons.</p>
          <button
            type="button"
            onClick={() => void requete.refetch()}
            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white ${focus}`}
          >
            Réessayer
          </button>
        </div>
      ) : brouillons.length === 0 ? (
        <p className={`${carte} m-0 p-5 text-encre-douce`} data-testid="brouillons-vide">
          Aucun brouillon. Quand tu écris un message ou un document sans le publier, il t'attend ici.
        </p>
      ) : (
        <>
          {brouillons.length > 1 && (
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor={idFiltre} className="text-sm font-bold text-encre">
                Chercher dans mes brouillons
              </label>
              <input
                id={idFiltre}
                type="search"
                value={texte}
                onChange={(e) => setTexte(e.target.value)}
                aria-describedby={`${idFiltre}-compte`}
                className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
                data-testid="brouillons-filtre"
              />
              <p id={`${idFiltre}-compte`} className="m-0 text-sm text-texte-discret" aria-live="polite">
                {texte.trim()
                  ? `${visibles.length} brouillon${visibles.length > 1 ? "s" : ""} sur ${brouillons.length}`
                  : `${brouillons.length} brouillons`}
              </p>
            </div>
          )}
          {visibles.length === 0 ? (
            <p className="m-0 text-encre-douce">Aucun brouillon ne correspond à « {texte.trim()} ».</p>
          ) : (
            <ul className={`${carte} m-0 flex list-none flex-col p-1`} aria-label="Mes brouillons" data-testid="brouillons-liste">
              {visibles.map((b) => {
                const corps = (
                  <>
                    <span className="break-words font-bold text-encre [overflow-wrap:anywhere]">{nom(b)}</span>
                    <span className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
                      <span className={pastille}>{genre(b)}</span>
                      {plusieursHubs && <span className={pastille}>{nomDuHub(b.hub_id)}</span>}
                      <span className="[overflow-wrap:anywhere]">{ou(b)}</span>
                    </span>
                    {b.extrait && <span className="break-words text-sm text-encre-douce [overflow-wrap:anywhere]">{b.extrait}</span>}
                  </>
                );
                const classesLien = `flex min-h-11 min-w-0 flex-col gap-1 rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`;
                return (
                  <li key={b.id} className="flex min-w-0 flex-col gap-2 border-b border-encre/5 px-2 py-2 last:border-0" data-testid="brouillon">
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
                      <p className="m-0 px-2 text-sm font-bold text-ton-succes">Publication programmée {quand(b.publish_at)}</p>
                    )}
                    {b.share_url && (
                      <p className="m-0 break-all px-2 text-sm text-texte-discret" data-testid="brouillon-lien">
                        Lien de relecture : {adresse(b.share_url)}
                      </p>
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
                        {b.destination && (
                          <button
                            id={idPublier(b)}
                            type="button"
                            onClick={() => publierBrouillon(b)}
                            aria-disabled={publier.isPending || undefined}
                            aria-label={`Publier « ${nom(b)} »`}
                            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white aria-disabled:opacity-60 ${focus}`}
                          >
                            Publier
                          </button>
                        )}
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
                          className={`${secondaire} hover:text-alerte`}
                        >
                          Supprimer
                        </button>
                        <button
                          id={idPartager(b)}
                          type="button"
                          onClick={() => (b.share_url ? void copier(b, b.share_url) : partagerBrouillon(b))}
                          aria-disabled={partager.isPending || undefined}
                          aria-label={`${b.share_url ? "Copier le lien de relecture de" : "Partager pour relecture"} « ${nom(b)} »`}
                          className={secondaire}
                        >
                          {b.share_url ? "Copier le lien de relecture" : "Partager pour relecture"}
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
      <p className="m-0 text-sm text-texte-discret">
        Un brouillon sans destination s'écrit dans{" "}
        <Link to="/brouillons/nouveau" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Nouveau brouillon
        </Link>
      </p>
    </div>
  );
}
