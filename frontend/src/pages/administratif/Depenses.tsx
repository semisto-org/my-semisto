import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  enregistrerChamp,
  euros,
  messageRefus,
  refusDe,
  supprimerDepense,
  useDepense,
  useDepenses,
  useFormulaireDepense,
  type Colonnes,
  type FicheDepense,
  type LigneDepense,
  type ListeDepenses,
  type OptionsDepense,
} from "../../api/administratif";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { CelluleEditable, type Editeur, type Valeur } from "./CelluleEditable";
import { FormulaireDepense } from "./FormulaireDepense";
import { LogoCompte, nomsDesComptes } from "./LogoCompte";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 : les Dépenses d'Administratif (v1 `administratio/expenses`). Les onglets
// de statut comptés dans les autres filtres, les filtres de la v1 (mêmes
// paramètres d'adresse), le tableau aux colonnes choisies par la personne et
// aux cellules qui se modifient sur place, ses totaux sur tout le filtre, et le
// tiroir (`?piece=`, un lien qui se partage) : la fiche d'une pièce, son
// journal et sa suppression ; Modifier (`&mode=modifier`), Dupliquer
// (`?piece=nouvelle&dupliquer=`) et Nouvelle dépense (`?piece=nouvelle`).

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const STATUTS: Record<string, string> = {
  planned: "bg-loam-100 text-loam-700",
  processing: "bg-humus-50 text-humus-700",
  ready_for_payment: "bg-brand-50 text-brand-700",
  paid: "bg-success-50 text-success-700",
};

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jour = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null);
// Un montant en cents, tel qu'on le retape (« 1234,5 »), pour les champs du filtre.
const saisie = (cents: number | null) => (cents === null ? "" : String(cents / 100).replace(".", ","));

