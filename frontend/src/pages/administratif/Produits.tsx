import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, messageRefus, refusDe, type Refus } from "../../api/administratif";
import {
  enregistrerChampProduit,
  enregistrerProduit,
  supprimerProduit,
  useProduits,
  type LigneProduit,
  type ListeProduits,
  type OptionsProduit,
  type ValeursProduit,
} from "../../api/administratifComptoir";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { Choix, champ, etiquette, secondaire } from "./FormulaireDepense";
import {
  Fermer,
  LibelleOuvrant,
  OuvrirDetail,
  Suppression,
  avec as avecBase,
  editables,
  useTableauPieces,
  type Cellules,
  type Ecran,
} from "./PiecesCommunes";
import { Tableau, type DefinitionColonne } from "./Tableau";
import { Tiroir } from "../../ui/Tiroir";

// v2 : les Produits du comptoir (v1 `administratio/products`) : tout le
// catalogue du hub dans le tableau aux colonnes choisies, chaque cellule se
// corrige sur place, le stock et sa valeur au prix TTC en pied. Le produit
// s'ouvre dans le tiroir (`?piece=`) sur son formulaire, comme en v1, avec
// Supprimer ; « Nouveau produit » ouvre le même formulaire vide.

const ECRAN: Ecran = {
  base: "/administratif/produits",
  singulier: "produit",
  pluriel: "produits",
  Nom: "Produit",
  recherche: "",
  vide: "Ajoute les produits vendus au comptoir : ils seront proposés à la saisie de vente.",
  masculin: true,
};
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(ECRAN.base, params, changements);
const compte = (n: number) => (n === 1 ? "1 produit" : `${n.toLocaleString("fr-BE")} produits`);

