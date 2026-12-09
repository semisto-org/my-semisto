import { useCallback, useRef, useState } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useAccueilDuProjet, type AccueilDuProjet as Donnees, type LigneApercu, type OutilAccueil } from "../../api/projectHome";
import { ouvrirProjet, ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { useAnnonceDArrivee } from "./annonceDArrivee";

// La page d'accueil d'un projet, d'après la page projet v1 (projects/show) :
// le pôle, le nom, la description, les pastilles « Lecture seule » et
// « Archivé », puis une carte par outil allumé, dans l'ordre des onglets v1,
// avec un aperçu (derniers messages, listes en cours, derniers documents,
// colonnes d'un tableau), « Mis en avant » et les personnes du projet.
// Messages, Tâches et Documents s'ouvrent dans leurs onglets React ; les
// autres outils, dans la v1 par la porte /ouvrir. Lecture seulement. Seuls les
// outils-onglets ont une carte : ni le calendrier ni le chat (2026-12-02).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const intertitre = "m-0 text-xs font-bold uppercase tracking-[0.12em] text-loam-500";
const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-brand-600";
const lienEtire =
  "text-loam-900 no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600";

export function AccueilDuProjet() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useAccueilDuProjet(projetId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  // « Projet créé. » : l'écran « Nouveau projet » le laisse ; il est dit à
  // l'arrivée, le focus posé sur le nom du projet.
  const [arrivee, setArrivee] = useState("");
  const annoncerArrivee = useCallback((t: string) => setArrivee(t), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncerArrivee);
  // 403 ou 404 : rien à réessayer, le projet est fermé ou n'existe pas.
  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <p role="status" className="sr-only">
        {arrivee}
      </p>
      <header className="flex flex-col gap-2">
        <Link
          to="/projets"
          className="inline-flex min-h-11 w-fit items-center gap-1 text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          <span aria-hidden="true">←</span>Projets
        </Link>
        {donnees && (
          <p className="m-0 flex items-center gap-2 text-xs font-semibold uppercase tracking-[0.13em] text-loam-500 [overflow-wrap:anywhere]">
            <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: donnees.projet.pole?.color ?? "#5b5781" }} />
            {donnees.projet.pole?.label ?? donnees.projet.kind}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={titre}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none"
          >
            {donnees?.projet.name ?? "Projet"}
          </h1>
          {donnees?.projet.read_only && <span className={`${pastille} bg-humus-100 text-humus-700`}>Lecture seule</span>}
          {donnees?.projet.archived && <span className={`${pastille} bg-loam-100 text-loam-700`}>Archivé</span>}
        </div>
        {donnees?.projet.description && (
          <p className="m-0 max-w-2xl whitespace-pre-line text-[15px] leading-relaxed text-loam-700 [overflow-wrap:anywhere]">{donnees.projet.description}</p>
        )}
        {donnees && <Onglets donnees={donnees} />}
        {donnees && (
          <p className="m-0 flex flex-wrap justify-end gap-x-2">
            {donnees.projet.gerer && (
              <Link
                to={`/projets/${donnees.projet.id}/reglages`}
                className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
              >
                Réglages du projet
              </Link>
            )}
            <Link
              to={`/projets/${donnees.projet.id}/corbeille`}
              className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Corbeille
            </Link>
            <Link
              to={`/projets/${donnees.projet.id}/elements-archives`}
              className="inline-flex min-h-11 items-center px-2 text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Éléments archivés
            </Link>
            <a href={ouvrirProjet(donnees.projet.id)} className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
              Ouvrir dans l'ancienne version
            </a>
          </p>
        )}
      </header>

      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projets" className={`${lienSouligne} text-brand-700`}>
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement du projet…
        </p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le projet.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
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
        <div className="flex flex-wrap items-center gap-x-4 gap-y-1 rounded-xl border border-humus-200 bg-humus-50/70 px-4 py-2 text-sm text-humus-800">
          <p className="m-0 min-w-0 py-2 [overflow-wrap:anywhere]">
            <strong>Tu consultes ce projet en lecture seule</strong> : tu n'es pas membre de «{" "}
            {projet.name}
            {" "}».
          </p>
          {projet.demande_acces && (
            <a href={projet.demande_acces} className={`${lienSouligne} inline-flex min-h-11 items-center text-humus-900`}>
              Demander l'accès
            </a>
          )}
          <Link to="/projets?vue=tous" className={`${lienSouligne} inline-flex min-h-11 items-center text-humus-900`}>
            Tous les projets
          </Link>
        </div>
      )}

      {mis_en_avant.length > 0 && (
        <section aria-labelledby="t-mis-en-avant" className="flex flex-col gap-2">
          <h2 id="t-mis-en-avant" className={intertitre}>
            Mis en avant
          </h2>
          <ul className="m-0 list-none divide-y divide-loam-100 overflow-hidden rounded-xl border border-loam-200 bg-white p-0">
            {mis_en_avant.map((m) => (
              <li key={m.id}>
                <a
                  href={ouvrirRecording(m.id)}
                  className="flex min-h-11 flex-wrap items-center gap-x-2 px-4 py-2 text-sm no-underline hover:bg-loam-50 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-brand-600"
                >
                  <span className="min-w-0 font-bold text-loam-900 [overflow-wrap:anywhere]">{m.title ?? m.type}</span>
                  {m.title && <span className="text-loam-500">· {m.type}</span>}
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
          <p className="m-0 text-loam-700">Aucun outil n'est activé dans ce projet.</p>
        ) : (
          <ul data-testid="grille-outils" className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 lg:grid-cols-3">
            {outils.map((o) => (
              <CarteOutil key={o.id} outil={o} projetId={projet.id} premier={outils.find((x) => x.kind === o.kind)?.id === o.id} />
            ))}
          </ul>
        )}
      </section>

      <section aria-labelledby="t-personnes" className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <h2 id="t-personnes" className={intertitre}>
            Personnes du projet
          </h2>
          <span className={`${pastille} ${projet.access === "invite_only" ? "bg-humus-50 text-humus-700" : "bg-brand-50 text-brand-700"}`}>
            {projet.access === "invite_only" ? "Sur invitation" : "Tout le hub"}
          </span>
          <Link to={`/projets/${projet.id}/personnes`} className={`${lienSouligne} inline-flex min-h-11 items-center px-1 text-sm text-brand-700`}>
            Voir et gérer les personnes
          </Link>
        </div>
        {membres.length === 0 ? (
          <p className="m-0 text-loam-700">Personne n'est encore membre de ce projet.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-x-5 gap-y-3 p-0">
            {membres.map((m) => (
              <li key={m.id} className="flex min-w-0 items-center gap-2 text-sm text-loam-800">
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

type Cible = { to: string } | { href: string; externe: boolean };

// Où mène la carte : l'onglet React quand il existe (le premier outil de son
// type ; un second tableau de messages ou coffre s'y ouvre aussi), sinon la v1.
function cibleOutil(o: OutilAccueil, projetId: number, premier: boolean): Cible {
  const base = `/projets/${projetId}`;
  if (o.kind === "reporting") return { to: `${base}/reporting` };
  if (o.racine !== null) {
    if (o.kind === "message_board") return { to: premier ? `${base}/messages` : `${base}/messages?tableau=${o.racine}` };
    if (o.kind === "vault") return { to: premier ? `${base}/documents` : `${base}/documents/${o.racine}` };
    if (o.kind === "todoset" && premier) return { to: `${base}/taches` };
    if (o.kind === "card_table") return { to: `${base}/tableaux/${o.racine}` };
    if (o.kind === "inbox") return { to: `${base}/inboxes/${o.racine}` };
    if (o.kind === "retrospective") return { to: premier ? `${base}/retrospectives` : `${base}/retrospectives?board=${o.racine}` };
    return { href: ouvrirRecording(o.racine), externe: false };
  }
  if (o.url) return { href: o.url, externe: true };
  return { href: ouvrirProjet(projetId), externe: false };
}

const VIDES: Record<string, string> = {
  message_board: "Aucun message pour l'instant.",
  todoset: "Aucune liste en cours.",
  vault: "Aucun document pour l'instant.",
  card_table: "Aucune colonne pour l'instant.",
};

function CarteOutil({ outil, projetId, premier }: { outil: OutilAccueil; projetId: number; premier: boolean }) {
  const cible = cibleOutil(outil, projetId, premier);
  const vide = VIDES[outil.kind];
  return (
    <li className="relative flex min-w-0 flex-col gap-2 rounded-2xl border border-loam-900/10 bg-white px-5 py-4 shadow-sm">
      <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        {"to" in cible ? (
          <Link to={cible.to} className={lienEtire}>
            {outil.name}
          </Link>
        ) : (
          <a
            href={cible.href}
            className={lienEtire}
            {...(cible.externe ? { target: "_blank", rel: "noopener noreferrer" } : {})}
          >
            {outil.name}
            {cible.externe && (
              <>
                <span aria-hidden="true"> ↗</span>
                <span className="sr-only"> (s'ouvre dans un nouvel onglet)</span>
              </>
            )}
          </a>
        )}
      </h3>
      {outil.description && <p className="m-0 line-clamp-2 text-sm text-loam-600 [overflow-wrap:anywhere]">{outil.description}</p>}
      {outil.apercu.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-1 p-0">
          {outil.apercu.map((l) => (
            <li key={l.id} className="flex min-w-0 items-baseline gap-2 text-sm text-loam-700">
              <span className="min-w-0 flex-1 truncate">{l.title ?? "Sans titre"}</span>
              <Detail kind={outil.kind} ligne={l} />
            </li>
          ))}
        </ul>
      ) : (
        vide && <p className="m-0 text-sm text-loam-500">{vide}</p>
      )}
    </li>
  );
}

function Detail({ kind, ligne }: { kind: string; ligne: LigneApercu }) {
  let texte: string | null = null;
  if (kind === "message_board") texte = ligne.detail ?? null;
  else if (kind === "todoset" && ligne.total !== undefined) {
    const faites = ligne.faites ?? 0;
    texte = `${faites} faite${faites > 1 ? "s" : ""} sur ${ligne.total}`;
  } else if (kind === "card_table" && ligne.total !== undefined) texte = `${ligne.total} carte${ligne.total > 1 ? "s" : ""}`;
  return texte ? <span className="max-w-[45%] flex-none truncate text-xs text-loam-500">{texte}</span> : null;
}

// La barre d'onglets du projet, la même que sur Messages, Tâches, Documents et
// Activité : « Accueil du projet » est la page courante. « Activité » suit
// l'accueil : c'est la place de l'onglet « Activité » en v1 (le premier, la
// page du projet), que la v2 partage entre l'accueil et le fil.
function Onglets({ donnees }: { donnees: Donnees }) {
  const base = `/projets/${donnees.projet.id}`;
  const a = (kind: string) => donnees.outils.some((o) => o.kind === kind && o.racine !== null);
  const autre = `${onglet} border-transparent text-loam-600 hover:text-brand-800`;
  return (
    <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-1 border-b border-loam-900/10">
      <Link to={base} aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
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
