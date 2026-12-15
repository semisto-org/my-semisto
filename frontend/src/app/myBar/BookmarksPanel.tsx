import { Link } from "react-router";
import { useBookmarks } from "../../api/bookmarks";
import { ouvrirRecording } from "../../lib/v1";
import { meta, row } from "./Panel";

// « Signets » of the My Bar: my bookmarks of the current hub, most recent first
// (GET /my/bookmarks, the « Signets » screen); each one opens its React page when
// LienV2 knows one, otherwise the /ouvrir door.
const SHOWN = 8;

export function BookmarksPanel() {
  const bookmarks = useBookmarks();
  if (bookmarks.isPending) return <p className={`${meta} mt-3`}>Chargement…</p>;
  if (bookmarks.isError)
    return (
      <p role="alert" className="m-0 mt-3 text-sm text-ton-erreur">
        Impossible de charger tes signets.
      </p>
    );
  if (bookmarks.data.length === 0) return <p className="m-0 mt-3 text-courant text-texte-discret">Aucun signet pour l'instant. Le marque-page d'un message ou d'un document le garde ici.</p>;
  const rest = bookmarks.data.length - SHOWN;
  return (
    <>
      <ul className="m-0 mt-2 list-none p-0">
        {bookmarks.data.slice(0, SHOWN).map((b) => (
          <li key={b.id}>
            {b.lien ? (
              <Link to={b.lien} className={row}>
                <span className="min-w-0 flex-1">
                  <b className="block truncate text-courant font-bold">{b.title || b.type_label}</b>
                  <small className={meta}>{[b.type_label, b.project].filter(Boolean).join(" · ")}</small>
                </span>
              </Link>
            ) : (
              <a href={ouvrirRecording(b.id)} className={row}>
                <span className="min-w-0 flex-1">
                  <b className="block truncate text-courant font-bold">{b.title || b.type_label}</b>
                  <small className={meta}>{[b.type_label, b.project].filter(Boolean).join(" · ")}</small>
                </span>
              </a>
            )}
          </li>
        ))}
      </ul>
      {rest > 0 && <p className={`${meta} mt-2 px-2.5`}>{rest === 1 ? "Et un autre dans « Signets »." : `Et ${rest} autres dans « Signets ».`}</p>}
    </>
  );
}
