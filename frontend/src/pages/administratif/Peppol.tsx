import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Colonnes } from "../../api/administratif";
import {
  gestePeppol,
  releverPeppol,
  useFichePeppol,
  usePeppol,
  type DepenseCandidate,
  type FichePeppol,
  type LigneATraiter,
  type LigneTraitee,
  type ListePeppol,
  type Proposition,
} from "../../api/administratifPeppol";
import { ApiError } from "../../api/client";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A11) : les factures d'achat reçues par Peppol (v1
// `administratio/peppol_invoices`). Deux vues, « À traiter » et « Traitées »,
// chacune dans le tableau d'Administratif (colonnes choisies par la personne,
// total TTC en pied) ; une facture s'ouvre dans le tiroir (`?facture=`, un
// lien qui se partage) avec ce qu'elle dit, les dépenses proposées au
// rattachement et les gestes de la v1 : rattacher, créer la dépense, écarter,
// remettre à traiter. « Récupérer les factures Peppol » relève la boîte.
// La boîte est une file du hub : ni la structure ni l'exercice ne la filtrent.

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;
const accent = `${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaire = `${bouton} border border-encre/10 bg-white text-encre aria-disabled:opacity-60`;

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
export const jour = (iso: string | null) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(versDate(iso)) : null;

function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/peppol${q ? `?${q}` : ""}`;
}

