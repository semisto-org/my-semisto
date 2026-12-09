import { useCallback, useEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  LISTES_DOCUMENTS,
  lienDuDocument,
  lienDuDossier,
  projectDocumentKey,
  useDocumentDuProjet,
  useMarquerDocumentLu,
  type DocumentDuProjet,
} from "../../api/projectDocument";
import { useArchiverRecording, useCorbeilleRecording } from "../../api/recordingThread";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { boutonSecondaire, bouton, focus, lienDiscret } from "./ecriture";
import { GestesDeLElement } from "./GestesDeLElement";
import { Abonnes, Boosts, Commentaires, corpsRiche, dateEtHeure, type Annoncer, type Cible } from "./FilDuRecording";

// La page d'un document d'un coffre « Docs & fichiers », d'après la v1
// (documents/show) : le titre, l'auteur et la date, le corps riche, l'historique
// des versions, les boosts, les abonnés et le fil de commentaires. Dans un
// projet où l'on écrit, tout le monde peut le modifier (un document se corrige
// à plusieurs, comme en v1), l'archiver ou le mettre à la corbeille. Déplacer,
// copier, mettre en avant, lien public et historique viennent de
// `GestesDeLElement` (partagé) ; booster et clore les commentaires viennent du fil,
// et chaque commentaire a son menu ••• (modifier, réagir, signet, lien, corbeille) ;
// les notes vocales restent dans l'ancienne version (le lien n'apparaît que s'il y en a une).

