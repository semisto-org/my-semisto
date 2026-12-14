import { forwardRef, useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  lireDestination,
  useAjouterColonne,
  useArchiverColonne,
  useDeplacer,
  useGuetter,
  useJeterColonne,
  useOrdonnerColonnes,
  useRegler,
  useReplier,
  useRouvrirColonne,
  useTableauDeCartes,
  type CarteResume,
  type Colonne,
  type Destination,
  type TableauDeCartes as Tableau,
} from "../../api/projectCardTable";
import { useAnnouncer } from "../../lib/announce";
import { GestesDeLOutil } from "./GestesDeLOutil";
import { useAnnonceDArrivee } from "./annonceDArrivee";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Echec, echecInitial } from "../../ui/Echec";
import {
  Assignes,
  NOMS_DE_COULEUR,
  accent,

  champ,
  discret,
  echeanceCourte,
  enRetard,
  etiquette,
  focus,
  indexDeDepot,
  principal,
  refus,
  sansAccents,
  secondaire,
  surface,
  teinte,
  useFocusApres,
} from "./cartes";

// Le tableau de cartes d'un projet, après la v1 (card_tables/show) : Triage en
// bandeau, les colonnes de travail côte à côte, Pas maintenant et Terminé en
// rails qui ouvrent leur propre page. Une carte se déplace en la glissant, ou
// au clavier par « Déplacer » (destination et position) ; une colonne se
// réordonne par sa poignée ou par « Monter » et « Descendre ».

type Zone = "actives" | "attente";

// Où insérer la carte dans l'ordre de la colonne (cartes en attente comprises).
// `i` est l'index parmi les cartes VISIBLES de la zone : sous filtre, il est
// retraduit en position dans la liste non filtrée.
function positionPour(colonne: Colonne, carteId: number, zone: Zone, i: number, filtre = ""): number {
  const toutes = colonne.cartes.filter((c) => c.id !== carteId);
  const dansLaZone = toutes.filter((c) => c.on_hold === (zone === "attente"));
  const visibles = filtre === "" ? dansLaZone : dansLaZone.filter((c) => sansAccents(c.title).includes(filtre));
  if (i < visibles.length) return toutes.indexOf(visibles[i]!);
  if (visibles.length > 0) return toutes.indexOf(visibles[visibles.length - 1]!) + 1;
  if (dansLaZone.length > 0) return toutes.indexOf(dansLaZone[dansLaZone.length - 1]!) + 1;
  return zone === "attente" ? toutes.length : 0;
}

type Ctx = {
  donnees: Tableau;
  projetId: string;
  writable: boolean;
  hubId: number;
  annoncer: (t: string) => void;
  erreur: (t: string | null) => void;
  deplacer: (carte: CarteResume, cible: Destination, vers: string) => void;
  glisse: number | null;
  setGlisse: (id: number | null) => void;
  colonneGlissee: number | null;
  setColonneGlissee: (id: number | null) => void;
  deplacerColonne: (id: number, avant: number | null) => void;
  filtre: string;
  focusCarte: (id: number, colonneId?: number) => void;
  // Le focus de page : le premier des sélecteurs qui existe, sinon le titre.
  focusPage: (...selecteurs: string[]) => void;
};

export function TableauDeCartes() {
  const { id = "", tableId = "" } = useParams();
  const valide = [id, tableId].every((n) => /^[1-9]\d*$/.test(n));
  const requete = useTableauDeCartes(valide ? id : "", valide ? tableId : "");
  const titre = useRef<HTMLHeadingElement>(null);
  const [annonce, annoncer] = useAnnouncer();
  const donnees = requete.data;
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));

  useAnnonceDArrivee(Boolean(donnees), titre, annoncer);
  const pret = Boolean(donnees) || introuvable;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    titre.current?.focus();
  }, [pret]);

  return (
    <div className="flex flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valide ? `/projets/${id}` : "/projets"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.projet.name : "Projet"}
        </Link>
      </nav>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {introuvable ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Tableau introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Ce tableau est introuvable, ou tu n'y as pas accès.{" "}
            <Link to="/projets" className={`font-bold text-prune underline ${focus}`}>
              Voir les projets
            </Link>
          </p>
        </>
      ) : donnees ? (
        <Page donnees={donnees} projetId={id} titre={titre} annoncer={annoncer} />
      ) : echecInitial(requete) ? (
        <Echec quoi="le tableau" requete={requete} />
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement du tableau…
        </p>
      )}
    </div>
  );
}

