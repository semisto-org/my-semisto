import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  lienDuDocument,
  lienDuDossier,
  useComposeurDocument,
  useDocumentDuProjet,
  useEcrireDocument,
  useModifierDocument,
  type ComposeurDocument,
  type DocumentDuProjet,
  type NouveauDocument as Envoi,
} from "../../api/projectDocument";
import { champDateHeure } from "../../lib/dates";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide, texteDe } from "../messagerie/riche";
import { envoyerFichier } from "../../api/envoiDirect";
import { ChampNoteVocale, useNoteDuCorps } from "./NoteVocaleDuCorps";
import {
  ChampProgrammation,
  ChampTitre,
  Chargement,
  ChoixNotification,
  Corps,
  DATE_MANQUANTE,
  Entete,
  Introuvable,
  bouton,
  boutonSecondaire,
  carte,
  corpsManquant,
  datePublication,
  focus,
  lienDiscret,
  refusDeLaNote,
  refusServeur,
  titreManquant,
  useAlerte,
  type Erreurs,
  type ModeNotification,
} from "./ecriture";

// « Nouveau document » et « Modifier » d'un coffre « Docs & fichiers », d'après
// la v1 (documents/new et documents/edit) : le titre, le corps dans l'éditeur
// riche de l'app, puis, pour un nouveau document, « En publiant, prévenir… ».
// Publier, enregistrer le brouillon ou programmer la publication, comme en v1.
// La note vocale du corps (enregistrer, réécouter, retirer) part avec « Publier » (un
// brouillon ne la garde pas, comme en v1). Les fichiers se joignent dans l'éditeur ; un document dont le corps porte une pièce
// d'une autre nature garde son corps hors de l'éditeur (le titre se modifie quand même, le texte dans l'ancienne version).
// La v1 redirige ici (`RedirectionReact`), sauf pour une session Academy ; sa page « Modifier » reste servie pour une
// note vocale ou une pièce que l'éditeur ne garde pas. Chaque modification garde la version d'avant dans l'historique du document.

