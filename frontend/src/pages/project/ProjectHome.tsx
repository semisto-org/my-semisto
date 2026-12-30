import { useCallback, useEffect, useId, useRef, useState, type KeyboardEvent, type RefObject } from "react";
import { ProjectTabs } from "./ProjectTabs";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import {
  useProjectHome,
  useProjectChat,
  useUnarchiveProject,
  useSaveAsTemplate,
  useProjectStar,
  useProjectNova,
  useLeaveProject,
  type ProjectHome as Data,
  type PreviewRow,
  type HomeTool,
  type TodoForMe,
} from "../../api/projectHome";
import { linkOfDocument, folderLink, newDocumentLink } from "../../api/projectDocument";
import { cloudLink } from "../../api/projectCloudLink";
import { linkOfFile } from "../../api/projectUpload";
import { longDate, gapInDays, itYa, dayOf } from "../../lib/dates";
import { classesButton, ButtonContent } from "../../ui/Button";
import { Chip } from "../../ui/Chip";
import { retrosPath } from "./Retrospectives";
import { useProjectSettings } from "../../api/projectSettings";
import { openRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { Breadcrumb } from "../../ui/Navigation";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { inSentence } from "./ProjectPeople";
import { AddATool } from "./TabSettings";

// La page d'accueil d'un projet, d'après la page projet v1 (projects/show) :
// le pôle, le nom, la description, les pastilles « Lecture seule » et
// « Archivé », puis une carte par outil allumé, dans l'ordre des onglets v1,
// avec un aperçu (derniers messages, listes en cours, derniers documents,
// colonnes d'un tableau), « Mis en avant » et les personnes du projet.
// Messages, Tâches, Documents, Tableaux de cartes, Boîtes et Rétrospectives
// s'ouvrent dans leurs onglets React, comme l'outil Participants (`chemin`, posé par
// le serveur : l'écran `/projects/:id/participants/:liste`) ; les outils sans écran React
// (le plan, la palette, un outil Participants de gabarit ou éteint : `TOOLS_WITHOUT_SCREEN`)
// ouvrent leur page v1 par la porte /open/recording. Seuls les outils-onglets ont une
// carte : ni le calendrier ni le chat (2026-12-02), que la barre du projet porte.
// La barre permanente de la v1 (`projects/show`) : les personnes et l'accès du
// projet, « Inviter », le bouton Chat, l'étoile du titre, « Ajouter un outil »,
// et les gestes du projet (copier le lien, enregistrer comme modèle, quitter).

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune";
// Styles from the « Page projet » mockup (DESIGN.md).
const badgeClass = "rounded-full px-2.5 py-0.5 text-pastille font-bold";
const subheadingClass = "m-0 text-sur-titre font-black uppercase tracking-[0.12em] text-texte-discret";
// Quiet management / gesture chrome under the tabs (also used by the permanent toolbar and « Ajouter un outil »).
const shapeManagementLinkClass =
  "inline-flex min-h-11 items-center px-2 text-secondaire font-bold underline decoration-filet-champ underline-offset-2 focus-visible:outline-2 focus-visible:outline-prune md:min-h-8";
const managementLinkClass = `${shapeManagementLinkClass} text-texte-discret hover:text-encre`;
const underlinedLinkClass = "font-bold underline focus-visible:outline-2 focus-visible:outline-prune";
// ··· menu items (same pattern as GestesDeLOutil / Messages).
const focusMenu = "focus-visible:outline-2 focus-visible:outline-prune";
const itemMenu = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste ${focusMenu}`;
const itemMenuDanger = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] font-bold text-alerte no-underline hover:bg-survol-liste ${focusMenu}`;
// Poser le focus sur un élément qui n'est pas encore monté (la réponse du serveur arrive, l'écran se redessine) :
// quelques images pour l'attendre, jamais le laisser sur BODY.
function focusWhenReady(target: () => HTMLElement | null | undefined, attempts = 30) {
  const attempt = () => {
    const el = target();
    if (el) el.focus();
    else if (attempts-- > 0) requestAnimationFrame(attempt);
  };
  requestAnimationFrame(attempt);
}

// Ce que dit « Quitter ce projet » quand le serveur refuse : la règle de la v1 (`flash.project_memberships`),
// « Réessaie » seulement quand rien n'a été dit (réseau, erreur inconnue).
function departureRefusal(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "last_member") return "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe.";
    if (e.code === "last_project_admin") return "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.";
    if (e.code === "carried_by_groups") {
      const raw = (e.details as { error?: { groups?: unknown } }).error?.groups;
      const groups = Array.isArray(raw) ? raw.filter((g): g is string => typeof g === "string") : [];
      return `Tu as accès à ce projet par ${groups.length > 0 ? inSentence(groups) : "un groupe lié"}. Sors-toi du groupe, ou délie le groupe du projet.`;
    }
  }
  return "Tu n'as pas pu quitter ce projet. Réessaie.";
}

const stretchedLinkClass =
  "text-encre no-underline after:absolute after:inset-0 after:rounded-carte after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune";

