import { useEffect, useId, useRef, useState } from "react";
import { Link } from "react-router";
import type { EverythingItem } from "../api/everything";
import { FUSEAU } from "../lib/dates";
import { useOuvrirVisionneuse } from "./messagerie/Pieces";
import { focus } from "./academy/CadreAcademy";
import { Lien } from "./ToutLien";

// Une ligne de « Tout » > Fichiers, d'après la carte du coffre de la v1
// (`vaults/_upload_card`, `_document_card`, `_cloud_link_card`, `_item_menu`) :
// la vignette qui ouvre l'aperçu en place (image ou PDF, la visionneuse de la
// Messagerie : flèches, Échap, téléchargement), le titre qui mène à la page de
// l'élément, la légende, et le menu ••• : Ouvrir, Modifier (document : son
// éditeur ; lien : sa page, où « Modifier ce lien » se fait en place),
// Télécharger. La couleur n'est offerte à aucun des trois : seul un dossier en
// a une, et la v1 ne la proposait ici que si l'élément en portait une.
// Déplacer, copier, archiver, corbeille : sur la page de l'élément.
// Modifier : un document dont l'outil n'a pas de page React (lien v1) n'offre pas
// « Modifier » ici ; il s'ouvre par « Ouvrir », où la v1 le propose.

const taille = (octets: number) => (octets >= 1_048_576 ? `${(octets / 1_048_576).toFixed(1).replace(".", ",")} Mo` : `${Math.max(1, Math.round(octets / 1024))} Ko`);

const menuItem = `flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm text-encre no-underline hover:bg-survol-liste ${focus}`;
const vignetteClasse = "flex h-11 w-11 flex-none items-center justify-center overflow-hidden rounded-lg border border-encre/10 bg-fond-vide text-texte-discret";

export function LigneFichier({ item }: { item: EverythingItem }) {
  const f = item.fichier;
  const ouvrir = useOuvrirVisionneuse();
  const nom = item.title?.trim() || item.type_label;
  const panneau = useId();
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const boite = useRef<HTMLDivElement>(null);

  // Un clic ou le focus hors du menu le referme.
  useEffect(() => {
    if (!ouvert) return;
    const dehors = (e: MouseEvent) => {
      if (boite.current && !boite.current.contains(e.target as Node)) setOuvert(false);
    };
    document.addEventListener("mousedown", dehors);
    return () => document.removeEventListener("mousedown", dehors);
  }, [ouvert]);

  if (!f) return null;
  const apercu = f.apercu && f.url_apercu && ouvrir ? f.apercu : null;
  const contenuVignette = f.vignette ? (
    <img src={f.vignette} alt="" loading="lazy" className="h-full w-full object-cover" data-testid="tout-vignette" />
  ) : (
    <span aria-hidden="true" data-testid="tout-vignette-repli">
      {f.genre === "document" ? "📄" : f.genre === "lien" ? "↗" : "📎"}
    </span>
  );
  const modifier = f.peut_ecrire && "app" in item.lien && f.genre !== "upload" ? (f.genre === "document" ? `${item.lien.app}/modifier` : item.lien.app) : null;

  const fermer = () => {
    setOuvert(false);
    declencheur.current?.focus();
  };

  return (
    <li className="min-w-0 border-b border-encre/5 last:border-0" data-testid="tout-ligne" data-type={item.type}>
      <div className="flex min-w-0 items-center gap-3 px-3 py-2">
        {apercu ? (
          <button
            type="button"
            data-fichier={item.id}
            onClick={(e) => ouvrir?.(item.id, e.currentTarget)}
            aria-label={`Aperçu rapide de ${nom}`}
            className={`${vignetteClasse} cursor-zoom-in hover:opacity-80 ${focus}`}
            data-testid="tout-apercu"
          >
            {contenuVignette}
          </button>
        ) : (
          <span className={vignetteClasse}>{contenuVignette}</span>
        )}
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <Lien lien={item.lien} className={`inline-flex min-h-11 min-w-0 items-center font-bold text-encre no-underline hover:underline ${focus}`}>
            <span className="[overflow-wrap:anywhere]">{nom}</span>
          </Lien>
          {f.legende && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{f.legende}</span>}
          {f.genre === "lien" && f.adresse && <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">{f.adresse}</span>}
          <span className="text-sm text-texte-discret [overflow-wrap:anywhere]" data-testid="tout-provenance">
            {[item.title?.trim() ? item.type_label : null, f.genre === "lien" ? f.service : null, f.taille ? taille(f.taille) : null, item.project.name, item.holder, item.creator.name, new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: FUSEAU }).format(new Date(item.created_at))]
              .filter(Boolean)
              .join(" · ")}
          </span>
        </div>
        {f.peut_ecrire && (
          <div
            ref={boite}
            className="relative flex-none"
            onBlur={(e) => {
              // Le focus sort de la boîte (Tab, Maj+Tab) : le menu se referme, sans reprendre le focus.
              if (ouvert && !(e.relatedTarget instanceof Node && e.currentTarget.contains(e.relatedTarget))) setOuvert(false);
            }}
            onKeyDown={(e) => {
              if (e.key === "Escape" && ouvert) {
                e.preventDefault();
                fermer();
              }
            }}
          >
            <button
              ref={declencheur}
              type="button"
              aria-expanded={ouvert}
              aria-controls={panneau}
              aria-label={`Actions sur ${nom}`}
              onClick={() => setOuvert((o) => !o)}
              className={`inline-flex h-11 w-11 items-center justify-center rounded-full text-encre-douce hover:bg-survol-liste ${focus}`}
              data-testid="tout-menu"
            >
              <span aria-hidden="true">•••</span>
            </button>
            <div id={panneau} role="group" aria-label={`Actions sur ${nom}`} hidden={!ouvert} className="absolute right-0 z-10 mt-1 w-56 rounded-xl border border-encre/10 bg-white p-1 shadow-lg">
              <Lien lien={item.lien} className={menuItem}>
                Ouvrir
              </Lien>
              {modifier && (
                <Link to={modifier} className={menuItem} data-testid="tout-modifier">
                  Modifier
                </Link>
              )}
              {f.url_telechargement && (
                <a href={f.url_telechargement} download={f.nom} className={menuItem} data-testid="tout-telecharger">
                  Télécharger
                </a>
              )}
            </div>
          </div>
        )}
      </div>
    </li>
  );
}
