import { useEffect, useRef, useState, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { useChangeMailConversation, useMailConversations, useMailNews, useMailOverview, type MailOverview } from "../../api/mail";
import { useMe } from "../../api/me";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { Skeleton, ToastProvider, useToast } from "../../ui/Retours";
import { Conversation } from "./Conversation";
import { ConversationList } from "./ConversationList";
import type { Change } from "./Gestures";
import { MailColumn, MailPills, viewTitle } from "./MailNav";
import { hasStatus, pathOf, readPlace, type MailPlace } from "./paths";

// The Mail space (mock-up validated on 2026-12-23): the mailboxes, the
// conversations of one view, and the conversation itself. Three columns on a
// wide screen, two on a medium one, one at a time on a phone; the widths are
// those of the space itself, so a docked side panel counts.
//
// Everything is in the address (`paths.ts`). The list stays mounted while one
// goes from conversation to conversation: it keeps its place.

export function Mail() {
  return (
    <ToastProvider>
      <MailScreen />
    </ToastProvider>
  );
}

function MailScreen() {
  const splat = useParams()["*"] ?? "";
  const [params] = useSearchParams();
  const place = readPlace(splat, params);
  const overview = useMailOverview();
  useMailNews();
  const reading = place.conversationId !== null;

  return (
    // The height of the content area, as in the Messagerie: the lists scroll, never the page.
    <div
      data-page-mail=""
      className="@container/mail relative -mb-5 -mt-2 h-[calc(100dvh-1rem-4.75rem-env(safe-area-inset-bottom))] md:-mb-[calc(var(--spacing-reserve-bas)-5.5rem)] md:-ml-9 md:-mr-9 md:-mt-2 md:h-[calc(100dvh-1.5rem-5.5rem)] in-data-docked:lg:mr-0"
    >
      <div className="flex h-full flex-col @min-[60rem]/mail:flex-row @min-[60rem]/mail:gap-5">
        <nav aria-label="Boîtes mail" className={`flex-none @min-[44rem]/mail:block @min-[60rem]/mail:w-[232px] ${reading ? "hidden" : ""}`}>
          <Heading place={place} />
          {overview.data ? (
            <>
              <div className="hidden @min-[60rem]/mail:block"><MailColumn overview={overview.data} view={place.view} /></div>
              <div className="@min-[60rem]/mail:hidden"><MailPills overview={overview.data} view={place.view} /></div>
            </>
          ) : null}
        </nav>
        <div className={`flex min-h-0 min-w-0 flex-1 flex-col @min-[44rem]/mail:flex-row @min-[44rem]/mail:overflow-hidden @min-[44rem]/mail:rounded-carte @min-[44rem]/mail:bg-white @min-[44rem]/mail:shadow-carte-douce ${reading ? "" : "overflow-hidden rounded-carte bg-white shadow-carte-douce"}`}>
          {echecInitial(overview) ? (
            <div className="p-6"><Echec quoi="tes boîtes mail" requete={overview} /></div>
          ) : !overview.data ? (
            <div className="w-full p-6"><Skeleton lignes={5} label="Chargement des boîtes mail" /></div>
          ) : overview.data.mailboxes.length === 0 ? (
            <NoMailbox />
          ) : (
            <Desk place={place} overview={overview.data} />
          )}
        </div>
      </div>
    </div>
  );
}

function Desk({ place, overview }: { place: MailPlace; overview: MailOverview }) {
  const { view, status, conversationId } = place;
  const navigate = useNavigate();
  const toast = useToast();
  const list = useMailConversations(view, status);
  const change = useChangeMailConversation();
  const listPane = useRef<HTMLElement>(null);
  const title = viewTitle(view, overview.mailboxes);
  const alone = () => listPane.current?.offsetParent === null;

  // What follows in the list, to open once this one is dealt with.
  const next = (id: number) => {
    const ids = list.data?.pages.flatMap((p) => p.conversations.map((c) => c.id)) ?? [];
    const i = ids.indexOf(id);
    return i < 0 ? null : (ids[i + 1] ?? ids[i - 1] ?? null);
  };

  const onChange: Change = (wanted) => {
    if (conversationId === null) return;
    const id = conversationId;
    const leaves = wanted.status !== undefined && wanted.status !== status && hasStatus(view);
    const then = leaves ? next(id) : id;
    change.mutate(
      { id, ...wanted },
      {
        onSuccess: () => {
          if (wanted.status !== undefined) {
            toast(
              wanted.status === "done" ? "Conversation traitée" : wanted.status === "waiting" ? "Conversation en attente" : "Conversation à traiter",
              wanted.status === "to_handle" ? undefined : () => change.mutate({ id, status: "to_handle" }),
            );
          }
          if (leaves) navigate(pathOf(view, status, alone() ? null : then));
        },
        onError: () => toast("Ça n'a pas marché. Réessaie."),
      },
    );
  };

  // Back from a conversation on a phone: the focus returns to its row.
  const left = useRef(conversationId);
  useEffect(() => {
    const previous = left.current;
    left.current = conversationId;
    if (previous !== null && conversationId === null) document.querySelector<HTMLElement>(`[data-conversation="${previous}"]`)?.focus();
  }, [conversationId]);

  return (
    <>
      <section ref={listPane} aria-label={title} className={`min-h-0 flex-1 flex-col @min-[44rem]/mail:flex @min-[44rem]/mail:w-[304px] @min-[44rem]/mail:flex-none @min-[44rem]/mail:border-r @min-[44rem]/mail:border-encre/10 @min-[60rem]/mail:w-[352px] ${conversationId === null ? "flex" : "hidden"}`}>
        <ConversationList title={title} view={view} status={status} list={list} openId={conversationId} overview={overview} />
      </section>
      <section aria-label="Conversation" className={`min-h-0 min-w-0 flex-1 flex-col @min-[44rem]/mail:flex ${conversationId === null ? "hidden" : "flex"}`}>
        {conversationId === null ? (
          <Quiet icon="mail" title="Choisis une conversation" />
        ) : (
          <Conversation key={conversationId} id={conversationId} overview={overview} back={{ to: pathOf(view, status), label: title }} onChange={onChange} onLeave={() => navigate(pathOf(view, status))} />
        )}
      </section>
    </>
  );
}

// The title and the search: a field on a wide screen, a button that opens it on a phone.
function Heading({ place }: { place: MailPlace }) {
  const navigate = useNavigate();
  const searching = place.view.kind === "search";
  const asked = place.view.kind === "search" ? place.view.query : "";
  const [text, setText] = useState(asked);
  const field = useRef<HTMLInputElement>(null);
  const timer = useRef(0);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  // Another view chosen: the field empties; Back restores what was searched.
  useEffect(() => {
    if (document.activeElement !== field.current) setText(asked);
  }, [asked, searching]);

  const search = (value: string) => {
    setText(value);
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => navigate(value.trim() ? pathOf({ kind: "search", query: value.trim() }) : searching ? "/mail" : pathOf(place.view, place.status), { replace: searching }), 250);
  };

  return (
    <>
      <div className="mb-3 flex min-h-11 items-center justify-between gap-2 pl-1 @min-[60rem]/mail:min-h-9 @min-[60rem]/mail:pl-2.5">
        <h1 data-free-title="" className={`m-0 text-h1-mobile font-black leading-tight text-encre @min-[44rem]/mail:text-h2 ${searching ? "sr-only @min-[44rem]/mail:not-sr-only" : ""}`}>Mail</h1>
        {!searching && (
          <button
            type="button"
            aria-label="Chercher un email"
            onClick={() => navigate("/mail/search")}
            className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-white text-prune shadow-carte-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune @min-[44rem]/mail:hidden"
          >
            <Icon name="recherche" size={20} />
          </button>
        )}
        <div className={`min-w-0 flex-1 items-center gap-2 @min-[44rem]/mail:flex @min-[44rem]/mail:max-w-[300px] @min-[60rem]/mail:hidden ${searching ? "flex" : "hidden"}`}>
          <SearchField text={text} onSearch={search} autoFocus={searching && !asked} />
          {searching && <Link to="/mail" className="flex-none text-courant font-bold text-prune no-underline @min-[44rem]/mail:hidden">Fermer</Link>}
        </div>
      </div>
      <div className="mb-3 hidden @min-[60rem]/mail:block"><SearchField ref={field} text={text} onSearch={search} /></div>
    </>
  );
}

