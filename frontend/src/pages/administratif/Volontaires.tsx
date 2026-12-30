import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { versSaisie } from "../../lib/montantSaisi";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Colonnes } from "../../api/administratif";
import {
  creerForfait,
  retirerForfait,
  useVolontaire,
  useVolontaires,
  type Controle,
  type FicheVolontaire,
  type FormulaireForfait,
  type LigneVolontaire,
  type ListeVolontaires,
  type PaiementVolontaire,
  type SaisieForfait,
} from "../../api/administratifVolontaires";
import { ApiError } from "../../api/client";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { ChargementFiche, Fermer, LibelleOuvrant, OuvrirDetail, avec as avecBase, jour, lienDeRangee, useTitreFiche } from "./PiecesCommunes";
import { ChoixCherche, chercheurLocal } from "./ChoixCherche";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A19) : les Volontaires d'Administratif (v1 `administratio/volunteers`).
// La liste nominative annuelle des défraiements, une ligne par personne (notes
// de frais km et forfaits), confrontée au barème légal de l'année ; la fiche
// d'une personne dans le tiroir (`?person=<clé>`) ; et pour un admin du hub,
// enregistrer un défraiement forfaitaire (`?allowance=1`) ou retirer un forfait
// pas encore payé. Les plafonds légaux (par jour, par an, majoré, cumul avec
// les km) sont tenus par le serveur, comme en v1 : ce qui en sort est refusé.

const BASE = "/administration/volunteers";
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(BASE, params, changements);

const nombre = (n: number, decimales = 1) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: decimales }).format(n);
const parKm = (valeur: number, decimales: number) =>
  `${new Intl.NumberFormat("fr-BE", { minimumFractionDigits: decimales, maximumFractionDigits: decimales }).format(valeur)} € / km`;
const aujourdhui = () => new Date().toISOString().slice(0, 10);
// « 44,02 », tel qu'on le retape dans le champ montant.

const TONS: Record<Controle["ton"], string> = {
  alerte: "bg-tuile-rose text-ton-erreur",
  attention: "bg-tuile-ble text-ton-attention",
  ok: "bg-tuile-pousse text-ton-succes",
};

