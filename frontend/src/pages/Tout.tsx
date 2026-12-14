import { useEffect, useRef, type ReactNode } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import {
  EVERYTHING_KEYS,
  useEverything,
  useEverythingScreen,
  type EverythingItem,
  type EverythingKey,
} from "../api/everything";
import { FUSEAU } from "../lib/dates";
import { Icon } from "../ui/Icon";
import { ListeCherchable } from "../ui/ListeCherchable";
import { carte, focus } from "./academy/CadreAcademy";
import { Introuvable } from "./Introuvable";
import { useFocusALArrivee } from "./projet/annonceDArrivee";
import { FournisseurVisionneuse } from "./messagerie/Pieces";
import { useAnnouncer } from "../lib/announce";
import type { Fichier } from "../api/messagerie";
import { LigneCommentaire } from "./ToutCommentaire";
import { LigneFichier } from "./ToutFichier";
import { Lien } from "./ToutLien";

// « Tout » (v2), d'après la v1 « La totale » (/everything, #772) : un lanceur à
// quatre cartes (messages, docs et fichiers, tâches, commentaires), et derrière
// chacune la liste de ce que je vois dans le hub courant, du plus récent au plus
// ancien, 50 au plus, filtrable par personne (liste cherchable, filtre dans
// l'adresse). Chaque ligne mène à l'élément lui-même : sa page React quand elle
// existe, la v1 sinon.

const titre = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none";
const ICONES: Record<EverythingKey, "messagerie" | "projets" | "taches" | "notes"> = {
  messages: "messagerie",
  files: "projets",
  tasks: "taches",
  comments: "notes",
};