export function Produits() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useProduits(params, lentille === true);
  const nouveau = params.get("piece") === "nouveau";
  const piece = nouveau ? null : Number(params.get("piece")) || null;
  const t = useTableauPieces({ ecran: ECRAN, liste: requete.data, cle: "produits", cleFiche: "produit", enregistrerChamp: enregistrerChampProduit });

  return (
    <CadreAdministratif
      titre="Produits"
      ecran="products"
      lentille={lentille}
      requete={requete}
      actions={() => (
        <Link to={avec(params, { piece: "nouveau" })} className={`${bouton} bg-[var(--color-pole-heroes)] text-white`}>
          Nouveau produit
        </Link>
      )}
    >
      {(l) => {
        const cellule: Cellules<LigneProduit, OptionsProduit> = { ...t.cellule, options: l.options };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.annonce}
            </p>
            {l.lignes.length === 0 ? (
              <div className={`${carte} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucun produit</h2>
                <p className="mb-0 mt-1 text-encre-douce">{ECRAN.vide}</p>
              </div>
            ) : (
              <Tableau<LigneProduit>
                legende="Produits"
                colonnes={l.colonnes}
                definitions={definitions(l, params, cellule)}
                lignes={l.lignes}
                cle={(d) => d.id}
                courante={piece}
                piedLibelle={`Total · ${compte(l.total)}`}
                onColonnes={t.poserColonnes}
                onOuvrir={(d) => naviguer(avec(params, { piece: String(d.id) }))}
                ouvrir={(d) => <OuvrirDetail to={avec(params, { piece: String(d.id) })} nom={d.name} />}
              />
            )}
            {(piece !== null || nouveau) && (
              <TiroirProduit
                produit={piece === null ? null : (l.lignes.find((d) => d.id === piece) ?? "absent")}
                options={l.options}
                annoncer={t.setAnnonce}
                onFermer={t.fermerTiroir}
                onSupprime={t.supprimee}
                retour={t.retour}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(liste: ListeProduits, params: URLSearchParams, cellule: Cellules<LigneProduit, OptionsProduit>): Record<string, DefinitionColonne<LigneProduit>> {
  const o = cellule.options;
  const editable = editables<LigneProduit>(liste.colonnes.libelles, cellule);
  const fiche = (d: LigneProduit) => avec(params, { piece: String(d.id) });
  const etat = (d: LigneProduit) => (
    <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${d.active ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{d.active ? "Actif" : "Inactif"}</span>
  );
  return {
    name: { rendu: editable("name", "name", (d) => <LibelleOuvrant to={fiche(d)} nom={d.name} />, (d) => d.valeurs.name, { type: "texte" }, { declencheur: "crayon" }) },
    sku: { rendu: editable("sku", "sku", (d) => d.sku && <span className="font-mono text-xs text-encre-douce">{d.sku}</span>, (d) => d.valeurs.sku, { type: "texte" }) },
    vat_rate: { rendu: editable("vat_rate", "vat_rate", (d) => d.vat_rate, (d) => d.valeurs.vat_rate, o && { type: "choix", options: o.taux }) },
    price: { droite: true, rendu: editable("price", "price_euros", (d) => <strong className="tabular-nums">{euros(d.price)}</strong>, (d) => d.valeurs.price_euros, { type: "montant" }) },
    stock: {
      droite: true,
      rendu: editable(
        "stock",
        "stock_quantity",
        (d) => (
          <span className={`tabular-nums ${d.en_stock ? "" : "font-bold text-ton-erreur"}`}>
            {d.stock.toLocaleString("fr-BE")}
            {!d.en_stock && <span className="ml-1 text-xs">(rupture)</span>}
          </span>
        ),
        (d) => d.valeurs.stock_quantity,
        { type: "montant" },
      ),
      total: liste.totaux.stock.toLocaleString("fr-BE"),
    },
    value: { droite: true, rendu: (d) => <span className="tabular-nums">{euros(d.value)}</span>, total: euros(liste.totaux.value) },
    stock_kind: { rendu: editable("stock_kind", "stock_kind", (d) => d.stock_kind, (d) => d.valeurs.stock_kind, o && { type: "choix", options: o.types_stock }) },
    active: { rendu: editable("active", "active", etat, (d) => d.valeurs.active, o && { type: "choix", options: o.etats }) },
    description: { rendu: (d) => d.description && <span className="block max-w-72 truncate text-encre-douce">{d.description}</span> },
  };
}

// ── Le tiroir : le formulaire du produit ─────────────────────────────────────

function TiroirProduit({
  produit,
  options,
  annoncer,
  onFermer,
  onSupprime,
  retour,
}: {
  // null : un nouveau produit ; "absent" : l'adresse vise un produit qui n'est pas (plus) là.
  produit: LigneProduit | null | "absent";
  options: OptionsProduit;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprime: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const titreId = useId();
  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      {produit === "absent" ? (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} className="m-0 text-lg font-black text-encre">
            Produit
          </h2>
          <p role="alert" className="m-0">
            Ce produit n'existe plus ou n'est pas de ce hub.
          </p>
        </div>
      ) : (
        <FormulaireProduit key={produit?.id ?? "nouveau"} produit={produit} options={options} titreId={titreId} annoncer={annoncer} onFermer={onFermer} onSupprime={onSupprime} />
      )}
    </Tiroir>
  );
}

function FormulaireProduit({
  produit,
  options,
  titreId,
  annoncer,
  onFermer,
  onSupprime,
}: {
  produit: LigneProduit | null;
  options: OptionsProduit;
  titreId: string;
  annoncer: (texte: string) => void;
  onFermer: () => void;
  onSupprime: (id: number) => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const initial: ValeursProduit = produit?.valeurs ?? {
    name: "",
    sku: "",
    price_euros: "",
    vat_rate: options.taux_defaut,
    stock_quantity: "0",
    stock_kind: "owned",
    active: "true",
    description: "",
  };
  const [v, setV] = useState<ValeursProduit>(initial);
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState<Refus | null>(null);
  const alerte = useRef<HTMLDivElement>(null);
  const premier = useRef<HTMLInputElement>(null);
  const poser = (cle: keyof ValeursProduit, valeur: string) => setV((x) => ({ ...x, [cle]: valeur }));

  useEffect(() => {
    premier.current?.focus();
  }, []);
  useEffect(() => {
    if (refus) alerte.current?.focus();
  }, [refus]);

  const invalide = (...cles: string[]) => cles.some((c) => (refus?.champs?.[c]?.length ?? 0) > 0);
  const aria = (...cles: string[]) => (invalide(...cles) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setRefus(null);
    enregistrerProduit(produit?.id ?? null, v).then(
      (p) => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        annoncer(produit ? `Produit « ${p.name} » enregistré.` : `Produit « ${p.name} » créé.`);
        onFermer();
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
        <h2 id={titreId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {produit ? "Modifier le produit" : "Nouveau produit"}
        </h2>
        <Fermer onFermer={onFermer} />
      </header>
      <form onSubmit={envoyer} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-produit">
        {refus && (
          <div id={`${uid}-refus`} ref={alerte} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
            {messageRefus(refus)}
          </div>
        )}
        <div className="grid gap-4 sm:grid-cols-3">
          <label className={`${etiquette} sm:col-span-2`}>
            Nom
            <input ref={premier} required value={v.name} onChange={(e) => poser("name", e.target.value)} placeholder="ex. Pommier « Reinette », Terreau 40 L…" className={champ} {...aria("name")} />
          </label>
          <label className={etiquette}>
            Référence
            <input value={v.sku} onChange={(e) => poser("sku", e.target.value)} placeholder="Code interne (optionnel)" className={champ} {...aria("sku")} />
          </label>
          <label className={etiquette}>
            Prix TTC, en euros
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              placeholder="0,00"
              value={v.price_euros}
              onChange={(e) => poser("price_euros", e.target.value)}
              className={`${champ} tabular-nums`}
              {...aria("price_euros", "price_cents")}
            />
          </label>
          <label className={etiquette}>
            TVA
            <select value={v.vat_rate} onChange={(e) => poser("vat_rate", e.target.value)} className={champ} {...aria("vat_rate")}>
              {options.taux.map((o) => (
                <option key={o.cle} value={o.cle}>
                  {o.libelle}
                </option>
              ))}
            </select>
          </label>
          <label className={etiquette}>
            Stock
            <input
              type="text"
              inputMode="numeric"
              autoComplete="off"
              value={v.stock_quantity}
              onChange={(e) => poser("stock_quantity", e.target.value)}
              className={`${champ} tabular-nums`}
              {...aria("stock_quantity")}
            />
          </label>
        </div>
        <div className="grid gap-4 sm:grid-cols-3">
          <Choix libelle="Type de stock" valeur={v.stock_kind} options={options.types_stock} onChange={(x) => poser("stock_kind", x)} />
          <label className="flex items-start gap-2 text-sm text-encre sm:col-span-2 sm:pt-5">
            <input
              type="checkbox"
              checked={v.active === "true"}
              onChange={(e) => poser("active", String(e.target.checked))}
              className="mt-3 h-5 w-5 flex-none accent-[var(--color-pole-heroes)]"
            />
            <span className="flex min-h-11 items-center">Produit actif (proposé à la vente)</span>
          </label>
        </div>
        <label className={etiquette}>
          Description
          <textarea value={v.description} onChange={(e) => poser("description", e.target.value)} rows={3} placeholder="Détail du produit (optionnel)" className={`${champ} py-2`} />
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={envoi || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-[var(--color-pole-heroes)] px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
            {envoi ? "Enregistrement…" : produit ? "Enregistrer" : "Enregistrer le produit"}
          </button>
          <button type="button" onClick={onFermer} className={secondaire}>
            Annuler
          </button>
        </div>
      </form>
      {produit && (
        <div className="px-6 pb-[max(2rem,env(safe-area-inset-bottom))]">
          <Suppression
            ecran={ECRAN}
            fiche={{ id: produit.id, libelle: produit.name, suppression: { possible: true, motif_requis: false, refus: null } }}
            supprimer={(id) => supprimerProduit(id)}
            explication="Le produit quitte le catalogue. Les ventes passées gardent son nom, son prix et son taux."
            annoncer={annoncer}
            onSupprimee={() => onSupprime(produit.id)}
          />
        </div>
      )}
    </div>
  );
}
