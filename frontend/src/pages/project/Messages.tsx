import { useCallback, useEffect, useRef, useState } from "react";
import { ProjectTabs } from "./ProjectTabs";
import { Link, useParams, useSearchParams } from "react-router";
import { SearchInput } from "../../ui/Fields";
import { Breadcrumb } from "../../ui/Navigation";
import { ApiError } from "../../api/client";
import { useProjectMessages, type TableMessage, type ProjectMessages } from "../../api/projectMessages";
import { useFileInMessages } from "../../api/hubMessages";
import { TIMEZONE } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { ToolActions } from "./ToolActions";

// L'onglet « Messages » d'un projet, d'après le tableau de messages v1
// (message_boards/show) : les épinglés à part, en tête, puis les messages du
// plus récent au plus ancien ; une ligne = l'auteur, le sujet, sa catégorie,
// la signature, un extrait et le nombre de commentaires. Un message s'ouvre
// dans sa page v2 (`Message.tsx`), et « Nouveau message » dans son composeur v2
// (`MessageEditor.tsx`), où un brouillon se rouvre aussi.
//
// Le filtre par catégorie vit dans l'état de l'écran (lu une fois dans
// `?category=` à l'arrivée) : changer de filtre n'est pas une navigation. Le
// filtre « Filtrer… » (titre et corps, épinglés compris) vit dans l'adresse
// (`?q=`, remplacée sans empiler d'historique) et se fait au serveur, comme
// en v1. Le tri serveur reste le défaut « message le plus récent » (pas de
// contrôle à l'écran). « Modifier les catégories… » ouvre l'écran des catégories du projet.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const tabClass =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

// « 19 juil. 2026 », à Bruxelles comme le reste de l'app.
const messageDate = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: TIMEZONE }).format(new Date(iso));

const commentsInLight = (n: number) => `${n} commentaire${n > 1 ? "s" : ""}`;
const messagesInLight = (n: number) => `${n} message${n > 1 ? "s" : ""}`;

// « 3 déc., 09:00 », l'heure de publication d'un brouillon programmé.
const datePublication = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(new Date(iso));

