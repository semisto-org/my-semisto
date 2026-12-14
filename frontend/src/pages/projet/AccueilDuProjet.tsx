import { useCallback, useId, useRef, useState, type RefObject } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import {
  useAccueilDuProjet,
  useChatDuProjet,
  useDesarchiverLeProjet,
  useEnregistrerCommeModele,
  useEtoileDuProjet,
  useNovaDuProjet,
  useQuitterLeProjet,
  type AccueilDuProjet as Donnees,
  type LigneApercu,
  type OutilAccueil,
  type TodoForMe,
} from "../../api/projectHome";
import { lienDuDocument, lienDuDossier, lienNouveauDocument } from "../../api/projectDocument";
import { lienDuLienCloud } from "../../api/projectCloudLink";
import { lienDuFichier } from "../../api/projectUpload";
import { dateLongue, ecartEnJours, ilYa, jourDe } from "../../lib/dates";
import { classesBouton, ContenuBouton } from "../../ui/Button";
import { Chip } from "../../ui/Chip";
import { retrosPath } from "./Retrospectives";
import { useReglagesDuProjet } from "../../api/projectSettings";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { Breadcrumb } from "../../ui/Navigation";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { enPhrase } from "./PersonnesDuProjet";
import { AjouterUnOutil } from "./ReglagesOnglets";

// La page d'accueil d'un projet, d'après la page projet v1 (projects/show) :
// le pôle, le nom, la description, les pastilles « Lecture seule » et
// « Archivé », puis une carte par outil allumé, dans l'ordre des onglets v1,
// avec un aperçu (derniers messages, listes en cours, derniers documents,
// colonnes d'un tableau), « Mis en avant » et les personnes du projet.
// Messages, Tâches, Documents, Tableaux de cartes, Boîtes et Rétrospectives
// s'ouvrent dans leurs onglets React, comme l'outil Participants (`chemin`, posé par
// le serveur : l'écran `/projets/:id/participants/:liste`) ; les outils sans écran React
// (le plan, la palette, un outil Participants de gabarit ou éteint : `OUTILS_SANS_ECRAN`)
// ouvrent leur page v1 par la porte /ouvrir/recording. Seuls les outils-onglets ont une
// carte : ni le calendrier ni le chat (2026-12-02), que la barre du projet porte.
// La barre permanente de la v1 (`projects/show`) : les personnes et l'accès du
// projet, « Inviter », le bouton Chat, l'étoile du titre, « Ajouter un outil »,
// et les gestes du projet (copier le lien, enregistrer comme modèle, quitter).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune";
// Styles from the « Page projet » mockup (DESIGN.md).
const pastille = "rounded-full px-2.5 py-0.5 text-pastille font-bold";
const intertitre = "m-0 text-sur-titre font-black uppercase tracking-[0.12em] text-texte-discret";
const onglet =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
// The quiet management links under the tabs (settings, trash, archived items).
// The colour is kept apart so a destructive gesture can take its own without two text utilities competing.
const lienDeGestionForme =
  "inline-flex min-h-11 items-center px-2 text-secondaire font-bold underline decoration-filet-champ underline-offset-2 focus-visible:outline-2 focus-visible:outline-prune md:min-h-8";
const lienDeGestion = `${lienDeGestionForme} text-texte-discret hover:text-encre`;
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-prune";
// Poser le focus sur un élément qui n'est pas encore monté (la réponse du serveur arrive, l'écran se redessine) :
// quelques images pour l'attendre, jamais le laisser sur BODY.
function focaliserQuandPret(cible: () => HTMLElement | null | undefined, essais = 30) {
  const tenter = () => {
    const el = cible();
    if (el) el.focus();
    else if (essais-- > 0) requestAnimationFrame(tenter);
  };
  requestAnimationFrame(tenter);
}

// Ce que dit « Quitter ce projet » quand le serveur refuse : la règle de la v1 (`flash.project_memberships`),
// « Réessaie » seulement quand rien n'a été dit (réseau, erreur inconnue).
function refusDeDepart(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "last_member") return "Tu es la dernière personne sur ce projet : invite quelqu'un avant de partir, sinon plus personne ne saura qu'il existe.";
    if (e.code === "last_project_admin") return "C'est le dernier admin de ce projet : nomme d'abord quelqu'un d'autre admin du projet.";
    if (e.code === "carried_by_groups") {
      const brut = (e.details as { error?: { groups?: unknown } }).error?.groups;
      const groupes = Array.isArray(brut) ? brut.filter((g): g is string => typeof g === "string") : [];
      return `Tu as accès à ce projet par ${groupes.length > 0 ? enPhrase(groupes) : "un groupe lié"}. Sors-toi du groupe, ou délie le groupe du projet.`;
    }
  }
  return "Tu n'as pas pu quitter ce projet. Réessaie.";
}

const lienEtire =
  "text-encre no-underline after:absolute after:inset-0 after:rounded-carte after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune";

