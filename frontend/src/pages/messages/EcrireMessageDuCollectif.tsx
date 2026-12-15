import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useComposeurDuCollectif,
  useMessageDuCollectif,
  useModifierMessageDuCollectif,
  usePublierDansLeCollectif,
  type GroupeDuHub,
  type MessageDuCollectif,
} from "../../api/hubMessages";
import { envoyerFichier } from "../../api/envoiDirect";
import { type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide, texteDe } from "../messagerie/riche";
import { TitreEtCategorie } from "../projet/MessageEcrire";
import { Chargement, Corps, Entete, Introuvable, bouton, carte, etiquette, focus, lienDiscret, refusServeur, titreManquant, useAlerte, type Erreurs } from "../projet/ecriture";

// « Nouveau message » et « Modifier » de la section « Messages » du collectif
// (Michael, 2026-12-15). Le titre, la catégorie, le corps, puis « Qui peut le
// lire » : tous les membres actifs (par défaut) ou un ou plusieurs groupes.
// Publier prévient TOUJOURS toute l'audience : pas de choix « prévenir », pas de
// brouillon, pas de publication programmée, pas de note vocale.

const DEFAUT_PUBLIER = "Le message n'a pas pu être publié. Ton texte est gardé.";
const DEFAUT_ENREGISTRER = "Le message n'a pas pu être enregistré. Ton texte est gardé.";

const refus = (e: unknown, defaut: string) => {
  if (e instanceof ApiError && e.code === "news_must_be_public") return "« Nouvelles du mois » s'adresse à tous les membres : elle ne se réserve pas à des groupes.";
  if (e instanceof ApiError && e.code === "unknown_group") return "Un des groupes choisis n'existe plus. Recharge la page et choisis de nouveau.";
  return refusServeur(e, defaut, "message");
};

// « Qui peut lire ce message » : un choix à deux branches, puis les groupes.
function ChampAudience({
  ids,
  groupes,
  restreint,
  setRestreint,
  choisis,
  setChoisis,
  membresActifs,
  news,
  erreur,
  occupe,
}: {
  ids: string;
  groupes: GroupeDuHub[];
  restreint: boolean;
  setRestreint: (r: boolean) => void;
  choisis: number[];
  setChoisis: (ids: number[]) => void;
  membresActifs?: number;
  news: boolean;
  erreur?: string;
  occupe: boolean;
}) {
  const [cherche, setCherche] = useState("");
  const visibles = groupes.filter((g) => g.name.toLowerCase().includes(cherche.trim().toLowerCase()));
  const basculer = (id: number) => setChoisis(choisis.includes(id) ? choisis.filter((x) => x !== id) : [...choisis, id]);
  return (
    <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" aria-describedby={`${ids}-audience-aide`}>
      <legend className={`${etiquette} mb-1`}>Qui peut lire ce message ?</legend>
      <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
        <input type="radio" name={`${ids}-audience`} checked={!restreint} onChange={() => setRestreint(false)} disabled={occupe} className="size-4 accent-prune" />
        Tous les membres actifs{membresActifs !== undefined ? ` (${membresActifs})` : ""}
      </label>
      <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
        <input
          type="radio"
          name={`${ids}-audience`}
          checked={restreint}
          onChange={() => setRestreint(true)}
          disabled={occupe || news || groupes.length === 0}
          className="size-4 accent-prune"
        />
        Seulement certains groupes
      </label>
      {restreint && (
        <div className="ml-6 flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide p-3">
          {groupes.length > 6 && (
            <input
              type="search"
              value={cherche}
              onChange={(e) => setCherche(e.target.value)}
              placeholder="Chercher un groupe…"
              aria-label="Chercher un groupe"
              className={`min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] ${focus}`}
            />
          )}
          <ul className="m-0 flex list-none flex-col gap-1 p-0">
            {visibles.map((g) => (
              <li key={g.id}>
                <label className="flex min-h-11 items-center gap-2 text-[15px] text-encre">
                  <input type="checkbox" checked={choisis.includes(g.id)} onChange={() => basculer(g.id)} disabled={occupe} className="size-4 accent-prune" />
                  {g.name}
                  {g.mien && <span className="text-xs text-texte-discret">(tu en fais partie)</span>}
                </label>
              </li>
            ))}
          </ul>
        </div>
      )}
      <p id={`${ids}-audience-aide`} className="m-0 text-xs text-texte-discret">
        {news
          ? "« Nouvelles du mois » s'adresse toujours à tous les membres."
          : groupes.length === 0
            ? "Aucun groupe dans ce hub : les groupes se créent dans les réglages du hub."
            : "En publiant, toutes les personnes qui peuvent le lire sont prévenues. Tu le liras toujours, même hors de ces groupes."}
      </p>
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </fieldset>
  );
}

