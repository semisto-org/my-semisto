import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useQueryClient } from "@tanstack/react-query";
import { hubMessagesKey, useCollectiveMessages } from "../../api/hubMessages";
import { useTableCategories, useCategoryAction, useProjectMessages, type TableCategory } from "../../api/projectMessages";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, focus } from "./editing";

// « Modifier les catégories… » d'un tableau de messages (v1 message_categories#index) : le vocabulaire
// d'équipe du projet. Chaque catégorie se renomme (emoji et nom, les messages suivent) ou se supprime (ses
// messages sont détachés, pas supprimés) ; une nouvelle se range en fin de liste. Tout membre du projet
// écrit ; un projet lu sans écriture reste en lecture. Les catégories des PROCHAINS projets se règlent
// dans les Réglages du hub (autre écran).

const refusalMessage = (x: unknown) => {
  if (x instanceof ApiError && x.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
  if (x instanceof ApiError && x.code === "category_reserved") return "La catégorie « Nouvelles du mois » est réservée aux admins du hub.";
  if (x instanceof ApiError && x.code === "validation_failed") {
    const d = (x.details as { error?: { details?: string[] } }).error?.details;
    if (d && d.length > 0) return d.join(" ");
  }
  return "Ça n'a pas pu être enregistré. Réessaie.";
};

export function MessageCategories() {
  const { id } = useParams();
  return id ? <ProjectCategories id={id} /> : <CollectiveCategories />;
}

// La section « Discussions » du collectif : ses catégories (celles du hub + « Veille ») ne se gèrent que
// par les admins du hub ; les autres membres actifs les lisent.
function CollectiveCategories() {
  const messages = useCollectiveMessages();
  const data = messages.data;
  const table = data?.tableau ?? null;
  const hubId = data?.projet.hub_id ?? null;
  const query = useTableCategories(table?.id ?? null, hubId);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const qc = useQueryClient();
  const refuse = messages.error instanceof ApiError && [403, 404].includes(messages.error.status);
  const ready = Boolean(query.data) || messages.isError;
  const set = useRef(false);
  useEffect(() => {
    if (!ready || set.current) return;
    set.current = true;
    title.current?.focus();
  }, [ready]);
  const write = data?.admin === true;
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/messages" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Discussions
        </Link>
      </nav>
      <h1 ref={title} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
        Modifier les catégories
      </h1>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {refuse ? (
        <p className="m-0 text-encre-douce">La section Discussions est ouverte aux membres actifs du collectif.</p>
      ) : messages.isPending || (table && query.isPending) ? (
        <p role="status" className="text-texte-discret">
          Chargement des catégories…
        </p>
      ) : messages.isError || query.isError || !data || !table || !query.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les catégories.</p>
          <button type="button" onClick={() => void Promise.all([messages.refetch(), query.refetch()])} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <List
          categories={query.data}
          tableauId={table.id}
          hubId={data.projet.hub_id}
          projetId={0}
          ecrire={write}
          announce={announce}
          title="Catégories des messages du collectif"
          lecture="Seuls les admins du hub modifient les catégories de la section Discussions."
          apres={() => void qc.invalidateQueries({ queryKey: hubMessagesKey })}
        />
      )}
    </div>
  );
}

function ProjectCategories({ id }: { id: string }) {
  const [params] = useSearchParams();
  const requestTable = params.get("board");
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const messages = useProjectMessages(projectId, requestTable);
  const data = messages.data;
  const table = data?.tableau ?? null;
  const hubId = data?.projet.hub_id ?? null;
  const query = useTableCategories(table?.id ?? null, hubId);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, announce] = useAnnouncer();
  const notFound = !valid || (messages.error instanceof ApiError && [403, 404].includes(messages.error.status));
  const ready = Boolean(query.data) || notFound || messages.isError;
  const set = useRef(false);
  useEffect(() => {
    if (!ready || set.current) return;
    set.current = true;
    title.current?.focus();
  }, [ready]);

  const back = `/projects/${id}/messages${requestTable ? `?board=${encodeURIComponent(requestTable)}` : ""}`;
  const write = data?.projet.writable === true;

  return (
    <div className="flex max-w-[760px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valid ? back : "/projects"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {table?.title ?? "Messages"}
        </Link>
        {data && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{data.projet.name}</span>}
      </nav>
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Modifier les catégories
      </h1>
      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className="font-bold text-prune underline">
            Voir les projets
          </Link>
        </p>
      ) : messages.isPending || (table && query.isPending) ? (
        <p role="status" className="text-texte-discret">
          Chargement des catégories…
        </p>
      ) : messages.isError || query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les catégories.</p>
          <button type="button" onClick={() => void Promise.all([messages.refetch(), query.refetch()])} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : !table || !query.data ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas de tableau de messages.</p>
      ) : (
        <List categories={query.data} tableauId={table.id} hubId={data.projet.hub_id} projetId={projectId} ecrire={write} announce={announce} />
      )}
    </div>
  );
}

