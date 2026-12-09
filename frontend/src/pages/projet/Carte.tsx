import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { GestesDeLElement } from "./GestesDeLElement";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  carteKey,
  lireDestination,
  tableauKey,
  useAjouterSousTache,
  useCocherSousTache,
  useCorrigerCarte,
  useDeplacer,
  useJeterCarte,
  usePageDeCarte,
  useRetirerSousTache,
  type ChampsDeCarte,
  type PageDeCarte,
} from "../../api/projectCardTable";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { useRefus } from "../hub/CadreReglages";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import { ChoixPersonnes } from "../academy/Reglages";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide } from "../messagerie/riche";
import { envoyerFichier } from "../../api/envoiDirect";
import { useArchiverRecording } from "../../api/recordingThread";
import { ouvrirRecording } from "../../lib/v1";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { Abonnes, Boosts, Commentaires, corpsRiche, dateEtHeure, type Cible } from "./FilDuRecording";
import { champ, discret, echeanceLongue, etiquette, focus, principal, refus, secondaire, useFocusApres } from "./cartes";

// La page d'une carte (v1 cards/show) : titre, qui l'a ajoutée, boosts, la
// colonne (« Déplacer vers »), les assignés, l'échéance, les sous-tâches, les
// notes, puis le fil : déplacements datés, abonnés et commentaires. Chaque champ
// s'édite en place par « Modifier », sans quitter la page.

type Ctx = {
  page: PageDeCarte;
  projetId: string;
  writable: boolean;
  hubId: number;
  annoncer: (t: string) => void;
  titre: React.RefObject<HTMLHeadingElement | null>;
};

export function Carte() {
  const { id = "", carteId = "" } = useParams();
  const valide = [id, carteId].every((n) => /^[1-9]\d*$/.test(n));
  const requete = usePageDeCarte(valide ? id : "", valide ? carteId : "");
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);
  const pose = useRef(false);
  useEffect(() => {
    if (pose.current || !(donnees || introuvable)) return;
    pose.current = true;
    titre.current?.focus();
  }, [donnees, introuvable]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={donnees ? `/projets/${id}/tableaux/${donnees.tableau.id}` : `/projets/${id}`} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.tableau.title : "Projet"}
        </Link>
        {donnees && (
          <span className="text-loam-700">
            {donnees.projet.name} ·{" "}
            <Link to={`/projets/${id}/colonnes/${donnees.colonne.id}`} className={`inline-flex min-h-11 items-center underline ${focus}`}>
              {donnees.colonne.name}
            </Link>
          </span>
        )}
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Carte introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Cette carte est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valide ? `/projets/${id}` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
              Voir le projet
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Contenu key={donnees.carte.id} ctx={{ page: donnees, projetId: id, writable: donnees.projet.writable, hubId: donnees.projet.hub_id, annoncer, titre }} />
      ) : echecInitial(requete) ? (
        <Echec quoi="la carte" requete={requete} />
      ) : (
        <p role="status" className="text-loam-500">
          Chargement de la carte…
        </p>
      )}
    </div>
  );
}