export function NouveauDocument() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const dossierDemande = params.get("dossier");
  // « Continuer la rédaction » : mon brouillon rouvert ici (`?brouillon=`).
  const brouillonDemande = params.get("brouillon");
  const requete = useComposeurDocument(projetId, dossierDemande, brouillonDemande);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = c ? lienDuDossier(projetId, c.vault.id) : `/projets/${projetId}/documents`;

  const refus = requete.error instanceof ApiError ? requete.error : null;
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projets/${projetId}/documents` : "/projets"}
          lienLibelle={valide ? "Voir les documents du projet" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y publier de document."
              : brouillonDemande
                ? "Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé."
                : "Ce dossier est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.vault.title} projet={c.project.name} titre={c.draft ? "Reprendre le brouillon" : "Nouveau document"} h1={h1} />
          <FormulaireNouveau projetId={projetId} retour={retour} composeur={c} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Documents" titre="Nouveau document" h1={h1} />
          <Chargement texte="Chargement du composeur…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function FormulaireNouveau({ projetId, retour, composeur }: { projetId: number; retour: string; composeur: ComposeurDocument }) {
  const ids = useId();
  const navigate = useNavigate();
  const ecrire = useEcrireDocument(projetId);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const champDate = useRef<HTMLInputElement>(null);
  // Un brouillon rouvert remplit le formulaire avec ce qu'il a retenu.
  const b = composeur.draft;
  const [titre, setTitre] = useState(b?.title ?? "");
  const [corps, setCorps] = useState(b?.body ?? "");
  const [mode, setMode] = useState<ModeNotification>(b?.notify_mode ?? "subscribers");
  const [choisis, setChoisis] = useState<number[]>(b?.notify_user_ids ?? []);
  const [date, setDate] = useState(b?.publish_at ? champDateHeure(b.publish_at, b.time_zone) : "");
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [enCours, setEnCours] = useState<Envoi["action"] | null>(null);
  const noteVocale = useNoteDuCorps(composeur.project.hub_id, "document");
  const occupe = ecrire.isPending;

  const envoyer = (action: Envoi["action"]) => {
    if (occupe) return;
    const html = editeur.current?.html() ?? corps;
    const vide = !texteDe(html);
    const e: Erreurs = {};
    if (action === "publish" && !titre.trim()) e.titre = titreManquant("document");
    if (action !== "publish" && vide) e.corps = corpsManquant("document");
    if (action === "schedule" && !date) e.date = DATE_MANQUANTE;
    // Les erreurs d'une tentative précédente partent dès que les contrôles
    // passent : un refus du serveur ne redit jamais un titre déjà corrigé.
    setErreurs(e);
    if (Object.keys(e).length > 0) setNErreurs((n) => n + 1);
    setAlerte(null);
    noteVocale.setRefus(null);
    if (e.titre) return champTitre.current?.focus();
    if (e.corps) return editeur.current?.focus();
    if (e.date) return champDate.current?.focus();
    if (editeur.current?.enCours()) return setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    if (noteVocale.attente) return setAlerte(noteVocale.attente);
    if (action !== "publish" && noteVocale.signedId) {
      return setAlerte("Une note vocale ne se garde pas dans un brouillon : publie le document, ou retire la note.");
    }

    setEnCours(action);
    ecrire.mutate(
      {
        vaultId: composeur.vault.id,
        title: titre.trim(),
        body: vide ? "" : html,
        notify: mode,
        notifyUserIds: choisis,
        action,
        publishAt: date,
        draftId: b?.id,
        noteVocale: noteVocale.signedId,
      },
      {
        onSuccess: (r) => {
          if (action === "publish" && r.document) {
            navigate(lienDuDocument(projetId, r.document.id), { state: { annonce: "Document publié." } });
          } else {
            navigate(retour, {
              state: { annonce: action === "schedule" ? `Publication programmée pour le ${datePublication(date)}.` : "Brouillon enregistré." },
            });
          }
        },
        onError: (err) => {
          setEnCours(null);
          const defaut =
            action === "publish" ? "Le document n'a pas pu être publié. Ton texte est gardé." : "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.";
          // Une date passée est l'erreur d'un champ : elle se dit sur lui.
          if (err instanceof ApiError && err.code === "publish_at_past") {
            setErreurs({ date: refusServeur(err, defaut, "document") });
            setNErreurs((n) => n + 1);
            champDate.current?.focus();
            return;
          }
          if (refusDeLaNote(err)) return noteVocale.setRefus(refusServeur(err, defaut, "document"));
          setAlerte(refusServeur(err, defaut, "document"));
        },
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        envoyer("publish");
      }}
      className={`${carte} flex flex-col gap-5`}
    >
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurs.titre} cle={nErreurs} occupe={occupe} champTitre={champTitre} />
      <Corps
        ids={ids}
        editeur={editeur}
        initial={b?.body ?? ""}
        libelle="Document"
        erreur={erreurs.corps}
        cle={nErreurs}
        onChange={setCorps}
        televerser={(f) => envoyerFichier(f, { hubId: composeur.project.hub_id })}
      />
      <ChampNoteVocale etat={noteVocale} genre="document" publicationSeule />

      <ChoixNotification
        ids={ids}
        abonnes={composeur.subscribers}
        personnes={composeur.people}
        mode={mode}
        setMode={setMode}
        choisis={choisis}
        setChoisis={setChoisis}
      />

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {enCours === "publish" ? "Publication…" : "Publier"}
          </button>
          <button type="button" onClick={() => envoyer("draft")} aria-disabled={occupe || undefined} className={boutonSecondaire}>
            {enCours === "draft" ? "Enregistrement…" : "Enregistrer le brouillon"}
          </button>
          <Link to={retour} className={lienDiscret}>
            Annuler
          </Link>
        </div>
        <ChampProgrammation
          ids={ids}
          genre="document"
          date={date}
          setDate={setDate}
          erreur={erreurs.date}
          cle={nErreurs}
          occupe={occupe}
          enCours={enCours === "schedule"}
          champDate={champDate}
          programmer={() => envoyer("schedule")}
        />
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
            {alerte}
          </p>
        )}
      </div>
    </form>
  );
}

export function ModifierDocument() {
  const { id, documentId } = useParams();
  const projetId = Number(id);
  const docId = Number(documentId);
  const valide = [projetId, docId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useDocumentDuProjet(projetId, docId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = requete.data;
  const pageDuDocument = lienDuDocument(projetId, docId);

  const introuvable = !valide || (!d && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {introuvable ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projets/${projetId}/documents` : "/projets"}
          lienLibelle={valide ? "Voir les documents du projet" : "Voir les projets"}
          texte="Ce document est introuvable, ou tu n'y as pas accès."
        />
      ) : d ? (
        <>
          <Entete retour={pageDuDocument} retourLibelle={d.document.title} projet={d.projet.name} titre="Modifier le document" h1={h1} />
          {d.edit ? (
            <FormulaireModifier projetId={projetId} documentId={docId} donnees={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-loam-700">
              Tu lis ce projet sans pouvoir y écrire.{" "}
              <Link to={pageDuDocument} className={`font-bold text-brand-700 underline ${focus}`}>
                Revenir au document
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Entete retour={pageDuDocument} retourLibelle="Le document" titre="Modifier le document" h1={h1} />
          <Chargement texte="Chargement du document…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function FormulaireModifier({
  projetId,
  documentId,
  donnees,
  edit,
}: {
  projetId: number;
  documentId: number;
  donnees: DocumentDuProjet;
  edit: NonNullable<DocumentDuProjet["edit"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const modifier = useModifierDocument(projetId, documentId);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  // Le formulaire part du document tel qu'il était à l'ouverture : un
  // rechargement en arrière-plan n'écrase pas la saisie.
  const [titre, setTitre] = useState(donnees.document.title);
  const [initial] = useState(edit.body_source_html ?? "");
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const noteVocale = useNoteDuCorps(donnees.projet.hub_id, "document");
  const occupe = modifier.isPending;
  const pageDuDocument = lienDuDocument(projetId, documentId);

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!titre.trim()) {
      setErreurs({ titre: titreManquant("document") });
      setNErreurs((n) => n + 1);
      setAlerte(null);
      noteVocale.setRefus(null);
      champTitre.current?.focus();
      return;
    }
    setErreurs({});
    setAlerte(null);
    noteVocale.setRefus(null);
    if (editeur.current?.enCours()) {
      setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      return;
    }
    if (noteVocale.attente) {
      setAlerte(noteVocale.attente);
      return;
    }
    const html = edit.body_editable ? (editeur.current?.html() ?? initial) : undefined;
    modifier.mutate(
      { title: titre.trim(), body: html === undefined ? undefined : corpsVide(html) ? "" : html, noteVocale: noteVocale.signedId, retirerNote: noteVocale.retirer },
      {
        onSuccess: () => navigate(pageDuDocument, { state: { annonce: "Document mis à jour." } }),
        onError: (err) =>
          refusDeLaNote(err) ? noteVocale.setRefus(refusServeur(err, "Le document n'a pas pu être enregistré. Ton texte est gardé.", "document")) : setAlerte(refusServeur(err, "Le document n'a pas pu être enregistré. Ton texte est gardé.", "document")),
      },
    );
  };

  return (
    <form noValidate onSubmit={enregistrer} className={`${carte} flex flex-col gap-5`}>
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurs.titre} cle={nErreurs} occupe={occupe} champTitre={champTitre} />
      {edit.body_editable ? (
        <Corps ids={ids} editeur={editeur} initial={initial} libelle="Document" televerser={(f) => envoyerFichier(f, { hubId: donnees.projet.hub_id })} />
      ) : (
        <div className="flex flex-col gap-1 rounded-xl border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">
          <p className="m-0">Ce document porte un contenu que cet éditeur ne sait pas garder : son texte se modifie dans l'ancienne version, pour ne pas le perdre.</p>
          <p className="m-0">
            <a href={`/documents/${documentId}/edit`} className={`font-bold text-brand-700 underline ${focus}`}>
              Modifier le texte dans l'ancienne version
            </a>
          </p>
        </div>
      )}
      <ChampNoteVocale etat={noteVocale} existante={donnees.document.note_vocale} genre="document" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={pageDuDocument} className={lienDiscret}>
          Annuler
        </Link>
      </div>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
          {alerte}
        </p>
      )}
    </form>
  );
}