export function ProjectHome() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const query = useProjectHome(projectId);
  const title = useRef<HTMLHeadingElement>(null);
  // Le bouton « Chat désactivé : l'activer » : « Désactiver le chat » (rangée de gestes) lui rend le focus.
  const chatButton = useRef<HTMLButtonElement>(null);
  const data = query.data;
  // « Projet créé. » : l'écran « Nouveau projet » le laisse ; il est dit à
  // l'arrivée, le focus posé sur le nom du projet.
  const [arrival, setArrival] = useState("");
  const announceArrival = useCallback((t: string) => setArrival(t), []);
  useArrivalAnnouncement(Boolean(data), title, announceArrival);
  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const notFound = !valid || (query.error instanceof ApiError && [403, 404].includes(query.error.status));

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {arrival}
      </p>
      <header className="flex flex-col gap-2">
        <Breadcrumb items={[{ libelle: "Projets", to: "/projects" }, ...(data ? [{ libelle: data.projet.name }] : [])]} />
        {data && (
          <p className="m-0 flex flex-wrap items-center gap-2 [overflow-wrap:anywhere]">
            <PoleChip pole={poleFromKey(data.projet.pole?.key)} label={data.projet.pole?.label ?? data.projet.kind} />
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={title}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
          >
            {data?.projet.name ?? "Projet"}
          </h1>
          {data && <Star projet={data.projet} announce={announceArrival} />}
          {data?.projet.read_only && <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Lecture seule</span>}
          {data?.projet.archived && <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>Archivé</span>}
          {data?.projet.archived && data.projet.gerer && !data.projet.read_only && (
            <Unarchive projet={data.projet} announce={announceArrival} titre={title} />
          )}
        </div>
        {data?.projet.description && (
          <p className="m-0 max-w-2xl whitespace-pre-line text-base leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{data.projet.description}</p>
        )}
        {data && <ProjectBar data={data} announce={announceArrival} chatButton={chatButton} />}
        {data && <ProjectTabs projetId={data.projet.id} courant="accueil" />}
        {/* Management links and project gestures behind ··· (desktop and phone); confirmations open below. */}
        {data && (
          <ProjectActions projet={data.projet} chat={data.chat ?? WITHOUT_CHAT} announce={announceArrival} chatButton={chatButton} />
        )}
      </header>

      {notFound ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`${underlinedLinkClass} text-prune`}>
            Voir les projets
          </Link>
        </p>
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement du projet…
        </p>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le projet.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Content data={data} />
      )}
    </div>
  );
}

function Content({ data }: { data: Data }) {
  const { projet: project, outils: tools, mis_en_avant: featured_put, membres: members } = data;
  return (
    <>
      {project.read_only && (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-vide bg-tuile-ble px-4 py-2 text-sm text-ton-attention">
          <p className="m-0 min-w-0 py-2 [overflow-wrap:anywhere]">
            <strong>Tu consultes ce projet en lecture seule</strong> : tu n'es pas membre de «{" "}
            {project.name}
            {" "}».
          </p>
          {project.demande_acces && (
            <a href={project.demande_acces} className={`${underlinedLinkClass} inline-flex min-h-11 items-center text-ton-attention`}>
              Demander l'accès
            </a>
          )}
          <Link to="/projects?view=tous" className={`${underlinedLinkClass} inline-flex min-h-11 items-center text-ton-attention`}>
            Tous les projets
          </Link>
        </div>
      )}

      {featured_put.length > 0 && (
        <section aria-labelledby="t-mis-en-avant" className="flex flex-col gap-2">
          <h2 id="t-mis-en-avant" className={subheadingClass}>
            Mis en avant
          </h2>
          <ul className="m-0 list-none divide-y divide-encre/8 overflow-hidden rounded-carte bg-surface shadow-carte-douce p-0">
            {featured_put.map((m) => (
              <li key={m.id}>
                <a
                  href={openRecording(m.id)}
                  className="flex min-h-11 flex-wrap items-center gap-x-2 px-4 py-2 text-sm no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-prune"
                >
                  <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{m.title ?? m.type}</span>
                  {m.title && <span className="text-texte-discret">· {m.type}</span>}
                </a>
              </li>
            ))}
          </ul>
        </section>
      )}

      <section aria-labelledby="t-outils" className="flex flex-col gap-3">
        <h2 id="t-outils" className={subheadingClass}>
          Outils
        </h2>
        {tools.length === 0 ? (
          <p className="m-0 text-encre-douce">Aucun outil n'est activé dans ce projet.</p>
        ) : (
          <ul data-testid="grille-outils" className="m-0 grid list-none grid-cols-1 gap-4 p-0 md:grid-cols-2">
            {tools.map((o) => (
              <ToolCard
                key={o.id}
                outil={o}
                projetId={project.id}
                premier={tools.find((x) => x.kind === o.kind)?.id === o.id}
                ecrire={!project.read_only}
              />
            ))}
          </ul>
        )}
      </section>

      <section aria-labelledby="t-personnes" className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <h2 id="t-personnes" className={subheadingClass}>
            Personnes du projet
          </h2>
          <span className={`${badgeClass} ${project.access === "invite_only" ? "bg-tuile-ble text-ton-attention" : "bg-tuile-lavande text-prune"}`}>
            {project.access === "invite_only" ? "Sur invitation" : "Tout le hub"}
          </span>
          <Link to={`/projects/${project.id}/people`} className={`${underlinedLinkClass} inline-flex min-h-11 items-center px-1 text-sm text-prune`}>
            Voir et gérer les personnes
          </Link>
        </div>
        {members.length === 0 ? (
          <p className="m-0 text-encre-douce">Personne n'est encore membre de ce projet.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-x-5 gap-y-3 p-0">
            {members.map((m) => (
              <li key={m.id} className="flex min-w-0 items-center gap-2 text-sm text-encre-douce">
                <span aria-hidden="true" className="flex-none">
                  <Avatar name={m.name} size={32} />
                </span>
                <span className="[overflow-wrap:anywhere]">{m.name}</span>
              </li>
            ))}
          </ul>
        )}
      </section>
    </>
  );
}

