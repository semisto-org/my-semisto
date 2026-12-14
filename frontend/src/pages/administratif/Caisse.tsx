import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Colonnes } from "../../api/administratif";
import {
  champMouvement,
  creerMouvement,
  modifierMouvement,
  supprimerMouvement,
  useCaisse,
  type Caisse as DonneesCaisse,
  type Cloture,
  type LigneMouvement,
  type SaisieMouvement,
} from "../../api/administratifCaisse";
import { lireMontant, versSaisie } from "../../lib/montantSaisi";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { CelluleEditable, type Editeur, type Valeur } from "./CelluleEditable";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "./Tiroir";

// v2 (A7) : la Caisse d'Administratif (v1 `administratio/caisse`, dont la page redirige ici). UNE
// structure à la fois (pas de « Toutes »), la carte de solde (toutes les
// dates : le solde reste le solde), la saisie rapide d'un mouvement d'espèces,
// et les mouvements de l'exercice au tableau partagé, entrée et sortie en deux
// colonnes avec leurs totaux. Une cellule se corrige sur place, la ligne
// s'ouvre dans le tiroir (`?mouvement=`) pour être modifiée ou supprimée.
//
// Le verrou d'exercice vient du serveur : une ligne d'un exercice clôturé ne
// propose plus que son libellé, et une saisie datée dans un exercice clôturé
// est signalée avant l'envoi (le serveur la refuserait de toute façon).

const lien = `font-bold text-[var(--color-pole-heroes)] underline ${focus}`;
const champ = `min-h-11 w-full rounded-xl border border-encre/10 bg-white px-3 text-[15px] text-encre disabled:bg-loam-50 disabled:text-loam-600 ${focus}`;
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

const versDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const jour = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", {
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    timeZone: "UTC",
  }).format(versDate(iso));
const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const mouvements = (n: number) => (n === 1 ? "1 mouvement" : `${n.toLocaleString("fr-BE")} mouvements`);

// L'exercice clôturé qui couvre une date, s'il y en a un.
const clotureDe = (clotures: Cloture[], date: string) => clotures.find((c) => c.du <= date && date <= c.au) ?? null;
const messageCloture = (c: Cloture) => `L'exercice ${c.libelle} est clôturé : aucun mouvement ne s'y écrit plus. Passe la correction dans l'exercice ouvert.`;

const ORIGINES: Record<LigneMouvement["source_kind"], string> = {
  manual: "Saisie",
  bank: "Banque",
  cash: "Pièce en espèces",
};
const FIGES: Record<NonNullable<LigneMouvement["frozen"]>, string> = {
  cash_piece: "Ce mouvement suit sa pièce payée en espèces : sa date, son sens et son montant changent avec elle.",
  bank: "Ce mouvement vient d'un extrait bancaire : sa date, son sens et son montant sont ceux de la banque.",
  reconciled: "Ce mouvement est rapproché : défais le rapprochement avant de changer sa date ou son montant.",
};

function avec(params: URLSearchParams, changements: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [cle, valeur] of Object.entries(changements)) {
    if (valeur === null || valeur === "") p.delete(cle);
    else p.set(cle, valeur);
  }
  const q = p.toString();
  return `/administratif/caisse${q ? `?${q}` : ""}`;
}

const refus = (e: unknown, defaut: string) => {
  const r = refusDe(e);
  if (r.code === "movement_frozen") return "Ce mouvement garde sa date, son sens et son montant (banque, pièce en espèces ou rapprochement).";
  return messageRefus(r, defaut);
};

