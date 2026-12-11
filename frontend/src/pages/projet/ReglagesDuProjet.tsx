import { useEffect, useId, useRef, useState } from "react";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { envoyerFichier } from "../../api/envoiDirect";
import { ApiError } from "../../api/client";
import {
  useImageDuProjet,
  useJeterProjet,
  useModifierProjet,
  useReglagesDuProjet,
  type ChampsProjet,
  type ReglagesDuProjet as Donnees,
} from "../../api/projectSettings";
import { useAnnouncer } from "../../lib/announce";
import { pageV1DuProjet } from "../../lib/v1";
import { Onglets } from "./ReglagesOnglets";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide } from "../messagerie/riche";
import { RichText } from "../../components/RichText";
import { aide, bouton, boutonSecondaire, carte, champ, Corps, etiquette, focus, lienDiscret, useAlerte } from "./ecriture";

// « Réglages du projet », d'après la v1 : l'écran `projects/edit` (le nom et la
// description dans l'éditeur riche, l'affichage des onglets) et les bascules du
// menu ··· (l'accès, archiver ou désarchiver, la corbeille). Réservé aux admins
// du projet et du hub (`Project#manageable_by?`) ; la corbeille aux seuls
// admins du hub, jamais pour le QG. L'ordre et le nom des onglets, l'ajout d'un
// outil, la veille de Nova, le pôle, les dates et l'image du projet sont ici ;
// les réglages propres à chaque outil ont leur écran (`ReglagesOutil`). Le dossier
// du projet se choisit avec le pôle (le select « Dossier » du menu v1).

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
    case "invalid_signed_id":
    case "upload_incomplete":
      return "Un fichier joint n'est pas arrivé en entier. Retire-le puis joins-le de nouveau.";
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
  // Le retrait d'un outil (écran « Réglages de l'outil ») laisse son annonce ici.
  const location = useLocation();
  const navigate = useNavigate();
  const arrivee = (location.state as { annonce?: unknown } | null)?.annonce;
  useEffect(() => {
    if (typeof arrivee !== "string" || !arrivee) return;
    annoncer(arrivee);
    navigate(`${location.pathname}${location.search}`, { replace: true, state: null, preventScrollReset: true });
  }, [arrivee, annoncer, navigate, location.pathname, location.search]);
  return (
    <>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <NomEtDescription r={r} annoncer={annoncer} />
      <ImageDuProjet r={r} annoncer={annoncer} />
      <Acces r={r} annoncer={annoncer} />
      <Onglets r={r} annoncer={annoncer} />
      {(r.peut_archiver || r.peut_jeter) && <FinDeVie r={r} annoncer={annoncer} />}
    </>
  );
}

type Section = { r: Donnees; annoncer: (t: string) => void };

const TYPES_IMAGE = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const IMAGE_MAX = 5 * 1024 * 1024;

