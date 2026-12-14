import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link } from "react-router";
import { chercherContacts, euros, messageRefus, refusDe, type GroupeOptions, type Refus } from "../../api/administratif";
import {
  centsSaisis,
  enregistrerVente,
  quantiteSaisie,
  useFormulaireVente,
  type FicheVente,
  type FormulaireVente as DonneesFormulaire,
  type LigneSaisieVente,
} from "../../api/administratifComptoir";
import { focus } from "../academy/CadreAcademy";
import { ChoixCherche } from "./ChoixCherche";
import { Choix, apresRetrait, champ, etiquette, secondaire } from "./FormulaireDepense";

// La saisie d'une vente (v1 `administratio/sales/new`) et sa correction (v1
// `edit`), dans le tiroir. Saisie : les produits actifs et leurs quantités,
// le reste (nom, prix TTC, taux) figé depuis le produit. Correction : les
// lignes (libellé, prix TTC, quantité, taux), ajoutées depuis un produit ou
// libres, ou retirées. Puis la date, le paiement, l'acheteur. Les montants et
// les quantités se tapent en texte et se lisent strictement ; le total suit
// la frappe. Rien ne part avant « Valider la vente » ou « Enregistrer ».

type Acheteur = { mode: "comptoir" | "contact"; contact_id: string; contact: string | null; customer_label: string };

export function FormulaireVente({
  fiche,
  titreId,
  entete,
  onEnregistree,
  onAnnuler,
}: {
  // null : une nouvelle vente.
  fiche: FicheVente | null;
  titreId: string;
  entete: ReactNode;
  onEnregistree: (fiche: FicheVente, creee: boolean) => void;
  onAnnuler: () => void;
}) {
  const requete = useFormulaireVente(true);
  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {fiche ? "Modifier la vente" : "Nouvelle vente"}
        </h2>
        {entete}
      </header>
      {requete.data ? (
        fiche ? (
          <Correction fiche={fiche} donnees={requete.data} onEnregistree={onEnregistree} onAnnuler={onAnnuler} />
        ) : requete.data.produits.length === 0 ? (
          <div className="flex flex-col gap-3 px-6 py-5" data-testid="aucun-produit">
            <h3 className="m-0 text-base font-black text-encre">Aucun produit actif</h3>
            <p className="m-0 text-encre-douce">Crée d'abord un produit pour pouvoir saisir une vente.</p>
            <Link to="/administratif/produits?piece=nouveau" className={`${secondaire} self-start`}>
              Nouveau produit
            </Link>
          </div>
        ) : (
          <Saisie donnees={requete.data} onEnregistree={onEnregistree} onAnnuler={onAnnuler} />
        )
      ) : requete.isError ? (
        <p role="alert" className="m-0 px-6 py-5">
          {messageRefus(refusDe(requete.error), "Impossible de charger le formulaire.")}
        </p>
      ) : (
        <p role="status" className="m-0 px-6 py-5 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

// L'état commun : l'envoi, le refus (qui prend le focus), le marquage des champs fautifs.
function useEnvoi() {
  const uid = useId();
  const client = useQueryClient();
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const alerte = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);
  const invalide = (...cles: string[]) => cles.some((c) => (refus?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...cles: string[]) => (invalide(...cles) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});
  const envoyer = (id: number | null, corps: Record<string, unknown>, ok: (f: FicheVente) => void) => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    enregistrerVente(id, corps).then(
      (f) => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        ok(f);
      },
      (err) => {
        setEnvoi(false);
        setRefus(refusDe(err));
      },
    );
  };
  const bandeau = refus && (
    <div id={`${uid}-refus`} ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
      {messageRefus(refus)}
    </div>
  );
  return { uid, envoi, setRefus, aria, envoyer, bandeau };
}

const corpsAcheteur = (a: Acheteur) =>
  a.mode === "contact" ? { acheteur: "contact", contact_id: a.contact_id, customer_label: "" } : { acheteur: "comptoir", contact_id: "", customer_label: a.customer_label };

