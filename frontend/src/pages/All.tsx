import { useEffect, useRef, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import {
  EVERYTHING_KEYS,
  useEverything,
  useEverythingScreen,
  type EverythingItem,
  type EverythingKey,
} from "../api/everything";
import { TIMEZONE } from "../lib/dates";
import { Icon } from "../ui/Icon";
import { SearchableList } from "../ui/SearchableList";
import { Breadcrumb } from "../ui/Navigation";
import { card as cardClass, focus } from "./academy/AcademyLayout";
import { NotFound } from "./NotFound";
import { useFocusToArrival } from "./project/arrivalAnnouncement";
import { ViewerSupplier } from "./messaging/Records";
import { useAnnouncer } from "../lib/announce";
import type { FileItem } from "../api/messaging";
import { CommentRow } from "./AllComments";
import { FileRow } from "./AllFiles";
import { AppLink } from "./AllLinks";

// « Tout » (v2), d'après la v1 « La totale » (/everything, #772) : un lanceur à
// quatre cartes (messages, docs et fichiers, tâches, commentaires), et derrière
// chacune la liste de ce que je vois dans le hub courant, du plus récent au plus
// ancien, 50 au plus, filtrable par personne (liste cherchable, filtre dans
// l'adresse). Chaque ligne mène à l'élément lui-même : sa page React quand elle
// existe, la v1 sinon.

const titleClass = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none";
const ICONS: Record<EverythingKey, "messaging" | "projects" | "tasks" | "notes"> = {
  messages: "messaging",
  files: "projects",
  tasks: "tasks",
  comments: "notes",
};

export function All() {
  const query = useEverything();
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? "tout" : null, h1);

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <Breadcrumb items={[{ libelle: "Tout" }]} />
      <h1 ref={h1} tabIndex={-1} className={titleClass}>
        Tout
      </h1>
      {query.errorUpdateCount > 0 && !query.data ? (
        <Failure quoi="le contenu du hub" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />
      ) : query.isPending || !query.data ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <nav aria-label="Tout le contenu du hub">
          <ul className="m-0 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2" data-testid="tout-lanceur">
            {query.data.map((e) => (
              <li key={e.key} className="min-w-0">
                <Link
                  to={`/everything/${e.key}`}
                  className={`${cardClass} flex min-h-11 min-w-0 items-start gap-3 p-4 no-underline hover:bg-survol-liste ${focus}`}
                  data-testid={`tout-carte-${e.key}`}
                >
                  <span aria-hidden="true" className="flex h-11 w-11 flex-none items-center justify-center rounded-xl bg-tuile-lavande text-encre">
                    <Icon name={ICONS[e.key]} size={22} />
                  </span>
                  <span className="flex min-w-0 flex-col gap-0.5">
                    <span className="font-bold text-encre">{e.title}</span>
                    <span className="text-sm text-texte-discret">{e.subtitle}</span>
                  </span>
                </Link>
              </li>
            ))}
          </ul>
        </nav>
      )}
    </div>
  );
}

const isScreen = (key: string | undefined): key is EverythingKey => !!key && (EVERYTHING_KEYS as string[]).includes(key);

export function AllScreen() {
  const { screen } = useParams();
  if (!isScreen(screen)) return <NotFound />;
  return <Screen cle={screen} />;
}