export function Caisse() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const client = useQueryClient();
  const lentille = useLentilleAdministratif();
  const requete = useCaisse(params, lentille === true);
  const courant = Number(params.get("mouvement")) || null;
  const [annonce, setAnnonce] = useState("");
  const [edition, setEdition] = useState<{ id: number; champ: string } | null>(null);
  // Après une suppression, le focus va à la rangée voisine (sinon au titre).
  const retourApres = useRef<number | null | undefined>(undefined);

  const relire = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "caisse"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);

  const cellule: Cellules = {
    edition,
    ouvrir: (id, c) => setEdition({ id, champ: c }),
    fermer: () => setEdition(null),
    enregistrer: async (m, c, colonne, valeur) => {
      setAnnonce("");
      await champMouvement(m.id, c, String(valeur));
      await relire();
      setAnnonce(`Modification enregistrée (${colonne.toLowerCase()}) pour le mouvement du ${jour(m.date)}.`);
    },
  };

  const poserColonnes = (c: Colonnes) =>
    client.setQueriesData<DonneesCaisse>({ queryKey: ["administratif", "caisse"] }, (d) => (d ? { ...d, colonnes: c } : d));

  return (
    <CadreAdministratif
      titre="Caisse"
      ecran="caisse"
      structureRequise
      lentille={lentille}
      requete={requete}
      sousTitre={(c) => [c.caisse.nom, c.contexte.exercice ? `Exercice ${c.contexte.exercice}` : "Tous les exercices"].join(" · ")}
      actions={(c) => (
        <Lien url={c.grand_livre_url} className={`${bouton} border border-encre/10 bg-white text-encre`}>
          Voir dans le grand livre
        </Lien>
      )}
    >
      {(c) => (
        <div className="flex min-w-0 flex-col gap-6" aria-busy={requete.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {requete.isPlaceholderData ? "Mise à jour de la caisse…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {annonce}
          </p>
          <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_18rem]">
            <Saisie
              caisse={c}
              onEnregistre={async (texte) => {
                await relire();
                setAnnonce(texte);
              }}
            />
            <Solde caisse={c} />
          </div>

          <section aria-labelledby="titre-mouvements" className="flex min-w-0 flex-col gap-3">
            <h2 id="titre-mouvements" className="m-0 text-xl font-black text-encre">
              Mouvements <span className="text-base font-bold text-texte-discret">{c.totaux.nombre.toLocaleString("fr-BE")}</span>
            </h2>
            {c.lignes.length === 0 ? (
              <div className={`${carte} p-6`} data-testid="liste-vide">
                <h3 className="m-0 text-lg font-black text-encre">Aucun mouvement de caisse</h3>
                <p className="mb-0 mt-2 text-encre-douce">
                  {c.periode ? "Aucun mouvement sur l'exercice. " : ""}
                  Enregistre ici les entrées et sorties d'espèces du hub.
                </p>
              </div>
            ) : (
              <>
                {c.tronque && (
                  <p className="m-0 rounded-xl bg-tuile-ble/50 px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {c.plafond.toLocaleString("fr-BE")} mouvements les plus récents sont affichés, sur {c.totaux.nombre.toLocaleString("fr-BE")}. Les totaux
                    portent sur tout l'exercice.
                  </p>
                )}
                <Tableau<LigneMouvement>
                  legende={`Mouvements de ${c.caisse.nom}`}
                  colonnes={c.colonnes}
                  definitions={definitions(c, params, cellule)}
                  lignes={c.lignes}
                  cle={(m) => m.id}
                  courante={courant}
                  piedLibelle={`Total · ${mouvements(c.totaux.nombre)}`}
                  onColonnes={poserColonnes}
                  onOuvrir={(m) => naviguer(avec(params, { mouvement: String(m.id) }))}
                />
              </>
            )}
          </section>

          {courant !== null && (
            <TiroirMouvement
              caisse={c}
              mouvement={c.lignes.find((m) => m.id === courant) ?? null}
              onFermer={() => naviguer(avec(params, { mouvement: null }), { replace: true })}
              onModifie={async (texte) => {
                await relire();
                setAnnonce(texte);
              }}
              onSupprime={(m) => {
                retourApres.current = voisine(c.lignes, m.id);
                client.setQueriesData<DonneesCaisse>({ queryKey: ["administratif", "caisse"] }, (x) =>
                  x ? { ...x, lignes: x.lignes.filter((r) => r.id !== m.id) } : x,
                );
                void relire();
                setAnnonce(`Mouvement du ${jour(m.date)} supprimé.`);
                naviguer(avec(params, { mouvement: null }), { replace: true });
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

// La rangée voisine (la suivante, sinon la précédente) d'un mouvement qui quitte la liste.
function voisine(lignes: LigneMouvement[], id: number): number | null {
  const i = lignes.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (lignes[i + 1] ?? lignes[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
function lienDeRangee(id: number | null): HTMLElement | null {
  const l = id === null ? null : document.querySelector<HTMLElement>(`tr[data-cle="${id}"] [data-ouvre-tiroir]`);
  return l ?? document.querySelector<HTMLElement>("main h1");
}

// Une alerte de refus prend le focus, après le rendu qui la montre, à chaque refus.
function useAlerte() {
  const ref = useRef<HTMLParagraphElement>(null);
  const [n, setN] = useState(0);
  useEffect(() => {
    if (n) ref.current?.focus();
  }, [n]);
  return [ref, () => setN((x) => x + 1)] as const;
}

// Un refus de formulaire. Le champ fautif reçoit le focus APRÈS le rendu qui
// lui donne aria-invalid et aria-describedby (un effet, pas le même tic), pour
// que le lecteur d'écran le lise avec son erreur ; et le message est dit par
// une région toujours présente, même quand le focus ne bouge pas (Entrée
// dans « Montant » avec « 12,345 »). Une espace insécable alterne pour qu'un
// même message se redise au refus suivant.
function useRefus() {
  const [etat, setEtat] = useState<{ el: RefObject<HTMLElement | null> | null; message: string; n: number }>({ el: null, message: "", n: 0 });
  useEffect(() => {
    if (etat.el) etat.el.current?.focus();
  }, [etat]);
  const cibler = useCallback((el: RefObject<HTMLElement | null> | null, message: string) => setEtat((e) => ({ el, message, n: e.n + 1 })), []);
  const effacer = useCallback(() => setEtat((e) => (e.message || e.el ? { el: null, message: "", n: e.n } : e)), []);
  const annonce = (
    <p aria-live="assertive" className="sr-only" data-testid="annonce-refus">
      {etat.message ? `${etat.message}${etat.n % 2 ? "\u00a0" : ""}` : ""}
    </p>
  );
  return { annonce, cibler, effacer };
}

// ── La carte de solde ───────────────────────────────────────────────────────

function Solde({ caisse }: { caisse: DonneesCaisse }) {
  const s = caisse.solde;
  return (
    <section aria-labelledby="titre-solde" className={`${carte} flex flex-col gap-1 p-5`} data-testid="solde">
      <h2 id="titre-solde" className="m-0 text-sm font-bold text-texte-discret">
        {caisse.caisse.nom}
      </h2>
      <p className={`m-0 text-4xl font-black tabular-nums ${s.negatif ? "text-ton-erreur" : "text-encre"}`}>{euros(s.cents)}</p>
      <p className="m-0 text-sm text-texte-discret">Solde en caisse, toutes dates</p>
      {s.negatif && (
        <p className="m-0 mt-2 rounded-lg bg-tuile-rose px-3 py-2 text-xs font-bold text-ton-erreur">
          Le solde de la caisse est négatif : un mouvement a-t-il été oublié ?
        </p>
      )}
      <dl className="m-0 mt-3 flex flex-col gap-1.5 border-t border-encre/7 pt-3 text-sm">
        <div className="flex items-center justify-between gap-3">
          <dt className="text-texte-discret">Total des entrées</dt>
          <dd className="m-0 font-bold tabular-nums text-success-700">{euros(s.entrees)}</dd>
        </div>
        <div className="flex items-center justify-between gap-3">
          <dt className="text-texte-discret">Total des sorties</dt>
          <dd className="m-0 font-bold tabular-nums text-ton-erreur">{euros(s.sorties)}</dd>
        </div>
      </dl>
    </section>
  );
}

// ── La saisie rapide ────────────────────────────────────────────────────────

type Erreurs = Partial<Record<"amount_euros" | "date" | "general", string>>;

function Saisie({ caisse, onEnregistre }: { caisse: DonneesCaisse; onEnregistre: (annonce: string) => Promise<void> }) {
  const id = useId();
  const vide = {
    direction: "out" as "in" | "out",
    amount_euros: "",
    date: aujourdhui(),
    counterpart: "",
    memo: "",
    category: "",
  };
  const [v, setV] = useState(vide);
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [envoi, setEnvoi] = useState(false);
  const [alerte, signaler] = useAlerte();
  const { annonce, cibler, effacer } = useRefus();
  const montant = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    const e2: Erreurs = {};
    const cents = lireMontant(v.amount_euros);
    if (cents === null || cents <= 0) e2.amount_euros = "Indique un montant en euros, deux décimales au plus, par exemple 12,50.";
    if (!v.date) e2.date = "Indique la date du mouvement.";
    else {
      const c = clotureDe(caisse.clotures, v.date);
      if (c) e2.date = messageCloture(c);
    }
    setErreurs(e2);
    if (e2.amount_euros) return cibler(montant, e2.amount_euros);
    if (e2.date) return cibler(date, e2.date);
    effacer();
    setEnvoi(true);
    try {
      await creerMouvement(caisse.caisse.id, v);
      setV({ ...vide, direction: v.direction, date: v.date });
      await onEnregistre(`Mouvement enregistré : ${v.direction === "in" ? "entrée" : "sortie"} de ${euros(cents!)} le ${jour(v.date)}.`);
      cibler(montant, "");
    } catch (err) {
      const r = refusDe(err);
      const message = refus(err, "Le mouvement n'a pas pu être enregistré. Réessaie.");
      if (r.champs?.amount_euros || r.champs?.amount_cents) {
        setErreurs({ amount_euros: message });
        cibler(montant, message);
      } else if (r.code === "fiscal_year_closed" || r.champs?.date) {
        setErreurs({ date: message });
        cibler(date, message);
      } else {
        setErreurs({ general: message });
        effacer();
        signaler();
      }
    } finally {
      setEnvoi(false);
    }
  };

  const aide = (cle: "amount_euros" | "date") =>
    erreurs[cle] ? (
      <span id={`${id}-${cle}`} className="font-normal text-ton-erreur">
        {erreurs[cle]}
      </span>
    ) : null;

  return (
    <form onSubmit={envoyer} aria-labelledby={`${id}-titre`} noValidate className={`${carte} flex flex-col gap-3 p-5`} data-testid="saisie">
      {annonce}
      <h2 id={`${id}-titre`} className="m-0 text-base font-black text-encre">
        Enregistrer un mouvement
      </h2>
      <div className="grid gap-3 sm:grid-cols-[9rem_9rem_11rem]">
        <label className={etiquette}>
          Sens
          <select value={v.direction} onChange={(e) => setV({ ...v, direction: e.target.value as "in" | "out" })} className={champ}>
            <option value="out">Sortie</option>
            <option value="in">Entrée</option>
          </select>
        </label>
        <label className={etiquette}>
          Montant (€)
          <input
            ref={montant}
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.amount_euros}
            onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
            aria-invalid={!!erreurs.amount_euros || undefined}
            aria-describedby={erreurs.amount_euros ? `${id}-amount_euros` : undefined}
            className={`${champ} tabular-nums`}
          />
        </label>
        <label className={etiquette}>
          Date
          <input
            ref={date}
            type="date"
            value={v.date}
            onChange={(e) => setV({ ...v, date: e.target.value })}
            aria-invalid={!!erreurs.date || undefined}
            aria-describedby={erreurs.date ? `${id}-date` : undefined}
            className={champ}
          />
        </label>
      </div>
      {aide("amount_euros")}
      {aide("date")}
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_10rem]">
        <label className={etiquette}>
          Tiers
          <input value={v.counterpart} onChange={(e) => setV({ ...v, counterpart: e.target.value })} placeholder="Fournisseur, client…" className={champ} />
        </label>
        <label className={etiquette}>
          Libellé
          <input value={v.memo} onChange={(e) => setV({ ...v, memo: e.target.value })} placeholder="Communication, note" className={champ} />
        </label>
        <label className={etiquette}>
          Catégorie
          <input value={v.category} onChange={(e) => setV({ ...v, category: e.target.value })} list={`${id}-categories`} className={champ} />
        </label>
      </div>
      <datalist id={`${id}-categories`}>
        {caisse.categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      {erreurs.general && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreurs.general}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Enregistrement…" : "Ajouter le mouvement"}
        </button>
      </div>
    </form>
  );
}

// ── Le tableau ──────────────────────────────────────────────────────────────

type Cellules = {
  edition: { id: number; champ: string } | null;
  ouvrir: (id: number, champ: string) => void;
  fermer: () => void;
  enregistrer: (m: LigneMouvement, champ: string, colonne: string, valeur: Valeur) => Promise<unknown>;
};

function Rapprochement({ m }: { m: LigneMouvement }) {
  if (m.source_kind === "cash") return <span className="rounded-full bg-tuile-ble/50 px-2 py-0.5 text-xs font-bold text-ton-attention">Pièce en espèces</span>;
  const doc = m.reconciled_document;
  if (doc) {
    const complet = doc.name || "Pièce";
    // Coupé comme la v1 (22 signes) : les colonnes Entrée et Sortie restent à l'écran.
    const nom = complet.length > 22 ? `${complet.slice(0, 21)}…` : complet;
    // Une dépense s'ouvre dans le tiroir des Dépenses v2 ; les autres pièces, à l'écran v1.
    if (doc.type === "Expense")
      return (
        <Link to={`/administratif/depenses?piece=${doc.id}`} className={`inline-flex min-h-11 items-center text-xs ${lien}`}>
          <span>
            Rapproché · <span aria-hidden="true">{nom}</span>
            <span className="sr-only">{complet}</span>
          </span>
        </Link>
      );
    return doc.url ? (
      <Lien url={doc.url} className={`inline-flex min-h-11 items-center text-xs ${lien}`}>
        <span>
          Rapproché · <span aria-hidden="true">{nom}</span>
          <span className="sr-only">{complet}</span>
        </span>
      </Lien>
    ) : (
      <span className="text-xs text-encre-douce">
        <span>
          Rapproché · <span aria-hidden="true">{nom}</span>
          <span className="sr-only">{complet}</span>
        </span>
      </span>
    );
  }
  if (m.status === "ignored") return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-texte-discret">Écarté</span>;
  return null;
}

function definitions(c: DonneesCaisse, params: URLSearchParams, cellule: Cellules): Record<string, DefinitionColonne<LigneMouvement>> {
  // Une cellule se corrige sur place quand le serveur le permet (`edit_fields`) ;
  // sinon elle s'affiche, et le tiroir dit pourquoi.
  const editable =
    (cle: string, affichage: (m: LigneMouvement) => ReactNode, valeur: (m: LigneMouvement) => string, editeur: Editeur, declencheur?: "cellule" | "crayon") =>
    (m: LigneMouvement) => {
      if (!m.edit_fields.includes(cle)) return affichage(m);
      const colonne = c.colonnes.libelles[cle] ?? cle;
      return (
        <CelluleEditable
          colonne={colonne}
          affichage={affichage(m)}
          valeur={valeur(m)}
          editeur={editeur}
          declencheur={declencheur}
          ouvert={cellule.edition?.id === m.id && cellule.edition.champ === cle}
          onOuvrir={() => cellule.ouvrir(m.id, cle)}
          onFermer={cellule.fermer}
          onEnregistrer={(v) => cellule.enregistrer(m, cle, colonne, v)}
        />
      );
    };
  const montant = (sens: "in" | "out") => (m: LigneMouvement) =>
    m.direction === sens ? (
      <span className={`font-bold ${sens === "in" ? "text-success-700" : "text-ton-erreur"}`}>{euros(Math.abs(m.amount_cents))}</span>
    ) : null;
  return {
    date: {
      rendu: editable(
        "date",
        (m) => jour(m.date),
        (m) => m.date,
        { type: "date" },
      ),
    },
    counterpart: {
      rendu: editable(
        "counterpart",
        (m) => (
          <Link
            to={avec(params, { mouvement: String(m.id) })}
            data-ouvre-tiroir=""
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-loam-300 underline-offset-2 hover:decoration-[var(--color-pole-heroes)] ${focus}`}
          >
            {m.counterpart || m.memo || "Sans tiers"}
          </Link>
        ),
        (m) => m.counterpart ?? "",
        { type: "texte" },
        "crayon",
      ),
    },
    memo: {
      rendu: editable(
        "memo",
        (m) => m.memo,
        (m) => m.memo ?? "",
        { type: "texte" },
      ),
    },
    category: {
      rendu: editable(
        "category",
        (m) => m.category,
        (m) => m.category ?? "",
        { type: "texte", suggestions: c.categories },
      ),
    },
    reconciliation: { rendu: (m) => <Rapprochement m={m} /> },
    source: { rendu: (m) => ORIGINES[m.source_kind] },
    credit: {
      droite: true,
      rendu: editable("credit", montant("in"), (m) => (m.direction === "in" ? versSaisie(m.amount_cents) : ""), { type: "montant" }),
      total: euros(c.totaux.entrees),
    },
    debit: {
      droite: true,
      rendu: editable("debit", montant("out"), (m) => (m.direction === "out" ? versSaisie(m.amount_cents) : ""), { type: "montant" }),
      total: euros(c.totaux.sorties),
    },
  };
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

function Fermer({ onFermer }: { onFermer: () => void }) {
  return (
    <button
      type="button"
      onClick={onFermer}
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-loam-900/5 ${focus}`}
    >
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Geste = null | "modifier" | "supprimer";

function TiroirMouvement({
  caisse,
  mouvement: m,
  onFermer,
  onModifie,
  onSupprime,
  retour,
}: {
  caisse: DonneesCaisse;
  mouvement: LigneMouvement | null;
  onFermer: () => void;
  onModifie: (annonce: string) => Promise<void>;
  onSupprime: (m: LigneMouvement) => void;
  retour: () => HTMLElement | null;
}) {
  const titreId = useId();
  const [geste, setGeste] = useState<Geste>(null);
  const [annonce, setAnnonce] = useState("");
  const titre = useRef<HTMLHeadingElement>(null);
  const dt = "text-xs text-texte-discret";
  // Les boutons des gestes : quand un formulaire se ferme, le focus va, après
  // le rendu, à son bouton (Annuler) ou au titre (enregistré). Jamais à la page.
  const boutons = useRef<Partial<Record<"modifier" | "supprimer", HTMLButtonElement | null>>>({});
  const [rendreA, setRendreA] = useState<"modifier" | "supprimer" | "titre" | null>(null);
  useEffect(() => {
    if (geste !== null || rendreA === null) return;
    const b = rendreA === "titre" ? null : boutons.current[rendreA];
    (b?.isConnected ? b : titre.current)?.focus();
    setRendreA(null);
  }, [geste, rendreA, m]);
  const refermer = (cible: "modifier" | "supprimer" | "titre") => {
    setGeste(null);
    setRendreA(cible);
  };

  if (!m)
    return (
      <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Mouvement
          </h2>
          <p className="m-0 text-encre-douce">Ce mouvement n'est pas dans l'exercice affiché, ou n'existe plus.</p>
        </div>
      </Tiroir>
    );

  const peutModifier = m.edit_fields.length > 0;
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      <article className="flex flex-col" data-testid="fiche-mouvement">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
            <span className={`rounded-full px-2 py-0.5 font-bold ${m.direction === "in" ? "bg-success-50 text-success-700" : "bg-tuile-rose text-ton-erreur"}`}>
              {m.direction === "in" ? "Entrée" : "Sortie"}
            </span>
            <span>{jour(m.date)}</span>
            <span className="ml-auto">
              <Fermer onFermer={onFermer} />
            </span>
          </div>
          <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
            {m.counterpart || m.memo || "Mouvement de caisse"}
          </h2>
          <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(Math.abs(m.amount_cents))}</p>
          <div className="mt-3 flex flex-wrap gap-2">
            {peutModifier && (
              <button
                ref={(b) => {
                  boutons.current.modifier = b;
                }}
                type="button"
                aria-expanded={geste === "modifier"}
                onClick={() => (geste === "modifier" ? refermer("modifier") : setGeste("modifier"))}
                className={`${bouton} border border-encre/10 bg-white text-encre`}
              >
                Modifier
              </button>
            )}
            {m.deletable && (
              <button
                ref={(b) => {
                  boutons.current.supprimer = b;
                }}
                type="button"
                aria-expanded={geste === "supprimer"}
                onClick={() => (geste === "supprimer" ? refermer("supprimer") : setGeste("supprimer"))}
                className={`${bouton} border border-danger-200 bg-white text-ton-erreur`}
              >
                Supprimer
              </button>
            )}
          </div>
          <p role="status" className="m-0 mt-2 text-sm text-success-700 empty:hidden">
            {annonce}
          </p>
        </header>

        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          {geste === "modifier" && (
            <FormModification
              caisse={caisse}
              m={m}
              onAnnuler={() => refermer("modifier")}
              onEnregistre={async () => {
                await onModifie(`Mouvement du ${jour(m.date)} modifié.`);
                setAnnonce("Modifications enregistrées.");
                refermer("titre");
              }}
            />
          )}
          {geste === "supprimer" && <FormSuppression m={m} onAnnuler={() => refermer("supprimer")} onSupprime={() => onSupprime(m)} />}

          <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2">
            <div>
              <dt className={dt}>Libellé</dt>
              <dd className="m-0 text-encre">{m.memo || "Aucun"}</dd>
            </div>
            <div>
              <dt className={dt}>Catégorie</dt>
              <dd className="m-0 text-encre">{m.category || "Aucune"}</dd>
            </div>
            <div>
              <dt className={dt}>Origine</dt>
              <dd className="m-0 text-encre">{ORIGINES[m.source_kind]}</dd>
            </div>
            {(m.reconciled_document || m.source_kind === "cash" || m.status === "ignored") && (
              <div>
                <dt className={dt}>Rapprochement</dt>
                <dd className="m-0">
                  <Rapprochement m={m} />
                </dd>
              </div>
            )}
          </dl>
          {m.fiscal_locked && (
            <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">
              Ce mouvement est dans un exercice clôturé : seul son libellé se modifie encore, et il ne se supprime plus.
            </p>
          )}
          {!m.fiscal_locked && m.frozen && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">{FIGES[m.frozen]}</p>}
        </div>
      </article>
    </Tiroir>
  );
}

function Formulaire({ titre, onSubmit, children }: { titre: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ modifiable.
  useEffect(() => ref.current?.querySelector<HTMLElement>("input:not([disabled]), select:not([disabled]), textarea")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={titre} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{titre}</h3>
      {children}
    </form>
  );
}

function Boutons({ envoi, libelle, onAnnuler }: { envoi: boolean; libelle: string; onAnnuler: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
        {envoi ? "Enregistrement…" : libelle}
      </button>
      <button type="button" onClick={onAnnuler} className={`${bouton} border border-encre/10 bg-white text-encre`}>
        Annuler
      </button>
    </div>
  );
}

// La modification, comme le formulaire v1 (`transactions/_form`) : seuls les
// champs que le serveur laisse bouger sont ouverts (`edit_fields`), et seuls
// ceux qui ont changé partent.
function FormModification({
  caisse,
  m,
  onAnnuler,
  onEnregistre,
}: {
  caisse: DonneesCaisse;
  m: LigneMouvement;
  onAnnuler: () => void;
  onEnregistre: () => Promise<void>;
}) {
  const id = useId();
  const ouvert = (cle: string) => m.edit_fields.includes(cle);
  const montantOuvert = ouvert("credit") && ouvert("debit");
  const initial = {
    direction: m.direction,
    amount_euros: versSaisie(m.amount_cents),
    date: m.date.slice(0, 10),
    counterpart: m.counterpart ?? "",
    memo: m.memo ?? "",
    category: m.category ?? "",
  };
  const [v, setV] = useState(initial);
  const [erreurs, setErreurs] = useState<Erreurs>({});
  const [envoi, setEnvoi] = useState(false);
  const [alerte, signaler] = useAlerte();
  const { annonce, cibler, effacer } = useRefus();
  const montant = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);

  const envoyer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    const e2: Erreurs = {};
    if (montantOuvert) {
      const cents = lireMontant(v.amount_euros);
      if (cents === null || cents <= 0) e2.amount_euros = "Indique un montant en euros, deux décimales au plus, par exemple 12,50.";
    }
    if (ouvert("date") && v.date !== initial.date) {
      const c = v.date ? clotureDe(caisse.clotures, v.date) : null;
      if (!v.date) e2.date = "Indique la date du mouvement.";
      else if (c) e2.date = messageCloture(c);
    }
    setErreurs(e2);
    if (e2.amount_euros) return cibler(montant, e2.amount_euros);
    if (e2.date) return cibler(date, e2.date);
    effacer();
    const champs: SaisieMouvement = {};
    if (montantOuvert && v.direction !== initial.direction) champs.direction = v.direction;
    if (montantOuvert && v.amount_euros !== initial.amount_euros) {
      champs.amount_euros = v.amount_euros;
      champs.direction = v.direction;
    }
    if (ouvert("date") && v.date !== initial.date) champs.date = v.date;
    for (const cle of ["counterpart", "memo", "category"] as const) if (ouvert(cle) && v[cle] !== initial[cle]) champs[cle] = v[cle];
    if (Object.keys(champs).length === 0) return onAnnuler();
    setEnvoi(true);
    try {
      await modifierMouvement(m.id, champs);
      await onEnregistre();
    } catch (err) {
      const r = refusDe(err);
      const message = refus(err, "La modification n'a pas pu être enregistrée. Réessaie.");
      if (r.champs?.amount_euros || r.champs?.amount_cents) {
        setErreurs({ amount_euros: message });
        cibler(montant, message);
      } else if (r.code === "fiscal_year_closed" || r.champs?.date) {
        setErreurs({ date: message });
        cibler(date, message);
      } else {
        setErreurs({ general: message });
        effacer();
        signaler();
      }
      setEnvoi(false);
    }
  };

  return (
    <Formulaire titre="Modifier le mouvement" onSubmit={envoyer}>
      {annonce}
      <div className="grid gap-3 sm:grid-cols-3">
        <label className={etiquette}>
          Sens
          <select value={v.direction} disabled={!montantOuvert} onChange={(e) => setV({ ...v, direction: e.target.value as "in" | "out" })} className={champ}>
            <option value="out">Sortie</option>
            <option value="in">Entrée</option>
          </select>
        </label>
        <label className={etiquette}>
          Montant (€)
          <input
            ref={montant}
            inputMode="decimal"
            autoComplete="off"
            disabled={!montantOuvert}
            value={v.amount_euros}
            onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
            aria-invalid={!!erreurs.amount_euros || undefined}
            aria-describedby={erreurs.amount_euros ? `${id}-amount_euros` : undefined}
            className={`${champ} tabular-nums`}
          />
        </label>
        <label className={etiquette}>
          Date
          <input
            ref={date}
            type="date"
            disabled={!ouvert("date")}
            value={v.date}
            onChange={(e) => setV({ ...v, date: e.target.value })}
            aria-invalid={!!erreurs.date || undefined}
            aria-describedby={erreurs.date ? `${id}-date` : undefined}
            className={champ}
          />
        </label>
      </div>
      {erreurs.amount_euros && (
        <span id={`${id}-amount_euros`} className="text-xs text-ton-erreur">
          {erreurs.amount_euros}
        </span>
      )}
      {erreurs.date && (
        <span id={`${id}-date`} className="text-xs text-ton-erreur">
          {erreurs.date}
        </span>
      )}
      <label className={etiquette}>
        Tiers
        <input value={v.counterpart} disabled={!ouvert("counterpart")} onChange={(e) => setV({ ...v, counterpart: e.target.value })} className={champ} />
      </label>
      <label className={etiquette}>
        Libellé
        <input value={v.memo} disabled={!ouvert("memo")} onChange={(e) => setV({ ...v, memo: e.target.value })} className={champ} />
      </label>
      <label className={etiquette}>
        Catégorie
        <input
          value={v.category}
          disabled={!ouvert("category")}
          onChange={(e) => setV({ ...v, category: e.target.value })}
          list={`${id}-categories`}
          className={champ}
        />
      </label>
      <datalist id={`${id}-categories`}>
        {caisse.categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      {erreurs.general && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreurs.general}
        </p>
      )}
      <Boutons envoi={envoi} libelle="Enregistrer" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}

// La suppression, comme la v1 : un mouvement saisi à la main se supprime avec
// un motif, gardé au journal des pièces ; rapproché, né d'une pièce ou dans
// un exercice clôturé, il ne se supprime pas (le bouton n'est pas offert).
const MOTIF_MANQUANT = "Indique le motif de la suppression : le journal des pièces le garde avec le mouvement.";

function FormSuppression({ m, onAnnuler, onSupprime }: { m: LigneMouvement; onAnnuler: () => void; onSupprime: () => void }) {
  const id = useId();
  const [motif, setMotif] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [manque, setManque] = useState(false);
  const [envoi, setEnvoi] = useState(false);
  const [alerte, signaler] = useAlerte();
  const { annonce, cibler, effacer } = useRefus();
  const champMotif = useRef<HTMLTextAreaElement>(null);
  return (
    <Formulaire
      titre="Supprimer le mouvement"
      onSubmit={(e) => {
        e.preventDefault();
        if (envoi) return;
        if (!motif.trim()) {
          setManque(true);
          cibler(champMotif, MOTIF_MANQUANT);
          return;
        }
        effacer();
        setEnvoi(true);
        setErreur(null);
        supprimerMouvement(m.id, motif.trim()).then(onSupprime, (err) => {
          setErreur(refus(err, "Le mouvement n'a pas pu être supprimé. Réessaie."));
          signaler();
          setEnvoi(false);
        });
      }}
    >
      {annonce}
      <p className="m-0 text-sm text-encre-douce">Le mouvement quitte la caisse mais reste au journal des pièces, avec le motif donné ici.</p>
      <label className={etiquette}>
        Motif de la suppression
        <textarea
          ref={champMotif}
          value={motif}
          onChange={(e) => setMotif(e.target.value)}
          rows={2}
          required
          aria-invalid={manque || undefined}
          aria-describedby={manque ? `${id}-motif` : undefined}
          className={`${champ} py-2`}
        />
        {manque && (
          <span id={`${id}-motif`} className="font-normal text-ton-erreur">
            {MOTIF_MANQUANT}
          </span>
        )}
      </label>
      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      <Boutons envoi={envoi} libelle="Supprimer définitivement" onAnnuler={onAnnuler} />
    </Formulaire>
  );
}