export function Peppol() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = usePeppol(params, lentille === true);
  const facture = Number(params.get("facture")) || null;
  const [annonce, setAnnonce] = useState("");
  // Après un geste qui sort la facture de la vue, le focus va à la rangée
  // voisine (lu par le tiroir à sa fermeture) ; undefined : l'ouvreur.
  const retourApres = useRef<number | null | undefined>(undefined);
  // « Remettre à traiter » depuis une rangée des Traitées : la rangée s'en va,
  // le focus va à sa voisine une fois la liste relue (sinon au titre).
  const remise = useRef<{ retiree: number; cible: number | null } | null>(null);
  const liste = requete.data;
  useEffect(() => {
    const r = remise.current;
    if (!r || !liste || liste.lignes.some((f) => f.id === r.retiree)) return;
    remise.current = null;
    lienDeRangee(r.cible)?.focus();
  }, [liste]);

  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListePeppol>({ queryKey: ["administratif", "peppol"] }, (d) => (d ? { ...d, colonnes: c } : d));
  const fermerTiroir = () => naviguer(avec(params, { facture: null }), { replace: true });
  const relire = () => client.invalidateQueries({ queryKey: ["administratif"] });

  return (
    <CadreAdministratif
      titre="Factures Peppol"
      ecran="peppol_invoices"
      lentille={lentille}
      requete={requete}
      nonFiltre
      actions={() => <Relever annoncer={setAnnonce} apres={relire} />}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          <Onglets liste={l} />
          {l.lignes.length === 0 ? (
            <div className={`${carte} p-6`} data-testid="vide">
              {l.vue === "traitees" ? (
                <p className="m-0 text-encre-douce">Aucune facture traitée pour l'instant.</p>
              ) : (
                <>
                  <h2 className="m-0 text-lg font-black text-encre">Rien à traiter</h2>
                  <p className="mb-0 mt-1 text-encre-douce">Les nouvelles factures d'achat arrivent ici chaque heure, ou d'un clic sur « Récupérer les factures Peppol ».</p>
                </>
              )}
            </div>
          ) : (
            <>
              {l.tronque && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.plafond.toLocaleString("fr-BE")} factures les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur toutes.
                </p>
              )}
              {l.vue === "traitees" ? (
                <Tableau<LigneTraitee>
                  legende="Factures Peppol traitées"
                  colonnes={l.colonnes}
                  definitions={definitionsTraitees(l, params, setAnnonce, relire, (id) => {
                    remise.current = id === null ? null : { retiree: id, cible: voisine(l, id) };
                  })}
                  lignes={l.lignes as LigneTraitee[]}
                  cle={(f) => f.id}
                  courante={facture}
                  piedLibelle={`Total (${l.total.toLocaleString("fr-BE")})`}
                  onColonnes={poserColonnes}
                  onOuvrir={(f) => naviguer(avec(params, { facture: String(f.id) }))}
                  ouvrir={(f) => <Ouvrir vers={avec(params, { facture: String(f.id) })} nom={f.nom} />}
                />
              ) : (
                <Tableau<LigneATraiter>
                  legende="Factures Peppol à traiter"
                  colonnes={l.colonnes}
                  definitions={definitionsATraiter(l, params)}
                  lignes={l.lignes as LigneATraiter[]}
                  cle={(f) => f.id}
                  courante={facture}
                  piedLibelle={`Total à traiter (${l.total.toLocaleString("fr-BE")})`}
                  onColonnes={poserColonnes}
                  onOuvrir={(f) => naviguer(avec(params, { facture: String(f.id) }))}
                  ouvrir={(f) => <Ouvrir vers={avec(params, { facture: String(f.id) })} nom={f.fournisseur} />}
                />
              )}
            </>
          )}
          {facture !== null && (
            <TiroirFacture
              id={facture}
              titre={nomDeLigne(l, facture)}
              annoncer={setAnnonce}
              onFermer={fermerTiroir}
              apres={(resultat, sortie) => {
                setAnnonce(resultat);
                void relire();
                if (sortie) {
                  retourApres.current = voisine(l, facture);
                  fermerTiroir();
                }
              }}
              allerDepense={(url, message) => naviguer(url.replace(/^\/app/, ""), { state: { annonce: message } })}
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

function nomDeLigne(l: ListePeppol, id: number): string | null {
  const ligne = l.lignes.find((f) => f.id === id);
  if (!ligne) return null;
  return "nom" in ligne ? ligne.nom : ligne.fournisseur;
}

function voisine(l: ListePeppol, id: number): number | null {
  const i = l.lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (l.lignes[i + 1] ?? l.lignes[i - 1])?.id ?? null;
}

function lienDeRangee(id: number | null): HTMLElement | null {
  const el = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-ouvre-tiroir]`);
  return el ?? document.querySelector<HTMLElement>("main h1");
}

// ── « Récupérer les factures Peppol » ───────────────────────────────────────

function Relever({ annoncer, apres }: { annoncer: (t: string) => void; apres: () => void }) {
  const [enCours, setEnCours] = useState(false);
  const [erreur, setErreur] = useState("");
  const relever = () => {
    if (enCours) return;
    setEnCours(true);
    setErreur("");
    annoncer("Récupération des factures Peppol…");
    releverPeppol().then(
      (r) => {
        setEnCours(false);
        annoncer(r.message);
        apres();
      },
      (e) => {
        setEnCours(false);
        annoncer("");
        const r = refusDe(e);
        setErreur(r.messages.length ? r.messages.join(" ") : "La boîte Peppol n'a pas pu être relevée. Réessaie.");
      },
    );
  };
  return (
    <div className="flex flex-col items-end gap-1">
      <button type="button" onClick={relever} aria-disabled={enCours || undefined} className={accent} data-testid="relever">
        {enCours ? "Récupération…" : "Récupérer les factures Peppol"}
      </button>
      {erreur && (
        <p role="alert" className="m-0 max-w-sm text-right text-sm text-alerte">
          {erreur}
        </p>
      )}
    </div>
  );
}

// ── Onglets ─────────────────────────────────────────────────────────────────

function Onglets({ liste }: { liste: ListePeppol }) {
  const [params] = useSearchParams();
  const onglets = [
    { cle: "a_traiter", libelle: "À traiter", nombre: liste.compteurs.a_traiter },
    { cle: "traitees", libelle: "Traitées", nombre: liste.compteurs.traitees },
  ];
  return (
    <nav aria-label="Vues des factures Peppol" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {onglets.map((o) => {
          const courant = o.cle === liste.vue;
          return (
            <li key={o.cle} className="flex-none">
              <Link
                to={avec(params, { vue: o.cle === "a_traiter" ? null : o.cle, facture: null })}
                aria-current={courant ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  courant ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.libelle} <span className={`text-xs tabular-nums ${courant ? "text-white/80" : "text-texte-discret"}`}>{o.nombre}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Les tableaux ────────────────────────────────────────────────────────────

function Ouvrir({ vers, nom }: { vers: string; nom: string }) {
  return (
    <Link
      to={vers}
      data-ouvre-tiroir=""
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
    >
      <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        <rect x="3" y="3" width="18" height="18" rx="2" />
        <path d="M15 3v18" />
      </svg>
      <span className="sr-only">Ouvrir la facture « {nom} »</span>
    </Link>
  );
}

const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";

function NoteDeCredit() {
  return <span className={`${pastille} ml-2 bg-tuile-ble text-ton-attention`}>Note de crédit</span>;
}

function definitionsATraiter(l: ListePeppol, params: URLSearchParams): Record<string, DefinitionColonne<LigneATraiter>> {
  return {
    date: { rendu: (f) => jour(f.date) },
    fournisseur: {
      rendu: (f) => (
        <>
          <Link to={avec(params, { facture: String(f.id) })} className={`inline-flex min-h-11 items-center ${lien}`}>
            {f.fournisseur}
          </Link>
          {f.note_de_credit && <NoteDeCredit />}
        </>
      ),
    },
    tva: { rendu: (f) => f.tva },
    numero: { rendu: (f) => f.numero },
    objet: { rendu: (f) => f.objet },
    paiement: {
      rendu: (f) => <span className={`${pastille} ${f.paiement.payee ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{f.paiement.libelle}</span>,
    },
    pdf: { rendu: (f) => (f.pdf ? "Oui" : "Sans PDF") },
    ttc: { droite: true, rendu: (f) => euros(f.ttc_cents), total: euros(l.totaux.ttc_cents) },
  };
}