function List({
  categories,
  tableauId: tableId,
  hubId,
  projetId: projectId,
  ecrire: write,
  announce,
  title = "Catégories du projet",
  lecture: reading = "Tu lis ce projet sans pouvoir y écrire : les catégories ne se modifient pas.",
  apres: after,
}: {
  categories: TableCategory[];
  tableauId: number;
  hubId: number;
  projetId: number;
  ecrire: boolean;
  announce: (t: string) => void;
  title?: string;
  lecture?: string;
  apres?: () => void;
}) {
  const action = useCategoryAction(projectId, after);
  const [refusal, setRefusal] = useState<{ cible: string; texte: string } | null>(null);
  const [toDelete, setToDelete] = useState<number | null>(null);
  const [toFocus, setToFocus] = useState<string | null>(null);
  useEffect(() => {
    if (!toFocus) return;
    document.getElementById(toFocus)?.focus();
    setToFocus(null);
  }, [toFocus, categories]);

  const failure = (target: string, x: unknown) => {
    const text = refusalMessage(x);
    setRefusal({ cible: target, texte: text });
    announce(text);
    setToFocus(target);
  };

  return (
    <section aria-labelledby="categories-liste" className={`${cardClass} flex flex-col gap-4`}>
      <h2 id="categories-liste" className="m-0 text-lg font-bold text-encre">
        {title}
      </h2>
      {!write && <p className="m-0 text-sm text-encre-douce">{reading}</p>}
      {categories.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune catégorie pour l'instant.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="category-list">
          {categories.map((c) => (
            <Row
              key={c.id}
              c={c}
              ecrire={write}
              envoi={action.isPending}
              refus={refusal?.cible === `categorie-${c.id}-nom` ? refusal.texte : null}
              deletionRefusal={refusal?.cible === `categorie-${c.id}-supprimer` ? refusal.texte : null}
              confirme={toDelete === c.id}
              requestDeletion={() => setToDelete(c.id)}
              cancelDeletion={() => {
                setToDelete(null);
                setToFocus(`categorie-${c.id}-supprimer`);
              }}
              rename={(name, emoji) => {
                setRefusal(null);
                action.mutate(
                  { geste: "renommer", tableauId: tableId, hubId, id: c.id, name, emoji },
                  { onSuccess: () => announce(`Catégorie « ${name} » enregistrée.`), onError: (x) => failure(`categorie-${c.id}-nom`, x) },
                );
              }}
              supprimer={() => {
                setRefusal(null);
                const i = categories.findIndex((x) => x.id === c.id);
                const neighbourRecord = categories[i + 1] ?? categories[i - 1];
                action.mutate(
                  { geste: "supprimer", tableauId: tableId, hubId, id: c.id },
                  {
                    onSuccess: () => {
                      setToDelete(null);
                      announce(`Catégorie « ${c.name} » supprimée. Ses messages n'ont plus de catégorie.`);
                      setToFocus(neighbourRecord ? `categorie-${neighbourRecord.id}-nom` : "nouvelle-categorie-nom");
                    },
                    onError: (x) => failure(`categorie-${c.id}-supprimer`, x),
                  },
                );
              }}
            />
          ))}
        </ul>
      )}
      {write && (
        <Addition
          envoi={action.isPending}
          refus={refusal?.cible === "nouvelle-categorie-nom" ? refusal.texte : null}
          ajouter={(name, emoji, restore) => {
            setRefusal(null);
            action.mutate(
              { geste: "ajouter", tableauId: tableId, hubId, name, emoji },
              {
                onSuccess: () => {
                  restore();
                  announce(`Catégorie « ${name} » ajoutée.`);
                  setToFocus("nouvelle-categorie-nom");
                },
                onError: (x) => failure("nouvelle-categorie-nom", x),
              },
            );
          }}
        />
      )}
    </section>
  );
}

