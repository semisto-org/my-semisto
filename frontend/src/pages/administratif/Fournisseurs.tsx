import { useEffect, useId, useRef, useState, type FormEvent, type MutableRefObject, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  euros,
  messageRefus,
  modifierFournisseur,
  refusDe,
  useFournisseur,
  useFournisseurs,
  type ChampContact,
  type Colonnes,
  type FicheFournisseur,
  type FournisseurMouvements,
  type FournisseurPart,
  type LigneFournisseur,
  type ListeFournisseurs,
} from "../../api/administratif";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { CelluleEditable, type Valeur } from "./CelluleEditable";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 : le répertoire des Fournisseurs d'Administratif (v1
// `administratio/suppliers`, dont la liste et la page d'un fournisseur redirigent ici ;
// `?piece=` de la v1 devient `?contact=`). Une ligne par contrepartie (un contact du hub,
// ou un nom tapé sur des dépenses), les filtres de la v1 (recherche, rôles,
// tri ; mêmes paramètres d'adresse), le tableau aux colonnes choisies par la
// personne avec ses totaux sur tout le filtre, et la fiche dans le tiroir
// (`?contact=` ou `?nom=`, un lien qui se partage). La modification d'un
// fournisseur s'ouvre dans le tiroir, sa fiche de contact dans l'annuaire React.

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;