type Target = { to: string } | { href: string; external: boolean } | { aucune: true };

// Les outils-onglets qui n'ont pas d'écran React : leur racine garde sa page v1 (la porte
// /open/recording y mène, et ne ramène jamais à cette page). Hors de cette liste et des écrans
// ci-dessous, une carte sans cible n'est PAS un lien (jamais /open/project : la page du projet est
// cet écran, le lien bouclerait sur lui-même).
// `participant_list` y reste pour un projet sans écran (gabarit, outil éteint) : sa carte a alors `chemin` nul.
export const TOOLS_WITHOUT_SCREEN = ["plan", "palette", "participant_list", "schedule"] as const;

// Où mène la carte : l'onglet React quand il existe (le premier outil de son
// type ; un second tableau de messages ou coffre s'y ouvre aussi), sinon la v1.
function toolTarget(o: HomeTool, projectId: number, first: boolean): Target {
  const base = `/projects/${projectId}`;
  if (o.kind === "reporting") return { to: `${base}/reporting` };
  if (o.racine !== null) {
    if (o.kind === "participant_list" && o.chemin) return { to: o.chemin };
    if (o.kind === "message_board") return { to: first ? `${base}/messages` : `${base}/messages?board=${o.racine}` };
    if (o.kind === "vault") return { to: first ? `${base}/documents` : `${base}/documents/${o.racine}` };
    if (o.kind === "todoset" && first) return { to: `${base}/tasks` };
    if (o.kind === "card_table") return { to: `${base}/card-tables/${o.racine}` };
    if (o.kind === "inbox") return { to: `${base}/inboxes/${o.racine}` };
    if (o.kind === "retrospective") return { to: first ? `${base}/retrospectives` : `${base}/retrospectives?board=${o.racine}` };
    // Le reste (OUTILS_SANS_ECRAN, un second Tâches) : la page v1 de la racine.
    return { href: openRecording(o.racine), external: false };
  }
  if (o.url) return { href: o.url, external: true };
  return { aucune: true };
}

const EMPTY: Record<string, string> = {
  message_board: "Aucun message pour l'instant.",
  todoset: "Aucune liste en cours.",
  vault: "Aucun document pour l'instant.",
  card_table: "Aucune colonne pour l'instant.",
};

// The mockup's cards (« Page projet ») for the four tools that carry more than a list: Messages, Tâches, Documents
// and Rétrospective. The others keep the short preview. A rich card is not one big link (its rows are links of their
// own): its title opens the tool, its rows open their item.
const RICH_CARD_KINDS = ["message_board", "todoset", "vault", "retrospective"];
// Documents and the retrospective invitation take the whole row, as in the mockup.
const FULL_WIDTH_KINDS = ["vault", "retrospective"];
// A 29 px or 38 px button keeps its look but gets a hit area of at least 44 px (WCAG 2.5.5).
const hitArea = "relative after:absolute after:inset-x-0 after:-inset-y-2 after:content-['']";

function ToolCard({ outil: tool, projetId: projectId, premier: first, ecrire: write }: { outil: HomeTool; projetId: number; premier: boolean; ecrire: boolean }) {
  const target = toolTarget(tool, projectId, first);
  const empty = EMPTY[tool.kind];
  const rich = RICH_CARD_KINDS.includes(tool.kind) && tool.racine !== null;
  const create = write && rich ? createGesture(tool, projectId, first) : null;
  const retro = rich && tool.kind === "retrospective";
  return (
    <li
      className={`relative flex min-w-0 flex-col gap-2.5 rounded-carte p-6 ${retro ? "bg-tuile-pousse" : "bg-surface shadow-carte-douce"} ${FULL_WIDTH_KINDS.includes(tool.kind) ? "md:col-span-2" : ""}`}
    >
      <div className="flex min-h-11 flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <h3 className="m-0 min-w-0 text-h3-carte font-black leading-snug text-encre [overflow-wrap:anywhere]">
          <ToolTitle outil={tool} cible={target} stretched={!rich} />
        </h3>
        {create && (
          <Link to={create.to} className={`${classesButton("create", true)} ${hitArea}`}>
            <ButtonContent variant="create" enTete>
              {create.label}
            </ButtonContent>
          </Link>
        )}
      </div>
      {"aucune" in target && <p className="m-0 text-sm text-texte-discret">Cet outil n'a pas encore d'écran dans cette version.</p>}
      {tool.description && (
        <p className={`m-0 line-clamp-2 text-sm [overflow-wrap:anywhere] ${retro ? "text-encre-douce" : "text-texte-discret"}`}>{tool.description}</p>
      )}
      {rich ? (
        <RichCardBody outil={tool} projetId={projectId} premier={first} ecrire={write} vide={empty} />
      ) : tool.apercu.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {tool.apercu.map((l) => (
            <li key={l.id} className="flex min-w-0 items-baseline gap-2 text-sm text-encre-douce">
              <span className="min-w-0 flex-1 truncate">{l.title ?? "Sans titre"}</span>
              <Detail kind={tool.kind} ligne={l} />
            </li>
          ))}
        </ul>
      ) : (
        empty && <p className="m-0 text-sm text-texte-discret">{empty}</p>
      )}
    </li>
  );
}

function ToolTitle({ outil: tool, cible: target, stretched }: { outil: HomeTool; cible: Target; stretched: boolean }) {
  const className = stretched ? stretchedLinkClass : titleLink;
  if ("aucune" in target) return <span>{tool.name}</span>;
  if ("to" in target)
    return (
      <Link to={target.to} className={className}>
        {tool.name}
      </Link>
    );
  return (
    <a href={target.href} className={className} {...(target.external ? { target: "_blank", rel: "noopener noreferrer" } : {})}>
      {tool.name}
      {target.external && (
        <>
          <span aria-hidden="true"> ↗</span>
          <span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>
        </>
      )}
    </a>
  );
}