function Row({
  c,
  ecrire: write,
  envoi: sending,
  refus: refusal,
  deletionRefusal,
  confirme: confirmed,
  requestDeletion,
  cancelDeletion,
  rename,
  supprimer: remove,
}: {
  c: TableCategory;
  ecrire: boolean;
  envoi: boolean;
  refus: string | null;
  deletionRefusal: string | null;
  confirme: boolean;
  requestDeletion: () => void;
  cancelDeletion: () => void;
  rename: (name: string, emoji: string) => void;
  supprimer: () => void;
}) {
  const [emoji, setEmoji] = useState(c.emoji ?? "");
  const [name, setName] = useState(c.name);
  // La liste relue (après un enregistrement) remplace la saisie.
  useEffect(() => {
    setEmoji(c.emoji ?? "");
    setName(c.name);
  }, [c.emoji, c.name]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending || !write) return;
    rename(name.trim(), emoji.trim());
  };
  const errorId = `categorie-${c.id}-erreur`;
  const deletionErrorId = `categorie-${c.id}-supprimer-erreur`;
  return (
    <li data-testid="category-row" className="flex flex-col gap-2">
      <form onSubmit={send} noValidate className="flex flex-wrap items-center gap-2">
        <label htmlFor={`categorie-${c.id}-emoji`} className="sr-only">
          {`Emoji de la catégorie ${c.name}`}
        </label>
        <input id={`categorie-${c.id}-emoji`} value={emoji} readOnly={!write} onChange={(e) => setEmoji(e.target.value)} className={`${fieldClass} !w-16 flex-none text-center`} />
        <label htmlFor={`categorie-${c.id}-nom`} className="sr-only">
          {`Nom de la catégorie ${c.name}`}
        </label>
        <input
          id={`categorie-${c.id}-nom`}
          value={name}
          readOnly={!write}
          onChange={(e) => setName(e.target.value)}
          aria-invalid={refusal ? true : undefined}
          aria-describedby={refusal ? errorId : undefined}
          className={`${fieldClass} flex-1 basis-40`}
        />
        {write && (
          <>
            <button type="submit" aria-disabled={sending || undefined} className={`${secondaryButtonClass}`}>
              Renommer
            </button>
            <button
              id={`categorie-${c.id}-supprimer`}
              type="button"
              aria-label={`Supprimer la catégorie ${c.name}`}
              aria-expanded={confirmed}
              aria-describedby={deletionRefusal ? deletionErrorId : undefined}
              onClick={requestDeletion}
              className={`${buttonClass} text-alerte hover:bg-tuile-rose hover:text-ton-erreur`}
            >
              Supprimer
            </button>
          </>
        )}
      </form>
      {refusal && (
        <p id={errorId} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refusal}
        </p>
      )}
      {deletionRefusal && (
        <p id={deletionErrorId} role="alert" className="m-0 text-sm font-bold text-alerte">
          {deletionRefusal}
        </p>
      )}
      {confirmed && (
        <ConfirmationOnline
          texte={`Supprimer la catégorie « ${c.name} » ? Ses messages restent, sans catégorie.`}
          libelle={`Supprimer « ${c.name} »`}
          danger
          envoi={sending}
          onConfirm={remove}
          onCancel={cancelDeletion}
        />
      )}
    </li>
  );
}

function Addition({ envoi: sending, refus: refusal, ajouter: add }: { envoi: boolean; refus: string | null; ajouter: (name: string, emoji: string, restore: () => void) => void }) {
  const [emoji, setEmoji] = useState("");
  const [name, setName] = useState("");
  const [empty, setEmpty] = useState(false);
  const errorId = "nouvelle-categorie-erreur";
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    if (!name.trim()) {
      setEmpty(true);
      document.getElementById("nouvelle-categorie-nom")?.focus();
      return;
    }
    setEmpty(false);
    add(name.trim(), emoji.trim(), () => {
      setEmoji("");
      setName("");
    });
  };
  const message = empty ? "Écris le nom de la catégorie." : refusal;
  return (
    <form onSubmit={send} noValidate aria-label="Ajouter une catégorie" className="flex flex-col gap-2 border-t border-encre/10 pt-4">
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor="nouvelle-categorie-emoji" className="sr-only">
          Emoji de la nouvelle catégorie
        </label>
        <input id="nouvelle-categorie-emoji" value={emoji} placeholder="📢" onChange={(e) => setEmoji(e.target.value)} className={`${fieldClass} !w-16 flex-none text-center`} />
        <label htmlFor="nouvelle-categorie-nom" className="sr-only">
          Nom de la nouvelle catégorie
        </label>
        <input
          id="nouvelle-categorie-nom"
          value={name}
          placeholder="Nom de la catégorie"
          onChange={(e) => setName(e.target.value)}
          aria-invalid={message ? true : undefined}
          aria-describedby={message ? errorId : undefined}
          className={`${fieldClass} flex-1 basis-40`}
        />
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          Ajouter
        </button>
      </div>
      {message && (
        <p id={errorId} role="alert" className="m-0 text-sm font-bold text-alerte">
          {message}
        </p>
      )}
    </form>
  );
}