export function Volontaires() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useVolontaires(params, lentille === true);
  const personne = params.get("person");
  const forfait = params.get("allowance") === "1";
  const [annonce, setAnnonce] = useState("");
  // Une personne qui quitte la liste (son dernier défraiement retiré) : le
  // focus va à la rangée voisine, sinon au titre.
  const retourApres = useRef<number | null | undefined>(undefined);

  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<ListeVolontaires>({ queryKey: ["administratif", "volontaires"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <CadreAdministratif
      titre="Volontaires"
      ecran="volunteers"
      lentille={lentille}
      requete={requete}
      sousTitre={(l) => l.sous_titre}
      actions={(l) => (
        <>
          <a href={l.csv} className={`${bouton} border border-encre/10 bg-white text-encre`}>
            Liste nominative (CSV)
          </a>
          {l.gestes.ajouter && (
            <Link
              to={avec(params, { allowance: "1", person: null })}
              data-testid="ouvrir-forfait"
              className={`${bouton} bg-encre text-white hover:bg-encre-douce`}
            >
              Enregistrer un défraiement forfaitaire
            </Link>
          )}
        </>
      )}
    >
      {(l) => {
        // Le tableau numérote ses rangées : une personne y a son rang (1, 2…).
        const rangs = new Map(l.lignes.map((r, i) => [r.cle, i + 1]));
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {requete.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {annonce}
            </p>
            <div className="grid gap-4 lg:grid-cols-2">
              <Bareme liste={l} />
              <section className={`${carte} p-5`} aria-labelledby="loi-titre" data-testid="obligations">
                <h2 id="loi-titre" className="m-0 text-base font-black text-encre">
                  Ce que la loi demande
                </h2>
                <ul className="mb-0 mt-3 flex list-disc flex-col gap-1.5 pl-5 text-sm text-encre-douce">
                  {l.obligations.map((o) => (
                    <li key={o}>{o}</li>
                  ))}
                </ul>
              </section>
            </div>
            <dl className="m-0 grid gap-4 sm:grid-cols-3" data-testid="indicateurs">
              {[
                ["Personnes défrayées", String(l.totaux.personnes)],
                ["Kilomètres remboursés", nombre(Math.round(l.totaux.km), 0)],
                ["Montant remboursé", euros(l.totaux.montant_cents)],
              ].map(([libelle, valeur]) => (
                <div key={libelle} className={`${carte} p-4`}>
                  <dt className="text-xs font-bold text-texte-discret">{libelle}</dt>
                  <dd className="m-0 mt-1 text-2xl font-black tabular-nums text-encre">{valeur}</dd>
                </div>
              ))}
            </dl>
            <h2 className="m-0 text-lg font-black text-encre">
              Défraiements {l.annee} <span className="text-sm font-bold text-texte-discret">({l.totaux.personnes})</span>
            </h2>
            {l.lignes.length === 0 ? (
              <p className={`${carte} m-0 p-6 text-encre-douce`} data-testid="liste-vide">
                {l.vide}
              </p>
            ) : (
              <Tableau<LigneVolontaire>
                legende={`Défraiements ${l.annee}`}
                colonnes={l.colonnes}
                definitions={definitions(l, params)}
                lignes={l.lignes}
                cle={(r) => rangs.get(r.cle) ?? 0}
                courante={personne ? (rangs.get(personne) ?? null) : null}
                piedLibelle={`Total · ${l.totaux.personnes === 1 ? "1 personne" : `${l.totaux.personnes} personnes`}`}
                onColonnes={poserColonnes}
                onOuvrir={(r) => naviguer(avec(params, { person: r.cle, allowance: null }))}
                ouvrir={(r) => <OuvrirDetail to={avec(params, { person: r.cle, allowance: null })} nom={r.nom} />}
              />
            )}
            {personne !== null && (
              <TiroirPersonne
                cle={personne}
                titre={l.lignes.find((r) => r.cle === personne)?.nom ?? null}
                onFermer={() => naviguer(avec(params, { person: null }), { replace: true })}
                annoncer={setAnnonce}
                onPartie={(message) => {
                  const i = l.lignes.findIndex((r) => r.cle === personne);
                  const voisin = i < 0 ? null : (l.lignes[i + 1] ?? l.lignes[i - 1]);
                  // Le rang que la voisine aura une fois la personne partie.
                  retourApres.current = voisin ? l.lignes.filter((r) => r.cle !== personne).indexOf(voisin) + 1 : null;
                  client.setQueriesData<ListeVolontaires>({ queryKey: ["administratif", "volontaires"] }, (x) =>
                    x ? { ...x, lignes: x.lignes.filter((r) => r.cle !== personne) } : x,
                  );
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaires"] });
                  setAnnonce(message);
                  naviguer(avec(params, { person: null }), { replace: true });
                }}
                retour={() => {
                  const cible = retourApres.current;
                  if (cible === undefined) return null;
                  retourApres.current = undefined;
                  return lienDeRangee(cible);
                }}
              />
            )}
            {forfait && l.formulaire && (
              <TiroirForfait
                formulaire={l.formulaire}
                onFermer={() => naviguer(avec(params, { allowance: null }), { replace: true })}
                onEnregistre={(cle, annee, structure, message) => {
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaires"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "volontaire"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
                  void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
                  setAnnonce(message);
                  // Comme la v1 : la liste de l'année du défraiement, et sa personne ouverte.
                  const filtre = params.get("structure_id");
                  naviguer(
                    avec(params, {
                      allowance: null,
                      person: cle,
                      fiscal_year: String(annee),
                      structure_id: filtre && structure && structure !== filtre ? structure : filtre,
                    }),
                    { replace: true },
                  );
                }}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Le barème et les colonnes ────────────────────────────────────────────────

function Bareme({ liste }: { liste: ListeVolontaires }) {
  const b = liste.bareme;
  const ligne = (libelle: string, valeur: ReactNode, testid?: string) => (
    <div className="flex justify-between gap-4" data-testid={testid}>
      <dt className="text-texte-discret">{libelle}</dt>
      <dd className="m-0 text-right tabular-nums text-encre">{valeur}</dd>
    </div>
  );
  return (
    <section className={`${carte} p-5`} aria-labelledby="bareme-titre" data-testid="bareme">
      <h2 id="bareme-titre" className="m-0 text-base font-black text-encre">
        Barème légal
      </h2>
      <dl className="mb-0 mt-3 flex flex-col gap-2 text-sm">
        {ligne(
          "Plafond voiture (frais réels)",
          b.km_voiture ? (
            <>
              {parKm(Number(b.km_voiture), 4)}
              {b.km_voiture_du && b.km_voiture_au && (
                <span className="block text-xs text-texte-discret">
                  du {jour(b.km_voiture_du)} au {jour(b.km_voiture_au)}
                </span>
              )}
            </>
          ) : (
            <span className="text-texte-discret">Barème à mettre à jour</span>
          ),
        )}
        {ligne(
          "Tarif du hub",
          <>
            <span className={b.taux_hub_au_dessus ? "font-bold text-ton-erreur" : undefined}>{parKm(b.taux_hub_cents / 100, 2)}</span>
            {b.taux_hub_au_dessus !== null && (
              <span className={`block text-xs ${b.taux_hub_au_dessus ? "text-ton-erreur" : "text-ton-succes"}`}>
                {b.taux_hub_au_dessus ? "Au-dessus du plafond : l'excédent est imposable" : "Sous le plafond"}
              </span>
            )}
          </>,
          "taux-hub",
        )}
        {b.forfait ? (
          <>
            {ligne(
              "Défraiement forfaitaire",
              <>
                {euros(b.forfait.jour_cents)} par jour, {euros(b.forfait.an_cents)} par an
                <span className="block text-xs text-texte-discret">
                  {euros(b.forfait.an_majore_cents)} par an pour les catégories spéciales (sport, garde de nuit, transport de malades)
                </span>
              </>,
              "forfait",
            )}
            {b.forfait.velo && ligne("Plafond vélo", parKm(Number(b.forfait.velo), 2))}
          </>
        ) : (
          <p className="m-0 text-xs text-texte-discret">{b.forfait_inconnu}</p>
        )}
      </dl>
      <p className="mb-0 mt-3 text-xs text-texte-discret">{b.cumul}</p>
    </section>
  );
}

function Controles({ controles }: { controles: Controle[] }) {
  return (
    <span className="flex flex-wrap gap-1">
      {controles.map((c) => (
        <span key={c.cle} className={`rounded-full px-2 py-0.5 text-xs font-bold ${TONS[c.ton]}`} data-controle={c.cle}>
          {c.libelle}
        </span>
      ))}
    </span>
  );
}

function definitions(liste: ListeVolontaires, params: URLSearchParams): Record<string, DefinitionColonne<LigneVolontaire>> {
  const defraiements = (n: number) => (n === 1 ? "1 défraiement" : `${n} défraiements`);
  return {
    person: { rendu: (r) => <LibelleOuvrant to={avec(params, { person: r.cle, allowance: null })} nom={r.nom} /> },
    email: { rendu: (r) => r.email && <span className="block max-w-60 truncate text-encre-douce">{r.email}</span> },
    payments: {
      rendu: (r) => <span className="whitespace-nowrap text-encre-douce">{defraiements(r.paiements)}</span>,
      total: defraiements(liste.totaux.paiements),
    },
    forfait: { droite: true, rendu: (r) => (r.forfait_cents === null ? null : euros(r.forfait_cents)), total: euros(liste.totaux.forfait_cents) },
    km: { droite: true, rendu: (r) => nombre(r.km), total: `${nombre(liste.totaux.km)} km` },
    amount: { droite: true, rendu: (r) => <span className="font-bold text-encre">{euros(r.montant_cents)}</span>, total: euros(liste.totaux.montant_cents) },
    control: { rendu: (r) => <Controles controles={r.controles} /> },
  };
}

// ── Le tiroir d'une personne ─────────────────────────────────────────────────

function TiroirPersonne({
  cle,
  titre,
  onFermer,
  annoncer,
  onPartie,
  retour,
}: {
  cle: string;
  titre: string | null;
  onFermer: () => void;
  annoncer: (message: string) => void;
  onPartie: (message: string) => void;
  retour: () => HTMLElement | null;
}) {
  const [params] = useSearchParams();
  const requete = useVolontaire(cle, params);
  const titreId = useId();
  const introuvable = requete.error instanceof ApiError && requete.error.status === 404;
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {requete.data ? (
        <Fiche fiche={requete.data} titreId={titreId} onFermer={onFermer} annoncer={annoncer} onPartie={onPartie} />
      ) : (
        <ChargementFiche
          titreId={titreId}
          titre={titre ?? "Volontaire"}
          erreur={introuvable ? "Cette personne n'a pas de défraiement dans cette liste." : requete.isError ? "Impossible de charger cette fiche." : null}
          onFermer={onFermer}
        />
      )}
    </Tiroir>
  );
}

function Fiche({
  fiche,
  titreId,
  onFermer,
  annoncer,
  onPartie,
}: {
  fiche: FicheVolontaire;
  titreId: string;
  onFermer: () => void;
  annoncer: (message: string) => void;
  onPartie: (message: string) => void;
}) {
  const client = useQueryClient();
  const titre = useTitreFiche();
  // Le forfait dont la confirmation est ouverte, et celui à qui rendre le focus.
  const [retrait, setRetrait] = useState<number | null>(null);
  const [retour, setRetour] = useState<number | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const alerte = useRef<HTMLParagraphElement>(null);
  const boutons = useRef<Record<number, HTMLButtonElement | null>>({});
  const confirmer = useRef<HTMLButtonElement>(null);

  // La confirmation ouverte : le focus va à son bouton (elle n'a pas de champ).
  useEffect(() => {
    if (retrait !== null) confirmer.current?.focus();
  }, [retrait]);
  // Refermée (Annuler) : au bouton « Retirer » s'il est encore là, sinon au titre.
  useEffect(() => {
    if (retrait !== null || retour === null) return;
    const b = boutons.current[retour];
    (b?.isConnected ? b : titre.current)?.focus();
    setRetour(null);
  }, [retrait, retour, fiche, titre]);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);

  const retirer = async (p: PaiementVolontaire) => {
    if (envoi || p.forfait_id === null) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const r = await retirerForfait(p.forfait_id);
      // Son seul défraiement de l'année : la personne quitte la liste.
      if (fiche.paiements.length === 1) {
        onPartie(r.message);
        return;
      }
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "volontaire"] }),
        client.invalidateQueries({ queryKey: ["administratif", "volontaires"] }),
      ]);
      void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
      void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
      annoncer(r.message);
      setRetrait(null);
      setRetour(p.forfait_id);
    } catch (e) {
      annoncer("");
      const refus = refusDe(e);
      setErreur(messageRefus(refus, "Le retrait n'a pas abouti. Réessaie."));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(false);
    }
  };

  const dt = "text-xs font-bold text-texte-discret";
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex items-center gap-2 text-xs text-texte-discret">
          <span className="font-bold">Défraiements {fiche.annee}</span>
          <span className="ml-auto">
            <Fermer onFermer={onFermer} />
          </span>
        </div>
        <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {fiche.nom}
        </h2>
        {fiche.email && <p className="m-0 text-sm text-texte-discret">{fiche.email}</p>}
      </header>
      <div className="flex flex-col gap-6 px-6 py-5">
        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm" data-testid="faits">
          {[
            ["Kilomètres", nombre(fiche.faits.km)],
            ["Montant", euros(fiche.faits.montant_cents)],
            ["Forfaits", fiche.faits.forfait_cents === null ? "Aucun" : euros(fiche.faits.forfait_cents)],
            ["Défraiements", String(fiche.faits.paiements)],
          ].map(([libelle, valeur]) => (
            <div key={libelle}>
              <dt className={dt}>{libelle}</dt>
              <dd className="m-0 mt-0.5 tabular-nums text-encre">{valeur}</dd>
            </div>
          ))}
          <div className="col-span-2">
            <dt className={dt}>Contrôle</dt>
            <dd className="m-0 mt-1">
              <Controles controles={fiche.controles} />
            </dd>
          </div>
        </dl>
        {erreur && (
          <p
            ref={alerte}
            role="alert"
            tabIndex={-1}
            className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none"
            data-testid="erreur-retrait"
          >
            {erreur}
          </p>
        )}
        <section aria-labelledby="defraiements-titre">
          <h3 id="defraiements-titre" className="m-0 text-sm font-black text-encre">
            Défraiements de l'année
          </h3>
          <ul className="m-0 mt-2 list-none divide-y divide-encre/7 p-0 text-sm" data-testid="paiements">
            {fiche.paiements.map((p) => (
              <li key={`${p.regime}-${p.reference}`} className="flex flex-col gap-2 py-2" data-testid="paiement">
                <div className="flex items-start justify-between gap-3">
                  <span className="min-w-0 text-encre-douce">
                    <span className="tabular-nums">{jour(p.date)}</span> · <span className="font-mono text-xs text-texte-discret">{p.reference}</span>
                    <span className="block text-xs text-texte-discret">
                      {detail(p)}
                      {p.au_dessus && <span className="text-ton-erreur"> · au-dessus du plafond</span>}
                    </span>
                  </span>
                  <span className="flex-none tabular-nums text-encre">{euros(p.montant_cents)}</span>
                </div>
                {p.retirable && p.forfait_id !== null && retrait !== p.forfait_id && (
                  <button
                    type="button"
                    ref={(b) => {
                      boutons.current[p.forfait_id!] = b;
                    }}
                    aria-label={`Retirer le défraiement du ${jour(p.date)}`}
                    onClick={() => {
                      setErreur(null);
                      setRetrait(p.forfait_id);
                    }}
                    className={`inline-flex min-h-11 min-w-11 items-center self-start text-sm font-bold text-ton-erreur underline ${focus}`}
                  >
                    Retirer
                  </button>
                )}
                {retrait === p.forfait_id && p.forfait_id !== null && (
                  <div className="flex flex-col gap-2 rounded-xl bg-tuile-rose p-3" data-testid="confirmer-retrait">
                    <p className="m-0 text-sm text-ton-erreur">Retirer ce défraiement ? Sa dépense, pas encore payée, est supprimée avec motif au journal.</p>
                    <div className="flex flex-wrap gap-2">
                      <button
                        ref={confirmer}
                        type="button"
                        aria-disabled={envoi || undefined}
                        onClick={() => void retirer(p)}
                        className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}
                      >
                        {envoi ? "Retrait…" : "Retirer le défraiement"}
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setRetrait(null);
                          setRetour(p.forfait_id);
                        }}
                        className={secondaire}
                      >
                        Annuler
                      </button>
                    </div>
                  </div>
                )}
              </li>
            ))}
          </ul>
        </section>
      </div>
    </div>
  );
}

