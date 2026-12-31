import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Refusal } from "../../api/administration";
import {
  saveProductField,
  saveProduct,
  deleteProduct,
  useProducts,
  type ProductRow,
  type ProductList,
  type ProductOptions,
  type ProductValues,
} from "../../api/administrationCounterSales";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Choice, field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import {
  Close,
  OpeningLabel,
  OpenDetail,
  Deletion,
  withIt as withBase,
  editableFields,
  useRecordTable,
  type Cells,
  type Screen,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 : les Produits du comptoir (v1 `administratio/products`) : tout le
// catalogue du hub dans le tableau aux colonnes choisies, chaque cellule se
// corrige sur place, le stock et sa valeur au prix TTC en pied. Le produit
// s'ouvre dans le tiroir (`?record=`) sur son formulaire, comme en v1, avec
// Supprimer ; « Nouveau produit » ouvre le même formulaire vide.

const SCREEN: Screen = {
  base: "/administration/products",
  singulier: "produit",
  plural: "produits",
  Name: "Produit",
  search_query: "",
  empty: "Ajoute les produits vendus au comptoir : ils seront proposés à la saisie de vente.",
  masculin: true,
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);
const account = (n: number) => (n === 1 ? "1 produit" : `${n.toLocaleString("fr-BE")} produits`);

export function Products() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useProducts(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const t = useRecordTable({ screen: SCREEN, list: query.data, key: "produits", recordKey: "produit", saveField: saveProductField });

  return (
    <AdministrationFrame
      title="Produits"
      screen="products"
      lens={lens}
      query={query}
      actions={() => (
        <Link to={withIt(params, { record: "new" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
          Nouveau produit
        </Link>
      )}
    >
      {(l) => {
        const cell: Cells<ProductRow, ProductOptions> = { ...t.cellule, options: l.options };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.announcement}
            </p>
            {l.rows.length === 0 ? (
              <div className={`${cardClass} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucun produit</h2>
                <p className="mb-0 mt-1 text-encre-douce">{SCREEN.empty}</p>
              </div>
            ) : (
              <Table<ProductRow>
                caption="Produits"
                columns={l.columns}
                definitions={definitions(l, params, cell)}
                rows={l.rows}
                itemKey={(d) => d.id}
                current={record}
                labelFooter={`Total · ${account(l.total)}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id) }))}
                open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id) })} name={d.name} />}
              />
            )}
            {(record !== null || fresh) && (
              <ProductDrawer
                product={record === null ? null : (l.rows.find((d) => d.id === record) ?? "absent")}
                options={l.options}
                announce={t.setAnnouncement}
                onClose={t.closeDrawer}
                onDeleted={t.deleted}
                return_to={t.return_to}
              />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(list: ProductList, params: URLSearchParams, cell: Cells<ProductRow, ProductOptions>): Record<string, DefinitionColumn<ProductRow>> {
  const o = cell.options;
  const editable = editableFields<ProductRow>(list.columns.labels, cell);
  const record = (d: ProductRow) => withIt(params, { record: String(d.id) });
  const state = (d: ProductRow) => (
    <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${d.active ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{d.active ? "Actif" : "Inactif"}</span>
  );
  return {
    name: { render: editable("name", "name", (d) => <OpeningLabel to={record(d)} name={d.name} />, (d) => d.field_values.name, { type: "texte" }, { trigger: "crayon" }) },
    sku: { render: editable("sku", "sku", (d) => d.sku && <span className="font-mono text-xs text-encre-douce">{d.sku}</span>, (d) => d.field_values.sku, { type: "texte" }) },
    vat_rate: { render: editable("vat_rate", "vat_rate", (d) => d.vat_rate, (d) => d.field_values.vat_rate, o && { type: "choix", options: o.rate }) },
    price: { right: true, render: editable("price", "price_euros", (d) => <strong className="tabular-nums">{euros(d.price)}</strong>, (d) => d.field_values.price_euros, { type: "montant" }) },
    stock: {
      right: true,
      render: editable(
        "stock",
        "stock_quantity",
        (d) => (
          <span className={`tabular-nums ${d.in_stock ? "" : "font-bold text-ton-erreur"}`}>
            {d.stock.toLocaleString("fr-BE")}
            {!d.in_stock && <span className="ml-1 text-xs">(rupture)</span>}
          </span>
        ),
        (d) => d.field_values.stock_quantity,
        { type: "montant" },
      ),
      total: list.totals.stock.toLocaleString("fr-BE"),
    },
    value: { right: true, render: (d) => <span className="tabular-nums">{euros(d.value)}</span>, total: euros(list.totals.value) },
    stock_kind: { render: editable("stock_kind", "stock_kind", (d) => d.stock_kind, (d) => d.field_values.stock_kind, o && { type: "choix", options: o.types_stock }) },
    active: { render: editable("active", "active", state, (d) => d.field_values.active, o && { type: "choix", options: o.states }) },
    description: { render: (d) => d.description && <span className="block max-w-72 truncate text-encre-douce">{d.description}</span> },
  };
}

// ── Le tiroir : le formulaire du produit ─────────────────────────────────────

function ProductDrawer({
  product: product,
  options,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  // null : un nouveau produit ; "absent" : l'adresse vise un produit qui n'est pas (plus) là.
  product: ProductRow | null | "absent";
  options: ProductOptions;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {product === "absent" ? (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            Produit
          </h2>
          <p role="alert" className="m-0">
            Ce produit n'existe plus ou n'est pas de ce hub.
          </p>
        </div>
      ) : (
        <ProductForm key={product?.id ?? "nouveau"} product={product} options={options} titleId={titleId} announce={announce} onClose={onClose} onDeleted={onDeleted} />
      )}
    </SideDrawer>
  );
}

function ProductForm({
  product: product,
  options,
  titleId,
  announce,
  onClose,
  onDeleted,
}: {
  product: ProductRow | null;
  options: ProductOptions;
  titleId: string;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const initial: ProductValues = product?.field_values ?? {
    name: "",
    sku: "",
    price_euros: "",
    vat_rate: options.default_rate,
    stock_quantity: "0",
    stock_kind: "owned",
    active: "true",
    description: "",
  };
  const [v, setV] = useState<ProductValues>(initial);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const alert = useRef<HTMLDivElement>(null);
  const first = useRef<HTMLInputElement>(null);
  const set = (key: keyof ProductValues, value: string) => setV((x) => ({ ...x, [key]: value }));

  useEffect(() => {
    first.current?.focus();
  }, []);
  useEffect(() => {
    if (refusal) alert.current?.focus();
  }, [refusal]);

  const invalid = (...keys: string[]) => keys.some((c) => (refusal?.fields?.[c]?.length ?? 0) > 0);
  const aria = (...keys: string[]) => (invalid(...keys) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setRefusal(null);
    saveProduct(product?.id ?? null, v).then(
      (p) => {
        client.invalidateQueries({ queryKey: ["administratif"] });
        announce(product ? `Produit « ${p.name} » enregistré.` : `Produit « ${p.name} » créé.`);
        onClose();
      },
      (err) => {
        setSending(false);
        setRefusal(refusalOf(err));
      },
    );
  };

  return (
    <div className="flex flex-col">
      <header className="sticky top-0 z-10 flex items-center justify-between gap-2 border-b border-encre/7 bg-white px-6 pb-3 pt-[max(1rem,env(safe-area-inset-top))]">
        <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          {product ? "Modifier le produit" : "Nouveau produit"}
        </h2>
        <Close onClose={onClose} />
      </header>
      <form onSubmit={send} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-produit">
        {refusal && (
          <div id={`${uid}-refus`} ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
            {refusalMessage(refusal)}
          </div>
        )}
        <div className="grid gap-4 sm:grid-cols-3">
          <label className={`${labelClass} sm:col-span-2`}>
            Nom
            <input ref={first} required value={v.name} onChange={(e) => set("name", e.target.value)} placeholder="ex. Pommier « Reinette », Terreau 40 L…" className={fieldClass} {...aria("name")} />
          </label>
          <label className={labelClass}>
            Référence
            <input value={v.sku} onChange={(e) => set("sku", e.target.value)} placeholder="Code interne (optionnel)" className={fieldClass} {...aria("sku")} />
          </label>
          <label className={labelClass}>
            Prix TTC, en euros
            <input
              type="text"
              inputMode="decimal"
              autoComplete="off"
              placeholder="0,00"
              value={v.price_euros}
              onChange={(e) => set("price_euros", e.target.value)}
              className={`${fieldClass} tabular-nums`}
              {...aria("price_euros", "price_cents")}
            />
          </label>
          <label className={labelClass}>
            TVA
            <select value={v.vat_rate} onChange={(e) => set("vat_rate", e.target.value)} className={fieldClass} {...aria("vat_rate")}>
              {options.rate.map((o) => (
                <option key={o.key} value={o.key}>
                  {o.label}
                </option>
              ))}
            </select>
          </label>
          <label className={labelClass}>
            Stock
            <input
              type="text"
              inputMode="numeric"
              autoComplete="off"
              value={v.stock_quantity}
              onChange={(e) => set("stock_quantity", e.target.value)}
              className={`${fieldClass} tabular-nums`}
              {...aria("stock_quantity")}
            />
          </label>
        </div>
        <div className="grid gap-4 sm:grid-cols-3">
          <Choice label="Type de stock" value={v.stock_kind} options={options.types_stock} onChange={(x) => set("stock_kind", x)} />
          <label className="flex items-start gap-2 text-sm text-encre sm:col-span-2 sm:pt-5">
            <input
              type="checkbox"
              checked={v.active === "true"}
              onChange={(e) => set("active", String(e.target.checked))}
              className="mt-3 h-5 w-5 flex-none accent-prune"
            />
            <span className="flex min-h-11 items-center">Produit actif (proposé à la vente)</span>
          </label>
        </div>
        <label className={labelClass}>
          Description
          <textarea value={v.description} onChange={(e) => set("description", e.target.value)} rows={3} placeholder="Détail du produit (optionnel)" className={`${fieldClass} py-2`} />
        </label>
        <div className="flex flex-wrap gap-2">
          <button type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
            {sending ? "Enregistrement…" : product ? "Enregistrer" : "Enregistrer le produit"}
          </button>
          <button type="button" onClick={onClose} className={secondaryClass}>
            Annuler
          </button>
        </div>
      </form>
      {product && (
        <div className="px-6 pb-[max(2rem,env(safe-area-inset-bottom))]">
          <Deletion
            screen={SCREEN}
            record_sheet={{ id: product.id, label: product.name, deletion: { possible: true, reason_required: false, refusal: null } }}
            delete_item={(id) => deleteProduct(id)}
            explanation="Le produit quitte le catalogue. Les ventes passées gardent son nom, son prix et son taux."
            announce={announce}
            onDeleted={() => onDeleted(product.id)}
          />
        </div>
      )}
    </div>
  );
}
