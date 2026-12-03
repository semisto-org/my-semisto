import { useEffect, useId, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  euros,
  useDepense,
  useDepenses,
  type Colonnes,
  type FicheDepense,
  type LigneDepense,
  type ListeDepenses,
} from "../../api/administratif";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 : les Dépenses d'Administratif en lecture (v1 `administratio/expenses`).
// Les onglets de statut comptés dans les autres filtres, les filtres de la v1
// (mêmes paramètres d'adresse), le tableau aux colonnes choisies par la
// personne, ses totaux sur tout le filtre, et la fiche d'une pièce dans le
// tiroir (`?piece=`, un lien qui se partage). La saisie et la modification
// restent dans l'écran v1 pour l'instant : les liens y mènent.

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
  const piece = Number(params.get("piece")) || null;

  // Le choix de colonnes suit tout de suite, sans relire la liste.
  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListeDepenses>({ queryKey: ["administratif", "depenses"] }, (d) => (d ? { ...d, colonnes: c } : d));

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
          <a href={l.liens.nouvelle} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            Nouvelle dépense
          </a>
        </>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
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
                definitions={definitions(l, params)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${l.total === 1 ? "1 dépense" : `${l.total.toLocaleString("fr-BE")} dépenses`}`}
                onColonnes={poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id) }))}
              />
            </>
          )}
          {piece !== null && (
            <TiroirDepense
              id={piece}
              titre={l.lignes.find((d) => d.id === piece)?.name ?? null}
              onFermer={() => naviguer(avec(params, { piece: null }), { replace: true })}
            />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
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

function definitions(liste: ListeDepenses, params: URLSearchParams): Record<string, DefinitionColonne<LigneDepense>> {
  const ouvrir = (d: LigneDepense) => (
    <Link to={avec(params, { piece: String(d.id) })} data-ouvre-tiroir="" className={`inline-flex min-h-11 items-center font-bold text-loam-900 underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}>
      {d.name ?? "Sans libellé"}
    </Link>
  );
  return {
    date: { rendu: (d) => jour(d.date) },
    number: { rendu: (d) => d.number && <span className="font-mono text-xs text-loam-700">{d.number}</span> },
    allocation: { rendu: (d) => (d.allocation ? "Oui" : "Non") },
    supplier: {
      rendu: (d) =>
        d.supplier || d.especes ? (
          <span className="flex min-w-0 items-center gap-1.5">
            {d.supplier && (
              <a href={d.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-loam-800 underline decoration-loam-300 underline-offset-2 ${focus}`}>
                {d.supplier.nom}
              </a>
            )}
            {d.especes && <span className="flex-none rounded-md bg-humus-50 px-1.5 text-xs font-bold text-humus-700">Espèces</span>}
          </span>
        ) : null,
    },
    name: { rendu: ouvrir },
    category: { rendu: (d) => d.category },
    poles: {
      rendu: (d) =>
        d.poles.length ? (
          <span className="flex gap-1">
            {d.poles.map((p) => (
              <span key={p.id} className="rounded-md bg-lichen-100 px-1.5 text-xs font-bold leading-5 text-lichen-700">
                {p.nom}
              </span>
            ))}
          </span>
        ) : null,
    },
    project: { rendu: (d) => d.project.join(", ") },
    amount_excl_vat: { droite: true, rendu: (d) => euros(d.amount_excl_vat), total: euros(liste.totaux.amount_excl_vat) },
    vat_rate: { rendu: (d) => <span className="text-xs text-loam-700">{d.vat_rate}{d.multi_taux && <span className="ml-1 rounded-md bg-brand-50 px-1.5 font-bold text-brand-700">Multi-taux</span>}</span> },
    status: { rendu: (d) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUTS[d.status.cle] ?? STATUTS.planned}`}>{d.status.libelle}</span> },
    payment_date: { rendu: (d) => jour(d.payment_date) },
    payment_type: { rendu: (d) => d.payment_type },
    piece: { rendu: (d) => <Justificatif ligne={d} /> },
    total_incl_vat: { droite: true, rendu: (d) => <span className="font-bold text-loam-900">{euros(d.total_incl_vat)}</span>, total: euros(liste.totaux.total_incl_vat) },
  };
}

// Le justificatif : joint (le premier s'ouvre), manquant, interne ou pas encore dû ;
// et le nombre de mouvements rapprochés. Tout se lit en texte.
function Justificatif({ ligne }: { ligne: LigneDepense }) {
  const p = ligne.piece;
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
      {ligne.rapprochements > 0 && <span className="text-loam-600">{ligne.rapprochements === 1 ? "· rapprochée" : `· ${ligne.rapprochements} mouvements`}</span>}
    </span>
  );
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// `titre` : le libellé de la rangée, pour nommer le tiroir pendant le chargement.
function TiroirDepense({ id, titre, onFermer }: { id: number; titre: string | null; onFermer: () => void }) {
  const requete = useDepense(id);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      {requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} onFermer={onFermer} />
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

function Fiche({ fiche, titreId, onFermer }: { fiche: FicheDepense; titreId: string; onFermer: () => void }) {
  const dt = "text-xs text-loam-600";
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
        <h2 id={titreId} className="m-0 mt-1 text-lg font-black text-loam-900">
          {fiche.libelle ?? "Sans libellé"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-loam-900">{euros(fiche.ttc_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-loam-700">
          HT {euros(fiche.ht_cents)} · TVA {euros(fiche.tva_cents)} ({fiche.taux})
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <a href={fiche.liens.modifier} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            Modifier
          </a>
          <a href={fiche.liens.dupliquer} className={`${bouton} border border-loam-200 bg-white text-loam-800`}>
            Dupliquer
          </a>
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
            <h3 className="m-0 text-sm font-black text-loam-900">Mouvements rapprochés</h3>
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
      </div>
    </article>
  );
}