function Contenu({ ctx }: { ctx: Ctx }) {
  const { page } = ctx;
  const { carte } = page;
  const [texte, setTexte] = useState("");
  const cible: Cible = {
    ...page,
    genre: "carte",
    recordingId: carte.id,
    cles: [carteKey(ctx.projetId, carte.id), tableauKey(ctx.projetId, page.tableau.id)],
  };
  return (
    <>
      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        {carte.status === "archived" && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivée</span>}
        <Titre ctx={ctx} />
        <p className="m-0 mt-2 flex flex-wrap items-center gap-x-1.5 text-sm text-loam-700">
          Ajoutée par
          {carte.auteur && (
            <span aria-hidden="true">
              <Avatar name={carte.auteur.name} size={20} />
            </span>
          )}
          <span className="font-bold text-loam-900">{carte.auteur?.name ?? "quelqu'un"}</span>
          le <time dateTime={carte.created_at}>{dateEtHeure(carte.created_at)}</time>
        </p>
        {carte.done && carte.completed_at && (
          <p className="m-0 mt-1 text-sm text-feuille-700">
            Terminée le <time dateTime={carte.completed_at}>{dateEtHeure(carte.completed_at)}</time>
          </p>
        )}
        <Boosts boosts={page.boosts} cible={cible} annoncer={ctx.annoncer} />
        <dl className="m-0 mt-6 flex flex-col gap-5">
          <Colonne ctx={ctx} />
          <Assignation ctx={ctx} />
          <Echeance ctx={ctx} />
          <Notes ctx={ctx} />
        </dl>
        <SousTaches ctx={ctx} />
        <Abonnes cible={cible} annoncer={ctx.annoncer} />
      </article>

      {ctx.writable && <Archiver ctx={ctx} cles={cible.cles} />}
      {ctx.writable && <Corbeille ctx={ctx} />}
      <GestesDeLElement recordingId={carte.id} hubId={ctx.hubId} annoncer={ctx.annoncer} nom="cette carte" />

      <p className="m-0 flex justify-end">
        <a href={ouvrirRecording(carte.id)} className={discret}>
          Ouvrir dans l'ancienne version : modifier ou retirer un commentaire, y réagir, références
        </a>
      </p>

      <Historique ctx={ctx} />
      <Commentaires cible={cible} annoncer={ctx.annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

function Rangee({ terme, children }: { terme: string; children: React.ReactNode }) {
  return (
    <div className="grid gap-1 sm:grid-cols-[10rem_1fr] sm:gap-4">
      <dt className="text-sm font-bold text-loam-800 sm:pt-2.5">{terme}</dt>
      <dd className="m-0 flex min-w-0 flex-col items-start gap-2">{children}</dd>
    </div>
  );
}

// Corriger la carte par clé présente : un champ n'écrase jamais les autres.
function useEnregistrer(ctx: Ctx) {
  const corriger = useCorrigerCarte(ctx.projetId);
  const enregistrer = (champs: ChampsDeCarte, dit: string, ok?: () => void, ko?: (t: string) => void) =>
    corriger.mutate(
      { hubId: ctx.hubId, id: ctx.page.carte.id, champs },
      {
        onSuccess: () => {
          ctx.annoncer(dit);
          ok?.();
        },
        onError: (e) => ko?.(refus(e, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  return { enregistrer, enCours: corriger.isPending };
}

function Titre({ ctx }: { ctx: Ctx }) {
  const { carte } = ctx.page;
  const [edition, setEdition] = useState(false);
  const [valeur, setValeur] = useState(carte.title);
  const [erreur, setErreur, cle] = useAlertText();
  const apres = useFocusApres();
  const declencheur = useRef<HTMLButtonElement>(null);
  const champRef = useRef<HTMLInputElement>(null);
  const { enregistrer, enCours } = useEnregistrer(ctx);
  const id = useId();
  useEffect(() => {
    if (edition) champRef.current?.focus();
  }, [edition]);
  const fermer = (versTitre = false) => {
    setEdition(false);
    setErreur(null);
    apres(() => (versTitre ? ctx.titre.current : (declencheur.current ?? ctx.titre.current)));
  };

  if (edition) {
    return (
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          if (enCours) return;
          if (!valeur.trim()) return setErreur("Le titre ne peut pas être vide.");
          enregistrer({ title: valeur.trim() }, "Titre enregistré.", () => fermer(true), setErreur);
        }}
        className="mt-2 flex flex-col gap-2"
      >
        <label htmlFor={id} className={etiquette}>
          Titre de la carte
        </label>
        <input
          id={id}
          ref={champRef}
          value={valeur}
          onChange={(e) => setValeur(e.target.value)}
          onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), setValeur(carte.title), fermer())}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${id}-erreur` : undefined}
          className={`${champ} text-lg font-bold`}
        />
        {erreur && (
          <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreur}
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={enCours || undefined} className={principal}>
            {enCours ? "Enregistrement…" : "Enregistrer"}
          </button>
          <button type="button" onClick={() => (setValeur(carte.title), fermer())} className={secondaire}>
            Annuler
          </button>
        </div>
      </form>
    );
  }
  return (
    <div className="mt-2 flex flex-wrap items-start gap-x-3 gap-y-1">
      <h1 ref={ctx.titre} tabIndex={-1} className={`m-0 min-w-0 flex-[1_1_14rem] text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight [overflow-wrap:anywhere] focus:outline-none ${carte.done ? "text-loam-600 line-through" : "text-loam-900"}`}>
        {carte.title}
      </h1>
      {ctx.writable && (
        <button ref={declencheur} type="button" onClick={() => (setValeur(carte.title), setEdition(true))} className={discret}>
          Modifier le titre
        </button>
      )}
    </div>
  );
}

function Colonne({ ctx }: { ctx: Ctx }) {
  const { page } = ctx;
  const [vers, setVers] = useState(page.position);
  const [erreur, setErreur, cle] = useAlertText();
  const deplacer = useDeplacer(ctx.projetId);
  const id = useId();
  useEffect(() => setVers(page.position), [page.position]);
  const libelle = page.destinations.find((d) => d.value === page.position)?.label ?? page.colonne.name;

  return (
    <Rangee terme="Colonne">
      {ctx.writable ? (
        <form
          className="flex flex-wrap items-end gap-2"
          onSubmit={(e: FormEvent) => {
            e.preventDefault();
            if (deplacer.isPending || vers === page.position) return;
            setErreur(null);
            deplacer.mutate(
              { hubId: ctx.hubId, carteId: page.carte.id, ...lireDestination(vers) },
              {
                onSuccess: () => ctx.annoncer(`Carte déplacée vers « ${page.destinations.find((d) => d.value === vers)?.label ?? ""} ».`),
                onError: (er) => setErreur(refus(er, "La carte n'a pas pu être déplacée. Réessaie.")),
              },
            );
          }}
        >
          <label htmlFor={id} className="sr-only">
            Déplacer vers
          </label>
          <select id={id} value={vers} onChange={(e) => setVers(e.target.value)} className={`${champ} w-auto`}>
            {page.destinations.map((d) => (
              <option key={d.value} value={d.value}>
                {d.label}
              </option>
            ))}
          </select>
          <button type="submit" aria-disabled={deplacer.isPending || vers === page.position || undefined} className={secondaire}>
            Déplacer
          </button>
          {erreur && (
            <p key={cle} role="alert" className="m-0 basis-full text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
        </form>
      ) : (
        <p className="m-0 pt-2.5 text-[15px] text-loam-900">{libelle}</p>
      )}
    </Rangee>
  );
}

function Assignation({ ctx }: { ctx: Ctx }) {
  const { carte, personnes } = ctx.page;
  const [edition, setEdition] = useState(false);
  const [choisis, setChoisis] = useState<number[]>([]);
  const id = useId();
  const refus_ = useRefus(`${id}-erreur`);
  const apres = useFocusApres();
  const declencheur = useRef<HTMLButtonElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const { enregistrer, enCours } = useEnregistrer(ctx);
  // Une personne déjà assignée mais sortie du projet reste proposée : enregistrer ne la retire pas en silence.
  const offerts = [
    ...personnes.flatMap((p) => (p.id ? [{ id: p.id, nom: p.name }] : [])),
    ...carte.assignees.filter((p) => p.id && !personnes.some((q) => q.id === p.id)).map((p) => ({ id: p.id!, nom: p.name })),
  ];
  useEffect(() => {
    if (edition) zone.current?.querySelector<HTMLInputElement>("input")?.focus();
  }, [edition]);
  const fermer = () => {
    setEdition(false);
    refus_.poser(null);
    apres(() => declencheur.current ?? ctx.titre.current);
  };
  return (
    <Rangee terme="Assignée à">
      {carte.assignees.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {carte.assignees.map((p, i) => (
            <li key={p.id ?? i} className="inline-flex items-center gap-1.5 rounded-full bg-loam-100 px-2.5 py-1 text-sm text-loam-900">
              <span aria-hidden="true">
                <Avatar name={p.name} size={20} />
              </span>
              {p.name}
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 pt-2.5 text-[15px] text-loam-700">Personne</p>
      )}
      {ctx.writable &&
        (edition ? (
          <div
            ref={zone}
            id={`${id}-zone`}
            role="group"
            aria-label="Personnes à assigner"
            tabIndex={-1}
            {...refus_.marque(`${id}-zone`)}
            className="flex w-full flex-col gap-2 rounded-xl border border-loam-200 bg-loam-50/50 p-3 focus:outline-none"
          >
            <ChoixPersonnes titre="Assigner" aideTexte="Les personnes du projet. Chacune retrouve la carte dans « Mes tâches »." proposables={offerts} choisis={choisis} onChange={setChoisis} />
            {refus_.message}
            <div className="flex flex-wrap gap-2">
              <button type="button" aria-disabled={enCours || undefined} onClick={() => !enCours && enregistrer({ assignee_ids: choisis }, "Assignation enregistrée.", fermer, (t) => refus_.poser(t, `${id}-zone`))} className={principal}>
                {enCours ? "Enregistrement…" : "Enregistrer"}
              </button>
              <button type="button" onClick={fermer} className={secondaire}>
                Annuler
              </button>
            </div>
          </div>
        ) : (
          <button ref={declencheur} type="button" onClick={() => (setChoisis(carte.assignees.flatMap((p) => (p.id ? [p.id] : []))), setEdition(true))} className={discret}>
            {carte.assignees.length > 0 ? (
              <>
                Modifier{" "}<span className="sr-only">les personnes assignées</span>
              </>
            ) : (
              "Assigner des personnes"
            )}
          </button>
        ))}
    </Rangee>
  );
}

function Echeance({ ctx }: { ctx: Ctx }) {
  const { carte } = ctx.page;
  const [edition, setEdition] = useState(false);
  const [valeur, setValeur] = useState(carte.due_on ?? "");
  const id = useId();
  const refus_ = useRefus(`${id}-erreur`);
  const apres = useFocusApres();
  const declencheur = useRef<HTMLButtonElement>(null);
  const champRef = useRef<HTMLInputElement>(null);
  const { enregistrer, enCours } = useEnregistrer(ctx);
  useEffect(() => {
    if (edition) champRef.current?.focus();
  }, [edition]);
  const fermer = () => {
    setEdition(false);
    refus_.poser(null);
    apres(() => declencheur.current ?? ctx.titre.current);
  };
  const envoyer = (due: string) => {
    if (enCours) return;
    enregistrer({ due_on: due }, due ? `Échéance : ${echeanceLongue(due)}.` : "Échéance retirée.", fermer, (t) => refus_.poser(t, `${id}-champ`));
  };
  return (
    <Rangee terme="Échéance">
      {!edition && <p className="m-0 pt-2.5 text-[15px] text-loam-900">{carte.due_on ? echeanceLongue(carte.due_on) : "Aucune"}</p>}
      {ctx.writable &&
        (edition ? (
          <form
            noValidate
            onSubmit={(e) => (e.preventDefault(), envoyer(valeur))}
            onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), fermer())}
            className="flex flex-wrap items-end gap-2"
          >
            <label className="flex flex-col gap-1">
              <span className={etiquette}>Date d'échéance</span>
              <input id={`${id}-champ`} ref={champRef} type="date" {...refus_.marque(`${id}-champ`)} value={valeur} onChange={(e) => setValeur(e.target.value)} className={`${champ} w-auto`} />
            </label>
            <button type="submit" aria-disabled={enCours || undefined} className={principal}>
              Enregistrer
            </button>
            {carte.due_on && (
              <button type="button" onClick={() => envoyer("")} className={secondaire}>
                Retirer l'échéance
              </button>
            )}
            <button type="button" onClick={fermer} className={secondaire}>
              Annuler
            </button>
            {refus_.message}
          </form>
        ) : (
          <button ref={declencheur} type="button" onClick={() => (setValeur(carte.due_on ?? ""), setEdition(true))} className={discret}>
            {carte.due_on ? (
              <>
                Modifier{" "}<span className="sr-only">l'échéance</span>
              </>
            ) : (
              "Poser une échéance"
            )}
          </button>
        ))}
    </Rangee>
  );
}

function Notes({ ctx }: { ctx: Ctx }) {
  const { carte } = ctx.page;
  const [edition, setEdition] = useState(false);
  const [erreur, setErreur, cle] = useAlertText();
  const apres = useFocusApres();
  const declencheur = useRef<HTMLButtonElement>(null);
  const editeur = useRef<EditeurHandle>(null);
  const { enregistrer, enCours } = useEnregistrer(ctx);
  useEffect(() => {
    if (edition) editeur.current?.focus();
  }, [edition]);
  const fermer = () => {
    setEdition(false);
    setErreur(null);
    apres(() => declencheur.current ?? ctx.titre.current);
  };
  return (
    <Rangee terme="Notes">
      {edition ? (
        <div className="flex w-full flex-col gap-2">
          <span id="carte-notes-label" className="sr-only">
            Notes de la carte
          </span>
          <div className="w-full rounded-lg border border-loam-300 bg-white">
            <EditeurRiche
              ref={editeur}
              id="carte-notes"
              label="Notes de la carte"
              labelledBy="carte-notes-label"
              placeholder="Ajouter des détails…"
              initial={carte.content_source_html ?? ""}
              describedBy={erreur ? "carte-notes-erreur" : undefined}
              onEchap={() => (fermer(), true)}
              televerser={(f) => envoyerFichier(f, { hubId: ctx.hubId })}
            />
          </div>
          {erreur && (
            <p id="carte-notes-erreur" key={cle} role="alert" className="m-0 text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={enCours || undefined}
              onClick={() => {
                if (enCours) return;
                if (editeur.current?.enCours()) {
                  setErreur("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
                  return;
                }
                const html = editeur.current?.html() ?? "";
                enregistrer({ content: corpsVide(html) ? "" : html }, "Notes enregistrées.", fermer, setErreur);
              }}
              className={principal}
            >
              {enCours ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={fermer} className={secondaire}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <>
          {carte.content_html ? <div className={`${corpsRiche} pt-1`} dangerouslySetInnerHTML={{ __html: carte.content_html }} /> : <p className="m-0 pt-2.5 text-[15px] text-loam-700">Aucune note</p>}
          {ctx.writable &&
            (carte.content_editable ? (
              <button ref={declencheur} type="button" onClick={() => setEdition(true)} className={discret}>
                {carte.content_html ? (
                  <>
                    Modifier{" "}<span className="sr-only">les notes</span>
                  </>
                ) : (
                  "Ajouter des notes"
                )}
              </button>
            ) : (
              <a href={`/cards/${carte.id}/edit`} className={discret}>
                Ces notes portent un contenu que cet éditeur ne sait pas garder : les modifier dans l'ancienne version
              </a>
            ))}
        </>
      )}
    </Rangee>
  );
}

function SousTaches({ ctx }: { ctx: Ctx }) {
  const { sous_taches: sous, carte } = ctx.page;
  const ajouter = useAjouterSousTache(ctx.projetId);
  const cocher = useCocherSousTache(ctx.projetId);
  const retirer = useRetirerSousTache(ctx.projetId);
  const [titre, setTitre] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  const champRef = useRef<HTMLInputElement>(null);
  const apres = useFocusApres();
  const id = useId();
  const faites = sous.filter((s) => s.completed).length;

  return (
    <section aria-labelledby={`${id}-t`} className="mt-6">
      <h2 id={`${id}-t`} className="m-0 text-base font-bold text-loam-900">
        Sous-tâches{" "}
        {sous.length > 0 && (
          <span className="text-sm font-normal text-loam-700">
            ({faites}/{sous.length})
          </span>
        )}
      </h2>
      {sous.length === 0 && <p className="m-0 mt-2 text-sm text-loam-700">Aucune sous-tâche.</p>}
      <ul className="m-0 mt-2 flex list-none flex-col p-0">
        {sous.map((s) => (
          <li key={s.id} className="flex flex-wrap items-center gap-x-2">
            {ctx.writable ? (
              <label className={`inline-flex min-h-11 items-center gap-2 text-[15px] ${s.completed ? "text-loam-600 line-through" : "text-loam-900"}`}>
                <input
                  type="checkbox"
                  checked={s.completed}
                  onChange={() => {
                    if (cocher.isPending) return;
                    cocher.mutate(
                      { hubId: ctx.hubId, id: s.id, completed: !s.completed },
                      {
                        onSuccess: () => ctx.annoncer(s.completed ? `Sous-tâche « ${s.title} » rouverte.` : `Sous-tâche « ${s.title} » faite.`),
                        onError: (e) => setErreur(refus(e, "La sous-tâche n'a pas pu être cochée.")),
                      },
                    );
                  }}
                  className="h-5 w-5"
                />
                {s.title}
              </label>
            ) : (
              <span className={`inline-flex min-h-11 items-center text-[15px] ${s.completed ? "text-loam-600 line-through" : "text-loam-900"}`}>
                <span aria-hidden="true">{s.completed ? "☑ " : "☐ "}</span>
                {s.title}
                <span className="sr-only">{s.completed ? " (faite)" : " (à faire)"}</span>
              </span>
            )}
            {s.due_on && <span className="text-sm text-loam-700">{echeanceLongue(s.due_on)}</span>}
            {s.assignees.length > 0 && <span className="text-sm text-loam-700">{s.assignees.map((p) => p.name).join(", ")}</span>}
            {ctx.writable && (
              <button
                type="button"
                onClick={() =>
                  retirer.mutate(
                    { hubId: ctx.hubId, carteId: carte.id, id: s.id },
                    {
                      onSuccess: () => {
                        ctx.annoncer(`Sous-tâche « ${s.title} » retirée.`);
                        apres(() => champRef.current);
                      },
                      onError: (e) => setErreur(refus(e, "La sous-tâche n'a pas pu être retirée.")),
                    },
                  )
                }
                className={discret}
              >
                Retirer{" "}<span className="sr-only">la sous-tâche {s.title}</span>
              </button>
            )}
          </li>
        ))}
      </ul>
      {ctx.writable && (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            if (ajouter.isPending) return;
            if (!titre.trim()) {
              setErreur("Donne un titre à la sous-tâche.");
              champRef.current?.focus();
              return;
            }
            setErreur(null);
            ajouter.mutate(
              { hubId: ctx.hubId, carteId: carte.id, title: titre.trim() },
              {
                onSuccess: () => {
                  ctx.annoncer(`Sous-tâche « ${titre.trim()} » ajoutée.`);
                  setTitre("");
                  champRef.current?.focus();
                },
                onError: (er) => setErreur(refus(er, "La sous-tâche n'a pas pu être ajoutée.")),
              },
            );
          }}
          className="mt-2 flex flex-wrap items-end gap-2"
        >
          <div className="flex min-w-48 flex-1 flex-col gap-1">
            <label htmlFor={`${id}-nouvelle`} className={etiquette}>
              Ajouter une sous-tâche
            </label>
            <input
              id={`${id}-nouvelle`}
              ref={champRef}
              value={titre}
              onChange={(e) => setTitre(e.target.value)}
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${id}-erreur` : undefined}
              className={champ}
            />
          </div>
          <button type="submit" aria-disabled={ajouter.isPending || undefined} className={secondaire}>
            Ajouter
          </button>
          {erreur && (
            <p id={`${id}-erreur`} key={cle} role="alert" className="m-0 basis-full text-sm font-bold text-red-700">
              {erreur}
            </p>
          )}
        </form>
      )}
    </section>
  );
}

