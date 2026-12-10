import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { lienDuDossier, LISTES_DOCUMENTS, useMarquerDocumentLu } from "../../api/projectDocument";
import {
  lienDuFichier,
  projectUploadKey,
  TAILLE_MAX_FICHIER_PROJET,
  useFichierDuProjet,
  useModifierFichier,
  useRemplacerFichier,
  type FichierDuProjet,
} from "../../api/projectUpload";
import { useArchiverRecording, useCorbeilleRecording } from "../../api/recordingThread";
import { tailleLisible } from "../../api/envoiDirect";
import { ouvrirFichierAncienneVersion } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { useFocusApres } from "../hub/CadreReglages";
import { aide, bouton, boutonSecondaire, champ, ChampTitre, Corps, etiquette, focus, lienDiscret, useAlerte } from "./ecriture";
import { GestesDeLElement } from "./GestesDeLElement";
import { BarreEnvoi } from "./BarreEnvoi";
import { TranscriptionDuFichier } from "./TranscriptionDuFichier";
import { Abonnes, Boosts, Commentaires, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";

// La page d'un fichier d'un coffre « Docs & fichiers », d'après la v1
// (uploads/show) : les fichiers voisins du dossier, le nom, l'auteur et la
// date, « Télécharger », l'aperçu (image, PDF, audio, vidéo), le type, la
// taille, la légende et les notes, « Renommer ou annoter », « Remplacer par
// une nouvelle version », les versions d'avant, les boosts, les abonnés et le
// fil. Les liens de fichier sont signés et expirent : la page les relit.
// Chaque commentaire a son menu ••• (modifier, réagir, signet, lien, corbeille).
// La transcription d'un fichier audio (lancer, suivre, relancer, retranscrire) a son
// bloc ; booster et clore les commentaires viennent du fil (déplacer, copier,
// lien public et historique, de `GestesDeLElement`).

const NOM_MANQUANT = "Donne un nom à ce fichier.";
const refusFichier = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "title_required":
      return NOM_MANQUANT;
    case "notes_not_editable":
      return "Les notes de ce fichier portent des pièces jointes : modifie-les dans l'ancienne version.";
    case "too_large":
      return `Ce fichier dépasse ${tailleLisible(TAILLE_MAX_FICHIER_PROJET)}, le maximum pour un fichier du projet. Choisis-en un plus léger.`;
    case "upload_failed":
    case "upload_incomplete":
      return "L'envoi du fichier a échoué. Réessaie.";
    default:
      return defaut;
  }
};

