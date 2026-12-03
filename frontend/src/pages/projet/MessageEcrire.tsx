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
import { FUSEAU } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { ChoixPersonnes } from "../academy/Reglages";

// « Nouveau message » et « Modifier » d'un tableau de messages, d'après la v1
// (messages/new et messages/edit). Le titre, la catégorie choisie dans le
// référentiel du projet, le corps dans l'éditeur riche de l'app, puis, pour un
// nouveau message, « En publiant, prévenir… » (les abonnés du projet, des
// personnes précises ou personne). Publier, enregistrer le brouillon ou
// programmer la publication : les trois gestes de la v1, au même endroit.
// La note vocale et les pièces jointes restent dans l'ancienne version ; un
// message qui en porte garde son corps hors de l'éditeur (le titre et la
// catégorie se modifient quand même).

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold no-underline ${focus}`;
const etiquette = "text-sm font-bold text-loam-800";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-base text-loam-900 sm:text-[15px] ${focus}`;
const aide = "m-0 text-xs text-loam-600";
const carte = "rounded-2xl border border-loam-200/70 bg-white p-5 shadow-sm sm:p-7";
const lienDiscret = `inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline ${focus}`;

const NEWS_TITRE = "Une nouvelle pour tous les membres";
const NEWS_TEXTE =
  "Ce message sera affiché sur l'accueil de tous les membres de l'association dans My Semisto, et leur sera envoyé une seule fois par e-mail dès sa publication. Une correction après publication ne renvoie pas d'e-mail.";

// « Les 3 personnes abonnées à ce projet », la phrase de la v1 (ISC-148).
const abonnesEnClair = (n: number) =>
  n === 0 ? "Personne d'autre ne suit ce projet" : n === 1 ? "La seule autre personne abonnée à ce projet" : `Les ${n} personnes abonnées à ce projet`;

// « 4 déc. 2026 à 09:00 » : l'heure saisie est celle du hub, à Bruxelles.
const datePublication = (local: string) => {
  const [jour, heure] = local.split("T");
  const d = new Date(`${jour}T12:00:00Z`);
  const date = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  return `${date} à ${heure?.slice(0, 5) ?? ""}`;
};

const refusServeur = (e: unknown, defaut: string) => {
  if (!(e instanceof ApiError)) return defaut;
  switch (e.code) {
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    case "category_reserved":
      return "La catégorie « Nouvelles du mois » est réservée aux admins du hub.";
    case "not_editable":
      return "Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier.";
    case "title_required":
      return "Donne un titre à ton message.";
    case "body_required":
      return "Écris ton message avant de l'enregistrer.";
    case "publish_at_required":
      return "Choisis une date et une heure pour programmer la publication.";
    case "publish_at_past":
      return "Cette date est déjà passée : choisis une date et une heure à venir.";
    case "body_not_editable":
      return "Le texte de ce message porte des pièces jointes : modifie-le dans l'ancienne version.";
    default:
      return defaut;
  }
};

// Une alerte qui se redit : la même phrase deux fois de suite est relue parce
// que sa clé change à chaque refus.
function useAlerte(): [string | null, (t: string | null) => void, number] {
  const [texte, setTexte] = useState<string | null>(null);
  const [n, setN] = useState(0);
  return [
    texte,
    (t) => {
      setTexte(t);
      if (t) setN((x) => x + 1);
    },
    n,
  ];
}

type Champ = "titre" | "corps" | "date";
type Erreurs = Partial<Record<Champ, string>>;