function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/depenses${q ? `?${q}` : ""}`;
}

export function Depenses() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useDepenses(params, lentille === true);
  const nouvelle = params.get("piece") === "nouvelle";
  const piece = nouvelle ? null : Number(params.get("piece")) || null;
  const modifier = params.get("mode") === "modifier";
  const dupliquer = Number(params.get("dupliquer")) || null;
  const [annonce, setAnnonce] = useState("");
  // Une pièce sortie du filtre par une cellule : le focus va à sa voisine une
  // fois la liste redessinée sans elle (pas avant : sa rangée, encore là,
  // emporterait le focus en disparaissant).
  const [sortie, setSortie] = useState<{ id: number; cible: number | null } | null>(null);
  useEffect(() => {
    if (!sortie || document.querySelector(`tr[data-cle="${sortie.id}"]`)) return;
    lienDeRangee(sortie.cible)?.focus();
    setSortie(null);
  }, [sortie, requete.data]);
  const [edition, setEdition] = useState<{ id: number; champ: string } | null>(null);
  // Les listes des cellules éditables (statuts, taux, fournisseurs…) : chargées
  // à la première ouverture d'une cellule, puis gardées.
  const [listes, setListes] = useState(false);
  const formulaire = useFormulaireDepense({ actif: lentille === true && listes });

  // Le choix de colonnes suit tout de suite, sans relire la liste.
  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListeDepenses>({ queryKey: ["administratif", "depenses"] }, (d) => (d ? { ...d, colonnes: c } : d));

  const cellule: Cellules = {
    edition,
    options: formulaire.data?.options ?? null,
    ouvrir: (id, champ) => {
      setListes(true);
      setAnnonce("");
      setEdition({ id, champ });
    },
    fermer: () => setEdition(null),
    enregistrer: (d, champ, colonne, valeur) => {
      const avant = requete.data?.lignes ?? [];
      return enregistrerChamp(d.id, champ, valeur).then((ligne) => {
        client.setQueriesData<ListeDepenses>({ queryKey: ["administratif", "depenses"] }, (x) =>
          x ? { ...x, lignes: x.lignes.map((r) => (r.id === ligne.id ? ligne : r)) } : x,
        );
        client.invalidateQueries({ queryKey: ["administratif", "depense", d.id] });
        const texte = `Modification enregistrée (${colonne.toLowerCase()}) pour « ${ligne.name ?? "Sans libellé"} ».`;
        // Les totaux et les onglets se relisent. Une pièce qui ne correspond
        // plus au filtre (À payer, puis payée) quitte la liste : le focus passe
        // à la rangée voisine, sinon au titre, et l'écran le dit.
        return client.invalidateQueries({ queryKey: ["administratif", "depenses"] }).then(() => {
          const reste = client
            .getQueriesData<ListeDepenses>({ queryKey: ["administratif", "depenses"], type: "active" })
            .some(([, x]) => x?.lignes.some((r) => r.id === ligne.id));
          if (reste) return setAnnonce(texte);
          setAnnonce(`${texte} Elle ne correspond plus au filtre et quitte la liste.`);
          setSortie({ id: ligne.id, cible: voisine(avant, ligne.id) });
        });
      });
    },
  };
  // Après une suppression, le focus va à la rangée voisine (lu par le tiroir
  // à sa fermeture) ; undefined : l'ouvreur, comme d'habitude.
  const retourApres = useRef<number | null | undefined>(undefined);
  const fermerTiroir = () => naviguer(avec(params, { piece: null, mode: null, dupliquer: null }), { replace: true });

  return (
    <CadreAdministratif
      titre="Dépenses"
      ecran="expenses"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={(l) => (
        <>
          {l.peppol_a_traiter > 0 && (
            <a href={l.liens.peppol} className={`${bouton} border border-[var(--color-pole-heroes)]/30 bg-[var(--color-pole-heroes-teinte)] text-[var(--color-pole-heroes)]`}>
              {l.peppol_a_traiter === 1 ? "1 facture Peppol à traiter" : `${l.peppol_a_traiter} factures Peppol à traiter`}
            </a>
          )}
          <Link to={avec(params, { piece: "nouvelle", mode: null, dupliquer: null })} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            Nouvelle dépense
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
            {annonce}
          </p>
          <Onglets liste={l} />
          <Filtres liste={l} />
          {l.lignes.length === 0 ? (
            <Vide liste={l} />
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-humus-50 px-4 py-3 text-sm text-humus-700" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} dépenses les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Tableau<LigneDepense>
                legende="Dépenses"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${l.total === 1 ? "1 dépense" : `${l.total.toLocaleString("fr-BE")} dépenses`}`}
                onColonnes={poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id), mode: null, dupliquer: null }))}
                ouvrir={(d) => (
                  <Link
                    to={avec(params, { piece: String(d.id), mode: null, dupliquer: null })}
                    data-ouvre-tiroir=""
                    title="Ouvrir le détail"
                    className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-loam-500 hover:bg-loam-900/5 hover:text-loam-900 ${focus}`}
                  >
                    <IconePanneau />
                    <span className="sr-only">Ouvrir le détail de « {d.name ?? "Sans libellé"} »</span>
                  </Link>
                )}
              />
            </>
          )}
          {(piece !== null || nouvelle) && (
            <TiroirDepense
              id={piece}
              modifier={modifier}
              dupliquer={nouvelle ? dupliquer : null}
              titre={l.lignes.find((d) => d.id === piece)?.name ?? null}
              aller={(changements) => naviguer(avec(params, { mode: null, dupliquer: null, ...changements }), { replace: true })}
              annoncer={setAnnonce}
              onFermer={fermerTiroir}
              onSupprimee={(id) => {
                retourApres.current = voisine(l.lignes, id);
                client.setQueriesData<ListeDepenses>({ queryKey: ["administratif", "depenses"] }, (x) =>
                  x ? { ...x, lignes: x.lignes.filter((r) => r.id !== id) } : x,
                );
                fermerTiroir();
              }}
              retour={() => {
                const cible = retourApres.current;
                if (cible === undefined) return null;
                retourApres.current = undefined;
                return lienDeRangee(cible);
              }}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

// La rangée voisine (la suivante, sinon la précédente) d'une pièce qui quitte la liste.
function voisine(lignes: LigneDepense[], id: number): number | null {
  const i = lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (lignes[i + 1] ?? lignes[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
function lienDeRangee(id: number | null): HTMLElement | null {
  const lien = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-ouvre-tiroir]`);
  return lien ?? document.querySelector<HTMLElement>("main h1");
}

// ── Onglets et filtres ───────────────────────────────────────────────────────

