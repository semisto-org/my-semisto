import { useEffect, useId, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  euros,
  useFournisseur,
  useFournisseurs,
  type Colonnes,
  type FicheFournisseur,
  type LigneFournisseur,
  type ListeFournisseurs,
} from "../../api/administratif";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 : le répertoire des Fournisseurs d'Administratif en lecture (v1
// `administratio/suppliers`). Une ligne par contrepartie (un contact du hub,
// ou un nom tapé sur des dépenses), les filtres de la v1 (recherche, rôles,
// tri ; mêmes paramètres d'adresse), le tableau aux colonnes choisies par la
// personne avec ses totaux sur tout le filtre, et la fiche dans le tiroir
// (`?contact=` ou `?nom=`, un lien qui se partage). La modification d'un
// fournisseur reste dans sa page v1 : « Ouvrir en page » y mène.

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const ROLES: Record<string, string> = {
  fournisseur: "bg-loam-100 text-loam-700",
  client: "bg-lichen-100 text-lichen-700",
  les_deux: "bg-brand-50 text-brand-700",
};

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jour = (iso: string | null) => (iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null);
// Les Semos sont en centi-Semos : « 5 », « 0,5 », « −5 » (vrai signe moins), comme la v1.
const semos = (centi: number) => {
  const n = new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(Math.abs(centi) / 100);
  return `${centi < 0 ? "−" : ""}${n} Semos`;
};