const ROLES: Record<string, string> = {
  fournisseur: "bg-tuile-lavande text-encre-douce",
  client: "bg-lichen-100 text-lichen-700",
  les_deux: "bg-tuile-lavande text-prune",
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
  // « Réinitialiser les filtres » se retire de la page : le focus va ensuite à la recherche.
  const reinitialise = useRef(false);
  const [annonce, setAnnonce] = useState("");
  // La cellule ouverte (n° de TVA ou e-mail d'un contact), comme la v1.
  const [edition, setEdition] = useState<{ contact: number; champ: string } | null>(null);
  // Après une écriture, la liste et la fiche se relisent.
  const relire = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "fournisseurs"] }),
      client.invalidateQueries({ queryKey: ["administratif", "fournisseur"] }),
    ]);
  const cellule: Cellules = {
    edition,
    ouvrir: (contactId, champ) => setEdition({ contact: contactId, champ }),
    fermer: () => setEdition(null),
    enregistrer: async (contactId, nomLigne, champ, colonne, valeur) => {
      setAnnonce("");
      await modifierFournisseur(contactId, { [champ]: String(valeur) });
      await relire();
      setAnnonce(`Modification enregistrée (${colonne.toLowerCase()}) pour « ${nomLigne} ».`);
    },
  };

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
            <p role="status" className="sr-only" data-testid="annonce">
              {annonce}
            </p>
            <Filtres liste={l} reinitialise={reinitialise} />
            {l.lignes.length === 0 ? (
              <Vide liste={l} reinitialise={reinitialise} />
            ) : (
              <>
                {l.tronque && (
                  <p className="m-0 rounded-xl bg-tuile-ble/50 px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.plafond.toLocaleString("fr-BE")} premiers fournisseurs sont affichés, sur {l.total.toLocaleString("fr-BE")}. Affine la recherche pour voir les autres. Les totaux portent sur tout le filtre.
                  </p>
                )}
                <Tableau<LigneFournisseur>
                  legende="Fournisseurs"
                  colonnes={l.colonnes}
                  definitions={definitions(l, params, cellule)}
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
                annoncer={setAnnonce}
                relire={relire}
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
function Filtres({ liste, reinitialise }: { liste: ListeFournisseurs; reinitialise: MutableRefObject<boolean> }) {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const location = useLocation();
  const id = useId();
  const recherche = useRef<HTMLInputElement>(null);
  const f = liste.filtres;
  // Le formulaire suit l'ADRESSE, pas la liste : pendant la relecture, la liste
  // affichée est encore l'ancienne, et ses filtres avec.
  const initial = () => ({ q: params.get("q") ?? "", roles: params.getAll("roles[]"), tri: params.get("tri") ?? "", sens: params.get("sens") === "asc" ? "asc" : "desc" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  // Après « Réinitialiser les filtres » (le lien disparaît), le focus revient
  // à la recherche, sinon au titre de l'écran : jamais laissé sur la page.
  useEffect(() => {
    if (!reinitialise.current || f.actifs) return;
    reinitialise.current = false;
    (recherche.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.actifs, reinitialise]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    naviguer(avec(params, { q: v.q, "roles[]": v.roles, tri: v.tri, sens: v.tri ? v.sens : null, contact: null, nom: null }));
  };
  const basculer = (r: string) => setV({ ...v, roles: v.roles.includes(r) ? v.roles.filter((x) => x !== r) : [...v.roles, r] });
  const champ = `min-h-11 w-full rounded-xl border border-encre/10 bg-white px-3 text-[15px] text-encre ${focus}`;
  const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  const reinitialiser = avec(params, { q: null, "roles[]": null, contact: null, nom: null });

  return (
    <form role="search" aria-label="Filtrer les fournisseurs" onSubmit={envoyer} className={`${carte} grid gap-3 p-4 sm:grid-cols-2 xl:grid-cols-[2fr_2fr_1fr_1fr]`}>
      <label className={etiquette}>
        Recherche
        <input ref={recherche} type="search" name="q" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder="Nom du fournisseur ou du client" className={champ} />
      </label>
      <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0">
        <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Rôles</legend>
        <div className="flex flex-wrap gap-x-4">
          {f.options.roles.map((o) => (
            <label key={o.cle} className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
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
          <Link to={reinitialiser} onClick={() => (reinitialise.current = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${lien}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
    </form>
  );
}

function Vide({ liste, reinitialise }: { liste: ListeFournisseurs; reinitialise: MutableRefObject<boolean> }) {
  const [params] = useSearchParams();
  const f = liste.filtres;
  return (
    <div className={`${carte} p-6`} data-testid="liste-vide">
      {liste.aucun ? (
        <>
          <h2 className="m-0 text-xl font-black text-encre">Aucun fournisseur</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les fournisseurs et les clients apparaissent ici dès qu'une dépense ou une recette les cite.</p>
        </>
      ) : (
        <>
          <p className="m-0 text-encre-douce">
            {f.actifs ? "Aucun fournisseur ne correspond à ces filtres." : liste.contexte.exercice ? `Aucune pièce sur l'exercice ${liste.contexte.exercice}.` : "Aucun fournisseur."}
          </p>
          {f.actifs && (
            <Link to={avec(params, { q: null, "roles[]": null })} onClick={() => (reinitialise.current = true)} className={`mt-2 inline-flex min-h-11 items-center ${lien}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

type Cellules = {
  edition: { contact: number; champ: string } | null;
  ouvrir: (contact: number, champ: string) => void;
  fermer: () => void;
  enregistrer: (contact: number, nom: string, champ: string, colonne: string, valeur: Valeur) => Promise<unknown>;
};

function definitions(liste: ListeFournisseurs, params: URLSearchParams, cellule: Cellules): Record<string, DefinitionColonne<LigneFournisseur>> {
  const t = liste.totaux;
  // Le n° de TVA et l'e-mail d'un contact se corrigent sur place, comme en v1 ;
  // un nom tapé n'a pas de fiche de facturation.
  const editable = (champ: "vat_number" | "email", affichage: (f: LigneFournisseur) => ReactNode) => (f: LigneFournisseur) => {
    if (f.contact_id === null) return affichage(f);
    const contactId = f.contact_id;
    const colonne = liste.colonnes.libelles[champ] ?? champ;
    return (
      <CelluleEditable
        colonne={colonne}
        affichage={affichage(f)}
        valeur={f[champ] ?? ""}
        editeur={{ type: "texte" }}
        ouvert={cellule.edition?.contact === contactId && cellule.edition.champ === champ}
        onOuvrir={() => cellule.ouvrir(contactId, champ)}
        onFermer={cellule.fermer}
        onEnregistrer={(v) => cellule.enregistrer(contactId, f.name, champ, colonne, v)}
      />
    );
  };
  return {
    name: {
      rendu: (f) => (
        <Link
          to={avec(params, ouverture(f))}
          data-ouvre-tiroir=""
          className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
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
      rendu: (f) => (f.a_payer ? <span className="font-bold text-ton-erreur">{euros(f.a_payer)}</span> : null),
      total: euros(t.a_payer),
    },
    derniere: { rendu: (f) => jour(f.derniere) },
    membre: {
      rendu: (f) =>
        f.membre ? (
          f.membre.etat === "en_ordre" ? (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">
              Oui<span className="sr-only"> (jusqu'au {jour(f.membre.jusquau)})</span>
            </span>
          ) : (
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Échue</span>
          )
        ) : null,
    },
    semos: { droite: true, rendu: (f) => (f.semos === null ? null : <span className={f.semos < 0 ? "text-ton-erreur" : ""}>{semos(f.semos)}</span>) },
    vat_number: { rendu: editable("vat_number", (f) => f.vat_number && <span className="font-mono text-xs">{f.vat_number}</span>) },
    email: { rendu: editable("email", (f) => f.email) },
    city: { rendu: (f) => f.city },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TiroirFournisseur({
  choix,
  titre,
  onFermer,
  annoncer,
  relire,
}: {
  choix: { contact: number | null; nom: string | null };
  titre: string | null;
  onFermer: () => void;
  annoncer: (texte: string) => void;
  relire: () => Promise<unknown>;
}) {
  const [params] = useSearchParams();
  const requete = useFournisseur(choix, params);
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      {requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} onFermer={onFermer} annoncer={annoncer} relire={relire} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} className="m-0 text-lg font-black text-encre">
            {titre ?? "Fournisseur"}
          </h2>
          {requete.isError ? (
            <p role="alert" className="m-0">
              Impossible de charger ce fournisseur.
            </p>
          ) : (
            <p role="status" className="m-0 text-texte-discret">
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
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-loam-900/5 ${focus}`}>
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
  onFermer,
  annoncer,
  relire,
}: {
  fiche: FicheFournisseur;
  titreId: string;
  onFermer: () => void;
  annoncer: (texte: string) => void;
  relire: () => Promise<unknown>;
}) {
  const [modifier, setModifier] = useState(false);
  // Le formulaire refermé rend le focus : au bouton « Modifier » (Annuler),
  // au titre de la fiche (enregistré). Après le rendu, jamais sur la page.
  const [retour, setRetour] = useState<"bouton" | "titre" | null>(null);
  const boutonModifier = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (modifier || !retour) return;
    const cible = retour === "bouton" && boutonModifier.current?.isConnected ? boutonModifier.current : document.getElementById(titreId);
    cible?.focus();
    setRetour(null);
  }, [modifier, retour, titreId]);
  const c = fiche.chiffres;
  const dt = "text-xs text-texte-discret";
  const dd = "m-0 font-bold tabular-nums text-encre";
  const plusieurs = (n: number, un: string, des: string) => (n === 1 ? `1 ${un}` : `${n} ${des}`);
  return (
    <article className="flex flex-col" data-testid="fiche-fournisseur">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <span className={`rounded-full px-2 py-0.5 font-bold ${ROLES[fiche.role.cle] ?? ROLES.fournisseur}`}>{fiche.role.libelle}</span>
          {fiche.contact_id === null && <span>Nom tapé sur des pièces</span>}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.nom}
        </h2>
        {fiche.premiere_piece && (
          <p className="m-0 mt-0.5 text-xs text-encre-douce">
            Pièces du {jour(fiche.premiere_piece)} au {jour(fiche.derniere_piece)}
          </p>
        )}
        <NavPeriode annees={fiche.annees} anneeFiche={fiche.par_periode.annee} />
        <div className="mt-3 flex flex-wrap gap-2">
          {fiche.contact && fiche.contact_id !== null && (
            <button
              ref={boutonModifier}
              type="button"
              aria-expanded={modifier}
              onClick={() => setModifier(!modifier)}
              className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}
            >
              Modifier
            </button>
          )}
          {fiche.liens.page && (
            <Lien url={fiche.liens.page} className={`${bouton} border border-encre/10 bg-white text-encre`}>
              Fiche du contact
            </Lien>
          )}
        </div>
      </header>
      {modifier && fiche.contact && fiche.contact_id !== null && (
        <div className="px-6 pt-5">
          <FormFacturation
            id={fiche.contact_id}
            contact={fiche.contact}
            onAnnuler={() => {
              setModifier(false);
              setRetour("bouton");
            }}
            onRefus={() => annoncer("")}
            onEnregistre={async () => {
              await relire();
              setModifier(false);
              setRetour("titre");
              annoncer("Fiche de facturation enregistrée.");
            }}
          />
        </div>
      )}

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Sur la période</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Dépenses TTC · {plusieurs(c.depenses_nb, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.depenses_ttc)}</dd>
              <dd className="m-0 text-xs text-encre-douce" data-testid="fournisseur-dont-tva">dont {euros(c.depenses_ttc - c.depenses_ht)} de TVA</dd>
            </div>
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Recettes TTC · {plusieurs(c.recettes_nb, "pièce", "pièces")}</dt>
              <dd className={dd}>{euros(c.recettes_ttc)}</dd>
              <dd className="m-0 text-xs text-encre-douce" data-testid="fournisseur-recettes-htva">{euros(c.recettes_ht)} HTVA</dd>
            </div>
          </dl>
        </section>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Aujourd'hui</h3>
          <dl className="m-0 grid grid-cols-2 gap-3">
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Reste à payer</dt>
              <dd className={`${dd} ${c.a_payer ? "text-ton-erreur" : ""}`}>
                {c.a_payer_nb > 0 ? (
                  <Lien url={fiche.liens.a_payer} className={`inline-flex min-h-11 flex-col justify-center no-underline ${focus}`}>
                    <span>{euros(c.a_payer)}</span>
                    <span className="text-xs font-bold underline">{plusieurs(c.a_payer_nb, "facture à payer", "factures à payer")}</span>
                  </Lien>
                ) : (
                  euros(c.a_payer)
                )}
              </dd>
            </div>
            <div className="rounded-xl border border-encre/7 p-3">
              <dt className={dt}>Reste à encaisser</dt>
              <dd className={dd}>{euros(c.a_encaisser)}</dd>
            </div>
          </dl>
          {c.sans_justificatif > 0 && (
            <p className="m-0 mt-2 text-sm font-bold">
              <Lien url={fiche.liens.sans_justificatif} className={`inline-flex min-h-11 items-center text-ton-erreur underline ${focus}`}>
                {plusieurs(c.sans_justificatif, "dépense sans justificatif", "dépenses sans justificatif")}.
              </Lien>
            </p>
          )}
        </section>

        {fiche.facturation && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Facturation</h3>
            <dl className="m-0 grid gap-2 text-sm">
              <div>
                <dt className={dt}>N° de TVA</dt>
                <dd className="m-0 font-mono">{fiche.facturation.vat_number ?? <span className="font-sans text-texte-discret">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>E-mail</dt>
                <dd className="m-0 break-words">{fiche.facturation.email ?? <span className="text-texte-discret">Non renseigné</span>}</dd>
              </div>
              <div>
                <dt className={dt}>Téléphone</dt>
                <dd className="m-0">
                  {fiche.facturation.phone ? (
                    <a href={`tel:${fiche.facturation.phone.replace(/[^\d+]/g, "")}`} className={`inline-flex min-h-11 items-center ${lien}`}>
                      {fiche.facturation.phone}
                    </a>
                  ) : (
                    <span className="text-texte-discret">Non renseigné</span>
                  )}
                </dd>
              </div>
              <div>
                <dt className={dt}>Adresse</dt>
                <dd className="m-0">{fiche.facturation.adresse ?? <span className="text-texte-discret">Non renseignée</span>}</dd>
              </div>
            </dl>
          </section>
        )}

        {c.depenses_nb === 0 && c.recettes_nb === 0 ? (
          <p className="m-0 rounded-xl border border-encre/7 px-4 py-6 text-center text-sm text-encre-douce" data-testid="fournisseur-vide">
            Aucune pièce pour ce fournisseur sur cette période.
          </p>
        ) : (
          <>
            <ParPeriode fiche={fiche} />
            <Repartition fiche={fiche} />
          </>
        )}

        <ListePieces fiche={fiche} sorte="depense" />
        <ListePieces fiche={fiche} sorte="recette" />
        <Mouvements fiche={fiche} />
      </div>
    </article>
  );
}

// ── Ce que montrait la page v1 d'un fournisseur (`administratio/suppliers/show`) ──

const titreSection = "m-0 mb-2 text-sm font-black text-encre";

// Les années où le fournisseur a des pièces : choisir l'une change l'exercice de l'écran
// (comme la v1 alignait l'exercice de la barre), « Tout » les prend toutes.
function NavPeriode({ annees, anneeFiche }: { annees: number[]; anneeFiche: number | null }) {
  const [params] = useSearchParams();
  // Sans exercice dans l'adresse, la fiche a quand même été lue sur une année : c'est elle qu'on marque.
  const courante = params.get("exercice") ?? (anneeFiche ? String(anneeFiche) : null);
  const choix: [string, string][] = [["tous", "Tout"], ...annees.slice(0, 5).map((a): [string, string] => [String(a), String(a)])];
  if (annees.length === 0) return null;
  return (
    <nav aria-label="Période du fournisseur" data-testid="fournisseur-periode" className="mt-3 flex flex-wrap gap-1">
      {choix.map(([valeur, libelle]) => (
        <Link
          key={valeur}
          to={avec(params, { exercice: valeur })}
          aria-current={courante === valeur ? "page" : undefined}
          className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl px-3 text-sm font-bold text-encre-douce hover:bg-survol-liste aria-[current=page]:bg-loam-100 aria-[current=page]:text-loam-900 ${focus}`}
        >
          {libelle}
        </Link>
      ))}
    </nav>
  );
}

function ParPeriode({ fiche }: { fiche: FicheFournisseur }) {
  const [params] = useSearchParams();
  const p = fiche.par_periode;
  const client = fiche.chiffres.recettes_nb > 0;
  const th = "px-3 py-2 text-right text-xs font-bold text-encre-douce";
  const td = "px-3 py-2 text-right tabular-nums";
  return (
    <section data-testid="fournisseur-par-periode">
      <h3 className={titreSection}>{p.mode === "trimestre" ? `Par trimestre (${p.annee})` : "Par année"}</h3>
      <div className="overflow-x-auto rounded-xl border border-encre/7">
        <table className="min-w-full text-sm">
          <caption className="sr-only">{p.mode === "trimestre" ? `Chiffres du fournisseur par trimestre de ${p.annee}` : "Chiffres du fournisseur par année"}</caption>
          <thead className="bg-fond-vide/60">
            <tr>
              <th scope="col" className="px-3 py-2 text-left text-xs font-bold text-encre-douce">Période</th>
              <th scope="col" className={th}>Dépenses HTVA</th>
              <th scope="col" className={th}>TVA</th>
              <th scope="col" className={th}>Dépenses TTC</th>
              {client && <th scope="col" className={th}>Recettes TTC</th>}
              <th scope="col" className={th}>Pièces</th>
            </tr>
          </thead>
          <tbody className="divide-y divide-encre/7">
            {p.lignes.map((r) => (
              <tr key={r.periode} data-testid="fournisseur-periode-ligne">
                <th scope="row" className="px-3 py-2 text-left font-bold text-encre">
                  {r.annee ? (
                    <Link to={avec(params, { exercice: String(r.annee) })} className={`inline-flex min-h-11 min-w-11 items-center ${lien}`}>
                      {r.periode}
                    </Link>
                  ) : (
                    r.periode
                  )}
                </th>
                <td className={td}>{euros(r.depenses_ht)}</td>
                <td className={`${td} text-encre-douce`}>{euros(r.depenses_tva)}</td>
                <td className={`${td} font-bold`}>{euros(r.depenses_ttc)}</td>
                {client && <td className={`${td} font-bold`}>{euros(r.recettes_ttc)}</td>}
                <td className={`${td} text-encre-douce`}>{r.depenses_nb + r.recettes_nb}</td>
              </tr>
            ))}
          </tbody>
          {p.total && (
            <tfoot className="border-t border-encre/10 bg-fond-vide/60">
              <tr>
                <th scope="row" className="px-3 py-2 text-left text-xs font-bold text-encre-douce">Total</th>
                <td className={td}>{euros(p.total.depenses_ht)}</td>
                <td className={`${td} text-encre-douce`}>{euros(p.total.depenses_tva)}</td>
                <td className={`${td} font-bold`}>{euros(p.total.depenses_ttc)}</td>
                {client && <td className={`${td} font-bold`}>{euros(p.total.recettes_ttc)}</td>}
                <td className={`${td} text-encre-douce`}>{p.total.pieces}</td>
              </tr>
            </tfoot>
          )}
        </table>
      </div>
    </section>
  );
}

function Repartition({ fiche }: { fiche: FicheFournisseur }) {
  return (
    <section data-testid="fournisseur-repartition">
      <h3 className={titreSection}>Répartition HTVA</h3>
      <div className="flex flex-col gap-4 rounded-xl border border-encre/7 p-4">
        <Parts titre="Par pôle" aide="Une dépense posée sur plusieurs pôles s'y partage à parts égales." parts={fiche.repartition.par_pole} testid="fournisseur-par-pole" />
        <Parts titre="Par catégorie" parts={fiche.repartition.par_categorie} testid="fournisseur-par-categorie" />
      </div>
    </section>
  );
}

function Parts({ titre, aide, parts, testid }: { titre: string; aide?: string; parts: FournisseurPart[]; testid: string }) {
  const total = parts.reduce((somme, x) => somme + x.cents, 0) || 1;
  return (
    <div>
      <h4 className="m-0 mb-1 text-xs font-bold text-encre-douce">{titre}</h4>
      {aide && <p className="m-0 mb-2 text-xs text-texte-discret">{aide}</p>}
      <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid={testid}>
        {parts.map((x) => (
          <li key={`${x.pole_id ?? "-"}-${x.libelle}`}>
            <div className="flex items-baseline justify-between gap-3 text-xs">
              <span className="min-w-0 truncate text-encre">
                {x.libelle} <span className="text-texte-discret">· {x.nb}</span>
              </span>
              <span className="flex-none font-bold tabular-nums text-encre">{euros(x.cents)}</span>
            </div>
            <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-tuile-lavande">
              <div className="h-full rounded-full bg-[var(--color-pole-heroes)]" style={{ width: `${Math.max(0, Math.round((x.cents / total) * 1000) / 10)}%`, ...(x.couleur ? { background: x.couleur } : {}) }} />
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}

// Les pièces de la sorte, la plus récente d'abord ; au-delà de ce que l'écran en lit, le lien mène à la liste.
function ListePieces({ fiche, sorte }: { fiche: FicheFournisseur; sorte: "depense" | "recette" }) {
  const pieces = fiche.pieces.filter((p) => p.type === sorte);
  const total = sorte === "depense" ? fiche.pieces_total.depenses : fiche.pieces_total.recettes;
  // Comme la v1 : une liste vide ne s'affiche pas.
  if (pieces.length === 0) return null;
  const titre = sorte === "depense" ? "Dépenses" : "Recettes";
  return (
    <section data-testid={`fournisseur-${sorte === "depense" ? "depenses" : "recettes"}`}>
      <div className="mb-2 flex flex-wrap items-baseline gap-2">
        <h3 className="m-0 text-sm font-black text-encre">{titre}</h3>
        <span className="text-xs text-encre-douce">{total === 1 ? "1 pièce" : `${total} pièces`}</span>
        {total > pieces.length && (
          <Lien url={sorte === "depense" ? fiche.liens.depenses : fiche.liens.recettes} className={`ml-auto inline-flex min-h-11 items-center text-xs ${lien}`}>
            {`Voir les ${total} dans la liste`}
          </Lien>
        )}
      </div>
      <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
        {pieces.map((p) => (
          <li key={`${p.type}-${p.id}`}>
            <Lien url={p.url} className={`flex min-h-11 items-center justify-between gap-3 px-3 py-2 text-sm no-underline hover:bg-survol-liste ${focus}`}>
              <span className="min-w-0">
                <span className="block text-xs font-bold text-encre-douce">{[titre.slice(0, -1), jour(p.date)].filter(Boolean).join(" · ")}</span>
                <span className="block truncate text-encre">{p.libelle ?? "Sans libellé"}</span>
              </span>
              <span className="flex-none font-bold tabular-nums">{euros(p.montant_cents)}</span>
            </Lien>
          </li>
        ))}
      </ul>
    </section>
  );
}

function Mouvements({ fiche }: { fiche: FicheFournisseur }) {
  const { a_rapprocher: attente, rapproches } = fiche.mouvements;
  if (attente.total === 0 && rapproches.total === 0) return null;
  return (
    <section data-testid="fournisseur-mouvements">
      <h3 className={titreSection}>Mouvements bancaires</h3>
      <div className="flex flex-col gap-4">
        <ColonneMouvements titre="À rapprocher" aide="Mouvements à son nom qui attendent encore leur pièce." mouvements={attente} vide="Aucun mouvement en attente." rapprocher testid="fournisseur-mouvements-a-rapprocher" />
        <ColonneMouvements titre="Rapprochés" mouvements={rapproches} vide="Aucun mouvement bancaire rapproché sur cette période." testid="fournisseur-mouvements-rapproches" />
      </div>
    </section>
  );
}

function ColonneMouvements({
  titre,
  aide,
  mouvements,
  vide,
  rapprocher,
  testid,
}: {
  titre: string;
  aide?: string;
  mouvements: FournisseurMouvements;
  vide: string;
  rapprocher?: boolean;
  testid: string;
}) {
  return (
    <div data-testid={testid}>
      <div className="mb-1 flex items-baseline gap-2">
        <h4 className="m-0 text-xs font-bold text-encre">{titre}</h4>
        <span className="text-xs text-encre-douce">{mouvements.total}</span>
      </div>
      {aide && mouvements.total > 0 && <p className="m-0 mb-2 text-xs text-texte-discret">{aide}</p>}
      {mouvements.lignes.length === 0 ? (
        <p className="m-0 rounded-xl border border-encre/7 px-3 py-3 text-xs text-encre-douce">{vide}</p>
      ) : (
        <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
          {mouvements.lignes.map((m) => (
            <li key={m.id} data-testid="fournisseur-mouvement" className="flex items-center gap-3 px-3 py-2 text-sm">
              <span className="w-20 flex-none text-xs tabular-nums text-encre-douce">{jour(m.date)}</span>
              <span className="min-w-0 flex-1">
                <span className="block truncate text-encre">{m.contrepartie ?? m.libelle ?? "–"}</span>
                <span className="block truncate text-xs text-encre-douce">{[m.compte, m.contrepartie ? m.libelle : null].filter(Boolean).join(" · ")}</span>
              </span>
              <span className="flex-none font-bold tabular-nums">{euros(m.montant_cents)}</span>
              {rapprocher && (
                <Lien url={m.url} className={`inline-flex min-h-11 flex-none items-center rounded-full border border-encre/10 px-3 text-xs font-bold text-encre hover:bg-survol-liste ${focus}`}>
                  Rapprocher<span className="sr-only"> le mouvement du {jour(m.date)}</span>
                </Lien>
              )}
            </li>
          ))}
        </ul>
      )}
      {mouvements.total > mouvements.lignes.length && (
        <p className="m-0 mt-1 text-xs text-encre-douce">Les {mouvements.lignes.length} premiers sont affichés, sur {mouvements.total}.</p>
      )}
    </div>
  );
}

// ── La fiche de facturation (v1 `administratio/suppliers/edit`) ─────────────

const LIBELLES_CONTACT: Record<ChampContact, string> = {
  organisation_name: "Nom de l'organisation",
  first_name: "Prénom",
  last_name: "Nom",
  vat_number: "N° de TVA",
  email: "E-mail de facturation",
  street: "Rue et numéro",
  postal_code: "Code postal",
  city: "Ville",
  country: "Pays",
};

function FormFacturation({
  id,
  contact,
  onAnnuler,
  onRefus,
  onEnregistre,
}: {
  id: number;
  contact: NonNullable<FicheFournisseur["contact"]>;
  onAnnuler: () => void;
  // Un refus efface l'annonce d'un enregistrement précédent.
  onRefus: () => void;
  onEnregistre: () => Promise<void>;
}) {
  const champs: ChampContact[] = [
    ...(contact.kind === "organisation" ? (["organisation_name"] as const) : (["first_name", "last_name"] as const)),
    "vat_number",
    "email",
    "street",
    "postal_code",
    "city",
    "country",
  ];
  const [v, setV] = useState<Record<string, string>>(() => Object.fromEntries(champs.map((c) => [c, contact[c] ?? ""])));
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [invalides, setInvalides] = useState<Record<string, string[]>>({});
  const formId = useId();
  const premier = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => premier.current?.focus(), []);
  // Chaque refus met le focus sur l'alerte, après le rendu qui la montre.
  const [nbRefus, setNbRefus] = useState(0);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    setInvalides({});
    try {
      await modifierFournisseur(id, Object.fromEntries(champs.map((c) => [c, v[c] ?? ""])));
      await onEnregistre();
    } catch (err) {
      const refus = refusDe(err);
      onRefus();
      setInvalides(refus.champs ?? {});
      setErreur(messageRefus(refus, "La fiche n'a pas pu être enregistrée. Réessaie."));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(false);
    }
  };

  const champ = `min-h-11 w-full rounded-xl border border-encre/10 bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-danger-500 ${focus}`;
  return (
    <form onSubmit={envoyer} aria-label="Modifier la fiche de facturation" noValidate className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4">
      <h3 className="m-0 text-sm font-black text-encre">Fiche de facturation</h3>
      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      <div className="grid gap-3 sm:grid-cols-2">
        {champs.map((c, i) => {
          const messages = invalides[c];
          return (
            <label key={c} className={`flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret ${c === "street" || c === "organisation_name" ? "sm:col-span-2" : ""}`}>
              {LIBELLES_CONTACT[c]}
              <input
                ref={i === 0 ? premier : undefined}
                type={c === "email" ? "email" : "text"}
                autoComplete="off"
                value={v[c] ?? ""}
                onChange={(e) => setV({ ...v, [c]: e.target.value })}
                aria-invalid={messages?.length ? true : undefined}
                aria-describedby={messages?.length ? `${formId}-${c}` : undefined}
                className={champ}
              />
              {messages?.length ? (
                <span id={`${formId}-${c}`} className="font-normal text-ton-erreur">
                  {messages.join(" ")}
                </span>
              ) : null}
            </label>
          );
        })}
      </div>
      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={envoi} className={`${bouton} bg-encre text-white disabled:opacity-60`}>
          {envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/10 bg-white text-encre`}>
          Annuler
        </button>
      </div>
    </form>
  );
}
