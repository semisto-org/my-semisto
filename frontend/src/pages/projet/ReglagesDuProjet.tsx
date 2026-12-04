import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useAfficherOutil,
  useJeterProjet,
  useModifierProjet,
  useReglagesDuProjet,
  type ChampsProjet,
  type ReglagesDuProjet as Donnees,
} from "../../api/projectSettings";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { aide, bouton, boutonSecondaire, carte, champ, Corps, etiquette, focus, lienDiscret, useAlerte } from "./ecriture";

// « Réglages du projet », d'après la v1 : l'écran `projects/edit` (le nom et la
// description dans l'éditeur riche, l'affichage des onglets) et les bascules du
// menu ··· (l'accès, archiver ou désarchiver, la corbeille). Réservé aux admins
// du projet et du hub (`Project#manageable_by?`) ; la corbeille aux seuls
// admins du hub, jamais pour le QG. L'ordre et le nom des onglets, l'ajout d'un
// outil, la veille de Nova, le pôle, l'image et les dates restent dans
// l'ancienne version, le temps de leur écran.

const erreurDeChamp = "m-0 text-sm font-bold text-red-700";
const titreCarte = "m-0 text-lg font-black text-brand-800";

// Un refus du serveur, dit dans la langue de l'écran.
const refus = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, changent ses réglages.";
    case "forbidden":
      return "Seuls les admins du hub mettent un projet à la corbeille.";
    case "hq_protected":
      return "Le quartier général ne s'archive pas et ne se jette pas.";
    case "hq_access_fixed":
      return "Le quartier général reste ouvert à tout le hub.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaut} ${messages.join(" ")}` : defaut;
    }
  }
};

export function ReglagesDuProjet() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useReglagesDuProjet(projetId);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const r = requete.data;
  const erreur = requete.error instanceof ApiError ? requete.error : null;
  const ferme = !valide || (erreur && [403, 404].includes(erreur.status));

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valide ? `/projets/${projetId}` : "/projets"}
          className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-brand-700 no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          {r?.projet.name ?? (valide ? "Le projet" : "Projets")}
        </Link>
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-brand-600 focus:outline-none">
        Réglages du projet
      </h1>
      {ferme ? (
        <p className="m-0 text-loam-700">
          {erreur?.code === "project_admins_only"
            ? "Seuls les admins du projet, ou du hub, ouvrent ses réglages."
            : "Ce projet est introuvable, ou tu n'y as pas accès."}{" "}
          <Link to={valide && erreur?.status === 403 ? `/projets/${projetId}` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
            {valide && erreur?.status === 403 ? "Revenir au projet" : "Voir les projets"}
          </Link>
        </p>
      ) : r ? (
        <Reglages r={r} />
      ) : requete.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les réglages.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => h1.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement des réglages…
        </p>
      )}
    </div>
  );
}

function Reglages({ r }: { r: Donnees }) {
  // Une seule zone d'annonce pour les gestes de l'écran : chaque succès est redit.
  const [annonce, annoncer] = useAnnouncer();
  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <NomEtDescription r={r} annoncer={annoncer} />
      <Acces r={r} annoncer={annoncer} />
      <Onglets r={r} annoncer={annoncer} />
      {(r.peut_archiver || r.peut_jeter) && <FinDeVie r={r} annoncer={annoncer} />}
    </>
  );
}

type Section = { r: Donnees; annoncer: (t: string) => void };

