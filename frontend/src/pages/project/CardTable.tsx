import { forwardRef, useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  readDestination,
  useAddColumn,
  useArchiveColumn,
  useMove,
  useWatch,
  useDiscardColumn,
  useOrderColumns,
  useSettle,
  useFold,
  useReopenColumn,
  useCardTable,
  type SummaryCard,
  type Column,
  type Destination,
  type CardTable as Table,
} from "../../api/projectCardTable";
import { useAnnouncer } from "../../lib/announce";
import { ToolActions } from "./ToolActions";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Failure, initialFailure } from "../../ui/Failure";
import {
  Assigned,
  COLOR_NAMES,
  accent,

  field as fieldClass,
  subtle as subtleClass,
  shortDueDate,
  overdue,
  label as labelClass,
  focus,
  uploadIndex,
  main as mainClass,
  refusal,
  withoutAccents,
  secondary as secondaryClass,
  surface,
  tint as tintOf,
  useFocusAfter,
} from "./cards";

// Le tableau de cartes d'un projet, après la v1 (card_tables/show) : Triage en
// bandeau, les colonnes de travail côte à côte, Pas maintenant et Terminé en
// rails qui ouvrent leur propre page. Une carte se déplace en la glissant, ou
// au clavier par « Déplacer » (destination et position) ; une colonne se
// réordonne par sa poignée ou par « Monter » et « Descendre ».

type Zone = "actives" | "attente";

// Où insérer la carte dans l'ordre de la colonne (cartes en attente comprises).
// `i` est l'index parmi les cartes VISIBLES de la zone : sous filtre, il est
// retraduit en position dans la liste non filtrée.
function positionFor(column: Column, cardId: number, zone: Zone, i: number, filter = ""): number {
  const all = column.cartes.filter((c) => c.id !== cardId);
  const inZone = all.filter((c) => c.on_hold === (zone === "attente"));
  const visible = filter === "" ? inZone : inZone.filter((c) => withoutAccents(c.title).includes(filter));
  if (i < visible.length) return all.indexOf(visible[i]!);
  if (visible.length > 0) return all.indexOf(visible[visible.length - 1]!) + 1;
  if (inZone.length > 0) return all.indexOf(inZone[inZone.length - 1]!) + 1;
  return zone === "attente" ? all.length : 0;
}

type Ctx = {
  data: Table;
  projetId: string;
  writable: boolean;
  hubId: number;
  announce: (t: string) => void;
  erreur: (t: string | null) => void;
  deplacer: (card: SummaryCard, target: Destination, to: string) => void;
  dragged: number | null;
  setDragged: (id: number | null) => void;
  draggedColumn: number | null;
  setDraggedColumn: (id: number | null) => void;
  moveColumn: (id: number, before: number | null) => void;
  filtre: string;
  focusCard: (id: number, columnId?: number) => void;
  // Le focus de page : le premier des sélecteurs qui existe, sinon le titre.
  focusPage: (...selectors: string[]) => void;
};

export function CardTable() {
  const { id = "", tableId = "" } = useParams();
  const valid = [id, tableId].every((n) => /^[1-9]\d*$/.test(n));
  const query = useCardTable(valid ? id : "", valid ? tableId : "");
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const data = query.data;
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));

  useArrivalAnnouncement(Boolean(data), title, announce);
  const ready = Boolean(data) || notFound;
  const set = useRef(false);
  useEffect(() => {
    if (!ready || set.current) return;
    set.current = true;
    title.current?.focus();
  }, [ready]);

  return (
    <div className="flex flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valid ? `/projects/${id}` : "/projects"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {data ? data.projet.name : "Projet"}
        </Link>
      </nav>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {notFound ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Tableau introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce tableau est introuvable, ou tu n'y as pas accès.{" "}
            <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
              Voir les projets
            </Link>
          </p>
        </>
      ) : data ? (
        <Page data={data} projetId={id} titre={title} announce={announce} />
      ) : initialFailure(query) ? (
        <Failure quoi="le tableau" query={query} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du tableau…
        </p>
      )}
    </div>
  );
}

