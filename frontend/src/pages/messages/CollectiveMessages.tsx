import { useCallback, useEffect, useRef, useState } from "react";
import { ButtonContent, PageHeaderActions, classesButton } from "../../ui/Button";
import { Link, useSearchParams } from "react-router";
import { SearchInput, SegmentedControl } from "../../ui/Fields";
import { SearchSelect } from "../../ui/SearchSelect";
import { ApiError } from "../../api/client";
import { useCollectiveMessages, visibleByInLight, type OnlineCollectiveMessage } from "../../api/hubMessages";
import { addDays, listDate, itYa, dayOf, mondayOf, yearMonth } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { useArrivalAnnouncement } from "../project/arrivalAnnouncement";

// La section « Discussions » du collectif, hors projet (Michael, 2026-12-15), à côté
// de la Bibliothèque et des Tâches. Tous les membres actifs la lisent et y
// publient. Un message peut être restreint à des groupes : sa ligne le dit
// (« Visible par : … »). Les épinglés (par un admin) restent en tête.
//
// Filtres : le texte (au serveur, `?q=`), la catégorie et le groupe (à l'écran),
// et « En cours / Archivés » (au serveur, `?archived=1`). Les épinglés sont des
// cartes en tête ; le reste se range par période (référence de design du
// 2026-12-16 : https://claude.ai/artifact/SiuRVKqEP8U4qCw2TX2WRz).

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const onTitleClass = "m-0 flex items-center gap-1.5 text-[12px] font-black uppercase tracking-[.1em] text-texte-discret";
const cardClass = "rounded-carte bg-white shadow-card";

// « il y a 3 jours » dans la semaine, « 9 déc. » au-delà.
const messageDate = (iso: string, today: string) => {
  const day = dayOf(iso);
  return day >= addDays(today, -6) ? itYa(iso) : listDate(day, today);
};

// La liste se range par période : cette semaine, plus tôt ce mois-ci, puis mois par mois.
function byPeriod(messages: OnlineCollectiveMessage[], today: string) {
  const monday = mondayOf(today);
  const month = today.slice(0, 7);
  const groups: { titre: string; messages: OnlineCollectiveMessage[] }[] = [];
  for (const m of messages) {
    const day = dayOf(m.created_at);
    const title = day >= monday ? "Cette semaine" : day.slice(0, 7) === month ? "Plus tôt ce mois-ci" : yearMonth(day);
    const last = groups[groups.length - 1];
    if (last?.titre === title) last.messages.push(m);
    else groups.push({ titre: title, messages: [m] });
  }
  return groups;
}

const commentsInLight = (n: number) => `${n} commentaire${n > 1 ? "s" : ""}`;
const messagesInLight = (n: number) => `${n} message${n > 1 ? "s" : ""}`;

// Le filtre de groupe : tous, ouverts à tous, ou ceux qui visent un groupe.
const ALL = "";
const OPEN = "ouverts";