function NomEtDescription({ r, annoncer }: Section) {
  const ids = useId();
  const modifier = useModifierProjet(r.projet.id, r.projet.hub_id);
  const editeur = useRef<EditeurHandle>(null);
  const champNom = useRef<HTMLInputElement>(null);
  // La description ne part que si on l'a touchée : la renvoyer telle quelle la
  // ferait passer par l'assainisseur de l'éditeur, qui perdrait ce qu'il ne sait
  // pas relire (un simple renommage ne doit rien abîmer).
  const descriptionTouchee = useRef(false);
  const [nom, setNom] = useState(r.projet.name);
  const [erreurNom, setErreurNom] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = modifier.isPending;

  // Le focus va au champ refusé, une fois par tentative.
  useEffect(() => {
    if (nErreurs > 0) champNom.current?.focus();
  }, [nErreurs]);

  const envoyer = () => {
    if (occupe) return;
    setAlerte(null);
    if (!nom.trim()) {
      setErreurNom("Donne un nom au projet.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurNom(null);
    const champs: ChampsProjet = { name: nom.trim() };
    const avecDescription = r.projet.description_editable && descriptionTouchee.current;
    if (avecDescription) {
      const html = editeur.current?.html() ?? "";
      champs.description = texteDe(html) ? html : "";
    }
    modifier.mutate(champs, {
      onSuccess: () => {
        if (avecDescription) descriptionTouchee.current = false;
        annoncer(avecDescription ? "Nom et description enregistrés." : "Nom enregistré.");
      },
      onError: (e) => setAlerte(refus(e, "Les changements n'ont pas pu être enregistrés. Ta saisie est gardée.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-5`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Nom et description
      </h2>
      <form
        noValidate
        onSubmit={(e) => {
          e.preventDefault();
          envoyer();
        }}
        className="flex flex-col gap-5"
      >
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={etiquette}>
            Nom
          </label>
          <input
            ref={champNom}
            id={`${ids}-nom`}
            type="text"
            value={nom}
            onChange={(e) => setNom(e.target.value)}
            readOnly={occupe}
            aria-invalid={erreurNom ? true : undefined}
            aria-describedby={erreurNom ? `${ids}-nom-erreur` : undefined}
            className={champ}
          />
          {erreurNom && (
            <p key={nErreurs} id={`${ids}-nom-erreur`} role="alert" className={erreurDeChamp}>
              {erreurNom}
            </p>
          )}
        </div>
        {r.projet.description_editable ? (
          <Corps
            ids={ids}
            editeur={editeur}
            initial={r.projet.description_html ?? ""}
            libelle="Description"
            onChange={() => {
              descriptionTouchee.current = true;
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <p className="m-0 text-sm text-loam-700">La description porte des pièces jointes ou une mise en forme que cet écran ne sait pas garder : modifie-la dans l'ancienne version.</p>
            <p className="m-0">
              <a href={`/projects/${r.projet.id}/edit`} className={lienDiscret}>
                Modifier la description dans l'ancienne version
              </a>
            </p>
          </div>
        )}
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
            {alerte}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {occupe ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={`/projets/${r.projet.id}`} className={lienDiscret}>
            Revenir au projet
          </Link>
        </div>
      </form>
    </section>
  );
}

function Acces({ r, annoncer }: Section) {
  const ids = useId();
  const modifier = useModifierProjet(r.projet.id, r.projet.hub_id);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const ouvert = r.projet.access === "all_access";

  const basculer = () => {
    if (modifier.isPending) return;
    setAlerte(null);
    modifier.mutate(
      { access: ouvert ? "invite_only" : "all_access" },
      {
        onSuccess: () => annoncer(ouvert ? "Le projet est maintenant sur invitation." : "Le projet est maintenant accessible à tout le hub."),
        onError: (e) => setAlerte(refus(e, "L'accès n'a pas pu être changé.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-3`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Accès
      </h2>
      <p className="m-0 text-[15px] text-loam-800">
        Ce projet est <strong>{ouvert ? "accessible à tout le hub" : "sur invitation"}</strong>.{" "}
        {ouvert ? "Tous les membres du hub y ont accès." : "Seules les personnes du projet y ont accès."}
      </p>
      {r.projet.hq ? (
        <p className={aide}>L'Agenda et le fil du hub y vivent : son accès ne se change pas.</p>
      ) : (
        <div className="flex flex-wrap items-center gap-3">
          {/* Un seul bouton dont le libellé suit l'état : il garde le focus. */}
          <button type="button" aria-disabled={modifier.isPending || undefined} onClick={basculer} className={boutonSecondaire}>
            {modifier.isPending ? "Changement…" : ouvert ? "Passer sur invitation" : "Passer en accès à tout le hub"}
          </button>
        </div>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </section>
  );
}

function Onglets({ r, annoncer }: Section) {
  const ids = useId();
  const afficher = useAfficherOutil(r.projet.id, r.projet.hub_id);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [enCours, setEnCours] = useState<number | null>(null);

  const basculer = (outil: Donnees["outils"][number]) => {
    if (afficher.isPending) return;
    setAlerte(null);
    setEnCours(outil.id);
    afficher.mutate(
      { outilId: outil.id, enabled: !outil.enabled },
      {
        onSuccess: () => annoncer(outil.enabled ? `${outil.name} masqué.` : `${outil.name} affiché.`),
        onError: (e) => setAlerte(refus(e, `${outil.name} n'a pas pu être ${outil.enabled ? "masqué" : "affiché"}.`)),
        onSettled: () => setEnCours(null),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-3`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Onglets
      </h2>
      <p id={`${ids}-aide`} className="m-0 text-sm text-loam-700">
        Masque les outils dont tu ne te sers pas. Un outil masqué garde tout son contenu.
      </p>
      {r.outils.length === 0 ? (
        <p className="m-0 text-loam-700">Ce projet n'a encore aucun outil.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-describedby={`${ids}-aide`}>
          {r.outils.map((o) => (
            <li key={o.id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-800 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600">
                <input
                  type="checkbox"
                  checked={o.enabled}
                  aria-disabled={afficher.isPending || undefined}
                  onChange={() => basculer(o)}
                  className="h-5 w-5 flex-none accent-brand-600"
                />
                <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
                  Afficher <strong>{o.name}</strong>
                </span>
                {enCours === o.id && <span className="flex-none text-xs text-loam-600">Enregistrement…</span>}
              </label>
            </li>
          ))}
        </ul>
      )}
      <p className={aide}>L'ordre et le nom des onglets, l'ajout d'un outil, la veille de Nova, le pôle, l'image et les dates se règlent encore dans l'ancienne version.</p>
      <p className="m-0">
        <a href={`/projects/${r.projet.id}/edit`} className={lienDiscret}>
          Ouvrir ces réglages dans l'ancienne version
        </a>
      </p>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </section>
  );
}

function FinDeVie({ r, annoncer }: Section) {
  const ids = useId();
  const navigate = useNavigate();
  const modifier = useModifierProjet(r.projet.id, r.projet.hub_id);
  const jeter = useJeterProjet(r.projet.id, r.projet.hub_id);
  const [confirmer, setConfirmer] = useState<"archiver" | "jeter" | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  // Le focus suit le geste, dans un effet à compteur : une confirmation
  // refermée le rend au bouton qui l'a ouverte ; archiver le pose sur
  // « Désarchiver », désarchiver sur « Archiver ».
  const [cible, setCible] = useState<{ bouton: "archiver" | "desarchiver" | "jeter"; n: number } | null>(null);
  const viser = (bouton: "archiver" | "desarchiver" | "jeter") => setCible((x) => ({ bouton, n: (x?.n ?? 0) + 1 }));
  const boutonArchiver = useRef<HTMLButtonElement>(null);
  const boutonDesarchiver = useRef<HTMLButtonElement>(null);
  const boutonJeter = useRef<HTMLButtonElement>(null);
  const archive = r.projet.archived;
  useEffect(() => {
    if (!cible) return;
    const refs = { archiver: boutonArchiver, desarchiver: boutonDesarchiver, jeter: boutonJeter };
    refs[cible.bouton].current?.focus();
  }, [cible, archive]);

  const fermer = (geste: "archiver" | "jeter") => {
    setConfirmer(null);
    viser(geste);
  };

  const changerStatut = (status: "active" | "archived") => {
    if (modifier.isPending) return;
    setAlerte(null);
    modifier.mutate(
      { status },
      {
        onSuccess: () => {
          setConfirmer(null);
          viser(status === "archived" ? "desarchiver" : "archiver");
          annoncer(status === "archived" ? "Projet archivé." : "Projet désarchivé.");
        },
        onError: (e) => setAlerte(refus(e, status === "archived" ? "Le projet n'a pas pu être archivé." : "Le projet n'a pas pu être désarchivé.")),
      },
    );
  };

  const mettreALaCorbeille = () => {
    if (jeter.isPending) return;
    setAlerte(null);
    jeter.mutate(undefined, {
      onSuccess: () => navigate("/projets", { state: { annonce: `« ${r.projet.name} » est à la corbeille.` } }),
      onError: (e) => setAlerte(refus(e, "Le projet n'a pas pu être mis à la corbeille.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Archiver ou jeter
      </h2>
      {r.peut_archiver && (
        <div className="flex flex-col gap-2">
          <p className="m-0 text-sm text-loam-700">
            {r.projet.archived
              ? "Ce projet est archivé : il sort des listes du quotidien et reste lisible."
              : "Un projet archivé sort des listes du quotidien. Il reste lisible et se désarchive à tout moment."}
          </p>
          {r.projet.archived ? (
            <div>
              <button
                ref={boutonDesarchiver}
                type="button"
                aria-disabled={modifier.isPending || undefined}
                onClick={() => changerStatut("active")}
                className={boutonSecondaire}
              >
                {modifier.isPending ? "Désarchivage…" : "Désarchiver"}
              </button>
            </div>
          ) : confirmer === "archiver" ? (
            <ConfirmationEnLigne
              texte="Archiver ce projet ?"
              libelle="Archiver"
              envoi={modifier.isPending}
              onConfirmer={() => changerStatut("archived")}
              onAnnuler={() => fermer("archiver")}
              nommeeParLaQuestion
            />
          ) : (
            <div>
              <button ref={boutonArchiver} type="button" onClick={() => setConfirmer("archiver")} className={boutonSecondaire}>
                Archiver
              </button>
            </div>
          )}
        </div>
      )}
      {r.peut_jeter && (
        <div className="flex flex-col gap-2 border-t border-loam-200 pt-4">
          {confirmer === "jeter" ? (
            <ConfirmationEnLigne
              texte={`Tout ce que contient ce projet quitte l'application pour toute l'équipe. Un admin pourra le restaurer depuis l'Adminland pendant ${r.corbeille_jours} jours ; après quoi il sera supprimé pour de bon.`}
              libelle="Mettre à la corbeille"
              danger
              envoi={jeter.isPending}
              onConfirmer={mettreALaCorbeille}
              onAnnuler={() => fermer("jeter")}
              nommeeParLaQuestion
            />
          ) : (
            <div>
              <button ref={boutonJeter} type="button" onClick={() => setConfirmer("jeter")} className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-300`}>
                Mettre le projet à la corbeille
              </button>
            </div>
          )}
        </div>
      )}
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </section>
  );
}
