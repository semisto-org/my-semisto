import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import { bookmarkMeta, useBookmarks, useRemoveBookmark, type Bookmark } from "../api/bookmarks";
import { ApiError } from "../api/client";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { openRecording } from "../lib/v1";
import { Breadcrumb } from "../ui/Navigation";
import { card as cardClass, focus } from "./academy/AcademyLayout";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// « Signets » (v2), d'après la v1 `/my/bookmarks` : ce que j'ai mis en signet
// dans ce hub, le plus récent d'abord. Chaque ligne mène à l'élément lui-même
// (jamais à son projet, défaut #1040), et se retire d'un geste. La liste se
// filtre en tapant (toute liste dynamique se cherche).

const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const name = (b: Bookmark) => b.title?.trim() || b.type_label;

export function Bookmarks() {
  const query = useBookmarks();
  const remove = useRemoveBookmark();
  const [text, setText] = useState("");
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal, refusalKey] = useAlertText();
  const h1 = useRef<HTMLHeadingElement>(null);
  const [target, setTarget] = useState<{ id: string; n: number } | null>(null);
  const filterId = useId();
  useFocusToArrival(query.data ? "signets" : null, h1);

  // Le focus suit le retrait, dans un effet (la ligne voisine existe alors).
  useEffect(() => {
    if (!target) return;
    (document.getElementById(target.id) ?? h1.current)?.focus();
  }, [target]);

  const bookmarks = query.data;
  const visible = useMemo(() => {
    if (!bookmarks) return [];
    const searched = withoutAccents(text.trim());
    if (!searched) return bookmarks;
    return bookmarks.filter((b) => withoutAccents(`${name(b)} ${bookmarkMeta(b)}`).includes(searched));
  }, [bookmarks, text]);

  const link = (b: Bookmark) => `signet-${b.bookmark_id}`;
  const removeBookmark = (b: Bookmark) => {
    if (remove.isPending) return;
    // La ligne va disparaître (retirée, ou introuvable et relue) : le focus ira au
    // signet voisin, sinon au filtre, sinon au titre. Calculé AVANT l'envoi.
    const i = visible.findIndex((x) => x.bookmark_id === b.bookmark_id);
    const neighbour = visible[i + 1] ?? visible[i - 1];
    // Le filtre ne s'affiche qu'à partir de deux signets : il faut qu'il en reste deux APRÈS le retrait.
    const after = neighbour ? link(neighbour) : bookmarks && bookmarks.length - 1 > 1 ? filterId : "";
    const moveFocus = () => setTarget((c) => ({ id: after, n: (c?.n ?? 0) + 1 }));
    remove.mutate(b.bookmark_id, {
      onSuccess: () => {
        setRefusal(null);
        announce(`« ${name(b)} » est retiré de tes signets.`);
        moveFocus();
      },
      onError: (x) => {
        // L'annonce d'un retrait précédent ne doit pas rester à côté de l'alerte.
        announce("");
        if (x instanceof ApiError && x.status === 404) {
          // L'élément n'existe plus : la liste se relit et sa ligne s'en va avec son bouton.
          setRefusal("Ce signet n'existe plus.");
          moveFocus();
        } else {
          setRefusal("Le signet n'a pas pu être retiré. Réessaie dans un instant.");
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
        {announcement}
      </p>
      {refusal && (
        <p key={refusalKey} role="alert" className="m-0 font-bold text-alerte">
          {refusal}
        </p>
      )}

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !bookmarks ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes signets.</p>
          <button
            type="button"
            onClick={() => void query.refetch()}
            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white ${focus}`}
          >
            Réessayer
          </button>
        </div>
      ) : bookmarks.length === 0 ? (
        <p className={`${cardClass} m-0 p-5 text-encre-douce`} data-testid="signets-vide">
          Aucun signet. Pose-en un sur un message, une tâche, un mail ou un contact : il t'attendra ici.
        </p>
      ) : (
        <>
          {bookmarks.length > 1 && (
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor={filterId} className="text-sm font-bold text-encre">
                Chercher dans mes signets
              </label>
              <input
                id={filterId}
                type="search"
                value={text}
                onChange={(e) => setText(e.target.value)}
                aria-describedby={`${filterId}-compte`}
                className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
                data-testid="signets-filtre"
              />
              <p id={`${filterId}-compte`} className="m-0 text-sm text-texte-discret" aria-live="polite">
                {text.trim() ? `${visible.length} signet${visible.length > 1 ? "s" : ""} sur ${bookmarks.length}` : `${bookmarks.length} signets`}
              </p>
            </div>
          )}
          {visible.length === 0 ? (
            <p className="m-0 text-encre-douce">Aucun signet ne correspond à « {text.trim()} ».</p>
          ) : (
            <ul className={`${cardClass} m-0 flex list-none flex-col p-1`} aria-label="Mes signets" data-testid="signets-liste">
              {visible.map((b) => (
                <li key={b.bookmark_id} className="flex min-w-0 items-center gap-2 border-b border-encre/5 px-2 py-1 last:border-0" data-testid="signet">
                  {b.lien ? (
                    <Link
                      id={link(b)}
                      to={b.lien}
                      className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`}
                    >
                      <span className="break-words font-bold text-encre">{name(b)}</span>
                      <span className="text-sm text-texte-discret">{bookmarkMeta(b, !!b.title?.trim())}</span>
                    </Link>
                  ) : (
                    <a
                      id={link(b)}
                      href={openRecording(b.id)}
                      className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`}
                    >
                      <span className="break-words font-bold text-encre">{name(b)}</span>
                      <span className="text-sm text-texte-discret">{bookmarkMeta(b, !!b.title?.trim())}</span>
                    </a>
                  )}
                  <button
                    type="button"
                    onClick={() => removeBookmark(b)}
                    aria-disabled={remove.isPending}
                    aria-label={`Retirer « ${name(b)} » des signets`}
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
