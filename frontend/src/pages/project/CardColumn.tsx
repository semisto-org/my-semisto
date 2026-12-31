import { useEffect, useMemo, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { columnKey, tableKey, useColumnPage, type SummaryCard } from "../../api/projectCardTable";
import { useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { Subscribers, Comments, type Target } from "./RecordingThread";
import { ItemActions } from "./ItemActions";
import { Assigned, field as fieldClass, shortDueDate, overdue, label as labelClass, focus, main as mainClass, withoutAccents } from "./cards";
import { TIMEZONE } from "../../lib/dates";

// La page d'une colonne (v1 card_columns/show), celle de Pas maintenant et de
// Terminé : ses cartes en lignes larges, un filtre, « Suivre cette colonne »,
// puis la discussion. Dans Terminé, les cartes sont groupées par jour
// d'achèvement, la plus récente d'abord.

// Une date illisible ne doit jamais faire planter la page (RangeError de Intl).
const day = (iso: string) => {
  const d = new Date(iso);
  if (!iso || Number.isNaN(d.getTime())) return "Date inconnue";
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", timeZone: TIMEZONE }).format(d);
};

const endOf = (c: SummaryCard) => c.finished_on ?? c.completed_at ?? "";

export function CardColumn() {
  const { id = "", columnId = "" } = useParams();
  const valid = [id, columnId].every((n) => /^[1-9]\d*$/.test(n));
  const query = useColumnPage(valid ? id : "", valid ? columnId : "");
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const [text, setText] = useState("");
  const [filter, setFilter] = useState("");
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  const set = useRef(false);
  useEffect(() => {
    if (set.current || !(data || notFound)) return;
    set.current = true;
    title.current?.focus();
  }, [data, notFound]);

  const f = withoutAccents(filter.trim());
  const cards = useMemo(() => (data?.colonne.cartes ?? []).filter((c) => !f || withoutAccents(c.title).includes(f)), [data, f]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={data ? `/projects/${id}/card-tables/${data.tableau.id}` : `/projects/${id}`} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {data ? data.tableau.title : "Projet"}
        </Link>
        {data && <span className="text-encre-douce">{data.projet.name}</span>}
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Colonne introuvable
          </h1>
          <p className="m-0 text-encre-douce">Cette colonne est introuvable, ou tu n'y as pas accès.</p>
        </>
      ) : data ? (
        <>
          <h1 ref={title} tabIndex={-1} className={`m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black focus:outline-none ${data.colonne.kind === "done" ? "text-ton-succes" : "text-encre"}`}>
            {data.colonne.name}
          </h1>
          <div className="flex flex-wrap items-end gap-3">
            {data.projet.writable && data.colonne.kind !== "done" && (
              <Link to={`/projects/${id}/card-tables/${data.tableau.id}/cards/new?column=${data.colonne.id}`} className={mainClass}>
                Ajouter une carte
              </Link>
            )}
            <div className="flex flex-col gap-1">
              <label htmlFor="filtre-colonne" className={labelClass}>
                Filtrer les cartes
              </label>
              <input id="filtre-colonne" type="search" value={filter} onChange={(e) => setFilter(e.target.value)} className={`${fieldClass} w-64`} />
            </div>
          </div>
          <section aria-labelledby="cartes-de-la-colonne" className="overflow-hidden rounded-xl border border-encre/10 bg-fond-vide/60">
            <h2 id="cartes-de-la-colonne" className="m-0 border-b border-encre/10 px-4 py-2 text-xs font-bold uppercase tracking-[0.12em] text-encre-douce">
              {cards.length} carte{cards.length > 1 ? "s" : ""}
            </h2>
            {cards.length === 0 ? (
              <p className="m-0 px-4 py-10 text-center text-encre-douce">{filter ? "Aucune carte ne correspond." : "Rien ici, pour l'instant."}</p>
            ) : data.colonne.kind === "done" ? (
              groups(cards).map(([date, list]) => (
                <div key={date}>
                  <h3 className="m-0 border-b border-encre/7 bg-fond-vide px-4 py-1.5 text-center text-xs font-semibold uppercase tracking-[0.12em] text-encre-douce">{day(date)}</h3>
                  <Rows projetId={id} cartes={list} date={data.date} finished />
                </div>
              ))
            ) : (
              <Rows projetId={id} cartes={cards} date={data.date} finished={false} />
            )}
          </section>
          <Thread data={data} projetId={id} announce={announce} texte={text} setText={setText} />
        </>
      ) : initialFailure(query) ? (
        <Failure quoi="la colonne" query={query} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la colonne…
        </p>
      )}
    </div>
  );
}

// Terminé : par jour d'achèvement, du plus récent au plus ancien.
function groups(cards: SummaryCard[]): [string, SummaryCard[]][] {
  const sort = [...cards].sort((a, b) => endOf(b).localeCompare(endOf(a)));
  const by = new Map<string, SummaryCard[]>();
  for (const c of sort) {
    const key = endOf(c);
    const d = new Date(key);
    const j = key && !Number.isNaN(d.getTime()) ? new Intl.DateTimeFormat("sv-SE", { timeZone: TIMEZONE }).format(d) : "";
    by.set(j, [...(by.get(j) ?? []), c]);
  }
  return [...by.entries()].map(([j, l]) => [j ? `${j}T12:00:00Z` : "", l]);
}

function Rows({ projetId: projectId, cartes: cards, date, finished }: { projetId: string; cartes: SummaryCard[]; date: string; finished: boolean }) {
  return (
    <ul className="m-0 list-none divide-y divide-encre/7 p-0">
      {cards.map((c) => (
        <li key={c.id} className="flex flex-wrap items-center gap-3 px-4 py-1">
          <div className="min-w-0 flex-1">
            <Link to={`/projects/${projectId}/cards/${c.id}`} className={`inline-flex min-h-11 items-center text-[15px] [overflow-wrap:anywhere] ${finished ? "text-encre-douce" : "text-encre"} hover:underline ${focus}`}>
              {c.title}
            </Link>
            <p className="m-0 text-xs text-encre-douce">
              {c.author ? `Ajoutée par ${c.author.name}` : ""}
              {c.due_on && (
                <>
                  {c.author ? " · " : ""}
                  <span className={!finished && overdue(c.due_on, date) ? "font-bold text-alerte" : ""}>
                    <span className="sr-only">échéance le </span>
                    <time dateTime={c.due_on}>{shortDueDate(c.due_on)}</time>
                  </span>
                </>
              )}
            </p>
          </div>
          <Assigned personnes={c.assignees} />
        </li>
      ))}
    </ul>
  );
}

function Thread({ data, projetId: projectId, announce, texte: text, setText }: { data: NonNullable<ReturnType<typeof useColumnPage>["data"]>; projetId: string; announce: (t: string) => void; texte: string; setText: (t: string) => void }) {
  const target: Target = {
    ...data,
    genre: "colonne",
    recordingId: data.colonne.id,
    cles: [columnKey(projectId, data.colonne.id), tableKey(projectId, data.tableau.id)],
  };
  return (
    <section aria-label="Discussion de la colonne" className="flex flex-col gap-4">
      <Subscribers cible={target} announce={announce} />
      {/* Le signet et « Copier le lien » de la barre de la v1 (le reste, selon ce que le serveur offre pour une colonne). */}
      <ItemActions recordingId={data.colonne.id} hubId={data.projet.hub_id} announce={announce} nom="cette colonne" />
      <Comments cible={target} announce={announce} texte={text} setText={setText} />
    </section>
  );
}