export function Document() {
  const { id, documentId } = useParams();
  const projetId = Number(id);
  const docId = Number(documentId);
  const valide = [projetId, docId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useDocumentDuProjet(projetId, docId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const [annonce, setAnnonce] = useState("");
  // Le commentaire en cours vit ici : un rechargement raté ne l'efface pas.
  const [texte, setTexte] = useState("");

  // Vider avant de reposer : la même phrase deux fois de suite est relue.
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer: Annoncer = useCallback((t) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // « Document publié. », « Document mis à jour. » : dit à l'arrivée, focus au titre.
  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);

  // Ouvrir le document le marque lu, une fois par document affiché.
  const marquerLu = useMarquerDocumentLu();
  const marque = useRef<number | null>(null);
  useEffect(() => {
    if (!donnees || marque.current === donnees.document.id) return;
    marque.current = donnees.document.id;
    marquerLu.mutate({ id: donnees.document.id, hubId: donnees.projet.hub_id });
  }, [donnees, marquerLu]);

  // Des données déjà là restent affichées si un rechargement échoue.
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Arriver sur la page, par un lien comme par l'adresse, pose le focus sur
  // son titre dès qu'il est là (chargé, introuvable ou en échec), une fois.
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
            Document introuvable
          </h1>
          <p className="m-0 text-loam-700">
            Ce document est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valide ? `/projets/${projetId}/documents` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
              {valide ? "Voir les documents du projet" : "Voir les projets"}
            </Link>
          </p>
          {valide && (
            <p className="m-0">
              <a href={ouvrirRecording(docId)} className={lienDiscret}>
                Ouvrir dans l'ancienne version
              </a>
            </p>
          )}
        </>
      ) : donnees ? (
        <Page donnees={donnees} titre={titre} annoncer={annoncer} texte={texte} setTexte={setTexte} />
      ) : requete.isError ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
            Document
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le document.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-loam-500">
          Chargement du document…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  donnees: DocumentDuProjet;
  titre: React.RefObject<HTMLHeadingElement | null>;
  annoncer: Annoncer;
  texte: string;
  setTexte: (t: string) => void;
};

function Page({ donnees, titre, annoncer, texte, setTexte }: PropsPage) {
  const { document: doc } = donnees;
  const auteur = doc.auteur?.name ?? "Quelqu'un";
  const cible: Cible = {
    ...donnees,
    genre: "document",
    recordingId: doc.id,
    cles: [projectDocumentKey(donnees.projet.id, doc.id), ...LISTES_DOCUMENTS],
  };
  return (
    <>
      <article className="rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7">
        {doc.status === "archived" && (
          <p className="m-0 mb-2">
            <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Archivé</span>
          </p>
        )}
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-loam-900 [overflow-wrap:anywhere] focus:outline-none"
        >
          {doc.title}
        </h1>
        <p className="m-0 mt-2 flex flex-wrap items-center gap-2 text-sm text-loam-600">
          <span aria-hidden="true">
            <Avatar name={auteur} size={28} />
          </span>
          <span className="[overflow-wrap:anywhere]">
            <span className="font-bold text-loam-800">{auteur}</span> · <time dateTime={doc.created_at}>{dateEtHeure(doc.created_at)}</time>
          </span>
        </p>

        {doc.body_html ? (
          <div className={`${corpsRiche} mt-4`} dangerouslySetInnerHTML={{ __html: doc.body_html }} />
        ) : (
          <p className="m-0 mt-4 italic text-loam-500">Ce document n'a pas de texte.</p>
        )}
        {doc.note_vocale && <p className="m-0 mt-3 text-sm text-loam-700">Ce document porte une note vocale : écoute-la dans l'ancienne version.</p>}

        <Boosts boosts={donnees.boosts} cible={cible} annoncer={annoncer} />

        <Abonnes cible={cible} annoncer={annoncer} />
      </article>

      {donnees.projet.writable && <Gestes donnees={donnees} titre={titre} annoncer={annoncer} />}

      {donnees.versions.length > 0 && <Historique versions={donnees.versions} />}

      <GestesDeLElement recordingId={doc.id} hubId={donnees.projet.hub_id} annoncer={annoncer} nom="ce document" />

      <p className="m-0 flex justify-end">
        <a href={ouvrirRecording(doc.id)} className={lienDiscret}>
          Ouvrir dans l'ancienne version : modifier ou retirer un commentaire, y réagir, notes vocales, références
        </a>
      </p>

      <Commentaires cible={cible} annoncer={annoncer} texte={texte} setTexte={setTexte} />
    </>
  );
}

// « Historique » de la v1 : les versions d'avant, la plus récente d'abord, chacune
// repliée sous son auteur et sa date.
function Historique({ versions }: { versions: DocumentDuProjet["versions"] }) {
  return (
    <section aria-labelledby="t-historique" className="flex flex-col gap-2">
      <h2 id="t-historique" className="m-0 text-lg font-black text-brand-800">
        Historique ({versions.length})
      </h2>
      <ul className="m-0 flex list-none flex-col gap-2 p-0">
        {versions.map((v) => (
          <li key={v.id}>
            <details className="rounded-xl border border-loam-200 bg-white">
              <summary className={`flex min-h-11 cursor-pointer flex-wrap items-center gap-x-2 px-4 py-2 text-sm text-loam-700 ${focus}`}>
                <span>
                  Version de <span className="font-bold text-loam-800 [overflow-wrap:anywhere]">{v.auteur?.name ?? "quelqu'un"}</span>, le{" "}
                  <time dateTime={v.created_at}>{dateEtHeure(v.created_at)}</time>
                </span>
              </summary>
              <div className={`${corpsRiche} border-t border-loam-200 px-4 pb-3`} dangerouslySetInnerHTML={{ __html: v.body_html }} />
            </details>
          </li>
        ))}
      </ul>
    </section>
  );
}

// Les gestes du menu ••• de la v1, à plat : chacun dit son résultat au lecteur
// d'écran. Un refus qui retire les gestes (projet passé en lecture seule entre
// deux clics) rend le focus au titre du document.
function Gestes({ donnees, titre, annoncer }: { donnees: DocumentDuProjet; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: Annoncer }) {
  const { projet, document: doc, dossier } = donnees;
  const navigate = useNavigate();
  const cles = [projectDocumentKey(projet.id, doc.id), ...LISTES_DOCUMENTS];
  const archiver = useArchiverRecording(doc.id, cles);
  const corbeille = useCorbeilleRecording(doc.id, projectDocumentKey(projet.id, doc.id), LISTES_DOCUMENTS);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const occupe = archiver.isPending || corbeille.isPending;
  const archive = doc.status === "archived";

  const echec = (e: unknown, defaut: string) => {
    if (e instanceof ApiError && e.code === "read_only_project") {
      // La page rechargée n'a plus de gestes (ni d'alerte ici) : la phrase passe
      // par la zone d'annonce, et le focus ne reste pas sur un bouton parti.
      annoncer("Tu lis ce projet sans pouvoir y écrire.");
      window.setTimeout(() => titre.current?.focus());
      return;
    }
    setErreur(defaut);
    setNErreur((n) => n + 1);
  };
  const reussi = (t: string) => {
    setErreur(null);
    annoncer(t);
  };

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur le document" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {donnees.edit && (
          <li>
            <Link to={`${lienDuDocument(projet.id, doc.id)}/modifier`} className={boutonSecondaire}>
              Modifier
            </Link>
          </li>
        )}
        <li>
          <button
            type="button"
            aria-disabled={occupe || undefined}
            onClick={() => {
              if (occupe) return;
              archiver.mutate(
                { hubId: projet.hub_id, archiver: !archive },
                {
                  onSuccess: () => reussi(archive ? "Document restauré." : "Document archivé."),
                  onError: (e) => echec(e, archive ? "Le document n'a pas pu être restauré." : "Le document n'a pas pu être archivé."),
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
          texte="Mettre ce document à la corbeille ?"
          libelle="Mettre à la corbeille"
          nommeeParLaQuestion
          danger
          envoi={corbeille.isPending}
          onConfirmer={() =>
            corbeille.mutate(projet.hub_id, {
              onSuccess: () => navigate(lienDuDossier(projet.id, dossier.id), { state: { annonce: "Document mis à la corbeille." } }),
              onError: (e) => {
                setConfirmer(false);
                echec(e, "Le document n'a pas pu être mis à la corbeille.");
                window.setTimeout(() => declencheur.current?.focus());
              },
            })
          }
          onAnnuler={() => {
            setConfirmer(false);
            window.setTimeout(() => declencheur.current?.focus());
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
