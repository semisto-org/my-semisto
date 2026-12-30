import { useCallback, useEffect, useId, useMemo, useRef, useState, type FormEvent } from "react";
import { GestesDeLElement, copierTexte } from "./GestesDeLElement";
import { useDefilerVersLeHash } from "../../lib/defilerVersLeHash";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier } from "../../api/envoiDirect";
import { projectTodosetKey, type TachesDuProjet } from "../../api/projectTodoset";
import { useArchiveTodolist, useMettreLaListeALaCorbeille, useProjectTodolist, useUpdateTodolist, type ProjectTodolist } from "../../api/projectTodolist";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { Corps, boutonSecondaire, champ, etiquette } from "./ecriture";
import { Commentaires, corpsRiche, type Annoncer, type Cible } from "./FilDuRecording";
import { OutilTaches, TitreEnEdition } from "./Taches";
import { MenuContextuel, itemMenuContextuel } from "./MenuContextuel";
import { useGesteDuRecording, useGestesDuRecording } from "../../api/gestesDuRecording";
import { Icon } from "../../ui/Icon";
import { DEPUIS_ACADEMY, TACHES_ACADEMY, useDepuisAcademy } from "./depuisAcademy";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useMigrerVersLesTaches } from "../../api/hubTasks";
import { ecranDesTaches, estCollectif, pagesDuSeau, seauDeLaRoute } from "./seauDesTaches";
import { AjouterGroupe } from "./OrganisationTaches";
import { TransformerEnGroupe } from "./TachesGroupes";

// La page d'une liste de tâches (v1 todolists/show) : son nom (modifiable avec
// sa description), la fraction accomplie, la description, les abonnés et les
// abonnés, les tâches avec leurs gestes (cocher, ajouter), les groupes, les
// accomplies visibles, archiver, puis le fil de commentaires.

const bouton = "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune";
const READ_ONLY = "Tu lis ce projet sans pouvoir y écrire.";