export function CollectiveMessages() {
  const [params, setParams] = useSearchParams();
  const q = (params.get("q") ?? "").trim();
  const archives = params.get("archived") === "1";
  const query = useCollectiveMessages({ q, archives });
  const [text, setText] = useState(() => params.get("q") ?? "");
  const set = useCallback(
    (key: string, value: string) =>
      setParams(
        (av) => {
          const continuation = new URLSearchParams(av);
          if (value) continuation.set(key, value);
          else continuation.delete(key);
          return continuation;
        },
        { replace: true },
      ),
    [setParams],
  );
  useEffect(() => {
    if (text.trim() === q) return;
    const timer = window.setTimeout(() => set("q", text.trim()), 300);
    return () => window.clearTimeout(timer);
  }, [text, q, set]);

  const title = useRef<HTMLHeadingElement>(null);
  const [arrival, setArrival] = useState("");
  const announceArrival = useCallback((t: string) => setArrival(t), []);
  const data = query.data;
  useArrivalAnnouncement(Boolean(data), title, announceArrival);

  const [chosenCategory, setChosenCategory] = useState<string | null>(() => params.get("category"));
  const [group, setGroup] = useState<string>(ALL);
  const category = data?.categories.find((c) => String(c.id) === chosenCategory) ?? null;
  const inGroup = (m: OnlineCollectiveMessage) =>
    group === ALL || (group === OPEN ? m.groupes.length === 0 : m.groupes.some((g) => String(g.id) === group));
  const all = (data?.messages ?? []).filter(inGroup);
  const visible = all.filter((m) => !category || m.category?.id === category.id);
  const account = (id: number | null) => (id === null ? all.length : all.filter((m) => m.category?.id === id).length);
  const pinned = visible.filter((m) => m.epingle);
  const other = visible.filter((m) => !m.epingle);
  const today = dayOf(new Date());
  const periods = byPeriod(other, today);
  const filter = Boolean(q || category || group !== ALL);

  const refusal = query.error instanceof ApiError ? query.error : null;
  const announcement = query.isPending || query.isPlaceholderData || !filter ? "" : `${messagesInLight(visible.length)} affiché${visible.length > 1 ? "s" : ""}.`;

  return (
    <div className="flex max-w-page flex-col gap-7 pb-reserve-bas pt-page-haut">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div className="flex min-w-0 flex-col gap-2">
          <h1 ref={title} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
            Discussions
          </h1>
          <p className="m-0 max-w-3xl text-corps text-texte-discret">Les annonces, les nouvelles et la veille du collectif, hors projet.</p>
        </div>
        {data?.projet.writable && (
          <PageHeaderActions>
            <Link to="/messages/new" className={classesButton("create", true)}>
              <ButtonContent variant="create" enTete>
                Nouveau message
              </ButtonContent>
            </Link>
          </PageHeaderActions>
        )}
      </header>

      <p role="status" className="sr-only">
        {arrival || announcement}
      </p>

      {refusal && [403, 404].includes(refusal.status) ? (
        <p className="m-0 text-encre-douce">Cette section est réservée aux membres actifs du collectif.</p>
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement des messages…
        </p>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les messages.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${buttonClass} bg-vert-action text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <div className="flex flex-col gap-4">
            <div role="search" className="flex flex-wrap items-center gap-2">
              <SearchInput
                id="filtre-messages-collectif"
                label="Chercher dans les messages"
                className="min-w-0 flex-1 basis-56"
                value={text}
                onChange={(e) => {
                  setText(e.target.value);
                  setArrival("");
                }}
                placeholder="Chercher un titre, un mot…"
                title="Réduit les messages : le titre et le texte."
              />
              <SegmentedControl
                label="Messages en cours ou archivés"
                valeur={archives ? "archives" : "en-cours"}
                onChange={(v) => set("archived", v === "archives" ? "1" : "")}
                choix={[
                  { valeur: "en-cours", libelle: "En cours" },
                  { valeur: "archives", libelle: "Archivés" },
                ]}
              />
              {data.groupes.length > 0 && (
                <SearchSelect
                  etiquette="Visible par"
                  className="w-full sm:w-60"
                  valeur={group}
                  onChoose={setGroup}
                  options={[
                    { valeur: ALL, libelle: "Toutes les audiences" },
                    { valeur: OPEN, libelle: "Ouverts à tous les membres" },
                    ...data.groupes.map((g) => ({ valeur: String(g.id), libelle: `Réservés à ${g.name}`, groupe: "Groupes" })),
                  ]}
                />
              )}
            </div>

            <div className="flex flex-wrap items-center gap-x-2 gap-y-2">
              <div role="group" aria-label="Catégories" className="flex flex-wrap items-center gap-2">
                <Filter actif={category === null} onClick={() => setChosenCategory(null)} nombre={account(null)}>
                  Toutes
                </Filter>
                {/* Une catégorie sans message ne s'affiche pas, sauf si elle est choisie. */}
                {data.categories.filter((c) => c.id === category?.id || account(c.id) > 0).map((c) => (
                  <Filter key={c.id} actif={category?.id === c.id} onClick={() => setChosenCategory(String(c.id))} nombre={account(c.id)}>
                    {c.label}
                  </Filter>
                ))}
              </div>
              {data.admin && (
                <Link
                  to="/messages/categories"
                  className="ml-auto inline-flex min-h-11 items-center gap-1.5 rounded-full px-2 text-secondaire font-bold text-texte-discret no-underline hover:text-encre focus-visible:outline-2 focus-visible:outline-prune md:min-h-8"
                >
                  <Icon name="pencil" size={15} />
                  Gérer les catégories
                </Link>
              )}
            </div>
          </div>

          {visible.length === 0 ? (
            <div className="rounded-vide bg-fond-vide px-5 py-8 text-center">
              <p className="m-0 font-bold text-encre">
                {filter ? "Aucun message ne correspond à ces filtres." : archives ? "Aucun message archivé." : "Aucun message pour l'instant."}
              </p>
              {!filter && !archives && (
                <p className="m-0 mt-1 text-sm text-encre-douce">
                  Publie le premier, ou range ici un message d'un projet (bouton « Déplacer vers Discussions » sur sa page).
                </p>
              )}
            </div>
          ) : (
            <>
              {pinned.length > 0 && (
                <section aria-labelledby="t-epingles" className="flex flex-col gap-3">
                  <h2 id="t-epingles" className={onTitleClass}>
                    <span className="text-point-miel">{PINNED}</span>
                    Épinglés
                  </h2>
                  <ul className="m-0 grid list-none grid-cols-1 gap-3.5 p-0 md:grid-cols-2">
                    {pinned.map((m) => (
                      <PinnedCard key={m.id} m={m} aujourdhui={today} />
                    ))}
                  </ul>
                </section>
              )}
              {periods.map((p, i) => (
                <section key={p.titre} aria-labelledby={`t-periode-${i}`} className="flex flex-col gap-3">
                  <h2 id={`t-periode-${i}`} className={onTitleClass}>
                    {p.titre}
                  </h2>
                  <ul className={`m-0 list-none p-1.5 ${cardClass}`}>
                    {p.messages.map((m) => (
                      <Row key={m.id} m={m} aujourdhui={today} />
                    ))}
                  </ul>
                </section>
              ))}
            </>
          )}
        </>
      )}
    </div>
  );
}