function Onglets({ liste }: { liste: ListeDepenses }) {
  const [params] = useSearchParams();
  return (
    <nav aria-label="Statut des dépenses" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {liste.onglets.map((o) => {
          const courant = (o.cle ?? null) === (liste.filtres.status ?? null);
          return (
            <li key={o.cle ?? "tous"} className="flex-none">
              <Link
                to={avec(params, { status: o.cle, piece: null })}
                aria-current={courant ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  courant ? "bg-encre font-bold text-white" : "text-loam-700 hover:bg-loam-900/5"
                }`}
              >
                {o.libelle}{" "}
                <span className={`text-xs tabular-nums ${courant ? "text-white/80" : "text-loam-600"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// Les filtres s'appliquent au bouton « Filtrer » (rien ne part en changeant
// une liste) ; « Sans justificatif » est une bascule, un lien.
function Filtres({ liste }: { liste: ListeDepenses }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const id = useId();
  const f = liste.filtres;
  const location = useLocation();
  const initial = () => ({
    q: f.q ?? "",
    quarter: f.quarter ?? "",
    pole_id: f.pole_id ?? "",
    project_id: f.project_id ?? "",
    montant_min: params.get("montant_min") ?? saisie(f.montant_min),
    montant_max: params.get("montant_max") ?? saisie(f.montant_max),
  });
  const [v, setV] = useState(initial);
  // L'adresse change (onglet, réinitialisation, retour) : le formulaire la suit.
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { ...v, piece: null }));
  };
  const champ = `min-h-11 w-full rounded-xl border border-loam-200 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-loam-600";
  const reinitialiser = avec(params, { q: null, quarter: null, pole_id: null, project_id: null, montant_min: null, montant_max: null, justificatif: null, piece: null });

  return (
    <form role="search" aria-label="Filtrer les dépenses" onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_1fr_1fr_1fr]`}>
      <label className={etiquette}>
        Recherche
        <input type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder="Libellé, fournisseur, catégorie" className={champ} />
      </label>
      <label className={etiquette}>
        Période
        <select value={v.quarter} onChange={(e) => setV({ ...v, quarter: e.target.value })} className={champ}>
          <option value="">Tous les trimestres</option>
          {f.options.trimestres.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={etiquette}>
        Pôle
        <select value={v.pole_id} onChange={(e) => setV({ ...v, pole_id: e.target.value })} className={champ}>
          <option value="">Tous les pôles</option>
          {f.options.poles.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      {f.options.projets.length > 0 ? (
        <label className={etiquette}>
          Projet ventilé
          <select value={v.project_id} onChange={(e) => setV({ ...v, project_id: e.target.value })} className={champ}>
            <option value="">Tous les projets</option>
            {f.options.projets.map((o) => (
              <option key={o.cle} value={o.cle}>
                {o.libelle}
              </option>
            ))}
          </select>
        </label>
      ) : (
        <span className="hidden xl:block" />
      )}
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0 sm:col-span-2 xl:col-span-1">
        <legend className="mb-1 p-0 text-xs font-bold text-loam-600">Montant TTC, en euros</legend>
        <div className="flex items-center gap-2">
          <label htmlFor={`${id}-min`} className="sr-only">
            Au moins
          </label>
          <input
            id={`${id}-min`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au moins"
            value={v.montant_min}
            onChange={(e) => setV({ ...v, montant_min: e.target.value })}
            className={champ}
          />
          <span aria-hidden="true" className="text-loam-600">
            à
          </span>
          <label htmlFor={`${id}-max`} className="sr-only">
            Au plus
          </label>
          <input
            id={`${id}-max`}
            type="text"
            inputMode="decimal"
            autoComplete="off"
            placeholder="Au plus"
            value={v.montant_max}
            onChange={(e) => setV({ ...v, montant_max: e.target.value })}
            className={champ}
          />
        </div>
      </fieldset>
      <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-3">
        <button type="submit" className={`${bouton} bg-encre text-white`}>
          Filtrer
        </button>
        <Link
          to={avec(params, { justificatif: f.justificatif ? null : "manquant", piece: null })}
          aria-current={f.justificatif ? "true" : undefined}
          className={`${bouton} border ${f.justificatif ? "border-danger-500/40 bg-danger-50 text-danger-700" : "border-loam-200 bg-white text-loam-800"}`}
        >
          Sans justificatif{" "}
          <span className="ml-2 text-xs tabular-nums">{f.sans_justificatif}</span>
        </Link>
        {f.actifs && (
          <Link to={reinitialiser} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function Vide({ liste }: { liste: ListeDepenses }) {
  const [params] = useSearchParams();
  const f = liste.filtres;
  const statut = liste.onglets.find((o) => o.cle && o.cle === f.status);
  const message = liste.aucune
    ? null
    : f.actifs
      ? "Aucune dépense ne correspond à ces filtres."
      : statut
        ? `Aucune dépense « ${statut.libelle} ».`
        : liste.contexte.structure
          ? `Aucune dépense pour ${liste.contexte.structure.nom}.`
          : "Aucune dépense ne correspond à ces filtres.";
  return (
    <div className={`${carte} p-6`} data-testid="liste-vide">
      {message ? (
        <>
          <p className="m-0 text-loam-700">{message}</p>
          {f.actifs && (
            <Link to={avec(params, { q: null, quarter: null, pole_id: null, project_id: null, montant_min: null, montant_max: null, justificatif: null })} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      ) : (
        <>
          <h2 className="m-0 text-xl font-black text-loam-900">Aucune dépense</h2>
          <p className="mb-0 mt-2 text-loam-700">Enregistre ici les factures, frais et autres sorties d'argent du hub.</p>
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

type Cellules = {
  edition: { id: number; champ: string } | null;
  options: OptionsDepense | null;
  ouvrir: (id: number, champ: string) => void;
  fermer: () => void;
  enregistrer: (d: LigneDepense, champ: string, colonne: string, valeur: Valeur) => Promise<unknown>;
};

// Les colonnes éditables : le champ de la liste blanche v1, l'éditeur, et la
// raison quand la cellule est figée (plusieurs taux, plusieurs projets).
function definitions(liste: ListeDepenses, params: URLSearchParams, cellule: Cellules): Record<string, DefinitionColonne<LigneDepense>> {
  const o = cellule.options;
  const libelle = (c: string) => liste.colonnes.libelles[c] ?? c;
  const editable = (
    colonne: string,
    champ: string,
    affichage: (d: LigneDepense) => ReactNode,
    valeur: (d: LigneDepense) => Valeur,
    editeur: Editeur | null,
    { figee, declencheur }: { figee?: (d: LigneDepense) => string | null; declencheur?: "crayon" } = {},
  ) => {
    return (d: LigneDepense) => {
      const raison = figee?.(d);
      if (raison)
        return (
          <span className="min-w-0 truncate">
            {affichage(d)}
            <span className="sr-only"> ({raison})</span>
          </span>
        );
      return (
        <CelluleEditable
          colonne={libelle(colonne)}
          affichage={affichage(d)}
          valeur={valeur(d)}
          editeur={editeur}
          declencheur={declencheur}
          ouvert={cellule.edition?.id === d.id && cellule.edition.champ === champ}
          onOuvrir={() => cellule.ouvrir(d.id, champ)}
          onFermer={cellule.fermer}
          onEnregistrer={(v) => cellule.enregistrer(d, champ, libelle(colonne), v)}
        />
      );
    };
  };
  const plusieursTaux = (d: LigneDepense) => (d.multi_taux ? "plusieurs taux : se modifie depuis la fiche" : null);
  const ouvrir = (d: LigneDepense) => (
    <Link
      to={avec(params, { piece: String(d.id), mode: null, dupliquer: null })}
      className={`inline-flex min-h-11 items-center font-bold text-loam-900 underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
    >
      {d.name ?? "Sans libellé"}
    </Link>
  );
  const fournisseur = (d: LigneDepense) =>
    d.supplier || d.especes ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.supplier && (
          <a href={d.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-loam-800 underline decoration-loam-300 underline-offset-2 ${focus}`}>
            {d.supplier.nom}
          </a>
        )}
        {d.especes && <span className="flex-none rounded-md bg-humus-50 px-1.5 text-xs font-bold text-humus-700">Espèces</span>}
      </span>
    ) : null;
  const poles = (d: LigneDepense) =>
    d.poles.length ? (
      <span className="flex gap-1">
        {d.poles.map((p) => (
          <span key={p.id} className="rounded-md bg-lichen-100 px-1.5 text-xs font-bold leading-5 text-lichen-700">
            {p.nom}
          </span>
        ))}
      </span>
    ) : null;
  const statut = (d: LigneDepense) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUTS[d.status.cle] ?? STATUTS.planned}`}>{d.status.libelle}</span>;

  return {
    date: { rendu: editable("date", "invoice_date", (d) => jour(d.date), (d) => d.valeurs.invoice_date ?? "", { type: "date" }) },
    number: { rendu: (d) => d.number && <span className="font-mono text-xs text-loam-700">{d.number}</span> },
    allocation: { rendu: (d) => (d.allocation ? "Oui" : "Non") },
    supplier: {
      rendu: editable("supplier", "supplier_contact_id", fournisseur, (d) => d.valeurs.supplier_contact_id ?? "", o && { type: "choix", options: o.contacts, vide: "Aucun fournisseur" }, {
        declencheur: "crayon",
      }),
    },
    name: { rendu: editable("name", "name", ouvrir, (d) => d.valeurs.name, { type: "texte" }, { declencheur: "crayon" }) },
    category: { rendu: editable("category", "category", (d) => d.category, (d) => d.valeurs.category, { type: "texte", suggestions: o?.categories }) },
    poles: { rendu: editable("poles", "pole_ids", poles, (d) => d.valeurs.pole_ids, o && { type: "multiple", options: o.poles }) },
    project: {
      rendu: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.valeurs.project_id ?? "", o && { type: "choix", options: o.projets, vide: "Aucun projet" }, {
        figee: (d) => (d.valeurs.plusieurs_projets ? "plusieurs projets : se répartit depuis la fiche" : null),
      }),
    },
    amount_excl_vat: {
      droite: true,
      rendu: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.valeurs.amount_excl_vat, { type: "montant" }, { figee: plusieursTaux }),
      total: euros(liste.totaux.amount_excl_vat),
    },
    vat_rate: {
      rendu: editable(
        "vat_rate",
        "vat_rate",
        (d) => (
          <span className="text-xs text-loam-700">
            {d.vat_rate}
            {d.multi_taux && <span className="ml-1 rounded-md bg-brand-50 px-1.5 font-bold text-brand-700">Multi-taux</span>}
          </span>
        ),
        (d) => d.valeurs.vat_rate,
        o && { type: "choix", options: o.taux },
        { figee: plusieursTaux },
      ),
    },
    status: { rendu: editable("status", "status", statut, (d) => d.valeurs.status, o && { type: "choix", options: o.statuts }) },
    payment_date: { rendu: editable("payment_date", "payment_date", (d) => jour(d.payment_date), (d) => d.valeurs.payment_date ?? "", { type: "date" }) },
    payment_type: { rendu: editable("payment_type", "payment_type", (d) => d.payment_type, (d) => d.valeurs.payment_type, o && { type: "choix", options: o.paiements }) },
    piece: { rendu: (d) => <Justificatif ligne={d} lienFiche={avec(params, { piece: String(d.id), mode: null, dupliquer: null })} /> },
    total_incl_vat: {
      droite: true,
      rendu: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => <span className="font-bold text-loam-900">{euros(d.total_incl_vat)}</span>,
        (d) => d.valeurs.total_incl_vat,
        { type: "montant" },
        { figee: plusieursTaux },
      ),
      total: euros(liste.totaux.total_incl_vat),
    },
  };
}

// Le justificatif : joint (le premier s'ouvre), manquant, interne ou pas encore
// dû ; et les mouvements rapprochés, par le logo de leur compte (Stripe,
// banque, caisse ; v1 `reconcile_cell`), qui ouvre la fiche. Tout se lit en
// texte : le nom des comptes est dans le lien, l'infobulle le répète.
function Justificatif({ ligne, lienFiche }: { ligne: LigneDepense; lienFiche: string }) {
  const p = ligne.piece;
  const n = ligne.rapprochements;
  const sources = nomsDesComptes(ligne.comptes);
  const rapprochee = n === 1 ? `Rapprochée d'un mouvement${sources ? ` ${sources}` : ""}` : `Rapprochée de ${n} mouvements${sources ? ` (${sources})` : ""}`;
  return (
    <span className="flex items-center gap-2 text-xs">
      {p.etat === "present" && p.url ? (
        <a href={p.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center font-bold text-lichen-700 underline ${focus}`}>
          {p.nombre > 1 ? `${p.nombre} justificatifs` : "Justificatif"}
          <span className="sr-only"> (nouvel onglet)</span>
        </a>
      ) : p.etat === "manquant" ? (
        <span className="rounded-md bg-danger-50 px-1.5 font-bold text-danger-700">Manquant</span>
      ) : p.etat === "interne" ? (
        <span className="rounded-md bg-loam-50 px-1.5 font-bold text-loam-700">Interne</span>
      ) : (
        <span className="text-loam-600">Pas encore dû</span>
      )}
      {n > 0 &&
        (ligne.comptes.length > 0 ? (
          <Link to={lienFiche} title={rapprochee} data-testid="rapprochement" className={`inline-flex min-h-11 items-center gap-0.5 rounded-md px-1 hover:bg-loam-900/5 ${focus}`}>
            <span className="flex items-center -space-x-1">
              {ligne.comptes.map((c) => (
                <LogoCompte key={c.id} compte={c} className="h-4 w-4 rounded ring-2 ring-white" />
              ))}
            </span>
            {n > 1 && (
              <span aria-hidden="true" className="font-bold tabular-nums text-loam-700">
                ×{n}
              </span>
            )}
            <span className="sr-only">{rapprochee}</span>
          </Link>
        ) : (
          <span className="text-loam-600">{n === 1 ? "· rapprochée" : `· ${n} mouvements`}</span>
        ))}
    </span>
  );
}

function IconePanneau() {
  return (
    <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
      <rect x="3" y="3" width="18" height="18" rx="2" />
      <path d="M15 3v18" />
    </svg>
  );
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

type Aller = (changements: Record<string, string | null>) => void;

// Le tiroir : la fiche (`id`), son formulaire (`modifier`), ou une nouvelle
// dépense (`id` nul, éventuellement la copie de `dupliquer`). `titre` : le
// libellé de la rangée, pour nommer le tiroir pendant le chargement.
function TiroirDepense({
  id,
  modifier,
  dupliquer,
  titre,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
  retour,
}: {
  id: number | null;
  modifier: boolean;
  dupliquer: number | null;
  titre: string | null;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const requete = useDepense(id !== null && !modifier ? id : null);
  const titreId = useId();
  const enregistree = (fiche: FicheDepense, creee: boolean) => {
    annoncer(creee ? `Dépense « ${fiche.libelle ?? "Sans libellé"} » créée.` : "Dépense enregistrée.");
    aller({ piece: String(fiche.id) });
  };
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {id === null || modifier ? (
        <FormulaireDepense
          id={id}
          dupliquer={dupliquer}
          titreId={titreId}
          entete={<Fermer onFermer={onFermer} />}
          onEnregistree={enregistree}
          onAnnuler={() => (id === null ? onFermer() : aller({ piece: String(id) }))}
        />
      ) : requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} aller={aller} annoncer={annoncer} onFermer={onFermer} onSupprimee={() => onSupprimee(requete.data!.id)} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} className="m-0 text-lg font-black text-loam-900">
            {titre ?? "Dépense"}
          </h2>
          {requete.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger cette dépense.
            </p>
          ) : (
            <p role="status" className="m-0 text-loam-600">
              Chargement…
            </p>
          )}
        </div>
      )}
    </Tiroir>
  );
}

function Fermer({ onFermer }: { onFermer: () => void }) {
  return (
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-loam-700 hover:bg-loam-900/5 ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

function Fiche({
  fiche,
  titreId,
  aller,
  annoncer,
  onFermer,
  onSupprimee,
}: {
  fiche: FicheDepense;
  titreId: string;
  aller: Aller;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprimee: () => void;
}) {
  const dt = "text-xs text-loam-600";
  const titre = useRef<HTMLHeadingElement>(null);
  // Revenu du formulaire (enregistré ou annulé), le focus n'a plus de place :
  // il va au titre de la fiche.
  useEffect(() => {
    const actif = document.activeElement;
    if (!actif || actif === document.body || !titre.current?.closest("dialog")?.contains(actif)) titre.current?.focus();
  }, []);
  return (
    <article className="flex flex-col" data-testid="fiche-depense">
      <header className="sticky top-0 z-10 border-b border-loam-100 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-loam-700">
          {fiche.numero && <span className="font-mono">{fiche.numero}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUTS[fiche.statut.cle] ?? STATUTS.planned}`}>{fiche.statut.libelle}</span>
          {fiche.fournisseur && (
            <a href={fiche.fournisseur.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {fiche.fournisseur.nom}
            </a>
          )}
          {fiche.especes && <span className="rounded-md bg-humus-50 px-1.5 font-bold text-humus-700">Espèces</span>}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-loam-900 focus:outline-none">
          {fiche.libelle ?? "Sans libellé"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-loam-900">{euros(fiche.ttc_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-loam-700">
          HT {euros(fiche.ht_cents)} · TVA {euros(fiche.tva_cents)} ({fiche.taux})
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => aller({ piece: String(fiche.id), mode: "modifier" })} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            Modifier
          </button>
          <button type="button" onClick={() => aller({ piece: "nouvelle", dupliquer: String(fiche.id) })} className={`${bouton} border border-loam-200 bg-white text-loam-800`}>
            Dupliquer
          </button>
          <a href={fiche.liens.page} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Ouvrir en page
          </a>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {fiche.lignes.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Lignes</h3>
            <ul className="m-0 list-none divide-y divide-loam-100 rounded-xl border border-loam-100 p-0 text-sm">
              {fiche.lignes.map((l, i) => (
                <li key={i} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">{l.libelle ?? "Sans libellé"}</span>
                  <span className="flex-none tabular-nums">
                    {l.taux} · <strong>{euros(l.ht_cents)}</strong>
                  </span>
                </li>
              ))}
            </ul>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date de facture</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date_facture) ?? "–"}</dd>
          </div>
          <div>
            <dt className={dt}>Date de paiement</dt>
            <dd className="m-0 tabular-nums">{jour(fiche.date_paiement) ?? "–"}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{fiche.categorie ?? "–"}</dd>
          </div>
          <div>
            <dt className={dt}>Pôles</dt>
            <dd className="m-0">{fiche.poles.length ? fiche.poles.map((p) => p.nom).join(", ") : "–"}</dd>
          </div>
          {fiche.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{fiche.structure}</dd>
            </div>
          )}
          {fiche.ventilation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{fiche.ventilation.map((v) => `${v.projet ?? "Projet retiré"} : ${euros(v.montant_cents)}`).join(" · ")}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Justificatif</h3>
          {fiche.justificatifs.length ? (
            <ul className="m-0 flex list-none flex-col gap-1 p-0">
              {fiche.justificatifs.map((j) => (
                <li key={j.id}>
                  <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
                    {j.nom}
                    <span className="sr-only"> (nouvel onglet)</span>
                  </a>
                </li>
              ))}
            </ul>
          ) : (
            <p className={`m-0 text-sm ${fiche.justificatif_requis ? "font-bold text-danger-700" : "text-loam-700"}`}>
              {fiche.justificatif_requis ? "Justificatif manquant." : "Aucun justificatif."}
            </p>
          )}
        </section>

        <section>
          <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
            <h3 className="m-0 flex items-center gap-2 text-sm font-black text-loam-900">
              Mouvements rapprochés
              {fiche.comptes.length > 0 && (
                <span className="flex items-center gap-1" aria-hidden="true">
                  {fiche.comptes.map((c) => (
                    <LogoCompte key={c.id} compte={c} />
                  ))}
                </span>
              )}
            </h3>
            {fiche.mouvements.length > 0 && (
              <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${fiche.soldee ? "bg-lichen-100 text-lichen-700" : "bg-humus-50 text-humus-700"}`}>
                {fiche.soldee ? "Soldée" : "Partiellement rapprochée"}
              </span>
            )}
          </div>
          {fiche.mouvements.length ? (
            <ul className="m-0 list-none divide-y divide-loam-100 rounded-xl border border-loam-100 p-0">
              {fiche.mouvements.map((m) => (
                <li key={m.id}>
                  <a href={m.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-loam-50 ${focus}`}>
                    <span className="min-w-0">
                      <span className="block text-xs font-bold text-loam-700">{[jour(m.date), m.compte].filter(Boolean).join(" · ")}</span>
                      {m.libelle && <span className="block truncate text-loam-800">{m.libelle}</span>}
                    </span>
                    <span className="flex-none font-bold tabular-nums">{euros(m.montant_cents)}</span>
                  </a>
                </li>
              ))}
            </ul>
          ) : (
            <p className="m-0 text-sm text-loam-700">Aucun mouvement rapproché.</p>
          )}
        </section>

        <Journal journal={fiche.journal} />
        <Suppression fiche={fiche} annoncer={annoncer} onSupprimee={onSupprimee} />
      </div>
    </article>
  );
}

// Le journal de la pièce (v1 `administratio/_piece_journal`) : chaque geste,
// qui, quand, par quel chemin, ce qui a changé, le motif et les justificatifs.
function Journal({ journal }: { journal: FicheDepense["journal"] }) {
  const quand = (iso: string) =>
    new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
  return (
    <section data-testid="journal">
      <h3 className="m-0 text-sm font-black text-loam-900">Journal de la pièce</h3>
      <p className="m-0 mt-0.5 text-xs text-loam-600">Chaque modification est gardée, avec son auteur.</p>
      {journal.length ? (
        <ol className="m-0 mt-2 flex list-none flex-col gap-2 p-0">
          {journal.map((e) => (
            <li key={e.id} className="rounded-xl border border-loam-100 px-3 py-2 text-sm">
              <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-3">
                <strong className="text-loam-900">{e.libelle}</strong>
                <span className="text-xs tabular-nums text-loam-600">
                  {quand(e.quand)} · {e.qui} · {e.source}
                </span>
              </p>
              {e.changements.length > 0 && (
                <ul className="m-0 mt-1 flex list-none flex-col gap-0.5 p-0 text-xs text-loam-700">
                  {e.changements.map((c, i) => (
                    <li key={i} className="break-words">
                      {c.champ} : <span className="line-through decoration-loam-400">{c.avant}</span>
                      <span className="sr-only"> devient </span>
                      <span aria-hidden="true"> → </span>
                      <strong className="font-bold text-loam-900">{c.apres}</strong>
                    </li>
                  ))}
                </ul>
              )}
              {e.motif && <p className="m-0 mt-1 text-xs text-loam-700">Motif : {e.motif}</p>}
              {e.documents.map((doc, i) =>
                doc.url ? (
                  <a key={i} href={doc.url} target="_blank" rel="noopener" className={`mt-1 inline-flex min-h-11 items-center text-xs ${lien}`}>
                    {doc.nom}
                    <span className="sr-only"> (nouvel onglet)</span>
                  </a>
                ) : (
                  <p key={i} className="m-0 mt-1 text-xs text-loam-700">
                    {doc.nom}
                  </p>
                ),
              )}
            </li>
          ))}
        </ol>
      ) : (
        <p className="m-0 mt-2 text-xs text-loam-600">Rien au journal pour l'instant.</p>
      )}
    </section>
  );
}

// Supprimer, comme la fiche v1 : un motif pour une pièce numérotée ; refusé
// pour une pièce rapprochée ou d'un exercice clôturé, et l'écran dit pourquoi.
function Suppression({ fiche, annoncer, onSupprimee }: { fiche: FicheDepense; annoncer: (texte: string) => void; onSupprimee: () => void }) {
  const client = useQueryClient();
  const [ouvert, setOuvert] = useState(false);
  const [motif, setMotif] = useState("");
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const id = useId();
  const bouton = useRef<HTMLButtonElement>(null);
  const champMotif = useRef<HTMLTextAreaElement>(null);
  const confirmer = useRef<HTMLButtonElement>(null);
  const s = fiche.suppression;

  // Le bouton « Supprimer la dépense » laisse sa place au formulaire : le
  // focus va au motif, ou, sans motif à donner, à « Supprimer définitivement ».
  useEffect(() => {
    if (ouvert) (champMotif.current ?? confirmer.current)?.focus();
  }, [ouvert]);

  if (!s.possible)
    return (
      <section>
        <h3 className="m-0 text-sm font-black text-loam-900">Supprimer</h3>
        <p className="m-0 mt-1 text-sm text-loam-700">
          {s.refus === "rapprochee"
            ? "Cette pièce est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime-la."
            : "Cette pièce est dans un exercice clôturé : elle ne se supprime plus."}
        </p>
      </section>
    );

  const supprimer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (s.motif_requis && !motif.trim()) {
      setErreur("Indique le motif : le journal des pièces le garde avec la pièce.");
      champMotif.current?.focus();
      return;
    }
    setEnvoi(true);
    setErreur(null);
    supprimerDepense(fiche.id, motif.trim()).then(
      () => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        annoncer(`Dépense « ${fiche.libelle ?? "Sans libellé"} » supprimée.`);
        onSupprimee();
      },
      (err) => {
        setEnvoi(false);
        setErreur(messageRefus(refusDe(err), "La suppression n'a pas abouti. Réessaie."));
      },
    );
  };

  return (
    <section>
      <h3 className="m-0 text-sm font-black text-loam-900">Supprimer</h3>
      {!ouvert ? (
        <button
          ref={bouton}
          type="button"
          onClick={() => setOuvert(true)}
          className={`mt-2 inline-flex min-h-11 items-center rounded-full border border-danger-500/40 bg-white px-4 text-sm font-bold text-danger-700 ${focus}`}
        >
          Supprimer la dépense
        </button>
      ) : (
        <form onSubmit={supprimer} noValidate className="mt-2 flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-danger-50 p-3">
          <p className="m-0 text-sm text-loam-800">La pièce quitte les comptes ; ses justificatifs restent lisibles depuis le journal.</p>
          {s.motif_requis && (
            <label className="flex flex-col gap-1 text-xs font-bold text-loam-700">
              Motif de la suppression (la pièce est numérotée)
              <textarea
                ref={champMotif}
                value={motif}
                onChange={(e) => setMotif(e.target.value)}
                rows={2}
                aria-invalid={erreur ? true : undefined}
                aria-describedby={erreur ? `${id}-erreur` : undefined}
                className={`rounded-xl border border-loam-200 bg-white px-3 py-2 text-[15px] font-normal text-loam-900 ${focus}`}
              />
            </label>
          )}
          {erreur && (
            <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button ref={confirmer} type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-danger-700 px-4 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
              {envoi ? "Suppression…" : "Supprimer définitivement"}
            </button>
            <button
              type="button"
              onClick={() => {
                setOuvert(false);
                setErreur(null);
                requestAnimationFrame(() => bouton.current?.focus());
              }}
              className={`inline-flex min-h-11 items-center rounded-full border border-loam-200 bg-white px-4 text-sm font-bold text-loam-800 ${focus}`}
            >
              Annuler
            </button>
          </div>
        </form>
      )}
    </section>
  );
}