function definitionsTraitees(
  l: ListePeppol,
  params: URLSearchParams,
  annoncer: (t: string) => void,
  relire: () => void,
  noterRemise: (id: number | null) => void,
): Record<string, DefinitionColonne<LigneTraitee>> {
  return {
    date: { rendu: (f) => jour(f.date) },
    nom: {
      rendu: (f) => (
        <>
          <Link to={avec(params, { facture: String(f.id) })} className={`inline-flex min-h-11 items-center ${lien}`}>
            {f.nom}
          </Link>
          {f.note_de_credit && <NoteDeCredit />}
        </>
      ),
    },
    statut: { rendu: (f) => f.statut.libelle },
    par: { rendu: (f) => f.par },
    traitee_le: { rendu: (f) => jour(f.traitee_le) },
    depense: {
      rendu: (f) =>
        f.depense ? (
          <Lien url={f.depense.url} className={`inline-flex min-h-11 items-center ${lien}`}>
            Voir la dépense
            <span className="sr-only"> « {f.depense.nom} »</span>
          </Lien>
        ) : f.remettre ? (
          <Remettre id={f.id} nom={f.nom} annoncer={annoncer} noter={noterRemise} apres={relire} />
        ) : null,
    },
    ttc: { droite: true, rendu: (f) => euros(f.ttc_cents), total: euros(l.totaux.ttc_cents) },
  };
}