export function AccueilDuProjet() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useAccueilDuProjet(projetId);
  const titre = useRef<HTMLHeadingElement>(null);
  // Le bouton « Chat désactivé : l'activer » : « Désactiver le chat » (rangée de gestes) lui rend le focus.
  const boutonChat = useRef<HTMLButtonElement>(null);
  const donnees = requete.data;
  // « Projet créé. » : l'écran « Nouveau projet » le laisse ; il est dit à
  // l'arrivée, le focus posé sur le nom du projet.
  const [arrivee, setArrivee] = useState("");
  // On a phone the management links and gestures fold behind « Plus d'actions » so the tool cards start on the
  // first screen; from md up they are always shown.
  const [actionsOuvertes, setActionsOuvertes] = useState(false);
  const actionsId = useId();
  const annoncerArrivee = useCallback((t: string) => setArrivee(t), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncerArrivee);
  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));

  return (
    <div className="flex max-w-[1008px] flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {arrivee}
      </p>
      <header className="flex flex-col gap-2">
        <Breadcrumb items={[{ libelle: "Projets", to: "/projets" }, ...(donnees ? [{ libelle: donnees.projet.name }] : [])]} />
        {donnees && (
          <p className="m-0 flex flex-wrap items-center gap-2 [overflow-wrap:anywhere]">
            <PoleChip pole={poleFromKey(donnees.projet.pole?.key)} label={donnees.projet.pole?.label ?? donnees.projet.kind} />
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={titre}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
          >
            {donnees?.projet.name ?? "Projet"}
          </h1>
          {donnees && <Etoile projet={donnees.projet} annoncer={annoncerArrivee} />}
          {donnees?.projet.read_only && <span className={`${pastille} bg-tuile-ble text-ton-attention`}>Lecture seule</span>}
          {donnees?.projet.archived && <span className={`${pastille} bg-encre/7 text-encre-douce`}>Archivé</span>}
          {donnees?.projet.archived && donnees.projet.gerer && !donnees.projet.read_only && (
            <Desarchiver projet={donnees.projet} annoncer={annoncerArrivee} titre={titre} />
          )}
        </div>
        {donnees?.projet.description && (
          <p className="m-0 max-w-2xl whitespace-pre-line text-base leading-relaxed text-encre-douce [overflow-wrap:anywhere]">{donnees.projet.description}</p>
        )}
        {donnees && <BarreDuProjet donnees={donnees} annoncer={annoncerArrivee} boutonChat={boutonChat} />}
        {donnees && <Onglets donnees={donnees} />}
        {/* One wrapping row for every management link and project gesture (the mockup goes straight from the tabs
            to the cards); confirmations open below it at full width. */}
        {donnees && (
          <button
            type="button"
            aria-expanded={actionsOuvertes}
            aria-controls={actionsId}
            onClick={() => setActionsOuvertes((o) => !o)}
            className={`${lienDeGestion} self-end md:hidden`}
          >
            {actionsOuvertes ? "Moins d'actions" : "Plus d'actions"}
          </button>
        )}
        {donnees && (
          <div id={actionsId} className={`${actionsOuvertes ? "flex" : "max-md:hidden"} flex flex-wrap items-start justify-end gap-x-2`}>
          <p className="m-0 flex flex-wrap justify-end gap-x-2">
            {donnees.projet.gerer && (
              <Link
                to={`/projets/${donnees.projet.id}/reglages`}
                className={lienDeGestion}
              >
                Réglages du projet
              </Link>
            )}
            <Link
              to={`/projets/${donnees.projet.id}/corbeille`}
              className={lienDeGestion}
            >
              Corbeille
            </Link>
            <Link
              to={`/projets/${donnees.projet.id}/elements-archives`}
              className={lienDeGestion}
            >
              Éléments archivés
            </Link>
          </p>
          <GestesDuProjet projet={donnees.projet} chat={donnees.chat ?? SANS_CHAT} annoncer={annoncerArrivee} boutonChat={boutonChat} />
          </div>
        )}
      </header>

      {introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`${lienSouligne} text-prune`}>
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement du projet…
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le projet.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Contenu donnees={donnees} />
      )}
    </div>
  );
}