// L'image du projet (v1 `projects/edit`, ISC-596) : la pastille d'initiale
// reste le défaut ; on pose, remplace ou retire une image (PNG, JPEG, WebP ou
// GIF, 5 Mo au plus). Le fichier part en envoi direct, puis se pose par PATCH.
function ImageDuProjet({ r, annoncer }: Section) {
  const ids = useId();
  const image = useImageDuProjet(r.projet.id, r.projet.hub_id);
  const fichier = useRef<HTMLInputElement>(null);
  const choisir = useRef<HTMLButtonElement>(null);
  const [envoi, setEnvoi] = useState(false);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [cassee, setCassee] = useState(false);
  const occupe = envoi || image.isPending;
  const avec = Boolean(r.projet.image_url) && !cassee;
  useEffect(() => setCassee(false), [r.projet.image_url]);

  const rendreLeFocus = () => window.setTimeout(() => choisir.current?.focus());

  const choisirFichier = async (f: File | undefined) => {
    if (fichier.current) fichier.current.value = "";
    if (!f || occupe) return;
    setAlerte(null);
    if (!TYPES_IMAGE.includes(f.type)) {
      setAlerte("Image inchangée : choisis une image PNG, JPEG, WebP ou GIF.");
      return rendreLeFocus();
    }
    if (f.size > IMAGE_MAX) {
      setAlerte("Image inchangée : elle dépasse 5 Mo.");
      return rendreLeFocus();
    }
    setEnvoi(true);
    try {
      const signedId = await envoyerFichier(f, { hubId: r.projet.hub_id });
      await image.mutateAsync({ signedId });
      annoncer("Image du projet enregistrée.");
    } catch (e) {
      setAlerte(refus(e, "Image inchangée : elle n'a pas pu être envoyée. Réessaie."));
    } finally {
      setEnvoi(false);
      rendreLeFocus();
    }
  };

  const retirer = () => {
    if (occupe) return;
    setAlerte(null);
    image.mutate(
      { retirer: true },
      {
        onSuccess: () => {
          annoncer("Image du projet retirée.");
          rendreLeFocus();
        },
        onError: (e) => setAlerte(refus(e, "L'image n'a pas pu être retirée. Réessaie.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} data-testid="project-icon-setting" className={`${carte} flex flex-col gap-3`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Image du projet
      </h2>
      <div className="flex flex-wrap items-center gap-4">
        {avec ? (
          <img src={r.projet.image_url ?? undefined} alt="" onError={() => setCassee(true)} className="h-16 w-16 flex-none rounded-xl object-cover" data-testid="project-icon-image" />
        ) : (
          <span aria-hidden="true" className="inline-flex h-16 w-16 flex-none items-center justify-center rounded-xl bg-brand-600 text-2xl font-bold text-white" data-testid="project-icon-fallback">
            {r.projet.name.trim().charAt(0).toUpperCase()}
          </span>
        )}
        <div className="flex flex-wrap items-center gap-2">
          <input
            ref={fichier}
            id={`${ids}-fichier`}
            type="file"
            accept={TYPES_IMAGE.join(",")}
            className="sr-only"
            tabIndex={-1}
            aria-label="Fichier de l'image du projet"
            onChange={(e) => void choisirFichier(e.target.files?.[0])}
          />
          <button ref={choisir} type="button" aria-disabled={occupe || undefined} onClick={() => !occupe && fichier.current?.click()} className={boutonSecondaire}>
            {envoi || image.isPending ? "Envoi…" : r.projet.image_url ? "Remplacer l'image" : "Choisir une image"}
          </button>
          {r.projet.image_url && (
            <button type="button" aria-disabled={occupe || undefined} onClick={retirer} className={`${bouton} text-red-800 underline`}>
              Retirer l'image
            </button>
          )}
        </div>
      </div>
      <p className={aide}>Sans image, la pastille d'initiale reste. PNG, JPEG, WebP ou GIF, 5 Mo au plus.</p>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 rounded-lg bg-red-50 p-3 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </section>
  );
}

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
  const [debut, setDebut] = useState(r.projet.starts_on ?? "");
  const [fin, setFin] = useState(r.projet.ends_on ?? "");
  const [pole, setPole] = useState(r.projet.pole_id ? String(r.projet.pole_id) : "");
  const [dossier, setDossier] = useState(r.projet.folder_id ? String(r.projet.folder_id) : "");
  const [veille, setVeille] = useState(r.projet.nova_watch);
  const [erreurFin, setErreurFin] = useState<string | null>(null);
  const champFin = useRef<HTMLInputElement>(null);
  const [erreurNom, setErreurNom] = useState<string | null>(null);
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = modifier.isPending;

  // Le focus va au champ refusé, une fois par tentative.
  useEffect(() => {
    if (nErreurs > 0) (erreurNom ? champNom : champFin).current?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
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
    // Comme un message : un fichier encore en route n'est pas joint, enregistrer
    // maintenant le perdrait.
    if (r.projet.description_editable && editeur.current?.enCours()) {
      setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    if (debut && fin && fin < debut) {
      setErreurFin("La fin du projet ne peut pas précéder son début.");
      setNErreurs((n) => n + 1);
      return;
    }
    setErreurFin(null);
    const champs: ChampsProjet = { name: nom.trim() };
    // Seuls les réglages touchés partent ; une date vidée efface la date.
    if (debut !== (r.projet.starts_on ?? "")) champs.starts_on = debut;
    if (fin !== (r.projet.ends_on ?? "")) champs.ends_on = fin;
    if (pole !== (r.projet.pole_id ? String(r.projet.pole_id) : "")) champs.pole_id = pole ? Number(pole) : null;
    if (dossier !== (r.projet.folder_id ? String(r.projet.folder_id) : "")) champs.folder_id = dossier ? Number(dossier) : null;
    if (veille !== r.projet.nova_watch) champs.nova_watch = veille;
    const avecDescription = r.projet.description_editable && descriptionTouchee.current;
    if (avecDescription) {
      const html = editeur.current?.html() ?? "";
      champs.description = corpsVide(html) ? "" : html;
    }
    modifier.mutate(champs, {
      onSuccess: () => {
        if (avecDescription) descriptionTouchee.current = false;
        annoncer(avecDescription ? "Réglages et description enregistrés." : "Réglages enregistrés.");
      },
      onError: (e) => setAlerte(refus(e, "Les changements n'ont pas pu être enregistrés. Ta saisie est gardée.")),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${carte} flex flex-col gap-5`}>
      <h2 id={`${ids}-titre`} className={titreCarte}>
        Nom, description et dates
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
            initial={r.projet.description_source_html ?? r.projet.description_html ?? ""}
            libelle="Description"
            televerser={(f) => envoyerFichier(f, { hubId: r.projet.hub_id })}
            onChange={() => {
              descriptionTouchee.current = true;
            }}
          />
        ) : (
          <div className="flex flex-col gap-1">
            <p className="m-0 text-sm text-loam-700">La description porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elle reste telle quelle.</p>
            {r.projet.description_html && <RichText html={r.projet.description_html} data-testid="description-lecture" />}
            <a href={pageV1DuProjet(r.projet.id)} className={`${lienDiscret} inline-flex min-h-11 items-center self-start`}>
              Modifier la description dans l'ancienne version
            </a>
          </div>
        )}
        {r.poles.length > 0 && (
          <ListeCherchable
            etiquette="Pôle"
            etiquetteVisible={etiquette}
            options={[{ valeur: "", libelle: "Aucun pôle" }, ...r.poles.map((p) => ({ valeur: String(p.id), libelle: p.label }))]}
            valeur={pole}
            onChoisir={setPole}
          />
        )}
        {r.dossiers.length > 0 && (
          <ListeCherchable
            etiquette="Dossier"
            etiquetteVisible={etiquette}
            options={[{ valeur: "", libelle: "Aucun dossier" }, ...r.dossiers.map((f) => ({ valeur: String(f.id), libelle: f.name }))]}
            valeur={dossier}
            onChoisir={setDossier}
          />
        )}
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-debut`} className={etiquette}>
              Début du projet
            </label>
            <input id={`${ids}-debut`} type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className={champ} />
          </div>
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-fin`} className={etiquette}>
              Fin du projet
            </label>
            <input
              ref={champFin}
              id={`${ids}-fin`}
              type="date"
              value={fin}
              onChange={(e) => setFin(e.target.value)}
              aria-invalid={erreurFin ? true : undefined}
              aria-describedby={`${ids}-fin-aide${erreurFin ? ` ${ids}-fin-erreur` : ""}`}
              className={champ}
            />
            <p id={`${ids}-fin-aide`} className={aide}>
              La fin du projet devient un jalon du calendrier. Vide le champ pour retirer une date.
            </p>
            {erreurFin && (
              <p key={nErreurs} id={`${ids}-fin-erreur`} role="alert" className={erreurDeChamp}>
                {erreurFin}
              </p>
            )}
          </div>
        </div>
        <label className="flex min-h-11 cursor-pointer items-start gap-3 rounded-lg border border-loam-900/15 px-3 py-2 text-[15px] text-loam-800">
          <input type="checkbox" checked={veille} onChange={(e) => setVeille(e.target.checked)} className="mt-1 h-5 w-5 flex-none accent-brand-600" />
          <span>
            <strong>Veille de Nova</strong>
            <span className="block text-sm text-loam-700">Chaque lundi, Nova relit le projet et ne parle que si quelque chose coince. Elle reste en lecture seule.</span>
          </span>
        </label>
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
