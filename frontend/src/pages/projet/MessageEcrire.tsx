import { SearchSelect } from "../../ui/SearchSelect";
import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useComposeurMessage,
  useEcrireMessage,
  useMessageDuProjet,
  useModifierMessage,
  type CategorieProposee,
  type ModeNotification,
  type NouveauMessage as Envoi,
} from "../../api/projectMessage";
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
  carte,
  champ,
  corpsManquant,
  datePublication,
  etiquette,
  focus,
  lienDiscret,
  refusDeLaNote,
  refusServeur,
  titreManquant,
  useAlerte,
  type Erreurs,
} from "./ecriture";

// « Nouveau message » et « Modifier » d'un tableau de messages, d'après la v1
// (messages/new et messages/edit). Le titre, la catégorie choisie dans le
// référentiel du projet, le corps dans l'éditeur riche de l'app, puis, pour un
// nouveau message, « En publiant, prévenir… » (les abonnés du projet, des
// personnes précises ou personne). Publier, enregistrer le brouillon ou
// programmer la publication : les trois gestes de la v1, au même endroit.
// La note vocale du corps (enregistrer, réécouter, retirer) est celle du commentaire ;
// elle part avec « Publier » (un brouillon ne la garde pas, comme en v1). À la correction, les fichiers joints du texte se gardent,
// se joignent (envoi direct) et se retirent ; seul un contenu que l'éditeur ne sait
// pas garder (hors fichiers) renvoie le texte à l'ancienne version, le titre et la
// catégorie se modifiant quand même.

export const NEWS_TITRE = "Une nouvelle pour tous les membres";
export const NEWS_TEXTE =
  "Ce message sera affiché sur l'accueil de tous les membres de l'association dans My Semisto, et leur sera envoyé une seule fois par e-mail dès sa publication. Une correction après publication ne renvoie pas d'e-mail.";

// Titre et catégorie, communs aux deux écrans.
export function TitreEtCategorie({
  ids,
  titre,
  setTitre,
  categorie,
  setCategorie,
  categories,
  erreur,
  cle,
  occupe,
  champTitre,
  cherchable = false,
}: {
  ids: string;
  titre: string;
  setTitre: (t: string) => void;
  categorie: string;
  setCategorie: (c: string) => void;
  categories: CategorieProposee[];
  erreur?: string;
  // Change à chaque tentative refusée : l'alerte du champ est redite.
  cle: number;
  occupe: boolean;
  champTitre: React.RefObject<HTMLInputElement | null>;
  // Liste à recherche (SearchSelect) plutôt que le select natif.
  cherchable?: boolean;
}) {
  const news = categories.find((c) => String(c.id) === categorie)?.news;
  return (
    <>
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreur} cle={cle} occupe={occupe} champTitre={champTitre} />
      <div className="flex flex-col gap-1">
{cherchable ? (
          <SearchSelect
            etiquette="Catégorie"
            etiquetteVisible={etiquette}
            inputId={`${ids}-categorie`}
            describedBy={news ? `${ids}-news` : undefined}
            className="sm:max-w-sm"
            valeur={categorie}
            onChoisir={setCategorie}
            options={[{ valeur: "", libelle: "Sans catégorie" }, ...categories.map((c) => ({ valeur: String(c.id), libelle: c.label }))]}
          />
        ) : (
          <>
                <label htmlFor={`${ids}-categorie`} className={etiquette}>
          Catégorie
        </label>
        <select
          id={`${ids}-categorie`}
          value={categorie}
          onChange={(e) => setCategorie(e.target.value)}
          disabled={occupe}
          aria-describedby={news ? `${ids}-news` : undefined}
          className={`${champ} sm:max-w-sm`}
        >
          <option value="">Sans catégorie</option>
          {categories.map((c) => (
            <option key={c.id} value={c.id}>
              {c.label}
            </option>
          ))}
        </select>
          </>
        )}
        {news && (
          <div id={`${ids}-news`} role="note" className="mt-1 flex gap-3 rounded-xl border border-prune/20 bg-tuile-lavande px-4 py-3 text-sm text-encre-douce">
            <span aria-hidden="true" className="text-lg leading-none">
              📣
            </span>
            <div>
              <p className="m-0 font-bold text-encre">{NEWS_TITRE}</p>
              <p className="m-0 mt-0.5 text-encre-douce">{NEWS_TEXTE}</p>
            </div>
          </div>
        )}
      </div>
    </>
  );
}