// « Remettre à traiter », depuis la rangée d'une facture écartée.
function Remettre({
  id,
  nom,
  annoncer,
  noter,
  apres,
}: {
  id: number;
  nom: string;
  annoncer: (t: string) => void;
  noter: (id: number | null) => void;
  apres: () => void;
}) {
  const [enCours, setEnCours] = useState(false);
  return (
    <button
      type="button"
      aria-disabled={enCours || undefined}
      aria-label={`Remettre à traiter « ${nom} »`}
      onClick={() => {
        if (enCours) return;
        setEnCours(true);
        noter(id);
        gestePeppol(id, "remettre").then(
          (r) => {
            annoncer(`${r.message} « ${nom} »`);
            apres();
          },
          (e) => {
            noter(null);
            setEnCours(false);
            annoncer(messageRefus(refusDe(e)));
          },
        );
      }}
      className={`inline-flex min-h-11 items-center ${lien}`}
    >
      Remettre à traiter
    </button>
  );
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

function TiroirFacture({
  id,
  titre,
  annoncer,
  onFermer,
  apres,
  allerDepense,
  retour,
}: {
  id: number;
  titre: string | null;
  annoncer: (t: string) => void;
  onFermer: () => void;
  // Le message du geste ; `sortie` : la facture quitte la vue (fermer le tiroir).
  apres: (message: string, sortie: boolean) => void;
  allerDepense: (url: string, message: string) => void;
  retour: () => HTMLElement | null;
}) {
  const [q, setQ] = useState("");
  const requete = useFichePeppol(id, q);
  const titreId = useId();
  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {requete.data && !introuvable ? (
        <Fiche fiche={requete.data} titreId={titreId} q={q} chercher={setQ} annoncer={annoncer} onFermer={onFermer} apres={apres} allerDepense={allerDepense} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} className="m-0 text-lg font-black text-encre">
            {titre ?? "Facture Peppol"}
          </h2>
          {requete.isError ? (
            <p role="alert" className="m-0">
              {introuvable ? "Cette facture n'existe pas dans ce hub." : "Impossible de charger cette facture."}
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
    <button type="button" onClick={onFermer} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Geste = "creer" | "rattacher" | "ecarter" | "remettre";

function Fiche({
  fiche,
  titreId,
  q,
  chercher,
  annoncer,
  onFermer,
  apres,
  allerDepense,
}: {
  fiche: FichePeppol;
  titreId: string;
  q: string;
  chercher: (q: string) => void;
  annoncer: (t: string) => void;
  onFermer: () => void;
  apres: (message: string, sortie: boolean) => void;
  allerDepense: (url: string, message: string) => void;
}) {
  const client = useQueryClient();
  const titre = useRef<HTMLHeadingElement>(null);
  const [enCours, setEnCours] = useState<string | null>(null);
  const [erreur, setErreur] = useState("");
  const alerte = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (erreur) alerte.current?.focus();
  }, [erreur]);

  // Un geste à la fois ; un refus s'affiche dans le tiroir et y prend le focus.
  const agir = (geste: Geste, cle: string, corps: Record<string, unknown> = {}) => {
    if (enCours) return;
    setEnCours(cle);
    setErreur("");
    gestePeppol(fiche.id, geste, corps).then(
      (r) => {
        setEnCours(null);
        client.setQueriesData<FichePeppol>({ queryKey: ["administratif", "peppol-fiche", fiche.id] }, () => r.facture);
        if (geste === "creer" && r.depense) {
          // Comme la v1 : la fiche de la dépense, à compléter (pôle, catégorie).
          annoncer(r.message);
          void client.invalidateQueries({ queryKey: ["administratif"] });
          allerDepense(`${r.depense.url}&mode=modifier`, r.message);
          return;
        }
        if (geste === "remettre") {
          apres(r.message, false);
          titre.current?.focus();
          return;
        }
        apres(r.message, true);
      },
      (e) => {
        setEnCours(null);
        setErreur(messageRefus(refusDe(e), "Le geste n'a pas abouti. Réessaie."));
      },
    );
  };

  const attente = fiche.statut.cle === "pending";
  const meta = [jour(fiche.date), fiche.numero && `n° ${fiche.numero}`, fiche.communication && `communication ${fiche.communication}`].filter(Boolean).join(" · ");
  return (
    <article className="flex flex-col" data-testid="fiche-peppol">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {meta && <span className="tabular-nums">{meta}</span>}
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.fournisseur.nom ?? fiche.nom}
        </h2>
        {fiche.objet && <p className="m-0 mt-0.5 text-sm text-encre-douce">{fiche.objet}</p>}
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(fiche.ttc_cents)}</p>
        <div className="mt-2 flex flex-wrap gap-1.5">
          <span className={`${pastille} bg-tuile-lavande text-encre`} data-testid="statut">
            {fiche.statut.libelle}
          </span>
          {fiche.recue && <span className={`${pastille} bg-[var(--color-pole-heroes-teinte)] text-[var(--color-pole-heroes)]`}>{fiche.recue}</span>}
          {fiche.note_de_credit && <span className={`${pastille} bg-tuile-ble text-ton-attention`}>Note de crédit</span>}
          <span className={`${pastille} ${fiche.paiement.payee ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{fiche.paiement.libelle}</span>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {erreur && (
          <p ref={alerte} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none">
            {erreur}
          </p>
        )}

        <dl className="m-0 grid gap-x-6 gap-y-3 rounded-xl border border-encre/7 bg-fond-vide/60 px-4 py-3.5 text-sm sm:grid-cols-2" data-testid="facture">
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">Fournisseur</dt>
            <dd className="m-0 mt-0.5 text-encre">
              <span className="font-semibold">{fiche.fournisseur.nom ?? "Inconnu"}</span>
              {fiche.fournisseur.tva && <span className="block text-xs tabular-nums text-encre-douce">TVA {fiche.fournisseur.tva}</span>}
              {fiche.fournisseur.email && <span className="block break-all text-xs text-encre-douce">{fiche.fournisseur.email}</span>}
            </dd>
          </div>
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">TVA selon la facture</dt>
            <dd className="m-0 mt-0.5">
              {fiche.groupes_tva.length > 0 ? (
                <table className="w-full text-xs tabular-nums text-encre" data-testid="groupes-tva">
                  <thead className="text-texte-discret">
                    <tr>
                      <th scope="col" className="py-0.5 text-left font-medium">
                        Taux
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        HT
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        TVA
                      </th>
                    </tr>
                  </thead>
                  <tbody>
                    {fiche.groupes_tva.map((g, i) => (
                      <tr key={i}>
                        <td className="py-0.5">{g.taux}</td>
                        <td className="py-0.5 text-right">{euros(g.ht_cents)}</td>
                        <td className="py-0.5 text-right">{euros(g.tva_cents)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : (
                <span className="text-xs tabular-nums text-encre">
                  HT {euros(fiche.ht_cents)} · TVA {euros(fiche.tva_cents)}
                </span>
              )}
            </dd>
          </div>
        </dl>

        {attente ? (
          <>
            <section aria-labelledby={`${titreId}-rattacher`} className="flex flex-col gap-2.5" data-testid="propositions">
              <h3 id={`${titreId}-rattacher`} className="m-0 text-sm font-black text-encre">
                La dépense est déjà en compta
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La facture devient le justificatif de la dépense choisie. Au même montant TTC, la dépense prend aussi la TVA et le fournisseur de la facture.
              </p>
              {fiche.propositions && fiche.propositions.length > 0 ? (
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {fiche.propositions.map((p) => (
                    <li key={p.id}>
                      <Candidate depense={p} proposition={p} enCours={enCours} rattacher={() => agir("rattacher", `rattacher-${p.id}`, { expense_id: p.id })} />
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="m-0 text-sm text-encre-douce">Aucune dépense sans facture au même montant, ni chez ce fournisseur.</p>
              )}
              <Recherche
                q={q}
                chercher={chercher}
                resultats={fiche.recherche?.q ? fiche.recherche.resultats : null}
                enCours={enCours}
                rattacher={(d) => agir("rattacher", `rattacher-${d.id}`, { expense_id: d.id })}
              />
            </section>

            <section aria-labelledby={`${titreId}-creer`} className="flex flex-col gap-2 rounded-xl border border-dashed border-encre/10 px-4 py-3.5">
              <h3 id={`${titreId}-creer`} className="m-0 text-sm font-black text-encre">
                C'est une nouvelle dépense
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La dépense est créée aux montants et aux taux de la facture, au nom du fournisseur (créé s'il n'existe pas), avec la facture en justificatif. Tu complètes ensuite le
                pôle et la catégorie.
              </p>
              {fiche.verrou_creation && (
                <p id={`${titreId}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
                  {fiche.verrou_creation}
                </p>
              )}
              <div>
                <button
                  type="button"
                  onClick={() => !fiche.verrou_creation && agir("creer", "creer")}
                  aria-disabled={Boolean(fiche.verrou_creation) || enCours !== null || undefined}
                  aria-describedby={fiche.verrou_creation ? `${titreId}-verrou` : undefined}
                  className={secondaire}
                >
                  {enCours === "creer" ? "Création…" : "Créer la dépense"}
                </button>
              </div>
            </section>

            <div className="flex flex-wrap items-center gap-x-3 text-sm text-encre-douce">
              <span>Déjà en compta autrement ?</span>
              <button type="button" onClick={() => agir("ecarter", "ecarter")} aria-disabled={enCours !== null || undefined} className={`inline-flex min-h-11 items-center ${lien}`}>
                {enCours === "ecarter" ? "Mise à l'écart…" : "Écarter cette facture"}
              </button>
            </div>
          </>
        ) : (
          <section aria-labelledby={`${titreId}-traitement`} className="flex flex-col gap-2" data-testid="traitement">
            <h3 id={`${titreId}-traitement`} className="m-0 text-sm font-black text-encre">
              Traitement
            </h3>
            <p className="m-0 text-sm text-encre">
              {[fiche.statut.libelle, fiche.traitement?.par && `par ${fiche.traitement.par}`, fiche.traitement?.le && `le ${jour(fiche.traitement.le)}`].filter(Boolean).join(" ")}
            </p>
            {fiche.traitement?.depense && (
              <Lien url={fiche.traitement.depense.url} className={`inline-flex min-h-11 items-center text-sm ${lien}`}>
                Voir la dépense « {fiche.traitement.depense.nom} »
              </Lien>
            )}
            {fiche.gestes.remettre && (
              <div>
                <button type="button" onClick={() => agir("remettre", "remettre")} aria-disabled={enCours !== null || undefined} className={secondaire}>
                  {enCours === "remettre" ? "Remise…" : "Remettre à traiter"}
                </button>
              </div>
            )}
          </section>
        )}

        <section aria-labelledby={`${titreId}-pdf`} className="flex flex-col gap-2">
          <h3 id={`${titreId}-pdf`} className="m-0 text-sm font-black text-encre">
            La facture
          </h3>
          {fiche.pdf ? (
            <>
              <a href={fiche.pdf.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 min-w-0 items-center break-all text-sm ${lien}`}>
                Ouvrir {fiche.pdf.nom}
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
              <iframe src={fiche.pdf.url} title={`Facture ${fiche.pdf.nom}`} className="hidden h-[60vh] w-full rounded-xl border border-encre/7 bg-fond-vide sm:block" />
            </>
          ) : (
            <p className="m-0 text-sm text-encre-douce">Le PDF de cette facture n'a pas été fourni.</p>
          )}
        </section>
      </div>
    </article>
  );
}

// Une dépense proposée (notée) ou trouvée par la recherche.
function Candidate({
  depense: d,
  proposition: p,
  enCours,
  rattacher,
}: {
  depense: DepenseCandidate;
  proposition?: Proposition;
  enCours: string | null;
  rattacher: () => void;
}) {
  const id = useId();
  const ecart = d.ecart_cents !== 0 ? `écart ${d.ecart_cents > 0 ? "+" : "−"}${euros(Math.abs(d.ecart_cents))}` : null;
  const details = [d.date && `${jour(d.date)}${d.ecart ? ` (${d.ecart})` : ""}`, d.fournisseur, d.reference, d.statut.libelle].filter(Boolean).join(" · ");
  return (
    <div
      className={`flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl bg-white px-4 py-3 ${p?.meilleure ? "border-2 border-[var(--color-pole-heroes)]" : "border border-encre/10"}`}
      data-testid={p ? "proposition" : "resultat"}
    >
      <div className="flex min-w-0 flex-[1_1_14rem] flex-col gap-1">
        <Lien url={d.url} className={`inline-flex min-h-11 min-w-0 items-center break-words text-sm ${lien}`}>
          {d.nom}
        </Lien>
        <span className="text-xs text-encre-douce">{details}</span>
        {p && (p.raisons.length > 0 || p.alertes.length > 0) && (
          <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
            {p.raisons.map((r) => (
              <li key={r} className={`${pastille} bg-tuile-pousse text-ton-succes`}>
                {r}
              </li>
            ))}
            {p.alertes.map((a) => (
              <li key={a} className={`${pastille} bg-tuile-ble text-ton-attention`}>
                Attention : {a}
              </li>
            ))}
          </ul>
        )}
        {d.verrou && (
          <p id={`${id}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
            {d.verrou}
          </p>
        )}
      </div>
      <div className="flex flex-col items-end">
        <span className="text-base font-black tabular-nums text-encre">{euros(d.ttc_cents)}</span>
        {ecart && <span className="text-xs font-bold text-ton-attention">{ecart}</span>}
        {p && <span className="text-xs font-bold text-encre-douce">{p.niveau.libelle}</span>}
      </div>
      <button
        type="button"
        onClick={() => !d.verrou && rattacher()}
        aria-disabled={Boolean(d.verrou) || enCours !== null || undefined}
        aria-label={`Rattacher la facture à « ${d.nom} »`}
        aria-describedby={d.verrou ? `${id}-verrou` : undefined}
        className={p?.meilleure ? accent : secondaire}
      >
        {enCours === `rattacher-${d.id}` ? "Rattachement…" : "Rattacher"}
      </button>
    </div>
  );
}