function Historique({ ctx }: { ctx: Ctx }) {
  const { evenements } = ctx.page;
  if (evenements.length === 0) return null;
  const phrase = (e: (typeof evenements)[number]) => (e.action === "moved" && e.colonne ? `a déplacé cette carte vers « ${e.colonne} »` : e.action === "created" ? "a ajouté cette carte" : "a modifié cette carte");
  return (
    <section aria-labelledby="carte-historique" className="flex flex-col gap-2">
      <h2 id="carte-historique" className="m-0 text-lg font-bold text-loam-900">
        Historique
      </h2>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {evenements.map((e) => (
          <li key={e.id} className="text-sm text-loam-800">
            <span className="font-bold">{e.auteur?.name ?? "Quelqu'un"}</span> {phrase(e)} · <time dateTime={e.created_at}>{dateEtHeure(e.created_at)}</time>
          </li>
        ))}
      </ul>
    </section>
  );
}

// Archiver ou restaurer la carte, comme le menu ••• de la v1. Déplacer, copier, mettre en
// avant, lien public et historique viennent de `GestesDeLElement` (partagé) ;
// booster et clore les commentaires viennent du fil (`Boosts`, `Commentaires`).
function Archiver({ ctx, cles }: { ctx: Ctx; cles: Cible["cles"] }) {
  const { carte } = ctx.page;
  const archive = carte.status === "archived";
  const archiver = useArchiverRecording(carte.id, cles);
  const [erreur, setErreur, cle] = useAlertText();
  return (
    <div className="flex flex-col items-start gap-2">
      <button
        type="button"
        aria-disabled={archiver.isPending || undefined}
        onClick={() => {
          if (archiver.isPending) return;
          setErreur(null);
          archiver.mutate(
            { hubId: ctx.hubId, archiver: !archive },
            {
              onSuccess: () => ctx.annoncer(archive ? "Carte restaurée." : "Carte archivée."),
              onError: (e) => setErreur(refus(e, archive ? "La carte n'a pas pu être restaurée." : "La carte n'a pas pu être archivée.")),
            },
          );
        }}
        className={discret}
      >
        {archive ? "Restaurer la carte" : "Archiver la carte"}
      </button>
      {erreur && (
        <p key={cle} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

function Corbeille({ ctx }: { ctx: Ctx }) {
  const [confirmer, setConfirmer] = useState(false);
  const jeter = useJeterCarte(ctx.projetId);
  const navigate = useNavigate();
  const declencheur = useRef<HTMLButtonElement>(null);
  const apres = useFocusApres();
  const [erreur, setErreur, cle] = useAlertText();
  return (
    <div className="flex flex-col items-start gap-2">
      {confirmer ? (
        <ConfirmationEnLigne
          texte="Mettre cette carte à la corbeille ?"
          libelle="Mettre la carte à la corbeille"
          danger
          envoi={jeter.isPending}
          onConfirmer={() =>
            jeter.mutate(
              { hubId: ctx.hubId, id: ctx.page.carte.id },
              {
                onSuccess: () => navigate(`/projets/${ctx.projetId}/tableaux/${ctx.page.tableau.id}`, { state: { annonce: "Carte mise à la corbeille." } }),
                onError: (e) => setErreur(refus(e, "La carte n'a pas pu être mise à la corbeille.")),
              },
            )
          }
          onAnnuler={() => {
            setConfirmer(false);
            apres(() => declencheur.current);
          }}
        />
      ) : (
        <button ref={declencheur} type="button" onClick={() => setConfirmer(true)} className={`${discret} text-red-700`}>
          Mettre la carte à la corbeille
        </button>
      )}
      {erreur && (
        <p key={cle} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}