function detail(p: PaiementVolontaire) {
  if (p.regime === "forfait") {
    const jours = p.jours === 1 ? "forfait, 1 jour" : `forfait, ${p.jours ?? 0} jours`;
    return `${jours}${p.objet ? ` (${p.objet})` : ""}${p.categorie_speciale ? " · catégorie spéciale" : ""}`;
  }
  return `${nombre(p.km ?? 0)} km à ${((p.taux_cents ?? 0) / 100).toFixed(2).replace(".", ",")} €`;
}

// ── Le formulaire d'un défraiement forfaitaire ───────────────────────────────

type Champ = "nom" | "email" | "date" | "jours" | "montant";
const ORDRE: Champ[] = ["nom", "email", "date", "jours", "montant"];
// Les champs du modèle, rendus aux champs du formulaire.
const CHAMPS: Record<string, Champ> = {
  volunteer_name: "nom",
  volunteer_email: "email",
  on: "date",
  days: "jours",
  amount_cents: "montant",
  amount_euros: "montant",
};
const PERSONNE_MANQUANTE = "Choisis un membre ou écris le nom du volontaire.";

function TiroirForfait({
  formulaire,
  onFermer,
  onEnregistre,
}: {
  formulaire: FormulaireForfait;
  onFermer: () => void;
  onEnregistre: (cle: string, annee: number, structure: string | null, message: string) => void;
}) {
  const titreId = useId();
  const id = useId();
  const titre = useTitreFiche();
  const [v, setV] = useState<SaisieForfait>({
    user_id: "",
    volunteer_name: "",
    volunteer_email: "",
    structure_id: formulaire.structure_id ? String(formulaire.structure_id) : "",
    on: aujourdhui(),
    days: "1",
    amount_euros: "",
    purpose: "",
    special_category: false,
  });
  const [envoi, setEnvoi] = useState(false);
  const [erreurs, setErreurs] = useState<Partial<Record<Champ, string>>>({});
  const [general, setGeneral] = useState<string | null>(null);
  // Chaque refus : le focus va au premier champ en faute (sinon au résumé),
  // après le rendu qui pose `aria-invalid`, et le refus s'annonce.
  const [refus, setRefus] = useState(0);
  const [annonce, setAnnonce] = useState("");
  const champs = useRef<Partial<Record<Champ, HTMLInputElement | null>>>({});
  const resume = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (!refus) return;
    const premier = ORDRE.find((c) => erreurs[c] && champs.current[c]?.isConnected);
    (premier ? champs.current[premier] : resume.current)?.focus();
  }, [refus]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuser = (parChamp: Partial<Record<Champ, string>>, autres: string | null) => {
    setErreurs(parChamp);
    setGeneral(autres);
    const tout = [...ORDRE.flatMap((c) => (parChamp[c] ? [parChamp[c]] : [])), ...(autres ? [autres] : [])].join(" ");
    // Une espace insécable alterne : un même refus redit se réannonce.
    setAnnonce((a) => (a.endsWith("\u00a0") ? tout : `${tout}\u00a0`));
    setRefus((n) => n + 1);
  };

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    if (!v.user_id && !v.volunteer_name.trim()) return refuser({ nom: PERSONNE_MANQUANTE }, null);
    if (!v.amount_euros.trim()) return refuser({ montant: "Indique le montant." }, null);
    setEnvoi(true);
    try {
      const corps = v.user_id ? { ...v, volunteer_name: "", volunteer_email: "" } : v;
      const r = await creerForfait(corps);
      onEnregistre(r.forfait.cle, r.forfait.annee, v.structure_id || null, r.message);
    } catch (err) {
      const r = refusDe(err);
      if (r.code !== "invalid") {
        refuser({}, messageRefus(r));
        return;
      }
      const parChamp: Partial<Record<Champ, string>> = {};
      const autres: string[] = [];
      for (const [cle, messages] of Object.entries(r.champs ?? {})) {
        const c = CHAMPS[cle];
        if (c) parChamp[c] = [parChamp[c], ...messages].filter(Boolean).join(" ");
        else autres.push(...messages);
      }
      // La personne manquante se dit sur le champ du nom.
      const i = autres.indexOf(PERSONNE_MANQUANTE);
      if (i >= 0 && !v.user_id) {
        autres.splice(i, 1);
        parChamp.nom = PERSONNE_MANQUANTE;
      }
      refuser(parChamp, autres.length ? autres.join(" ") : Object.keys(parChamp).length ? null : messageRefus(r));
    } finally {
      setEnvoi(false);
    }
  };

  const jours = Math.max(1, Number(v.days) || 1);
  const plafondJour = formulaire.jour_cents === null ? null : formulaire.jour_cents * jours;
  const proprietes = (c: Champ, aide?: string) => ({
    ref: (el: HTMLInputElement | null) => {
      champs.current[c] = el;
    },
    "aria-invalid": erreurs[c] ? true : undefined,
    "aria-describedby": [erreurs[c] ? `${id}-${c}-erreur` : null, aide].filter(Boolean).join(" ") || undefined,
    className: `${champ} ${erreurs[c] ? "border-alerte" : "border-filet-champ"}`,
  });
  const message = (c: Champ) =>
    erreurs[c] ? (
      <span id={`${id}-${c}-erreur`} className="text-xs font-normal text-alerte">
        {erreurs[c]}
      </span>
    ) : null;

  const chercherMembres = useMemo(() => chercheurLocal(formulaire.membres.map((m) => ({ cle: String(m.id), libelle: m.nom }))), [formulaire.membres]);
  return (
    <Tiroir titreId={titreId} onFermer={onFermer}>
      <form noValidate onSubmit={(e) => void envoyer(e)} className="flex flex-col gap-4 p-6" data-testid="formulaire-forfait">
        <div className="flex items-start justify-between gap-2">
          <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Enregistrer un défraiement forfaitaire
          </h2>
          <Fermer onFermer={onFermer} />
        </div>
        <p className="m-0 text-xs text-texte-discret">
          Un forfait couvre des frais sans justificatif, dans les plafonds de l'année. Ce qui dépasse le barème est refusé : au-delà, tout ce que la personne a
          reçu dans l'année deviendrait imposable. La dépense « prête au paiement » est créée avec le défraiement, et se rapproche du virement.
        </p>
        <p className="sr-only" aria-live="assertive" data-testid="annonce-refus">
          {annonce}
        </p>
        {general && (
          <p
            ref={resume}
            tabIndex={-1}
            className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none"
            data-testid="erreur-forfait"
          >
            {general}
          </p>
        )}
        <label className={etiquette}>
          Membre
          <ChoixCherche
            valeur={v.user_id}
            libelle={formulaire.membres.find((m) => String(m.id) === v.user_id)?.nom ?? null}
            chercher={chercherMembres}
            vide="Autre personne (nom ci-dessous)"
            etiquette="Membre"
            onChoisir={(cle) => setV({ ...v, user_id: cle })}
          />
        </label>
        {!v.user_id && (
          <div className="grid gap-4 sm:grid-cols-2">
            <label className={etiquette}>
              Nom (si pas membre)
              <input
                type="text"
                value={v.volunteer_name}
                onChange={(e) => setV({ ...v, volunteer_name: e.target.value })}
                autoComplete="off"
                {...proprietes("nom")}
              />
              {message("nom")}
            </label>
            <label className={etiquette}>
              E-mail
              <input
                type="email"
                value={v.volunteer_email}
                onChange={(e) => setV({ ...v, volunteer_email: e.target.value })}
                autoComplete="off"
                {...proprietes("email")}
              />
              {message("email")}
            </label>
          </div>
        )}
        {formulaire.structures.length > 1 && (
          <label className={etiquette}>
            Structure
            <select value={v.structure_id} onChange={(e) => setV({ ...v, structure_id: e.target.value })} className={`${champ} border-filet-champ`}>
              {formulaire.structures.map((s) => (
                <option key={s.id} value={String(s.id)}>
                  {s.nom}
                </option>
              ))}
            </select>
          </label>
        )}
        <div className="grid gap-4 sm:grid-cols-3">
          <label className={etiquette}>
            Date
            <input type="date" value={v.on} onChange={(e) => setV({ ...v, on: e.target.value })} {...proprietes("date")} />
            {message("date")}
          </label>
          <label className={etiquette}>
            Jours
            <input type="text" inputMode="numeric" value={v.days} onChange={(e) => setV({ ...v, days: e.target.value })} {...proprietes("jours")} />
            {message("jours")}
          </label>
          <label className={etiquette}>
            Montant (€)
            <input
              type="text"
              inputMode="decimal"
              value={v.amount_euros}
              placeholder={formulaire.jour_cents === null ? undefined : versSaisie(formulaire.jour_cents)}
              onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
              {...proprietes("montant", plafondJour === null ? undefined : `${id}-plafond`)}
            />
            {message("montant")}
          </label>
        </div>
        {plafondJour !== null && (
          <p id={`${id}-plafond`} className="m-0 text-xs text-texte-discret" data-testid="plafond-jour">
            Plafond pour {jours === 1 ? "1 jour" : `${jours} jours`} : {euros(plafondJour)}
          </p>
        )}
        <label className={etiquette}>
          Pour quoi (chantier, animation…)
          <input type="text" value={v.purpose} onChange={(e) => setV({ ...v, purpose: e.target.value })} className={`${champ} border-filet-champ`} />
        </label>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre-douce">
          <input
            type="checkbox"
            checked={v.special_category}
            onChange={(e) => setV({ ...v, special_category: e.target.checked })}
            className={`mt-0.5 h-5 w-5 flex-none ${focus}`}
          />
          Catégorie spéciale (sport, garde de nuit, transport non urgent de malades) : plafond annuel majoré
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`}>
            {envoi ? "Enregistrement…" : "Enregistrer"}
          </button>
          <button type="button" onClick={onFermer} className={secondaire}>
            Annuler
          </button>
        </div>
      </form>
    </Tiroir>
  );
}