const AUCUN_GROUPE = "Choisis au moins un groupe, ou ouvre le message à tous les membres actifs.";

export function NouveauMessageDuCollectif() {
  const requete = useComposeurDuCollectif();
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const c = requete.data;
  const refusChargement = requete.error instanceof ApiError ? requete.error : null;
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      {!c && refusChargement && [403, 404].includes(refusChargement.status) ? (
        <Introuvable h1={h1} lien="/messages" lienLibelle="Voir les messages" texte="Cette section est réservée aux membres actifs du collectif." />
      ) : c ? (
        <>
          <Entete retour="/messages" retourLibelle="Messages" titre="Nouveau message" h1={h1} pleinePage />
          <FormulaireNouveau composeur={c} />
        </>
      ) : (
        <>
          <Entete retour="/messages" retourLibelle="Messages" titre="Nouveau message" h1={h1} pleinePage />
          <Chargement texte="Chargement du composeur…" erreur={requete.isError} reessayer={() => void requete.refetch()} />
        </>
      )}
    </div>
  );
}

function FormulaireNouveau({ composeur }: { composeur: NonNullable<ReturnType<typeof useComposeurDuCollectif>["data"]> }) {
  const ids = useId();
  const navigate = useNavigate();
  const publier = usePublierDansLeCollectif();
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState("");
  const [categorie, setCategorie] = useState("");
  const [corps, setCorps] = useState("");
  const [restreint, setRestreint] = useState(false);
  const [choisis, setChoisis] = useState<number[]>([]);
  const [erreurs, setErreurs] = useState<Erreurs & { audience?: string }>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = publier.isPending;
  const news = Boolean(composeur.categories.find((x) => String(x.id) === categorie)?.news);

  useEffect(() => {
    if (news) setRestreint(false);
  }, [news]);

  const envoyer = () => {
    if (occupe) return;
    const html = editeur.current?.html() ?? corps;
    const e: Erreurs & { audience?: string } = {};
    if (!titre.trim()) e.titre = titreManquant("message");
    if (restreint && choisis.length === 0) e.audience = AUCUN_GROUPE;
    setErreurs(e);
    setAlerte(null);
    if (Object.keys(e).length > 0) {
      setNErreurs((n) => n + 1);
      if (e.titre) champTitre.current?.focus();
      return;
    }
    if (editeur.current?.enCours()) return setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant de publier.");
    publier.mutate(
      { title: titre.trim(), body: texteDe(html) ? html : "", categoryId: categorie ? Number(categorie) : null, groupIds: restreint ? choisis : [] },
      {
        onSuccess: (r) => navigate(`/messages/${r.message.id}`, { state: { annonce: "Message publié." } }),
        onError: (err) => setAlerte(refus(err, DEFAUT_PUBLIER)),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        envoyer();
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
        cherchable
      />
      <Corps ids={ids} editeur={editeur} initial="" onChange={setCorps} televerser={(f) => envoyerFichier(f, { hubId: composeur.projet.hub_id })} />
      <ChampAudience
        ids={ids}
        groupes={composeur.groupes}
        restreint={restreint}
        setRestreint={setRestreint}
        choisis={choisis}
        setChoisis={setChoisis}
        membresActifs={composeur.membres_actifs}
        news={news}
        erreur={erreurs.audience}
        occupe={occupe}
      />
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {occupe ? "Publication…" : "Publier"}
          </button>
          <Link to="/messages" className={lienDiscret}>
            Annuler
          </Link>
        </div>
        {alerte && (
          <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
            {alerte}
          </p>
        )}
      </div>
    </form>
  );
}

export function ModifierMessageDuCollectif() {
  const { messageId } = useParams();
  const id = Number(messageId);
  const valide = Number.isInteger(id) && id > 0;
  const requete = useMessageDuCollectif(id);
  const h1 = useRef<HTMLHeadingElement>(null);
  useEffect(() => h1.current?.focus(), []);
  const d = requete.data;
  const page = `/messages/${id}`;
  const introuvable = !valide || (!d && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      {introuvable ? (
        <Introuvable h1={h1} lien="/messages" lienLibelle="Voir les messages" texte="Ce message est introuvable, ou tu n'y as pas accès." />
      ) : d ? (
        <>
          <Entete retour={page} retourLibelle={d.message.title} titre="Modifier le message" h1={h1} pleinePage />
          {d.edit ? (
            <FormulaireModifier donnees={d} edit={d.edit} />
          ) : (
            <p className="m-0 text-encre-douce">
              Seul·e l'auteur·rice du message, ou un·e admin du hub, peut le modifier.{" "}
              <Link to={page} className={`font-bold text-prune underline ${focus}`}>
                Revenir au message
              </Link>
            </p>
          )}
        </>
      ) : (
        <>
          <Entete retour={page} retourLibelle="Le message" titre="Modifier le message" h1={h1} pleinePage />
          <Chargement texte="Chargement du message…" erreur={requete.isError} reessayer={() => void requete.refetch()} />
        </>
      )}
    </div>
  );
}

function FormulaireModifier({ donnees, edit }: { donnees: MessageDuCollectif; edit: NonNullable<MessageDuCollectif["edit"]> }) {
  const ids = useId();
  const navigate = useNavigate();
  const id = donnees.message.id;
  const modifier = useModifierMessageDuCollectif(id);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState(donnees.message.title);
  const [categorie, setCategorie] = useState(donnees.message.category?.id ? String(donnees.message.category.id) : "");
  const [initial] = useState(edit.body_source_html ?? "");
  const [restreint, setRestreint] = useState(donnees.message.groupes.length > 0);
  const [choisis, setChoisis] = useState<number[]>(donnees.message.groupes.map((g) => g.id));
  const [erreurs, setErreurs] = useState<Erreurs & { audience?: string }>({});
  const [nErreurs, setNErreurs] = useState(0);
  const [alerte, setAlerte, nAlerte] = useAlerte();
  const occupe = modifier.isPending;
  const news = Boolean(edit.categories.find((x) => String(x.id) === categorie)?.news);

  useEffect(() => {
    if (news) setRestreint(false);
  }, [news]);

  const enregistrer = (e: React.FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    const er: Erreurs & { audience?: string } = {};
    if (!titre.trim()) er.titre = titreManquant("message");
    if (restreint && choisis.length === 0) er.audience = AUCUN_GROUPE;
    setErreurs(er);
    setAlerte(null);
    if (Object.keys(er).length > 0) {
      setNErreurs((n) => n + 1);
      if (er.titre) champTitre.current?.focus();
      return;
    }
    if (editeur.current?.enCours()) return setAlerte("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    const html = edit.body_editable ? (editeur.current?.html() ?? initial) : undefined;
    modifier.mutate(
      {
        title: titre.trim(),
        categoryId: categorie ? Number(categorie) : null,
        body: html === undefined ? undefined : corpsVide(html) ? "" : html,
        groupIds: restreint ? choisis : [],
      },
      {
        onSuccess: () => navigate(`/messages/${id}`, { state: { annonce: "Message mis à jour." } }),
        onError: (err) => setAlerte(refus(err, DEFAUT_ENREGISTRER)),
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
        cherchable
      />
      {edit.body_editable ? (
        <Corps ids={ids} editeur={editeur} initial={initial} televerser={(f) => envoyerFichier(f, { hubId: donnees.projet.hub_id })} />
      ) : (
        <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
          Ce message porte un élément que cet éditeur ne sait pas garder (une vidéo ou un cadre intégré) : son texte reste tel quel, le reste se modifie quand même.
        </p>
      )}
      <ChampAudience
        ids={ids}
        groupes={edit.groupes}
        restreint={restreint}
        setRestreint={setRestreint}
        choisis={choisis}
        setChoisis={setChoisis}
        news={news}
        erreur={erreurs.audience}
        occupe={occupe}
      />
      <p className="m-0 -mt-3 text-xs text-texte-discret">Ouvrir le message à plus de personnes les prévient une fois. Le restreindre ne prévient personne.</p>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {occupe ? "Enregistrement…" : "Enregistrer"}
        </button>
        <Link to={`/messages/${id}`} className={lienDiscret}>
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