// `enModale` : ouverte dans la modale de la section « Tâches » du collectif (TachesCartes.tsx), qui porte
// elle-même le retour et la fermeture : le fil d'Ariane s'efface.
export function TodolistPage({ enModale = false }: { enModale?: boolean } = {}) {
  const { id: idDeRoute, todolistId = "" } = useParams();
  // Sans `id` dans la route (/tasks/todolists/:id) : la section « Tâches » du collectif.
  const id = seauDeLaRoute(idDeRoute);
  // Ouverte depuis Academy › Tâches : le fil et les retours y reviennent.
  const depuisAcademy = useDepuisAcademy();
  const retour = depuisAcademy ? TACHES_ACADEMY : ecranDesTaches(id);
  const valide = (estCollectif(id) || /^[1-9]\d*$/.test(id)) && /^[1-9]\d*$/.test(todolistId);
  const requete = useProjectTodolist(valide ? id : "", valide ? todolistId : "");
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  const [texte, setTexte] = useState("");

  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Arriver sur la page pose le focus sur son titre dès qu'il est là, une fois.
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const focusPose = useRef(false);
  useEffect(() => {
    if (!pret || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [pret]);
  // `#gestes-de-l-element` (« Déplacer ou copier » de l'onglet Tâches) : la liste
  // se charge après coup, on défile jusqu'aux gestes une fois affichée.
  useDefilerVersLeHash(pret);

  return (
    <div className={`flex flex-col gap-5 pb-10 ${enModale ? "" : "max-w-[860px]"}`}>
      {!enModale && (
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valide || depuisAcademy ? retour : "/projects"}
          className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">←</span>
          {depuisAcademy ? "Academy › Tâches" : donnees ? donnees.todoset.title : "Tâches"}
        </Link>
        {donnees && !estCollectif(id) && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>
      )}

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Liste introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Cette liste est introuvable, ou tu n'y as pas accès.{" "}
            <Link
              to={valide || depuisAcademy ? retour : "/projects"}
              className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {depuisAcademy ? "Voir les tâches d'Academy" : valide ? (estCollectif(id) ? "Voir les tâches" : "Voir les tâches du projet") : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Page donnees={donnees} projetId={id} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} depuisAcademy={depuisAcademy} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Liste de tâches
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la liste.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-vert-action text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la liste…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
  depuisAcademy: boolean;
};

function Page({ donnees, projetId, titre, annoncer, texte, setTexte, depuisAcademy }: PropsPage) {
  const { liste, projet, fraction } = donnees;
  const [edition, setEdition] = useState(false);
  const [renommage, setRenommage] = useState(false);
  const [suppression, setSuppression] = useState(false);
  const [groupeOuvert, setGroupeOuvert] = useState(false);
  const [transformation, setTransformation] = useState(false);
  const navigate = useNavigate();
  const autresListes = donnees.todoset.autres_listes ?? [];
  const organiser = projet.writable && liste.status === "active";
  const renommer = useUpdateTodolist(projetId, liste.id);
  // « Historique des modifications » du menu ··· : ouvre le panneau des gestes, plus bas.
  const [historique, setHistorique] = useState(0);
  // « Modifier la liste » vit dans le menu ··· : le focus y revient après l'édition.
  const modifier = useRef<HTMLButtonElement>(null);
  // Le focus revient à « Modifier la liste » APRÈS le rendu qui le fait réapparaître.
  const [retourAuBouton, setRetourAuBouton] = useState(0);
  useEffect(() => {
    if (retourAuBouton > 0) modifier.current?.focus();
  }, [retourAuBouton]);

  const cible: Cible = {
    ...donnees,
    genre: "liste",
    recordingId: liste.id,
    cles: [projectTodosetKey(projetId)],
  };
  // L'outil Tâches, réduit à cette liste : mêmes lignes, mêmes gestes que l'onglet.
  const outil: TachesDuProjet = useMemo(
    () => ({
      date: donnees.date,
      projet: { ...projet, outils: {} },
      todoset: { ...donnees.todoset, listes_terminees_affichees: true, libres: { list_id: null, taches: [], terminees: [] }, listes: [liste] },
    }),
    [donnees, projet, liste],
  );
  const archivee = liste.status === "archived";

  return (
    <>
      <article className="carte-page rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {archivee && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivée</span>}
        {edition ? (
          <>
            <h1 ref={titre} tabIndex={-1} className="sr-only">
              {liste.title}
            </h1>
            <Edition
              donnees={donnees}
              projetId={projetId}
              annoncer={annoncer}
              fermer={() => {
                setEdition(false);
                setRetourAuBouton((n) => n + 1);
              }}
            />
          </>
        ) : (
          <>
            <div className="mt-2 flex items-start gap-2">
              {renommage ? (
                <>
                  <h1 ref={titre} tabIndex={-1} className="sr-only">
                    {liste.title}
                  </h1>
                  <TitreEnEdition
                    valeur={liste.title}
                    libelle="Nom de la liste"
                    className="text-[clamp(1.5rem,4.5vw,2rem)] font-black"
                    onFermer={() => {
                      setRenommage(false);
                      window.setTimeout(() => titre.current?.focus());
                    }}
                    enregistrer={(title, fin) =>
                      renommer.mutate(
                        { hubId: projet.hub_id, title },
                        { onSuccess: () => annoncer(`Liste renommée « ${title} ».`), onError: () => annoncer("La liste n'a pas pu être renommée."), onSettled: fin },
                      )
                    }
                  />
                </>
              ) : (
                <h1
                  ref={titre}
                  tabIndex={-1}
                  title={donnees.edit ? "Double clic pour renommer" : undefined}
                  onDoubleClick={donnees.edit ? () => setRenommage(true) : undefined}
                  className="m-0 min-w-0 flex-1 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
                >
                  {liste.title}
                </h1>
              )}
              <div className="ml-auto flex flex-none items-center gap-1">
                <button
                  type="button"
                  aria-label="Copier le lien"
                  title="Copier le lien"
                  onClick={() => copierTexte(window.location.href, annoncer)}
                  className="inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  <Icon name="lien" size={20} />
                </button>
                <BoutonSignet recordingId={liste.id} hubId={projet.hub_id} annoncer={annoncer} />
                {projet.writable && (
                  <MenuDeLaListe
                    donnees={donnees}
                    projetId={projetId}
                    titre={titre}
                    annoncer={annoncer}
                    declencheur={modifier}
                    onModifier={() => setEdition(true)}
                    onSupprimer={() => setSuppression(true)}
                    onHistorique={() => setHistorique((n) => n + 1)}
                    onAjouterGroupe={organiser ? () => setGroupeOuvert(true) : undefined}
                    onTransformer={organiser && autresListes.length > 0 ? () => setTransformation(true) : undefined}
                  />
                )}
              </div>
            </div>
            <Fraction done={fraction.done} total={fraction.total} />
            {liste.description_html && <div className={`${corpsRiche} mt-3`} dangerouslySetInnerHTML={{ __html: liste.description_html }} />}
            {organiser && (
              <AjouterGroupe
                listeId={liste.id}
                listeTitre={liste.title}
                hubId={projet.hub_id}
                projetId={projetId}
                annoncer={annoncer}
                ouvert={groupeOuvert}
                onOuvertChange={setGroupeOuvert}
                sansBouton
                focusRetour={modifier}
              />
            )}
            {organiser && transformation && (
              <TransformerEnGroupe
                liste={liste}
                autres={autresListes}
                avecDescription={!!liste.description_html}
                hubId={projet.hub_id}
                projetId={projetId}
                annoncer={annoncer}
                onFermer={() => {
                  setTransformation(false);
                  window.setTimeout(() => modifier.current?.focus());
                }}
                onFait={(cible) => {
                  const nom = autresListes.find((l) => l.id === cible)?.title ?? "";
                  navigate(`${pagesDuSeau(projetId)}/todolists/${cible}${depuisAcademy ? DEPUIS_ACADEMY : ""}`, {
                    state: { annonce: `« ${liste.title} » est maintenant un groupe de la liste « ${nom} ».` },
                  });
                }}
              />
            )}
            {suppression && (
              <SupprimerLaListe
                donnees={donnees}
                projetId={projetId}
                titre={titre}
                annoncer={annoncer}
                depuisAcademy={depuisAcademy}
                onFermer={() => {
                  setSuppression(false);
                  window.setTimeout(() => modifier.current?.focus());
                }}
              />
            )}
          </>
        )}
      </article>

      <section aria-label="Tâches de la liste" className="carte-page rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm sm:px-6">
        <OutilTaches donnees={outil} projetId={projetId} titre={titre} pageTache pageListe depuisAcademy={depuisAcademy} />
      </section>

      {projet.writable && <Gestes donnees={donnees} projetId={projetId} titre={titre} annoncer={annoncer} depuisAcademy={depuisAcademy} />}

      <GestesDeLElement
        recordingId={liste.id}
        hubId={projet.hub_id}
        annoncer={annoncer}
        nom="cette liste"
        sansSignet
        sansCopieDuLien
        historique={projet.writable ? { demande: historique, retour: modifier } : undefined}
      />

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} suivreAuTitre />
    </>
  );
}

// « 2/4 accomplies » et son camembert, comme la v1.
function Fraction({ done, total }: { done: number; total: number }) {
  const angle = total > 0 ? Math.round((done * 360) / total) : 0;
  return (
    <p className="m-0 mt-3 flex items-center gap-2 text-sm text-texte-discret">
      <span
        aria-hidden="true"
        className="relative h-5 w-5 flex-none rounded-full"
        style={{ background: `conic-gradient(var(--color-vert-action) ${angle}deg, var(--color-piste-switch) 0deg)` }}
      >
        <span className="absolute inset-[3px] rounded-full bg-white" />
      </span>
      {total === 0 ? "Aucune tâche pour l'instant" : `${done}/${total} accomplie${done > 1 ? "s" : ""}`}
    </p>
  );
}

// Renommer la liste et changer sa description (v1 : `rename`, depuis sa page).
function Edition({ donnees, projetId, annoncer, fermer }: { donnees: ProjectTodolist; projetId: string; annoncer: Annoncer; fermer: () => void }) {
  const { liste, edit, projet } = donnees;
  const enregistrer = useUpdateTodolist(projetId, liste.id);
  const ids = useId();
  const [nom, setNom] = useState(liste.title);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  // Un fichier encore en route : le message se rattache à l'éditeur, pas au nom.
  const [erreurEditeur, setErreurEditeur] = useState<string | null>(null);
  const [nErreurEditeur, setNErreurEditeur] = useState(0);
  const champNom = useRef<HTMLInputElement>(null);
  const editeur = useRef<EditeurHandle>(null);
  const editable = Boolean(edit?.description_editable);

  useEffect(() => {
    champNom.current?.focus();
  }, []);

  const echouer = (texteErreur: string) => {
    setErreur(texteErreur);
    setNErreur((n) => n + 1);
    champNom.current?.focus();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    const titre = nom.trim();
    setErreurEditeur(null);
    if (!titre) return echouer("Donne un nom à la liste.");
    if (editable && editeur.current?.enCours()) {
      setErreurEditeur("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      setNErreurEditeur((n) => n + 1);
      editeur.current.focus();
      return;
    }
    enregistrer.mutate(
      { hubId: projet.hub_id, title: titre, description: editable ? (editeur.current?.html() ?? "") : undefined },
      {
        onSuccess: () => {
          annoncer("Liste mise à jour.");
          fermer();
        },
        onError: (err) => echouer(err instanceof ApiError && err.code === "read_only_project" ? READ_ONLY : "La liste n'a pas pu être enregistrée. Réessaie."),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          fermer();
        }
      }}
      aria-label="Modifier la liste"
      className="mt-2 flex flex-col gap-4"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={etiquette}>
          Nom de la liste
        </label>
        <input
          ref={champNom}
          id={`${ids}-nom`}
          type="text"
          value={nom}
          autoComplete="off"
          maxLength={500}
          readOnly={enregistrer.isPending}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur` : undefined}
          onChange={(e) => setNom(e.target.value)}
          className={`${champ} font-bold`}
        />
        {erreur && (
          <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {erreur}
          </p>
        )}
      </div>
      {editable ? (
        <Corps
          ids={ids}
          editeur={editeur}
          initial={edit?.description_source_html ?? ""}
          libelle="Description (facultative)"
          erreur={erreurEditeur ?? undefined}
          cle={nErreurEditeur}
          televerser={(f) => envoyerFichier(f, { hubId: projet.hub_id })}
        />
      ) : (
        <p className="m-0 text-sm text-encre-douce">
          La description porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elle reste telle quelle.
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="submit"
          aria-disabled={enregistrer.isPending || undefined}
          className={`${bouton} bg-vert-action text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={fermer} className={boutonSecondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le signet de la liste : une icône à côté de son titre (posé ou retiré, même route que « Signets »).
function BoutonSignet({ recordingId, hubId, annoncer }: { recordingId: number; hubId: number; annoncer: Annoncer }) {
  const gestes = useGestesDuRecording(recordingId, hubId).data;
  const geste = useGesteDuRecording(recordingId);
  if (!gestes || typeof gestes.writable !== "boolean") return null;
  const pose = gestes.bookmarked ?? false;
  return (
    <button
      type="button"
      aria-pressed={pose}
      aria-label="Signet"
      title={pose ? "Retirer le signet" : "Mettre un signet"}
      aria-disabled={geste.isPending || undefined}
      onClick={() => {
        if (geste.isPending) return;
        geste.mutate(
          { hubId, chemin: "bookmark", method: pose ? "DELETE" : "POST" },
          { onSuccess: () => annoncer(pose ? "Signet retiré." : "Signet posé."), onError: () => annoncer("Le signet n'a pas pu être enregistré.") },
        );
      }}
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 ${pose ? "text-prune [&_path]:fill-current" : "text-texte-discret hover:text-encre"}`}
    >
      <Icon name="signets" size={20} />
    </button>
  );
}

// Le menu ··· de la liste, à droite de son titre : modifier, archiver, supprimer (une liste vide seulement).
function MenuDeLaListe({
  donnees,
  projetId,
  titre,
  annoncer,
  declencheur,
  onModifier,
  onSupprimer,
  onHistorique,
  onAjouterGroupe,
  onTransformer,
}: {
  donnees: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  declencheur: React.RefObject<HTMLButtonElement | null>;
  onModifier: () => void;
  onSupprimer: () => void;
  onHistorique: () => void;
  onAjouterGroupe?: () => void;
  onTransformer?: () => void;
}) {
  const { liste, projet, fraction } = donnees;
  const [ouvert, setOuvert] = useState(false);
  const idMenu = useId();
  const archiver = useArchiveTodolist(projetId, liste.id);
  const archivee = liste.status === "archived";
  const vide = fraction.total === 0;
  const fermer = (rendre: boolean) => {
    setOuvert(false);
    if (rendre) window.setTimeout(() => declencheur.current?.focus());
  };
  const libelle = `Actions de la liste ${liste.title}`;
  return (
    <div className="relative">
      <button
        ref={declencheur}
        type="button"
        aria-haspopup="menu"
        aria-expanded={ouvert}
        aria-controls={ouvert ? idMenu : undefined}
        aria-label={libelle}
        title={libelle}
        onClick={() => setOuvert((o) => !o)}
        className="inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true">···</span>
      </button>
      <MenuContextuel id={idMenu} ouvert={ouvert} libelle={libelle} declencheurRef={declencheur} onFermer={fermer}>
        {donnees.edit && (
          <button
            type="button"
            role="menuitem"
            className={itemMenuContextuel}
            onClick={() => {
              fermer(false);
              onModifier();
            }}
          >
            Modifier la liste
          </button>
        )}
        {onAjouterGroupe && (
          <button
            type="button"
            role="menuitem"
            className={itemMenuContextuel}
            onClick={() => {
              fermer(false);
              onAjouterGroupe();
            }}
          >
            Ajouter un groupe
          </button>
        )}
        {onTransformer && (
          <button
            type="button"
            role="menuitem"
            className={itemMenuContextuel}
            onClick={() => {
              fermer(false);
              onTransformer();
            }}
          >
            Transformer en groupe d'une autre liste
          </button>
        )}
        <button
          type="button"
          role="menuitem"
          aria-disabled={archiver.isPending || undefined}
          className={itemMenuContextuel}
          onClick={() => {
            if (archiver.isPending) return;
            fermer(true);
            archiver.mutate(
              { hubId: projet.hub_id, archiver: !archivee },
              {
                onSuccess: () => annoncer(archivee ? "Liste restaurée." : "Liste archivée."),
                onError: (e) => {
                  annoncer(
                    e instanceof ApiError && e.code === "read_only_project"
                      ? READ_ONLY
                      : archivee
                        ? "La liste n'a pas pu être restaurée."
                        : "La liste n'a pas pu être archivée.",
                  );
                  window.setTimeout(() => titre.current?.focus());
                },
              },
            );
          }}
        >
          {archivee ? "Restaurer" : "Archiver"}
        </button>
        <button
          type="button"
          role="menuitem"
          className={itemMenuContextuel}
          onClick={() => {
            fermer(false);
            onHistorique();
          }}
        >
          Historique des modifications
        </button>
        <button
          type="button"
          role="menuitem"
          aria-disabled={!vide || undefined}
          aria-describedby={vide ? undefined : `${idMenu}-vide`}
          title={vide ? undefined : "Une liste se supprime quand elle n'a plus aucune tâche."}
          className={itemMenuContextuel.replace("text-encre", "text-alerte")}
          onClick={() => {
            if (!vide) return;
            fermer(false);
            onSupprimer();
          }}
        >
          Supprimer
        </button>
        {!vide && (
          <p id={`${idMenu}-vide`} className="m-0 px-3 pb-2 text-xs text-texte-discret">
            Possible quand la liste n'a plus aucune tâche.
          </p>
        )}
      </MenuContextuel>
    </div>
  );
}

// « Supprimer » une liste vide : elle part à la corbeille, après confirmation.
function SupprimerLaListe({
  donnees,
  projetId,
  titre,
  annoncer,
  depuisAcademy,
  onFermer,
}: {
  donnees: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  depuisAcademy: boolean;
  onFermer: () => void;
}) {
  const { liste, projet } = donnees;
  const navigate = useNavigate();
  const corbeille = useMettreLaListeALaCorbeille(projetId, liste.id);
  const [erreur, setErreur] = useState<string | null>(null);
  return (
    <div className="mt-4 flex flex-col gap-2">
      <ConfirmationEnLigne
        texte={`Supprimer la liste « ${liste.title} » ?`}
        libelle="Supprimer"
        nommeeParLaQuestion
        danger
        envoi={corbeille.isPending}
        onConfirmer={() => {
          if (corbeille.isPending) return;
          corbeille.mutate(projet.hub_id, {
            onSuccess: () => navigate(depuisAcademy ? TACHES_ACADEMY : ecranDesTaches(projetId), { state: { annonce: `Liste « ${liste.title} » supprimée.` } }),
            onError: (e) => {
              if (e instanceof ApiError && e.code === "read_only_project") {
                annoncer(READ_ONLY);
                window.setTimeout(() => titre.current?.focus());
                return;
              }
              setErreur("La liste n'a pas pu être supprimée.");
            },
          });
        }}
        onAnnuler={onFermer}
      />
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

// « Déplacer vers Tâches » : la liste d'un projet rejoint la section du collectif (hors projet).
function Gestes({
  donnees,
  projetId,
  depuisAcademy,
}: {
  donnees: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  depuisAcademy: boolean;
}) {
  const { liste, projet } = donnees;
  const navigate = useNavigate();
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const migrable = !estCollectif(projetId) && !depuisAcademy;
  const migrer = useMigrerVersLesTaches(projetId);
  const [confirmerMigration, setConfirmerMigration] = useState(false);
  const declencheurMigration = useRef<HTMLButtonElement>(null);
  if (!migrable) return null;

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur la liste" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button
            id="deplacer-vers-taches"
            ref={declencheurMigration}
            type="button"
            aria-expanded={confirmerMigration}
            onClick={() => setConfirmerMigration(true)}
            className={boutonSecondaire}
          >
            Déplacer vers Tâches
          </button>
        </li>
      </ul>
      {confirmerMigration && (
        <ConfirmationEnLigne
          texte="Déplacer cette liste dans Tâches ? Elle quitte le projet avec ses groupes, ses tâches et ses commentaires, et tous les membres actifs du collectif la verront."
          libelle="Déplacer vers Tâches"
          nommeeParLaQuestion
          envoi={migrer.isPending}
          onConfirmer={() => {
            if (migrer.isPending) return;
            migrer.mutate(
              { recordingId: liste.id, hubId: projet.hub_id },
              {
                onSuccess: () => navigate(`/tasks/todolists/${liste.id}`, { state: { annonce: `« ${liste.title} » est maintenant dans Tâches.` } }),
                onError: (e) => {
                  setConfirmerMigration(false);
                  setErreur(e instanceof ApiError && e.code === "read_only_project" ? READ_ONLY : "La liste n'a pas pu être déplacée vers Tâches.");
                  setNErreur((n) => n + 1);
                  window.setTimeout(() => declencheurMigration.current?.focus());
                },
              },
            );
          }}
          onAnnuler={() => {
            setConfirmerMigration(false);
            window.setTimeout(() => declencheurMigration.current?.focus());
          }}
        />
      )}
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}
