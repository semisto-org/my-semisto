import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import { useBookmarks, useRemoveBookmark, type Bookmark } from "../api/bookmarks";
import { ApiError } from "../api/client";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { ouvrirRecording } from "../lib/v1";
import { Breadcrumb } from "../ui/Navigation";
import { carte, focus } from "./academy/CadreAcademy";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Signets » (v2), d'après la v1 `/my/bookmarks` : ce que j'ai mis en signet
// dans ce hub, le plus récent d'abord. Chaque ligne mène à l'élément lui-même
// (jamais à son projet, défaut #1040), et se retire d'un geste. La liste se
// filtre en tapant (toute liste dynamique se cherche).

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const nom = (b: Bookmark) => b.title?.trim() || b.type_label;

export function Signets() {
  const requete = useBookmarks();
  const retirer = useRemoveBookmark();
  const [texte, setTexte] = useState("");
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus, refusKey] = useAlertText();
  const h1 = useRef<HTMLHeadingElement>(null);
  const [cible, setCible] = useState<{ id: string; n: number } | null>(null);
  const idFiltre = useId();
  useFocusALArrivee(requete.data ? "signets" : null, h1);

  // Le focus suit le retrait, dans un effet (la ligne voisine existe alors).
  useEffect(() => {
    if (!cible) return;
    (document.getElementById(cible.id) ?? h1.current)?.focus();
  }, [cible]);

  const signets = requete.data;
  const visibles = useMemo(() => {
    if (!signets) return [];
    const cherche = sansAccents(texte.trim());
    if (!cherche) return signets;
    return signets.filter((b) => sansAccents(`${nom(b)} ${b.type_label} ${b.project ?? ""}`).includes(cherche));
  }, [signets, texte]);

  const lien = (b: Bookmark) => `signet-${b.id}`;
  const retirerSignet = (b: Bookmark) => {
    if (retirer.isPending) return;
    // La ligne va disparaître (retirée, ou introuvable et relue) : le focus ira au
    // signet voisin, sinon au filtre, sinon au titre. Calculé AVANT l'envoi.
    const i = visibles.findIndex((x) => x.id === b.id);
    const voisin = visibles[i + 1] ?? visibles[i - 1];
    // Le filtre ne s'affiche qu'à partir de deux signets : il faut qu'il en reste deux APRÈS le retrait.
    const apres = voisin ? lien(voisin) : signets && signets.length - 1 > 1 ? idFiltre : "";
    const deplacerLeFocus = () => setCible((c) => ({ id: apres, n: (c?.n ?? 0) + 1 }));
    retirer.mutate(b.id, {
      onSuccess: () => {
        setRefus(null);
        annoncer(`« ${nom(b)} » est retiré de tes signets.`);
        deplacerLeFocus();
      },
      onError: (x) => {
        // L'annonce d'un retrait précédent ne doit pas rester à côté de l'alerte.
        annoncer("");
        if (x instanceof ApiError && x.status === 404) {
          // L'élément n'existe plus : la liste se relit et sa ligne s'en va avec son bouton.
          setRefus("Ce signet n'existe plus.");
          deplacerLeFocus();
        } else {
          setRefus("Le signet n'a pas pu être retiré. Réessaie dans un instant.");
        }
      },
    });
  };

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <Breadcrumb items={[{ libelle: "Signets" }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
        Signets
      </h1>
      <p role="status" className="m-0 text-[15px] font-bold text-ton-succes empty:sr-only" data-testid="signets-annonce">
        {annonce}
      </p>
      {refus && (
        <p key={refusKey} role="alert" className="m-0 font-bold text-alerte">
          {refus}
        </p>
      )}

      {requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !signets ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes signets.</p>
          <button
            type="button"
            onClick={() => void requete.refetch()}
            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white ${focus}`}
          >
            Réessayer
          </button>
        </div>
      ) : signets.length === 0 ? (
        <p className={`${carte} m-0 p-5 text-encre-douce`} data-testid="signets-vide">
          Aucun signet. Pose-en un depuis le menu ••• d'un message, d'une tâche ou d'un commentaire : il t'attendra ici.
        </p>
      ) : (
        <>
          {signets.length > 1 && (
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor={idFiltre} className="text-sm font-bold text-encre">
                Chercher dans mes signets
              </label>
              <input
                id={idFiltre}
                type="search"
                value={texte}
                onChange={(e) => setTexte(e.target.value)}
                aria-describedby={`${idFiltre}-compte`}
                className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
                data-testid="signets-filtre"
              />
              <p id={`${idFiltre}-compte`} className="m-0 text-sm text-texte-discret" aria-live="polite">
                {texte.trim() ? `${visibles.length} signet${visibles.length > 1 ? "s" : ""} sur ${signets.length}` : `${signets.length} signets`}
              </p>
            </div>
          )}
          {visibles.length === 0 ? (
            <p className="m-0 text-encre-douce">Aucun signet ne correspond à « {texte.trim()} ».</p>
          ) : (
            <ul className={`${carte} m-0 flex list-none flex-col p-1`} aria-label="Mes signets" data-testid="signets-liste">
              {visibles.map((b) => (
                <li key={b.id} className="flex min-w-0 items-center gap-2 border-b border-encre/5 px-2 py-1 last:border-0" data-testid="signet">
                  {b.lien ? (
                    <Link
                      id={lien(b)}
                      to={b.lien}
                      className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`}
                    >
                      <span className="break-words font-bold text-encre">{nom(b)}</span>
                      <span className="text-sm text-texte-discret">{[b.title?.trim() ? b.type_label : null, b.project].filter(Boolean).join(" · ")}</span>
                    </Link>
                  ) : (
                    <a
                      id={lien(b)}
                      href={ouvrirRecording(b.id)}
                      className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`}
                    >
                      <span className="break-words font-bold text-encre">{nom(b)}</span>
                      <span className="text-sm text-texte-discret">{[b.title?.trim() ? b.type_label : null, b.project].filter(Boolean).join(" · ")}</span>
                    </a>
                  )}
                  <button
                    type="button"
                    onClick={() => retirerSignet(b)}
                    aria-disabled={retirer.isPending}
                    aria-label={`Retirer « ${nom(b)} » des signets`}
                    className={`inline-flex h-11 min-w-11 flex-none items-center justify-center rounded-full px-3 text-sm font-bold text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste hover:text-alerte aria-disabled:opacity-60 ${focus}`}
                  >
                    Retirer
                  </button>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </div>
  );
}
