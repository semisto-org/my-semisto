import { useEffect, useId, useMemo, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../api/client";
import { useUnscheduleDraft, useMyDrafts, useShareDraft, usePublishDraft, useDeleteDraft, type MyDraft } from "../api/myDrafts";
import { useAlertText, useAnnouncer } from "../lib/announce";
import { longDate, hour, dayOf } from "../lib/dates";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Breadcrumb } from "../ui/Navigation";
import { card as cardClass, focus } from "./academy/AcademyLayout";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// « Mes brouillons » (v2), d'après la v1 `/drafts` : mes messages et documents
// pas encore publiés, tous hubs fusionnés, le plus récent d'abord. Chacun se
// rouvre dans le composeur v2 de son genre quand il existe (v2: true), sinon
// dans l'éditeur v1 (y compris quand son corps porte ce que l'éditeur React
// ne relit pas : pièce jointe, filet, tableau…). Comme en v1, chaque ligne se
// continue, se publie (`Draft#publish!`) ou se supprime ; un brouillon
// programmé se déprogramme (il reste alors un brouillon). Le partage pour
// relecture se demande ici (le lien se copie, il s'ouvre en React). Seule la
// page « Nouveau brouillon » (sans destination) et la reprise d'un brouillon
// sans destination ont leur page ici (`/drafts/new`, `/drafts/:id`).

const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const name = (b: MyDraft) => b.title?.trim() || (b.kind === "message" ? "Message sans titre" : "Document sans titre");
const kind = (b: MyDraft) => (b.kind === "message" ? "Message" : "Document");
const either = (b: MyDraft) => (b.destination ? [b.destination.project, b.destination.place].filter(Boolean).join(" › ") : "Sans destination");
const when = (iso: string) => {
  const day = longDate(dayOf(iso));
  return `le ${day.charAt(0).toLowerCase()}${day.slice(1)} à ${hour(iso)}`;
};

const badgeClass = "inline-flex items-center rounded-full bg-encre/5 px-2 py-0.5 text-xs font-bold text-encre-douce";
const secondaryClass = `inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60 ${focus}`;