// Les colonnes archivées du tableau (v1 : « Colonnes archivées (n) », qui menait aux
// archives du projet) : on les voit ici et on les rouvre avec leurs cartes. Il faut
// pouvoir écrire dans le projet ; un projet en lecture les montre sans bouton.
function ColonnesArchivees({ ctx }: { ctx: Ctx }) {
  const { donnees, projetId, hubId, writable } = ctx;
  const [ouvert, setOuvert] = useState(false);
  const rouvrir = useRouvrirColonne(projetId);
  const liste = donnees.colonnes_archivees;
  const id = useId();
  return (
    <div className="flex min-w-0 flex-col gap-2" data-testid="colonnes-archivees">
      <button
        type="button"
        data-archivees-bascule
        aria-expanded={ouvert}
        aria-controls={`${id}-liste`}
        onClick={() => setOuvert((o) => !o)}
        className={discret}
      >
        Colonnes archivées ({liste.length})
      </button>
      {ouvert && (
        <ul id={`${id}-liste`} aria-label="Colonnes archivées" className="m-0 flex list-none flex-col gap-2 p-0">
          {liste.map((c) => (
            <li key={c.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 rounded-xl border border-encre/10 bg-white px-3 py-1">
              <span className="min-w-0 break-words font-bold text-encre [overflow-wrap:anywhere]">{c.name}</span>
              <span className="text-sm text-texte-discret">{c.cartes === 0 ? "Aucune carte" : c.cartes === 1 ? "1 carte" : `${c.cartes} cartes`}</span>
              {writable && (
                <button
                  type="button"
                  aria-disabled={rouvrir.isPending || undefined}
                  aria-label={`Rouvrir la colonne « ${c.name} »`}
                  onClick={() => {
                    if (rouvrir.isPending) return;
                    ctx.erreur(null);
                    rouvrir.mutate(
                      { hubId, id: c.id },
                      {
                        onSuccess: () => {
                          ctx.annoncer(`Colonne « ${c.name} » rouverte avec ses cartes.`);
                          ctx.focusPage(`[data-colonne-lien="${c.id}"]`, "[data-archivees-bascule]");
                        },
                        onError: (e) => ctx.erreur(refus(e, "La colonne n'a pas pu être rouverte. Réessaie.")),
                      },
                    );
                  }}
                  className={secondaire}
                >
                  Rouvrir
                </button>
              )}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function Page({ donnees, projetId, titre, annoncer }: { donnees: Tableau; projetId: string; titre: React.RefObject<HTMLHeadingElement | null>; annoncer: (t: string) => void }) {
  const writable = donnees.projet.writable;
  const hubId = donnees.projet.hub_id;
  const [params, setParams] = useSearchParams();
  const filtre = params.get("filter") ?? "";
  const setFiltre = (v: string) =>
    setParams(
      (p) => {
        const n = new URLSearchParams(p);
        if (v) n.set("filter", v);
        else n.delete("filter");
        return n;
      },
      { replace: true },
    );
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const [glisse, setGlisse] = useState<number | null>(null);
  const [colonneGlissee, setColonneGlissee] = useState<number | null>(null);
  const apres = useFocusApres();
  const deplacer = useDeplacer(projetId);
  const ordonner = useOrdonnerColonnes(projetId, donnees.tableau.id);

  const dire = (t: string | null) => {
    setErreur(t);
    if (t) setNErreur((n) => n + 1);
  };

  const ctx: Ctx = {
    donnees,
    projetId,
    writable,
    hubId,
    annoncer,
    erreur: dire,
    glisse,
    setGlisse,
    colonneGlissee,
    setColonneGlissee,
    filtre: sansAccents(filtre.trim()),
    // Une carte qui sort du tableau visible (Terminé, Pas maintenant, colonne repliée,
    // hors filtre) n'a plus de lien : le focus va au rail ou à la colonne de destination, sinon au titre.
    focusCarte: (id, colonneId) =>
      apres(() => {
        const q = (sel: string) => document.querySelector<HTMLElement>(sel);
        return (
          q(`[data-carte-lien="${id}"]`) ??
          (colonneId !== undefined ? (q(`[data-colonne-lien="${colonneId}"]`) ?? q(`[data-bascule-colonne="${colonneId}"]`)) : null) ??
          titre.current
        );
      }),
    focusPage: (...selecteurs) =>
      apres(() => {
        for (const sel of selecteurs) {
          const el = document.querySelector<HTMLElement>(sel);
          if (el) return el;
        }
        return titre.current;
      }),
    deplacer: (carte, cible, vers) => {
      dire(null);
      deplacer.mutate(
        { hubId, carteId: carte.id, ...cible },
        {
          onSuccess: () => {
            annoncer(`Carte « ${carte.title} » déplacée vers « ${vers} ».`);
            ctx.focusCarte(carte.id, cible.colonneId);
          },
          onError: (e) => {
            const t = refus(e, "La carte n'a pas pu être déplacée. Réessaie.");
            dire(t);
            annoncer(t);
          },
        },
      );
    },
    deplacerColonne: (id, avant) => {
      const travail = donnees.colonnes.filter((c) => c.kind === "normal").map((c) => c.id);
      const sans = travail.filter((x) => x !== id);
      const i = avant === null ? sans.length : sans.indexOf(avant);
      if (i < 0) return;
      sans.splice(i, 0, id);
      if (sans.every((x, k) => x === travail[k])) return;
      dire(null);
      const nom = donnees.colonnes.find((c) => c.id === id)?.name ?? "";
      ordonner.mutate(
        { hubId, ids: sans },
        {
          onSuccess: () => {
            annoncer(`Colonne « ${nom} » déplacée en position ${sans.indexOf(id) + 1} sur ${sans.length}.`);
            apres(() => document.querySelector<HTMLElement>(`[data-menu-colonne="${id}"]`));
          },
          onError: (e) => dire(refus(e, "Les colonnes n'ont pas pu être réordonnées.")),
        },
      );
    },
  };

  const triage = donnees.colonnes.find((c) => c.kind === "triage");
  const travail = donnees.colonnes.filter((c) => c.kind === "normal");
  const pasMaintenant = donnees.colonnes.find((c) => c.kind === "not_now");
  const termine = donnees.colonnes.find((c) => c.kind === "done");
  const premiere = donnees.colonnes[0];

  // Sous filtre, une colonne devenue vide disparaît ; hors filtre, toutes restent.
  const visible = (c: Colonne | undefined) => c !== undefined && (ctx.filtre === "" || cartesFiltrees(c, ctx.filtre).length > 0);
  const total = donnees.colonnes.reduce((n, c) => n + c.cartes.length, 0);
  const trouvees = donnees.colonnes.reduce((n, c) => n + cartesFiltrees(c, ctx.filtre).length, 0);

  return (
    <>
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black text-encre focus:outline-none">
          {donnees.tableau.title}
        </h1>
        {donnees.projet.archived && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Projet archivé</span>}
      </div>
      <GestesDeLOutil recordingId={donnees.tableau.id} hubId={donnees.projet.hub_id} annoncer={annoncer} />

      <div className="flex flex-wrap items-end gap-3">
        <div className="flex flex-col gap-1">
          <label htmlFor="filtre-cartes" className={etiquette}>
            Filtrer les cartes
          </label>
          <div className="flex items-center gap-2">
            <input
              id="filtre-cartes"
              type="search"
              value={filtre}
              onChange={(e) => setFiltre(e.target.value)}
              placeholder="Titre d'une carte"
              className={`${champ} w-64`}
            />
            {filtre && (
              <button type="button" onClick={() => setFiltre("")} className={discret}>
                Effacer le filtre
              </button>
            )}
          </div>
        </div>
        {writable && premiere && (
          <Link to={`/projets/${projetId}/tableaux/${donnees.tableau.id}/cartes/nouvelle?colonne=${premiere.id}`} className={principal}>
            Ajouter une carte
          </Link>
        )}
        {donnees.colonnes_archivees.length > 0 && <ColonnesArchivees ctx={ctx} />}
      </div>

      {ctx.filtre !== "" && (
        <p role="status" className="m-0 text-sm text-encre-douce">
          {trouvees === 0 ? "Aucune carte ne correspond." : `${trouvees} carte${trouvees > 1 ? "s" : ""} sur ${total}.`}
        </p>
      )}
      {erreur && (
        <p key={nErreur} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}

      <div className="flex flex-col gap-4 lg:flex-row">
        <div className="flex min-w-0 flex-1 flex-col gap-4">
          {visible(triage) && <ColonneVue ctx={ctx} colonne={triage!} horizontale />}
          <div className="flex flex-col gap-2 lg:flex-row lg:flex-nowrap lg:overflow-x-auto lg:pb-2" data-testid="colonnes-de-travail">
            {travail.filter(visible).map((c, i, liste) => (
              <ColonneVue key={c.id} ctx={ctx} colonne={c} rang={{ i, sur: liste.length, precedente: liste[i - 1]?.id ?? null, suivante: liste[i + 1]?.id ?? null }} />
            ))}
            {writable && ctx.filtre === "" && <AjouterColonne ctx={ctx} />}
          </div>
          {travail.length === 0 && ctx.filtre === "" && !writable && <p className="m-0 text-texte-discret">Aucune colonne de travail pour l'instant.</p>}
        </div>
        {(visible(pasMaintenant) || visible(termine)) && (
          <div className="flex shrink-0 flex-row gap-4 lg:w-16 lg:flex-col">
            {visible(pasMaintenant) && <Rail ctx={ctx} colonne={pasMaintenant!} />}
            {visible(termine) && <Rail ctx={ctx} colonne={termine!} />}
          </div>
        )}
      </div>
    </>
  );
}

const cartesFiltrees = (c: Colonne, filtre: string) => (filtre === "" ? c.cartes : c.cartes.filter((k) => sansAccents(k.title).includes(filtre)));

// Pas maintenant et Terminé : un rail vertical qui ouvre la page de la colonne,
// et qui reçoit aussi une carte lâchée dessus.
function Rail({ ctx, colonne }: { ctx: Ctx; colonne: Colonne }) {
  const n = cartesFiltrees(colonne, ctx.filtre).length;
  const [survol, setSurvol] = useState(false);
  return (
    <Link
      to={`/projets/${ctx.projetId}/colonnes/${colonne.id}`}
      style={surface(colonne, "to left")}
      data-testid={`rail-${colonne.kind}`}
      data-colonne-lien={colonne.id}
      onDragOver={(e) => {
        if (ctx.glisse === null) return;
        e.preventDefault();
        setSurvol(true);
      }}
      onDragLeave={() => setSurvol(false)}
      onDrop={(e) => {
        setSurvol(false);
        if (ctx.glisse === null) return;
        e.preventDefault();
        const carte = ctx.donnees.colonnes.flatMap((c) => c.cartes).find((c) => c.id === ctx.glisse);
        ctx.setGlisse(null);
        if (carte) ctx.deplacer(carte, { colonneId: colonne.id, enAttente: false }, colonne.name);
      }}
      className={`group flex min-h-11 flex-1 flex-row items-center justify-center gap-3 rounded px-3 py-3 text-encre no-underline hover:brightness-95 lg:min-h-32 lg:flex-col lg:px-0 lg:py-4 ${focus} ${survol ? "ring-2 ring-brand-500" : ""}`}
    >
      <span className="text-xs font-bold" aria-hidden="true">
        {n}
      </span>
      <span className="text-xs font-semibold uppercase tracking-[0.18em] lg:[transform:rotate(180deg)] lg:[writing-mode:vertical-rl]">
        {colonne.name}
        <span className="sr-only">
          , {n} carte{n > 1 ? "s" : ""}. Ouvrir la colonne.
        </span>
      </span>
    </Link>
  );
}

function AjouterColonne({ ctx }: { ctx: Ctx }) {
  const [ouvert, setOuvert] = useState(false);
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const bouton_ = useRef<HTMLButtonElement>(null);
  const champRef = useRef<HTMLInputElement>(null);
  const ajouter = useAjouterColonne(ctx.projetId, ctx.donnees.tableau.id);
  const apres = useFocusApres();
  const idChamp = useId();
  useEffect(() => {
    if (ouvert) champRef.current?.focus();
  }, [ouvert]);

  const fermer = () => {
    setOuvert(false);
    setErreur(null);
    setTitre("");
    apres(() => bouton_.current);
  };
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!titre.trim()) {
      setErreur("Donne un nom à la colonne.");
      champRef.current?.focus();
      return;
    }
    ajouter.mutate(
      { hubId: ctx.hubId, title: titre.trim() },
      {
        onSuccess: () => {
          ctx.annoncer(`Colonne « ${titre.trim()} » ajoutée.`);
          fermer();
        },
        onError: (er) => setErreur(refus(er, "La colonne n'a pas pu être ajoutée. Réessaie.")),
      },
    );
  };

  if (!ouvert) {
    return (
      <div className="shrink-0 pt-1">
        <button ref={bouton_} type="button" data-ajouter-colonne onClick={() => setOuvert(true)} className={`${secondaire} border-dashed`}>
          Ajouter une colonne
        </button>
      </div>
    );
  }
  return (
    <form onSubmit={envoyer} noValidate className="flex w-full shrink-0 flex-col gap-2 rounded-lg border border-encre/10 bg-white p-3 lg:w-64" onKeyDown={(e) => e.key === "Escape" && fermer()}>
      <label htmlFor={idChamp} className={etiquette}>
        Nom de la colonne
      </label>
      <input
        id={idChamp}
        ref={champRef}
        value={titre}
        onChange={(e) => setTitre(e.target.value)}
        placeholder="ex. « Montée »"
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? `${idChamp}-erreur` : undefined}
        className={champ}
      />
      {erreur && (
        <p id={`${idChamp}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={principal}>
          {ajouter.isPending ? "Ajout…" : "Ajouter la colonne"}
        </button>
        <button type="button" onClick={fermer} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

type Rang = { i: number; sur: number; precedente: number | null; suivante: number | null };

function ColonneVue({ ctx, colonne, horizontale = false, rang }: { ctx: Ctx; colonne: Colonne; horizontale?: boolean; rang?: Rang }) {
  const { writable } = ctx;
  const cartes = cartesFiltrees(colonne, ctx.filtre);
  const actives = cartes.filter((c) => !c.on_hold);
  const enAttente = cartes.filter((c) => c.on_hold);
  const replier = useReplier(ctx.projetId);
  const apres = useFocusApres();
  const idTitre = useId();
  const [survol, setSurvol] = useState<Zone | "colonne" | null>(null);
  const bascule = useRef<HTMLButtonElement>(null);
  const replie = colonne.collapsed;

  const basculer = () => {
    if (replier.isPending) return;
    replier.mutate(
      { hubId: ctx.hubId, id: colonne.id },
      {
        onSuccess: (r) => {
          ctx.annoncer(r.collapsed ? `Colonne « ${colonne.name} » repliée.` : `Colonne « ${colonne.name} » dépliée.`);
          apres(() => document.querySelector<HTMLElement>(`[data-bascule-colonne="${colonne.id}"]`));
        },
        onError: (e) => ctx.erreur(refus(e, "La colonne n'a pas pu être repliée.")),
      },
    );
  };

  const deposer = (zone: Zone, y: number, zoneEl: HTMLElement) => {
    const id = ctx.glisse;
    ctx.setGlisse(null);
    setSurvol(null);
    if (id === null) return;
    const carte = ctx.donnees.colonnes.flatMap((c) => c.cartes).find((c) => c.id === id);
    if (!carte) return;
    const i = indexDeDepot(zoneEl, y, id);
    ctx.deplacer(carte, { colonneId: colonne.id, enAttente: zone === "attente", position: positionPour(colonne, id, zone, i, ctx.filtre) }, zone === "attente" ? `${colonne.name} : en attente` : colonne.name);
  };

  const zoneProps = (zone: Zone) => ({
    onDragOver: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.glisse === null) return;
      e.preventDefault();
      e.stopPropagation();
      setSurvol(zone);
    },
    onDragLeave: () => setSurvol(null),
    onDrop: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.glisse === null) return;
      e.preventDefault();
      e.stopPropagation();
      deposer(zone, e.clientY, e.currentTarget);
    },
  });

  // Une colonne de travail lâchée sur une autre se place avant elle.
  const surColonne = {
    onDragOver: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.colonneGlissee === null || colonne.kind !== "normal") return;
      e.preventDefault();
    },
    onDrop: (e: React.DragEvent<HTMLElement>) => {
      if (ctx.colonneGlissee === null || colonne.kind !== "normal") return;
      e.preventDefault();
      const id = ctx.colonneGlissee;
      ctx.setColonneGlissee(null);
      if (id !== colonne.id) ctx.deplacerColonne(id, colonne.id);
    },
  };

  const tint = accent(colonne) ?? undefined;
  const largeur = horizontale ? "w-full" : replie ? "w-full lg:w-14 shrink-0" : "w-full lg:w-64 lg:shrink-0";

  if (replie) {
    return (
      <section aria-labelledby={idTitre} style={surface(colonne)} className={`${largeur} rounded p-3`} data-testid="colonne" {...surColonne}>
        <div className="flex flex-row items-center gap-2 lg:flex-col">
          <BasculeRepli ref={bascule} colonne={colonne} replie onClick={basculer} writable={writable} />
          <h2 id={idTitre} className="m-0 text-xs font-semibold uppercase tracking-[0.18em] text-encre-douce lg:[transform:rotate(180deg)] lg:[writing-mode:vertical-rl]">
            {colonne.name}
            <span className="sr-only">, repliée, {colonne.cartes.length} carte{colonne.cartes.length > 1 ? "s" : ""}</span>
          </h2>
        </div>
      </section>
    );
  }

  return (
    <section aria-labelledby={idTitre} style={surface(colonne)} className={`${largeur} rounded p-3`} data-testid="colonne" {...(writable ? { ...surColonne } : {})}>
      <div className="flex items-center justify-between gap-2">
        <div className="flex min-w-0 items-baseline gap-1.5">
          <h2 id={idTitre} className={`m-0 min-w-0 truncate text-sm font-semibold tracking-tight ${colonne.kind === "done" ? "text-ton-succes" : "text-encre"}`}>
            {colonne.name}
          </h2>
          <span className="shrink-0 text-sm font-semibold text-encre-douce" data-testid="compteur">
            <span aria-hidden="true">({cartes.length})</span>
            <span className="sr-only">
              , {cartes.length} carte{cartes.length > 1 ? "s" : ""}
            </span>
          </span>
        </div>
        <div className="flex shrink-0 items-center gap-1">
          {writable && colonne.kind === "normal" && (
            <span
              role="presentation"
              draggable
              onDragStart={(e) => {
                ctx.setColonneGlissee(colonne.id);
                e.dataTransfer.setData("text/plain", `colonne-${colonne.id}`);
                e.dataTransfer.effectAllowed = "move";
              }}
              onDragEnd={() => ctx.setColonneGlissee(null)}
              className="hidden cursor-grab px-1 text-texte-discret lg:inline"
              data-testid="poignee"
              aria-hidden="true"
            >
              ⠿
            </span>
          )}
          {writable && colonne.collapsible && <BasculeRepli ref={bascule} colonne={colonne} replie={false} onClick={basculer} writable />}
          {writable && <MenuColonne ctx={ctx} colonne={colonne} rang={rang} />}
        </div>
      </div>

      <Guetteurs colonne={colonne} />

      <div
        {...(writable ? zoneProps("actives") : {})}
        className={`mt-3 min-h-8 rounded ${horizontale ? "" : ""} ${survol === "actives" ? "ring-2 ring-brand-500" : ""}`}
        data-testid="zone-actives"
      >
        {actives.length > 0 ? (
          <ul aria-label={`Cartes de la colonne ${colonne.name}`} className={`m-0 list-none gap-2 p-0 ${horizontale ? "flex flex-wrap" : "flex flex-col"}`}>
            {actives.map((c) => (
              <CarteVue key={c.id} ctx={ctx} carte={c} colonne={colonne} tint={tint} horizontale={horizontale} />
            ))}
          </ul>
        ) : (
          <p className="m-0 py-1 text-sm text-texte-discret">{ctx.filtre ? "Aucune carte ne correspond." : "Aucune carte."}</p>
        )}
      </div>

      {colonne.on_hold_enabled && (
        <div className="mt-3" data-testid="zone-attente-bloc">
          <h3 className="m-0 border-t border-dashed border-loam-400 pt-2 text-xs font-semibold uppercase tracking-[0.12em] text-encre-douce">En attente</h3>
          <div {...(writable ? zoneProps("attente") : {})} className={`mt-2 min-h-8 rounded ${survol === "attente" ? "ring-2 ring-brand-500" : ""}`} data-testid="zone-attente">
            {enAttente.length > 0 ? (
              <ul aria-label={`Cartes en attente de la colonne ${colonne.name}`} className={`m-0 list-none gap-2 p-0 ${horizontale ? "flex flex-wrap" : "flex flex-col"}`}>
                {enAttente.map((c) => (
                  <CarteVue key={c.id} ctx={ctx} carte={c} colonne={colonne} tint={tint} horizontale={horizontale} />
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-texte-discret">Rien en attente.</p>
            )}
          </div>
        </div>
      )}

      {writable && (
        <Link
          to={`/projets/${ctx.projetId}/tableaux/${ctx.donnees.tableau.id}/cartes/nouvelle?colonne=${colonne.id}`}
          className={`mt-3 flex min-h-11 items-center justify-center rounded-lg border border-dashed border-loam-400 px-3 text-sm text-encre no-underline hover:border-brand-400 hover:bg-survol-liste ${focus}`}
        >
          Ajouter une carte
          {" "}<span className="sr-only">dans {colonne.name}</span>
        </Link>
      )}
    </section>
  );
}



const BasculeRepli = forwardRef<HTMLButtonElement, { colonne: Colonne; replie: boolean; onClick: () => void; writable: boolean }>(function BasculeRepli(
  { colonne, replie, onClick, writable },
  ref,
) {
  if (!writable || !colonne.collapsible) return null;
  return (
    <button
      ref={ref}
      type="button"
      onClick={onClick}
      aria-expanded={!replie}
      data-bascule-colonne={colonne.id}
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
    >
      <span aria-hidden="true">{replie ? "⤢" : "⤡"}</span>
      <span className="sr-only">{replie ? `Déplier la colonne ${colonne.name}` : `Replier la colonne ${colonne.name}`}</span>
    </button>
  );
});

function Guetteurs({ colonne }: { colonne: Colonne }) {
  return (
    <div className="mt-2 flex flex-wrap items-center gap-1.5 text-xs text-encre-douce">
      {colonne.guetteurs.length > 0 ? (
        <>
          <span>Suivi par</span>
          <ul aria-label="Personnes qui suivent cette colonne" className="m-0 flex list-none gap-1 p-0">
            {colonne.guetteurs.map((g, i) => (
              <li key={g.id ?? i}>
                <span aria-hidden="true">
                  <Avatar name={g.name} size={22} />
                </span>
                <span className="sr-only">{g.name}</span>
              </li>
            ))}
          </ul>
        </>
      ) : (
        <span>Personne ne suit</span>
      )}
    </div>
  );
}

function CarteVue({ ctx, carte, colonne, tint, horizontale }: { ctx: Ctx; carte: CarteResume; colonne: Colonne; tint: string | undefined; horizontale: boolean }) {
  const termine = colonne.kind === "done";
  const retard = carte.due_on !== null && !termine && enRetard(carte.due_on, ctx.donnees.date);
  const [deplace, setDeplace] = useState(false);
  const declencheur = useRef<HTMLButtonElement>(null);
  const apres = useFocusApres();
  const sous = carte.sous_taches;

  return (
    <li
      data-carte-id={carte.id}
      draggable={ctx.writable}
      onDragStart={(e) => {
        ctx.setGlisse(carte.id);
        e.dataTransfer.setData("text/plain", `carte-${carte.id}`);
        e.dataTransfer.effectAllowed = "move";
      }}
      onDragEnd={() => ctx.setGlisse(null)}
      style={tint ? { backgroundColor: `color-mix(in srgb, ${tint} 7%, white)` } : undefined}
      className={`rounded border border-encre/10 px-3 py-2 ${tint ? "" : "bg-white"} ${ctx.glisse === carte.id ? "opacity-50" : ""} ${horizontale ? "w-64 shrink-0" : ""}`}
    >
      <Link
        to={`/projets/${ctx.projetId}/cartes/${carte.id}`}
        data-carte-lien={carte.id}
        draggable={false}
        className={`inline-flex min-h-11 w-full items-center text-sm leading-snug [overflow-wrap:anywhere] ${termine ? "text-texte-discret line-through" : "text-encre"} hover:underline ${focus}`}
      >
        {carte.title}
      </Link>
      <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
        {carte.due_on && (
          <span className={retard ? "font-bold text-alerte" : ""}>
            <span className="sr-only">Échéance le </span>
            <time dateTime={carte.due_on}>{echeanceCourte(carte.due_on)}</time>
            {retard && <span className="sr-only"> (en retard)</span>}
          </span>
        )}
        {sous && (
          <span className="rounded-full bg-tuile-lavande px-1.5" title="Sous-tâches">
            <span aria-hidden="true">
              {sous.done}/{sous.total}
            </span>
            <span className="sr-only">
              {sous.done} sous-tâche{sous.done > 1 ? "s" : ""} faite{sous.done > 1 ? "s" : ""} sur {sous.total}
            </span>
          </span>
        )}
        <Assignes personnes={carte.assignees} />
        {ctx.writable && (
          <button
            ref={declencheur}
            type="button"
            aria-expanded={deplace}
            onClick={() => setDeplace((v) => !v)}
            className={`ml-auto inline-flex min-h-11 items-center px-2 text-sm text-encre underline ${focus}`}
          >
            Déplacer{" "}<span className="sr-only">la carte {carte.title}</span>
          </button>
        )}
      </div>
      {deplace && (
        <PanneauDeplacer
          ctx={ctx}
          carte={carte}
          colonne={colonne}
          onFermer={() => {
            setDeplace(false);
            apres(() => declencheur.current ?? document.querySelector<HTMLElement>(`[data-carte-lien="${carte.id}"]`));
          }}
        />
      )}
    </li>
  );
}

// L'alternative au glisser : la destination et la position, au clavier comme au toucher.
function PanneauDeplacer({ ctx, carte, colonne, onFermer }: { ctx: Ctx; carte: CarteResume; colonne: Colonne; onFermer: () => void }) {
  const id = useId();
  const destinations = ctx.donnees.colonnes.flatMap((c) => [
    { valeur: String(c.id), libelle: c.name },
    ...(c.on_hold_enabled ? [{ valeur: `${c.id}:hold`, libelle: `${c.name} : en attente` }] : []),
  ]);
  const courante = `${colonne.id}${carte.on_hold ? ":hold" : ""}`;
  const [vers, setVers] = useState(courante);
  const dest = lireDestination(vers);
  const cible = ctx.donnees.colonnes.find((c) => c.id === dest.colonneId)!;
  const zone: Zone = dest.enAttente ? "attente" : "actives";
  const voisines = cible.cartes.filter((c) => c.id !== carte.id && c.on_hold === dest.enAttente);
  const rangActuel = vers === courante ? colonne.cartes.filter((c) => c.on_hold === carte.on_hold).findIndex((c) => c.id === carte.id) : voisines.length;
  const [rang, setRang] = useState(String(rangActuel));
  const select = useRef<HTMLSelectElement>(null);
  useEffect(() => select.current?.focus(), []);
  // Changer de destination replace la position en dernier.
  useEffect(() => setRang(String(vers === courante ? rangActuel : voisines.length)), [vers]); // eslint-disable-line react-hooks/exhaustive-deps

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    const i = Number(rang);
    const bouge = vers !== courante || i !== rangActuel;
    if (!bouge) return onFermer();
    ctx.deplacer(carte, { colonneId: dest.colonneId, enAttente: dest.enAttente, position: positionPour(cible, carte.id, zone, i) }, destinations.find((d) => d.valeur === vers)?.libelle ?? cible.name);
    onFermer();
  };

  return (
    <form onSubmit={envoyer} onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), onFermer())} className="mt-2 flex flex-col gap-2 rounded-lg border border-encre/10 bg-white p-3" aria-label={`Déplacer la carte ${carte.title}`}>
      <label htmlFor={`${id}-vers`} className={etiquette}>
        Déplacer vers
      </label>
      <select id={`${id}-vers`} ref={select} value={vers} onChange={(e) => setVers(e.target.value)} className={champ}>
        {destinations.map((d) => (
          <option key={d.valeur} value={d.valeur}>
            {d.libelle}
          </option>
        ))}
      </select>
      <label htmlFor={`${id}-rang`} className={etiquette}>
        Position
      </label>
      <select id={`${id}-rang`} value={rang} onChange={(e) => setRang(e.target.value)} className={champ}>
        {Array.from({ length: voisines.length + 1 }, (_, i) => (
          <option key={i} value={i}>
            {i === 0 ? "En premier" : i === voisines.length ? "En dernier" : `Après « ${voisines[i - 1]!.title} »`}
            {vers === courante && i === rangActuel ? " (actuelle)" : ""}
          </option>
        ))}
      </select>
      <div className="flex flex-wrap gap-2">
        <button type="submit" className={principal}>
          Déplacer
        </button>
        <button type="button" onClick={onFermer} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function MenuColonne({ ctx, colonne, rang }: { ctx: Ctx; colonne: Colonne; rang?: Rang }) {
  const [ouvert, setOuvert] = useState(false);
  const [mode, setMode] = useState<null | "renommer" | "jeter" | "archiver">(null);
  const [titre, setTitre] = useState(colonne.title);
  const [erreur, setErreur] = useState<string | null>(null);
  const [erreurNom, setErreurNom] = useState<string | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const idMenu = useId();
  const regler = useRegler(ctx.projetId);
  const archiver = useArchiverColonne(ctx.projetId);
  const jeter = useJeterColonne(ctx.projetId);
  const guetter = useGuetter(ctx.projetId);
  const apres = useFocusApres();
  const champTitre = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (mode === "renommer") champTitre.current?.focus();
  }, [mode]);

  const fermer = () => {
    setOuvert(false);
    setMode(null);
    setErreur(null);
    setErreurNom(null);
    apres(() => declencheur.current);
  };
  const reglerEtDire = (reglages: Parameters<typeof regler.mutate>[0]["reglages"], dit: string, apresOk?: () => void) => {
    if (regler.isPending) return;
    setErreur(null);
    regler.mutate(
      { hubId: ctx.hubId, id: colonne.id, reglages },
      {
        onSuccess: () => {
          ctx.annoncer(dit);
          if (apresOk) apresOk();
          else fermer();
        },
        onError: (e) => setErreur(refus(e, "Le réglage n'a pas été enregistré. Réessaie.")),
      },
    );
  };

  // La colonne disparaît avec son menu : le focus va au menu de la colonne de
  // travail précédente, sinon à « Ajouter une colonne », sinon au titre.
  const apresRetrait = () => {
    const travail = ctx.donnees.colonnes.filter((c) => c.kind === "normal");
    const avant = travail[travail.findIndex((c) => c.id === colonne.id) - 1];
    ctx.focusPage(...(avant ? [`[data-menu-colonne="${avant.id}"]`] : []), "[data-ajouter-colonne]");
  };

  const item = `flex min-h-11 w-full items-center rounded px-2 text-left text-sm text-encre hover:bg-survol-liste ${focus}`;

  return (
    <div className="relative">
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        aria-controls={ouvert ? idMenu : undefined}
        data-menu-colonne={colonne.id}
        onClick={() => (ouvert ? fermer() : setOuvert(true))}
        className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste ${focus}`}
      >
        <span aria-hidden="true">•••</span>
        <span className="sr-only">Actions de la colonne {colonne.name}</span>
      </button>
      {ouvert && (
        <div
          id={idMenu}
          role="group"
          aria-label={`Actions de la colonne ${colonne.name}`}
          onKeyDown={(e) => e.key === "Escape" && (e.preventDefault(), fermer())}
          className="absolute right-0 z-10 mt-1 flex w-64 max-w-[85vw] flex-col gap-1 rounded-lg border border-encre/10 bg-white p-2 shadow-lg"
        >
          {erreur && (
            <p role="alert" className="m-0 px-2 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <Link to={`/projets/${ctx.projetId}/tableaux/${ctx.donnees.tableau.id}/cartes/nouvelle?colonne=${colonne.id}`} className={`${item} no-underline`}>
            Ajouter une carte
          </Link>

          {colonne.renamable &&
            (mode === "renommer" ? (
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!titre.trim()) {
                    setErreurNom("Le nom ne peut pas être vide.");
                    champTitre.current?.focus();
                    return;
                  }
                  setErreurNom(null);
                  reglerEtDire({ title: titre.trim() }, `Colonne renommée en « ${titre.trim()} ».`);
                }}
                className="flex flex-col gap-2 px-2 py-1"
                noValidate
              >
                <label htmlFor={`${idMenu}-nom`} className={etiquette}>
                  Nom de la colonne
                </label>
                <input
                  id={`${idMenu}-nom`}
                  ref={champTitre}
                  value={titre}
                  onChange={(e) => setTitre(e.target.value)}
                  aria-invalid={erreurNom ? true : undefined}
                  aria-describedby={erreurNom ? `${idMenu}-nom-erreur` : undefined}
                  className={champ}
                />
                {erreurNom && (
                  <p id={`${idMenu}-nom-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
                    {erreurNom}
                  </p>
                )}
                <div className="flex gap-2">
                  <button type="submit" className={principal}>
                    Enregistrer
                  </button>
                  <button type="button" onClick={() => (setErreurNom(null), setMode(null))} className={secondaire}>
                    Annuler
                  </button>
                </div>
              </form>
            ) : (
              <button type="button" onClick={() => (setTitre(colonne.title), setErreurNom(null), setMode("renommer"))} className={item}>
                Renommer
              </button>
            ))}

          {colonne.kind === "normal" && rang && (
            <>
              <button type="button" disabled={rang.precedente === null} onClick={() => ctx.deplacerColonne(colonne.id, rang.precedente)} className={`${item} disabled:opacity-50`}>
                Monter (vers la gauche)
              </button>
              <button
                type="button"
                disabled={rang.suivante === null}
                onClick={() => {
                  const apresSuivante = ctx.donnees.colonnes.filter((c) => c.kind === "normal").findIndex((c) => c.id === rang.suivante);
                  const travail = ctx.donnees.colonnes.filter((c) => c.kind === "normal");
                  ctx.deplacerColonne(colonne.id, travail[apresSuivante + 1]?.id ?? null);
                }}
                className={`${item} disabled:opacity-50`}
              >
                Descendre (vers la droite)
              </button>
            </>
          )}

          {colonne.renamable && (
            <fieldset className="m-0 border-0 px-2 py-1">
              <legend className="p-0 text-sm font-bold text-encre">Couleur</legend>
              <div className="mt-1 flex flex-wrap gap-1">
                {[...ctx.donnees.couleurs, null].map((c) => (
                  <button
                    key={c ?? "aucune"}
                    type="button"
                    aria-pressed={colonne.color === c}
                    onClick={() => reglerEtDire({ color: c }, c ? `Couleur : ${NOMS_DE_COULEUR[c]?.toLowerCase() ?? c}.` : "Couleur retirée.")}
                    style={c ? { backgroundColor: teinte(c) } : undefined}
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-full border-2 text-sm ${colonne.color === c ? "border-loam-900" : "border-encre/20"} ${focus}`}
                  >
                    <span aria-hidden="true">{c === null ? "✕" : colonne.color === c ? "✓" : ""}</span>
                    <span className="sr-only">{c ? NOMS_DE_COULEUR[c] : "Aucune couleur"}</span>
                  </button>
                ))}
              </div>
            </fieldset>
          )}

          {colonne.holdable && (
            <button
              type="button"
              onClick={() =>
                reglerEtDire(
                  { on_hold_enabled: !colonne.on_hold_enabled },
                  colonne.on_hold_enabled ? "Zone « En attente » désactivée." : "Zone « En attente » activée.",
                )
              }
              className={item}
            >
              {colonne.on_hold_enabled ? "Désactiver la zone « En attente »" : "Activer la zone « En attente »"}
            </button>
          )}

          <button
            type="button"
            aria-pressed={colonne.guette}
            onClick={() =>
              guetter.mutate(
                { hubId: ctx.hubId, id: colonne.id, guetter: !colonne.guette },
                {
                  onSuccess: () => {
                    ctx.annoncer(colonne.guette ? `Tu ne suis plus la colonne « ${colonne.name} ».` : `Tu suis la colonne « ${colonne.name} ».`);
                    fermer();
                  },
                  onError: (e) => setErreur(refus(e, "Le suivi n'a pas été enregistré.")),
                },
              )
            }
            className={item}
          >
            {colonne.guette ? "Ne plus suivre cette colonne" : "Suivre cette colonne"}
          </button>

          {colonne.removable && (
            <div className="mt-1 flex flex-col gap-1 border-t border-encre/10 pt-2">
              {mode === "archiver" ? (
                <ConfirmationEnLigne
                  texte={`Archiver la colonne « ${colonne.name} » avec ses cartes ?`}
                  libelle="Archiver la colonne"
                  envoi={archiver.isPending}
                  onConfirmer={() =>
                    archiver.mutate(
                      { hubId: ctx.hubId, id: colonne.id },
                      {
                        onSuccess: () => {
                          ctx.annoncer(`Colonne « ${colonne.name} » archivée avec ses cartes.`);
                          apresRetrait();
                        },
                        onError: (e) => setErreur(refus(e, "La colonne n'a pas pu être archivée.")),
                      },
                    )
                  }
                  onAnnuler={() => setMode(null)}
                />
              ) : (
                <button type="button" onClick={() => setMode("archiver")} className={item}>
                  Archiver la colonne
                </button>
              )}
              {mode === "jeter" ? (
                <ConfirmationEnLigne
                  texte={`Mettre la colonne « ${colonne.name} » à la corbeille ?`}
                  libelle="Mettre la colonne à la corbeille"
                  danger
                  envoi={jeter.isPending}
                  onConfirmer={() =>
                    jeter.mutate(
                      { hubId: ctx.hubId, id: colonne.id },
                      {
                        onSuccess: () => {
                          ctx.annoncer(`Colonne « ${colonne.name} » mise à la corbeille.`);
                          apresRetrait();
                        },
                        onError: (e) => setErreur(refus(e, "La colonne n'a pas pu être mise à la corbeille.")),
                      },
                    )
                  }
                  onAnnuler={() => setMode(null)}
                />
              ) : (
                <button type="button" onClick={() => setMode("jeter")} className={`${item} text-alerte`}>
                  Mettre à la corbeille
                </button>
              )}
            </div>
          )}
        </div>
      )}
    </div>
  );
}

export { positionPour };