function avec(params: URLSearchParams, changements: Record<string, string | string[] | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    p.delete(cle);
    if (Array.isArray(valeur)) valeur.forEach((v) => p.append(cle, v));
    else if (valeur !== null && valeur !== "") p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/fournisseurs${q ? `?${q}` : ""}`;
}

// Ce qui ouvre la rangée dans le tiroir : le contact, sinon le nom tapé.
const ouverture = (l: LigneFournisseur) => (l.contact_id !== null ? { contact: String(l.contact_id), nom: null } : { contact: null, nom: l.name });

export function Fournisseurs() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useFournisseurs(params, lentille === true);
  const contact = Number(params.get("contact")) || null;
  const nom = contact === null ? params.get("nom")?.trim() || null : null;
  const ouvert = contact !== null || nom !== null;

  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListeFournisseurs>({ queryKey: ["administratif", "fournisseurs"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <CadreAdministratif
      titre="Fournisseurs"
      ecran="suppliers"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => [l.contexte.structure?.nom ?? "Toutes les structures", l.contexte.exercice ? `Exercice ${l.contexte.exercice}` : "Tous les exercices"].join(" · ")}
    >
      {(l) => {
        // Le tableau repère ses rangées par un nombre : leur place dans la liste.
        const places = new Map(l.lignes.map((f, i) => [f, i]));
        const courante = ouvert ? l.lignes.findIndex((f) => (contact !== null ? f.contact_id === contact : f.contact_id === null && f.name === nom)) : -1;
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <Filtres liste={l} />
            {l.lignes.length === 0 ? (
              <Vide liste={l} />
            ) : (
              <>
                {l.tronque && (
                  <p className="m-0 rounded-xl bg-humus-50 px-4 py-3 text-sm text-humus-700" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} premiers fournisseurs sont affichés, sur {l.total.toLocaleString("fr-BE")}. Affine la recherche pour voir les autres. Les totaux portent sur tout le filtre.
                  </p>
                )}
                <Tableau<LigneFournisseur>
                  legende="Fournisseurs"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params)}
                  lignes={l.lignes}
                  cle={(f) => places.get(f) ?? -1}
                  courante={courante >= 0 ? courante : null}
                  piedLibelle={`Total · ${l.total === 1 ? "1 fournisseur" : `${l.total.toLocaleString("fr-BE")} fournisseurs`}`}
                  onColonnes={poserColonnes}
                  onOuvrir={(f) => naviguer(avec(params, ouverture(f)))}
                />
              </>
            )}
            {ouvert && (
              <TiroirFournisseur
                choix={{ contact, nom }}
                titre={courante >= 0 ? (l.lignes[courante]?.name ?? null) : nom}
                onFermer={() => naviguer(avec(params, { contact: null, nom: null }), { replace: true })}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Filtres ──────────────────────────────────────────────────────────────────

// Comme les dépenses, le formulaire s'applique au bouton « Filtrer » : rien
// ne part en cochant un rôle ou en changeant le tri.
function Filtres({ liste }: { liste: ListeFournisseurs }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const location = useLocation();
  const id = useId();
  const f = liste.filtres;
  const initial = () => ({ q: f.q ?? "", roles: f.roles, tri: f.tri ?? "", sens: f.sens ?? "desc" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { q: v.q, "roles[]": v.roles, tri: v.tri, sens: v.tri ? v.sens : null, contact: null, nom: null }));
  };
  const basculer = (r: string) => setV({ ...v, roles: v.roles.includes(r) ? v.roles.filter((x) => x !== r) : [...v.roles, r] });
  const champ = `min-h-11 w-full rounded-xl border border-loam-200 bg-white px-3 text-[15px] text-loam-900 ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-loam-600";
  const reinitialiser = avec(params, { q: null, "roles[]": null, contact: null, nom: null });

  return (
    <form role="search" aria-label="Filtrer les fournisseurs" onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_2fr_1fr_1fr]`}>
      <label className={etiquette}>
        Recherche
        <input type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder="Nom du fournisseur ou du client" className={champ} />
      </label>
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
        <legend className="mb-1 p-0 text-xs font-bold text-loam-600">Rôles</legend>
        <div className="flex flex-wrap gap-x-4">
          {f.options.roles.map((o) => (
            <label key={o.cle} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-loam-800">
              <input type="checkbox" checked={v.roles.includes(o.cle)} onChange={() => basculer(o.cle)} className={`size-4 ${focus}`} />
              {o.libelle}
            </label>
          ))}
        </div>
      </fieldset>
      <label className={etiquette} htmlFor={`${id}-tri`}>
        Trier par
        <select id={`${id}-tri`} value={v.tri} onChange={(e) => setV({ ...v, tri: e.target.value })} className={champ}>
          <option value="">Le plus lourd d'abord</option>
          {f.options.tris.map((o) => (
            <option key={o.cle} value={o.cle}>
              {o.libelle}
            </option>
          ))}
        </select>
      </label>
      <label className={etiquette}>
        Sens
        <select value={v.sens} disabled={!v.tri} onChange={(e) => setV({ ...v, sens: e.target.value as "asc" | "desc" })} className={`${champ} disabled:opacity-50`}>
          <option value="desc">Décroissant</option>
          <option value="asc">Croissant</option>
        </select>
      </label>
      <div className="flex flex-wrap items-end gap-2 sm:col-span-2 xl:col-span-4">
        <button type="submit" className={`${bouton} bg-encre text-white`}>
          Filtrer
        </button>
        {f.actifs && (
          <Link to={reinitialiser} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function Vide({ liste }: { liste: ListeFournisseurs }) {
  const [params] = useSearchParams();
  const f = liste.filtres;
  return (
    <div className={`${carte} p-6`} data-testid="liste-vide">
      {liste.aucun ? (
        <>
          <h2 className="m-0 text-xl font-black text-loam-900">Aucun fournisseur</h2>
          <p className="mb-0 mt-2 text-loam-700">Les fournisseurs et les clients apparaissent ici dès qu'une dépense ou une recette les cite.</p>
        </>
      ) : (
        <>
          <p className="m-0 text-loam-700">
            {f.actifs ? "Aucun fournisseur ne correspond à ces filtres." : liste.contexte.exercice ? `Aucune pièce sur l'exercice ${liste.contexte.exercice}.` : "Aucun fournisseur."}
          </p>
          {f.actifs && (
            <Link to={avec(params, { q: null, "roles[]": null })} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(liste: ListeFournisseurs, params: URLSearchParams): Record<string, DefinitionColonne<LigneFournisseur>> {
  const t = liste.totaux;
  return {
    name: {
      rendu: (f) => (
        <Link
          to={avec(params, ouverture(f))}
          data-ouvre-tiroir=""
          className={`inline-flex min-h-11 items-center font-bold text-loam-900 underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
        >
          {f.name}
        </Link>
      ),
    },
    role: { rendu: (f) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${ROLES[f.role.cle] ?? ROLES.fournisseur}`}>{f.role.libelle}</span> },
    pieces: { droite: true, rendu: (f) => String(f.pieces) },
    depenses: { droite: true, rendu: (f) => (f.depenses_nb ? euros(f.depenses) : null), total: euros(t.depenses) },
    recettes: { droite: true, rendu: (f) => (f.recettes_nb ? euros(f.recettes) : null), total: euros(t.recettes) },
    a_payer: {
      droite: true,
      rendu: (f) => (f.a_payer ? <span className="font-bold text-danger-700">{euros(f.a_payer)}</span> : null),
      total: euros(t.a_payer),
    },
    derniere: { rendu: (f) => jour(f.derniere) },
    membre: {
      rendu: (f) =>
        f.membre ? (
          f.membre.etat === "en_ordre" ? (
            <span className="rounded-full bg-brand-50 px-2 py-0.5 text-xs font-bold text-brand-700">
              Oui<span className="sr-only"> (jusqu'au {jour(f.membre.jusquau)})</span>
            </span>
          ) : (
            <span className="rounded-full bg-loam-100 px-2 py-0.5 text-xs font-bold text-loam-700">Échue</span>
          )
        ) : null,
    },
    semos: { droite: true, rendu: (f) => (f.semos === null ? null : <span className={f.semos < 0 ? "text-danger-700" : ""}>{semos(f.semos)}</span>) },
    vat_number: { rendu: (f) => f.vat_number && <span className="font-mono text-xs">{f.vat_number}</span> },
    email: { rendu: (f) => f.email },
    city: { rendu: (f) => f.city },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirFournisseur({ choix, titre, onFermer }: { choix: { contact: number | null; nom: string | null }; titre: string | null; onFermer: () => void }) {
  const [params] = useSearchParams();
  const requete = useFournisseur(choix, params);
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
            {titre ?? "Fournisseur"}
          </h2>
          {requete.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger ce fournisseur.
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

function Fiche({ fiche, titreId, onFermer }: { fiche: FicheFournisseur; titreId: string; onFermer: () => void }) {
  const c = fiche.chiffres;
  const dt = "text-xs text-loam-600";
  const dd = "m-0 font-bold tabular-nums text-loam-900";
  const plusieurs = (n: number, un: string, des: string) => (n === 1 ? `1 ${un}` : `${n} ${des}`);
  return (
    <article className="flex flex-col" data-testid="fiche-fournisseur">
      <header className="sticky top-0 z-10 border-b border-loam-100 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-loam-700">
          <span className={`rounded-full px-2 py-0.5 font-bold ${ROLES[fiche.role.cle] ?? ROLES.fournisseur}`}>{fiche.role.libelle}</span>
          {fiche.contact_id === null && <span>Nom tapé sur des pièces</span>}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} className="m-0 mt-1 text-lg font-black text-loam-900">
          {fiche.nom}
        </h2>
        {fiche.premiere_piece && (
          <p className="m-0 mt-0.5 text-xs text-loam-700">
            Pièces du {jour(fiche.premiere_piece)} au {jour(fiche.derniere_piece)}
          </p>
        )}
        <div className="mt-3 flex flex-wrap gap-2">
          <Lien url={fiche.liens.page} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
            Ouvrir en page
          </Lien>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Sur la période</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-loam-100 p-3">
              <dt className={dt}>Dépenses TTC · {plusieurs(c.depenses_nb, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.depenses_ttc)}</dd>
            </div>
            <div className="rounded-xl border border-loam-100 p-3">
              <dt className={dt}>Recettes TTC · {plusieurs(c.recettes_nb, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.recettes_ttc)}</dd>
            </div>
          </dl>
        </section>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Aujourd'hui</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-loam-100 p-3">
              <dt className={dt}>Reste à payer</dt>
              <dd className={`${dd} ${c.a_payer ? "text-danger-700" : ""}`}>{euros(c.a_payer)}</dd>
            </div>
            <div className="rounded-xl border border-loam-100 p-3">
              <dt className={dt}>Reste à encaisser</dt>
              <dd className={dd}>{euros(c.a_encaisser)}</dd>
            </div>
          </dl>
          {c.sans_justificatif > 0 && (
            <p className="m-0 mt-2 text-sm font-bold text-danger-700">{plusieurs(c.sans_justificatif, "dépense sans justificatif", "dépenses sans justificatif")}.</p>
          )}
        </section>

        {fiche.facturation && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Facturation</h3>
            <dl className="m-0 grid gap-2 text-sm">
              <div>
                <dt className={dt}>N° de TVA</dt>
                <dd className="m-0 font-mono">{fiche.facturation.vat_number ?? <span className="font-sans text-loam-600">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>E-mail</dt>
                <dd className="m-0 break-words">{fiche.facturation.email ?? <span className="text-loam-600">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>Adresse</dt>
                <dd className="m-0">{fiche.facturation.adresse ?? <span className="text-loam-600">Non renseignée</span>}</dd>
              </div>
            </dl>
          </section>
        )}

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-loam-900">Dernières pièces</h3>
          {fiche.pieces.length ? (
            <ul className="m-0 list-none divide-y divide-loam-100 rounded-xl border border-loam-100 p-0">
              {fiche.pieces.map((p) => (
                <li key={`${p.type}-${p.id}`}>
                  <Lien url={p.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-loam-50 ${focus}`}>
                    <span className="min-w-0">
                      <span className="block text-xs font-bold text-loam-700">{[p.type === "depense" ? "Dépense" : "Recette", jour(p.date)].filter(Boolean).join(" · ")}</span>
                      <span className="block truncate text-loam-800">{p.libelle ?? "Sans libellé"}</span>
                    </span>
                    <span className="flex-none font-bold tabular-nums">{euros(p.montant_cents)}</span>
                  </Lien>
                </li>
              ))}
            </ul>
          ) : (
            <p className="m-0 text-sm text-loam-700">Aucune pièce.</p>
          )}
        </section>
      </div>
    </article>
  );
}