export function MyDrafts() {
  const query = useMyDrafts();
  const remove = useDeleteDraft();
  const unschedule = useUnscheduleDraft();
  const publish = usePublishDraft();
  const share = useShareDraft();
  const [text, setText] = useState("");
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal, refusalKey] = useAlertText();
  const [linkToCopy, setLinkToCopy] = useState<string | null>(null);
  const [toDelete, setToDelete] = useState<number | null>(null);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [target, setTarget] = useState<{ id: string; n: number } | null>(null);
  const filterId = useId();
  useFocusToArrival(query.data ? "mes-brouillons" : null, h1);

  // Le focus suit le geste, dans un effet (l'élément visé existe alors).
  useEffect(() => {
    if (!target) return;
    (document.getElementById(target.id) ?? h1.current)?.focus();
  }, [target]);
  const focusOn = (id: string) => setTarget((c) => ({ id, n: (c?.n ?? 0) + 1 }));

  const data = query.data;
  const drafts = data?.brouillons;
  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubs = data?.hubs;
  const hubName = (id: number) => hubs?.find((h) => h.id === id)?.name ?? "";

  const visible = useMemo(() => {
    if (!drafts) return [];
    const searched = withoutAccents(text.trim());
    if (!searched) return drafts;
    const hub = (id: number) => hubs?.find((h) => h.id === id)?.name ?? "";
    return drafts.filter((b) => withoutAccents(`${name(b)} ${kind(b)} ${either(b)} ${b.excerpt ?? ""} ${hub(b.hub_id)}`).includes(searched));
  }, [drafts, hubs, text]);

  const link = (b: MyDraft) => `brouillon-${b.id}`;
  const deleteId = (b: MyDraft) => `brouillon-${b.id}-supprimer`;
  const publishId = (b: MyDraft) => `brouillon-${b.id}-publier`;
  const shareId = (b: MyDraft) => `brouillon-${b.id}-partager`;

  // La ligne va disparaître : le focus ira au brouillon voisin, sinon au
  // filtre (affiché à partir de deux brouillons), sinon au titre.
  const afterDisappearance = (b: MyDraft) => {
    const i = visible.findIndex((x) => x.id === b.id);
    const neighbour = visible[i + 1] ?? visible[i - 1];
    return neighbour ? link(neighbour) : drafts && drafts.length - 1 > 1 ? filterId : "";
  };

  // « Publier », comme en v1 : un geste, sans confirmation ; les refus de
  // `drafts#publish` se disent tels quels.
  const publishDraft = (b: MyDraft) => {
    if (publish.isPending) return;
    const after = afterDisappearance(b);
    publish.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefusal(null);
          announce(`« ${name(b)} » est publié.`);
          focusOn(after);
        },
        onError: (x) => {
          announce("");
          const code = x instanceof ApiError ? x.code : null;
          if (x instanceof ApiError && x.status === 404) {
            setRefusal("Ce brouillon n'existe plus.");
            focusOn(after);
            return;
          }
          setRefusal(
            code === "needs_destination"
              ? "Ce brouillon n'a pas de destination : ouvre-le pour en choisir une."
              : code === "destination_gone"
                ? "Sa destination ne t'est plus accessible : le brouillon est gardé."
                : x instanceof ApiError && x.status === 403
                  ? "Tu ne peux pas publier dans cette destination."
                  : "Le brouillon n'a pas pu être publié. Réessaie dans un instant.",
          );
          focusOn(publishId(b));
        },
      },
    );
  };

  const address = (path: string) => `${window.location.origin}${path}`;

  // « Partager pour relecture » : le lien naît sur ce geste (le même est
  // redonné ensuite), puis se copie. Le focus reste sur le bouton, devenu
  // « Copier le lien ».
  const copy = async (b: MyDraft, path: string) => {
    try {
      await navigator.clipboard.writeText(address(path));
      setRefusal(null);
      setLinkToCopy(null);
      announce(`Le lien de relecture de « ${name(b)} » est copié.`);
    } catch {
      announce("");
      setLinkToCopy(address(path));
      setRefusal("Le lien n'a pas pu être copié : sélectionne-le dans le champ ci-dessous.");
    }
    focusOn(shareId(b));
  };
  const shareDraft = (b: MyDraft) => {
    if (share.isPending) return;
    share.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: (r) => {
          setRefusal(null);
          void copy(b, new URL(r.url).pathname + new URL(r.url).search);
        },
        onError: (x) => {
          announce("");
          setRefusal(
            x instanceof ApiError && x.status === 404
              ? "Ce brouillon n'existe plus."
              : "Le lien de relecture n'a pas pu être créé. Réessaie dans un instant.",
          );
          focusOn(shareId(b));
        },
      },
    );
  };

  const confirmDeletion = (b: MyDraft) => {
    if (remove.isPending) return;
    const after = afterDisappearance(b);
    remove.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefusal(null);
          setToDelete(null);
          announce(`« ${name(b)} » est supprimé.`);
          focusOn(after);
        },
        onError: (x) => {
          announce("");
          setToDelete(null);
          if (x instanceof ApiError && x.status === 404) {
            setRefusal("Ce brouillon n'existe plus.");
            focusOn(after);
          } else {
            setRefusal("Le brouillon n'a pas pu être supprimé. Réessaie dans un instant.");
            focusOn(deleteId(b));
          }
        },
      },
    );
  };

  const unscheduleDraft = (b: MyDraft) => {
    if (unschedule.isPending) return;
    unschedule.mutate(
      { id: b.id, hubId: b.hub_id },
      {
        onSuccess: () => {
          setRefusal(null);
          announce(`« ${name(b)} » n'est plus programmé. Il reste dans tes brouillons.`);
          // Le bouton disparaît avec la programmation : le focus va au brouillon.
          focusOn(link(b));
        },
        onError: (x) => {
          announce("");
          setRefusal(
            x instanceof ApiError && x.status === 404
              ? "Ce brouillon n'existe plus."
              : "La programmation n'a pas pu être retirée. Réessaie dans un instant.",
          );
          focusOn(link(b));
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
        {announcement}
      </p>
      {refusal && (
        <p key={refusalKey} role="alert" className="m-0 font-bold text-alerte">
          {refusal}
        </p>
      )}
      {linkToCopy && (
        <input
          readOnly
          value={linkToCopy}
          aria-label="Lien de relecture à copier"
          onFocus={(e) => e.currentTarget.select()}
          className="min-h-11 w-full max-w-xl rounded-lg border border-filet-champ bg-white px-3 text-sm text-encre"
          data-testid="lien-a-copier"
        />
      )}

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : !drafts ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes brouillons.</p>
          <button
            type="button"
            onClick={() => void query.refetch()}
            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white ${focus}`}
          >
            Réessayer
          </button>
        </div>
      ) : drafts.length === 0 ? (
        <p className={`${cardClass} m-0 p-5 text-encre-douce`} data-testid="brouillons-vide">
          Aucun brouillon. Quand tu écris un message ou un document sans le publier, il t'attend ici.
        </p>
      ) : (
        <>
          {drafts.length > 1 && (
            <div className="flex min-w-0 flex-col gap-1">
              <label htmlFor={filterId} className="text-sm font-bold text-encre">
                Chercher dans mes brouillons
              </label>
              <input
                id={filterId}
                type="search"
                value={text}
                onChange={(e) => setText(e.target.value)}
                aria-describedby={`${filterId}-compte`}
                className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
                data-testid="brouillons-filtre"
              />
              <p id={`${filterId}-compte`} className="m-0 text-sm text-texte-discret" aria-live="polite">
                {text.trim()
                  ? `${visible.length} brouillon${visible.length > 1 ? "s" : ""} sur ${drafts.length}`
                  : `${drafts.length} brouillons`}
              </p>
            </div>
          )}
          {visible.length === 0 ? (
            <p className="m-0 text-encre-douce">Aucun brouillon ne correspond à « {text.trim()} ».</p>
          ) : (
            <ul className={`${cardClass} m-0 flex list-none flex-col p-1`} aria-label="Mes brouillons" data-testid="brouillons-liste">
              {visible.map((b) => {
                const body = (
                  <>
                    <span className="break-words font-bold text-encre [overflow-wrap:anywhere]">{name(b)}</span>
                    <span className="flex flex-wrap items-center gap-x-2 gap-y-1 text-sm text-texte-discret">
                      <span className={badgeClass}>{kind(b)}</span>
                      {severalHubs && <span className={badgeClass}>{hubName(b.hub_id)}</span>}
                      <span className="[overflow-wrap:anywhere]">{either(b)}</span>
                    </span>
                    {b.excerpt && <span className="break-words text-sm text-encre-douce [overflow-wrap:anywhere]">{b.excerpt}</span>}
                  </>
                );
                const classesLink = `flex min-h-11 min-w-0 flex-col gap-1 rounded-xl px-2 py-1 no-underline hover:bg-survol-liste ${focus}`;
                return (
                  <li key={b.id} className="flex min-w-0 flex-col gap-2 border-b border-encre/5 px-2 py-2 last:border-0" data-testid="brouillon">
                    {b.v2 ? (
                      <Link id={link(b)} to={b.url} className={classesLink}>
                        {body}
                      </Link>
                    ) : (
                      <a id={link(b)} href={b.url} className={classesLink}>
                        {body}
                      </a>
                    )}
                    {b.scheduled && b.publish_at && (
                      <p className="m-0 px-2 text-sm font-bold text-ton-succes">Publication programmée {when(b.publish_at)}</p>
                    )}
                    {b.share_url && (
                      <p className="m-0 break-all px-2 text-sm text-texte-discret" data-testid="brouillon-lien">
                        Lien de relecture : {address(b.share_url)}
                      </p>
                    )}
                    {toDelete === b.id ? (
                      <ConfirmationOnline
                        texte={`Supprimer « ${name(b)} » ? Ce brouillon disparaît pour de bon.`}
                        libelle="Supprimer"
                        danger
                        envoi={remove.isPending}
                        namedByQuestion
                        testId="confirmer-supprimer-brouillon"
                        onConfirm={() => confirmDeletion(b)}
                        onCancel={() => {
                          setToDelete(null);
                          focusOn(deleteId(b));
                        }}
                      />
                    ) : (
                      <div className="flex flex-wrap gap-2 px-2">
                        {b.destination && (
                          <button
                            id={publishId(b)}
                            type="button"
                            onClick={() => publishDraft(b)}
                            aria-disabled={publish.isPending || undefined}
                            aria-label={`Publier « ${name(b)} »`}
                            className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-bold text-white aria-disabled:opacity-60 ${focus}`}
                          >
                            Publier
                          </button>
                        )}
                        {b.scheduled && (
                          <button
                            type="button"
                            onClick={() => unscheduleDraft(b)}
                            aria-disabled={unschedule.isPending}
                            aria-label={`Ne plus programmer « ${name(b)} »`}
                            className={secondaryClass}
                          >
                            Ne plus programmer
                          </button>
                        )}
                        <button
                          id={deleteId(b)}
                          type="button"
                          onClick={() => setToDelete(b.id)}
                          aria-label={`Supprimer « ${name(b)} »`}
                          className={`${secondaryClass} hover:text-alerte`}
                        >
                          Supprimer
                        </button>
                        <button
                          id={shareId(b)}
                          type="button"
                          onClick={() => (b.share_url ? void copy(b, b.share_url) : shareDraft(b))}
                          aria-disabled={share.isPending || undefined}
                          aria-label={`${b.share_url ? "Copier le lien de relecture de" : "Partager pour relecture"} « ${name(b)} »`}
                          className={secondaryClass}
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
        <Link to="/drafts/new" className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
          Nouveau brouillon
        </Link>
      </p>
    </div>
  );
}
