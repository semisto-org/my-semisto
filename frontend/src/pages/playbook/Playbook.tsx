import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  playbookPageKey,
  PLAYBOOK,
  usePlaybookChapter,
  useMovePage,
  usePlaybookHistory,
  useJaiRead,
  usePagePlaybook,
  usePlaybook,
  type PlaybookChapter,
  type PagePlaybook,
  type Person,
  type TableOfContents,
  type Status,
} from "../../api/playbook";
import { htmlPlaybook } from "../../lib/htmlPlaybook";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Avatar } from "../../ui/Avatar";
import { Failure, initialFailure } from "../../ui/Failure";
import { useArrivalAnnouncement, useFocusToArrival } from "../project/arrivalAnnouncement";
import { button as buttonClass, secondaryButton as secondaryButtonClass, focus } from "../project/editing";
import { Subscribers, Comments, richBody as richBodyClass, type Target } from "../project/RecordingThread";

// Le Playbook de Semisto, d'après la v1 (playbook/index, playbook_chapters/show,
// playbook_pages/show et historique) : le sommaire des chapitres et des pages à
// gauche, l'accueil et ses pages clés à lire, un chapitre et ses pages, une page
// (corps, auteurs, « J'ai lu », page précédente et suivante, discussion) et
// l'historique de ses versions. Écrire (chapitres, pages, co-auteurs, ordre,
// corbeille) : PlaybookEditor.tsx.

// La phrase d'un refus du serveur (prise d'identité, droits), s'il en a une.
export const refusalMessage = (e: unknown) => (e instanceof ApiError ? (e.details as { error?: { message?: string } } | undefined)?.error?.message : undefined);

const managementLinkClass = `inline-flex min-h-11 items-center rounded-lg px-3 text-sm font-bold text-prune underline ${focus}`;
export const eyebrow = "m-0 text-xs font-bold uppercase tracking-wide text-texte-discret";
export const h1Title = "m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none";
export const card = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7";
const playbookBodyClass = `${richBodyClass} [&_.playbook-video]:my-3 [&_.playbook-video_iframe]:aspect-video [&_.playbook-video_iframe]:h-auto [&_.playbook-video_iframe]:w-full [&_.playbook-video_iframe]:rounded-lg`;

// Le HTML riche du serveur, repassé par la liste blanche de l'écran.
export function HtmlPlaybook({ html, className }: { html: string; className?: string }) {
  const own = useMemo(() => htmlPlaybook(html), [html]);
  return <div className={className ?? playbookBodyClass} dangerouslySetInnerHTML={{ __html: own }} />;
}

// Un lien de l'API : l'écran v2 par le routeur, l'écran v1 par un rechargement.
export function AppLink({ url, className, children, ...remainder }: { url: string; className?: string; children: ReactNode } & Record<string, unknown>) {
  if (url.startsWith("/app/"))
    return (
      <Link to={url.slice(4)} className={className} {...remainder}>
        {children}
      </Link>
    );
  return (
    <a href={url} className={className} {...remainder}>
      {children}
    </a>
  );
}