function Contenu({ donnees }: { donnees: Donnees }) {
  const { projet, outils, mis_en_avant, membres } = donnees;
  return (
    <>
      {projet.read_only && (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-vide bg-tuile-ble px-4 py-2 text-sm text-ton-attention">
          <p className="m-0 min-w-0 py-2 [overflow-wrap:anywhere]">
            <strong>Tu consultes ce projet en lecture seule</strong> : tu n'es pas membre de «{" "}
            {projet.name}
            {" "}».
          </p>
          {projet.demande_acces && (
            <a href={projet.demande_acces} className={`${lienSouligne} inline-flex min-h-11 items-center text-ton-attention`}>
              Demander l'accès
            </a>
          )}
          <Link to="/projets?vue=tous" className={`${lienSouligne} inline-flex min-h-11 items-center text-ton-attention`}>
            Tous les projets
          </Link>
        </div>
      )}

      {mis_en_avant.length > 0 && (
        <section aria-labelledby="t-mis-en-avant" className="flex flex-col gap-2">
          <h2 id="t-mis-en-avant" className={intertitre}>
            Mis en avant
          </h2>
          <ul className="m-0 list-none divide-y divide-encre/8 overflow-hidden rounded-carte bg-surface shadow-carte-douce p-0">
            {mis_en_avant.map((m) => (
              <li key={m.id}>
                <a
                  href={ouvrirRecording(m.id)}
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
        <h2 id="t-outils" className={intertitre}>
          Outils
        </h2>
        {outils.length === 0 ? (
          <p className="m-0 text-encre-douce">Aucun outil n'est activé dans ce projet.</p>
        ) : (
          <ul data-testid="grille-outils" className="m-0 grid list-none grid-cols-1 gap-4 p-0 md:grid-cols-2">
            {outils.map((o) => (
              <CarteOutil
                key={o.id}
                outil={o}
                projetId={projet.id}
                premier={outils.find((x) => x.kind === o.kind)?.id === o.id}
                ecrire={!projet.read_only}
              />
            ))}
          </ul>
        )}
      </section>

      <section aria-labelledby="t-personnes" className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <h2 id="t-personnes" className={intertitre}>
            Personnes du projet
          </h2>
          <span className={`${pastille} ${projet.access === "invite_only" ? "bg-tuile-ble text-ton-attention" : "bg-tuile-lavande text-prune"}`}>
            {projet.access === "invite_only" ? "Sur invitation" : "Tout le hub"}
          </span>
          <Link to={`/projets/${projet.id}/personnes`} className={`${lienSouligne} inline-flex min-h-11 items-center px-1 text-sm text-prune`}>
            Voir et gérer les personnes
          </Link>
        </div>
        {membres.length === 0 ? (
          <p className="m-0 text-encre-douce">Personne n'est encore membre de ce projet.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-x-5 gap-y-3 p-0">
            {membres.map((m) => (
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

type Cible = { to: string } | { href: string; externe: boolean } | { aucune: true };

// Les outils-onglets qui n'ont pas d'écran React : leur racine garde sa page v1 (la porte
// /ouvrir/recording y mène, et ne ramène jamais à cette page). Hors de cette liste et des écrans
// ci-dessous, une carte sans cible n'est PAS un lien (jamais /ouvrir/projet : la page du projet est
// cet écran, le lien bouclerait sur lui-même).
// `participant_list` y reste pour un projet sans écran (gabarit, outil éteint) : sa carte a alors `chemin` nul.
export const OUTILS_SANS_ECRAN = ["plan", "palette", "participant_list", "schedule"] as const;

// Où mène la carte : l'onglet React quand il existe (le premier outil de son
// type ; un second tableau de messages ou coffre s'y ouvre aussi), sinon la v1.
function cibleOutil(o: OutilAccueil, projetId: number, premier: boolean): Cible {
  const base = `/projets/${projetId}`;
  if (o.kind === "reporting") return { to: `${base}/reporting` };
  if (o.racine !== null) {
    if (o.kind === "participant_list" && o.chemin) return { to: o.chemin };
    if (o.kind === "message_board") return { to: premier ? `${base}/messages` : `${base}/messages?tableau=${o.racine}` };
    if (o.kind === "vault") return { to: premier ? `${base}/documents` : `${base}/documents/${o.racine}` };
    if (o.kind === "todoset" && premier) return { to: `${base}/taches` };
    if (o.kind === "card_table") return { to: `${base}/tableaux/${o.racine}` };
    if (o.kind === "inbox") return { to: `${base}/inboxes/${o.racine}` };
    if (o.kind === "retrospective") return { to: premier ? `${base}/retrospectives` : `${base}/retrospectives?board=${o.racine}` };
    // Le reste (OUTILS_SANS_ECRAN, un second Tâches) : la page v1 de la racine.
    return { href: ouvrirRecording(o.racine), externe: false };
  }
  if (o.url) return { href: o.url, externe: true };
  return { aucune: true };
}

const VIDES: Record<string, string> = {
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

function CarteOutil({ outil, projetId, premier, ecrire }: { outil: OutilAccueil; projetId: number; premier: boolean; ecrire: boolean }) {
  const cible = cibleOutil(outil, projetId, premier);
  const vide = VIDES[outil.kind];
  const rich = RICH_CARD_KINDS.includes(outil.kind) && outil.racine !== null;
  const create = ecrire && rich ? createGesture(outil, projetId, premier) : null;
  const retro = rich && outil.kind === "retrospective";
  return (
    <li
      className={`relative flex min-w-0 flex-col gap-2.5 rounded-carte p-6 ${retro ? "bg-tuile-pousse" : "bg-surface shadow-carte-douce"} ${FULL_WIDTH_KINDS.includes(outil.kind) ? "md:col-span-2" : ""}`}
    >
      <div className="flex min-h-11 flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <h3 className="m-0 min-w-0 text-h3-carte font-black leading-snug text-encre [overflow-wrap:anywhere]">
          <ToolTitle outil={outil} cible={cible} stretched={!rich} />
        </h3>
        {create && (
          <Link to={create.to} className={`${classesBouton("create", true)} ${hitArea}`}>
            <ContenuBouton variante="create" enTete>
              {create.label}
            </ContenuBouton>
          </Link>
        )}
      </div>
      {"aucune" in cible && <p className="m-0 text-sm text-texte-discret">Cet outil n'a pas encore d'écran dans cette version.</p>}
      {outil.description && (
        <p className={`m-0 line-clamp-2 text-sm [overflow-wrap:anywhere] ${retro ? "text-encre-douce" : "text-texte-discret"}`}>{outil.description}</p>
      )}
      {rich ? (
        <RichCardBody outil={outil} projetId={projetId} premier={premier} ecrire={ecrire} vide={vide} />
      ) : outil.apercu.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {outil.apercu.map((l) => (
            <li key={l.id} className="flex min-w-0 items-baseline gap-2 text-sm text-encre-douce">
              <span className="min-w-0 flex-1 truncate">{l.title ?? "Sans titre"}</span>
              <Detail kind={outil.kind} ligne={l} />
            </li>
          ))}
        </ul>
      ) : (
        vide && <p className="m-0 text-sm text-texte-discret">{vide}</p>
      )}
    </li>
  );
}

function ToolTitle({ outil, cible, stretched }: { outil: OutilAccueil; cible: Cible; stretched: boolean }) {
  const className = stretched ? lienEtire : titleLink;
  if ("aucune" in cible) return <span>{outil.name}</span>;
  if ("to" in cible)
    return (
      <Link to={cible.to} className={className}>
        {outil.name}
      </Link>
    );
  return (
    <a href={cible.href} className={className} {...(cible.externe ? { target: "_blank", rel: "noopener noreferrer" } : {})}>
      {outil.name}
      {cible.externe && (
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
function createGesture(o: OutilAccueil, projetId: number, premier: boolean): { to: string; label: string } | null {
  if (o.racine === null) return null;
  const base = `/projets/${projetId}`;
  if (o.kind === "message_board") return { to: `${base}/messages/nouveau${premier ? "" : `?tableau=${o.racine}`}`, label: "Nouveau message" };
  if (o.kind === "todoset" && premier) return { to: `${base}/taches`, label: "Nouvelle tâche" };
  if (o.kind === "vault") return { to: lienNouveauDocument(projetId, o.racine), label: "Nouveau document" };
  return null;
}

function RichCardBody({ outil, projetId, premier, ecrire, vide }: { outil: OutilAccueil; projetId: number; premier: boolean; ecrire: boolean; vide?: string }) {
  if (outil.kind === "retrospective") return <RetroInvitation outil={outil} projetId={projetId} premier={premier} ecrire={ecrire} />;
  const forMe = outil.kind === "todoset" ? (outil.for_me ?? []) : [];
  if (outil.apercu.length === 0 && forMe.length === 0) return vide ? <p className="m-0 text-sm text-texte-discret">{vide}</p> : null;
  if (outil.kind === "message_board") return <MessagesPreview rows={outil.apercu} projetId={projetId} />;
  if (outil.kind === "todoset") return <TodosPreview rows={outil.apercu} forMe={forMe} projetId={projetId} vide={vide} />;
  return <DocumentsPreview rows={outil.apercu} projetId={projetId} />;
}

function MessagesPreview({ rows, projetId }: { rows: LigneApercu[]; projetId: number }) {
  return (
    <ul className="m-0 flex list-none flex-col divide-y divide-encre/10 p-0">
      {rows.map((l) => {
        const author = l.author?.name ?? l.detail ?? null;
        const comments = l.comments_count ?? 0;
        return (
          <li key={l.id}>
            <Link to={`/projets/${projetId}/messages/${l.id}`} className={rowLink}>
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

function TodosPreview({ rows, forMe, projetId, vide }: { rows: LigneApercu[]; forMe: TodoForMe[]; projetId: number; vide?: string }) {
  const today = jourDe(new Date());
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
                <Link to={`/projets/${projetId}/todolists/${l.id}`} className={`${rowLink} flex-col gap-2 py-2`}>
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
        vide && <p className="m-0 text-sm text-texte-discret">{vide}</p>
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
                  <Link to={`/projets/${projetId}/todos/${t.id}`} className={rowLink}>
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
  const gap = ecartEnJours(dueOn, today);
  if (gap === -1) return { text: "En retard d'un jour", overdue: true };
  if (gap < 0) return { text: `En retard de ${-gap} jours`, overdue: true };
  if (gap === 0) return { text: "Pour aujourd'hui", overdue: false };
  if (gap === 1) return { text: "Pour demain", overdue: false };
  return { text: `Pour le ${dateLongue(dueOn).toLowerCase()}`, overdue: false };
}

// The pastel tiles in DESIGN order (lavande, blé, rose, pousse), one after the other, as the mockup's `.tile` rule.
const TILE_BACKGROUNDS = ["bg-tuile-lavande", "bg-tuile-ble", "bg-tuile-rose", "bg-tuile-pousse"] as const;

function documentKindLabel(l: LigneApercu): string {
  if (l.type === "Vault") return "Dossier";
  if (l.type === "CloudLink") return "Lien";
  if (l.type === "Upload") return l.file_kind === "pdf" ? "PDF" : l.file_kind === "image" ? "Photo" : "Fichier";
  return "Document";
}

function documentPath(l: LigneApercu, projetId: number): string {
  if (l.type === "Vault") return lienDuDossier(projetId, l.id);
  if (l.type === "Upload") return lienDuFichier(projetId, l.id);
  if (l.type === "CloudLink") return lienDuLienCloud(projetId, l.id);
  return lienDuDocument(projetId, l.id);
}

function documentSubtitle(l: LigneApercu): string | null {
  if (l.type === "Vault") {
    const n = l.items_count ?? 0;
    return n === 0 ? "Dossier vide" : `${n} fichier${n > 1 ? "s" : ""}`;
  }
  if (!l.updated_at) return null;
  const when = ilYa(l.updated_at);
  return l.edited_by ? `Modifié ${when} par ${l.edited_by}` : when.charAt(0).toUpperCase() + when.slice(1);
}

function DocumentsPreview({ rows, projetId }: { rows: LigneApercu[]; projetId: number }) {
  return (
    <ul className="m-0 grid list-none grid-cols-[repeat(auto-fill,minmax(180px,1fr))] gap-3.5 p-0">
      {rows.map((l, i) => {
        const subtitle = documentSubtitle(l);
        return (
          <li key={l.id} className="min-w-0">
            <Link
              to={documentPath(l, projetId)}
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

function RetroInvitation({ outil, projetId, premier, ecrire }: { outil: OutilAccueil; projetId: number; premier: boolean; ecrire: boolean }) {
  return (
    <div className="flex flex-wrap items-center justify-between gap-4">
      <p className="m-0 max-w-xl flex-[1_1_320px] text-base text-encre-douce">
        Prépare la rétrospective du projet : ce qui a marché, ce qu'on garde, ce qu'on change.
      </p>
      {ecrire && (
        <Link to={retrosPath(projetId, premier ? null : outil.racine, "/new")} className={`${classesBouton("primary")} ${hitArea}`}>
          <ContenuBouton variante="primary">Préparer la rétrospective</ContenuBouton>
        </Link>
      )}
    </div>
  );
}

function Detail({ kind, ligne }: { kind: string; ligne: LigneApercu }) {
  let texte: string | null = null;
  if (kind === "message_board") texte = ligne.detail ?? null;
  else if (kind === "todoset" && ligne.total !== undefined) {
    const faites = ligne.faites ?? 0;
    texte = `${faites} faite${faites > 1 ? "s" : ""} sur ${ligne.total}`;
  } else if (kind === "card_table" && ligne.total !== undefined) texte = `${ligne.total} carte${ligne.total > 1 ? "s" : ""}`;
  return texte ? <span className="max-w-[45%] flex-none truncate text-xs text-texte-discret">{texte}</span> : null;
}

// La barre d'onglets du projet, la même que sur Messages, Tâches, Documents et
// Activité : « Accueil du projet » est la page courante. « Activité » suit
// l'accueil : c'est la place de l'onglet « Activité » en v1 (le premier, la
// page du projet), que la v2 partage entre l'accueil et le fil.
function Onglets({ donnees }: { donnees: Donnees }) {
  const base = `/projets/${donnees.projet.id}`;
  const a = (kind: string) => donnees.outils.some((o) => o.kind === kind && o.racine !== null);
  const autre = `${onglet} border-transparent text-texte-discret hover:text-encre`;
  return (
    <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12">
      <Link to={base} aria-current="page" className={`${onglet} border-prune text-encre`}>
        Accueil du projet
      </Link>
      <Link to={`${base}/activite`} className={autre}>
        Activité
      </Link>
      {a("message_board") && (
        <Link to={`${base}/messages`} className={autre}>
          Messages
        </Link>
      )}
      {a("todoset") && (
        <Link to={`${base}/taches`} className={autre}>
          Tâches
        </Link>
      )}
      {a("vault") && (
        <Link to={`${base}/documents`} className={autre}>
          Documents
        </Link>
      )}
    </nav>
  );
}

const gesteBouton =
  `${lienDeGestion} aria-disabled:opacity-60`;

// L'étoile du titre (v1 `projects/_header`) : ajouter le projet à mes favoris, ou l'en retirer. Absente en lecture seule
// (épingler est un geste de membre) ; la même épingle que celle de la liste des projets.
// Un échec reste écrit sous le titre (#375), pas seulement annoncé : le bouton ne change pas d'état, la personne doit
// voir que son clic n'a pas pris. Le message part au clic suivant ; sa clé suit le nombre d'échecs pour être redit.
function Etoile({ projet, annoncer }: { projet: Donnees["projet"]; annoncer: (t: string) => void }) {
  const etoile = useEtoileDuProjet(projet.id, projet.hub_id);
  const [echecs, setEchecs] = useState(0);
  const [enEchec, setEnEchec] = useState(false);
  const erreurId = useId();
  if (projet.read_only) return null;
  const libelle = projet.etoile ? "Retirer des favoris" : "Ajouter aux favoris";
  return (
    <>
      <button
        type="button"
        aria-label={libelle}
        aria-describedby={enEchec ? erreurId : undefined}
        title={libelle}
        data-testid="project-header-star-button"
        aria-disabled={etoile.isPending || undefined}
        onClick={() => {
          if (etoile.isPending) return;
          setEnEchec(false);
          etoile.mutate(!projet.etoile, {
            onSuccess: () => annoncer(projet.etoile ? `${projet.name} retiré des favoris.` : `${projet.name} ajouté aux favoris.`),
            onError: () => {
              setEchecs((n) => n + 1);
              setEnEchec(true);
            },
          });
        }}
        className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full focus-visible:outline-2 focus-visible:outline-prune ${projet.etoile ? "text-point-miel" : "text-texte-discret hover:bg-canevas"}`}
      >
        {/* Starred: honey fill outlined in ink, the outline carries the 3:1 contrast (DESIGN.md). */}
        <svg viewBox="0 0 24 24" className="size-6" fill={projet.etoile ? "currentColor" : "none"} stroke={projet.etoile ? "var(--color-encre)" : "currentColor"} strokeWidth={projet.etoile ? 1.5 : 2} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
          <polygon points="12 2 15.09 8.26 22 9.27 17 14.14 18.18 21.02 12 17.77 5.82 21.02 7 14.14 2 9.27 8.91 8.26 12 2" />
        </svg>
      </button>
      {enEchec && (
        <p key={echecs} id={erreurId} role="alert" data-testid="project-header-star-error" className="order-last m-0 basis-full text-sm font-bold text-alerte">
          {projet.etoile ? "Le projet n'a pas pu être retiré des favoris." : "Le projet n'a pas pu être ajouté aux favoris."} Réessaie.
        </p>
      )}
    </>
  );
}

// La barre permanente du projet (v1 `projects/show`, zone gauche) : les personnes et l'accès, « Inviter » (la page Personnes
// porte l'invitation), le bouton Chat et « Ajouter un outil ». La zone droite de la v1 (le ···) est la rangée de gestes sous les onglets.
function BarreDuProjet({ donnees, annoncer, boutonChat }: { donnees: Donnees; annoncer: (t: string) => void; boutonChat: RefObject<HTMLButtonElement | null> }) {
  const { projet, membres } = donnees;
  const me = useMe();
  // Inviter est un geste d'admin du hub ; les autres lisent les personnes du projet.
  const adminDuHub = me.data?.hubs.some((h) => h.id === projet.hub_id && h.role === "admin") ?? false;
  const invitation = projet.access === "invite_only";
  const ecrit = !projet.read_only;
  return (
    <div data-testid="perma-toolbar" className="flex flex-wrap items-center gap-x-4 gap-y-1">
      <Link
        to={`/projets/${projet.id}/personnes`}
        data-testid="pt-project-people"
        className="inline-flex min-h-11 items-center gap-2 rounded-full px-1 text-sm no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true" className="flex -space-x-1.5">
          {membres.slice(0, 5).map((m) => (
            <Avatar key={m.id} name={m.name} size={24} />
          ))}
        </span>
        <span data-testid="pt-project-access" data-state={projet.access} className={`${pastille} ${invitation ? "bg-tuile-ble text-ton-attention" : "bg-tuile-lavande text-prune"}`}>
          {invitation ? "Sur invitation" : "Tout le hub"}
        </span>
        <span className="sr-only">Voir les personnes du projet</span>
      </Link>
      {ecrit && (
        <Link to={`/projets/${projet.id}/personnes`} data-testid="project-invite" className={`${gesteBouton} no-underline hover:underline`}>
          {adminDuHub ? "Inviter des personnes" : "Personnes du projet"}
        </Link>
      )}
      <BoutonChat projet={projet} chat={donnees.chat ?? SANS_CHAT} annoncer={annoncer} boutonChat={boutonChat} />
      {projet.gerer && ecrit && <AjouterUnOutilDeLaPage projet={projet} annoncer={annoncer} />}
    </div>
  );
}

// Le bouton « Chat » (v1 `projects/_chat_button`) : éteint, une pastille en pointillé qui s'allume d'un clic pour qui peut régler
// le projet ; allumé, un lien par salon, dans la Messagerie du hub du projet, avec son non-lu. Rien si le hub n'offre pas le Chat.
// Un accueil sans bloc `chat` (réponse d'une version antérieure) : pas de Chat à montrer.
const SANS_CHAT: Donnees["chat"] = { offert: false, actif: false, peut_gerer: false, salons: [] };

function BoutonChat({
  projet,
  chat,
  annoncer,
  boutonChat,
}: {
  projet: Donnees["projet"];
  chat: Donnees["chat"];
  annoncer: (t: string) => void;
  boutonChat: RefObject<HTMLButtonElement | null>;
}) {
  const bascule = useChatDuProjet(projet.id, projet.hub_id);
  const groupe = useRef<HTMLSpanElement>(null);
  const premierLien = useRef<HTMLAnchorElement>(null);
  if (!chat.offert) return null;
  if (!chat.actif) {
    if (!chat.peut_gerer) {
      return (
        <span data-testid="project-chat" data-state="off" className="inline-flex min-h-11 items-center rounded-full border border-dashed border-filet-champ px-3 text-sm text-encre-douce">
          Chat désactivé
        </span>
      );
    }
    return (
      <button
        ref={boutonChat}
        type="button"
        data-testid="project-chat"
        data-state="off"
        aria-disabled={bascule.isPending || undefined}
        onClick={() => {
          if (bascule.isPending) return;
          bascule.mutate(true, {
            onSuccess: () => {
              annoncer("Chat activé.");
              // Le bouton qu'on vient de presser disparaît : le focus passe au premier lien du Chat (ou à son groupe).
              focaliserQuandPret(() => premierLien.current ?? groupe.current);
            },
            onError: () => annoncer("Le chat n'a pas pu être activé. Réessaie."),
          });
        }}
        className="inline-flex min-h-11 items-center rounded-full border border-dashed border-filet-champ px-3 text-sm font-medium text-encre-douce hover:border-prune hover:text-prune focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60"
      >
        Chat désactivé : l'activer
      </button>
    );
  }
  const plusieurs = chat.salons.length > 1;
  return (
    <span ref={groupe} tabIndex={-1} role="group" aria-label="Chat du projet" data-testid="project-chat" data-state="on" className="inline-flex flex-wrap items-center gap-2 focus:outline-none">
      {chat.salons.map((salon, i) => (
        <Link
          key={salon.id}
          ref={i === 0 ? premierLien : undefined}
          to={`/messagerie/canal/${salon.id}?hub=${projet.hub_id}`}
          data-testid="project-chat-open"
          className="inline-flex min-h-11 items-center gap-2 rounded-full bg-encre px-4 text-sm font-bold text-white no-underline hover:bg-encre-douce focus-visible:outline-2 focus-visible:outline-prune"
        >
          {plusieurs ? `Chat · ${salon.nom}` : "Chat"}
          {salon.non_lus > 0 && (
            <span data-testid="project-chat-unread" className="inline-flex min-w-5 items-center justify-center rounded-full bg-point-miel px-1.5 text-xs font-bold leading-5 text-encre">
              {salon.non_lus}
              <span className="sr-only"> {salon.non_lus === 1 ? "nouvelle ligne" : "nouvelles lignes"}</span>
            </span>
          )}
        </Link>
      ))}
    </span>
  );
}

// « Ajouter un outil » depuis la page du projet : le formulaire des réglages (le même, l'outil se pose par le même geste),
// ouvert ici sans quitter la page. Réservé à qui règle le projet (admins du projet et du hub).
function AjouterUnOutilDeLaPage({ projet, annoncer }: { projet: Donnees["projet"]; annoncer: (t: string) => void }) {
  const [ouvert, setOuvert] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const reglages = useReglagesDuProjet(projet.id, ouvert);
  return (
    <div className="flex flex-col gap-2">
      <button
        ref={declencheur}
        type="button"
        data-testid="add-tool-trigger"
        aria-expanded={ouvert}
        aria-controls="ajouter-un-outil"
        onClick={() => setOuvert((o) => !o)}
        className={gesteBouton}
      >
        Ajouter un outil
      </button>
      {ouvert && (
        <div
          id="ajouter-un-outil"
          data-testid="add-tool-form"
          onKeyDown={(e) => {
            if (e.key !== "Escape") return;
            e.stopPropagation();
            setOuvert(false);
            declencheur.current?.focus();
          }}
          className="w-[min(32rem,calc(100vw-2rem))] rounded-menu bg-surface p-4 shadow-menu"
        >
          {reglages.isPending ? (
            <p role="status" className="m-0 text-texte-discret">
              Chargement des outils…
            </p>
          ) : reglages.isError || !reglages.data ? (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              Impossible de charger les outils.
            </p>
          ) : reglages.data.ajoutables.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Tous les outils proposés sont déjà dans ce projet.</p>
          ) : (
            <AjouterUnOutil r={reglages.data} annoncer={annoncer} rendreAuTitre={() => declencheur.current?.focus()} />
          )}
        </div>
      )}
    </div>
  );
}

// Les gestes du ··· de la v1, à droite sous les onglets : copier le lien, enregistrer comme modèle, quitter le projet, éteindre le Chat.
// Une confirmation en ligne pour les deux gestes qui engagent ; le focus revient au bouton qui l'a ouverte.
function GestesDuProjet({
  projet,
  chat,
  annoncer,
  boutonChat,
}: {
  projet: Donnees["projet"];
  chat: Donnees["chat"];
  annoncer: (t: string) => void;
  boutonChat: RefObject<HTMLButtonElement | null>;
}) {
  const navigate = useNavigate();
  const me = useMe();
  const [confirmation, setConfirmation] = useState<"modele" | "quitter" | "nova" | null>(null);
  const [alerte, setAlerte] = useState<string | null>(null);
  const [modele, setModele] = useState<{ id: number; name: string } | null>(null);
  const boutonModele = useRef<HTMLButtonElement>(null);
  const boutonQuitter = useRef<HTMLButtonElement>(null);
  const boutonNova = useRef<HTMLButtonElement>(null);
  const nova = useNovaDuProjet(projet.id, projet.hub_id);
  const enregistrer = useEnregistrerCommeModele(projet.id, projet.hub_id);
  const quitter = useQuitterLeProjet(projet.id, projet.hub_id);
  const chatDuProjet = useChatDuProjet(projet.id, projet.hub_id);
  const adminDuHub = me.data?.hubs.some((h) => h.id === projet.hub_id && h.role === "admin") ?? false;

  const annuler = (qui: "modele" | "quitter" | "nova") => {
    setConfirmation(null);
    requestAnimationFrame(() => (qui === "modele" ? boutonModele : qui === "nova" ? boutonNova : boutonQuitter).current?.focus());
  };

  const copier = async () => {
    const lien = `${window.location.origin}/app/projets/${projet.id}`;
    try {
      await navigator.clipboard.writeText(lien);
      annoncer("Lien copié.");
    } catch {
      annoncer(`Le lien n'a pas pu être copié : ${lien}`);
    }
  };

  return (
    <div data-testid="project-gestes" className="flex flex-wrap justify-end gap-x-2 [&>:not(.gestes-ligne)]:basis-full">
      {projet.design && ((projet.conception_url ?? "") !== "" || (projet.outils_anciens ?? []).length > 0) && (
        <nav aria-label="Outils anciens du projet design" data-testid="project-design-anciens" className="gestes-ligne flex flex-wrap justify-end gap-x-2">
          {projet.conception_url && (
            <a href={projet.conception_url} data-testid="project-conception-ancien" className={gesteBouton}>
              Conception (ancien)
            </a>
          )}
          {(projet.outils_anciens ?? []).map((o) => (
            <a key={o.url} href={o.url} data-testid="project-outil-ancien" className={gesteBouton}>
              {o.nom}
            </a>
          ))}
        </nav>
      )}
      <div className="gestes-ligne flex flex-wrap justify-end gap-x-2">
        <button type="button" data-testid="project-copy-link" onClick={() => void copier()} className={gesteBouton}>
          Copier le lien
        </button>
        {projet.peut_modele && (
          <button
            ref={boutonModele}
            type="button"
            data-testid="project-save-as-template"
            onClick={() => {
              setAlerte(null);
              setConfirmation("modele");
            }}
            className={gesteBouton}
          >
            Enregistrer comme modèle
          </button>
        )}
        {chat.offert && chat.actif && chat.peut_gerer && (
          <button
            type="button"
            data-testid="project-chat-off"
            aria-disabled={chatDuProjet.isPending || undefined}
            onClick={() => {
              if (chatDuProjet.isPending) return;
              chatDuProjet.mutate(false, {
                onSuccess: () => {
                  annoncer("Chat désactivé. Les salons sont gardés.");
                  // « Désactiver le chat » disparaît : le focus passe au bouton qui rallume le Chat.
                  focaliserQuandPret(() => boutonChat.current);
                },
                onError: () => annoncer("Le chat n'a pas pu être désactivé. Réessaie."),
              });
            }}
            className={gesteBouton}
          >
            Désactiver le chat
          </button>
        )}
        {adminDuHub && (
          <button
            ref={boutonNova}
            type="button"
            data-testid="project-nova-sharing"
            aria-pressed={projet.nova_partage === true}
            onClick={() => {
              setAlerte(null);
              setConfirmation("nova");
            }}
            className={gesteBouton}
          >
            {projet.nova_partage ? "Partagé au réseau Nova ✓" : "Partager au réseau Nova"}
          </button>
        )}
        {projet.peut_quitter && (
          <button
            ref={boutonQuitter}
            type="button"
            data-testid="project-leave"
            onClick={() => {
              setAlerte(null);
              setConfirmation("quitter");
            }}
            className={`${lienDeGestionForme} text-alerte aria-disabled:opacity-60`}
          >
            Quitter ce projet
          </button>
        )}
      </div>
      {confirmation === "modele" && (
        <ConfirmationEnLigne
          texte={`Créer un modèle à partir de « ${projet.name} » ? Le projet ne bouge pas ; la copie ira dans les modèles du hub.`}
          libelle="Enregistrer le modèle"
          envoi={enregistrer.isPending}
          onConfirmer={() => {
            if (enregistrer.isPending) return;
            enregistrer.mutate(undefined, {
              onSuccess: (m) => {
                setConfirmation(null);
                setModele(m);
                annoncer(`Modèle « ${m.name} » enregistré.`);
                requestAnimationFrame(() => boutonModele.current?.focus());
              },
              onError: (e) => setAlerte(e instanceof ApiError && e.code === "hq_protected" ? "Le QG ne s'enregistre pas en modèle." : "Le modèle n'a pas pu être enregistré. Réessaie."),
            });
          }}
          onAnnuler={() => annuler("modele")}
          nommeeParLaQuestion
        />
      )}
      {confirmation === "quitter" && (
        <ConfirmationEnLigne
          texte="Te retirer de ce projet ?"
          libelle="Me retirer"
          danger
          envoi={quitter.isPending}
          onConfirmer={() => {
            if (quitter.isPending) return;
            quitter.mutate(projet.moi, {
              onSuccess: () => navigate("/projets", { state: { annonce: `Tu as quitté « ${projet.name} ».` } }),
              onError: (e) => setAlerte(refusDeDepart(e)),
            });
          }}
          onAnnuler={() => annuler("quitter")}
          nommeeParLaQuestion
        />
      )}
      {confirmation === "nova" && (
        <ConfirmationEnLigne
          texte={projet.nova_partage ? "Retirer ce projet du réseau Nova ?" : "Exposer les données de ce projet à Nova pour les autres hubs ?"}
          libelle={projet.nova_partage ? "Retirer du réseau Nova" : "Partager au réseau Nova"}
          danger={projet.nova_partage}
          envoi={nova.isPending}
          onConfirmer={() => {
            if (nova.isPending) return;
            const partager = !projet.nova_partage;
            nova.mutate(partager, {
              onSuccess: () => {
                setConfirmation(null);
                annoncer(partager ? "Projet partagé au réseau Nova." : "Projet retiré du réseau Nova.");
                focaliserQuandPret(() => boutonNova.current);
              },
              onError: (e) =>
                setAlerte(
                  e instanceof ApiError && e.status === 403
                    ? "Seul·e un·e admin du hub peut partager un projet au réseau Nova."
                    : "Le partage au réseau Nova n'a pas pu être modifié. Réessaie.",
                ),
            });
          }}
          onAnnuler={() => annuler("nova")}
          nommeeParLaQuestion
        />
      )}
      {modele && (
        <p data-testid="project-template-saved" className="m-0 text-sm text-encre-douce">
          Modèle « {modele.name} » enregistré.{" "}
          {adminDuHub && (
            <Link to="/hub/reglages/modeles" className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
              Voir les modèles du hub
            </Link>
          )}
        </p>
      )}
      {alerte && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}
    </div>
  );
}

// La pastille « Archivé » a son geste, comme la v1 (`projects/_header`) : « Désarchiver » remet le projet en circulation
// (un réglage du projet). La pastille et le bouton partent ensemble : le focus passe au nom du projet.
function Desarchiver({ projet, annoncer, titre }: { projet: Donnees["projet"]; annoncer: (t: string) => void; titre: RefObject<HTMLHeadingElement | null> }) {
  const desarchiver = useDesarchiverLeProjet(projet.id, projet.hub_id);
  const [alerte, setAlerte] = useState(false);
  return (
    <>
      <button
        type="button"
        data-testid="project-archived-banner-unarchive"
        aria-disabled={desarchiver.isPending || undefined}
        onClick={() => {
          if (desarchiver.isPending) return;
          setAlerte(false);
          desarchiver.mutate(undefined, {
            onSuccess: () => {
              annoncer(`${projet.name} désarchivé.`);
              focaliserQuandPret(() => titre.current);
            },
            onError: () => setAlerte(true),
          });
        }}
        className={gesteBouton}
      >
        Désarchiver
      </button>
      {alerte && (
        <span role="alert" className="text-sm font-bold text-alerte">
          Le projet n'a pas pu être désarchivé. Réessaie.
        </span>
      )}
    </>
  );
}
