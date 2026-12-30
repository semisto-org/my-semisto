import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useQueryClient } from "@tanstack/react-query";
import { hubMessagesKey, useMessagesDuCollectif } from "../../api/hubMessages";
import { useCategoriesDuTableau, useGesteCategorie, useMessagesDuProjet, type CategorieDuTableau } from "../../api/projectMessages";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton, boutonSecondaire, carte, champ, focus } from "./ecriture";

// « Modifier les catégories… » d'un tableau de messages (v1 message_categories#index) : le vocabulaire
// d'équipe du projet. Chaque catégorie se renomme (emoji et nom, les messages suivent) ou se supprime (ses
// messages sont détachés, pas supprimés) ; une nouvelle se range en fin de liste. Tout membre du projet
// écrit ; un projet lu sans écriture reste en lecture. Les catégories des PROCHAINS projets se règlent
// dans les Réglages du hub (autre écran).

const messageDeRefus = (x: unknown) => {
  if (x instanceof ApiError && x.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
  if (x instanceof ApiError && x.code === "category_reserved") return "La catégorie « Nouvelles du mois » est réservée aux admins du hub.";
  if (x instanceof ApiError && x.code === "validation_failed") {
    const d = (x.details as { error?: { details?: string[] } }).error?.details;
    if (d && d.length > 0) return d.join(" ");
  }
  return "Ça n'a pas pu être enregistré. Réessaie.";
};

export function CategoriesDeMessages() {
  const { id } = useParams();
  return id ? <CategoriesDuProjet id={id} /> : <CategoriesDuCollectif />;
}

// La section « Discussions » du collectif : ses catégories (celles du hub + « Veille ») ne se gèrent que
// par les admins du hub ; les autres membres actifs les lisent.
function CategoriesDuCollectif() {
  const messages = useMessagesDuCollectif();
  const donnees = messages.data;
  const tableau = donnees?.tableau ?? null;
  const hubId = donnees?.projet.hub_id ?? null;
  const requete = useCategoriesDuTableau(tableau?.id ?? null, hubId);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const qc = useQueryClient();
  const refuse = messages.error instanceof ApiError && [403, 404].includes(messages.error.status);
  const pret = Boolean(requete.data) || messages.isError;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    titre.current?.focus();
  }, [pret]);
  const ecrire = donnees?.admin === true;
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to="/messages" className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Discussions
        </Link>
      </nav>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">
        Modifier les catégories
      </h1>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {refuse ? (
        <p className="m-0 text-encre-douce">La section Discussions est ouverte aux membres actifs du collectif.</p>
      ) : messages.isPending || (tableau && requete.isPending) ? (
        <p role="status" className="text-texte-discret">
          Chargement des catégories…
        </p>
      ) : messages.isError || requete.isError || !donnees || !tableau || !requete.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les catégories.</p>
          <button type="button" onClick={() => void Promise.all([messages.refetch(), requete.refetch()])} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Liste
          categories={requete.data}
          tableauId={tableau.id}
          hubId={donnees.projet.hub_id}
          projetId={0}
          ecrire={ecrire}
          annoncer={annoncer}
          intitule="Catégories des messages du collectif"
          lecture="Seuls les admins du hub modifient les catégories de la section Discussions."
          apres={() => void qc.invalidateQueries({ queryKey: hubMessagesKey })}
        />
      )}
    </div>
  );
}

