import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { projectCloudLinkKey, useLienCloudDuProjet, useModifierLienCloud, type LienCloudDuProjet } from "../../api/projectCloudLink";
import { lienDuDossier, LISTES_DOCUMENTS, useMarquerDocumentLu } from "../../api/projectDocument";
import { useArchiverRecording, useCorbeilleRecording } from "../../api/recordingThread";
import { envoyerFichier } from "../../api/envoiDirect";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { useFocusApres } from "../hub/CadreReglages";
import { ouvrirRecording } from "../../lib/v1";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { bouton, boutonSecondaire, focus, lienDiscret, useAlerte } from "./ecriture";
import { GestesDeLElement } from "./GestesDeLElement";
import { Abonnes, Boosts, Commentaires, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";
import { ADRESSE_MANQUANTE, ChampsDuLien, notesDe, refusLien, type ValeursLien } from "./LienCloudEcrire";

// La page d'un lien cloud d'un coffre « Docs & fichiers », d'après la v1
// (cloud_links/show, ISC-152) : le titre, l'auteur et la date, « Ouvrir le
// lien » (le fichier vit dans le service externe), le service, l'adresse, les
// notes, « Modifier ce lien » (#817), les boosts, les abonnés et le fil. Une
// adresse qui n'est pas web s'écrit sans lien. Booster et clore les commentaires viennent du fil ; déplacer, copier
// et l'historique, de `GestesDeLElement`.

export function LienCloud() {
  const { id, linkId } = useParams();
  const projetId = Number(id);
  const lienId = Number(linkId);
  const valide = [projetId, lienId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useLienCloudDuProjet(projetId, lienId);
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

  const marquerLu = useMarquerDocumentLu();
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.lien.id) return;
    marque.current = donnees.lien.id;
    marquerLu.mutate({ id: donnees.lien.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Arriver sur le lien pose le focus sur son titre dès qu'il est là, une fois.
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const focusPose = useRef(false);
  useEffect(() => {
    if (!pret || focusPose.current) return;
    focusPose.current = true;
    titre.current?.focus();
  }, [pret]);
  const retour = donnees ? lienDuDossier(projetId, donnees.dossier.id) : `/projets/${projetId}/documents`;

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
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
            Lien introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Ce lien est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valide ? `/projets/${projetId}/documents` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
              {valide ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Lien cloud
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le lien.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement du lien…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: LienCloudDuProjet;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { lien, projet } = donnees;
  const auteur = lien.auteur?.name ?? "Quelqu'un";
  const cible: Cible = { ...donnees, genre: "lien", recordingId: lien.id, cles: [projectCloudLinkKey(projet.id, lien.id), ...LISTES_DOCUMENTS] };
  return (
    <>
      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        <p className="m-0 mb-2 flex flex-wrap gap-2">
          <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700">Lien cloud</span>
          {lien.status === "archived" && <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>}
        </p>
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0 flex-1 basis-60">
            <h1
              ref={titre}
              tabIndex={-1}
              className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-loam-900 [overflow-wrap:anywhere] focus:outline-none"
            >
              {lien.title}
            </h1>
            <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-loam-600">
              <span aria-hidden="true">
                <Avatar name={auteur} size={28} />
              </span>
              <span className="[overflow-wrap:anywhere]">
                Ajouté par <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={lien.created_at}>{dateEtHeure(lien.created_at)}</time>
              </span>
            </p>
          </div>
          {lien.url_sure && (
            <a href={lien.url_sure} target="_blank" rel="noopener noreferrer" className={`${bouton} bg-brand-600 text-white`}>
              Ouvrir le lien <span className="sr-only">(nouvel onglet)</span>
            </a>
          )}
        </div>

        <dl className="m-0 mt-4 grid grid-cols-1 text-sm">
          {lien.service_libelle && (
            <div className="flex justify-between gap-2 border-b border-loam-100 py-2">
              <dt className="text-loam-600">Service</dt>
              <dd className="m-0 font-bold text-loam-800">{lien.service_libelle}</dd>
            </div>
          )}
          <div className="flex flex-wrap justify-between gap-2 border-b border-loam-100 py-2">
            <dt className="text-loam-600">Adresse</dt>
            <dd className="m-0 min-w-0 font-bold text-brand-700 [overflow-wrap:anywhere]">
              {lien.url_sure ? (
                <a href={lien.url_sure} target="_blank" rel="noopener noreferrer" className={`underline ${focus}`}>
                  {lien.url} <span className="sr-only">(nouvel onglet)</span>
                </a>
              ) : (
                <span className="text-loam-800">{lien.url}</span>
              )}
            </dd>
          </div>
        </dl>

        {lien.notes_html && <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: lien.notes_html }} />}

        <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />

        <Abonnes cible={cible} annoncer={annoncer} />
      </article>

      {projet.writable && <Gestes donnees={donnees} titre={titre} annoncer={annoncer} />}

      {projet.writable && donnees.edit && <Modifier donnees={donnees} edit={donnees.edit} annoncer={annoncer} />}

      <GestesDeLElement recordingId={lien.id} hubId={projet.hub_id} annoncer={annoncer} nom="ce lien" />

      <p className="m-0 flex justify-end">
        <a href={ouvrirRecording(lien.id)} className={lienDiscret}>
          Ouvrir dans l'ancienne version : modifier ou retirer un commentaire, y réagir, notes vocales, références
        </a>
      </p>

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

// « Modifier ce lien » : l'adresse, le titre, le service et les notes (fichiers joints compris), en place.
// Le formulaire se replie ; il s'ouvre au bouton, focus sur l'adresse, et le
// focus revient au bouton après l'enregistrement.
function Modifier({ donnees, edit, annoncer }: { donnees: LienCloudDuProjet; edit: NonNullable<LienCloudDuProjet["edit"]>; annoncer: Annoncer }) {
  const ids = useId();
  const { projet, lien } = donnees;
  const modifier = useModifierLienCloud(projet.id, lien.id);
  const [ouvert, setOuvert] = useState(false);
  const depart = (): ValeursLien => ({ url: lien.url, title: lien.title, service: lien.service ?? "" });
  const [valeurs, setValeurs] = useState<ValeursLien>(depart);
  const [initial, setInitial] = useState(edit.notes_source_html ?? "");
  const [erreur, setErreur] = useState<string | undefined>();
  const [nErreur, setNErreur] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const editeur = useRef<EditeurHandle>(null);
  const champAdresse = useRef<HTMLInputElement>(null);
  const bascule = useRef<HTMLButtonElement>(null);
  const rendreFocus = useFocusApres();
  const occupe = modifier.isPending;

  const ouvrir = () => {
    setValeurs(depart());
    setInitial(edit.notes_source_html ?? "");
    setErreur(undefined);
    setAlerte(null);
    setOuvert(true);
    rendreFocus(() => champAdresse.current);
  };
  const fermer = () => {
    setOuvert(false);
    rendreFocus(() => bascule.current);
  };
  const refuserAdresse = (t: string) => {
    setErreur(t);
    setNErreur((n) => n + 1);
    rendreFocus(() => champAdresse.current);
  };

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    setAlerte(null);
    if (!valeurs.url.trim()) return refuserAdresse(ADRESSE_MANQUANTE);
    if (edit.notes_editable && editeur.current?.enCours()) {
      setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    setErreur(undefined);
    modifier.mutate(
      {
        url: valeurs.url.trim(),
        title: valeurs.title.trim(),
        service: valeurs.service,
        notes: edit.notes_editable ? notesDe(editeur, initial) : undefined,
      },
      {
        onSuccess: () => {
          annoncer("Lien mis à jour.");
          fermer();
        },
        onError: (err) => {
          const r = refusLien(err, "Le lien n'a pas pu être enregistré. Ta saisie est gardée.");
          if (r.champ) refuserAdresse(r.champ);
          else setAlerte(r.alerte ?? null);
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-t`} className="flex flex-col gap-3">
      <h2 id={`${ids}-t`} className="sr-only">
        Modifier ce lien
      </h2>
      {!ouvert ? (
        <p className="m-0">
          <button ref={bascule} type="button" aria-expanded={false} onClick={ouvrir} className={boutonSecondaire}>
            Modifier ce lien
          </button>
        </p>
      ) : (
        <form noValidate onSubmit={enregistrer} className="flex flex-col gap-4 rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
          <ChampsDuLien
            ids={ids}
            valeurs={valeurs}
            changer={(v) => setValeurs((x) => ({ ...x, ...v }))}
            erreurAdresse={erreur}
            cle={nErreur}
            occupe={occupe}
            champAdresse={champAdresse}
            services={edit.services}
            notes={edit.notes_editable ? { editeur, initial } : null}
            lienV1={`/cloud_links/${lien.id}/edit`}
            televerser={(f) => envoyerFichier(f, { hubId: projet.hub_id })}
          />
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

// Archiver ou restaurer, et la corbeille (après confirmation), par l'API des
// recordings, dans le hub du projet. La corbeille ramène au dossier.
function Gestes({ donnees, titre, annoncer }: { donnees: LienCloudDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer }) {
  const { projet, lien, dossier } = donnees;
  const navigate = useNavigate();
  const cles = [projectCloudLinkKey(projet.id, lien.id), ...LISTES_DOCUMENTS];
  const archiver = useArchiverRecording(lien.id, cles);
  const corbeille = useCorbeilleRecording(lien.id, projectCloudLinkKey(projet.id, lien.id), LISTES_DOCUMENTS);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const rendreFocus = useFocusApres();
  const occupe = archiver.isPending || corbeille.isPending;
  const archive = lien.status === "archived";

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
      <ul aria-label="Gestes sur le lien" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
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
                    annoncer(archive ? "Lien restauré." : "Lien archivé.");
                  },
                  onError: (e) => echec(e, archive ? "Le lien n'a pas pu être restauré." : "Le lien n'a pas pu être archivé."),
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
          texte="Mettre ce lien à la corbeille ?"
          libelle="Mettre à la corbeille"
          nommeeParLaQuestion
          danger
          envoi={corbeille.isPending}
          onConfirmer={() =>
            corbeille.mutate(projet.hub_id, {
              onSuccess: () => navigate(lienDuDossier(projet.id, dossier.id), { state: { annonce: "Lien mis à la corbeille." } }),
              onError: (e) => {
                setConfirmer(false);
                echec(e, "Le lien n'a pas pu être mis à la corbeille.");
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