function Entete({
  retour,
  retourLibelle,
  projet,
  titre,
  h1,
}: {
  retour: string;
  retourLibelle: string;
  projet?: string;
  titre: string;
  h1: React.RefObject<HTMLHeadingElement | null>;
}) {
  return (
    <>
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={retour} className={`inline-flex min-h-11 items-center gap-1 font-bold text-brand-700 no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {retourLibelle}
        </Link>
        {projet && <span className="min-w-0 text-loam-600 [overflow-wrap:anywhere]">{projet}</span>}
      </nav>
      <h1
        ref={h1}
        tabIndex={-1}
        className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none"
      >
        {titre}
      </h1>
    </>
  );
}

function Introuvable({ h1, projetId, texte }: { h1: React.RefObject<HTMLHeadingElement | null>; projetId: number; texte: string }) {
  return (
    <>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-2xl font-black text-brand-600 focus:outline-none">
        Écriture impossible
      </h1>
      <p className="m-0 text-loam-700">
        {texte}{" "}
        <Link to={projetId > 0 ? `/projets/${projetId}/messages` : "/projets"} className={`font-bold text-brand-700 underline ${focus}`}>
          {projetId > 0 ? "Voir les messages du projet" : "Voir les projets"}
        </Link>
      </p>
    </>
  );
}

function Chargement({ texte, erreur, reessayer }: { texte: string; erreur: boolean; reessayer: () => void }) {
  return erreur ? (
    <div role="alert" className="flex flex-wrap items-center gap-3">
      <p className="m-0">Impossible de charger le composeur.</p>
      <button type="button" onClick={reessayer} className={`${bouton} bg-brand-600 text-white`}>
        Réessayer
      </button>
    </div>
  ) : (
    <p role="status" className="text-loam-500">
      {texte}
    </p>
  );
}

// Titre et catégorie, communs aux deux écrans.
function TitreEtCategorie({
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
}) {
  const news = categories.find((c) => String(c.id) === categorie)?.news;
  return (
    <>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-titre`} className={etiquette}>
          Titre
        </label>
        <input
          ref={champTitre}
          id={`${ids}-titre`}
          type="text"
          value={titre}
          onChange={(e) => setTitre(e.target.value)}
          readOnly={occupe}
          aria-invalid={erreur ? true : undefined}
          aria-describedby={erreur ? `${ids}-titre-erreur` : undefined}
          className={champ}
        />
        {erreur && (
          <p key={cle} id={`${ids}-titre-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreur}
          </p>
        )}
      </div>
      <div className="flex flex-col gap-1">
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
        {news && (
          <div id={`${ids}-news`} role="note" className="mt-1 flex gap-3 rounded-xl border border-brand-200 bg-brand-50 px-4 py-3 text-sm text-loam-700">
            <span aria-hidden="true" className="text-lg leading-none">
              📣
            </span>
            <div>
              <p className="m-0 font-bold text-loam-800">{NEWS_TITRE}</p>
              <p className="m-0 mt-0.5 text-loam-700">{NEWS_TEXTE}</p>
            </div>
          </div>
        )}
      </div>
    </>
  );
}

function Corps({
  ids,
  editeur,
  initial,
  erreur,
  cle = 0,
  onChange,
}: {
  ids: string;
  editeur: React.RefObject<EditeurHandle | null>;
  initial: string;
  erreur?: string;
  cle?: number;
  onChange?: (html: string) => void;
}) {
  return (
    <div className="flex flex-col gap-1">
      <span id={`${ids}-corps-label`} className={etiquette}>
        Message
      </span>
      <EditeurRiche
        ref={editeur}
        id={`${ids}-corps`}
        label="Message"
        labelledBy={`${ids}-corps-label`}
        initial={initial}
        describedBy={erreur ? `${ids}-corps-erreur` : undefined}
        invalid={Boolean(erreur)}
        onChange={onChange}
      />
      {erreur && (
        <p key={cle} id={`${ids}-corps-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
          {erreur}
        </p>
      )}
    </div>
  );
}

export function NouveauMessage() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const [params] = useSearchParams();
  const tableauDemande = params.get("tableau");
  const requete = useComposeurMessage(projetId, tableauDemande);
  const h1 = useRef<HTMLHeadingElement>(null);
  // Arriver sur l'écran pose le focus sur son titre (navigation dans l'app).
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const retour = tableauDemande ? `/projets/${projetId}/messages?tableau=${encodeURIComponent(tableauDemande)}` : `/projets/${projetId}/messages`;

  const refus = requete.error instanceof ApiError ? requete.error : null;
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {!valide || (!c && refus && [403, 404].includes(refus.status)) ? (
        <Introuvable
          h1={h1}
          projetId={valide ? projetId : 0}
          texte={
            refus?.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire : tu ne peux pas y publier de message."
              : "Ce tableau de messages est introuvable, ou tu n'y as pas accès."
          }
        />
      ) : c ? (
        <>
          <Entete retour={retour} retourLibelle={c.board.title} projet={c.project.name} titre="Nouveau message" h1={h1} />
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
  const [titre, setTitre] = useState("");
  const [categorie, setCategorie] = useState("");
  const [corps, setCorps] = useState("");
  const [mode, setMode] = useState<ModeNotification>("subscribers");
  const [choisis, setChoisis] = useState<number[]>([]);
  const [date, setDate] = useState("");
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const [enCours, setEnCours] = useState<Envoi["action"] | null>(null);
  const occupe = ecrire.isPending;

  const envoyer = (action: Envoi["action"]) => {
    if (occupe) return;
    const html = editeur.current?.html() ?? corps;
    const vide = !texteDe(html);
    const e: Erreurs = {};
    if (action === "publish" && !titre.trim()) e.titre = "Donne un titre à ton message.";
    if (action !== "publish" && vide) e.corps = "Écris ton message avant de l'enregistrer.";
    if (action === "schedule" && !date) e.date = "Choisis une date et une heure pour programmer la publication.";
    setErreurs(e);
    setNErreurs((n) => n + 1);
    setAlerte(null);
    if (e.titre) return champTitre.current?.focus();
    if (e.corps) return editeur.current?.focus();
    if (e.date) return champDate.current?.focus();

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
      },
      {
        onSuccess: (r) => {
          if (action === "publish" && r.message) {
            navigate(`/projets/${projetId}/messages/${r.message.id}`, { state: { annonce: "Message publié." } });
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
            setErreurs({ date: refusServeur(err, defaut) });
            setNErreurs((n) => n + 1);
            champDate.current?.focus();
            return;
          }
          setAlerte(refusServeur(err, defaut));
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
      <Corps ids={ids} editeur={editeur} initial="" erreur={erreurs.corps} cle={nErreurs} onChange={setCorps} />

      <fieldset className="m-0 flex min-w-0 flex-col gap-2 rounded-xl border border-loam-200/70 bg-loam-50/40 p-3">
        <legend className="px-1 text-sm font-bold text-loam-800">En publiant, prévenir…</legend>
        <label className="flex min-h-11 items-start gap-2 py-2 text-[15px] text-loam-800">
          <input
            type="radio"
            name={`${ids}-notify`}
            checked={mode === "subscribers"}
            onChange={() => setMode("subscribers")}
            className="mt-1 h-5 w-5 flex-none"
          />
          <span className="min-w-0">
            {abonnesEnClair(composeur.subscribers.length)}
            {composeur.subscribers.length > 0 && (
              <span className="block text-sm text-loam-600 [overflow-wrap:anywhere]">{composeur.subscribers.map((s) => s.name).join(", ")}</span>
            )}
          </span>
        </label>
        <label className="flex min-h-11 items-center gap-2 text-[15px] text-loam-800">
          <input type="radio" name={`${ids}-notify`} checked={mode === "selected"} onChange={() => setMode("selected")} className="h-5 w-5 flex-none" />
          Des personnes précises
        </label>
        <label className="flex min-h-11 items-center gap-2 text-[15px] text-loam-800">
          <input type="radio" name={`${ids}-notify`} checked={mode === "none"} onChange={() => setMode("none")} className="h-5 w-5 flex-none" />
          Ne prévenir personne
        </label>
        {mode === "selected" && (
          <div className="mt-1 pl-1">
            <ChoixPersonnes
              titre="Personnes à prévenir"
              aideTexte="Seules ces personnes reçoivent une notification à la publication."
              proposables={composeur.people.map((p) => ({ id: p.id, nom: p.name }))}
              choisis={choisis}
              onChange={setChoisis}
            />
          </div>
        )}
      </fieldset>

      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {enCours === "publish" ? "Publication…" : "Publier"}
          </button>
          <button
            type="button"
            onClick={() => envoyer("draft")}
            aria-disabled={occupe || undefined}
            className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}
          >
            {enCours === "draft" ? "Enregistrement…" : "Enregistrer le brouillon"}
          </button>
          <Link to={retour} className={lienDiscret}>
            Annuler
          </Link>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={`${ids}-date`} className={etiquette}>
              Date et heure de publication
            </label>
            <input
              ref={champDate}
              id={`${ids}-date`}
              type="datetime-local"
              value={date}
              onChange={(e) => setDate(e.target.value)}
              readOnly={occupe}
              aria-invalid={erreurs.date ? true : undefined}
              aria-describedby={erreurs.date ? `${ids}-date-erreur ${ids}-date-aide` : `${ids}-date-aide`}
              className={`${champ} w-auto`}
            />
          </div>
          <button
            type="button"
            onClick={() => envoyer("schedule")}
            aria-disabled={occupe || undefined}
            className={`${bouton} bg-white text-brand-800 ring-1 ring-inset ring-brand-300 aria-disabled:opacity-60`}
          >
            {enCours === "schedule" ? "Programmation…" : "Programmer la publication"}
          </button>
        </div>
        <p id={`${ids}-date-aide`} className={aide}>
          Heure de Bruxelles. Le message reste un brouillon, modifiable, jusqu'à sa publication.
        </p>
        {erreurs.date && (
          <p key={nErreurs} id={`${ids}-date-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreurs.date}
          </p>
        )}
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-red-700">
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
  const pageDuMessage = `/projets/${projetId}/messages/${msgId}`;

  const introuvable = !valide || (!d && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      {introuvable ? (
        <Introuvable h1={h1} projetId={valide ? projetId : 0} texte="Ce message est introuvable, ou tu n'y as pas accès." />
      ) : d ? (
        <>
          <Entete retour={pageDuMessage} retourLibelle={d.message.title} projet={d.projet.name} titre="Modifier le message" h1={h1} />
          {d.edit ? (
            <FormulaireModifier projetId={projetId} messageId={msgId} donnees={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-loam-700">
              {d.projet.writable ? "Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier." : "Tu lis ce projet sans pouvoir y écrire."}{" "}
              <Link to={pageDuMessage} className={`font-bold text-brand-700 underline ${focus}`}>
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
  const occupe = modifier.isPending;
  const pageDuMessage = `/projets/${projetId}/messages/${messageId}`;

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    if (!titre.trim()) {
      setErreurs({ titre: "Donne un titre à ton message." });
      setNErreurs((n) => n + 1);
      setAlerte(null);
      champTitre.current?.focus();
      return;
    }
    setErreurs({});
    setAlerte(null);
    const html = edit.body_editable ? (editeur.current?.html() ?? initial) : undefined;
    modifier.mutate(
      { title: titre.trim(), categoryId: categorie ? Number(categorie) : null, body: html === undefined ? undefined : texteDe(html) ? html : "" },
      {
        onSuccess: () => navigate(pageDuMessage, { state: { annonce: "Message mis à jour." } }),
        onError: (err) => setAlerte(refusServeur(err, "Le message n'a pas pu être enregistré. Ton texte est gardé.")),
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
        <Corps ids={ids} editeur={editeur} initial={initial} />
      ) : (
        <div className="flex flex-col gap-1 rounded-xl border border-loam-200 bg-loam-50 px-4 py-3 text-sm text-loam-700">
          <p className="m-0">Ce message porte des pièces jointes : son texte se modifie dans l'ancienne version, pour ne pas les perdre.</p>
          <p className="m-0">
            <a href={ouvrirRecording(messageId)} className={`font-bold text-brand-700 underline ${focus}`}>
              Modifier le texte dans l'ancienne version
            </a>
          </p>
        </div>
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {occupe ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={pageDuMessage} className={lienDiscret}>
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