function CategoriesDuProjet({ id }: { id: string }) {
  const [params] = useSearchParams();
  const tableauDemande = params.get("tableau");
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const messages = useMessagesDuProjet(projetId, tableauDemande);
  const donnees = messages.data;
  const tableau = donnees?.tableau ?? null;
  const hubId = donnees?.projet.hub_id ?? null;
  const requete = useCategoriesDuTableau(tableau?.id ?? null, hubId);
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const introuvable = !valide || (messages.error instanceof ApiError && [403, 404].includes(messages.error.status));
  const pret = Boolean(requete.data) || introuvable || messages.isError;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    titre.current?.focus();
  }, [pret]);

  const retour = `/projects/${id}/messages${tableauDemande ? `?tableau=${encodeURIComponent(tableauDemande)}` : ""}`;
  const ecrire = donnees?.projet.writable === true;

  return (
    <div className="flex max-w-[760px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valide ? retour : "/projects"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {tableau?.title ?? "Messages"}
        </Link>
        {donnees && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Modifier les catégories
      </h1>
      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className="font-bold text-prune underline">
            Voir les projets
          </Link>
        </p>
      ) : messages.isPending || (tableau && requete.isPending) ? (
        <p role="status" className="text-texte-discret">
          Chargement des catégories…
        </p>
      ) : messages.isError || requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les catégories.</p>
          <button type="button" onClick={() => void Promise.all([messages.refetch(), requete.refetch()])} className={`${bouton} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : !tableau || !requete.data ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas de tableau de messages.</p>
      ) : (
        <Liste categories={requete.data} tableauId={tableau.id} hubId={donnees.projet.hub_id} projetId={projetId} ecrire={ecrire} annoncer={annoncer} />
      )}
    </div>
  );
}

function Liste({
  categories,
  tableauId,
  hubId,
  projetId,
  ecrire,
  annoncer,
  intitule = "Catégories du projet",
  lecture = "Tu lis ce projet sans pouvoir y écrire : les catégories ne se modifient pas.",
  apres,
}: {
  categories: CategorieDuTableau[];
  tableauId: number;
  hubId: number;
  projetId: number;
  ecrire: boolean;
  annoncer: (t: string) => void;
  intitule?: string;
  lecture?: string;
  apres?: () => void;
}) {
  const geste = useGesteCategorie(projetId, apres);
  const [refus, setRefus] = useState<{ cible: string; texte: string } | null>(null);
  const [aSupprimer, setASupprimer] = useState<number | null>(null);
  const [aFocaliser, setAFocaliser] = useState<string | null>(null);
  useEffect(() => {
    if (!aFocaliser) return;
    document.getElementById(aFocaliser)?.focus();
    setAFocaliser(null);
  }, [aFocaliser, categories]);

  const echec = (cible: string, x: unknown) => {
    const texte = messageDeRefus(x);
    setRefus({ cible, texte });
    annoncer(texte);
    setAFocaliser(cible);
  };

  return (
    <section aria-labelledby="categories-liste" className={`${carte} flex flex-col gap-4`}>
      <h2 id="categories-liste" className="m-0 text-lg font-bold text-encre">
        {intitule}
      </h2>
      {!ecrire && <p className="m-0 text-sm text-encre-douce">{lecture}</p>}
      {categories.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucune catégorie pour l'instant.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-3 p-0" data-testid="category-list">
          {categories.map((c) => (
            <Ligne
              key={c.id}
              c={c}
              ecrire={ecrire}
              envoi={geste.isPending}
              refus={refus?.cible === `categorie-${c.id}-nom` ? refus.texte : null}
              refusSuppression={refus?.cible === `categorie-${c.id}-supprimer` ? refus.texte : null}
              confirme={aSupprimer === c.id}
              demanderSuppression={() => setASupprimer(c.id)}
              annulerSuppression={() => {
                setASupprimer(null);
                setAFocaliser(`categorie-${c.id}-supprimer`);
              }}
              renommer={(name, emoji) => {
                setRefus(null);
                geste.mutate(
                  { geste: "renommer", tableauId, hubId, id: c.id, name, emoji },
                  { onSuccess: () => annoncer(`Catégorie « ${name} » enregistrée.`), onError: (x) => echec(`categorie-${c.id}-nom`, x) },
                );
              }}
              supprimer={() => {
                setRefus(null);
                const i = categories.findIndex((x) => x.id === c.id);
                const voisine = categories[i + 1] ?? categories[i - 1];
                geste.mutate(
                  { geste: "supprimer", tableauId, hubId, id: c.id },
                  {
                    onSuccess: () => {
                      setASupprimer(null);
                      annoncer(`Catégorie « ${c.name} » supprimée. Ses messages n'ont plus de catégorie.`);
                      setAFocaliser(voisine ? `categorie-${voisine.id}-nom` : "nouvelle-categorie-nom");
                    },
                    onError: (x) => echec(`categorie-${c.id}-supprimer`, x),
                  },
                );
              }}
            />
          ))}
        </ul>
      )}
      {ecrire && (
        <Ajout
          envoi={geste.isPending}
          refus={refus?.cible === "nouvelle-categorie-nom" ? refus.texte : null}
          ajouter={(name, emoji, remettre) => {
            setRefus(null);
            geste.mutate(
              { geste: "ajouter", tableauId, hubId, name, emoji },
              {
                onSuccess: () => {
                  remettre();
                  annoncer(`Catégorie « ${name} » ajoutée.`);
                  setAFocaliser("nouvelle-categorie-nom");
                },
                onError: (x) => echec("nouvelle-categorie-nom", x),
              },
            );
          }}
        />
      )}
    </section>
  );
}