export function Messages() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const [params, setParams] = useSearchParams();
  const requestTable = params.get("board");
  const q = (params.get("q") ?? "").trim();
  // Default server sort: most recent message (no UI control).
  const query = useProjectMessages(projectId, requestTable, { q });
  // Ce qui est tapé ; l'adresse (donc la requête) le suit 300 ms après la dernière frappe.
  const [text, setText] = useState(() => params.get("q") ?? "");
  const setQ = useCallback(
    (value: string) =>
      setParams(
        (av) => {
          const continuation = new URLSearchParams(av);
          if (value) continuation.set("q", value);
          else continuation.delete("q");
          return continuation;
        },
        { replace: true },
      ),
    [setParams],
  );
  useEffect(() => {
    if (text.trim() === q) return;
    const timer = window.setTimeout(() => setQ(text.trim()), 300);
    return () => window.clearTimeout(timer);
  }, [text, q, setQ]);
  const clearFilter = () => {
    setText("");
    setToChosen(true);
    setQ("");
    setFocusFilter(true);
  };
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  // « Déplacer vers Discussions… » : null hors choix, sinon les messages cochés.
  const [selection, setSelection] = useState<Set<number> | null>(null);
  const [moveError, setMoveError] = useState<string | null>(null);
  const file = useFileInMessages(projectId);
  const toggle = (mid: number) =>
    setSelection((av) => {
      const continuation = new Set(av ?? []);
      if (continuation.has(mid)) continuation.delete(mid);
      else continuation.add(mid);
      return continuation;
    });
  const [chosen, setChosen] = useState<string | null>(() => params.get("category"));
  // L'annonce ne parle qu'après un choix : l'arrivée sur l'écran reste muette.
  const [hasChosen, setToChosen] = useState(false);
  const [focusAll, setFocusAll] = useState(false);
  const [focusFilter, setFocusFilter] = useState(false);
  // « Brouillon enregistré. », « Message mis à la corbeille. » : l'écran d'avant
  // le laisse ; il est dit à l'arrivée, le focus posé sur le titre du projet.
  const [arrival, setArrival] = useState("");
  const announceArrival = useCallback((t: string) => setArrival(t), []);
  useArrivalAnnouncement(Boolean(data), title, announceArrival);

  // Un autre tableau : le filtre et l'annonce repartent de zéro (les catégories
  // sont celles du projet, mais le choix portait sur la liste quittée).
  const previousTable = useRef(requestTable);
  useEffect(() => {
    if (previousTable.current === requestTable) return;
    previousTable.current = requestTable;
    setChosen(null);
    setToChosen(false);
  }, [requestTable]);

  // Une catégorie qui n'existe pas (ou plus) dans ce projet ne filtre rien.
  const category = data?.categories.find((c) => String(c.id) === chosen) ?? null;
  const visible = (data?.messages ?? []).filter((m) => !category || m.category?.id === category.id);
  const pinned = visible.filter((m) => m.pinned);
  const other = visible.filter((m) => !m.pinned);

  const choose = (c: number | null, { rendreFocus: renderFocus = false } = {}) => {
    setChosen(c === null ? null : String(c));
    setToChosen(true);
    setArrival("");
    if (renderFocus) setFocusAll(true);
  };

  // « Voir tous les messages » disparaît avec l'état vide : le focus va au
  // filtre « Tous les messages », désormais enfoncé.
  useEffect(() => {
    if (!focusAll) return;
    document.querySelector<HTMLButtonElement>('[data-filter="tous"]')?.focus();
    setFocusAll(false);
  }, [focusAll]);

  // « Effacer le filtre » disparaît avec l'état vide : le focus va au champ.
  useEffect(() => {
    if (!focusFilter) return;
    document.getElementById("filtre-messages")?.focus();
    setFocusFilter(false);
  }, [focusFilter]);

  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const notFound = !valid || (query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Rien tant que la liste affichée n'est pas celle demandée : un « 0 message »
  // pendant le chargement d'un autre tableau serait faux.
  const reach = category ? ` dans ${category.label}` : "";
  const announcement = !hasChosen || query.isPending || query.isPlaceholderData
    ? ""
    : q
      ? visible.length === 0
        ? `Aucun message${reach} pour « ${q} ».`
        : `${messagesInLight(visible.length)}${reach} pour « ${q} ».`
      : category
        ? visible.length === 0
          ? `Aucun message dans ${category.label}.`
          : `${messagesInLight(visible.length)} dans ${category.label}.`
        : `Tous les messages : ${messagesInLight(visible.length)}.`;

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <Header data={data} titre={title} announce={announceArrival} />

      <p role="status" className="sr-only">
        {arrival || announcement}
      </p>

      {notFound ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className="font-bold text-prune underline">
            Voir les projets
          </Link>
        </p>
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement des messages…
        </p>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les messages.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-vert-action text-white`}>
            Réessayer
          </button>
        </div>
      ) : data.tableau === null ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas de tableau de messages.</p>
      ) : (
        <>
          {data.brouillons.length > 0 && (
            <Drafts brouillons={data.brouillons} lien={(b) => `/projects/${projectId}/messages/new?board=${data.tableau!.id}&draft=${b}`} />
          )}

          <div role="search" className="flex flex-wrap items-center gap-2">
            <SearchInput
              id="filtre-messages"
              label="Filtrer les messages"
              className="min-w-0 flex-1 basis-48"
              value={text}
              onChange={(e) => {
                setText(e.target.value);
                setToChosen(true);
                setArrival("");
              }}
              placeholder="Filtrer…"
              title="Réduit les messages de ce tableau : le titre et le texte."
            />
            {data.projet.writable && !selection && (
              <button
                type="button"
                onClick={() => setSelection(new Set())}
                className="inline-flex min-h-11 items-center text-sm text-texte-discret underline decoration-encre/20 underline-offset-4 hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
              >
                Déplacer vers Discussions…
              </button>
            )}
          </div>

          {selection && (
            <MoveBar
              nombre={selection.size}
              envoi={file.isPending}
              erreur={moveError}
              cancel={() => {
                setSelection(null);
                setMoveError(null);
              }}
              deplacer={() => {
                if (selection.size === 0 || file.isPending) return;
                const n = selection.size;
                file.mutate(
                  { recordingIds: [...selection], hubId: data.projet.hub_id },
                  {
                    onSuccess: () => {
                      setSelection(null);
                      setMoveError(null);
                      announceArrival(n === 1 ? "1 message déplacé vers la section Discussions." : `${n} messages déplacés vers la section Discussions.`);
                    },
                    onError: () => setMoveError("Les messages n'ont pas pu être déplacés. Aucun n'a bougé."),
                  },
                );
              }}
            />
          )}

          {data.categories.length > 0 && (
            <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
              <Filter actif={category === null} onClick={() => choose(null)} all>
                Tous les messages
              </Filter>
              {data.categories.map((c) => (
                <Filter key={c.id} actif={category?.id === c.id} onClick={() => choose(c.id)}>
                  {c.label}
                </Filter>
              ))}
              {data.projet.writable && (
                <Link
                  to={`/projects/${projectId}/messages/categories${requestTable ? `?board=${encodeURIComponent(requestTable)}` : ""}`}
                  className="inline-flex min-h-11 items-center rounded-full px-3 text-sm font-bold text-encre-douce no-underline hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  Modifier les catégories…
                </Link>
              )}
            </div>
          )}

          {visible.length === 0 ? (
            <div className="rounded-vide bg-fond-vide px-5 py-8 text-center">
              <p className="m-0 font-bold text-encre">
                {q ? `Aucun message ne correspond à « ${q} ».` : category ? "Aucun message dans cette catégorie." : "Aucun message pour l'instant."}
              </p>
              {q && (
                <button type="button" onClick={clearFilter} className={`${buttonClass} mt-2 text-prune underline`}>
                  Effacer le filtre
                </button>
              )}
              {category && (
                <button type="button" onClick={() => choose(null, { rendreFocus: true })} className={`${buttonClass} mt-2 text-prune underline`}>
                  Voir tous les messages
                </button>
              )}
            </div>
          ) : (
            <>
              {pinned.length > 0 && (
                <section aria-labelledby="t-epingles" className="rounded-xl border border-ton-attention/20 bg-tuile-ble/60 px-4 pb-2 pt-4">
                  <h2 id="t-epingles" className="m-0 text-sm font-bold text-ton-attention">
                    Épinglés
                  </h2>
                  <List messages={pinned} selection={selection} toggle={toggle} />
                </section>
              )}
              {other.length > 0 && (
                <section aria-labelledby="t-messages">
                  <h2 id="t-messages" className="sr-only">
                    Messages
                  </h2>
                  <List messages={other} selection={selection} toggle={toggle} />
                </section>
              )}
            </>
          )}
        </>
      )}
    </div>
  );
}

function Header({ data, titre: title, announce }: { data: ProjectMessages | undefined; titre: React.RefObject<HTMLHeadingElement | null>; announce: (t: string) => void }) {
  const table = data?.tableau ?? null;
  const write = data?.projet.writable && table;
  const tables = data?.tableaux ?? [];
  const base = data ? `/projects/${data.projet.id}/messages` : "";
  // Un seul tableau : l'onglet s'appelle « Messages ». Plusieurs : un onglet
  // par tableau, à son nom.
  const tabs = tables.length > 1 ? tables.map((t, i) => ({ ...t, to: i === 0 ? base : `${base}?board=${t.id}` })) : [{ id: table?.id ?? 0, title: "Messages", to: base }];
  return (
    <header className="flex flex-col gap-3">
      <Breadcrumb items={[{ libelle: "Projets", to: "/projects" }, ...(data ? [{ libelle: data.projet.name, to: `/projects/${data.projet.id}` }] : [])]} />
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={title} tabIndex={-1} className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none">
          {data?.projet.name ?? "Messages"}
        </h1>
        {write && (
          <Link
            data-help="page-actions"
            to={`${base}/new${tables[0]?.id === table.id ? "" : `?board=${table.id}`}`}
            className={`${buttonClass} gap-2 bg-vert-action text-white no-underline hover:bg-vert-action-fort`}
          >
            <span aria-hidden="true">+</span>Nouveau message
          </Link>
        )}
      </div>
      {data && (
        <ProjectTabs
          projetId={data.projet.id}
          courant="messages"
          known={{ taches: Boolean(data.outils.taches), documents: Boolean(data.outils.documents) }}
          messages={
            <>
                {tabs.map((o) => {
                  const current = tables.length <= 1 || o.id === table?.id;
                  return (
                    <Link
                      key={o.id}
                      to={o.to}
                      aria-current={current ? "page" : undefined}
                      className={`${tabClass} [overflow-wrap:anywhere] ${current ? "border-prune text-encre" : "border-transparent text-texte-discret hover:text-encre"}`}
                    >
                      {o.title}
                    </Link>
                  );
                })}
            </>
          }
        />
      )}
      {data && table && <ToolActions recordingId={table.id} hubId={data.projet.hub_id} announce={announce} />}
    </header>
  );
}

// Chaque brouillon se reprend dans le composeur v2 de ce tableau.
function Drafts({ brouillons: drafts, lien: link }: { brouillons: ProjectMessages["brouillons"]; lien: (id: number) => string }) {
  return (
    <section aria-labelledby="t-brouillons" className="rounded-xl border border-prune/20 bg-tuile-lavande/50 px-4 py-3">
      <h2 id="t-brouillons" className="m-0 text-sm font-bold text-prune">
        Continuer la rédaction…
      </h2>
      <ul className="m-0 mt-1 list-none p-0">
        {drafts.map((b) => (
          <li key={b.id} className="flex flex-wrap items-baseline gap-x-2">
            <Link
              to={link(b.id)}
              aria-describedby={b.excerpt ? `brouillon-${b.id}-extrait` : undefined}
              className="inline-flex min-h-11 items-center text-sm font-bold text-prune [overflow-wrap:anywhere] hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
              {b.title ?? "Brouillon sans titre"}
            </Link>
            {b.publish_at && <span className="text-xs text-prune">Publication le {datePublication(b.publish_at)}</span>}
            {b.excerpt && <span id={`brouillon-${b.id}-extrait`} className="line-clamp-1 min-w-0 text-xs text-texte-discret [overflow-wrap:anywhere]">{b.excerpt}</span>}
          </li>
        ))}
      </ul>
    </section>
  );
}

function Filter({ actif: active, onClick, all = false, children }: { actif: boolean; onClick: () => void; all?: boolean; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      data-filter={all ? "tous" : undefined}
      onClick={onClick}
      className={`inline-flex min-h-11 items-center rounded-full px-4 text-secondaire font-bold [overflow-wrap:anywhere] md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune ${active ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:ring-prune/40"}`}
    >
      {children}
    </button>
  );
}

// Choisir les messages à ranger dans la section Discussions du collectif : tout ou rien.
function MoveBar({ nombre: number, envoi: sending, erreur: error, cancel, deplacer: move }: { nombre: number; envoi: boolean; erreur: string | null; cancel: () => void; deplacer: () => void }) {
  return (
    <div role="region" aria-label="Déplacer vers Discussions" className="flex flex-col gap-2 rounded-xl bg-tuile-lavande/60 px-4 py-3">
      <p className="m-0 text-sm text-encre">
        Coche les messages à déplacer vers la section Discussions du collectif. Ils y seront visibles par tous les membres actifs, avec leurs commentaires ; leurs anciens liens y mèneront.
      </p>
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" aria-disabled={number === 0 || sending || undefined} onClick={move} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {number === 0 ? "Déplacer" : number === 1 ? "Déplacer 1 message" : `Déplacer ${number} messages`}
        </button>
        <button type="button" onClick={cancel} className={`${buttonClass} text-encre-douce`}>
          Annuler
        </button>
      </div>
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

function List({ messages, selection, toggle }: { messages: TableMessage[]; selection: Set<number> | null; toggle: (id: number) => void }) {
  return (
    <ul className="m-0 list-none p-0">
      {messages.map((m) => (
        <Row key={m.id} m={m} checkmark={selection ? selection.has(m.id) : null} toggle={() => toggle(m.id)} />
      ))}
    </ul>
  );
}

function Row({ m, checkmark: checkmark, toggle }: { m: TableMessage; checkmark: boolean | null; toggle: () => void }) {
  const { id: projectId } = useParams();
  const author = m.author?.name ?? "Quelqu'un";
  return (
    <li className="relative flex gap-3 border-b border-encre/10 pb-4 pt-5 last:border-b-0">
      {checkmark !== null && (
        <span className="relative z-10 flex flex-none items-start pt-2">
          <input type="checkbox" checked={checkmark} onChange={toggle} aria-label={`Choisir « ${m.title} »`} className="h-5 w-5 accent-prune" />
        </span>
      )}
      <span aria-hidden="true" className="flex-none">
        <Avatar name={author} size={40} />
      </span>
      <div className="min-w-0 flex-1">
        <div className="flex flex-wrap items-baseline gap-2">
          <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
            <Link
              to={`/projects/${projectId}/messages/${m.id}`}
              className="text-encre no-underline after:absolute after:inset-0 after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
            >
              {m.title}
              {!m.lu && <span className="sr-only"> (non lu)</span>}
            </Link>
          </h3>
          {m.category && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune [overflow-wrap:anywhere]">{m.category.label}</span>}
          {!m.lu && <span aria-hidden="true" className="inline-block h-2 w-2 rounded-full bg-prune" />}
        </div>
        <p className="m-0 mt-0.5 text-xs text-texte-discret [overflow-wrap:anywhere]">
          {author} · <time dateTime={m.created_at}>{messageDate(m.created_at)}</time>
        </p>
        {m.excerpt && <p className="m-0 mt-1.5 line-clamp-2 text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{m.excerpt}</p>}
      </div>
      {m.commentaires > 0 && (
        <span className="flex flex-none items-start gap-1 pt-0.5 text-xs text-texte-discret">
          <Icon name="messaging" size={14} />
          <span aria-hidden="true">{m.commentaires}</span>
          <span className="sr-only">{commentsInLight(m.commentaires)}</span>
        </span>
      )}
    </li>
  );
}