function Screen({ cle: key }: { cle: EverythingKey }) {
  const [params, setParams] = useSearchParams();
  const person = params.get("person") ?? "";
  const query = useEverythingScreen(key, person);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? `tout-${key}` : null, h1);
  const [announcement, announce] = useAnnouncer();
  const screen = query.data;
  const personName = screen?.person_id ? screen.people.find((p) => p.id === screen.person_id)?.name : undefined;

  const choose = (value: string) =>
    setParams(
      (p) => {
        const next = new URLSearchParams(p);
        if (value) next.set("person", value);
        else next.delete("person");
        return next;
      },
      { replace: true },
    );

  // Une personne inconnue ou d'un autre hub : le serveur l'ignore (person_id
  // nul), l'adresse l'oublie aussi, pour ne pas laisser un filtre fantôme.
  const ignored = !!person && !!screen && !query.isPlaceholderData && screen.person_id === null;
  useEffect(() => {
    if (ignored) choose("");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ignored]);

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <Breadcrumb items={[{ libelle: "Tout", to: "/everything" }, { libelle: screen?.title ?? "Liste" }]} />
      <div className="flex min-w-0 flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={titleClass}>
          {screen?.title ?? "Tout"}
        </h1>
        {screen && <p className="m-0 text-texte-discret">{screen.subtitle}</p>}
      </div>

      {query.errorUpdateCount > 0 && !screen ? (
        <Failure quoi="cette liste" reread={() => query.refetch()} inProgress={query.isFetching} attempt={query.errorUpdateCount} />
      ) : query.isPending || !screen ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <div className="flex min-w-0 max-w-sm flex-col gap-1">
            <SearchableList
              etiquette="Filtrer par personne"
              visibleLabel="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Tout le monde" }, ...screen.people.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={screen.person_id ? String(screen.person_id) : ""}
              onChoose={choose}
              testId="tout-personne"
            />
          </div>
          <p className="m-0 text-sm text-texte-discret" aria-live="polite" data-testid="tout-compte">
            {query.isFetching && query.isPlaceholderData ? "Chargement…" : account(screen.items.length, screen.limit, personName)}
          </p>
          {screen.items.length === 0 ? (
            <p className={`${cardClass} m-0 p-5 text-encre-douce`} data-testid="tout-vide">
              Rien à afficher pour l'instant.
            </p>
          ) : (
            <ViewerSupplier fichiers={key === "files" ? previewFiles(screen.items) : []}>
              <ul className={`${cardClass} m-0 flex list-none flex-col p-1`} aria-label={screen.title} data-testid="tout-liste">
                {screen.items.map((item) =>
                  key === "comments" && item.commentaire ? (
                    <CommentRow
                      key={item.id}
                      item={item}
                      hubId={screen.hub_id}
                      announce={announce}
                      afterTrash={() => {
                        announce("Commentaire mis à la corbeille.");
                        h1.current?.focus();
                      }}
                    />
                  ) : key === "files" && item.fichier ? (
                    <FileRow key={item.id} item={item} />
                  ) : (
                    <Row key={item.id} item={item} />
                  ),
                )}
              </ul>
            </ViewerSupplier>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </div>
  );
}

// Les fichiers que la visionneuse sait ouvrir (images et PDF), dans l'ordre de la liste.
const previewFiles = (items: EverythingItem[]): FileItem[] =>
  items.flatMap((i) =>
    i.fichier?.apercu && i.fichier.url_apercu
      ? [{ id: i.id, nom: i.fichier.nom ?? i.title ?? "Fichier", type: i.fichier.type ?? "", taille: i.fichier.taille ?? 0, genre: i.fichier.apercu, url: i.fichier.url_apercu, telechargement: i.fichier.url_telechargement ?? i.fichier.url_apercu }]
      : [],
  );

// Le compte nomme la personne filtrée : changer de filtre change toujours le
// texte, si bien que la région polie le redit même quand le nombre est le même.
const account = (n: number, limited: number, person?: string) =>
  `${n >= limited ? `Les ${limited} plus récents` : `${n} élément${n > 1 ? "s" : ""}`} ${person ? `de ${person}` : "pour tout le monde"}`;

const date = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: TIMEZONE }).format(new Date(iso));