export function Fichier() {
  const { id, uploadId } = useParams();
  const projetId = Number(id);
  const fichierId = Number(uploadId);
  const valide = [projetId, fichierId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useFichierDuProjet(projetId, fichierId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  const [texte, setTexte] = useState("");
  // Le commentaire en cours appartient à CE fichier : passer au voisin le vide.
  useEffect(() => setTexte(""), [fichierId]);

  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  const marquerLu = useMarquerDocumentLu();
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.fichier.id) return;
    marque.current = donnees.fichier.id;
    marquerLu.mutate({ id: donnees.fichier.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Arriver sur un fichier, par un lien, par l'adresse ou par la flèche d'un
  // voisin, pose le focus sur son titre dès qu'il est là, une fois par fichier.
  const pret = donnees?.fichier.id === fichierId || introuvable || requete.isError;
  const focusPose = useRef<number | null>(null);
  useEffect(() => {
    if (!pret || focusPose.current === fichierId) return;
    focusPose.current = fichierId;
    titre.current?.focus();
  }, [pret, fichierId]);
  const retour = donnees ? lienDuDossier(projetId, donnees.dossier.id) : `/projets/${projetId}/documents`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link to={retour} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          <span className="[overflow-wrap:anywhere]">{donnees ? donnees.dossier.title : "Documents"}</span>
        </Link>
        {donnees && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>

      <p role="status" className="sr-only">
        {annonce}
      </p>

      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Fichier introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Ce fichier est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valide ? `/projets/${projetId}/documents` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
              {valide ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
          {valide && (
            <p className="m-0">
              <a href={ouvrirFichierAncienneVersion(fichierId)} className={lienDiscret}>
                Ouvrir dans l'ancienne version
              </a>
            </p>
          )}
        </>
      ) : donnees ? (
        <Page key={donnees.fichier.id} donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Fichier
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le fichier.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement du fichier…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: FichierDuProjet;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { fichier, projet, voisins } = donnees;
  const auteur = fichier.auteur?.name ?? "Quelqu'un";
  const cible: Cible = {
    ...donnees,
    genre: "fichier",
    recordingId: fichier.id,
    cles: [projectUploadKey(projet.id, fichier.id), ...LISTES_DOCUMENTS],
  };
  return (
    <>
      {(voisins.precedent || voisins.suivant) && (
        <nav aria-label="Fichiers voisins du dossier" className="flex flex-wrap items-center justify-between gap-2 text-sm">
          {voisins.precedent ? (
            <Link
              to={lienDuFichier(projet.id, voisins.precedent.id)}
              className={`inline-flex min-h-11 min-w-0 items-center gap-1 text-loam-700 hover:text-brand-700 ${focus}`}
            >
              <span aria-hidden="true">‹</span>
              <span className="font-bold">Précédent</span>
              <span className="min-w-0 truncate text-loam-600">{voisins.precedent.title}</span>
            </Link>
          ) : (
            <span />
          )}
          {voisins.suivant && (
            <Link
              to={lienDuFichier(projet.id, voisins.suivant.id)}
              className={`inline-flex min-h-11 min-w-0 items-center gap-1 text-loam-700 hover:text-brand-700 ${focus}`}
            >
              <span className="min-w-0 truncate text-loam-600">{voisins.suivant.title}</span>
              <span className="font-bold">Suivant</span>
              <span aria-hidden="true">›</span>
            </Link>
          )}
        </nav>
      )}

      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        {fichier.status === "archived" && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>
          </p>
        )}
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1 basis-60">
            <h1
              ref={titre}
              tabIndex={-1}
              className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-loam-900 [overflow-wrap:anywhere] focus:outline-none"
            >
              {fichier.title}
            </h1>
            <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-loam-600">
              <span aria-hidden="true">
                <Avatar name={auteur} size={28} />
              </span>
              <span className="[overflow-wrap:anywhere]">
                Envoyé par <span className="font-bold text-loam-800">{auteur}</span> ·{" "}
                <time dateTime={fichier.created_at}>{dateEtHeure(fichier.created_at)}</time>
              </span>
            </p>
          </div>
          {fichier.file?.download_url && (
            <a href={fichier.file.download_url} download={fichier.file.filename} className={`${bouton} bg-brand-600 text-white`}>
              Télécharger <span className="sr-only">{fichier.file.filename}</span>
            </a>
          )}
        </div>

        <Apercu fichier={fichier} />

        {fichier.file && (
          <dl className="m-0 mt-4 grid grid-cols-1 gap-x-6 text-sm sm:grid-cols-2">
            <div className="flex justify-between gap-2 border-b border-loam-100 py-2">
              <dt className="text-loam-600">Type</dt>
              <dd className="m-0 min-w-0 font-bold text-loam-800 [overflow-wrap:anywhere]">{fichier.file.content_type}</dd>
            </div>
            <div className="flex justify-between gap-2 border-b border-loam-100 py-2">
              <dt className="text-loam-600">Taille</dt>
              <dd className="m-0 font-bold text-loam-800">{tailleLisible(fichier.file.byte_size)}</dd>
            </div>
            {fichier.caption && (
              <div className="flex justify-between gap-2 border-b border-loam-100 py-2 sm:col-span-2">
                <dt className="text-loam-600">Légende</dt>
                <dd className="m-0 min-w-0 font-bold text-loam-800 [overflow-wrap:anywhere]">{fichier.caption}</dd>
              </div>
            )}
          </dl>
        )}

        {fichier.notes_html && <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: fichier.notes_html }} />}

        {fichier.transcribable && (
          <TranscriptionDuFichier projetId={projet.id} uploadId={fichier.id} hubId={projet.hub_id} writable={projet.writable} annoncer={annoncer} />
        )}

        <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />

        <Abonnes cible={cible} annoncer={annoncer} />
      </article>

      {projet.writable && <Gestes donnees={donnees} titre={titre} annoncer={annoncer} />}

      {projet.writable && donnees.edit && <Annoter donnees={donnees} edit={donnees.edit} annoncer={annoncer} />}

      {projet.writable && <Remplacer donnees={donnees} annoncer={annoncer} />}

      <Versions versions={donnees.versions} />

      <GestesDeLElement recordingId={fichier.id} hubId={projet.hub_id} annoncer={annoncer} nom="ce fichier" />

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

// L'aperçu de la v1 : une image, un PDF, un lecteur audio ou vidéo ; sinon
// « Aperçu indisponible ». Le lien inline est signé comme le téléchargement.
function Apercu({ fichier }: { fichier: FichierDuProjet["fichier"] }) {
  const cadre = "mt-5 flex min-h-48 items-center justify-center overflow-hidden rounded-xl border border-loam-200 bg-loam-50 p-3";
  const f = fichier.file;
  const src = f?.preview_url ?? null;
  const type = f?.content_type ?? "";
  if (!f) return <p className={`${cadre} m-0 text-loam-600`}>Aucun fichier.</p>;
  if (!src) return <p className={`${cadre} m-0 text-loam-600`}>Aperçu indisponible.</p>;
  if (type.startsWith("image/"))
    return (
      <div className={cadre}>
        <img src={src} alt={fichier.title} className="h-auto max-h-[32rem] w-auto max-w-full rounded-lg object-contain" />
      </div>
    );
  if (type === "application/pdf")
    return (
      <div className={cadre}>
        <embed src={src} type="application/pdf" title={fichier.title} className="h-[32rem] w-full" />
      </div>
    );
  if (type.startsWith("audio/") || type.startsWith("video/"))
    return (
      <div className={cadre}>
        <LecteurMedia genre={type.startsWith("audio/") ? "audio" : "video"} src={src} titre={fichier.title} />
      </div>
    );
  return <p className={`${cadre} m-0 text-loam-600`}>Aperçu indisponible.</p>;
}

// La vitesse de lecture de la v1 (#1260) : ×1, ×1,5 ou ×2, posée sur l'élément vivant sans couper le son,
// et gardée pour toute l'app (une seule clé : qui écoute ses notes vocales à ×2 les écoute toutes à ×2).
// `localStorage` est toujours sous try/catch : en navigation privée, il peut jeter.
const CLE_VITESSE = "terranova:playback-rate";
const VITESSES = [
  { taux: 1, libelle: "×1", nom: "Vitesse 1 fois" },
  { taux: 1.5, libelle: "×1,5", nom: "Vitesse 1,5 fois" },
  { taux: 2, libelle: "×2", nom: "Vitesse 2 fois" },
];
function vitesseMemorisee(): number {
  try {
    const taux = parseFloat(window.localStorage.getItem(CLE_VITESSE) ?? "");
    return VITESSES.some((v) => v.taux === taux) ? taux : 1;
  } catch {
    return 1;
  }
}

function LecteurMedia({ genre, src, titre }: { genre: "audio" | "video"; src: string; titre: string }) {
  const media = useRef<HTMLMediaElement>(null);
  const [taux, setTaux] = useState(vitesseMemorisee);
  useEffect(() => {
    if (!media.current) return;
    media.current.playbackRate = taux;
    // `defaultPlaybackRate` tient le cap si le navigateur recharge la source.
    media.current.defaultPlaybackRate = taux;
  }, [taux, src]);
  const choisir = (t: number) => {
    setTaux(t);
    try {
      window.localStorage.setItem(CLE_VITESSE, String(t));
    } catch {
      // Navigation privée : la vitesse vaut pour cette page, et c'est tout.
    }
  };
  return (
    <div className="w-full">
      {genre === "audio" ? (
        <audio ref={media as React.RefObject<HTMLAudioElement>} controls preload="metadata" src={src} aria-label={`Écouter ${titre}`} className="w-full" />
      ) : (
        <video
          ref={media as React.RefObject<HTMLVideoElement>}
          controls
          playsInline
          preload="metadata"
          src={src}
          aria-label={`Regarder ${titre}`}
          className="mx-auto max-h-[32rem] w-full rounded-lg bg-black"
        />
      )}
      <div role="group" aria-label="Vitesse de lecture" className="mt-3 flex flex-wrap items-center justify-center gap-2 print:hidden">
        <span className="text-sm text-loam-600" aria-hidden="true">
          Vitesse de lecture
        </span>
        <div className="inline-flex items-center overflow-hidden rounded-full border border-loam-200 bg-white">
          {VITESSES.map((v) => (
            <button
              key={v.taux}
              type="button"
              aria-pressed={taux === v.taux}
              aria-label={v.nom}
              onClick={() => choisir(v.taux)}
              className={`inline-flex min-h-11 min-w-11 items-center justify-center px-3 text-sm font-semibold hover:bg-loam-50 focus-visible:outline-offset-[-3px] ${
                taux === v.taux
                  ? "bg-brand-600 text-white hover:bg-brand-600 focus-visible:outline-2 focus-visible:outline-white"
                  : `text-loam-700 ${focus}`
              }`}
            >
              {v.libelle}
            </button>
          ))}
        </div>
      </div>
    </div>
  );
}

// « Renommer ou annoter » : le nom, la légende et les notes, en place. Le
// formulaire se replie ; il s'ouvre au bouton, focus sur le nom.
function Annoter({ donnees, edit, annoncer }: { donnees: FichierDuProjet; edit: NonNullable<FichierDuProjet["edit"]>; annoncer: Annoncer }) {
  const ids = useId();
  const { projet, fichier } = donnees;
  const modifier = useModifierFichier(projet.id, fichier.id);
  const [ouvert, setOuvert] = useState(false);
  const [nom, setNom] = useState(fichier.title);
  const [legende, setLegende] = useState(fichier.caption ?? "");
  const [initial, setInitial] = useState(edit.notes_source_html ?? "");
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const editeur = useRef<EditeurHandle>(null);
  const champNom = useRef<HTMLInputElement>(null);
  const bascule = useRef<HTMLButtonElement>(null);
  // Le focus part après le rendu qui monte sa cible (le champ à l'ouverture, le
  // bouton « Renommer ou annoter » à la fermeture) : un minuteur partait avant
  // que React ait remonté le bouton, et le focus tombait sur BODY.
  const rendreFocus = useFocusApres();
  const occupe = modifier.isPending;

  const ouvrir = () => {
    setNom(fichier.title);
    setLegende(fichier.caption ?? "");
    setInitial(edit.notes_source_html ?? "");
    setErreur(undefined);
    setAlerte(null);
    setOuvert(true);
    rendreFocus(() => champNom.current);
  };
  const fermer = () => {
    setOuvert(false);
    rendreFocus(() => bascule.current);
  };

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!nom.trim()) {
      setErreur(NOM_MANQUANT);
      setNErreur((n) => n + 1);
      setAlerte(null);
      champNom.current?.focus();
      return;
    }
    setErreur(undefined);
    setAlerte(null);
    const html = edit.notes_editable ? (editeur.current?.html() ?? initial) : undefined;
    modifier.mutate(
      { title: nom.trim(), caption: legende.trim(), notes: html === undefined ? undefined : texteDe(html) ? html : "" },
      {
        onSuccess: () => {
          annoncer("Fichier mis à jour.");
          fermer();
        },
        onError: (err) => setAlerte(refusFichier(err, "Le fichier n'a pas pu être enregistré. Ta saisie est gardée.")),
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3 print:hidden">
      <h2 id={`${ids}-t`} className="sr-only">
        Renommer ou annoter
      </h2>
      {!ouvert ? (
        <p className="m-0">
          <button ref={bascule} type="button" aria-expanded={false} onClick={ouvrir} className={boutonSecondaire}>
            Renommer ou annoter
          </button>
        </p>
      ) : (
        <form noValidate onSubmit={enregistrer} className="flex flex-col gap-4 rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
          <ChampTitre ids={ids} libelle="Nom" titre={nom} setTitre={setNom} erreur={erreur} cle={nErreur} occupe={occupe} champTitre={champNom} />
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-legende`} className={etiquette}>
              Légende
            </label>
            <input id={`${ids}-legende`} type="text" value={legende} onChange={(e) => setLegende(e.target.value)} readOnly={occupe} className={champ} />
          </div>
          {edit.notes_editable ? (
            <Corps ids={ids} editeur={editeur} initial={initial} libelle="Notes" />
          ) : (
            <p className="m-0 rounded-xl border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">
              Les notes de ce fichier portent des pièces jointes : elles se modifient dans l'ancienne version, pour ne pas les perdre.{" "}
              <a href={ouvrirFichierAncienneVersion(fichier.id)} className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}>
                Modifier les notes dans l'ancienne version
              </a>
            </p>
          )}
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
              {occupe ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={fermer} className={lienDiscret}>
              Annuler
            </button>
          </div>
          {alerte && (
            <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
              {alerte}
            </p>
          )}
        </form>
      )}
    </section>
  );
}

// « Remplacer par une nouvelle version » : le fichier actuel passe dans les
// versions, le nouveau prend sa place. L'envoi dit sa progression.
function Remplacer({ donnees, annoncer }: { donnees: FichierDuProjet; annoncer: Annoncer }) {
  const ids = useId();
  const { projet, fichier } = donnees;
  const remplacer = useRemplacerFichier(projet.id, fichier.id);
  const champFichier = useRef<HTMLInputElement>(null);
  const [choisi, setChoisi] = useState<File | null>(null);
  const [progres, setProgres] = useState(0);
  const [preparation, setPreparation] = useState(false);
  const arret = useRef<AbortController | null>(null);
  const [erreur, setErreur] = useState<string | null>(null);
  // Le champ n'est marqué invalide que quand le refus le vise (aucun fichier
  // choisi, fichier trop lourd), pas pour une panne d'envoi ou du serveur.
  const [invalide, setInvalide] = useState(false);
  const [nErreur, setNErreur] = useState(0);
  const rendreFocus = useFocusApres();
  const occupe = remplacer.isPending;

  const echouer = (t: string, duChamp: boolean) => {
    setErreur(t);
    setInvalide(duChamp);
    setNErreur((n) => n + 1);
    rendreFocus(() => champFichier.current);
  };

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!choisi) return echouer("Choisis le fichier qui remplace celui-ci.", true);
    if (choisi.size > TAILLE_MAX_FICHIER_PROJET) return echouer(refusFichier(new ApiError(422, "too_large"), ""), true);
    setErreur(null);
    setInvalide(false);
    setProgres(0);
    setPreparation(true);
    const controle = new AbortController();
    arret.current = controle;
    remplacer.mutate(
      { fichier: choisi, hubId: projet.hub_id, progres: setProgres, etape: (t) => setPreparation(t === "empreinte"), signal: controle.signal },
      {
        onSuccess: () => {
          setChoisi(null);
          if (champFichier.current) champFichier.current.value = "";
          annoncer("Nouvelle version enregistrée. L'ancienne est gardée dans les versions.");
        },
        onError: (err) => {
          if (controle.signal.aborted) {
            annoncer("Envoi annulé. Le fichier actuel n'a pas changé.");
            return rendreFocus(() => champFichier.current);
          }
          echouer(refusFichier(err, "La nouvelle version n'a pas pu être enregistrée."), err instanceof ApiError && err.code === "too_large");
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-2 print:hidden rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
      <h2 id={`${ids}-t`} className="m-0 text-lg font-black text-brand-800">
        Remplacer par une nouvelle version
      </h2>
      <p id={`${ids}-aide`} className={aide}>
        Le fichier actuel reste téléchargeable dans les versions. {tailleLisible(TAILLE_MAX_FICHIER_PROJET)} au plus.
      </p>
      <form noValidate onSubmit={envoyer} className="flex flex-wrap items-center gap-3">
        <label htmlFor={`${ids}-fichier`} className="sr-only">
          Nouvelle version
        </label>
        <input
          ref={champFichier}
          id={`${ids}-fichier`}
          type="file"
          // aria-disabled plutôt que disabled : le champ reste focalisable et
          // lu pendant l'envoi ; la garde empêche d'ouvrir le sélecteur.
          aria-disabled={occupe || undefined}
          onClick={(e) => {
            if (occupe) e.preventDefault();
          }}
          onDrop={(e) => {
            if (occupe) e.preventDefault();
          }}
          onChange={(e) => {
            if (occupe) return;
            setChoisi(e.target.files?.[0] ?? null);
          }}
          aria-invalid={erreur && invalide ? true : undefined}
          aria-describedby={erreur ? `${ids}-erreur ${ids}-aide` : `${ids}-aide`}
          className={`min-h-11 max-w-full text-sm ${focus}`}
        />
        <button type="submit" aria-disabled={occupe || undefined} className={boutonSecondaire}>
          {occupe ? "Envoi…" : "Remplacer"}
        </button>
        {occupe && (
          <button type="button" onClick={() => arret.current?.abort()} className={boutonSecondaire}>
            Annuler l'envoi
          </button>
        )}
      </form>
      {occupe && choisi && <BarreEnvoi nom={choisi.name} fraction={progres} preparation={preparation} annoncer={annoncer} />}
      {erreur && (
        <p key={nErreur} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </section>
  );
}

function Versions({ versions }: { versions: FichierDuProjet["versions"] }) {
  return (
    <section aria-labelledby="t-versions" className="flex flex-col gap-2">
      <h2 id="t-versions" className="m-0 text-lg font-black text-brand-800">
        Versions d'avant ({versions.length})
      </h2>
      {versions.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Aucune version antérieure.</p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {versions.map((v) => (
            <li key={v.id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-loam-200 bg-white px-4 py-2 text-sm">
              <span className="min-w-0 text-loam-700 [overflow-wrap:anywhere]">
                <span className="font-bold text-loam-800">{v.filename ?? "Sans nom"}</span> · {v.auteur?.name ?? "quelqu'un"} ·{" "}
                <time dateTime={v.created_at}>{dateEtHeure(v.created_at)}</time>
              </span>
              {v.file?.download_url && (
                <a
                  href={v.file.download_url}
                  download={v.file.filename}
                  className={`inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`}
                >
                  Télécharger <span className="sr-only">la version {v.filename}</span>
                </a>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// Archiver, restaurer, mettre à la corbeille : le menu ••• de la v1, à plat.
function Gestes({ donnees, titre, annoncer }: { donnees: FichierDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer }) {
  const { projet, fichier, dossier } = donnees;
  const navigate = useNavigate();
  const cles = [projectUploadKey(projet.id, fichier.id), ...LISTES_DOCUMENTS];
  const archiver = useArchiverRecording(fichier.id, cles);
  const corbeille = useCorbeilleRecording(fichier.id, projectUploadKey(projet.id, fichier.id), LISTES_DOCUMENTS);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const rendreFocus = useFocusApres();
  const occupe = archiver.isPending || corbeille.isPending;
  const archive = fichier.status === "archived";

  const echec = (e: unknown, defaut: string) => {
    if (e instanceof ApiError && e.code === "read_only_project") {
      annoncer("Tu lis ce projet sans pouvoir y écrire.");
      rendreFocus(() => titre.current);
      return;
    }
    setErreur(defaut);
    setNErreur((n) => n + 1);
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le fichier" className="print:hidden m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button
            type="button"
            aria-disabled={occupe || undefined}
            onClick={() => {
              if (occupe) return;
              archiver.mutate(
                { hubId: projet.hub_id, archiver: !archive },
                {
                  onSuccess: () => {
                    setErreur(null);
                    annoncer(archive ? "Fichier restauré." : "Fichier archivé.");
                  },
                  onError: (e) => echec(e, archive ? "Le fichier n'a pas pu être restauré." : "Le fichier n'a pas pu être archivé."),
                },
              );
            }}
            className={boutonSecondaire}
          >
            {archive ? "Restaurer" : "Archiver"}
          </button>
        </li>
        <li>
          <button
            ref={declencheur}
            type="button"
            aria-expanded={confirmer}
            onClick={() => setConfirmer(true)}
            className={`${bouton} bg-white text-red-800 ring-1 ring-inset ring-red-200`}
          >
            Mettre à la corbeille
          </button>
        </li>
      </ul>
      {confirmer && (
        <ConfirmationEnLigne
          texte="Mettre ce fichier à la corbeille ?"
          libelle="Mettre à la corbeille"
          nommeeParLaQuestion
          danger
          envoi={corbeille.isPending}
          onConfirmer={() =>
            corbeille.mutate(projet.hub_id, {
              onSuccess: () => navigate(lienDuDossier(projet.id, dossier.id), { state: { annonce: "Fichier mis à la corbeille." } }),
              onError: (e) => {
                setConfirmer(false);
                echec(e, "Le fichier n'a pas pu être mis à la corbeille.");
                rendreFocus(() => declencheur.current);
              },
            })
          }
          onAnnuler={() => {
            setConfirmer(false);
            rendreFocus(() => declencheur.current);
          }}
        />
      )}
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}
