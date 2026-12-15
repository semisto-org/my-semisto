import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  creerMouvement,
  ecarterMouvement,
  enregistrerChampMouvement,
  euros,
  messageRefusMouvement,
  modifierMouvement,
  refusDe,
  supprimerMouvement,
  useMouvement,
  useMouvements,
  type CompteMouvement,
  type FicheMouvement,
  type LigneMouvement,
  type ListeMouvements,
  type Refus,
} from "../../api/administratif";
import { versSaisie } from "../../lib/montantSaisi";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import {
  ChargementFiche,
  Fermer,
  Journal,
  Onglets,
  OuvrirDetail,
  Suppression,
  avec as avecBase,
  editables,
  jour,
  lien,
  useTableauPieces,
  useTitreFiche,
  type Aller,
  type Cellules,
  type Ecran,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 : les Mouvements d'Administratif, le grand livre (v1 `administratio/transactions`).
// Tous les mouvements du hub, tous comptes confondus : les onglets du
// rapprochement, la recherche et le compte, le tableau aux colonnes choisies,
// l'entrée et la sortie en deux colonnes avec leurs totaux, sept cellules qui
// se modifient sur place. Un mouvement venu de la banque, né d'une pièce payée
// en espèces ou rapproché garde sa date, son compte et son montant. Le tiroir
// (`?piece=`) est sa fiche ET son formulaire, comme en v1, avec Écarter ou
// Remettre dans la file, le journal et la suppression ; `?piece=nouveau` saisit
// un mouvement à la main.

const ECRAN: Ecran = {
  base: "/administratif/mouvements",
  singulier: "mouvement",
  pluriel: "mouvements",
  Nom: "Mouvement",
  recherche: "Tiers, libellé ou catégorie",
  vide: "Le grand livre se remplira au fur et à mesure des mouvements.",
  masculin: true,
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);

// Pourquoi une cellule ne bouge pas, dit en texte.
const GEL: Record<string, string> = {
  bank: "venu de l'extrait bancaire : la date, le compte et le montant suivent la banque",
  cash_piece: "né d'une pièce payée en espèces : la date, le compte et le montant suivent la pièce",
  reconciled: "rapproché d'une pièce : défais le rapprochement pour changer la date, le compte ou le montant",
};
const raisonGel = (d: LigneMouvement) => (d.fiscal_locked ? "exercice clôturé" : d.frozen ? GEL[d.frozen] : null);

const SOURCES: Record<string, string> = { bank: "Extrait bancaire", manual: "Saisie manuelle", cash: "Pièce en espèces" };

const REFUS_SUPPRESSION: Record<string, string> = {
  rapprochee: "Ce mouvement est rapproché d'une pièce : défais d'abord le rapprochement, puis supprime-le.",
  piece_especes: "Ce mouvement est né d'une pièce payée en espèces : il suit sa pièce et ne se supprime pas seul.",
  exercice_cloture: "Ce mouvement est dans un exercice clôturé : il ne se supprime plus.",
};

const signe = (cents: number) => `${cents < 0 ? "−" : "+"}${euros(Math.abs(cents))}`;
const nomDe = (d: { counterpart: string | null; memo: string | null }) => d.counterpart || d.memo || null;

export function Mouvements() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useMouvements(params, lentille === true);
  const nouveau = params.get("piece") === "nouveau";
  const piece = nouveau ? null : Number(params.get("piece")) || null;
  const t = useTableauPieces<LigneMouvement>({
    ecran: ECRAN,
    liste: requete.data,
    cle: "mouvements",
    cleFiche: "mouvement",
    enregistrerChamp: enregistrerChampMouvement,
    nom: nomDe,
  });
  const cellule: Cellules<LigneMouvement, ListeMouvements> = { ...t.cellule, options: requete.data ?? null };

  return (
    <CadreAdministratif
      titre="Mouvements"
      ecran="transactions"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices", "tous comptes confondus"].join(" · ")}
      actions={() => (
        <>
          <Link
            to={avecBase("/administratif/coda", new URLSearchParams(), { structure_id: params.get("structure_id"), exercice: params.get("exercice") })}
            className={`${bouton} border border-encre/10 bg-white text-encre`}
          >
            Importer un extrait
          </Link>
          <Link to={avec(params, { piece: "nouveau" })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau mouvement
          </Link>
        </>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.annonce}
          </p>
          <Onglets ecran={ECRAN} liste={l} />
          <Filtres liste={l} />
          {l.lignes.length === 0 ? (
            <Vide liste={l} />
          ) : (
            <>
              {l.tronque && l.plafond && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} mouvements les plus récents sont affichés, sur {l.totaux.count.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Tableau<LigneMouvement>
                legende="Mouvements"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${l.totaux.count === 1 ? "1 mouvement" : `${l.totaux.count.toLocaleString("fr-BE")} mouvements`}`}
                onColonnes={t.poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id) }))}
                ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id) })} nom={nomDe(d)} />}
              />
            </>
          )}
          {(piece !== null || nouveau) && (
            <TiroirMouvement
              id={piece}
              liste={l}
              titre={l.lignes.find((d) => d.id === piece) ?? null}
              aller={(changements) => naviguer(avec(params, changements), { replace: true })}
              annoncer={t.setAnnonce}
              onFermer={t.fermerTiroir}
              onSupprimee={t.supprimee}
              retour={t.retour}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// ── Filtres et liste vide ────────────────────────────────────────────────────

// « Réinitialiser les filtres » disparaît avec eux : le focus va au champ de
// recherche, à défaut au titre de la page (comme Dépenses et Recettes).
const reinitialisation = { demandee: false };

// La recherche et le compte (v1 `liste_filtres`) s'appliquent au bouton « Filtrer ».
function Filtres({ liste }: { liste: ListeMouvements }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const location = useLocation();
  const f = liste.filtres;
  // Lu dans l'adresse, jamais dans la réponse précédente encore affichée.
  const initial = () => ({ q: params.get("q") ?? "", cash_account_id: params.get("cash_account_id") ?? "" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  const recherche = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.demandee || f.actifs) return;
    reinitialisation.demandee = false;
    (recherche.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.actifs]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { ...v, piece: null }));
  };
  const solde = liste.totaux.credit_cents - liste.totaux.debit_cents;
  return (
    <form role="search" aria-label="Filtrer les mouvements" onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-[2fr_1fr_auto]`}>
      <label className={etiquette}>
        Recherche
        <input ref={recherche} type="search" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={ECRAN.recherche} className={`${champ} border-filet-champ`} />
      </label>
      {liste.comptes.length > 1 ? (
        <label className={etiquette}>
          Compte
          <select value={v.cash_account_id} onChange={(e) => setV({ ...v, cash_account_id: e.target.value })} className={`${champ} border-filet-champ`}>
            <option value="">Tous les comptes</option>
            {liste.comptes.map((c) => (
              <option key={c.id} value={String(c.id)}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      ) : (
        <span className="hidden sm:block" />
      )}
      <div className="flex flex-wrap items-end gap-2">
        <button type="submit" className={`${bouton} bg-encre text-white`}>
          Filtrer
        </button>
        {f.actifs && (
          <Link to={avec(params, { q: null, cash_account_id: null, piece: null })} onClick={() => (reinitialisation.demandee = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
      <p className="m-0 text-xs text-texte-discret sm:col-span-3" data-testid="resume">
        {liste.totaux.count === 0 ? "Aucun mouvement" : liste.totaux.count === 1 ? "1 mouvement" : `${liste.totaux.count.toLocaleString("fr-BE")} mouvements`} · solde{" "}
        <strong className="tabular-nums text-encre">{signe(solde)}</strong>
      </p>
    </form>
  );
}

function Vide({ liste }: { liste: ListeMouvements }) {
  const [params] = useSearchParams();
  return (
    <div className={`${carte} p-6`} data-testid="liste-vide">
      {liste.aucun ? (
        <>
          <h2 className="m-0 text-xl font-black text-encre">Aucun mouvement</h2>
          <p className="mb-0 mt-2 text-encre-douce">{ECRAN.vide}</p>
        </>
      ) : (
        <>
          <p className="m-0 text-encre-douce">Aucun mouvement dans ce filtre.</p>
          {liste.filtres.actifs && (
            <Link to={avec(params, { q: null, cash_account_id: null })} onClick={() => (reinitialisation.demandee = true)} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function Compte({ compte }: { compte: CompteMouvement | null }) {
  return compte ? <span className="inline-flex rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">{compte.name}</span> : null;
}

// Les sept cellules de la v1 (`champs_en_ligne`) : date, compte, tiers,
// libellé, catégorie, entrée et sortie. Une cellule que le mouvement garde
// (`edit_fields` ne la nomme pas) se lit sans se modifier, et dit pourquoi.
function definitions(liste: ListeMouvements, params: URLSearchParams, cellule: Cellules<LigneMouvement, ListeMouvements>): Record<string, DefinitionColonne<LigneMouvement>> {
  const editable = editables<LigneMouvement>(liste.colonnes.libelles, cellule);
  const garde = (champ: string) => (d: LigneMouvement) => (d.edit_fields.includes(champ) ? null : (raisonGel(d) ?? "ne se modifie pas"));
  const comptes = liste.comptes.map((c) => ({ cle: String(c.id), libelle: c.name }));
  // Entrée et sortie : la colonne dit le sens ; taper dans la colonne vide
  // retourne le mouvement. Figé, le côté vide reste muet.
  const cote = (colonne: "credit" | "debit") => {
    const sens = colonne === "credit" ? "in" : "out";
    const rendu = editable(
      colonne,
      colonne,
      (d) =>
        d.direction === sens ? (
          <span className={`tabular-nums ${sens === "in" ? "font-bold text-encre" : "text-encre"}`}>{euros(Math.abs(d.amount_cents))}</span>
        ) : null,
      (d) => (d.direction === sens ? versSaisie(d.amount_cents) : ""),
      { type: "montant" },
      { figee: garde(colonne) },
    );
    return (d: LigneMouvement) => (d.direction !== sens && !d.edit_fields.includes(colonne) ? null : rendu(d));
  };

  return {
    date: { rendu: editable("date", "date", (d) => jour(d.date), (d) => d.date ?? "", { type: "date" }, { figee: garde("date") }) },
    account: {
      rendu: editable("account", "cash_account_id", (d) => <Compte compte={d.cash_account} />, (d) => String(d.cash_account_id), { type: "choix", options: comptes }, {
        figee: garde("cash_account_id"),
      }),
    },
    counterpart: {
      rendu: editable(
        "counterpart",
        "counterpart",
        (d) => (
          <Link
            to={avec(params, { piece: String(d.id) })}
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
          >
            {d.counterpart || "Sans tiers"}
          </Link>
        ),
        (d) => d.counterpart ?? "",
        { type: "texte" },
        { declencheur: "crayon", figee: garde("counterpart") },
      ),
    },
    memo: { rendu: editable("memo", "memo", (d) => d.memo && <span className="block max-w-72 truncate text-xs text-encre-douce">{d.memo}</span>, (d) => d.memo ?? "", { type: "texte" }, { figee: garde("memo") }) },
    category: {
      rendu: editable(
        "category",
        "category",
        (d) => d.category && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">{d.category}</span>,
        (d) => d.category ?? "",
        { type: "texte", suggestions: liste.categories },
        { figee: garde("category") },
      ),
    },
    reconciliation: { rendu: (d) => <Rapprochement ligne={d} /> },
    source: { rendu: (d) => <span className="text-xs text-texte-discret">{SOURCES[d.source_kind]}</span> },
    credit: { droite: true, rendu: cote("credit"), total: euros(liste.totaux.credit_cents) },
    debit: { droite: true, rendu: cote("debit"), total: euros(liste.totaux.debit_cents) },
  };
}

// La pièce rapprochée (un lien), écarté, ou né d'une pièce en espèces. Un
// mouvement à rapprocher n'est pas signalé ici : il a son onglet.
function Rapprochement({ ligne }: { ligne: LigneMouvement }) {
  if (ligne.source_kind === "cash") return <span className="rounded-full bg-tuile-ble px-1.5 py-0.5 text-xs font-bold text-ton-attention">Espèces</span>;
  const doc = ligne.reconciled_document;
  if (doc)
    return doc.url ? (
      <Lien url={doc.url} className={`inline-flex min-h-11 max-w-56 items-center truncate text-xs font-bold text-ton-succes underline ${focus}`}>
        Rapproché · {doc.name || "Sans libellé"}
      </Lien>
    ) : (
      <span className="text-xs font-bold text-ton-succes">Rapproché · {doc.name || "Sans libellé"}</span>
    );
  if (ligne.status === "ignored") return <span className="rounded-full bg-tuile-lavande px-1.5 py-0.5 text-xs font-bold text-encre-douce">Écarté</span>;
  return null;
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirMouvement({
  id,
  liste,
  titre,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number | null;
  liste: ListeMouvements;
  titre: LigneMouvement | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useMouvement(id);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {id === null ? (
        <Nouveau liste={liste} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} />
      ) : requete.data ? (
        <Fiche key={requete.data.id} fiche={requete.data} liste={liste} titreId={titreId} annoncer={annoncer} onFermer={onFermer} onSupprimee={() => onSupprimee(requete.data!.id)} />
      ) : (
        <ChargementFiche
          titreId={titreId}
          titre={(titre && nomDe(titre)) ?? "Mouvement"}
          erreur={requete.isError ? "Impossible de charger ce mouvement." : null}
          onFermer={onFermer}
        />
      )}
    </Tiroir>
  );
}

type Saisie = { cash_account_id: string; direction: "in" | "out"; amount_euros: string; date: string; counterpart: string; memo: string; category: string };

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

// Les champs d'un mouvement (v1 `transactions/_form` et le panneau) : compte,
// sens, montant tapé en texte, date, tiers, libellé, catégorie. `bloques` :
// ceux que le mouvement garde ; `figes` : tout sauf le libellé (exercice clôturé).
function ChampsMouvement({
  v,
  poser,
  liste,
  bloques,
  fige,
  refus,
  uid,
  premier,
}: {
  v: Saisie;
  poser: <K extends keyof Saisie>(cle: K, valeur: Saisie[K]) => void;
  liste: ListeMouvements;
  bloques: boolean;
  fige: boolean;
  refus: Refus | null;
  uid: string;
  premier?: React.Ref<HTMLSelectElement>;
}) {
  const invalide = (...cles: string[]) => cles.some((c) => (refus?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...cles: string[]) => (invalide(...cles) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});
  const grise = "border-encre/10 disabled:bg-fond-vide disabled:text-texte-discret";
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      {liste.comptes.length > 1 && (
        <label className={`${etiquette} sm:col-span-2`}>
          Compte
          <select ref={premier} value={v.cash_account_id} onChange={(e) => poser("cash_account_id", e.target.value)} disabled={bloques} className={`${champ} ${grise}`}>
            {liste.comptes.map((c) => (
              <option key={c.id} value={String(c.id)}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={etiquette}>
        Sens
        <select value={v.direction} onChange={(e) => poser("direction", e.target.value as Saisie["direction"])} disabled={bloques} className={`${champ} ${grise}`}>
          <option value="in">Entrée (+)</option>
          <option value="out">Sortie (−)</option>
        </select>
      </label>
      <label className={etiquette}>
        Montant, en euros
        <input
          type="text"
          inputMode="decimal"
          autoComplete="off"
          placeholder="0,00"
          value={v.amount_euros}
          onChange={(e) => poser("amount_euros", e.target.value)}
          disabled={bloques}
          className={`${champ} ${grise} tabular-nums`}
          {...aria("amount_euros", "amount_cents")}
        />
      </label>
      <label className={etiquette}>
        Date
        <input type="date" value={v.date} onChange={(e) => poser("date", e.target.value)} disabled={bloques} className={`${champ} ${grise}`} {...aria("date")} />
      </label>
      <label className={etiquette}>
        Tiers
        <input
          value={v.counterpart}
          onChange={(e) => poser("counterpart", e.target.value)}
          placeholder="ex. Fournisseur, client…"
          disabled={fige}
          className={`${champ} ${grise}`}
          {...aria("counterpart")}
        />
      </label>
      <label className={`${etiquette} sm:col-span-2`}>
        Libellé
        <textarea value={v.memo} onChange={(e) => poser("memo", e.target.value)} rows={3} placeholder="Communication ou note" className={`${champ} ${grise} py-2`} />
      </label>
      <label className={etiquette}>
        Catégorie
        <input value={v.category} onChange={(e) => poser("category", e.target.value)} list={`${uid}-categories`} autoComplete="off" disabled={fige} className={`${champ} ${grise}`} />
        <datalist id={`${uid}-categories`}>
          {liste.categories.map((c) => (
            <option key={c} value={c} />
          ))}
        </datalist>
      </label>
    </div>
  );
}

function Alerte({ refus, uid, alerte }: { refus: Refus | null; uid: string; alerte: React.RefObject<HTMLDivElement | null> }) {
  return refus ? (
    <div id={`${uid}-refus`} ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
      {messageRefusMouvement(refus)}
    </div>
  ) : null;
}

// Nouveau mouvement, saisi à la main : la caisse d'office quand le hub n'a qu'un compte.
function Nouveau({ liste, titreId, aller, annoncer, onFermer }: { liste: ListeMouvements; titreId: string; aller: Aller; annoncer: (t: string) => void; onFermer: () => void }) {
  const uid = useId();
  const client = useQueryClient();
  const compte = liste.filtres.cash_account_id ?? String(liste.comptes.find((c) => c.kind === "cash")?.id ?? liste.comptes[0]?.id ?? "");
  const [v, setV] = useState<Saisie>({ cash_account_id: compte, direction: "out", amount_euros: "", date: aujourdhui(), counterpart: "", memo: "", category: "" });
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const alerte = useRef<HTMLDivElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const poser = <K extends keyof Saisie>(cle: K, valeur: Saisie[K]) => setV((x) => ({ ...x, [cle]: valeur }));
  useEffect(() => titre.current?.focus(), []);
  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    creerMouvement({ ...v, cash_account_id: v.cash_account_id || undefined }).then(
      (tx) => {
        client.invalidateQueries({ queryKey: ["administratif", "mouvements"] });
        annoncer(`Mouvement « ${v.counterpart || v.memo || "Sans tiers"} » créé.`);
        aller({ piece: String(tx.id) });
      },
      (err) => {
        setEnvoi(false);
        setRefus(refusDe(err));
      },
    );
  };
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          Nouveau mouvement
        </h2>
        <Fermer onFermer={onFermer} />
      </header>
      <form onSubmit={envoyer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-mouvement">
        <Alerte refus={refus} uid={uid} alerte={alerte} />
        <ChampsMouvement v={v} poser={poser} liste={liste} bloques={false} fige={false} refus={refus} uid={uid} />
        <div className="sticky bottom-0 -mx-6 flex flex-wrap gap-2 border-t border-encre/7 bg-white px-6 py-3">
          <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
            {envoi ? "Enregistrement…" : "Créer le mouvement"}
          </button>
          <button type="button" onClick={onFermer} className={secondaire}>
            Annuler
          </button>
        </div>
      </form>
    </div>
  );
}

// La fiche d'un mouvement EST son formulaire (v1 `transactions/show`).
function Fiche({
  fiche,
  liste,
  titreId,
  annoncer,
  onFermer,
  onSupprimee,
}: {
  fiche: FicheMouvement;
  liste: ListeMouvements;
  titreId: string;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const titre = useTitreFiche();
  const initial = (): Saisie => ({
    cash_account_id: String(fiche.cash_account_id),
    direction: fiche.direction,
    amount_euros: versSaisie(fiche.amount_cents),
    date: fiche.date ?? "",
    counterpart: fiche.counterpart ?? "",
    memo: fiche.memo ?? "",
    category: fiche.category ?? "",
  });
  const [v, setV] = useState<Saisie>(initial);
  const [envoi, setEnvoi] = useState<"enregistrer" | "ecarter" | null>(null);
  const [refus, setRefus] = useState<Refus | null>(null);
  const [enregistre, setEnregistre] = useState(false);
  const alerte = useRef<HTMLDivElement>(null);
  const geste = useRef<HTMLButtonElement>(null);
  const poser = <K extends keyof Saisie>(cle: K, valeur: Saisie[K]) => {
    setEnregistre(false);
    setV((x) => ({ ...x, [cle]: valeur }));
  };
  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);

  const bloques = Boolean(fiche.frozen) || fiche.fiscal_locked;
  const relire = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "mouvements"] }),
      client.invalidateQueries({ queryKey: ["administratif", "mouvement", fiche.id] }),
    ]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi("enregistrer");
    setRefus(null);
    // N'envoie que ce que le mouvement laisse changer.
    const corps: Record<string, unknown> = { memo: v.memo };
    if (!fiche.fiscal_locked) Object.assign(corps, { counterpart: v.counterpart, category: v.category });
    if (!bloques) Object.assign(corps, { cash_account_id: v.cash_account_id, direction: v.direction, amount_euros: v.amount_euros, date: v.date });
    modifierMouvement(fiche.id, corps).then(
      () =>
        relire().then(() => {
          setEnvoi(null);
          // Le statut visible du formulaire l'annonce : une seule fois.
          setEnregistre(true);
        }),
      (err) => {
        setEnvoi(null);
        setRefus(refusDe(err));
      },
    );
  };

  // Écarter (frais bancaires, virement interne…) ou remettre dans la file. Le
  // bouton change de nom sans disparaître : le focus reste dessus.
  const ecartee = fiche.status === "ignored";
  const peutEcarter = !fiche.reconciled_document && fiche.source_kind !== "cash";
  const basculer = () => {
    if (envoi) return;
    setEnvoi("ecarter");
    setRefus(null);
    ecarterMouvement(fiche.id, !ecartee).then(
      () =>
        relire().then(() => {
          setEnvoi(null);
          annoncer(ecartee ? "Mouvement remis dans la file à rapprocher." : "Mouvement écarté : il quitte la file à rapprocher.");
        }),
      (err) => {
        setEnvoi(null);
        setRefus(refusDe(err));
      },
    );
  };

  const doc = fiche.reconciled_document;
  return (
    <article className="flex flex-col" data-testid="fiche-mouvement">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Compte compte={fiche.cash_account} />
          <span>{SOURCES[fiche.source_kind]}</span>
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {nomDe(fiche) ?? "Sans tiers"}
        </h2>
        <p className={`m-0 mt-2 text-2xl font-black tabular-nums ${fiche.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{signe(fiche.amount_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">{jour(fiche.date)}</p>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {fiche.exercice_cloture ? (
          <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">Exercice clôturé ({fiche.exercice_cloture}) : seul le libellé se corrige encore.</p>
        ) : (
          fiche.frozen && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">Ce mouvement est {GEL[fiche.frozen]}.</p>
        )}

        <section className="flex flex-col gap-2" data-testid="rapprochement">
          <h3 className="m-0 text-sm font-black text-encre">Rapprochement</h3>
          {doc ? (
            <p className="m-0 text-sm text-encre-douce">
              Rapproché avec{" "}
              {doc.url ? (
                <Lien url={doc.url} className={lien}>
                  {doc.name || "Sans libellé"}
                </Lien>
              ) : (
                (doc.name ?? "Sans libellé")
              )}
            </p>
          ) : fiche.source_kind === "cash" ? (
            <p className="m-0 text-sm text-encre-douce">Né d'une pièce payée en espèces.</p>
          ) : (
            <p className="m-0 text-sm text-encre-douce">{ecartee ? "Écarté : il n'attend pas de pièce." : "À rapprocher."}</p>
          )}
          {peutEcarter && (
            <button ref={geste} type="button" onClick={basculer} aria-disabled={envoi !== null || undefined} className={`${secondaire} self-start aria-disabled:opacity-50`}>
              {envoi === "ecarter" ? "Un instant…" : ecartee ? "Remettre dans la file" : "Écarter"}
            </button>
          )}
        </section>

        <form onSubmit={envoyer} noValidate className="flex flex-col gap-4" data-testid="formulaire-mouvement">
          <p role="status" className="m-0 text-sm font-bold text-ton-succes">
            {enregistre ? "Mouvement enregistré." : ""}
          </p>
          <Alerte refus={refus} uid={uid} alerte={alerte} />
          <ChampsMouvement v={v} poser={poser} liste={liste} bloques={bloques} fige={fiche.fiscal_locked} refus={refus} uid={uid} />
          <div>
            <button type="submit" aria-disabled={envoi !== null || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
              {envoi === "enregistrer" ? "Enregistrement…" : "Enregistrer"}
            </button>
          </div>
        </form>

        <Journal journal={fiche.journal} />
        <Suppression
          ecran={ECRAN}
          fiche={{ id: fiche.id, libelle: nomDe(fiche), suppression: fiche.suppression }}
          supprimer={supprimerMouvement}
          annoncer={annoncer}
          onSupprimee={onSupprimee}
          refus={REFUS_SUPPRESSION}
          explication="Le mouvement quitte le grand livre ; le journal des pièces le garde."
          libelleMotif="Motif de la suppression (mouvement saisi à la main)"
        />
      </div>
    </article>
  );
}