// The title of a rich card: a 44 px target, the height of its header row.
const titleLink =
  "inline-flex min-h-11 items-center text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const rowLink =
  "flex min-h-11 min-w-0 gap-3 rounded-[10px] py-3 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";

// The one create gesture of a card header, toward the tool's own composer (only where its React screen exists).
function createGesture(o: HomeTool, projectId: number, first: boolean): { to: string; label: string } | null {
  if (o.racine === null) return null;
  const base = `/projects/${projectId}`;
  if (o.kind === "message_board") return { to: `${base}/messages/new${first ? "" : `?board=${o.racine}`}`, label: "Nouveau message" };
  if (o.kind === "todoset" && first) return { to: `${base}/tasks`, label: "Nouvelle tâche" };
  if (o.kind === "vault") return { to: newDocumentLink(projectId, o.racine), label: "Nouveau document" };
  return null;
}

function RichCardBody({ outil: tool, projetId: projectId, premier: first, ecrire: write, vide: empty }: { outil: HomeTool; projetId: number; premier: boolean; ecrire: boolean; vide?: string }) {
  if (tool.kind === "retrospective") return <RetroInvitation outil={tool} projetId={projectId} premier={first} ecrire={write} />;
  const forMe = tool.kind === "todoset" ? (tool.for_me ?? []) : [];
  if (tool.apercu.length === 0 && forMe.length === 0) return empty ? <p className="m-0 text-sm text-texte-discret">{empty}</p> : null;
  if (tool.kind === "message_board") return <MessagesPreview rows={tool.apercu} projetId={projectId} />;
  if (tool.kind === "todoset") return <TodosPreview rows={tool.apercu} forMe={forMe} projetId={projectId} vide={empty} />;
  return <DocumentsPreview rows={tool.apercu} projetId={projectId} />;
}

