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
import { NEWS_TEXTE, NEWS_TITRE } from "../projet/MessageEcrire";
import type { CategorieProposee } from "../../api/projectMessage";
import { Icon } from "../../ui/Icon";
import { Chargement, ChampTitre, Corps, Entete, Introuvable, bouton, carte, etiquette, focus, lienDiscret, refusServeur, titreManquant, useAlerte, type Erreurs } from "../projet/ecriture";

// « Nouveau message » et « Modifier » de la section « Discussions » du collectif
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

// Une pastille par catégorie (radio), plus lisible qu'une liste déroulante pour
// sept choix ; recliquer la catégorie choisie la retire (facultative).
function ChoixCategorie({
  ids,
  categories,
  categorie,
  setCategorie,
  occupe,
}: {
  ids: string;
  categories: CategorieProposee[];
  categorie: string;
  setCategorie: (c: string) => void;
  occupe: boolean;
}) {
  const news = categories.find((c) => String(c.id) === categorie)?.news;
  return (
    <fieldset className="m-0 flex flex-col gap-2 border-0 p-0" aria-describedby={news ? `${ids}-news` : undefined}>
      <legend className={`${etiquette} mb-2`}>
        Catégorie <span className="font-normal text-texte-discret">(facultative)</span>
      </legend>
      <div className="flex flex-wrap gap-2">
        {categories.map((c) => {
          const on = String(c.id) === categorie;
          return (
            <label
              key={c.id}
              className={`inline-flex min-h-9 cursor-pointer items-center rounded-full px-3.5 text-sm font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
                on ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"
              }`}
            >
              <input
                type="radio"
                name={`${ids}-categorie`}
                value={c.id}
                checked={on}
                disabled={occupe}
                onChange={() => setCategorie(String(c.id))}
                onClick={() => on && setCategorie("")}
                className="sr-only"
              />
              {c.label}
            </label>
          );
        })}
      </div>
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
    </fieldset>
  );
}