// Les colonnes archivées du tableau (v1 : « Colonnes archivées (n) », qui menait aux
// archives du projet) : on les voit ici et on les rouvre avec leurs cartes. Il faut
// pouvoir écrire dans le projet ; un projet en lecture les montre sans bouton.
function ArchivedColumns({ ctx }: { ctx: Ctx }) {
  const { data, projetId: projectId, hubId, writable } = ctx;
  const [open, setOpen] = useState(false);
  const reopen = useReopenColumn(projectId);
  const list = data.colonnes_archivees;
  const id = useId();
  return (
    <div className="flex min-w-0 flex-col gap-2" data-testid="colonnes-archivees">
      <button
        type="button"
        data-archived-toggle
        aria-expanded={open}
        aria-controls={`${id}-liste`}
        onClick={() => setOpen((o) => !o)}
        className={subtleClass}
      >
        Colonnes archivées ({list.length})
      </button>
      {open && (
        <ul id={`${id}-liste`} aria-label="Colonnes archivées" className="m-0 flex list-none flex-col gap-2 p-0">
          {list.map((c) => (
            <li key={c.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-encre/10 bg-white px-3 py-1">
              <span className="min-w-0 break-words font-bold text-encre [overflow-wrap:anywhere]">{c.name}</span>
              <span className="text-sm text-texte-discret">{c.cartes === 0 ? "Aucune carte" : c.cartes === 1 ? "1 carte" : `${c.cartes} cartes`}</span>
              {writable && (
                <button
                  type="button"
                  aria-disabled={reopen.isPending || undefined}
                  aria-label={`Rouvrir la colonne « ${c.name} »`}
                  onClick={() => {
                    if (reopen.isPending) return;
                    ctx.erreur(null);
                    reopen.mutate(
                      { hubId, id: c.id },
                      {
                        onSuccess: () => {
                          ctx.announce(`Colonne « ${c.name} » rouverte avec ses cartes.`);
                          ctx.focusPage(`[data-column-link="${c.id}"]`, "[data-archived-toggle]");
                        },
                        onError: (e) => ctx.erreur(refusal(e, "La colonne n'a pas pu être rouverte. Réessaie.")),
                      },
                    );
                  }}
                  className={secondaryClass}
                >
                  Rouvrir
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Page({ data, projetId: projectId, titre: title, announce }: { data: Table; projetId: string; titre: React.RefObject<HTMLHeadingElement | null>; announce: (t: string) => void }) {
  const writable = data.projet.writable;
  const hubId = data.projet.hub_id;
  const [params, setParams] = useSearchParams();
  const filter = params.get("filter") ?? "";
  const setFilter = (v: string) =>
    setParams(
      (p) => {
        const n = new URLSearchParams(p);
        if (v) n.set("filter", v);
        else n.delete("filter");
        return n;
      },
      { replace: true },
    );
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const [dragged, setDragged] = useState<number | null>(null);
  const [draggedColumn, setDraggedColumn] = useState<number | null>(null);
  const after = useFocusAfter();
  const move = useMove(projectId);
  const order = useOrderColumns(projectId, data.tableau.id);

  const say = (t: string | null) => {
    setError(t);
    if (t) setNError((n) => n + 1);
  };

  const ctx: Ctx = {
    data,
    projetId: projectId,
    writable,
    hubId,
    announce,
    erreur: say,
    dragged,
    setDragged,
    draggedColumn,
    setDraggedColumn,
    filtre: withoutAccents(filter.trim()),
    // Une carte qui sort du tableau visible (Terminé, Pas maintenant, colonne repliée,
    // hors filtre) n'a plus de lien : le focus va au rail ou à la colonne de destination, sinon au titre.
    focusCard: (id, columnId) =>
      after(() => {
        const q = (sel: string) => document.querySelector<HTMLElement>(sel);
        return (
          q(`[data-card-link="${id}"]`) ??
          (columnId !== undefined ? (q(`[data-column-link="${columnId}"]`) ?? q(`[data-column-toggle="${columnId}"]`)) : null) ??
          title.current
        );
      }),
    focusPage: (...selectors) =>
      after(() => {
        for (const sel of selectors) {
          const el = document.querySelector<HTMLElement>(sel);
          if (el) return el;
        }
        return title.current;
      }),
    deplacer: (card, target, to) => {
      say(null);
      move.mutate(
        { hubId, carteId: card.id, ...target },
        {
          onSuccess: () => {
            announce(`Carte « ${card.title} » déplacée vers « ${to} ».`);
            ctx.focusCard(card.id, target.colonneId);
          },
          onError: (e) => {
            const t = refusal(e, "La carte n'a pas pu être déplacée. Réessaie.");
            say(t);
            announce(t);
          },
        },
      );
    },
    moveColumn: (id, before) => {
      const work = data.colonnes.filter((c) => c.kind === "normal").map((c) => c.id);
      const without = work.filter((x) => x !== id);
      const i = before === null ? without.length : without.indexOf(before);
      if (i < 0) return;
      without.splice(i, 0, id);
      if (without.every((x, k) => x === work[k])) return;
      say(null);
      const name = data.colonnes.find((c) => c.id === id)?.name ?? "";
      order.mutate(
        { hubId, ids: without },
        {
          onSuccess: () => {
            announce(`Colonne « ${name} » déplacée en position ${without.indexOf(id) + 1} sur ${without.length}.`);
            after(() => document.querySelector<HTMLElement>(`[data-column-menu="${id}"]`));
          },
          onError: (e) => say(refusal(e, "Les colonnes n'ont pas pu être réordonnées.")),
        },
      );
    },
  };

  const triage = data.colonnes.find((c) => c.kind === "triage");
  const work = data.colonnes.filter((c) => c.kind === "normal");
  const notNow = data.colonnes.find((c) => c.kind === "not_now");
  const finished = data.colonnes.find((c) => c.kind === "done");
  const first = data.colonnes[0];

  // Sous filtre, une colonne devenue vide disparaît ; hors filtre, toutes restent.
  const visible = (c: Column | undefined) => c !== undefined && (ctx.filtre === "" || filteredCards(c, ctx.filtre).length > 0);
  const total = data.colonnes.reduce((n, c) => n + c.cartes.length, 0);
  const found = data.colonnes.reduce((n, c) => n + filteredCards(c, ctx.filtre).length, 0);

  return (
    <>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black text-encre focus:outline-none">
          {data.tableau.title}
        </h1>
        {data.projet.archived && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Projet archivé</span>}
      </div>
      <ToolActions recordingId={data.tableau.id} hubId={data.projet.hub_id} announce={announce} />

      <div className="flex flex-wrap items-end gap-3">
        <div className="flex flex-col gap-1">
          <label htmlFor="filtre-cartes" className={labelClass}>
            Filtrer les cartes
          </label>
          <div className="flex items-center gap-2">
            <input
              id="filtre-cartes"
              type="search"
              value={filter}
              onChange={(e) => setFilter(e.target.value)}
              placeholder="Titre d'une carte"
              className={`${fieldClass} w-64`}
            />
            {filter && (
              <button type="button" onClick={() => setFilter("")} className={subtleClass}>
                Effacer le filtre
              </button>
            )}
          </div>
        </div>
        {writable && first && (
          <Link to={`/projects/${projectId}/card-tables/${data.tableau.id}/cards/new?column=${first.id}`} className={mainClass}>
            Ajouter une carte
          </Link>
        )}
        {data.colonnes_archivees.length > 0 && <ArchivedColumns ctx={ctx} />}
      </div>

      {ctx.filtre !== "" && (
        <p role="status" className="m-0 text-sm text-encre-douce">
          {found === 0 ? "Aucune carte ne correspond." : `${found} carte${found > 1 ? "s" : ""} sur ${total}.`}
        </p>
      )}
      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}

      <div className="flex flex-col gap-4 lg:flex-row">
        <div className="flex min-w-0 flex-1 flex-col gap-4">
          {visible(triage) && <ViewColumn ctx={ctx} colonne={triage!} horizontal />}
          <div className="flex flex-col gap-2 lg:flex-row lg:flex-nowrap lg:overflow-x-auto lg:pb-2" data-testid="colonnes-de-travail">
            {work.filter(visible).map((c, i, list) => (
              <ViewColumn key={c.id} ctx={ctx} colonne={c} rang={{ i, sur: list.length, precedente: list[i - 1]?.id ?? null, suivante: list[i + 1]?.id ?? null }} />
            ))}
            {writable && ctx.filtre === "" && <AddColumn ctx={ctx} />}
          </div>
          {work.length === 0 && ctx.filtre === "" && !writable && <p className="m-0 text-texte-discret">Aucune colonne de travail pour l'instant.</p>}
        </div>
        {(visible(notNow) || visible(finished)) && (
          <div className="flex shrink-0 flex-row gap-4 lg:w-16 lg:flex-col">
            {visible(notNow) && <Rail ctx={ctx} colonne={notNow!} />}
            {visible(finished) && <Rail ctx={ctx} colonne={finished!} />}
          </div>
        )}
      </div>
    </>
  );
}

const filteredCards = (c: Column, filter: string) => (filter === "" ? c.cartes : c.cartes.filter((k) => withoutAccents(k.title).includes(filter)));

// Pas maintenant et Terminé : un rail vertical qui ouvre la page de la colonne,
// et qui reçoit aussi une carte lâchée dessus.
function Rail({ ctx, colonne: column }: { ctx: Ctx; colonne: Column }) {
  const n = filteredCards(column, ctx.filtre).length;
  const [hover, setHover] = useState(false);
  return (
    <Link
      to={`/projects/${ctx.projetId}/columns/${column.id}`}
      style={surface(column, "to left")}
      data-testid={`rail-${column.kind}`}
      data-column-link={column.id}
      onDragOver={(e) => {
        if (ctx.dragged === null) return;
        e.preventDefault();
        setHover(true);
      }}
      onDragLeave={() => setHover(false)}
      onDrop={(e) => {
        setHover(false);
        if (ctx.dragged === null) return;
        e.preventDefault();
        const card = ctx.data.colonnes.flatMap((c) => c.cartes).find((c) => c.id === ctx.dragged);
        ctx.setDragged(null);
        if (card) ctx.deplacer(card, { colonneId: column.id, enAttente: false }, column.name);
      }}
      className={`group flex min-h-11 flex-1 flex-row items-center justify-center gap-3 rounded px-3 py-3 text-encre no-underline hover:brightness-95 lg:min-h-32 lg:flex-col lg:px-0 lg:py-4 ${focus} ${hover ? "ring-2 ring-prune" : ""}`}
    >
      <span className="text-xs font-bold" aria-hidden="true">
        {n}
      </span>
      <span className="text-xs font-semibold uppercase tracking-[0.18em] lg:[transform:rotate(180deg)] lg:[writing-mode:vertical-rl]">
        {column.name}
        <span className="sr-only">
          , {n} carte{n > 1 ? "s" : ""}. Ouvrir la colonne.
        </span>
      </span>
    </Link>
  );
}

function AddColumn({ ctx }: { ctx: Ctx }) {
  const [open, setOpen] = useState(false);
  const [title, setTitle] = useState("");
  const [error, setError] = useState<string | null>(null);
  const button_ = useRef<HTMLButtonElement>(null);
  const fieldRef = useRef<HTMLInputElement>(null);
  const add = useAddColumn(ctx.projetId, ctx.data.tableau.id);
  const after = useFocusAfter();
  const fieldId = useId();
  useEffect(() => {
    if (open) fieldRef.current?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    setError(null);
    setTitle("");
    after(() => button_.current);
  };
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!title.trim()) {
      setError("Donne un nom à la colonne.");
      fieldRef.current?.focus();
      return;
    }
    add.mutate(
      { hubId: ctx.hubId, title: title.trim() },
      {
        onSuccess: () => {
          ctx.announce(`Colonne « ${title.trim()} » ajoutée.`);
          close();
        },
        onError: (er) => setError(refusal(er, "La colonne n'a pas pu être ajoutée. Réessaie.")),
      },
    );
  };

  if (!open) {
    return (
      <div className="shrink-0 pt-1">
        <button ref={button_} type="button" data-add-column onClick={() => setOpen(true)} className={`${secondaryClass} border-dashed`}>
          Ajouter une colonne
        </button>
      </div>
    );
  }
  return (
    <form onSubmit={send} noValidate className="flex w-full shrink-0 flex-col gap-2 rounded-lg border border-encre/10 bg-white p-3 lg:w-64" onKeyDown={(e) => e.key === "Escape" && close()}>
      <label htmlFor={fieldId} className={labelClass}>
        Nom de la colonne
      </label>
      <input
        id={fieldId}
        ref={fieldRef}
        value={title}
        onChange={(e) => setTitle(e.target.value)}
        placeholder="ex. « Montée »"
        aria-invalid={error ? true : undefined}
        aria-describedby={error ? `${fieldId}-erreur` : undefined}
        className={fieldClass}
      />
      {error && (
        <p id={`${fieldId}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={add.isPending || undefined} className={mainClass}>
          {add.isPending ? "Ajout…" : "Ajouter la colonne"}
        </button>
        <button type="button" onClick={close} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

type Rank = { i: number; sur: number; precedente: number | null; suivante: number | null };

function ViewColumn({ ctx, colonne: column, horizontal = false, rang: rank }: { ctx: Ctx; colonne: Column; horizontal?: boolean; rang?: Rank }) {
  const { writable } = ctx;
  const cards = filteredCards(column, ctx.filtre);
  const active = cards.filter((c) => !c.on_hold);
  const pending = cards.filter((c) => c.on_hold);
  const fold = useFold(ctx.projetId);
  const after = useFocusAfter();
  const titleId = useId();
  const [hover, setHover] = useState<Zone | "colonne" | null>(null);
  const toggled = useRef<HTMLButtonElement>(null);
  const folded = column.collapsed;

  const toggle = () => {
    if (fold.isPending) return;
    fold.mutate(
      { hubId: ctx.hubId, id: column.id },
      {
        onSuccess: (r) => {
          ctx.announce(r.collapsed ? `Colonne « ${column.name} » repliée.` : `Colonne « ${column.name} » dépliée.`);
          after(() => document.querySelector<HTMLElement>(`[data-column-toggle="${column.id}"]`));
        },
        onError: (e) => ctx.erreur(refusal(e, "La colonne n'a pas pu être repliée.")),
      },
    );
  };

  const drop = (zone: Zone, y: number, zoneEl: HTMLElement) => {
    const id = ctx.dragged;
    ctx.setDragged(null);
    setHover(null);
    if (id === null) return;
    const card = ctx.data.colonnes.flatMap((c) => c.cartes).find((c) => c.id === id);
    if (!card) return;
    const i = uploadIndex(zoneEl, y, id);
    ctx.deplacer(card, { colonneId: column.id, enAttente: zone === "attente", position: positionFor(column, id, zone, i, ctx.filtre) }, zone === "attente" ? `${column.name} : en attente` : column.name);
  };

  const zoneProps = (zone: Zone) => ({
    onDragOver: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.dragged === null) return;
      e.preventDefault();
      e.stopPropagation();
      setHover(zone);
    },
    onDragLeave: () => setHover(null),
    onDrop: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.dragged === null) return;
      e.preventDefault();
      e.stopPropagation();
      drop(zone, e.clientY, e.currentTarget);
    },
  });

  // Une colonne de travail lâchée sur une autre se place avant elle.
  const onColumn = {
    onDragOver: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.draggedColumn === null || column.kind !== "normal") return;
      e.preventDefault();
    },
    onDrop: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.draggedColumn === null || column.kind !== "normal") return;
      e.preventDefault();
      const id = ctx.draggedColumn;
      ctx.setDraggedColumn(null);
      if (id !== column.id) ctx.moveColumn(id, column.id);
    },
  };

  const tint = accent(column) ?? undefined;
  const width = horizontal ? "w-full" : folded ? "w-full lg:w-14 shrink-0" : "w-full lg:w-64 lg:shrink-0";

  if (folded) {
    return (
      <section aria-labelledby={titleId} style={surface(column)} className={`${width} rounded p-3`} data-testid="colonne" {...onColumn}>
        <div className="flex flex-row items-center gap-2 lg:flex-col">
          <FallbackToggle ref={toggled} colonne={column} folded onClick={toggle} writable={writable} />
          <h2 id={titleId} className="m-0 text-xs font-semibold uppercase tracking-[0.18em] text-encre-douce lg:[transform:rotate(180deg)] lg:[writing-mode:vertical-rl]">
            {column.name}
            <span className="sr-only">, repliée, {column.cartes.length} carte{column.cartes.length > 1 ? "s" : ""}</span>
          </h2>
        </div>
      </section>
    );
  }

  return (
    <section aria-labelledby={titleId} style={surface(column)} className={`${width} rounded p-3`} data-testid="colonne" {...(writable ? { ...onColumn } : {})}>
      <div className="flex items-center justify-between gap-2">
        <div className="flex min-w-0 items-baseline gap-1.5">
          <h2 id={titleId} className={`m-0 min-w-0 truncate text-sm font-semibold tracking-tight ${column.kind === "done" ? "text-ton-succes" : "text-encre"}`}>
            {column.name}
          </h2>
          <span className="shrink-0 text-sm font-semibold text-encre-douce" data-testid="compteur">
            <span aria-hidden="true">({cards.length})</span>
            <span className="sr-only">
              , {cards.length} carte{cards.length > 1 ? "s" : ""}
            </span>
          </span>
        </div>
        <div className="flex shrink-0 items-center gap-1">
          {writable && column.kind === "normal" && (
            <span
              role="presentation"
              draggable
              onDragStart={(e) => {
                ctx.setDraggedColumn(column.id);
                e.dataTransfer.setData("text/plain", `colonne-${column.id}`);
                e.dataTransfer.effectAllowed = "move";
              }}
              onDragEnd={() => ctx.setDraggedColumn(null)}
              className="hidden cursor-grab px-1 text-texte-discret lg:inline"
              data-testid="poignee"
              aria-hidden="true"
            >
              ⠿
            </span>
          )}
          {writable && column.collapsible && <FallbackToggle ref={toggled} colonne={column} folded={false} onClick={toggle} writable />}
          {writable && <ColumnMenu ctx={ctx} colonne={column} rang={rank} />}
        </div>
      </div>

      <Watchers colonne={column} />

      <div
        {...(writable ? zoneProps("actives") : {})}
        className={`mt-3 min-h-8 rounded ${horizontal ? "" : ""} ${hover === "actives" ? "ring-2 ring-prune" : ""}`}
        data-testid="zone-actives"
      >
        {active.length > 0 ? (
          <ul aria-label={`Cartes de la colonne ${column.name}`} className={`m-0 list-none gap-2 p-0 ${horizontal ? "flex flex-wrap" : "flex flex-col"}`}>
            {active.map((c) => (
              <ViewCard key={c.id} ctx={ctx} carte={c} colonne={column} tint={tint} horizontal={horizontal} />
            ))}
          </ul>
        ) : (
          <p className="m-0 py-1 text-sm text-texte-discret">{ctx.filtre ? "Aucune carte ne correspond." : "Aucune carte."}</p>
        )}
      </div>

      {column.on_hold_enabled && (
        <div className="mt-3" data-testid="zone-attente-bloc">
          <h3 className="m-0 border-t border-dashed border-filet-champ pt-2 text-xs font-semibold uppercase tracking-[0.12em] text-encre-douce">En attente</h3>
          <div {...(writable ? zoneProps("attente") : {})} className={`mt-2 min-h-8 rounded ${hover === "attente" ? "ring-2 ring-prune" : ""}`} data-testid="zone-attente">
            {pending.length > 0 ? (
              <ul aria-label={`Cartes en attente de la colonne ${column.name}`} className={`m-0 list-none gap-2 p-0 ${horizontal ? "flex flex-wrap" : "flex flex-col"}`}>
                {pending.map((c) => (
                  <ViewCard key={c.id} ctx={ctx} carte={c} colonne={column} tint={tint} horizontal={horizontal} />
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-texte-discret">Rien en attente.</p>
            )}
          </div>
        </div>
      )}

      {writable && (
        <Link
          to={`/projects/${ctx.projetId}/card-tables/${ctx.data.tableau.id}/cards/new?column=${column.id}`}
          className={`mt-3 flex min-h-11 items-center justify-center rounded-lg border border-dashed border-filet-champ px-3 text-sm text-encre no-underline hover:border-prune/40 hover:bg-survol-liste ${focus}`}
        >
          Ajouter une carte
          {" "}<span className="sr-only">dans {column.name}</span>
        </Link>
      )}
    </section>
  );
}



const FallbackToggle = forwardRef<HTMLButtonElement, { colonne: Column; folded: boolean; onClick: () => void; writable: boolean }>(function FallbackToggle(
  { colonne: column, folded, onClick, writable },
  ref,
) {
  if (!writable || !column.collapsible) return null;
  return (
    <button
      ref={ref}
      type="button"
      onClick={onClick}
      aria-expanded={!folded}
      data-column-toggle={column.id}
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
    >
      <span aria-hidden="true">{folded ? "⤢" : "⤡"}</span>
      <span className="sr-only">{folded ? `Déplier la colonne ${column.name}` : `Replier la colonne ${column.name}`}</span>
    </button>
  );
});

function Watchers({ colonne: column }: { colonne: Column }) {
  return (
    <div className="mt-2 flex flex-wrap items-center gap-1.5 text-xs text-encre-douce">
      {column.guetteurs.length > 0 ? (
        <>
          <span>Suivi par</span>
          <ul aria-label="Personnes qui suivent cette colonne" className="m-0 flex list-none gap-1 p-0">
            {column.guetteurs.map((g, i) => (
              <li key={g.id ?? i}>
                <span aria-hidden="true">
                  <Avatar name={g.name} size={22} />
                </span>
                <span className="sr-only">{g.name}</span>
              </li>
            ))}
          </ul>
        </>
      ) : (
        <span>Personne ne suit</span>
      )}
    </div>
  );
}

function ViewCard({ ctx, carte: card, colonne: column, tint, horizontal }: { ctx: Ctx; carte: SummaryCard; colonne: Column; tint: string | undefined; horizontal: boolean }) {
  const finished = column.kind === "done";
  const delay = card.due_on !== null && !finished && overdue(card.due_on, ctx.data.date);
  const [moved, setMoved] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const after = useFocusAfter();
  const under = card.sous_taches;

  return (
    <li
      data-card-id={card.id}
      draggable={ctx.writable}
      onDragStart={(e) => {
        ctx.setDragged(card.id);
        e.dataTransfer.setData("text/plain", `carte-${card.id}`);
        e.dataTransfer.effectAllowed = "move";
      }}
      onDragEnd={() => ctx.setDragged(null)}
      style={tint ? { backgroundColor: `color-mix(in srgb, ${tint} 7%, white)` } : undefined}
      className={`rounded border border-encre/10 px-3 py-2 ${tint ? "" : "bg-white"} ${ctx.dragged === card.id ? "opacity-50" : ""} ${horizontal ? "w-64 shrink-0" : ""}`}
    >
      <Link
        to={`/projects/${ctx.projetId}/cards/${card.id}`}
        data-card-link={card.id}
        draggable={false}
        className={`inline-flex min-h-11 w-full items-center text-sm leading-snug [overflow-wrap:anywhere] ${finished ? "text-texte-discret line-through" : "text-encre"} hover:underline ${focus}`}
      >
        {card.title}
      </Link>
      <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
        {card.due_on && (
          <span className={delay ? "font-bold text-alerte" : ""}>
            <span className="sr-only">Échéance le </span>
            <time dateTime={card.due_on}>{shortDueDate(card.due_on)}</time>
            {delay && <span className="sr-only"> (en retard)</span>}
          </span>
        )}
        {under && (
          <span className="rounded-full bg-tuile-lavande px-1.5" title="Sous-tâches">
            <span aria-hidden="true">
              {under.done}/{under.total}
            </span>
            <span className="sr-only">
              {under.done} sous-tâche{under.done > 1 ? "s" : ""} faite{under.done > 1 ? "s" : ""} sur {under.total}
            </span>
          </span>
        )}
        <Assigned personnes={card.assignees} />
        {ctx.writable && (
          <button
            ref={trigger}
            type="button"
            aria-expanded={moved}
            onClick={() => setMoved((v) => !v)}
            className={`ml-auto inline-flex min-h-11 items-center px-2 text-sm text-encre underline ${focus}`}
          >
            Déplacer{" "}<span className="sr-only">la carte {card.title}</span>
          </button>
        )}
      </div>
      {moved && (
        <MovePanel
          ctx={ctx}
          carte={card}
          colonne={column}
          onClose={() => {
            setMoved(false);
            after(() => trigger.current ?? document.querySelector<HTMLElement>(`[data-card-link="${card.id}"]`));
          }}
        />
      )}
    </li>
  );
}

// L'alternative au glisser : la destination et la position, au clavier comme au toucher.
function MovePanel({ ctx, carte: card, colonne: column, onClose }: { ctx: Ctx; carte: SummaryCard; colonne: Column; onClose: () => void }) {
  const id = useId();
  const destinations = ctx.data.colonnes.flatMap((c) => [
    { valeur: String(c.id), libelle: c.name },
    ...(c.on_hold_enabled ? [{ valeur: `${c.id}:hold`, libelle: `${c.name} : en attente` }] : []),
  ]);
  const current = `${column.id}${card.on_hold ? ":hold" : ""}`;
  const [to, setTo] = useState(current);
  const dest = readDestination(to);
  const target = ctx.data.colonnes.find((c) => c.id === dest.colonneId)!;
  const zone: Zone = dest.enAttente ? "attente" : "actives";
  const neighbours = target.cartes.filter((c) => c.id !== card.id && c.on_hold === dest.enAttente);
  const currentRank = to === current ? column.cartes.filter((c) => c.on_hold === card.on_hold).findIndex((c) => c.id === card.id) : neighbours.length;
  const [rank, setRank] = useState(String(currentRank));
  const select = useRef<HTMLSelectElement>(null);
  useEffect(() => select.current?.focus(), []);
  // Changer de destination replace la position en dernier.
  useEffect(() => setRank(String(to === current ? currentRank : neighbours.length)), [to]); // eslint-disable-line react-hooks/exhaustive-deps

  const send = (e: FormEvent) => {
    e.preventDefault();
    const i = Number(rank);
    const moved = to !== current || i !== currentRank;
    if (!moved) return onClose();
    ctx.deplacer(card, { colonneId: dest.colonneId, enAttente: dest.enAttente, position: positionFor(target, card.id, zone, i) }, destinations.find((d) => d.valeur === to)?.libelle ?? target.name);
    onClose();
  };

  return (
    <form onSubmit={send} onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), onClose())} className="mt-2 flex flex-col gap-2 rounded-lg border border-encre/10 bg-white p-3" aria-label={`Déplacer la carte ${card.title}`}>
      <label htmlFor={`${id}-vers`} className={labelClass}>
        Déplacer vers
      </label>
      <select id={`${id}-vers`} ref={select} value={to} onChange={(e) => setTo(e.target.value)} className={fieldClass}>
        {destinations.map((d) => (
          <option key={d.valeur} value={d.valeur}>
            {d.libelle}
          </option>
        ))}
      </select>
      <label htmlFor={`${id}-rang`} className={labelClass}>
        Position
      </label>
      <select id={`${id}-rang`} value={rank} onChange={(e) => setRank(e.target.value)} className={fieldClass}>
        {Array.from({ length: neighbours.length + 1 }, (_, i) => (
          <option key={i} value={i}>
            {i === 0 ? "En premier" : i === neighbours.length ? "En dernier" : `Après « ${neighbours[i - 1]!.title} »`}
            {to === current && i === currentRank ? " (actuelle)" : ""}
          </option>
        ))}
      </select>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={mainClass}>
          Déplacer
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function ColumnMenu({ ctx, colonne: column, rang: rank }: { ctx: Ctx; colonne: Column; rang?: Rank }) {
  const [open, setOpen] = useState(false);
  const [mode, setMode] = useState<null | "renommer" | "jeter" | "archiver">(null);
  const [title, setTitle] = useState(column.title);
  const [error, setError] = useState<string | null>(null);
  const [nameError, setNameError] = useState<string | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const idMenu = useId();
  const settle = useSettle(ctx.projetId);
  const archive = useArchiveColumn(ctx.projetId);
  const discard = useDiscardColumn(ctx.projetId);
  const watch = useWatch(ctx.projetId);
  const after = useFocusAfter();
  const titleField = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (mode === "renommer") titleField.current?.focus();
  }, [mode]);

  const close = () => {
    setOpen(false);
    setMode(null);
    setError(null);
    setNameError(null);
    after(() => trigger.current);
  };
  const settleAndSay = (settings: Parameters<typeof settle.mutate>[0]["reglages"], says: string, afterOk?: () => void) => {
    if (settle.isPending) return;
    setError(null);
    settle.mutate(
      { hubId: ctx.hubId, id: column.id, reglages: settings },
      {
        onSuccess: () => {
          ctx.announce(says);
          if (afterOk) afterOk();
          else close();
        },
        onError: (e) => setError(refusal(e, "Le réglage n'a pas été enregistré. Réessaie.")),
      },
    );
  };

  // La colonne disparaît avec son menu : le focus va au menu de la colonne de
  // travail précédente, sinon à « Ajouter une colonne », sinon au titre.
  const afterRemoval = () => {
    const work = ctx.data.colonnes.filter((c) => c.kind === "normal");
    const before = work[work.findIndex((c) => c.id === column.id) - 1];
    ctx.focusPage(...(before ? [`[data-column-menu="${before.id}"]`] : []), "[data-add-column]");
  };

  const item = `flex min-h-11 w-full items-center rounded px-2 text-left text-sm text-encre hover:bg-survol-liste ${focus}`;

  return (
    <div className="relative">
      <button
        ref={trigger}
        type="button"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        data-column-menu={column.id}
        onClick={() => (open ? close() : setOpen(true))}
        className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
      >
        <span aria-hidden="true">•••</span>
        <span className="sr-only">Actions de la colonne {column.name}</span>
      </button>
      {open && (
        <div
          id={idMenu}
          role="group"
          aria-label={`Actions de la colonne ${column.name}`}
          onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), close())}
          className="absolute right-0 z-10 mt-1 flex w-64 max-w-[85vw] flex-col gap-1 rounded-lg border border-encre/10 bg-white p-2 shadow-lg"
        >
          {error && (
            <p role="alert" className="m-0 px-2 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <Link to={`/projects/${ctx.projetId}/card-tables/${ctx.data.tableau.id}/cards/new?column=${column.id}`} className={`${item} no-underline`}>
            Ajouter une carte
          </Link>

          {column.renamable &&
            (mode === "renommer" ? (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!title.trim()) {
                    setNameError("Le nom ne peut pas être vide.");
                    titleField.current?.focus();
                    return;
                  }
                  setNameError(null);
                  settleAndSay({ title: title.trim() }, `Colonne renommée en « ${title.trim()} ».`);
                }}
                className="flex flex-col gap-2 px-2 py-1"
                noValidate
              >
                <label htmlFor={`${idMenu}-nom`} className={labelClass}>
                  Nom de la colonne
                </label>
                <input
                  id={`${idMenu}-nom`}
                  ref={titleField}
                  value={title}
                  onChange={(e) => setTitle(e.target.value)}
                  aria-invalid={nameError ? true : undefined}
                  aria-describedby={nameError ? `${idMenu}-nom-erreur` : undefined}
                  className={fieldClass}
                />
                {nameError && (
                  <p id={`${idMenu}-nom-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
                    {nameError}
                  </p>
                )}
                <div className="flex gap-2">
                  <button type="submit" className={mainClass}>
                    Enregistrer
                  </button>
                  <button type="button" onClick={() => (setNameError(null), setMode(null))} className={secondaryClass}>
                    Annuler
                  </button>
                </div>
              </form>
            ) : (
              <button type="button" onClick={() => (setTitle(column.title), setNameError(null), setMode("renommer"))} className={item}>
                Renommer
              </button>
            ))}

          {column.kind === "normal" && rank && (
            <>
              <button type="button" disabled={rank.precedente === null} onClick={() => ctx.moveColumn(column.id, rank.precedente)} className={`${item} disabled:opacity-50`}>
                Monter (vers la gauche)
              </button>
              <button
                type="button"
                disabled={rank.suivante === null}
                onClick={() => {
                  const afterNext = ctx.data.colonnes.filter((c) => c.kind === "normal").findIndex((c) => c.id === rank.suivante);
                  const work = ctx.data.colonnes.filter((c) => c.kind === "normal");
                  ctx.moveColumn(column.id, work[afterNext + 1]?.id ?? null);
                }}
                className={`${item} disabled:opacity-50`}
              >
                Descendre (vers la droite)
              </button>
            </>
          )}

          {column.renamable && (
            <fieldset className="m-0 border-0 px-2 py-1">
              <legend className="p-0 text-sm font-bold text-encre">Couleur</legend>
              <div className="mt-1 flex flex-wrap gap-1">
                {[...ctx.data.couleurs, null].map((c) => (
                  <button
                    key={c ?? "aucune"}
                    type="button"
                    aria-pressed={column.color === c}
                    onClick={() => settleAndSay({ color: c }, c ? `Couleur : ${COLOR_NAMES[c]?.toLowerCase() ?? c}.` : "Couleur retirée.")}
                    style={c ? { backgroundColor: tintOf(c) } : undefined}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-full border-2 text-sm ${column.color === c ? "border-encre" : "border-encre/20"} ${focus}`}
                  >
                    <span aria-hidden="true">{c === null ? "✕" : column.color === c ? "✓" : ""}</span>
                    <span className="sr-only">{c ? COLOR_NAMES[c] : "Aucune couleur"}</span>
                  </button>
                ))}
              </div>
            </fieldset>
          )}

          {column.holdable && (
            <button
              type="button"
              onClick={() =>
                settleAndSay(
                  { on_hold_enabled: !column.on_hold_enabled },
                  column.on_hold_enabled ? "Zone « En attente » désactivée." : "Zone « En attente » activée.",
                )
              }
              className={item}
            >
              {column.on_hold_enabled ? "Désactiver la zone « En attente »" : "Activer la zone « En attente »"}
            </button>
          )}

          <button
            type="button"
            aria-pressed={column.guette}
            onClick={() =>
              watch.mutate(
                { hubId: ctx.hubId, id: column.id, guetter: !column.guette },
                {
                  onSuccess: () => {
                    ctx.announce(column.guette ? `Tu ne suis plus la colonne « ${column.name} ».` : `Tu suis la colonne « ${column.name} ».`);
                    close();
                  },
                  onError: (e) => setError(refusal(e, "Le suivi n'a pas été enregistré.")),
                },
              )
            }
            className={item}
          >
            {column.guette ? "Ne plus suivre cette colonne" : "Suivre cette colonne"}
          </button>

          {column.removable && (
            <div className="mt-1 flex flex-col gap-1 border-t border-encre/10 pt-2">
              {mode === "archiver" ? (
                <ConfirmationOnline
                  texte={`Archiver la colonne « ${column.name} » avec ses cartes ?`}
                  libelle="Archiver la colonne"
                  envoi={archive.isPending}
                  onConfirm={() =>
                    archive.mutate(
                      { hubId: ctx.hubId, id: column.id },
                      {
                        onSuccess: () => {
                          ctx.announce(`Colonne « ${column.name} » archivée avec ses cartes.`);
                          afterRemoval();
                        },
                        onError: (e) => setError(refusal(e, "La colonne n'a pas pu être archivée.")),
                      },
                    )
                  }
                  onCancel={() => setMode(null)}
                />
              ) : (
                <button type="button" onClick={() => setMode("archiver")} className={item}>
                  Archiver la colonne
                </button>
              )}
              {mode === "jeter" ? (
                <ConfirmationOnline
                  texte={`Mettre la colonne « ${column.name} » à la corbeille ?`}
                  libelle="Mettre la colonne à la corbeille"
                  danger
                  envoi={discard.isPending}
                  onConfirm={() =>
                    discard.mutate(
                      { hubId: ctx.hubId, id: column.id },
                      {
                        onSuccess: () => {
                          ctx.announce(`Colonne « ${column.name} » mise à la corbeille.`);
                          afterRemoval();
                        },
                        onError: (e) => setError(refusal(e, "La colonne n'a pas pu être mise à la corbeille.")),
                      },
                    )
                  }
                  onCancel={() => setMode(null)}
                />
              ) : (
                <button type="button" onClick={() => setMode("jeter")} className={`${item} text-alerte`}>
                  Mettre à la corbeille
                </button>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}

export { positionFor };