// Le total TTC d'une ligne en cents, ou null si le prix ou la quantité est illisible.
const totalLigne = (prix: string, quantite: string) => {
  const c = centsSaisis(prix);
  const q = quantite.trim() === "" ? 0 : quantiteSaisie(quantite);
  return c === null || q === null ? null : c * q;
};

function Total({ cents, illisible }: { cents: number; illisible: boolean }) {
  return (
    <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-4 rounded-xl bg-fond-vide px-4 py-3" data-testid="total-saisie">
      <span className="text-sm font-bold text-encre-douce">Total TTC</span>
      <span className="text-xl font-black tabular-nums text-encre">{illisible ? "Un montant ou une quantité est illisible" : euros(cents)}</span>
    </p>
  );
}

// ── La saisie ────────────────────────────────────────────────────────────────

function Saisie({ donnees, onEnregistree, onAnnuler }: { donnees: DonneesFormulaire; onEnregistree: (f: FicheVente, creee: boolean) => void; onAnnuler: () => void }) {
  const e = useEnvoi();
  const [quantites, setQuantites] = useState<Record<number, string>>({});
  const [date, setDate] = useState(donnees.date);
  const [paiement, setPaiement] = useState(donnees.paiements[0]?.cle ?? "cash");
  const [acheteur, setAcheteur] = useState<Acheteur>({ mode: "comptoir", contact_id: "", contact: null, customer_label: "" });
  const [note, setNote] = useState("");
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => {
    premier.current?.focus();
  }, []);

  const lignes = donnees.produits.map((p) => ({ p, q: quantites[p.id] ?? "", total: totalLigne(p.prix, quantites[p.id] ?? "") }));
  const illisible = lignes.some((l) => l.total === null);
  const total = lignes.reduce((s, l) => s + (l.total ?? 0), 0);

  const valider = (ev: FormEvent) => {
    ev.preventDefault();
    const choisies = lignes.filter((l) => l.q.trim() !== "" && l.q.trim() !== "0");
    if (choisies.length === 0) {
      e.setRefus({ code: "invalid", messages: ["Sélectionne au moins un produit (quantité supérieure à zéro)."], champs: { quantity: ["vide"] } });
      return;
    }
    e.envoyer(
      null,
      { sold_at: date, payment_method: paiement, note, ...corpsAcheteur(acheteur), items_attributes: choisies.map((l) => ({ shop_product_id: String(l.p.id), quantity: l.q.trim() })) },
      (f) => onEnregistree(f, true),
    );
  };

  return (
    <form onSubmit={valider} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="saisie-vente">
      {e.bandeau}
      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Articles</legend>
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 rounded-xl border border-encre/7 p-0">
          {lignes.map(({ p, q, total: t }, i) => (
            <li key={p.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2" data-testid="produit-saisie">
              <span className="flex min-w-0 flex-[1_1_10rem] flex-col">
                <span className="break-words text-sm font-bold text-encre">{p.nom}</span>
                <span className="text-xs text-encre-douce">
                  {euros(p.prix_cents)} · TVA {p.taux_libelle}
                </span>
              </span>
              <label className="flex items-center gap-2 text-xs font-bold text-texte-discret">
                <span className="sr-only">Quantité de « {p.nom} »</span>
                <input
                  ref={i === 0 ? premier : undefined}
                  type="text"
                  inputMode="numeric"
                  autoComplete="off"
                  placeholder="0"
                  value={q}
                  onChange={(ev) => setQuantites((x) => ({ ...x, [p.id]: ev.target.value }))}
                  className={`${champ} w-20 text-right tabular-nums`}
                  {...(t === null ? { "aria-invalid": true as const } : e.aria("quantity"))}
                />
              </label>
              <span className="w-24 text-right text-sm font-bold tabular-nums text-encre">{t === null ? "Illisible" : t ? euros(t) : ""}</span>
            </li>
          ))}
        </ul>
      </fieldset>
      <Total cents={total} illisible={illisible} />
      <Infos date={date} setDate={setDate} paiement={paiement} setPaiement={setPaiement} paiements={donnees.paiements} acheteur={acheteur} setAcheteur={setAcheteur} aria={e.aria}>
        <label className={`${etiquette} sm:col-span-2`}>
          Note
          <textarea value={note} onChange={(ev) => setNote(ev.target.value)} rows={2} className={`${champ} py-2`} {...e.aria("note")} />
        </label>
      </Infos>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={e.envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {e.envoi ? "Enregistrement…" : "Valider la vente"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// ── La correction ────────────────────────────────────────────────────────────

function Correction({ fiche, donnees, onEnregistree, onAnnuler }: { fiche: FicheVente; donnees: DonneesFormulaire; onEnregistree: (f: FicheVente, creee: boolean) => void; onAnnuler: () => void }) {
  const e = useEnvoi();
  const f = fiche.formulaire;
  const [lignes, setLignes] = useState<(LigneSaisieVente & { cle: string })[]>(f.lignes.map((l) => ({ ...l, cle: `l${l.id}` })));
  const [date, setDate] = useState(f.sold_at ?? donnees.date);
  const [paiement, setPaiement] = useState(f.payment_method);
  const [note, setNote] = useState(f.note);
  const [acheteur, setAcheteur] = useState<Acheteur>({ mode: f.contact_id ? "contact" : "comptoir", contact_id: f.contact_id ?? "", contact: f.contact, customer_label: f.customer_label });
  // La ligne ajoutée prend le focus, une fois dessinée (son prix pour un
  // produit, son libellé pour une ligne libre).
  const [viser, setViser] = useState<{ cle: string; champ: "quantite" | "libelle" } | null>(null);
  const compteur = useRef(0);
  const premier = useRef<HTMLInputElement>(null);
  useEffect(() => {
    premier.current?.focus();
  }, []);
  useEffect(() => {
    if (!viser) return;
    document.querySelector<HTMLElement>(`[data-ligne="${viser.cle}"] [data-champ="${viser.champ}"]`)?.focus();
    setViser(null);
  }, [viser]);

  const visibles = lignes.filter((l) => !l._destroy);
  const totaux = visibles.map((l) => totalLigne(l.unit_price_euros, l.quantity));
  const illisible = totaux.some((t) => t === null);
  const total = totaux.reduce<number>((s, t) => s + (t ?? 0), 0);
  const changer = (cle: string, x: Partial<LigneSaisieVente>) => setLignes((ls) => ls.map((l) => (l.cle === cle ? { ...l, ...x } : l)));
  const ajouter = (l: LigneSaisieVente, champ: "quantite" | "libelle") => {
    const cle = `n${compteur.current++}`;
    setLignes((ls) => [...ls, { ...l, cle }]);
    setViser({ cle, champ });
  };
  // Les produits se cherchent dans le catalogue actif (déjà chargé).
  const chercherProduit = (q: string): Promise<GroupeOptions[]> => {
    const t = q.trim().toLocaleLowerCase("fr");
    const options = donnees.produits.filter((p) => !t || p.nom.toLocaleLowerCase("fr").includes(t)).map((p) => ({ cle: String(p.id), libelle: `${p.nom} · ${euros(p.prix_cents)}` }));
    return Promise.resolve([{ libelle: null, options }]);
  };

  const enregistrer = (ev: FormEvent) => {
    ev.preventDefault();
    const items = lignes
      .filter((l) => l.id || !l._destroy)
      .map(({ id, shop_product_id, product_name, unit_price_euros, quantity, vat_rate, _destroy }) => ({
        id: id ?? undefined,
        shop_product_id: shop_product_id ?? "",
        product_name,
        unit_price_euros,
        quantity,
        vat_rate,
        _destroy: _destroy || undefined,
      }));
    e.envoyer(fiche.id, { sold_at: date, payment_method: paiement, note, ...corpsAcheteur(acheteur), items_attributes: items }, (x) => onEnregistree(x, false));
  };

  return (
    <form onSubmit={enregistrer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="correction-vente">
      {fiche.rapprochee && (
        <p className="m-0 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-prune">
          Une recette de cette vente est rapprochée d'un mouvement : son montant, sa TVA et son moyen de paiement restent tels quels. La date, l'acheteur et la note se modifient librement.
        </p>
      )}
      {e.bandeau}
      <fieldset className="m-0 flex flex-col gap-2 border-0 p-0">
        <legend className="mb-2 p-0 text-sm font-black text-encre">Articles</legend>
        {visibles.length === 0 && <p className="m-0 text-sm text-encre-douce">Aucun article. Ajoute un produit ou une ligne libre.</p>}
        {lignes.map((l, i) => {
          if (l._destroy) return null;
          const n = visibles.indexOf(l) + 1;
          const t = totaux[n - 1];
          const nom = l.product_name || `ligne ${n}`;
          // Plusieurs lignes : chaque champ dit la sienne (« Quantité, ligne 2 »).
          const suffixe = visibles.length > 1 ? `, ligne ${n}` : "";
          return (
            <div key={l.cle} data-rangee="" data-ligne={l.cle} className="grid gap-2 rounded-xl border border-encre/7 p-3 sm:grid-cols-[2fr_1fr_1fr]">
              <label className={`${etiquette} sm:col-span-3`}>
                Libellé de l'article{suffixe}
                <input
                  ref={i === 0 ? premier : undefined}
                  data-champ="libelle"
                  value={l.product_name}
                  onChange={(ev) => changer(l.cle, { product_name: ev.target.value })}
                  className={champ}
                  {...e.aria("product_name", "items.product_name")}
                />
              </label>
              <label className={etiquette}>
                Prix TTC, en euros{suffixe}
                <input
                  data-champ="prix"
                  type="text"
                  inputMode="decimal"
                  autoComplete="off"
                  placeholder="0,00"
                  value={l.unit_price_euros}
                  onChange={(ev) => changer(l.cle, { unit_price_euros: ev.target.value })}
                  className={`${champ} tabular-nums`}
                  {...(centsSaisis(l.unit_price_euros) === null ? { "aria-invalid": true as const } : e.aria("unit_price_euros", "items.unit_price_euros", "items.unit_price_cents"))}
                />
              </label>
              <label className={etiquette}>
                Quantité{suffixe}
                <input
                  data-champ="quantite"
                  type="text"
                  inputMode="numeric"
                  autoComplete="off"
                  value={l.quantity}
                  onChange={(ev) => changer(l.cle, { quantity: ev.target.value })}
                  className={`${champ} tabular-nums`}
                  {...(l.quantity.trim() !== "" && quantiteSaisie(l.quantity) === null ? { "aria-invalid": true as const } : e.aria("quantity", "items.quantity"))}
                />
              </label>
              <Choix libelle={`TVA${suffixe}`} valeur={l.vat_rate} options={donnees.taux} onChange={(x) => changer(l.cle, { vat_rate: x })} />
              <div className="flex flex-wrap items-center justify-between gap-2 sm:col-span-3">
                <span className="text-sm tabular-nums text-encre-douce">
                  Total de la ligne : <strong className="text-encre">{t === null ? "illisible" : euros(t ?? 0)}</strong>
                </span>
                <button type="button" onClick={(ev) => apresRetrait(ev.currentTarget, () => changer(l.cle, { _destroy: true }))} className={secondaire}>
                  Retirer<span className="sr-only"> l'article « {nom} »</span>
                </button>
              </div>
            </div>
          );
        })}
        <div className="flex flex-wrap items-end gap-2">
          {donnees.produits.length > 0 && (
            <div className={`${etiquette} min-w-0 flex-[1_1_14rem]`}>
              <span aria-hidden="true">Ajouter un produit</span>
              <ChoixCherche
                valeur=""
                libelle={null}
                chercher={(q) => chercherProduit(q)}
                etiquette="Ajouter un produit"
                onChoisir={(cle) => {
                  const p = donnees.produits.find((x) => String(x.id) === cle);
                  if (p) ajouter({ id: null, shop_product_id: String(p.id), product_name: p.nom, unit_price_euros: p.prix, quantity: "1", vat_rate: p.taux }, "quantite");
                }}
              />
            </div>
          )}
          <button
            type="button"
            data-ajouter=""
            onClick={() => ajouter({ id: null, shop_product_id: null, product_name: "", unit_price_euros: "", quantity: "1", vat_rate: donnees.taux_defaut }, "libelle")}
            className={secondaire}
          >
            Ligne libre
          </button>
        </div>
      </fieldset>
      <Total cents={total} illisible={illisible} />
      <Infos date={date} setDate={setDate} paiement={paiement} setPaiement={setPaiement} paiements={donnees.paiements} acheteur={acheteur} setAcheteur={setAcheteur} aria={e.aria}>
        <label className={`${etiquette} sm:col-span-2`}>
          Note
          <textarea value={note} onChange={(ev) => setNote(ev.target.value)} rows={2} className={`${champ} py-2`} {...e.aria("note")} />
        </label>
      </Infos>
      <p className="m-0 text-sm text-encre-douce">La recette garde son numéro de pièce ; chaque changement est inscrit au journal des pièces.</p>
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={e.envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
          {e.envoi ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// ── Date, paiement, acheteur ─────────────────────────────────────────────────

function Infos({
  date,
  setDate,
  paiement,
  setPaiement,
  paiements,
  acheteur,
  setAcheteur,
  aria,
  children,
}: {
  date: string;
  setDate: (d: string) => void;
  paiement: string;
  setPaiement: (p: string) => void;
  paiements: { cle: string; libelle: string }[];
  acheteur: Acheteur;
  setAcheteur: (a: Acheteur) => void;
  aria: (...cles: string[]) => Record<string, unknown>;
  children?: ReactNode;
}) {
  const uid = useId();
  return (
    <fieldset className="m-0 grid gap-4 border-0 p-0 sm:grid-cols-2">
      <legend className="mb-2 p-0 text-sm font-black text-encre">Infos</legend>
      <label className={etiquette}>
        Date
        <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={champ} {...aria("sold_at")} />
      </label>
      <Choix libelle="Moyen de paiement" valeur={paiement} options={paiements} onChange={setPaiement} />
      {paiement === "cash" && <p className="m-0 text-sm text-encre-douce sm:col-span-2">Une vente en espèces crédite automatiquement la caisse du montant encaissé.</p>}
      <div className="flex flex-col gap-2 sm:col-span-2">
        <span className="text-xs font-bold text-texte-discret" id={`${uid}-acheteur`}>
          Acheteur
        </span>
        <div role="radiogroup" aria-labelledby={`${uid}-acheteur`} className="flex flex-wrap gap-2">
          {(
            [
              ["comptoir", "Vente comptoir"],
              ["contact", "Contact"],
            ] as const
          ).map(([mode, libelle]) => (
            <label key={mode} className="inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/10 px-3 text-sm text-encre has-[:checked]:border-[var(--color-pole-heroes)] has-[:checked]:font-bold">
              <input type="radio" name={`${uid}-mode`} checked={acheteur.mode === mode} onChange={() => setAcheteur({ ...acheteur, mode })} className="h-4 w-4 accent-[var(--color-pole-heroes)]" />
              {libelle}
            </label>
          ))}
        </div>
        {acheteur.mode === "comptoir" ? (
          <label className={etiquette}>
            Nom du client (optionnel)
            <input value={acheteur.customer_label} onChange={(e) => setAcheteur({ ...acheteur, customer_label: e.target.value })} className={champ} {...aria("customer_label")} />
          </label>
        ) : (
          <div className={etiquette}>
            <span aria-hidden="true">Contact</span>
            <ChoixCherche
              valeur={acheteur.contact_id}
              libelle={acheteur.contact}
              chercher={chercherContacts}
              vide="Aucun contact"
              etiquette="Contact"
              onChoisir={(cle, libelle) => setAcheteur({ ...acheteur, contact_id: cle, contact: libelle })}
            />
          </div>
        )}
      </div>
      {children}
    </fieldset>
  );
}