export function Badge({ statut: status }: { statut: Status }) {
  return (
    <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${status.cle === "draft" ? "bg-encre/7 text-encre-douce" : "bg-tuile-ble text-ton-attention"}`}>
      {status.libelle}
    </span>
  );
}

function Authors({ personnes: people }: { personnes: Person[] }) {
  return (
    <ul className="m-0 flex list-none flex-wrap items-center gap-x-3 gap-y-1 p-0">
      {people.map((p) => (
        <li key={p.id} className="inline-flex items-center gap-2 text-sm">
          <span aria-hidden="true">
            {p.avatar_url ? <img src={p.avatar_url} alt="" width={28} height={28} className="h-7 w-7 rounded-full object-cover" /> : <Avatar name={p.nom} size={28} />}
          </span>
          <span className="font-bold text-encre [overflow-wrap:anywhere]">{p.nom}</span>
        </li>
      ))}
    </ul>
  );
}

// Le sommaire de gauche (v1 `playbook/_sommaire`) : chapitres et pages visibles,
// l'écran courant marqué.
function TableOfContentColumn({ sommaire: tableOfContents, courant: current }: { sommaire: TableOfContents; courant: string }) {
  const active = (link: string) => (link === current ? { "aria-current": "page" as const } : {});
  return (
    <nav aria-label="Sommaire du Playbook" className="flex flex-col gap-2 text-sm">
      <Link to="/playbook" className={`inline-flex min-h-11 items-center font-black text-encre no-underline hover:underline ${focus}`} {...active("/app/playbook")}>
        Playbook
      </Link>
      {tableOfContents.chapters.length > 0 && (
        <ol className="m-0 flex list-none flex-col gap-2 p-0">
          {tableOfContents.chapters.map((c) => (
            <li key={c.id}>
              <AppLink url={c.lien} className={`inline-flex min-h-11 items-center font-bold text-encre no-underline hover:underline aria-[current=page]:text-prune ${focus}`} {...active(c.lien)}>
                <span className="[overflow-wrap:anywhere]">{c.titre}</span>
              </AppLink>
              {c.pages.length > 0 && (
                <ol className="m-0 flex list-none flex-col border-l border-encre/10 p-0 pl-3">
                  {c.pages.map((p) => (
                    <li key={p.id}>
                      <AppLink
                        url={p.lien}
                        className={`inline-flex min-h-11 items-center gap-2 text-encre-douce no-underline hover:underline aria-[current=page]:font-bold aria-[current=page]:text-prune ${focus}`}
                        {...active(p.lien)}
                      >
                        <span className="[overflow-wrap:anywhere]">{p.titre}</span>
                        {p.statut && <Badge statut={p.statut} />}
                      </AppLink>
                    </li>
                  ))}
                </ol>
              )}
            </li>
          ))}
        </ol>
      )}
      {tableOfContents.gestion && (
        <p className="m-0 flex flex-wrap gap-1">
          <Link to="/playbook/chapters/new" className={managementLinkClass}>
            Nouveau chapitre
          </Link>
          <Link to="/playbook/trash" className={managementLinkClass}>
            Corbeille du Playbook
          </Link>
        </p>
      )}
    </nav>
  );
}

// Le cadre commun : le contenu d'abord (pour le lecteur d'écran et le mobile),
// le sommaire à gauche sur grand écran.
export function Frame({ sommaire: tableOfContents, courant: current, children }: { sommaire?: TableOfContents; courant: string; children: ReactNode }) {
  return (
    <div className="grid max-w-page gap-8 pb-10 lg:grid-cols-[240px_minmax(0,1fr)]">
      <div className="flex min-w-0 flex-col gap-5 lg:order-2">{children}</div>
      {tableOfContents && (
        <aside className="min-w-0 lg:order-1">
          <TableOfContentColumn sommaire={tableOfContents} courant={current} />
        </aside>
      )}
    </div>
  );
}

type Query = { data: unknown; error: Error | null; errorUpdateCount: number; isFetching: boolean; refetch: () => Promise<unknown> };

// Ce qui s'affiche avant les données : introuvable (ou hors de portée), un
// échec et son « Réessayer », ou le chargement. Rien quand les données sont là.
export function Waiting({ query, quoi: what, titre: title, notFound, h1 }: { query: Query; quoi: string; titre: string; notFound: string; h1: React.RefObject<HTMLHeadingElement | null> }) {
  const lost = query.data === undefined && query.error instanceof ApiError && [403, 404].includes(query.error.status);
  useFocusToArrival(lost || initialFailure(query) ? "attente" : null, h1);
  if (lost)
    return (
      <>
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          {title}
        </h1>
        <p className="m-0 text-encre-douce">
          {notFound}{" "}
          <Link to="/playbook" className={`font-bold text-prune underline ${focus}`}>
            Revenir au Playbook
          </Link>
        </p>
      </>
    );
  if (initialFailure(query))
    return (
      <>
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          Playbook
        </h1>
        <Failure quoi={what} query={query} />
      </>
    );
  return (
    <p role="status" className="m-0 text-texte-discret">
      Chargement…
    </p>
  );
}

export function Ariane({ children }: { children?: ReactNode }) {
  return (
    <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
      <Link to="/playbook" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
        <span aria-hidden="true">←</span> Playbook
      </Link>
      {children}
    </nav>
  );
}

export const number = (raw: string | undefined) => {
  const n = Number(raw);
  return Number.isInteger(n) && n > 0 ? n : 0;
};

// L'accueil

export function PlaybookHome() {
  const query = usePlaybook();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const [announcement, announce] = useAnnouncer();
  // « Chapitre supprimé. » : dit à l'arrivée, focus au titre.
  useArrivalAnnouncement(Boolean(d), h1, announce);
  useFocusToArrival(d ? "accueil" : null, h1);
  if (!d)
    return (
      <Frame courant="/app/playbook">
        <Waiting query={query} quoi="le Playbook" titre="Playbook" notFound="Ce hub n'a pas de Playbook, ou tu n'y as pas accès." h1={h1} />
      </Frame>
    );
  return (
    <Frame sommaire={d.sommaire} courant="/app/playbook">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <header className="flex flex-col gap-2">
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          Playbook
        </h1>
        <p className="m-0 max-w-[65ch] text-encre-douce">
          Notre vision, notre façon de travailler, notre stratégie et notre gouvernance : tout ce qu'il faut savoir pour agir chez Semisto. Une page t'interpelle ?
          Commente-la pour proposer une modification.
        </p>
      </header>

      {d.to_read.length > 0 && (
        <section aria-labelledby="t-a-lire" className="rounded-2xl border border-ton-attention/20 bg-tuile-ble p-5" data-testid="playbook-a-lire">
          <h2 id="t-a-lire" className="m-0 text-lg font-black text-encre">
            {d.to_read_title}
          </h2>
          <ul className="m-0 mt-2 flex list-none flex-col p-0">
            {d.to_read.map((p) => (
              <li key={p.id}>
                <AppLink url={p.lien} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
                  {p.titre}
                </AppLink>
              </li>
            ))}
          </ul>
        </section>
      )}

      {d.sommaire.chapters.length === 0 ? (
        <p className="m-0 text-texte-discret">Le Playbook n'a pas encore de chapitre.</p>
      ) : (
        <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2">
          {d.sommaire.chapters.map((c) => (
            <li key={c.id} className={`${card} flex flex-col gap-2`} data-testid="playbook-chapitre">
              <h2 className="m-0 text-lg font-black text-encre">
                <AppLink url={c.lien} className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focus}`}>
                  {c.titre}
                </AppLink>
              </h2>
              {c.pages.length === 0 ? (
                <p className="m-0 text-sm text-texte-discret">Aucune page pour l'instant.</p>
              ) : (
                <p className="m-0 text-sm text-encre-douce">{c.pages.length === 1 ? "Une page" : `${c.pages.length} pages`}</p>
              )}
            </li>
          ))}
        </ul>
      )}
    </Frame>
  );
}