export function Tout() {
  const requete = useEverything();
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? "tout" : null, h1);

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <h1 ref={h1} tabIndex={-1} className={titre}>
        Tout
      </h1>
      {requete.errorUpdateCount > 0 && !requete.data ? (
        <Echec quoi="le contenu du hub" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />
      ) : requete.isPending || !requete.data ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <nav aria-label="Tout le contenu du hub">
          <ul className="m-0 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2" data-testid="tout-lanceur">
            {requete.data.map((e) => (
              <li key={e.key} className="min-w-0">
                <Link
                  to={`/everything/${e.key}`}
                  className={`${carte} flex min-h-11 min-w-0 items-start gap-3 p-4 no-underline hover:bg-survol-liste ${focus}`}
                  data-testid={`tout-carte-${e.key}`}
                >
                  <span aria-hidden="true" className="flex h-11 w-11 flex-none items-center justify-center rounded-xl bg-tuile-lavande text-encre">
                    <Icon name={ICONES[e.key]} size={22} />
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

const estEcran = (cle: string | undefined): cle is EverythingKey => !!cle && (EVERYTHING_KEYS as string[]).includes(cle);

export function ToutEcran() {
  const { screen } = useParams();
  if (!estEcran(screen)) return <Introuvable />;
  return <Ecran cle={screen} />;
}

function Ecran({ cle }: { cle: EverythingKey }) {
  const [params, setParams] = useSearchParams();
  const personne = params.get("person") ?? "";
  const requete = useEverythingScreen(cle, personne);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? `tout-${cle}` : null, h1);
  const [annonce, annoncer] = useAnnouncer();
  const ecran = requete.data;
  const nomPersonne = ecran?.person_id ? ecran.people.find((p) => p.id === ecran.person_id)?.name : undefined;

  const choisir = (valeur: string) =>
    setParams(
      (p) => {
        const suivants = new URLSearchParams(p);
        if (valeur) suivants.set("person", valeur);
        else suivants.delete("person");
        return suivants;
      },
      { replace: true },
    );

  // Une personne inconnue ou d'un autre hub : le serveur l'ignore (person_id
  // nul), l'adresse l'oublie aussi, pour ne pas laisser un filtre fantôme.
  const ignoree = !!personne && !!ecran && !requete.isPlaceholderData && ecran.person_id === null;
  useEffect(() => {
    if (ignoree) choisir("");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ignoree]);

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5">
      <nav aria-label="Fil d'Ariane" className="text-sm">
        <Link to="/everything" className={`inline-flex min-h-11 min-w-11 items-center font-bold text-prune no-underline hover:underline ${focus}`}>
          Tout
        </Link>
      </nav>
      <div className="flex min-w-0 flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={titre}>
          {ecran?.title ?? "Tout"}
        </h1>
        {ecran && <p className="m-0 text-texte-discret">{ecran.subtitle}</p>}
      </div>

      {requete.errorUpdateCount > 0 && !ecran ? (
        <Echec quoi="cette liste" relire={() => requete.refetch()} enCours={requete.isFetching} essai={requete.errorUpdateCount} />
      ) : requete.isPending || !ecran ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : (
        <>
          <div className="flex min-w-0 max-w-sm flex-col gap-1">
            <ListeCherchable
              etiquette="Filtrer par personne"
              etiquetteVisible="text-sm font-bold text-encre"
              options={[{ valeur: "", libelle: "Tout le monde" }, ...ecran.people.map((p) => ({ valeur: String(p.id), libelle: p.name }))]}
              valeur={ecran.person_id ? String(ecran.person_id) : ""}
              onChoisir={choisir}
              testId="tout-personne"
            />
          </div>
          <p className="m-0 text-sm text-texte-discret" aria-live="polite" data-testid="tout-compte">
            {requete.isFetching && requete.isPlaceholderData ? "Chargement…" : compte(ecran.items.length, ecran.limit, nomPersonne)}
          </p>
          {ecran.items.length === 0 ? (
            <p className={`${carte} m-0 p-5 text-encre-douce`} data-testid="tout-vide">
              Rien à afficher pour l'instant.
            </p>
          ) : (
            <FournisseurVisionneuse fichiers={cle === "files" ? fichiersApercus(ecran.items) : []}>
              <ul className={`${carte} m-0 flex list-none flex-col p-1`} aria-label={ecran.title} data-testid="tout-liste">
                {ecran.items.map((item) =>
                  cle === "comments" && item.commentaire ? (
                    <LigneCommentaire
                      key={item.id}
                      item={item}
                      hubId={ecran.hub_id}
                      annoncer={annoncer}
                      apresCorbeille={() => {
                        annoncer("Commentaire mis à la corbeille.");
                        h1.current?.focus();
                      }}
                    />
                  ) : cle === "files" && item.fichier ? (
                    <LigneFichier key={item.id} item={item} />
                  ) : (
                    <Ligne key={item.id} item={item} />
                  ),
                )}
              </ul>
            </FournisseurVisionneuse>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}

// Les fichiers que la visionneuse sait ouvrir (images et PDF), dans l'ordre de la liste.
const fichiersApercus = (items: EverythingItem[]): Fichier[] =>
  items.flatMap((i) =>
    i.fichier?.apercu && i.fichier.url_apercu
      ? [{ id: i.id, nom: i.fichier.nom ?? i.title ?? "Fichier", type: i.fichier.type ?? "", taille: i.fichier.taille ?? 0, genre: i.fichier.apercu, url: i.fichier.url_apercu, telechargement: i.fichier.url_telechargement ?? i.fichier.url_apercu }]
      : [],
  );

// Le compte nomme la personne filtrée : changer de filtre change toujours le
// texte, si bien que la région polie le redit même quand le nombre est le même.
const compte = (n: number, limite: number, personne?: string) =>
  `${n >= limite ? `Les ${limite} plus récents` : `${n} élément${n > 1 ? "s" : ""}`} ${personne ? `de ${personne}` : "pour tout le monde"}`;

const date = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

function Ligne({ item }: { item: EverythingItem }) {
  const nom = item.title?.trim() || item.type_label;
  const fini = item.completed === true;
  return (
    <li className="min-w-0 border-b border-encre/5 last:border-0" data-testid="tout-ligne" data-type={item.type}>
      <Lien lien={item.lien} className={`flex min-h-11 min-w-0 gap-3 rounded-xl px-3 py-2 no-underline hover:bg-survol-liste ${focus}`}>
        {item.completed !== null && (
          <span
            className={`mt-0.5 flex h-5 w-5 flex-none items-center justify-center rounded border-2 ${fini ? "border-vert-action bg-vert-action text-white" : "border-filet-champ"}`}
            data-testid="tout-etat"
          >
            {fini && (
              <svg aria-hidden="true" className="h-3 w-3" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="3.5" strokeLinecap="round" strokeLinejoin="round">
                <path d="m5 13 4 4L19 7" />
              </svg>
            )}
            <span className="sr-only">{fini ? "Terminée" : "À faire"}</span>
          </span>
        )}
        <span className="flex min-w-0 flex-col gap-0.5">
          <span className={`font-bold [overflow-wrap:anywhere] ${fini ? "text-texte-discret line-through" : "text-encre"}`}>
            {nom}
          </span>
          {item.excerpt && <span className="text-sm text-encre-douce [overflow-wrap:anywhere]">{item.excerpt}</span>}
          <Details item={item} />
          <span className="text-sm text-texte-discret [overflow-wrap:anywhere]" data-testid="tout-provenance">
            {[item.title?.trim() ? item.type_label : null, item.project.name, item.holder, item.creator.name, date(item.created_at)].filter(Boolean).join(" · ")}
          </span>
        </span>
      </Lien>
    </li>
  );
}

const pastille = "inline-flex max-w-full items-center rounded-full px-2 py-0.5 text-xs font-semibold [overflow-wrap:anywhere]";
const echeance = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", timeZone: "UTC" }).format(new Date(`${iso}T00:00:00Z`));

// Ce que la ligne de l'outil montre, comme l'écran v1 : une tâche ses assignés,
// son échéance, ses commentaires et ses sous-tâches ; un message sa catégorie et
// ses commentaires.
function Details({ item }: { item: EverythingItem }) {
  const morceaux: ReactNode[] = [];
  if (item.category) morceaux.push(<span key="cat" className={`${pastille} bg-tuile-lavande text-prune`}>{item.category}</span>);
  const assignes = (item.assignees ?? []).map((a) => a.name).filter(Boolean);
  if (assignes.length > 0)
    morceaux.push(
      <span key="ass" className={`${pastille} bg-encre/5 text-encre-douce`} data-testid="tout-assignes">
        {assignes.length > 2 ? `${assignes.slice(0, 2).join(", ")} +${assignes.length - 2}` : assignes.join(", ")}
      </span>,
    );
  if (item.due_on)
    morceaux.push(
      <span key="due" className={`${pastille} bg-tuile-ble text-ton-attention`} data-testid="tout-echeance">
        Échéance : {echeance(item.due_on)}
      </span>,
    );
  if (item.subtasks && item.subtasks.total > 0)
    morceaux.push(
      <span key="st" className={`${pastille} bg-encre/5 text-encre-douce`} data-testid="tout-sous-taches">
        {item.subtasks.done}/{item.subtasks.total} sous-tâche{item.subtasks.total > 1 ? "s" : ""}
      </span>,
    );
  if (item.comments_count)
    morceaux.push(
      <span key="com" className={`${pastille} bg-encre/5 text-encre-douce`} data-testid="tout-commentaires">
        {item.comments_count} commentaire{item.comments_count > 1 ? "s" : ""}
      </span>,
    );
  if (morceaux.length === 0) return null;
  return <span className="flex min-w-0 flex-wrap gap-1.5">{morceaux}</span>;
}

// L'échec reste monté pendant le nouvel essai : on le choisit sur
// errorUpdateCount, qui survit au relancement (TanStack v5 remet le statut à
// « pending » quand une requête sans données repart). Le bouton garde le focus
// (aria-disabled plutôt que disabled) et dit qu'il travaille. Un nouvel échec
// redit l'alerte (son texte est remonté) et rend le focus au bouton. Seul le
// texte est l'alerte : le bouton n'y est pas lu deux fois.
function Echec({ quoi, relire, enCours, essai }: { quoi: string; relire: () => Promise<unknown>; enCours: boolean; essai: number }) {
  const bouton = useRef<HTMLButtonElement>(null);
  const relancer = () => {
    if (enCours) return;
    void relire().then(() => bouton.current?.focus());
  };
  return (
    <div className="flex flex-wrap items-center gap-3" data-testid="tout-echec">
      <p key={essai} role="alert" className="m-0">
        Impossible de charger {quoi}.
      </p>
      <button
        ref={bouton}
        type="button"
        onClick={relancer}
        aria-disabled={enCours}
        className={`inline-flex min-h-11 items-center rounded-full bg-encre px-4 font-bold text-white aria-disabled:opacity-60 ${focus}`}
      >
        {enCours ? "Nouvel essai…" : "Réessayer"}
      </button>
    </div>
  );
}