function MessagesPreview({ rows, projetId: projectId }: { rows: PreviewRow[]; projetId: number }) {
  return (
    <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
      {rows.map((l) => {
        const author = l.author?.name ?? l.detail ?? null;
        const comments = l.comments_count ?? 0;
        return (
          <li key={l.id}>
            <Link to={`/projects/${projectId}/messages/${l.id}`} className={rowLink}>
              {author && <Avatar name={author} size={36} />}
              <span className="flex min-w-0 flex-1 flex-col gap-0.5">
                <span className="flex flex-wrap items-center gap-2 font-bold [overflow-wrap:anywhere]">
                  {l.title ?? "Sans titre"}
                  {l.read === false && <Chip tone="warning">nouveau</Chip>}
                </span>
                {(author || l.excerpt) && (
                  <span className="truncate text-sm text-texte-discret">
                    {author && <span>{author}</span>}
                    {author && l.excerpt && " · "}
                    {l.excerpt}
                  </span>
                )}
                {comments > 0 && (
                  <span className="text-sm text-texte-discret">
                    {comments} commentaire{comments > 1 ? "s" : ""}
                  </span>
                )}
              </span>
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function TodosPreview({ rows, forMe, projetId: projectId, vide: empty }: { rows: PreviewRow[]; forMe: TodoForMe[]; projetId: number; vide?: string }) {
  const today = dayOf(new Date());
  return (
    <>
      {rows.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {rows.map((l) => {
            const total = l.total ?? 0;
            const done = l.faites ?? 0;
            const share = total > 0 ? Math.round((done / total) * 100) : 0;
            return (
              <li key={l.id}>
                {/* The link reads « Logistique, 6 sur 9 faites »: the « 6 / 9 » and the bar are only its picture. */}
                <Link to={`/projects/${projectId}/todolists/${l.id}`} className={`${rowLink} flex-col gap-2 py-2`}>
                  <span className="flex min-w-0 items-baseline justify-between gap-3">
                    <span className="min-w-0 truncate font-bold">{l.title ?? "Sans titre"}</span>
                    <span className="sr-only">{`, ${done} sur ${total} faite${done > 1 ? "s" : ""}`}</span>
                    <span className="flex-none text-sm text-texte-discret" aria-hidden="true">
                      {done} / {total}
                    </span>
                  </span>
                  <span aria-hidden="true" data-testid="todolist-progress" className="block h-2 overflow-hidden rounded-full bg-tuile-lavande">
                    <span className="block h-full rounded-full bg-prune" style={{ width: `${share}%` }} />
                  </span>
                </Link>
              </li>
            );
          })}
        </ul>
      ) : (
        empty && <p className="m-0 text-sm text-texte-discret">{empty}</p>
      )}
      {forMe.length > 0 && (
        <section aria-label="Pour toi" className="mt-1 border-t border-encre/10 pt-3">
          <p className="m-0 text-sm font-bold text-texte-discret" aria-hidden="true">
            Pour toi
          </p>
          <ul className="m-0 flex list-none flex-col p-0">
            {forMe.map((t) => {
              const due = t.due_on ? dueState(t.due_on, today) : null;
              return (
                <li key={t.id}>
                  <Link to={`/projects/${projectId}/todos/${t.id}`} className={rowLink}>
                    <span aria-hidden="true" className="mt-0.5 h-5 w-5 flex-none rounded-md border-2 border-filet-champ" />
                    <span className="flex min-w-0 flex-1 flex-col">
                      <span className="[overflow-wrap:anywhere]">{t.title ?? "Sans titre"}</span>
                      {due && <span className={`text-sm ${due.overdue ? "font-bold text-alerte" : "text-texte-discret"}`}>{due.text}</span>}
                    </span>
                  </Link>
                </li>
              );
            })}
          </ul>
        </section>
      )}
    </>
  );
}

// « En retard d'un jour », « Pour aujourd'hui », « Pour demain », « Pour le lundi 21 décembre ».
function dueState(dueOn: string, today: string): { text: string; overdue: boolean } {
  const gap = gapInDays(dueOn, today);
  if (gap === -1) return { text: "En retard d'un jour", overdue: true };
  if (gap < 0) return { text: `En retard de ${-gap} jours`, overdue: true };
  if (gap === 0) return { text: "Pour aujourd'hui", overdue: false };
  if (gap === 1) return { text: "Pour demain", overdue: false };
  return { text: `Pour le ${longDate(dueOn).toLowerCase()}`, overdue: false };
}

// The pastel tiles in DESIGN order (lavande, blé, rose, pousse), one after the other, as the mockup's `.tile` rule.
const TILE_BACKGROUNDS = ["bg-tuile-lavande", "bg-tuile-ble", "bg-tuile-rose", "bg-tuile-pousse"] as const;

function documentKindLabel(l: PreviewRow): string {
  if (l.type === "Vault") return "Dossier";
  if (l.type === "CloudLink") return "Lien";
  if (l.type === "Upload") return l.file_kind === "pdf" ? "PDF" : l.file_kind === "image" ? "Photo" : "Fichier";
  return "Document";
}

function documentPath(l: PreviewRow, projectId: number): string {
  if (l.type === "Vault") return folderLink(projectId, l.id);
  if (l.type === "Upload") return linkOfFile(projectId, l.id);
  if (l.type === "CloudLink") return cloudLink(projectId, l.id);
  return linkOfDocument(projectId, l.id);
}

function documentSubtitle(l: PreviewRow): string | null {
  if (l.type === "Vault") {
    const n = l.items_count ?? 0;
    return n === 0 ? "Dossier vide" : `${n} fichier${n > 1 ? "s" : ""}`;
  }
  if (!l.updated_at) return null;
  const when = itYa(l.updated_at);
  return l.edited_by ? `Modifié ${when} par ${l.edited_by}` : when.charAt(0).toUpperCase() + when.slice(1);
}

function DocumentsPreview({ rows, projetId: projectId }: { rows: PreviewRow[]; projetId: number }) {
  return (
    <ul className="m-0 grid list-none grid-cols-[repeat(auto-fill,minmax(180px,1fr))] gap-3.5 p-0">
      {rows.map((l, i) => {
        const subtitle = documentSubtitle(l);
        return (
          <li key={l.id} className="min-w-0">
            <Link
              to={documentPath(l, projectId)}
              className={`flex h-full flex-col gap-1.5 rounded-carte p-4 text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${TILE_BACKGROUNDS[i % TILE_BACKGROUNDS.length]}`}
            >
              <span className="text-sur-titre font-black uppercase tracking-[0.12em] text-encre-douce">{documentKindLabel(l)}</span>
              <span className="font-bold [overflow-wrap:anywhere]">{l.title ?? "Sans titre"}</span>
              {subtitle && <span className="text-sm text-encre-douce">{subtitle}</span>}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function RetroInvitation({ outil: tool, projetId: projectId, premier: first, ecrire: write }: { outil: HomeTool; projetId: number; premier: boolean; ecrire: boolean }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-4">
      <p className="m-0 max-w-xl flex-[1_1_320px] text-base text-encre-douce">
        Prépare la rétrospective du projet : ce qui a marché, ce qu'on garde, ce qu'on change.
      </p>
      {write && (
        <Link to={retrosPath(projectId, first ? null : tool.racine, "/new")} className={`${classesButton("primary")} ${hitArea}`}>
          <ButtonContent variant="primary">Préparer la rétrospective</ButtonContent>
        </Link>
      )}
    </div>
  );
}

function Detail({ kind, ligne: row }: { kind: string; ligne: PreviewRow }) {
  let text: string | null = null;
  if (kind === "message_board") text = row.detail ?? null;
  else if (kind === "todoset" && row.total !== undefined) {
    const done = row.faites ?? 0;
    text = `${done} faite${done > 1 ? "s" : ""} sur ${row.total}`;
  } else if (kind === "card_table" && row.total !== undefined) text = `${row.total} carte${row.total > 1 ? "s" : ""}`;
  return text ? <span className="max-w-[45%] flex-none truncate text-xs text-texte-discret">{text}</span> : null;
}

// Project tab bar shared with Messages, Tasks, Documents: Accueil is current.
const buttonAction =
  `${managementLinkClass} aria-disabled:opacity-60`;

// L'étoile du titre (v1 `projects/_header`) : ajouter le projet à mes favoris, ou l'en retirer. Absente en lecture seule
// (épingler est un geste de membre) ; la même épingle que celle de la liste des projets.
// Un échec reste écrit sous le titre (#375), pas seulement annoncé : le bouton ne change pas d'état, la personne doit
// voir que son clic n'a pas pris. Le message part au clic suivant ; sa clé suit le nombre d'échecs pour être redit.
function Star({ projet: project, announce }: { projet: Data["projet"]; announce: (t: string) => void }) {
  const star = useProjectStar(project.id, project.hub_id);
  const [failures, setFailures] = useState(0);
  const [inFailure, setInFailure] = useState(false);
  const errorId = useId();
  if (project.read_only) return null;
  const label = project.etoile ? "Retirer des favoris" : "Ajouter aux favoris";
  return (
    <>
      <button
        type="button"
        aria-label={label}
        aria-describedby={inFailure ? errorId : undefined}
        title={label}
        data-testid="project-header-star-button"
        aria-disabled={star.isPending || undefined}
        onClick={() => {
          if (star.isPending) return;
          setInFailure(false);
          star.mutate(!project.etoile, {
            onSuccess: () => announce(project.etoile ? `${project.name} retiré des favoris.` : `${project.name} ajouté aux favoris.`),
            onError: () => {
              setFailures((n) => n + 1);
              setInFailure(true);
            },
          });
        }}
        className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full focus-visible:outline-2 focus-visible:outline-prune ${project.etoile ? "text-point-miel" : "text-texte-discret hover:bg-canevas"}`}
      >
        {/* Starred: honey fill outlined in ink, the outline carries the 3:1 contrast (DESIGN.md). */}
        <svg viewBox="0 0 24 24" className="size-6" fill={project.etoile ? "currentColor" : "none"} stroke={project.etoile ? "var(--color-encre)" : "currentColor"} strokeWidth={project.etoile ? 1.5 : 2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2" />
        </svg>
      </button>
      {inFailure && (
        <p key={failures} id={errorId} role="alert" data-testid="project-header-star-error" className="order-last m-0 basis-full text-sm font-bold text-alerte">
          {project.etoile ? "Le projet n'a pas pu être retiré des favoris." : "Le projet n'a pas pu être ajouté aux favoris."} Réessaie.
        </p>
      )}
    </>
  );
}

// La barre permanente du projet (v1 `projects/show`, zone gauche) : les personnes et l'accès, « Inviter » (la page Personnes
// porte l'invitation), le chat éteint (pastille ou activation), et « Ajouter un outil ». Quand le chat est allumé, pas de liens
// vers les salons ici, la Messagerie et l'onglet Messages suffisent. La zone droite de la v1 (le ···) est la rangée de gestes sous les onglets.
function ProjectBar({ data, announce, chatButton }: { data: Data; announce: (t: string) => void; chatButton: RefObject<HTMLButtonElement | null> }) {
  const { projet: project, membres: members } = data;
  const me = useMe();
  // Inviter est un geste d'admin du hub ; les autres lisent les personnes du projet.
  const hubAdmin = me.data?.hubs.some((h) => h.id === project.hub_id && h.role === "admin") ?? false;
  const invitation = project.access === "invite_only";
  const written = !project.read_only;
  return (
    <div data-testid="perma-toolbar" className="flex flex-wrap items-center gap-x-4 gap-y-1">
      <Link
        to={`/projects/${project.id}/people`}
        data-testid="pt-project-people"
        className="inline-flex min-h-11 items-center gap-2 rounded-full px-1 text-sm no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true" className="flex -space-x-1.5">
          {members.slice(0, 5).map((m) => (
            <Avatar key={m.id} name={m.name} size={24} />
          ))}
        </span>
        <span data-testid="pt-project-access" data-state={project.access} className={`${badgeClass} ${invitation ? "bg-tuile-ble text-ton-attention" : "bg-tuile-lavande text-prune"}`}>
          {invitation ? "Sur invitation" : "Tout le hub"}
        </span>
        <span className="sr-only">Voir les personnes du projet</span>
      </Link>
      {written && (
        <Link to={`/projects/${project.id}/people`} data-testid="project-invite" className={`${buttonAction} no-underline hover:underline`}>
          {hubAdmin ? "Inviter des personnes" : "Personnes du projet"}
        </Link>
      )}
      <ChatButton projet={project} chat={data.chat ?? WITHOUT_CHAT} announce={announce} chatButton={chatButton} />
      {project.gerer && written && <AddAPageTool projet={project} announce={announce} />}
    </div>
  );
}

// Le bouton « Chat » (v1 `projects/_chat_button`) : éteint, une pastille en pointillé qui s'allume d'un clic pour qui peut régler
// le projet. Allumé : rien dans cette barre (pas de liens par salon). Rien si le hub n'offre pas le Chat.
// Un accueil sans bloc `chat` (réponse d'une version antérieure) : pas de Chat à montrer.
const WITHOUT_CHAT: Data["chat"] = { offert: false, actif: false, peut_gerer: false, salons: [] };

function ChatButton({
  projet: project,
  chat,
  announce,
  chatButton,
}: {
  projet: Data["projet"];
  chat: Data["chat"];
  announce: (t: string) => void;
  chatButton: RefObject<HTMLButtonElement | null>;
}) {
  const toggle = useProjectChat(project.id, project.hub_id);
  if (!chat.offert) return null;
  if (chat.actif) return null;
  if (!chat.peut_gerer) {
    return (
      <span data-testid="project-chat" data-state="off" className="inline-flex min-h-11 items-center rounded-full border border-dashed border-filet-champ px-3 text-sm text-encre-douce">
        Chat désactivé
      </span>
    );
  }
  return (
    <button
      ref={chatButton}
      type="button"
      data-testid="project-chat"
      data-state="off"
      aria-disabled={toggle.isPending || undefined}
      onClick={() => {
        if (toggle.isPending) return;
        toggle.mutate(true, {
          onSuccess: () => {
            announce("Chat activé.");
            // The activate button disappears: focus the ··· that now holds « Désactiver le chat ».
            focusWhenReady(() => document.querySelector<HTMLButtonElement>('[data-testid="project-gestes-trigger"]'));
          },
          onError: () => announce("Le chat n'a pas pu être activé. Réessaie."),
        });
      }}
      className="inline-flex min-h-11 items-center rounded-full border border-dashed border-filet-champ px-3 text-sm font-medium text-encre-douce hover:border-prune hover:text-prune focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60"
    >
      Chat désactivé : l'activer
    </button>
  );
}

// « Ajouter un outil » depuis la page du projet : le formulaire des réglages (le même, l'outil se pose par le même geste),
// ouvert ici sans quitter la page. Réservé à qui règle le projet (admins du projet et du hub).
function AddAPageTool({ projet: project, announce }: { projet: Data["projet"]; announce: (t: string) => void }) {
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const settings = useProjectSettings(project.id, open);
  return (
    <div className="flex flex-col gap-2">
      <button
        ref={trigger}
        type="button"
        data-testid="add-tool-trigger"
        aria-expanded={open}
        aria-controls="ajouter-un-outil"
        onClick={() => setOpen((o) => !o)}
        className={buttonAction}
      >
        Ajouter un outil
      </button>
      {open && (
        <div
          id="ajouter-un-outil"
          data-testid="add-tool-form"
          onKeyDown={(e) => {
            if (e.key !== "Escape") return;
            e.stopPropagation();
            setOpen(false);
            trigger.current?.focus();
          }}
          className="w-[min(32rem,calc(100vw-2rem))] rounded-menu bg-surface p-4 shadow-menu"
        >
          {settings.isPending ? (
            <p role="status" className="m-0 text-texte-discret">
              Chargement des outils…
            </p>
          ) : settings.isError || !settings.data ? (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              Impossible de charger les outils.
            </p>
          ) : settings.data.ajoutables.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Tous les outils proposés sont déjà dans ce projet.</p>
          ) : (
            <AddATool r={settings.data} announce={announce} renderToTitle={() => trigger.current?.focus()} />
          )}
        </div>
      )}
    </div>
  );
}

// Project management links and v1 ··· gestures under the tabs, folded behind a ··· menu
// (same keyboard pattern as GestesDeLOutil / Messages). Confirmations open below the trigger.
function ProjectActions({
  projet: project,
  chat,
  announce,
  chatButton,
}: {
  projet: Data["projet"];
  chat: Data["chat"];
  announce: (t: string) => void;
  chatButton: RefObject<HTMLButtonElement | null>;
}) {
  const navigate = useNavigate();
  const me = useMe();
  const [open, setOpen] = useState(false);
  const [confirmation, setConfirmation] = useState<"modele" | "quitter" | "nova" | null>(null);
  const [alert, setAlert] = useState<string | null>(null);
  const [template, setTemplate] = useState<{ id: number; name: string } | null>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const idMenu = useId();
  const nova = useProjectNova(project.id, project.hub_id);
  const save = useSaveAsTemplate(project.id, project.hub_id);
  const leave = useLeaveProject(project.id, project.hub_id);
  const projectChat = useProjectChat(project.id, project.hub_id);
  const hubAdmin = me.data?.hubs.some((h) => h.id === project.hub_id && h.role === "admin") ?? false;

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const first = list.current?.querySelector<HTMLElement>('[role="menuitem"]');
    first?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };

  const items = () => [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      close();
    }
  };

  const openConfirmation = (what: "modele" | "quitter" | "nova") => {
    setAlert(null);
    setOpen(false);
    setConfirmation(what);
  };

  const cancel = () => {
    setConfirmation(null);
    requestAnimationFrame(() => trigger.current?.focus());
  };

  const copy = async () => {
    setOpen(false);
    trigger.current?.focus();
    const link = `${window.location.origin}/app/projects/${project.id}`;
    try {
      await navigator.clipboard.writeText(link);
      announce("Lien copié.");
    } catch {
      announce(`Le lien n'a pas pu être copié : ${link}`);
    }
  };

  const extinguishChat = () => {
    if (projectChat.isPending) return;
    setOpen(false);
    projectChat.mutate(false, {
      onSuccess: () => {
        announce("Chat désactivé. Les salons sont gardés.");
        // « Désactiver le chat » leaves the menu: focus the button that turns Chat back on.
        focusWhenReady(() => chatButton.current);
      },
      onError: () => {
        announce("Le chat n'a pas pu être désactivé. Réessaie.");
        trigger.current?.focus();
      },
    });
  };

  return (
    <div data-testid="project-gestes" className="flex flex-col items-end gap-2">
      {project.design && ((project.conception_url ?? "") !== "" || (project.outils_anciens ?? []).length > 0) && (
        <nav aria-label="Outils anciens du projet design" data-testid="project-design-anciens" className="flex flex-wrap justify-end gap-x-2">
          {project.conception_url && (
            <a href={project.conception_url} data-testid="project-conception-ancien" className={buttonAction}>
              Conception (ancien)
            </a>
          )}
          {(project.outils_anciens ?? []).map((o) => (
            <a key={o.url} href={o.url} data-testid="project-outil-ancien" className={buttonAction}>
              {o.nom}
            </a>
          ))}
        </nav>
      )}
      <div className="relative">
        <button
          ref={trigger}
          type="button"
          data-testid="project-gestes-trigger"
          aria-haspopup="menu"
          aria-expanded={open}
          aria-controls={open ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          onClick={() => setOpen((o) => !o)}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focusMenu}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {open && (
          <div
            ref={list}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={onKey}
            className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            {project.gerer && (
              <Link to={`/projects/${project.id}/settings`} role="menuitem" className={itemMenu}>
                Réglages du projet
              </Link>
            )}
            <Link to={`/projects/${project.id}/trash`} role="menuitem" className={itemMenu}>
              Corbeille
            </Link>
            <Link to={`/projects/${project.id}/archived-items`} role="menuitem" className={itemMenu}>
              Éléments archivés
            </Link>
            <button type="button" role="menuitem" data-testid="project-copy-link" onClick={() => void copy()} className={itemMenu}>
              Copier le lien
            </button>
            {project.peut_modele && (
              <button
                type="button"
                role="menuitem"
                data-testid="project-save-as-template"
                onClick={() => openConfirmation("modele")}
                className={itemMenu}
              >
                Enregistrer comme modèle
              </button>
            )}
            {chat.offert && chat.actif && chat.peut_gerer && (
              <button
                type="button"
                role="menuitem"
                data-testid="project-chat-off"
                aria-disabled={projectChat.isPending || undefined}
                onClick={extinguishChat}
                className={itemMenu}
              >
                Désactiver le chat
              </button>
            )}
            {hubAdmin && (
              <button
                type="button"
                role="menuitem"
                data-testid="project-nova-sharing"
                aria-pressed={project.nova_partage === true}
                onClick={() => openConfirmation("nova")}
                className={itemMenu}
              >
                {project.nova_partage ? "Partagé au réseau Nova ✓" : "Partager au réseau Nova"}
              </button>
            )}
            {project.peut_quitter && (
              <button
                type="button"
                role="menuitem"
                data-testid="project-leave"
                onClick={() => openConfirmation("quitter")}
                className={itemMenuDanger}
              >
                Quitter ce projet
              </button>
            )}
          </div>
        )}
      </div>
      {confirmation === "modele" && (
        <ConfirmationOnline
          texte={`Créer un modèle à partir de « ${project.name} » ? Le projet ne bouge pas ; la copie ira dans les modèles du hub.`}
          libelle="Enregistrer le modèle"
          envoi={save.isPending}
          onConfirm={() => {
            if (save.isPending) return;
            save.mutate(undefined, {
              onSuccess: (m) => {
                setConfirmation(null);
                setTemplate(m);
                announce(`Modèle « ${m.name} » enregistré.`);
                requestAnimationFrame(() => trigger.current?.focus());
              },
              onError: (e) => setAlert(e instanceof ApiError && e.code === "hq_protected" ? "Le QG ne s'enregistre pas en modèle." : "Le modèle n'a pas pu être enregistré. Réessaie."),
            });
          }}
          onCancel={cancel}
          namedByQuestion
        />
      )}
      {confirmation === "quitter" && (
        <ConfirmationOnline
          texte="Te retirer de ce projet ?"
          libelle="Me retirer"
          danger
          envoi={leave.isPending}
          onConfirm={() => {
            if (leave.isPending) return;
            leave.mutate(project.moi, {
              onSuccess: () => navigate("/projects", { state: { annonce: `Tu as quitté « ${project.name} ».` } }),
              onError: (e) => setAlert(departureRefusal(e)),
            });
          }}
          onCancel={cancel}
          namedByQuestion
        />
      )}
      {confirmation === "nova" && (
        <ConfirmationOnline
          texte={project.nova_partage ? "Retirer ce projet du réseau Nova ?" : "Exposer les données de ce projet à Nova pour les autres hubs ?"}
          libelle={project.nova_partage ? "Retirer du réseau Nova" : "Partager au réseau Nova"}
          danger={project.nova_partage}
          envoi={nova.isPending}
          onConfirm={() => {
            if (nova.isPending) return;
            const share = !project.nova_partage;
            nova.mutate(share, {
              onSuccess: () => {
                setConfirmation(null);
                announce(share ? "Projet partagé au réseau Nova." : "Projet retiré du réseau Nova.");
                focusWhenReady(() => trigger.current);
              },
              onError: (e) =>
                setAlert(
                  e instanceof ApiError && e.status === 403
                    ? "Seul·e un·e admin du hub peut partager un projet au réseau Nova."
                    : "Le partage au réseau Nova n'a pas pu être modifié. Réessaie.",
                ),
            });
          }}
          onCancel={cancel}
          namedByQuestion
        />
      )}
      {template && (
        <p data-testid="project-template-saved" className="m-0 text-sm text-encre-douce">
          Modèle « {template.name} » enregistré.{" "}
          {hubAdmin && (
            <Link to="/hub/settings/templates" className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              Voir les modèles du hub
            </Link>
          )}
        </p>
      )}
      {alert && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {alert}
        </p>
      )}
    </div>
  );
}

// La pastille « Archivé » a son geste, comme la v1 (`projects/_header`) : « Désarchiver » remet le projet en circulation
// (un réglage du projet). La pastille et le bouton partent ensemble : le focus passe au nom du projet.
function Unarchive({ projet: project, announce, titre: title }: { projet: Data["projet"]; announce: (t: string) => void; titre: RefObject<HTMLHeadingElement | null> }) {
  const unarchive = useUnarchiveProject(project.id, project.hub_id);
  const [alert, setAlert] = useState(false);
  return (
    <>
      <button
        type="button"
        data-testid="project-archived-banner-unarchive"
        aria-disabled={unarchive.isPending || undefined}
        onClick={() => {
          if (unarchive.isPending) return;
          setAlert(false);
          unarchive.mutate(undefined, {
            onSuccess: () => {
              announce(`${project.name} désarchivé.`);
              focusWhenReady(() => title.current);
            },
            onError: () => setAlert(true),
          });
        }}
        className={buttonAction}
      >
        Désarchiver
      </button>
      {alert && (
        <span role="alert" className="text-sm font-bold text-alerte">
          Le projet n'a pas pu être désarchivé. Réessaie.
        </span>
      )}
    </>
  );
}