function Ligne({
  c,
  ecrire,
  envoi,
  refus,
  refusSuppression,
  confirme,
  demanderSuppression,
  annulerSuppression,
  renommer,
  supprimer,
}: {
  c: CategorieDuTableau;
  ecrire: boolean;
  envoi: boolean;
  refus: string | null;
  refusSuppression: string | null;
  confirme: boolean;
  demanderSuppression: () => void;
  annulerSuppression: () => void;
  renommer: (name: string, emoji: string) => void;
  supprimer: () => void;
}) {
  const [emoji, setEmoji] = useState(c.emoji ?? "");
  const [name, setName] = useState(c.name);
  // La liste relue (après un enregistrement) remplace la saisie.
  useEffect(() => {
    setEmoji(c.emoji ?? "");
    setName(c.name);
  }, [c.emoji, c.name]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi || !ecrire) return;
    renommer(name.trim(), emoji.trim());
  };
  const idErreur = `categorie-${c.id}-erreur`;
  const idErreurSuppression = `categorie-${c.id}-supprimer-erreur`;
  return (
    <li data-testid="category-row" className="flex flex-col gap-2">
      <form onSubmit={envoyer} noValidate className="flex flex-wrap items-center gap-2">
        <label htmlFor={`categorie-${c.id}-emoji`} className="sr-only">
          {`Emoji de la catégorie ${c.name}`}
        </label>
        <input id={`categorie-${c.id}-emoji`} value={emoji} readOnly={!ecrire} onChange={(e) => setEmoji(e.target.value)} className={`${champ} !w-16 flex-none text-center`} />
        <label htmlFor={`categorie-${c.id}-nom`} className="sr-only">
          {`Nom de la catégorie ${c.name}`}
        </label>
        <input
          id={`categorie-${c.id}-nom`}
          value={name}
          readOnly={!ecrire}
          onChange={(e) => setName(e.target.value)}
          aria-invalid={refus ? true : undefined}
          aria-describedby={refus ? idErreur : undefined}
          className={`${champ} flex-1 basis-40`}
        />
        {ecrire && (
          <>
            <button type="submit" aria-disabled={envoi || undefined} className={`${boutonSecondaire}`}>
              Renommer
            </button>
            <button
              id={`categorie-${c.id}-supprimer`}
              type="button"
              aria-label={`Supprimer la catégorie ${c.name}`}
              aria-expanded={confirme}
              aria-describedby={refusSuppression ? idErreurSuppression : undefined}
              onClick={demanderSuppression}
              className={`${bouton} text-alerte hover:bg-tuile-rose hover:text-ton-erreur`}
            >
              Supprimer
            </button>
          </>
        )}
      </form>
      {refus && (
        <p id={idErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refus}
        </p>
      )}
      {refusSuppression && (
        <p id={idErreurSuppression} role="alert" className="m-0 text-sm font-bold text-alerte">
          {refusSuppression}
        </p>
      )}
      {confirme && (
        <ConfirmationEnLigne
          texte={`Supprimer la catégorie « ${c.name} » ? Ses messages restent, sans catégorie.`}
          libelle={`Supprimer « ${c.name} »`}
          danger
          envoi={envoi}
          onConfirmer={supprimer}
          onAnnuler={annulerSuppression}
        />
      )}
    </li>
  );
}

function Ajout({ envoi, refus, ajouter }: { envoi: boolean; refus: string | null; ajouter: (name: string, emoji: string, remettre: () => void) => void }) {
  const [emoji, setEmoji] = useState("");
  const [name, setName] = useState("");
  const [vide, setVide] = useState(false);
  const idErreur = "nouvelle-categorie-erreur";
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (!name.trim()) {
      setVide(true);
      document.getElementById("nouvelle-categorie-nom")?.focus();
      return;
    }
    setVide(false);
    ajouter(name.trim(), emoji.trim(), () => {
      setEmoji("");
      setName("");
    });
  };
  const message = vide ? "Écris le nom de la catégorie." : refus;
  return (
    <form onSubmit={envoyer} noValidate aria-label="Ajouter une catégorie" className="flex flex-col gap-2 border-t border-encre/10 pt-4">
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor="nouvelle-categorie-emoji" className="sr-only">
          Emoji de la nouvelle catégorie
        </label>
        <input id="nouvelle-categorie-emoji" value={emoji} placeholder="📢" onChange={(e) => setEmoji(e.target.value)} className={`${champ} !w-16 flex-none text-center`} />
        <label htmlFor="nouvelle-categorie-nom" className="sr-only">
          Nom de la nouvelle catégorie
        </label>
        <input
          id="nouvelle-categorie-nom"
          value={name}
          placeholder="Nom de la catégorie"
          onChange={(e) => setName(e.target.value)}
          aria-invalid={message ? true : undefined}
          aria-describedby={message ? idErreur : undefined}
          className={`${champ} flex-1 basis-40`}
        />
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          Ajouter
        </button>
      </div>
      {message && (
        <p id={idErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {message}
        </p>
      )}
    </form>
  );
}