// Un chapitre

export function PlaybookChapterPage() {
  const id = number(useParams().id);
  const query = usePlaybookChapter(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const current = `/app/playbook/chapters/${id}`;
  const [announcement, announce] = useAnnouncer();
  useArrivalAnnouncement(Boolean(d), h1, announce);
  useFocusToArrival(d ? `chapitre-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Frame courant={current}>
        <Ariane />
        <Waiting
          query={id ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="le chapitre"
          titre="Chapitre introuvable"
          notFound="Ce chapitre est introuvable, ou tu n'y as pas accès."
          h1={h1}
        />
      </Frame>
    );
  return (
    <Frame sommaire={d.sommaire} courant={current}>
      <Ariane />
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <header className="flex flex-col gap-3">
        <p className={eyebrow}>Chapitre</p>
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          {d.titre}
        </h1>
        {d.description_html && <HtmlPlaybook html={d.description_html} />}
        {d.coauthors.length > 0 && (
          <div className="flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <span>Co-auteurs du chapitre :</span>
            <Authors personnes={d.coauthors} />
          </div>
        )}
        {(d.gestes.write || d.gestes.modifier) && (
          <p className="m-0 flex flex-wrap gap-2">
            {d.gestes.write && (
              <Link to={`/playbook/chapters/${d.id}/pages/new`} className={`${buttonClass} bg-encre text-white`}>
                Nouvelle page
              </Link>
            )}
            {d.gestes.modifier && (
              <Link to={`/playbook/chapters/${d.id}/edit`} className={secondaryButtonClass}>
                Modifier le chapitre
              </Link>
            )}
          </p>
        )}
      </header>

      {d.pages.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucune page pour l'instant.</p>
      ) : (
        <ChapterPages chapitre={d} announce={announce} />
      )}
    </Frame>
  );
}

// Les pages du chapitre, dans leur ordre ; qui écrit ici les monte et les
// descend d'un cran (v1 `playbook_chapters/show`). Après un geste, le focus
// reste sur le bouton de la même page, ou passe à l'autre quand la page arrive
// en haut ou en bas.
function ChapterPages({ chapitre: chapter, announce }: { chapitre: PlaybookChapter; announce: (t: string) => void }) {
  const move = useMovePage(chapter.id);
  const list = useRef<HTMLOListElement>(null);
  const [after, setAfter] = useState<{ id: number; direction: "up" | "down"; n: number } | null>(null);
  const [alert, setAlert, nAlert] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    if (!after) return;
    const wanted = list.current?.querySelector<HTMLElement>(`[data-move="${after.id}-${after.direction}"]`);
    const other = list.current?.querySelector<HTMLElement>(`[data-move="${after.id}-${after.direction === "up" ? "down" : "up"}"]`);
    (wanted ?? other)?.focus();
  }, [after, chapter.pages]);
  useEffect(() => {
    if (nAlert > 0) alertRef.current?.focus();
  }, [nAlert]);

  const shift = (id: number, direction: "up" | "down") => {
    if (move.isPending) return;
    setAlert(null);
    move.mutate(
      { id, direction: direction },
      {
        onSuccess: (r) => {
          announce(r.notice);
          setAfter((a) => ({ id, direction: direction, n: (a?.n ?? 0) + 1 }));
        },
        onError: (err) => setAlert(refusalMessage(err) ?? "L'ordre n'a pas pu être enregistré. Réessaie."),
      },
    );
  };
  const n = chapter.pages.length;
  return (
    <>
      <ol ref={list} className="m-0 flex list-none flex-col gap-3 p-0">
        {chapter.pages.map((p, i) => (
          <li key={p.id} className="flex items-center gap-2 rounded-xl border border-encre/10 bg-white px-4 py-2" data-testid="playbook-page">
            <div className="min-w-0 flex-1">
              <h2 className="m-0 flex flex-wrap items-center gap-2 text-base font-bold">
                <AppLink url={p.lien} className={`inline-flex min-h-11 items-center text-prune underline ${focus}`}>
                  {p.titre}
                </AppLink>
                {p.cle && (
                  <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre">
                    <span className="sr-only"> · </span>Page clé
                  </span>
                )}
                {p.statut && (
                  <>
                    <span className="sr-only"> · </span>
                    <Badge statut={p.statut} />
                  </>
                )}
              </h2>
              {p.authors && <p className="m-0 pb-1 text-sm text-texte-discret">{p.authors}</p>}
            </div>
            {chapter.gestes.write && n > 1 && (
              <div className="flex flex-none gap-1">
                {i > 0 && (
                  <button
                    type="button"
                    data-move={`${p.id}-up`}
                    aria-label={`Monter « ${p.titre} »`}
                    aria-disabled={move.isPending || undefined}
                    onClick={() => shift(p.id, "up")}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce ring-1 ring-inset ring-encre/10 hover:bg-survol-liste ${focus}`}
                  >
                    <span aria-hidden="true">↑</span>
                  </button>
                )}
                {i < n - 1 && (
                  <button
                    type="button"
                    data-move={`${p.id}-down`}
                    aria-label={`Descendre « ${p.titre} »`}
                    aria-disabled={move.isPending || undefined}
                    onClick={() => shift(p.id, "down")}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-encre-douce ring-1 ring-inset ring-encre/10 hover:bg-survol-liste ${focus}`}
                  >
                    <span aria-hidden="true">↓</span>
                  </button>
                )}
              </div>
            )}
          </li>
        ))}
      </ol>
      {alert && (
        <p key={nAlert} ref={alertRef} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {alert}
        </p>
      )}
    </>
  );
}

// Une page

export function PlaybookPage() {
  const id = number(useParams().id);
  const query = usePagePlaybook(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const current = `/app/playbook/pages/${id}`;
  // Le commentaire en cours vit ici : un rechargement raté ne l'efface pas.
  const [text, setText] = useState("");
  const [announcement, announce] = useAnnouncer();
  // « Page créée. », « Page enregistrée. » : dit à l'arrivée, focus au titre.
  useArrivalAnnouncement(Boolean(d), h1, announce);
  useFocusToArrival(d ? `page-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Frame courant={current}>
        <Ariane />
        <Waiting
          query={id ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="la page"
          titre="Page introuvable"
          notFound="Cette page est introuvable, ou elle n'est pas encore publiée."
          h1={h1}
        />
      </Frame>
    );
  const target: Target = {
    ...d.fil,
    projet: { hub_id: d.hub_id, writable: d.open_thread },
    recordingId: d.id,
    genre: "page",
    cles: [playbookPageKey(d.id), PLAYBOOK],
  };
  return (
    <Frame sommaire={d.sommaire} courant={current}>
      <Ariane>
        <AppLink url={d.chapitre.lien} className={`inline-flex min-h-11 items-center text-encre-douce underline ${focus}`}>
          {d.chapitre.titre}
        </AppLink>
      </Ariane>
      <p role="status" className="sr-only">
        {announcement}
      </p>

      <article className={`${card} flex flex-col gap-4`}>
        <header className="flex flex-col gap-3">
          {d.statut && (
            <p className="m-0">
              <Badge statut={d.statut} />
            </p>
          )}
          <h1 ref={h1} tabIndex={-1} className={h1Title}>
            {d.titre}
          </h1>
          <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-texte-discret" data-testid="playbook-auteurs">
            <span className="sr-only">Auteurs :</span>
            <Authors personnes={d.authors} />
            <span>{d.mis_a_jour}</span>
            {d.historique && (
              <AppLink url={d.historique.lien} className={`inline-flex min-h-11 items-center underline ${focus}`}>
                {d.historique.libelle}
              </AppLink>
            )}
          </div>
          {d.revision && <p className={`m-0 text-sm font-bold ${d.revision.echue ? "text-alerte" : "text-encre-douce"}`}>{d.revision.texte}</p>}
          {d.gestes.modifier && (
            <p className="m-0">
              <Link to={`/playbook/pages/${d.id}/edit`} className={secondaryButtonClass}>
                Modifier la page
              </Link>
            </p>
          )}
        </header>

        {d.body_html ? (
          <HtmlPlaybook html={d.body_html} />
        ) : (
          <p className="m-0 italic text-texte-discret">Cette page n'a pas encore de contenu.</p>
        )}

        {d.page_key && <KeyPage page={d} announce={announce} />}
        <Subscribers cible={target} announce={announce} />
      </article>

      {(d.previous || d.following) && (
        <nav aria-label="Pages du chapitre" className="flex flex-wrap justify-between gap-3">
          {d.previous ? (
            <AppLink url={d.previous.lien} rel="prev" className={`${secondaryButtonClass} max-w-full`}>
              <span aria-hidden="true">←</span>&nbsp;<span className="sr-only">Page précédente : </span>
              <span className="[overflow-wrap:anywhere]">{d.previous.titre}</span>
            </AppLink>
          ) : (
            <span />
          )}
          {d.following && (
            <AppLink url={d.following.lien} rel="next" className={`${secondaryButtonClass} max-w-full`}>
              <span className="sr-only">Page suivante : </span>
              <span className="[overflow-wrap:anywhere]">{d.following.titre}</span>&nbsp;<span aria-hidden="true">→</span>
            </AppLink>
          )}
        </nav>
      )}

      <section aria-labelledby="t-discussion" className="flex flex-col gap-3">
        <h2 id="t-discussion" className="m-0 text-xl font-black text-encre">
          Discussion
        </h2>
        <p className="m-0 text-encre-douce" data-testid="playbook-invite-commentaire">
          {d.comment_prompt}
        </p>
        <Comments cible={target} announce={announce} texte={text} setText={setText} />
      </section>
    </Frame>
  );
}

// « C'est une page clé : confirme que tu l'as lue. » Une fois lue, la phrase
// « Tu as lu cette page le … » prend la place du bouton, et le focus.
function KeyPage({ page, announce }: { page: PagePlaybook; announce: (t: string) => void }) {
  const key = page.page_key!;
  const read = useJaiRead(page.id);
  const [alert, setAlert, nAlert] = useAlertText();
  const readSentence = useRef<HTMLParagraphElement>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);
  const [comesRead, setReadComes] = useState(false);

  useEffect(() => {
    if (comesRead && key.lue) readSentence.current?.focus();
  }, [comesRead, key.lue]);
  useEffect(() => {
    if (nAlert > 0) alertRef.current?.focus();
  }, [nAlert]);

  const confirm = () => {
    if (read.isPending) return;
    setAlert(null);
    read.mutate(undefined, {
      onSuccess: (r) => {
        announce(r.notice);
        setReadComes(true);
      },
      onError: (e) => {
        const message = e instanceof ApiError ? (e.details as { error?: { message?: string } }).error?.message : undefined;
        setAlert(message ?? "Ta lecture n'a pas pu être notée. Réessaie.");
      },
    });
  };

  return (
    <section aria-label="Page clé" className="flex flex-col gap-2 rounded-xl border border-prune/20 bg-tuile-lavande p-4" data-testid="playbook-page-cle">
      {key.lue ? (
        <p ref={readSentence} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {key.lue}
        </p>
      ) : (
        <>
          <p className="m-0 text-encre">{key.invite}</p>
          <div>
            <button type="button" onClick={confirm} aria-disabled={read.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {read.isPending ? "Enregistrement…" : "J'ai lu"}
            </button>
          </div>
        </>
      )}
      {alert && (
        <p key={nAlert} ref={alertRef} tabIndex={-1} role="alert" className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {alert}
        </p>
      )}
      {key.lecteurs && (
        <details className="text-sm text-encre-douce">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center font-bold ${focus}`}>{key.lecteurs.titre}</summary>
          {key.lecteurs.noms && <p className="m-0">{key.lecteurs.noms}</p>}
        </details>
      )}
    </section>
  );
}

// L'historique d'une page

export function PlaybookHistory() {
  const id = number(useParams().id);
  const query = usePlaybookHistory(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const current = `/app/playbook/pages/${id}`;
  useFocusToArrival(d ? `historique-${d.id}` : null, h1);
  if (!id || !d)
    return (
      <Frame courant={current}>
        <Ariane />
        <Waiting
          query={id ? query : { ...query, data: undefined, error: new ApiError(404, "not_found") }}
          quoi="l'historique"
          titre="Page introuvable"
          notFound="Cette page est introuvable, ou elle n'est pas encore publiée."
          h1={h1}
        />
      </Frame>
    );
  return (
    <Frame sommaire={d.sommaire} courant={current}>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <AppLink url={d.lien} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span> <span className="[overflow-wrap:anywhere]">{d.titre}</span>
        </AppLink>
      </nav>
      <header className="flex flex-col gap-2">
        <h1 ref={h1} tabIndex={-1} className={h1Title}>
          Historique des versions
        </h1>
        <p className="m-0 max-w-[65ch] text-encre-douce">{d.intro}</p>
      </header>
      {d.versions.length === 0 ? (
        <p className="m-0 text-texte-discret">{d.vide}</p>
      ) : (
        <ol className="m-0 flex list-none flex-col gap-4 p-0">
          {d.versions.map((v, i) => (
            <li key={i} className={`${card} flex flex-col gap-3`} data-testid="playbook-version">
              <h2 className="m-0 flex flex-wrap items-center gap-2 text-base font-bold text-encre">
                <span aria-hidden="true">{v.author.avatar_url ? <img src={v.author.avatar_url} alt="" className="h-7 w-7 rounded-full object-cover" /> : <Avatar name={v.author.nom} size={28} />}</span>
                <span className="[overflow-wrap:anywhere]">{v.libelle}</span>
              </h2>
              {v.titre && (
                <p className="m-0 text-sm">
                  Titre : <del className="bg-tuile-rose text-ton-erreur">{v.titre.avant}</del> <span aria-hidden="true">→</span>
                  <span className="sr-only">devient</span> <ins className="bg-tuile-lavande text-encre no-underline">{v.titre.apres}</ins>
                </p>
              )}
              {v.chunks.length > 0 && (
                <p className="m-0 whitespace-pre-wrap text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere]">
                  {v.chunks.map((m, j) =>
                    m.genre === "retire" ? (
                      <del key={j} className="bg-tuile-rose text-ton-erreur">
                        <span className="sr-only">[retiré : </span>
                        {m.texte}
                        <span className="sr-only">]</span>
                      </del>
                    ) : m.genre === "ajoute" ? (
                      <ins key={j} className="bg-tuile-lavande text-encre no-underline">
                        <span className="sr-only">[ajouté : </span>
                        {m.texte}
                        <span className="sr-only">]</span>
                      </ins>
                    ) : (
                      <span key={j}>{m.texte}</span>
                    ),
                  )}
                </p>
              )}
            </li>
          ))}
        </ol>
      )}
    </Frame>
  );
}