function Recherche({
  q,
  chercher,
  resultats,
  enCours,
  rattacher,
}: {
  q: string;
  chercher: (q: string) => void;
  resultats: DepenseCandidate[] | null;
  enCours: string | null;
  rattacher: (d: DepenseCandidate) => void;
}) {
  const [texte, setTexte] = useState(q);
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    chercher(texte.trim());
  };
  let contenu: ReactNode = null;
  if (resultats)
    contenu =
      resultats.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépenses trouvées">
          {resultats.map((d) => (
            <li key={d.id}>
              <Candidate depense={d} enCours={enCours} rattacher={() => rattacher(d)} />
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Aucune dépense ne correspond.</p>
      );
  return (
    <div className="flex flex-col gap-2">
      <form role="search" aria-label="Chercher une autre dépense" onSubmit={envoyer} className="flex flex-wrap items-end gap-2">
        <label className="flex min-w-0 flex-[1_1_12rem] flex-col gap-1 text-xs font-bold text-texte-discret">
          Chercher une autre dépense
          <input
            type="search"
            value={texte}
            onChange={(e) => setTexte(e.target.value)}
            placeholder="Nom, fournisseur, référence ou montant"
            className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
          />
        </label>
        <button type="submit" className={secondaire}>
          Chercher
        </button>
      </form>
      <p role="status" className="sr-only">
        {resultats ? (resultats.length === 1 ? "1 dépense trouvée." : `${resultats.length} dépenses trouvées.`) : ""}
      </p>
      {contenu}
    </div>
  );
}