export function NouveauMessage() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const tableauDemande = params.get("tableau");
  // « Continuer la rédaction » : mon brouillon rouvert ici (`?brouillon=`).
  const brouillonDemande = params.get("brouillon");
  const requete = useComposeurMessage(projetId, tableauDemande, brouillonDemande);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = tableauDemande ? `/projects/${projetId}/messages?tableau=${encodeURIComponent(tableauDemande)}` : `/projects/${projetId}/messages`;

  const refus = requete.error instanceof ApiError ? requete.error : null;
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projects/${projetId}/messages` : "/projects"}
          lienLibelle={valide ? "Voir les messages du projet" : "Voir les projets"}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y publier de message."
              : brouillonDemande
                ? "Ce brouillon est introuvable : il a peut-être déjà été publié ou supprimé."
                : "Ce tableau de messages est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.board.title} projet={c.project.name} titre={c.draft ? "Reprendre le brouillon" : "Nouveau message"} h1={h1} />
          <FormulaireNouveau projetId={projetId} retour={retour} composeur={c} />
        </>
      ) : (
        <>
          <Entete retour={retour} retourLibelle="Messages" titre="Nouveau message" h1={h1} />
          <Chargement texte="Chargement du composeur…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

function FormulaireNouveau({
  projetId,
  retour,
  composeur,
}: {
  projetId: number;
  retour: string;
  composeur: NonNullable<ReturnType<typeof useComposeurMessage>["data"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const ecrire = useEcrireMessage(projetId);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const champDate = useRef<HTMLInputElement>(null);
  // Un brouillon rouvert remplit le formulaire avec ce qu'il a retenu.
  const b = composeur.draft;
  const [titre, setTitre] = useState(b?.title ?? "");
  const [categorie, setCategorie] = useState(b?.message_category_id ? String(b.message_category_id) : "");
  const [corps, setCorps] = useState(b?.body ?? "");
  const [mode, setMode] = useState<ModeNotification>(b?.notify_mode ?? "subscribers");
  const [choisis, setChoisis] = useState<number[]>(b?.notify_user_ids ?? []);
  const [date, setDate] = useState(b?.publish_at ? champDateHeure(b.publish_at, b.time_zone) : "");
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [enCours, setEnCours] = useState<Envoi["action"] | null>(null);
  const noteVocale = useNoteDuCorps(composeur.project.hub_id, "message");
  const occupe = ecrire.isPending;

  const envoyer = (action: Envoi["action"]) => {
    if (occupe) return;
    const html = editeur.current?.html() ?? corps;
    const vide = !texteDe(html);
    const e: Erreurs = {};
    if (action === "publish" && !titre.trim()) e.titre = titreManquant("message");
    if (action !== "publish" && vide) e.corps = corpsManquant("message");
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
      return setAlerte("Une note vocale ne se garde pas dans un brouillon : publie le message, ou retire la note.");
    }

    setEnCours(action);
    ecrire.mutate(
      {
        boardId: composeur.board.id,
        title: titre.trim(),
        body: vide ? "" : html,
        categoryId: categorie ? Number(categorie) : null,
        notify: mode,
        notifyUserIds: choisis,
        action,
        publishAt: date,
        draftId: b?.id,
        noteVocale: noteVocale.signedId,
      },
      {
        onSuccess: (r) => {
          if (action === "publish" && r.message) {
            navigate(`/projects/${projetId}/messages/${r.message.id}`, { state: { annonce: "Message publié." } });
          } else {
            navigate(retour, {
              state: { annonce: action === "schedule" ? `Publication programmée pour le ${datePublication(date)}.` : "Brouillon enregistré." },
            });
          }
        },
        onError: (err) => {
          setEnCours(null);
          const defaut =
            action === "publish" ? "Le message n'a pas pu être publié. Ton texte est gardé." : "Le brouillon n'a pas pu être enregistré. Ton texte est gardé.";
          // Une date passée est l'erreur d'un champ : elle se dit sur lui.
          if (err instanceof ApiError && err.code === "publish_at_past") {
            setErreurs({ date: refusServeur(err, defaut, "message") });
            setNErreurs((n) => n + 1);
            champDate.current?.focus();
            return;
          }
          if (refusDeLaNote(err)) return noteVocale.setRefus(refusServeur(err, defaut, "message"));
          setAlerte(refusServeur(err, defaut, "message"));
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
      <TitreEtCategorie
        ids={ids}
        titre={titre}
        setTitre={setTitre}
        categorie={categorie}
        setCategorie={setCategorie}
        categories={composeur.categories}
        erreur={erreurs.titre}
        cle={nErreurs}
        occupe={occupe}
        champTitre={champTitre}
      />
      <Corps
        ids={ids}
        editeur={editeur}
        initial={b?.body ?? ""}
        erreur={erreurs.corps}
        cle={nErreurs}
        onChange={setCorps}
        televerser={(f) => envoyerFichier(f, { hubId: composeur.project.hub_id })}
      />
      <ChampNoteVocale etat={noteVocale} genre="message" publicationSeule />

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
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {enCours === "publish" ? "Publication…" : "Publier"}
          </button>
          <button
            type="button"
            onClick={() => envoyer("draft")}
            aria-disabled={occupe || undefined}
            className={`${bouton} bg-white text-encre ring-1 ring-inset ring-prune/40 aria-disabled:opacity-60`}
          >
            {enCours === "draft" ? "Enregistrement…" : "Enregistrer le brouillon"}
          </button>
          <Link to={retour} className={lienDiscret}>
            Annuler
          </Link>
        </div>
        <ChampProgrammation
          ids={ids}
          genre="message"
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
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alerte}
          </p>
        )}
      </div>
    </form>
  );
}

export function ModifierMessage() {
  const { id, messageId } = useParams();
  const projetId = Number(id);
  const msgId = Number(messageId);
  const valide = [projetId, msgId].every((n) => Number.isInteger(n) && n > 0);
  const requete = useMessageDuProjet(projetId, msgId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = requete.data;
  const pageDuMessage = `/projects/${projetId}/messages/${msgId}`;

  const introuvable = !valide || (!d && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {introuvable ? (
        <Introuvable
          h1={h1}
          lien={valide ? `/projects/${projetId}/messages` : "/projects"}
          lienLibelle={valide ? "Voir les messages du projet" : "Voir les projets"}
          texte="Ce message est introuvable, ou tu n'y as pas accès."
        />
      ) : d ? (
        <>
          <Entete retour={pageDuMessage} retourLibelle={d.message.title} projet={d.projet.name} titre="Modifier le message" h1={h1} />
          {d.edit ? (
            <FormulaireModifier projetId={projetId} messageId={msgId} donnees={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-encre-douce">
              {d.projet.writable ? "Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier." : "Tu lis ce projet sans pouvoir y écrire."}{" "}
              <Link to={pageDuMessage} className={`font-bold text-prune underline ${focus}`}>
                Revenir au message
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Entete retour={pageDuMessage} retourLibelle="Le message" titre="Modifier le message" h1={h1} />
          <Chargement texte="Chargement du message…" erreur={requete.isError} reessayer={() => void requete.refetch().finally(() => h1.current?.focus())} />
        </>
      )}
    </div>
  );
}

type DonneesMessage = NonNullable<ReturnType<typeof useMessageDuProjet>["data"]>;

function FormulaireModifier({
  projetId,
  messageId,
  donnees,
  edit,
}: {
  projetId: number;
  messageId: number;
  donnees: DonneesMessage;
  edit: NonNullable<DonneesMessage["edit"]>;
}) {
  const ids = useId();
  const navigate = useNavigate();
  const modifier = useModifierMessage(projetId, messageId);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  // Le formulaire part des valeurs du message tel qu'il était à l'ouverture :
  // un rechargement en arrière-plan n'écrase pas la saisie.
  const [titre, setTitre] = useState(donnees.message.title);
  const [categorie, setCategorie] = useState(donnees.message.category ? String(donnees.message.category.id) : "");
  const [initial] = useState(edit.body_source_html ?? "");
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const noteVocale = useNoteDuCorps(donnees.projet.hub_id, "message");
  const occupe = modifier.isPending;
  const pageDuMessage = `/projects/${projetId}/messages/${messageId}`;

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!titre.trim()) {
      setErreurs({ titre: titreManquant("message") });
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
      {
        title: titre.trim(),
        categoryId: categorie ? Number(categorie) : null,
        body: html === undefined ? undefined : corpsVide(html) ? "" : html,
        noteVocale: noteVocale.signedId,
        retirerNote: noteVocale.retirer,
      },
      {
        onSuccess: () => navigate(pageDuMessage, { state: { annonce: "Message mis à jour." } }),
        onError: (err) =>
          refusDeLaNote(err) ? noteVocale.setRefus(refusServeur(err, "Le message n'a pas pu être enregistré. Ton texte est gardé.", "message")) : setAlerte(refusServeur(err, "Le message n'a pas pu être enregistré. Ton texte est gardé.", "message")),
      },
    );
  };

  return (
    <form noValidate onSubmit={enregistrer} className={`${carte} flex flex-col gap-5`}>
      <TitreEtCategorie
        ids={ids}
        titre={titre}
        setTitre={setTitre}
        categorie={categorie}
        setCategorie={setCategorie}
        categories={edit.categories}
        erreur={erreurs.titre}
        cle={nErreurs}
        occupe={occupe}
        champTitre={champTitre}
      />
      {edit.body_editable ? (
        <Corps ids={ids} editeur={editeur} initial={initial} televerser={(f) => envoyerFichier(f, { hubId: donnees.projet.hub_id })} />
      ) : (
        <div className="flex flex-col gap-1 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          <p className="m-0">Ce message porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel, le titre se modifie quand même.</p>
        </div>
      )}
      <ChampNoteVocale etat={noteVocale} existante={donnees.message.note_vocale} genre="message" />
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {occupe ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={pageDuMessage} className={lienDiscret}>
          Annuler
        </Link>
      </div>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}
    </form>
  );
}