function SearchField({ ref, text, onSearch, autoFocus = false }: { ref?: React.Ref<HTMLInputElement>; text: string; onSearch: (text: string) => void; autoFocus?: boolean }) {
  return (
    <label className="relative flex min-w-0 flex-1 items-center">
      <span className="sr-only">Chercher un email</span>
      <span aria-hidden="true" className="pointer-events-none absolute left-3 text-texte-discret"><Icon name="recherche" size={16} /></span>
      <input
        ref={ref}
        type="search"
        value={text}
        autoFocus={autoFocus}
        placeholder="Chercher un email"
        onChange={(e) => onSearch(e.target.value)}
        className="h-11 w-full rounded-champ border border-encre/14 bg-white pl-[37px] pr-3 text-base text-encre placeholder:text-texte-discret focus:border-prune focus:outline-1 focus:outline-prune md:h-[38px] md:text-courant"
      />
    </label>
  );
}

function Quiet({ icon, title, children }: { icon: "mail"; title: string; children?: ReactNode }) {
  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-2 p-8 text-center">
      <span aria-hidden="true" className="mb-1.5 inline-flex h-[52px] w-[52px] items-center justify-center rounded-full bg-tuile-lavande text-prune"><Icon name={icon} size={22} /></span>
      <h2 className="m-0 text-h2 font-black text-encre">{title}</h2>
      {children}
    </div>
  );
}

function NoMailbox() {
  const me = useMe();
  const admin = me.data?.hubs.find((h) => h.id === me.data?.current_hub?.id)?.role === "admin";
  return (
    <Quiet icon="mail" title="Aucune boîte pour l'instant">
      {admin ? (
        <Link to="/hub/settings/mailboxes" className="mt-2 inline-flex h-[38px] items-center rounded-full bg-encre px-4 text-bouton font-bold text-white no-underline hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">Connecter une boîte</Link>
      ) : (
        <p className="m-0 max-w-sm text-courant text-texte-discret">Un admin du hub peut connecter la première.</p>
      )}
    </Quiet>
  );
}