function Row({ item }: { item: EverythingItem }) {
  const name = item.title?.trim() || item.type_label;
  const finished = item.completed === true;
  return (
    <li className="min-w-0 border-b border-encre/5 last:border-0" data-testid="tout-ligne" data-type={item.type}>
      <AppLink lien={item.lien} className={`flex min-h-11 min-w-0 gap-3 rounded-xl px-3 py-2 no-underline hover:bg-survol-liste ${focus}`}>
        {item.completed !== null && (
          <span
            className={`mt-0.5 flex h-5 w-5 flex-none items-center justify-center rounded border-2 ${finished ? "border-vert-action bg-vert-action text-white" : "border-filet-champ"}`}
            data-testid="tout-etat"
          >
            {finished && (
              <svg aria-hidden="true" className="h-3 w-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
                <path d="m5 13 4 4L19 7" />
              </svg>
            )}
            <span className="sr-only">{finished ? "Terminée" : "À faire"}</span>
          </span>
        )}
        <span className="flex min-w-0 flex-col gap-0.5">
          <span className={`font-bold [overflow-wrap:anywhere] ${finished ? "text-texte-discret line-through" : "text-encre"}`}>
            {name}
          </span>
          {item.excerpt && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{item.excerpt}</span>}
          <Details item={item} />
          <span className="text-sm text-texte-discret [overflow-wrap:anywhere]" data-testid="tout-provenance">
            {[item.title?.trim() ? item.type_label : null, item.project.name, item.holder, item.creator.name, date(item.created_at)].filter(Boolean).join(" · ")}
          </span>
        </span>
      </AppLink>
    </li>
  );
}

const badgeClass = "inline-flex max-w-full items-center rounded-full px-2 py-0.5 text-xs font-semibold [overflow-wrap:anywhere]";
const dueDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso}T00:00:00Z`));

// Ce que la ligne de l'outil montre, comme l'écran v1 : une tâche ses assignés,
// son échéance, ses commentaires et ses sous-tâches ; un message sa catégorie et
// ses commentaires.
function Details({ item }: { item: EverythingItem }) {
  const chunks: ReactNode[] = [];
  if (item.category) chunks.push(<span key="cat" className={`${badgeClass} bg-tuile-lavande text-prune`}>{item.category}</span>);
  const assigned = (item.assignees ?? []).map((a) => a.name).filter(Boolean);
  if (assigned.length > 0)
    chunks.push(
      <span key="ass" className={`${badgeClass} bg-encre/5 text-encre-douce`} data-testid="tout-assignes">
        {assigned.length > 2 ? `${assigned.slice(0, 2).join(", ")} +${assigned.length - 2}` : assigned.join(", ")}
      </span>,
    );
  if (item.due_on)
    chunks.push(
      <span key="due" className={`${badgeClass} bg-tuile-ble text-ton-attention`} data-testid="tout-echeance">
        Échéance : {dueDate(item.due_on)}
      </span>,
    );
  if (item.subtasks && item.subtasks.total > 0)
    chunks.push(
      <span key="st" className={`${badgeClass} bg-encre/5 text-encre-douce`} data-testid="tout-sous-taches">
        {item.subtasks.done}/{item.subtasks.total} sous-tâche{item.subtasks.total > 1 ? "s" : ""}
      </span>,
    );
  if (item.comments_count)
    chunks.push(
      <span key="com" className={`${badgeClass} bg-encre/5 text-encre-douce`} data-testid="tout-commentaires">
        {item.comments_count} commentaire{item.comments_count > 1 ? "s" : ""}
      </span>,
    );
  if (chunks.length === 0) return null;
  return <span className="flex min-w-0 flex-wrap gap-1.5">{chunks}</span>;
}

// L'échec reste monté pendant le nouvel essai : on le choisit sur
// errorUpdateCount, qui survit au relancement (TanStack v5 remet le statut à
// « pending » quand une requête sans données repart). Le bouton garde le focus
// (aria-disabled plutôt que disabled) et dit qu'il travaille. Un nouvel échec
// redit l'alerte (son texte est remonté) et rend le focus au bouton. Seul le
// texte est l'alerte : le bouton n'y est pas lu deux fois.
function Failure({ quoi: what, reread, inProgress, attempt }: { quoi: string; reread: () => Promise<unknown>; inProgress: boolean; attempt: number }) {
  const button = useRef<HTMLButtonElement>(null);
  const remind = () => {
    if (inProgress) return;
    void reread().then(() => button.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="tout-echec">
      <p key={attempt} role="alert" className="m-0">
        Impossible de charger {what}.
      </p>
      <button
        ref={button}
        type="button"
        onClick={remind}
        aria-disabled={inProgress}
        className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white aria-disabled:opacity-60 ${focus}`}
      >
        {inProgress ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