// « Qui peut le lire ? » : deux cartes à choisir, puis les groupes en pastilles.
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
  const fermee = news || groupes.length === 0;
  const options = [
    {
      on: !restreint,
      choisir: () => setRestreint(false),
      titre: "Tous les membres actifs",
      detail: membresActifs !== undefined ? `${membresActifs} personne${membresActifs > 1 ? "s" : ""}, toi compris.` : "Toute personne active du collectif.",
      desactive: false,
    },
    {
      on: restreint,
      choisir: () => setRestreint(true),
      titre: "Seulement certains groupes",
      detail: news
        ? "« Nouvelles du mois » s'adresse toujours à tous les membres."
        : groupes.length === 0
          ? "Aucun groupe dans ce hub : ils se créent dans les réglages du hub."
          : "Le message porte un cadenas et le nom des groupes.",
      desactive: fermee,
    },
  ];
  return (
    <fieldset className="m-0 flex flex-col gap-3 border-0 p-0">
      <legend className={`${etiquette} mb-2`}>Qui peut le lire ?</legend>
      <div className="grid gap-3 sm:grid-cols-2">
        {options.map((o) => (
          <label
            key={o.titre}
            className={`flex items-start gap-3 rounded-2xl p-4 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
              o.desactive ? "cursor-not-allowed opacity-60" : "cursor-pointer"
            } ${o.on ? "bg-tuile-lavande ring-2 ring-inset ring-prune" : "bg-white ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
          >
            <input
              type="radio"
              name={`${ids}-audience`}
              checked={o.on}
              onChange={o.choisir}
              disabled={occupe || o.desactive}
              className="mt-0.5 size-4 flex-none accent-prune"
            />
            <span className="flex flex-col gap-0.5">
              <span className="text-[15px] font-bold text-encre">{o.titre}</span>
              <span className="text-[13px] text-encre-douce">{o.detail}</span>
            </span>
          </label>
        ))}
      </div>
      {restreint && (
        <div className="flex flex-col gap-2">
          {groupes.length > 8 && (
            <input
              type="search"
              value={cherche}
              onChange={(e) => setCherche(e.target.value)}
              placeholder="Chercher un groupe…"
              aria-label="Chercher un groupe"
              className={`min-h-10 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] sm:max-w-sm ${focus}`}
            />
          )}
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0" aria-label="Groupes qui peuvent le lire">
            {visibles.map((g) => {
              const on = choisis.includes(g.id);
              return (
                <li key={g.id}>
                  <label
                    className={`inline-flex min-h-9 cursor-pointer items-center gap-1.5 rounded-full px-3.5 text-sm font-bold has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune ${
                      on ? "bg-encre text-white" : "bg-white text-encre-douce ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"
                    }`}
                  >
                    <input type="checkbox" checked={on} onChange={() => basculer(g.id)} disabled={occupe} className="sr-only" />
                    {on && <span aria-hidden="true">✓</span>}
                    {g.name}
                    {g.mien && <span className={`font-normal ${on ? "text-white/70" : "text-texte-discret"}`}>· le tien</span>}
                  </label>
                </li>
              );
            })}
          </ul>
        </div>
      )}
      {erreur && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </fieldset>
  );
}

// Qui sera prévenu en publiant, en clair, dans la bande du bas.
const listeEnClair = (noms: string[]) => (noms.length <= 1 ? (noms[0] ?? "") : `${noms.slice(0, -1).join(", ")} et ${noms[noms.length - 1]}`);
const prevenusEnClair = (restreint: boolean, choisis: number[], groupes: GroupeDuHub[], membresActifs?: number) => {
  if (!restreint) return membresActifs !== undefined ? `En publiant, les ${membresActifs} membres actifs sont prévenus.` : "En publiant, tous les membres actifs sont prévenus.";
  const noms = groupes.filter((g) => choisis.includes(g.id)).map((g) => g.name);
  if (noms.length === 0) return "Choisis au moins un groupe.";
  return `En publiant, les membres de ${listeEnClair(noms)} sont prévenus.`;
};

function Pied({ texte, annuler, libelle, occupe, alerte, nAlerte }: { texte: string; annuler: string; libelle: string; occupe: boolean; alerte: string | null; nAlerte: number }) {
  return (
    <div className="-mx-5 -mb-5 mt-1 flex flex-col gap-2 rounded-b-2xl border-t border-encre/10 bg-fond-vide px-5 py-4 sm:-mx-7 sm:-mb-7 sm:px-7">
      <div className="flex flex-wrap items-center gap-3">
        <p className="m-0 flex min-w-0 flex-1 items-center gap-2 text-sm text-encre-douce">
          <span className="flex-none text-texte-discret"><Icon name="cloche" size={16} /></span>
          {texte}
        </p>
        <Link to={annuler} className={lienDiscret}>
          Annuler
        </Link>
        <button type="submit" aria-disabled={occupe || undefined} className={`${bouton} bg-vert-action text-white aria-disabled:opacity-60`}>
          {libelle}
        </button>
      </div>
      {alerte && (
        <p key={nAlerte} role="alert" className="m-0 text-sm font-bold text-alerte">
          {alerte}
        </p>
      )}
    </div>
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
        <Introuvable h1={h1} lien="/messages" lienLibelle="Voir les discussions" texte="Cette section est réservée aux membres actifs du collectif." />
      ) : c ? (
        <>
          <Entete retour="/messages" retourLibelle="Discussions" titre="Nouveau message" h1={h1} pleinePage />
          <FormulaireNouveau composeur={c} />
        </>
      ) : (
        <>
          <Entete retour="/messages" retourLibelle="Discussions" titre="Nouveau message" h1={h1} pleinePage />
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
      className={`${carte} flex max-w-[820px] flex-col gap-6`}
    >
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurs.titre} cle={nErreurs} occupe={occupe} champTitre={champTitre} />
      <ChoixCategorie ids={ids} categories={composeur.categories} categorie={categorie} setCategorie={setCategorie} occupe={occupe} />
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
      <Pied
        texte={prevenusEnClair(restreint, choisis, composeur.groupes, composeur.membres_actifs)}
        annuler="/messages"
        libelle={occupe ? "Publication…" : "Publier"}
        occupe={occupe}
        alerte={alerte}
        nAlerte={nAlerte}
      />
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
        <Introuvable h1={h1} lien="/messages" lienLibelle="Voir les discussions" texte="Ce message est introuvable, ou tu n'y as pas accès." />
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
    <form noValidate onSubmit={enregistrer} className={`${carte} flex max-w-[820px] flex-col gap-6`}>
      <ChampTitre ids={ids} titre={titre} setTitre={setTitre} erreur={erreurs.titre} cle={nErreurs} occupe={occupe} champTitre={champTitre} />
      <ChoixCategorie ids={ids} categories={edit.categories} categorie={categorie} setCategorie={setCategorie} occupe={occupe} />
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
      <Pied
        texte="Ouvrir le message à plus de personnes les prévient une fois. Le restreindre ne prévient personne."
        annuler={`/messages/${id}`}
        libelle={occupe ? "Enregistrement…" : "Enregistrer"}
        occupe={occupe}
        alerte={alerte}
        nAlerte={nAlerte}
      />
    </form>
  );
}