const PINNED = (
  <svg aria-hidden="true" viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 17v5M9 3h6l-1 6 3 3v2H7v-2l3-3z" />
  </svg>
);

function Filter({ actif: active, onClick, nombre: number, children }: { actif: boolean; onClick: () => void; nombre: number; children: React.ReactNode }) {
  return (
    <button
      type="button"
      aria-pressed={active}
      onClick={onClick}
      className={`inline-flex min-h-11 items-center gap-1.5 rounded-full px-[13px] text-secondaire font-bold [overflow-wrap:anywhere] md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune ${active ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/14 hover:ring-prune/40"}`}
    >
      {children}
      <span className={`text-[12px] ${active ? "text-white/75" : "text-texte-discret"}`}>
        <span className="sr-only">, </span>
        {number}
        <span className="sr-only"> {number > 1 ? "messages" : "message"}</span>
      </span>
    </button>
  );
}

// La pastille d'un message réservé à des groupes : un cadenas et leurs noms, en
// gris discret (le jaune reste pour ce qui demande une action).
export function RestrictedBadge({ groupes: groups }: { groupes: { id: number; name: string }[] }) {
  const text = visibleByInLight(groups);
  if (!text) return null;
  return (
    <span className="inline-flex flex-none items-center gap-1 whitespace-nowrap text-encre-douce">
      <Icon name="cadenas" size={13} />
      {text}
    </span>
  );
}

function CategoryBadge({ label }: { label: string }) {
  return <span className="flex-none rounded-full bg-tuile-lavande px-2 py-px text-[12px] font-bold text-prune">{label}</span>;
}

function PinnedCard({ m, aujourdhui: today }: { m: OnlineCollectiveMessage; aujourdhui: string }) {
  const author = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className={`relative flex flex-col gap-2 px-[22px] py-5 transition-shadow hover:shadow-card-hover ${cardClass}`}>
      <p className="m-0 flex flex-wrap items-center gap-2 text-[12px] text-texte-discret">
        <span aria-hidden="true">
          <Avatar name={author} size={22} />
        </span>
        <span>
          {author} · <time dateTime={m.created_at}>{messageDate(m.created_at, today)}</time>
        </span>
        <span className="ml-auto flex flex-wrap items-center gap-2">
          <RestrictedBadge groupes={m.groupes} />
          {m.category && <CategoryBadge label={m.category.label} />}
        </span>
      </p>
      <h3 className="m-0 text-[17px] font-black leading-snug [overflow-wrap:anywhere]">
        <AppLink m={m} />
      </h3>
      {m.extrait && <p className="m-0 line-clamp-2 text-sm leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{m.extrait}</p>}
    </li>
  );
}

// Le lien du titre couvre toute la carte ou toute la ligne.
function AppLink({ m }: { m: OnlineCollectiveMessage }) {
  return (
    <Link
      to={`/messages/${m.id}`}
      className="text-inherit no-underline after:absolute after:inset-0 after:rounded-[inherit] after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune"
    >
      {m.title}
      {!m.lu && <span className="sr-only"> (non lu)</span>}
    </Link>
  );
}

function Row({ m, aujourdhui: today }: { m: OnlineCollectiveMessage; aujourdhui: string }) {
  const author = m.auteur?.name ?? "Quelqu'un";
  return (
    <li className="relative grid grid-cols-[8px_36px_minmax(0,1fr)] items-center gap-x-3 rounded-2xl py-3.5 pl-2.5 pr-4 hover:bg-survol-liste md:grid-cols-[8px_40px_minmax(0,1fr)_auto]">
      <span aria-hidden="true" className={`h-2 w-2 rounded-full ${m.lu ? "" : "bg-prune"}`} />
      <span aria-hidden="true" className="flex">
        <Avatar name={author} size={40} />
      </span>
      <div className="flex min-w-0 flex-col gap-1">
        <h3 className={`m-0 truncate text-base leading-snug ${m.lu ? "font-bold text-encre-douce" : "font-black text-encre"}`}>
          <AppLink m={m} />
        </h3>
        <p className="m-0 flex min-w-0 flex-wrap items-center gap-x-2 gap-y-1 text-[13px] text-texte-discret md:flex-nowrap">
          <span className="flex-none">
            {author} · <time dateTime={m.created_at}>{messageDate(m.created_at, today)}</time>
          </span>
          {m.category && <CategoryBadge label={m.category.label} />}
          <RestrictedBadge groupes={m.groupes} />
          {m.extrait && <span className="hidden min-w-0 truncate text-filet-champ md:inline">{m.extrait}</span>}
        </p>
      </div>
      {m.commentaires > 0 && (
        <span className="col-start-3 flex items-center gap-1 text-[13px] text-texte-discret md:col-start-auto">
          <Icon name="messaging" size={15} />
          <span aria-hidden="true">{m.commentaires}</span>
          <span className="sr-only">{commentsInLight(m.commentaires)}</span>
        </span>
      )}
    </li>
  );
}
