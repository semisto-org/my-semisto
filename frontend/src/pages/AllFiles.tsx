import { useEffect, useId, useRef, useState } from "react";
import { Link } from "react-router";
import type { EverythingItem } from "../api/everything";
import { TIMEZONE } from "../lib/dates";
import { useOpenViewer } from "./messaging/Records";
import { focus } from "./academy/AcademyLayout";
import { AppLink } from "./AllLinks";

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

const size = (bytes: number) => (bytes >= 1_048_576 ? `${(bytes / 1_048_576).toFixed(1).replace(".", ",")} Mo` : `${Math.max(1, Math.round(bytes / 1024))} Ko`);

const menuItem = `flex min-h-11 w-full items-center gap-2 rounded-lg px-3 text-left text-sm text-encre no-underline hover:bg-survol-liste ${focus}`;
const classeThumbnailClass = "flex h-11 w-11 flex-none items-center justify-center overflow-hidden rounded-lg border border-encre/10 bg-fond-vide text-texte-discret";

export function FileRow({ item }: { item: EverythingItem }) {
  const f = item.fichier;
  const open = useOpenViewer();
  const name = item.title?.trim() || item.type_label;
  const panel = useId();
  const [isOpen, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const box = useRef<HTMLDivElement>(null);

  // Un clic ou le focus hors du menu le referme.
  useEffect(() => {
    if (!isOpen) return;
    const outside = (e: MouseEvent) => {
      if (box.current && !box.current.contains(e.target as Node)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [isOpen]);

  if (!f) return null;
  const preview = f.apercu && f.url_apercu && open ? f.apercu : null;
  const thumbnailContent = f.vignette ? (
    <img src={f.vignette} alt="" loading="lazy" className="h-full w-full object-cover" data-testid="tout-vignette" />
  ) : (
    <span aria-hidden="true" data-testid="tout-vignette-repli">
      {f.genre === "document" ? "📄" : f.genre === "lien" ? "↗" : "📎"}
    </span>
  );
  const edit = f.peut_ecrire && "app" in item.lien && f.genre !== "upload" ? (f.genre === "document" ? `${item.lien.app}/edit` : item.lien.app) : null;

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };

  return (
    <li className="min-w-0 border-b border-encre/5 last:border-0" data-testid="tout-ligne" data-type={item.type}>
      <div className="flex min-w-0 items-center gap-3 px-3 py-2">
        {preview ? (
          <button
            type="button"
            data-file={item.id}
            onClick={(e) => open?.(item.id, e.currentTarget)}
            aria-label={`Aperçu rapide de ${name}`}
            className={`${classeThumbnailClass} cursor-zoom-in hover:opacity-80 ${focus}`}
            data-testid="tout-apercu"
          >
            {thumbnailContent}
          </button>
        ) : (
          <span className={classeThumbnailClass}>{thumbnailContent}</span>
        )}
        <div className="flex min-w-0 flex-1 flex-col gap-0.5">
          <AppLink lien={item.lien} className={`inline-flex min-h-11 min-w-0 items-center font-bold text-encre no-underline hover:underline ${focus}`}>
            <span className="[overflow-wrap:anywhere]">{name}</span>
          </AppLink>
          {f.legende && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{f.legende}</span>}
          {f.genre === "lien" && f.adresse && <span className="text-sm text-texte-discret [overflow-wrap:anywhere]">{f.adresse}</span>}
          <span className="text-sm text-texte-discret [overflow-wrap:anywhere]" data-testid="tout-provenance">
            {[item.title?.trim() ? item.type_label : null, f.genre === "lien" ? f.service : null, f.taille ? size(f.taille) : null, item.project.name, item.holder, item.creator.name, new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: TIMEZONE }).format(new Date(item.created_at))]
              .filter(Boolean)
              .join(" · ")}
          </span>
        </div>
        {f.peut_ecrire && (
          <div
            ref={box}
            className="relative flex-none"
            onBlur={(e) => {
              // Le focus sort de la boîte (Tab, Maj+Tab) : le menu se referme, sans reprendre le focus.
              if (isOpen && !(e.relatedTarget instanceof Node && e.currentTarget.contains(e.relatedTarget))) setOpen(false);
            }}
            onKeyDown={(e) => {
              if (e.key === "Escape" && isOpen) {
                e.preventDefault();
                close();
              }
            }}
          >
            <button
              ref={trigger}
              type="button"
              aria-expanded={isOpen}
              aria-controls={panel}
              aria-label={`Actions sur ${name}`}
              onClick={() => setOpen((o) => !o)}
              className={`inline-flex h-11 w-11 items-center justify-center rounded-full text-encre-douce hover:bg-survol-liste ${focus}`}
              data-testid="tout-menu"
            >
              <span aria-hidden="true">•••</span>
            </button>
            <div id={panel} role="group" aria-label={`Actions sur ${name}`} hidden={!isOpen} className="absolute right-0 z-10 mt-1 w-56 rounded-xl border border-encre/10 bg-white p-1 shadow-lg">
              <AppLink lien={item.lien} className={menuItem}>
                Ouvrir
              </AppLink>
              {edit && (
                <Link to={edit} className={menuItem} data-testid="tout-modifier">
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
