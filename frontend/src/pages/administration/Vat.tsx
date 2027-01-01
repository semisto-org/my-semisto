import { useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { readPositifAmount } from "../../lib/enteredAmount";
import { euros, type Columns } from "../../api/administration";
import {
  addAdjustment,
  correctRecord,
  registerUpload,
  noteUploadPayment,
  vatQuery,
  removeUpload,
  removeAdjustment,
  useVat,
  type Choice,
  type Grid,
  type RecordItem,
  type ExpenseRecord,
  type RevenueRecord,
  type Vat as VatData,
} from "../../api/administrationVat";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 (A14) : la TVA du trimestre d'Administratif (v1 `administratio/tva#show`).
// Le trimestre de la structure déclarante : la synthèse, la complétude, les
// pièces du trimestre corrigées en ligne (le tableau d'Administratif, chaque
// cellule qui pèse sur la déclaration), les grilles et les régularisations
// 61 et 62, la ventilation par taux et le dépôt. Les montants viennent tous de
// l'API (`VatReturn`, au cent de la v1) : l'écran n'en calcule aucun, sauf les
// totaux du pied du tableau. Le fichier Intervat est un fichier rendu par Rails ;
// l'inscription du dépôt, le paiement, son retrait et les régularisations se font
// dans la page (API `vat-declarations`, `vat-adjustments`). La page v1
// `administratio/tva#show` mène ici (`ReactRedirect`).

const linkClass = `font-bold text-prune underline ${focus}`;
const sectionTitleClass = "m-0 text-lg font-black text-encre";

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const day = (iso: string | null | undefined) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null;
const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(toDate(iso));

function withIt(params: URLSearchParams, changes: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changes)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/vat${q ? `?${q}` : ""}`;
}

const recordKey = (p: RecordItem) => `${p.kind === "depense" ? "depense" : "recette"}-${p.id}`;

// ── La correction d'un champ, partagée par les cellules et le tiroir ────────

type Error = { key: string; field: string; record: string; message: string };

type Context = {
  options: VatData["options"];
  save: (record: RecordItem, field: string, value: string | string[]) => Promise<boolean>;
  error: Error | null;
};

const FIELD_LABELS: Record<string, string> = {
  invoice_date: "Date",
  date: "Date",
  vat_number: "N° TVA",
  vat_rate: "Taux TVA",
  billing_zone: "Zone",
  supply_nature: "Nature",
  eu_vat_rate: "Autoliquidation",
  expense_type: "Type",
  category: "Catégorie",
  pole_ids: "Pôles",
  pole_id: "Pôle",
  legal_rubric: "Rubrique",
  status: "Statut",
};
const fieldLabel = (record: RecordItem, field: string) =>
  field === "contrepartie" ? (record.kind === "depense" ? "Fournisseur" : "Client") : (FIELD_LABELS[field] ?? field);

export function Vat() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useVat(params, lens === true);
  const path = vatQuery(params);
  const [announcement, setAnnouncement] = useState("");
  const [error, setError] = useState<Error | null>(null);
  // Les pièces que la dernière correction a rendues : une pièce corrigée qui
  // quitte le filtre « À corriger » reste ouverte dans le tiroir.
  const [retained, setRetained] = useState<Record<string, RecordItem>>({});
  const open = params.get("record");

  const save = async (record: RecordItem, field: string, value: string | string[]) => {
    setAnnouncement("Enregistrement…");
    setError(null);
    try {
      const r = await correctRecord(path, record, field, value);
      client.setQueryData<VatData>(["administratif", "tva", path], (d) => (d ? { ...d, ...r.vat } : d));
      setRetained((m) => ({ ...m, [recordKey(r.record)]: r.record }));
      void client.invalidateQueries({ queryKey: ["administratif", "accueil"] });
      void client.invalidateQueries({ queryKey: ["administratif", "depenses"] });
      setAnnouncement(r.message);
      return true;
    } catch (e) {
      const body = e instanceof ApiError ? (e.details.error as { message?: string } | undefined) : undefined;
      const message = body?.message ?? "La correction n'a pas pu être enregistrée. Réessaie.";
      setError({ key: `${recordKey(record)}-${field}`, field: fieldLabel(record, field), record: record.label || "Sans libellé", message });
      setAnnouncement("");
      return false;
    }
  };

  return (
    <AdministrationFrame
      title="TVA"
      screen="tva"
      lens={lens}
      query={query}
      structureRequired
      subtitle={(t) => {
        const structure = t.filters.structures.find((s) => s.id === t.filters.structure_id);
        return [t.filters.quarter.label, structure?.name, `à déposer au plus tard le ${day(t.filters.quarter.due_date)}`].filter(Boolean).join(" · ");
      }}
    >
      {(t) => {
        const ctx: Context = { options: t.options, save: save, error: error };
        const record = open ? (t.records.rows.find((p) => recordKey(p) === open) ?? retained[open] ?? null) : null;
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la page…" : announcement}
            </p>
            <Quarters vat={t} />
            {t.lock && (
              <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="verrou">
                <strong>Exercice {t.lock.fiscal_year} clôturé.</strong> {t.lock.message}
              </p>
            )}
            {t.franchise && (
              <div className="rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre" data-testid="franchise">
                <p className="m-0 font-bold">{t.franchise.title}</p>
                <p className="m-0 mt-1 text-encre-douce">{t.franchise.help}</p>
              </div>
            )}
            <Summary vat={t} />
            <Completeness vat={t} />
            <Records vat={t} ctx={ctx} />
            {t.grids && <Grids vat={t} />}
            <Allocation vat={t} />
            {t.upload && <Upload vat={t} />}
            <nav aria-label="Listes du trimestre" className="flex flex-wrap gap-2">
              <AppLink url={t.links.expenses} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Dépenses du trimestre
              </AppLink>
              <AppLink url={t.links.revenues} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Recettes du trimestre
              </AppLink>
              <AppLink url={t.links.listing} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                Listing clients annuel
              </AppLink>
            </nav>
            {open && (
              <RecordDrawer record={record} ctx={ctx} onClose={() => navigate(withIt(params, { record: null }), { replace: true })} />
            )}
          </div>
        );
      }}
    </AdministrationFrame>
  );
}

// ── Les trimestres de l'exercice ─────────────────────────────────────────────

function Quarters({ vat }: { vat: VatData }) {
  const [params] = useSearchParams();
  const f = vat.filters;
  return (
    <nav aria-label="Trimestre" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {f.quarters.map((q) => {
          const current = q.key === f.quarter.key;
          return (
            <li key={q.key} className="flex-none">
              <Link
                to={withIt(params, { quarter: q.key, record: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center whitespace-nowrap rounded-full px-4 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {q.label}
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Synthèse et complétude ───────────────────────────────────────────────────

function Summary({ vat }: { vat: VatData }) {
  const s = vat.summary;
  const kpi = "flex min-w-0 flex-col gap-1 p-4";
  const label = "text-xs font-bold text-texte-discret";
  return (
    <section aria-labelledby="tva-synthese" className="flex flex-col gap-3">
      <h2 id="tva-synthese" className="sr-only">
        Synthèse du trimestre
      </h2>
      <dl className="m-0 grid gap-3 sm:grid-cols-2 xl:grid-cols-4" data-testid="synthese">
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Recettes HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.revenues_excl_vat)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.revenues_incl_vat)} TTC</dd>
        </div>
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Dépenses HT</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(s.expenses_excl_vat)}</dd>
          <dd className="m-0 text-xs tabular-nums text-texte-discret">{euros(s.expenses_incl_vat)} TTC</dd>
        </div>
        <div className={`${cardClass} ${kpi}`}>
          <dt className={label}>Résultat HT</dt>
          <dd className={`m-0 text-2xl font-black tabular-nums ${s.result_excl_vat < 0 ? "text-ton-erreur" : "text-encre"}`}>{euros(s.result_excl_vat)}</dd>
          <dd className="m-0 text-xs text-texte-discret">Recettes moins dépenses</dd>
        </div>
        <div className={`${kpi} rounded-[22px] border ${s.direction === "a_payer" ? "border-ton-attention/20 bg-tuile-ble" : "border-ton-succes/20 bg-tuile-pousse"}`} data-testid="solde">
          <dt className="text-xs font-bold text-encre-douce">{s.balance_label}</dt>
          <dd className="m-0 text-2xl font-black tabular-nums text-encre">{euros(Math.abs(s.balance))}</dd>
          <dd className="m-0 text-xs text-encre-douce">Grilles 54 + 55 + 56 moins 59</dd>
        </div>
      </dl>
    </section>
  );
}

function Completeness({ vat }: { vat: VatData }) {
  const c = vat.completeness;
  return (
    <section aria-labelledby="tva-completude" className="flex flex-col gap-3">
      <h2 id="tva-completude" className={sectionTitleClass}>
        Complétude de la déclaration
      </h2>
      {c.ready ? (
        <p className="m-0 rounded-xl border border-ton-succes/20 bg-tuile-pousse px-4 py-3 text-sm font-bold text-ton-succes" data-testid="prete">
          {c.message}
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="controles">
          {c.checks.map((k) => (
            <li key={k.key}>
              <details className={`${cardClass} group`}>
                <summary className={`flex min-h-11 cursor-pointer list-none items-center gap-3 rounded-[22px] px-4 py-2 text-[15px] font-bold text-encre ${focus}`}>
                  <span className="inline-flex h-6 min-w-6 flex-none items-center justify-center rounded-full bg-tuile-ble px-1.5 text-xs tabular-nums text-ton-attention">{k.number}</span>
                  <span className="min-w-0 flex-1">{k.label}</span>
                  <span aria-hidden="true" className="flex-none text-texte-discret transition group-open:rotate-90">
                    ›
                  </span>
                </summary>
                <ul className="m-0 list-none divide-y divide-encre/7 border-t border-encre/7 px-4 py-1 text-sm">
                  {k.elements.map((e) => (
                    <li key={`${e.kind}-${e.id}`} className="flex items-center justify-between gap-3">
                      <AppLink url={e.url} className={`flex min-h-11 min-w-0 flex-1 flex-col justify-center py-1 no-underline ${focus}`}>
                        <span className="truncate font-bold text-prune underline">{e.label}</span>
                        {e.kind === "mouvement" && (
                          <span className="truncate text-xs text-texte-discret">{[day(e.date), e.account, e.memo].filter(Boolean).join(" · ")}</span>
                        )}
                      </AppLink>
                      <span className="flex-none tabular-nums text-encre-douce">{euros(e.amount)}</span>
                    </li>
                  ))}
                  {k.other > 0 && <li className="py-2 text-xs text-texte-discret">Et {k.other} autres.</li>}
                </ul>
              </details>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Les pièces du trimestre ──────────────────────────────────────────────────

function Records({ vat, ctx }: { vat: VatData; ctx: Context }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const p = vat.records;
  const open = params.get("record");
  const path = vatQuery(params);
  const setColumns = (c: Columns) =>
    client.setQueryData<VatData>(["administratif", "tva", path], (d) => (d ? { ...d, records: { ...d.records, columns: c } } : d));
  const totals = p.rows.reduce((t, l) => ({ ht: t.ht + l.ht, vat: t.vat + l.vat, ttc: t.ttc + l.ttc }), { ht: 0, vat: 0, ttc: 0 });
  const tab = p.tabs.find((o) => o.key === p.tab);

  return (
    <section aria-labelledby="tva-pieces" className="flex min-w-0 flex-col gap-3" data-testid="pieces">
      <h2 id="tva-pieces" tabIndex={-1} className={`${sectionTitleClass} focus:outline-none`}>
        Pièces du trimestre
      </h2>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <nav aria-label="Sorte de pièces" className="-mx-1 overflow-x-auto px-1">
          <ul className="m-0 flex list-none gap-1 p-0">
            {p.tabs.map((o) => {
              const current = o.key === p.tab;
              return (
                <li key={o.key} className="flex-none">
                  <Link
                    to={withIt(params, { tab: o.key === "expenses" ? null : o.key, record: null })}
                    aria-current={current ? "page" : undefined}
                    className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                      current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                    }`}
                  >
                    {o.label}
                    <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.number}</span>
                    {o.to_fix > 0 && (
                      <span className={`rounded-full px-1.5 text-xs font-bold ${current ? "bg-white/20 text-white" : "bg-tuile-rose text-ton-erreur"}`}>
                        {o.to_fix} à corriger
                      </span>
                    )}
                  </Link>
                </li>
              );
            })}
          </ul>
        </nav>
        <Link
          to={withIt(params, { to_fix: p.to_fix ? null : "1", record: null })}
          aria-current={p.to_fix ? "true" : undefined}
          className={`${buttonClass} border ${p.to_fix ? "border-alerte/40 bg-tuile-rose text-ton-erreur" : "border-encre/10 bg-white text-encre"}`}
        >
          À corriger seulement
        </Link>
      </div>
      {ctx.error && (
        <p role="alert" className="m-0 rounded-xl border border-alerte/30 bg-tuile-rose px-4 py-3 text-sm text-ton-erreur" data-testid="erreur">
          <strong>
            {ctx.error.record}, {ctx.error.field} :
          </strong>{" "}
          {ctx.error.message}
        </p>
      )}
      {p.rows.length === 0 ? (
        <p className={`${cardClass} m-0 p-6 text-encre-douce`} data-testid="pieces-vide">
          {p.empty}
        </p>
      ) : (
        <Table<RecordItem>
          caption={`Pièces du trimestre : ${tab?.label ?? ""}`}
          columns={p.columns}
          definitions={definitions(ctx, params)}
          rows={p.rows}
          itemKey={(l) => l.id}
          current={open && p.rows.some((l) => recordKey(l) === open) ? Number(open.split("-")[1]) : null}
          labelFooter={`Total des pièces affichées (${p.rows.length.toLocaleString("fr-BE")})`}
          onColumns={setColumns}
          onOpen={(l) => navigate(withIt(params, { record: recordKey(l) }))}
        />
      )}
      {/* Les listes que proposent les champs texte (une fois pour la page). */}
      <datalist id="tva-contacts">
        {vat.options.contacts.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-depense">
        {vat.options.expense_categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <datalist id="tva-categories-recette">
        {vat.options.revenue_categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
    </section>
  );

  function definitions(ctx: Context, params: URLSearchParams): Record<string, DefinitionColumn<RecordItem>> {
    const cell = (field: string) => (l: RecordItem) => <Cell record={l} field={field} ctx={ctx} />;
    return {
      repere: { render: (l) => <Landmark record={l} /> },
      date: { render: (l) => <Cell record={l} field={l.kind === "depense" ? "invoice_date" : "date"} ctx={ctx} /> },
      name: {
        render: (l) => (
          <Link
            to={withIt(params, { record: recordKey(l) })}
            data-opens-drawer=""
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
          >
            {l.label || "Sans libellé"}
          </Link>
        ),
      },
      contrepartie: { render: cell("contrepartie") },
      vat_number: { render: cell("vat_number") },
      vat_rate: { render: cell("vat_rate") },
      billing_zone: { render: cell("billing_zone") },
      supply_nature: { render: cell("supply_nature") },
      eu_vat_rate: { render: cell("eu_vat_rate") },
      expense_type: { render: cell("expense_type") },
      category: { render: cell("category") },
      poles: { render: cell("pole_ids") },
      legal_rubric: { render: cell("legal_rubric") },
      pole: { render: cell("pole_id") },
      status: { render: cell("status") },
      piece: { render: (l) => <Receipt record={l} /> },
      ht: { right: true, render: (l) => euros(l.ht), total: euros(totals.ht) },
      tva: {
        right: true,
        render: (l) => (
          <span className="inline-flex flex-col items-end leading-tight">
            <span>{euros(l.vat)}</span>
            {l.kind === "depense" && l.vat_reverse_charged !== 0 && <span className="text-xs text-texte-discret">+ {euros(l.vat_reverse_charged)} autoliq.</span>}
          </span>
        ),
        total: euros(totals.vat),
      },
      ttc: { right: true, render: (l) => <span className="font-bold text-encre">{euros(l.ttc)}</span>, total: euros(totals.ttc) },
      numero: { render: (l) => l.number && <span className="font-mono text-xs text-encre-douce">{l.number}</span> },
    };
  }
}

// Ce qui manque à la pièce : le premier manque en mots, et combien d'autres.
function Landmark({ record }: { record: RecordItem }) {
  const m = record.missing;
  if (m.length === 0) return <span className="text-xs font-bold text-ton-succes">Complète</span>;
  const blocked = m.some((x) => x.level === "bloque");
  return (
    <span className={`rounded-md px-1.5 text-xs font-bold leading-5 ${blocked ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`} data-testid="repere">
      {m[0]!.label}
      {m.length > 1 && ` +${m.length - 1}`}
    </span>
  );
}

// La cellule « Pièce » de la v1 : le justificatif joint, manquant, interne, ou pas encore dû.
function Receipt({ record }: { record: RecordItem }) {
  const docs = record.documents;
  if (docs.length)
    return (
      <a href={docs[0]!.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-xs font-bold text-ton-succes underline ${focus}`}>
        {docs.length > 1 ? `${docs.length} justificatifs` : "Justificatif"}
        <span className="sr-only"> (nouvel onglet)</span>
      </a>
    );
  if (record.receipt_required)
    return (
      <AppLink url={record.url} className={`inline-flex min-h-11 items-center ${focus}`}>
        <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">Manquant</span>
        <span className="sr-only"> : ouvrir la pièce pour l'ajouter</span>
      </AppLink>
    );
  if (record.origine_interne)
    return (
      <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold leading-5 text-encre-douce" data-testid="interne">
        Interne<span className="sr-only">, {record.internal_origin_label}</span>
      </span>
    );
  return <span className="text-xs text-texte-discret">Pas encore dû</span>;
}

// ── Les champs : valeur, affichage, contrôle ─────────────────────────────────

type Spec = { kind: "select"; options: Choice[] } | { kind: "texte"; list?: string; mono?: boolean } | { kind: "date" } | { kind: "poles" };

function valueOf(p: RecordItem, field: string): string {
  const d = p.kind === "depense" ? (p as ExpenseRecord) : null;
  const r = p.kind !== "depense" ? (p as RevenueRecord) : null;
  switch (field) {
    case "invoice_date":
    case "date":
      return p.date ?? "";
    case "contrepartie":
      return p.counterpart ?? "";
    case "vat_number":
      return p.vat_number ?? "";
    case "vat_rate":
      return p.rate.value;
    case "billing_zone":
      return d?.zone ?? "";
    case "supply_nature":
      return d?.nature ?? "";
    case "eu_vat_rate":
      return d?.autoliquidation ?? "";
    case "expense_type":
      return d?.type ?? "";
    case "category":
      return p.category ?? "";
    case "status":
      return p.status;
    case "legal_rubric":
      return r?.section ?? "";
    case "pole_id":
      return r?.pole ? String(r.pole.id) : "";
    default:
      return "";
  }
}

function specOf(p: RecordItem, field: string, o: VatData["options"]): Spec {
  const expense = p.kind === "depense";
  const belgian = expense && (p as ExpenseRecord).zone === "belgium";
  switch (field) {
    case "invoice_date":
    case "date":
      return { kind: "date" };
    case "contrepartie":
      return { kind: "texte", list: "tva-contacts" };
    case "vat_number":
      return { kind: "texte", mono: true };
    case "category":
      return { kind: "texte", list: expense ? "tva-categories-depense" : "tva-categories-recette" };
    case "vat_rate":
      return { kind: "select", options: expense ? o.expense_rate : o.revenue_rate };
    case "billing_zone":
      return { kind: "select", options: o.zones };
    case "supply_nature":
      return { kind: "select", options: o.kinds };
    case "eu_vat_rate":
      return { kind: "select", options: belgian ? o.autoliquidation_belgique : o.autoliquidation };
    case "expense_type":
      return { kind: "select", options: o.types };
    case "status":
      return { kind: "select", options: expense ? o.expense_statuses : o.revenue_statuses };
    case "legal_rubric":
      return { kind: "select", options: [{ value: "", label: "Aucune" }, ...o.sections] };
    case "pole_id":
      return { kind: "select", options: [{ value: "", label: "Sans pôle" }, ...o.poles.map((x) => ({ value: String(x.id), label: x.label }))] };
    default:
      return { kind: "poles" };
  }
}

const empty = <Empty />;
const toCorrect = (text: string) => <span className="rounded-md bg-tuile-rose px-1.5 text-xs font-bold leading-5 text-ton-erreur">{text}</span>;

function display(p: RecordItem, field: string): ReactNode {
  const missing = p.missing.some((m) => m.fields.includes(field));
  const d = p.kind === "depense" ? (p as ExpenseRecord) : null;
  const r = p.kind !== "depense" ? (p as RevenueRecord) : null;
  switch (field) {
    case "invoice_date":
    case "date":
      return p.date ? <span className="tabular-nums">{day(p.date)}</span> : missing ? toCorrect("Sans date") : empty;
    case "contrepartie":
      return p.counterpart ?? empty;
    case "vat_number":
      return p.vat_number ? <span className="font-mono text-xs">{p.vat_number}</span> : missing ? toCorrect("À ajouter") : empty;
    case "vat_rate":
      return <span className="text-xs tabular-nums">{p.rate.label}</span>;
    case "billing_zone":
      return <span className="text-xs">{d?.zone_label}</span>;
    case "supply_nature":
      if (d?.zone === "belgium") return <Empty label="sans objet" />;
      return d ? <span className="text-xs">{d.kind_label ?? "À choisir"}</span> : empty;
    case "eu_vat_rate":
      if (d?.autoliquidation) return <span className="text-xs tabular-nums">{d.autoliquidation} %</span>;
      return d?.zone === "belgium" ? <span className="text-xs text-texte-discret">Aucune</span> : toCorrect("À vérifier");
    case "expense_type":
      return <span className="text-xs">{d?.type_label}</span>;
    case "category":
      return p.category ? <span className="text-xs">{p.category}</span> : empty;
    case "status":
      return <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">{p.status_label}</span>;
    case "legal_rubric":
      return r?.section_label ? <span className="text-xs">{r.section_label}</span> : empty;
    case "pole_id":
      return r?.pole ? <span className="text-xs">{r.pole.label}</span> : empty;
    case "pole_ids":
      return d?.poles.length ? (
        <span className="flex gap-1">
          {d.poles.map((x) => (
            <span key={x.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
              {x.label}
            </span>
          ))}
        </span>
      ) : (
        empty
      );
    default:
      return empty;
  }
}

// Une cellule du tableau : au repos, sa valeur (un bouton si elle se corrige) ;
// activée, le contrôle à sa place. Entrée ou la sortie enregistrent (les
// flèches d'une liste ne font que la parcourir), Échap annule ; le focus revient à la cellule. Les pôles se choisissent dans
// le tiroir (plusieurs cases), comme les champs qu'une rangée ne montre pas.
function Cell({ record, field, ctx }: { record: RecordItem; field: string; ctx: Context }) {
  const [editing, setEditing] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const render = useRef(false);
  const errId = useId();
  const content = display(record, field);
  const editable = record.fields.includes(field);
  const inError = ctx.error?.key === `${recordKey(record)}-${field}`;

  useEffect(() => {
    if (editing || !render.current) return;
    render.current = false;
    // La pièce corrigée peut quitter le filtre : le focus va au titre de la section.
    requestAnimationFrame(() => (trigger.current?.isConnected ? trigger.current : document.getElementById("tva-pieces"))?.focus());
  }, [editing]);

  if (field === "vat_rate" && record.rate.multi)
    return (
      <AppLink url={`${record.url}&mode=edit`} className={`inline-flex min-h-11 items-center gap-1 text-xs text-encre underline ${focus}`}>
        {record.rate.label}
        <span className="rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Plusieurs taux</span>
      </AppLink>
    );
  if (!editable || field === "pole_ids")
    return (
      <span className="inline-flex items-center gap-1">
        {content}
        {!editable && record.locked && (
          <span className="sr-only">, exercice clôturé</span>
        )}
      </span>
    );
  if (editing)
    return (
      <Check
        record={record}
        field={field}
        ctx={ctx}
        compact
        onFinished={(keyboard) => {
          // Fini au clavier (Entrée, Échap) : le focus revient à la cellule.
          // Fini en sortant du champ (Tab, clic ailleurs) : il reste où la personne l'a mis.
          render.current = keyboard;
          setEditing(false);
        }}
      />
    );
  return (
    <button
      ref={trigger}
      type="button"
      onClick={() => setEditing(true)}
      aria-describedby={inError ? errId : undefined}
      data-field={field}
      className={`inline-flex min-h-11 min-w-11 max-w-full items-center gap-1 rounded-md px-1 text-left hover:bg-survol-liste ${inError ? "ring-2 ring-alerte" : ""} ${focus}`}
    >
      {content}
      <span className="sr-only">
        , {fieldLabel(record, field)} de « {record.label || "Sans libellé"} », modifier
      </span>
      {inError && (
        <span id={errId} className="sr-only">
          {ctx.error?.message}
        </span>
      )}
    </button>
  );
}

// Le contrôle d'un champ. `compact` : dans la cellule (libellé pour les seuls
// lecteurs d'écran, `onFini(clavier)` à la fin : vrai si elle vient d'Entrée ou
// d'Échap) ; sinon dans le tiroir, libellé visible.
function Check({
  record,
  field,
  ctx,
  compact = false,
  onFinished,
}: {
  record: RecordItem;
  field: string;
  ctx: Context;
  compact?: boolean;
  onFinished?: (keyboard: boolean) => void;
}) {
  const spec = specOf(record, field, ctx.options);
  const initial = valueOf(record, field);
  const [v, setV] = useState(initial);
  const sending = useRef(false);
  const ref = useRef<HTMLInputElement & HTMLSelectElement>(null);
  // La pièce corrigée revient du serveur : le champ suit sa nouvelle valeur.
  useEffect(() => setV(initial), [initial]);
  useEffect(() => {
    if (compact) ref.current?.focus();
  }, [compact]);

  // Annulé par Échap : la sortie qui suit (le contrôle retiré) n'envoie rien.
  const cancelled = useRef(false);
  const send = async (value: string, keyboard = false) => {
    if (sending.current || cancelled.current) return;
    if (value === initial) return onFinished?.(keyboard);
    sending.current = true;
    await ctx.save(record, field, value);
    sending.current = false;
    onFinished?.(keyboard);
  };
  const cancel = () => {
    cancelled.current = true;
    setV(initial);
    onFinished?.(true);
  };
  const classe = `min-h-11 w-full min-w-28 rounded-lg border border-encre/20 bg-white px-2 text-sm text-encre ${focus} ${spec.kind === "texte" && spec.mono ? "font-mono" : ""}`;
  const labelText = fieldLabel(record, field);
  const label = compact ? (
    <span className="sr-only">
      {labelText} de « {record.label || "Sans libellé"} »
    </span>
  ) : (
    <span className="text-xs font-bold text-texte-discret">{labelText}</span>
  );
  const keyboard = (e: KeyboardEvent) => {
    if (e.key === "Escape" && compact) {
      e.preventDefault();
      e.stopPropagation();
      cancel();
    }
  };

  if (spec.kind === "select")
    return (
      <label className="flex min-w-0 flex-col gap-1">
        {label}
        <select
          ref={ref}
          value={v}
          // Les flèches parcourent la liste sans rien envoyer : le choix part à
          // Entrée ou à la sortie du champ (Échap annule, dans la cellule).
          onChange={(e) => setV(e.target.value)}
          onBlur={() => void send(v)}
          onKeyDown={(e) => {
            keyboard(e);
            if (e.key === "Enter") {
              e.preventDefault();
              void send(v, true);
            }
          }}
          className={classe}
        >
          {spec.options.map((o) => (
            <option key={o.value} value={o.value}>
              {o.label}
            </option>
          ))}
        </select>
      </label>
    );
  if (spec.kind === "poles") return null;
  return (
    <label className="flex min-w-0 flex-col gap-1">
      {label}
      <input
        ref={ref}
        type={spec.kind === "date" ? "date" : "text"}
        list={spec.kind === "texte" ? spec.list : undefined}
        autoComplete="off"
        spellCheck={false}
        value={v}
        onChange={(e) => setV(e.target.value)}
        onKeyDown={(e) => {
          keyboard(e);
          if (e.key === "Enter") {
            e.preventDefault();
            void send(v, true);
          }
        }}
        onBlur={() => void send(v)}
        className={classe}
      />
    </label>
  );
}

// ── Le tiroir d'une pièce ────────────────────────────────────────────────────

function RecordDrawer({ record, ctx, onClose }: { record: RecordItem | null; ctx: Context; onClose: () => void }) {
  const titleId = useId();
  const close = (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
  if (!record)
    return (
      <SideDrawer titleId={titleId} onClose={onClose}>
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">{close}</div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            Pièce introuvable
          </h2>
          <p className="m-0 text-encre-douce">Cette pièce n'est pas dans les pièces de ce trimestre.</p>
        </div>
      </SideDrawer>
    );
  const d = record.kind === "depense" ? (record as ExpenseRecord) : null;
  const order =
    record.kind === "depense"
      ? ["invoice_date", "contrepartie", "vat_number", "vat_rate", "billing_zone", "supply_nature", "eu_vat_rate", "expense_type", "category", "status"]
      : ["date", "contrepartie", "vat_number", "vat_rate", "legal_rubric", "category", "pole_id", "status"];
  return (
    <SideDrawer titleId={titleId} onClose={onClose}>
      <article className="flex flex-col" data-testid="tiroir-piece">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
            {record.number && <span className="font-mono">{record.number}</span>}
            <span className="rounded-full bg-tuile-lavande px-2 py-0.5 font-bold">{record.status_label}</span>
            <span className="ml-auto">{close}</span>
          </div>
          <h2 id={titleId} className="m-0 mt-1 text-lg font-black text-encre">
            {record.label || "Sans libellé"}
          </h2>
          <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc)}</p>
          <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
            HT {euros(record.ht)} · TVA {euros(record.vat)}
            {d && d.vat_reverse_charged !== 0 && ` · autoliquidée ${euros(d.vat_reverse_charged)}`}
          </p>
          <AppLink url={record.url} className={`mt-2 inline-flex min-h-11 items-center text-sm ${linkClass}`}>
            Ouvrir la pièce
          </AppLink>
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          {record.locked && (
            <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre">Exercice clôturé : seuls le statut, les pôles et le n° TVA se corrigent encore.</p>
          )}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">À corriger</h3>
            {record.missing.length ? (
              <ul className="m-0 flex list-none flex-col gap-2 p-0" data-testid="manques">
                {record.missing.map((m) => (
                  <li key={m.key} className={`rounded-xl px-3 py-2 text-sm ${m.level === "bloque" ? "bg-tuile-rose text-ton-erreur" : "bg-tuile-ble text-ton-attention"}`}>
                    <strong>{m.label}.</strong> {m.help}
                  </li>
                ))}
              </ul>
            ) : (
              <p className="m-0 text-sm text-ton-succes">Rien ne manque.</p>
            )}
          </section>
          <section className="grid gap-4 sm:grid-cols-2" aria-label="Champs de la déclaration">
            {order.map((field) =>
              record.fields.includes(field) && !(field === "vat_rate" && record.rate.multi) ? (
                <Check key={field} record={record} field={field} ctx={ctx} />
              ) : (field === "supply_nature" && d?.zone === "belgium") ? null : (
                <div key={field} className="flex flex-col gap-1">
                  <span className="text-xs font-bold text-texte-discret">{fieldLabel(record, field)}</span>
                  <span className="flex min-h-11 items-center text-sm">{display(record, field)}</span>
                </div>
              ),
            )}
          </section>
          {d && <Poles record={d} ctx={ctx} />}
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Justificatif</h3>
            {record.documents.length ? (
              <ul className="m-0 flex list-none flex-col gap-1 p-0">
                {record.documents.map((j) => (
                  <li key={j.id}>
                    <a href={j.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
                      {j.name}
                      <span className="sr-only"> (nouvel onglet)</span>
                    </a>
                  </li>
                ))}
              </ul>
            ) : (
              <p className={`m-0 text-sm ${record.receipt_required ? "font-bold text-ton-erreur" : "text-encre-douce"}`}>
                {record.receipt_required ? "Justificatif manquant." : (record.internal_origin_label ?? "Aucun justificatif.")}
              </p>
            )}
          </section>
        </div>
      </article>
    </SideDrawer>
  );
}

function Poles({ record, ctx }: { record: ExpenseRecord; ctx: Context }) {
  const chosen = record.poles.map((p) => String(p.id));
  const editable = record.fields.includes("pole_ids");
  return (
    <fieldset className="m-0 border-0 p-0">
      <legend className="mb-1 p-0 text-xs font-bold text-texte-discret">Pôles</legend>
      {ctx.options.poles.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun pôle dans ce hub.</p>
      ) : (
        <div className="flex flex-wrap gap-x-4">
          {ctx.options.poles.map((p) => {
            const checkmark = chosen.includes(String(p.id));
            return (
              <label key={p.id} className="flex min-h-11 items-center gap-2 text-sm text-encre">
                <input
                  type="checkbox"
                  checked={checkmark}
                  aria-disabled={!editable || undefined}
                  onChange={() => {
                    if (!editable) return;
                    void ctx.save(record, "pole_ids", checkmark ? chosen.filter((c) => c !== String(p.id)) : [...chosen, String(p.id)]);
                  }}
                  className="h-5 w-5 accent-prune"
                />
                {p.label}
              </label>
            );
          })}
        </div>
      )}
    </fieldset>
  );
}

// ── Les grilles et les régularisations ───────────────────────────────────────

function GridTable({ caption, grids, outsideField }: { caption: string; grids: Grid[]; outsideField?: { label: string; amount: number } }) {
  return (
    <div className={`${cardClass} min-w-0 overflow-hidden`}>
      <table className="w-full border-collapse text-sm" data-testid={`grilles-${caption === "Sorties" ? "sorties" : "entrees"}`}>
        <caption className="border-b border-encre/10 bg-fond-vide px-4 py-2 text-left text-xs font-bold text-texte-discret">{caption}, base HT</caption>
        <tbody>
          {grids.map((g) => (
            <tr key={g.code} className={`border-b border-encre/7 last:border-0 ${g.total ? "bg-fond-vide" : ""}`} data-grid={g.code}>
              <th scope="row" className={`px-4 py-2 text-left align-top ${g.total ? "font-bold text-encre" : "font-normal text-encre-douce"}`}>
                <span className="font-mono text-xs text-texte-discret">[{g.code}]</span> {g.label}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top font-bold tabular-nums text-encre">{euros(g.amount)}</td>
            </tr>
          ))}
          {outsideField && (
            <tr>
              <th scope="row" className="px-4 py-2 text-left align-top text-xs font-normal text-texte-discret">
                {outsideField.label}
              </th>
              <td className="whitespace-nowrap px-4 py-2 text-right align-top text-xs tabular-nums text-texte-discret">{euros(outsideField.amount)}</td>
            </tr>
          )}
        </tbody>
      </table>
    </div>
  );
}

function Grids({ vat }: { vat: VatData }) {
  const g = vat.grids!;
  const s = vat.summary;
  return (
    <section aria-labelledby="tva-grilles" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-grilles" className={sectionTitleClass}>
        Déclaration périodique
      </h2>
      {s.verdict && (
        <div className={`rounded-xl border px-4 py-3 text-sm ${s.direction === "a_payer" ? "border-ton-attention/20 bg-tuile-ble text-ton-attention" : "border-ton-succes/20 bg-tuile-pousse text-ton-succes"}`} data-testid="verdict">
          <p className="m-0 font-bold">{s.verdict.text}</p>
          <p className="m-0 mt-1">{s.direction === "a_payer" ? "Solde en faveur de l'État (grille 71), à payer avec la déclaration." : "Solde en ta faveur (grille 72) : l'État te doit ce montant, en restitution ou en report."}</p>
          {s.verdict.account && <p className="m-0 mt-2 rounded-lg bg-white/70 px-3 py-2">{s.verdict.account}</p>}
        </div>
      )}
      <div className="grid min-w-0 gap-3 lg:grid-cols-2">
        <GridTable caption="Sorties" grids={g.exits} outsideField={g.out_of_scope} />
        <GridTable caption="Entrées" grids={g.entries} />
      </div>
      <dl className="m-0 grid gap-3 sm:grid-cols-2">
        {g.balances.map((x) => (
          <div key={x.code} className={`${cardClass} flex items-baseline justify-between gap-3 px-4 py-3`} data-grid={x.code}>
            <dt className="text-sm text-encre-douce">
              <span className="font-mono text-xs text-texte-discret">[{x.code}]</span> {x.label}
            </dt>
            <dd className="m-0 font-black tabular-nums text-encre">{euros(x.amount)}</dd>
          </div>
        ))}
      </dl>
      <p className="m-0 text-xs text-texte-discret">{g.note}</p>
      {vat.upload && <Adjustments vat={vat} />}
    </section>
  );
}

function Adjustments({ vat }: { vat: VatData }) {
  const r = vat.upload!.adjustments;
  const client = useQueryClient();
  const id = useId();
  const [grid, setGrid] = useState(r.grids[0]?.code ?? "61");
  const [amount, setAmount] = useState("");
  const [reason, setReason] = useState("");
  const [errors, setErrors] = useState<{ amount?: string; reason?: string; server?: string }>({});
  const [announcement, setAnnouncement] = useState("");
  const [sending, setSending] = useState(false);
  const [toRemove, setToRemove] = useState<number | null>(null);
  const amountRef = useRef<HTMLInputElement>(null);
  const reasonRef = useRef<HTMLInputElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const block = useRef<HTMLElement>(null);
  // Le bouton remplacé ne garde pas le focus : il passe à « Confirmer », puis
  // revient à « Retirer » si l'on garde la régularisation.
  const previous = useRef<number | null>(null);
  useEffect(() => {
    const before = previous.current;
    previous.current = toRemove;
    const target = toRemove !== null ? `[data-confirm="${toRemove}"]` : before !== null ? `[data-remove="${before}"]` : null;
    if (target) block.current?.querySelector<HTMLElement>(target)?.focus();
  }, [toRemove]);
  if (!r.rows.length && !r.editable) return null;

  const reread = () => client.invalidateQueries({ queryKey: ["administratif", "tva"] });

  const add = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const cents = readPositifAmount(amount);
    const e2: typeof errors = {};
    if (cents === null) e2.amount = "Indique un montant positif, par exemple 29,50.";
    if (!reason.trim()) e2.reason = "Indique le motif de la régularisation.";
    setErrors(e2);
    if (e2.amount) return amountRef.current?.focus();
    if (e2.reason) return reasonRef.current?.focus();
    setSending(true);
    try {
      await addAdjustment({ structure_id: vat.filters.structure_id, quarter: vat.filters.quarter.key, grid: grid, amount_cents: cents!, reason: reason.trim() });
      await reread();
      setAmount("");
      setReason("");
      setAnnouncement("Régularisation ajoutée.");
    } catch (err) {
      const body = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
      setErrors({ server: body?.messages?.join(" ") ?? body?.message ?? "La régularisation n'a pas pu être ajoutée. Réessaie." });
    } finally {
      setSending(false);
    }
  };

  const remove = async (adj: number) => {
    try {
      await removeAdjustment(adj);
      await reread();
      previous.current = null;
      setToRemove(null);
      setAnnouncement("Régularisation retirée.");
      requestAnimationFrame(() => title.current?.focus());
    } catch {
      setErrors({ server: "La régularisation n'a pas pu être retirée. Réessaie." });
    }
  };

  const field = `min-h-11 w-full rounded-xl border bg-white px-3 text-[15px] text-encre ${focus}`;
  return (
    <section ref={block} aria-labelledby={`${id}-titre`} className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="regularisations">
      <h3 ref={title} tabIndex={-1} id={`${id}-titre`} className="m-0 text-base font-black text-encre focus:outline-none">
        Régularisations
      </h3>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {r.rows.length > 0 && (
        <ul className="m-0 list-none divide-y divide-encre/7 p-0">
          {r.rows.map((l) => (
            <li key={l.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 py-2 text-sm" data-testid="regularisation">
              <span className="font-mono text-xs font-bold text-texte-discret">[{l.grid}]</span>
              <span className="font-bold tabular-nums text-encre">{euros(l.amount)}</span>
              <span className="min-w-0 flex-1 break-words text-encre-douce">{l.reason}</span>
              {r.editable &&
                (toRemove === l.id ? (
                  <span className="flex flex-wrap items-center gap-2">
                    <button
                      type="button"
                      data-confirm={l.id}
                      onClick={() => void remove(l.id)}
                      aria-label={`Confirmer le retrait de la régularisation « ${l.reason} » (${euros(l.amount)}, grille ${l.grid})`}
                      className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
                    >
                      Confirmer le retrait
                    </button>
                    <button type="button" onClick={() => setToRemove(null)} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
                      Garder
                    </button>
                  </span>
                ) : (
                  <button
                    type="button"
                    data-remove={l.id}
                    onClick={() => setToRemove(l.id)}
                    aria-label={`Retirer la régularisation « ${l.reason} » de ${euros(l.amount)} en grille ${l.grid}`}
                    className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-ton-erreur underline ${focus}`}
                  >
                    Retirer
                  </button>
                ))}
            </li>
          ))}
        </ul>
      )}
      {r.editable && (
        <form onSubmit={add} noValidate className="grid items-start gap-3 sm:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)] xl:grid-cols-[minmax(0,1.4fr)_9rem_minmax(0,2fr)_auto]" aria-label="Ajouter une régularisation">
          {errors.server && (
            <p role="alert" className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm text-ton-erreur sm:col-span-2 xl:col-span-4">
              {errors.server}
            </p>
          )}
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Grille
            <select value={grid} onChange={(e) => setGrid(e.target.value)} className={`${field} border-filet-champ`}>
              {r.grids.map((g) => (
                <option key={g.code} value={g.code}>
                  [{g.code}] {g.label}
                </option>
              ))}
            </select>
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret">
            Montant (€)
            <input
              ref={amountRef}
              type="text"
              inputMode="decimal"
              autoComplete="off"
              value={amount}
              onChange={(e) => setAmount(e.target.value)}
              aria-invalid={errors.amount ? true : undefined}
              aria-describedby={errors.amount ? `${id}-montant` : undefined}
              className={`${field} text-right tabular-nums ${errors.amount ? "border-alerte" : "border-filet-champ"}`}
            />
            {errors.amount && (
              <span id={`${id}-montant`} className="font-normal text-alerte">
                {errors.amount}
              </span>
            )}
          </label>
          <label className="flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret sm:col-span-2 xl:col-span-1">
            Motif
            <input
              ref={reasonRef}
              type="text"
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Ex. : écart du T2 après dépôt"
              aria-invalid={errors.reason ? true : undefined}
              aria-describedby={errors.reason ? `${id}-motif` : undefined}
              className={`${field} ${errors.reason ? "border-alerte" : "border-filet-champ"}`}
            />
            {errors.reason && (
              <span id={`${id}-motif`} className="font-normal text-alerte">
                {errors.reason}
              </span>
            )}
          </label>
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} self-end bg-encre text-white hover:bg-encre-douce`}>
            {sending ? "Ajout…" : "Ajouter"}
          </button>
        </form>
      )}
    </section>
  );
}

// ── La ventilation par taux ──────────────────────────────────────────────────

function Allocation({ vat }: { vat: VatData }) {
  const v = vat.allocation;
  const th = "whitespace-nowrap px-3 py-2 text-right text-xs font-bold text-texte-discret";
  const td = "whitespace-nowrap px-3 py-2 text-right tabular-nums";
  return (
    <section aria-labelledby="tva-ventilation" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-ventilation" className={sectionTitleClass}>
        Ventilation par taux
      </h2>
      {v.empty ? (
        <p className={`${cardClass} m-0 p-6 text-encre-douce`}>{v.empty}</p>
      ) : (
        <div className="-mx-3 overflow-x-auto px-3 lg:mx-0 lg:px-0">
          <table className={`${cardClass} min-w-full border-collapse text-sm`} data-testid="ventilation">
            <caption className="sr-only">Ventilation par taux</caption>
            <thead>
              <tr className="border-b border-encre/10">
                <th scope="col" className={`${th} text-left`}>
                  Taux
                </th>
                <th scope="col" className={th}>
                  Dépenses HT
                </th>
                <th scope="col" className={th}>
                  TVA dépenses
                </th>
                <th scope="col" className={th}>
                  Recettes HT
                </th>
                <th scope="col" className={th}>
                  TVA recettes
                </th>
              </tr>
            </thead>
            <tbody>
              {v.rows.map((l) => (
                <tr key={l.rate} className="border-b border-encre/7">
                  <th scope="row" className="whitespace-nowrap px-3 py-2 text-left font-bold text-encre">
                    {l.label}
                  </th>
                  <td className={td}>{euros(l.expenses_excl_vat)}</td>
                  <td className={td}>{euros(l.expenses_vat)}</td>
                  <td className={td}>{euros(l.revenues_excl_vat)}</td>
                  <td className={td}>{euros(l.revenues_vat)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              <tr className="border-t-2 border-encre/10 font-bold">
                <th scope="row" className="px-3 py-2 text-left">
                  Total
                </th>
                <td className={td}>{euros(v.total.expenses_excl_vat)}</td>
                <td className={td}>{euros(v.total.expenses_vat)}</td>
                <td className={td}>{euros(v.total.revenues_excl_vat)}</td>
                <td className={td}>{euros(v.total.revenues_vat)}</td>
              </tr>
            </tfoot>
          </table>
        </div>
      )}
    </section>
  );
}

// ── Le dépôt ─────────────────────────────────────────────────────────────────

function Upload({ vat }: { vat: VatData }) {
  const d = vat.upload!;
  const decl = d.declaration;
  // Un solde en faveur du hub : le fichier peut demander la restitution du crédit (v1).
  const [refund, setRefund] = useState(false);
  return (
    <section aria-labelledby="tva-depot" className="flex min-w-0 flex-col gap-3">
      <h2 id="tva-depot" tabIndex={-1} className={`${sectionTitleClass} focus:outline-none`}>
        Dépôt sur Intervat
      </h2>
      <div className={`${cardClass} flex flex-col gap-3 p-4 text-sm`} data-testid="depot">
        {decl ? (
          <>
            <p className={`m-0 font-bold ${decl.overdue ? "text-ton-erreur" : "text-ton-succes"}`}>
              Déposée le {longDay(decl.filed_on)}, {decl.overdue ? `après l'échéance du ${longDay(decl.due_on)}` : `dans les délais (échéance le ${longDay(decl.due_on)})`}.
            </p>
            <p className="m-0 text-encre-douce">
              {decl.to_pay ? `Solde déposé : ${euros(decl.balance_cents)} à payer` : `Solde déposé : ${euros(-decl.balance_cents)} en ta faveur`}
              {decl.restitution_requested && " · restitution demandée"}
              {decl.to_pay && (decl.paid && decl.paid_on ? ` · payée le ${longDay(decl.paid_on)}` : " · paiement pas encore inscrit")}
            </p>
            {decl.gaps.length > 0 && (
              <div className="rounded-xl border border-ton-attention/20 bg-tuile-ble p-3 text-ton-attention" data-testid="ecarts">
                <p className="m-0 font-bold">Des pièces ont changé depuis le dépôt</p>
                <ul className="m-0 mt-1 list-none p-0">
                  {decl.gaps.map((e) => (
                    <li key={e.code} className="tabular-nums">
                      [{e.code}] {e.label} : {euros(e.filed)} déposés, {euros(e.computed)} aujourd'hui
                    </li>
                  ))}
                </ul>
                <p className="m-0 mt-1 text-xs">L'écart se régularise dans la déclaration suivante (grilles 61 et 62).</p>
              </div>
            )}
          </>
        ) : (
          <>
            <p className={`m-0 font-bold ${d.past_due_date ? "text-ton-erreur" : "text-encre"}`} data-testid="echeance">
              {d.past_due_date
                ? `L'échéance du ${longDay(d.due_date)} est passée : la déclaration n'est pas inscrite comme déposée.`
                : `À déposer et à payer au plus tard le ${longDay(d.due_date)}.`}
            </p>
            <p className="m-0 max-w-3xl text-texte-discret" data-testid="aide-depot">
              Télécharge le fichier, charge-le sur Intervat (« Déposer une déclaration », puis « Charger un fichier »), relis et envoie. Inscris ensuite le dépôt ici : les grilles sont figées telles qu'elles sont parties.
            </p>
            {!vat.completeness.ready && <p className="m-0 text-ton-attention">Des contrôles restent ouverts : à regarder avant de déposer.</p>}
          </>
        )}
        {d.intervat.ready ? null : (
          <p className="m-0 text-ton-erreur" data-testid="intervat-manques">
            {d.intervat.missing.join(" ")}{" "}
            <AppLink url={vat.links.structures} className={`inline-flex min-h-11 items-center ${linkClass}`}>
              Compléter la structure
            </AppLink>
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          {d.intervat.ready && (
            <a href={refund && vat.links.intervat_refund ? vat.links.intervat_refund : vat.links.intervat} className={`${buttonClass} bg-encre text-white`}>
              {decl ? "Retélécharger le fichier Intervat" : "Télécharger le fichier Intervat"}
            </a>
          )}
          {d.intervat.ready && !decl && vat.links.intervat_refund && (
            <label className="flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" checked={refund} onChange={(e) => setRefund(e.target.checked)} className="h-5 w-5 accent-prune" />
              Demander la restitution du crédit
            </label>
          )}
        </div>
        {vat.gestures.submit && <UploadActions vat={vat} restitution={refund && !decl && vat.summary.balance < 0} />}
      </div>
    </section>
  );
}

// Inscrire le dépôt (grilles figées), noter le paiement, retirer une inscription
// erronée : les gestes de la v1 (`tva#declare`, `update_declaration`,
// `destroy_declaration`), réservés aux admins du hub, ici dans la page.
function uploadErrorMessage(err: unknown, defaultValue: string) {
  const body = err instanceof ApiError ? (err.details.error as { messages?: string[]; message?: string } | undefined) : undefined;
  return body?.messages?.join(" ") ?? body?.message ?? defaultValue;
}

const todayIso = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

function UploadActions({ vat, restitution: refund }: { vat: VatData; restitution: boolean }) {
  const decl = vat.upload!.declaration;
  const client = useQueryClient();
  const id = useId();
  const [date, setDate] = useState(() => (decl ? (decl.paid_on ?? "") : todayIso()));
  const [notes, setNotes] = useState(decl?.notes ?? "");
  // Le formulaire reste monté quand le dépôt s'inscrit ou se retire (son annonce
  // et son focus avec) : la date et les notes repartent alors de la déclaration
  // (v1 : « Payée le » montre `paid_on`, vide tant que la TVA n'est pas payée).
  const [declView, setDeclView] = useState(decl?.id ?? null);
  if (declView !== (decl?.id ?? null)) {
    setDeclView(decl?.id ?? null);
    setDate(decl ? (decl.paid_on ?? "") : todayIso());
    setNotes(decl?.notes ?? "");
  }
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [announcement, setAnnouncement] = useState("");
  const [removal, setRemoval] = useState(false);
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  const aria = error ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {};
  const field = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
  const label = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";
  // Le formulaire change de nature avec le dépôt (il s'inscrit, puis se suit) : le focus
  // va au titre de la section, jamais au BODY.
  const toTitle = () => requestAnimationFrame(() => document.getElementById("tva-depot")?.focus());

  const act = async (action: () => Promise<unknown>, success: string, defaultValue: string) => {
    if (sending) return;
    setSending(true);
    setError(null);
    try {
      await action();
      await client.invalidateQueries({ queryKey: ["administratif", "tva"] });
      setAnnouncement(success);
      setRemoval(false);
      toTitle();
    } catch (err) {
      setError(uploadErrorMessage(err, defaultValue));
    } finally {
      setSending(false);
    }
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (decl) {
      void act(
        () => noteUploadPayment(decl.id, decl.to_pay && date ? { paid_on: date, notes } : { notes }),
        "Dépôt mis à jour.",
        "Le dépôt n'a pas pu être mis à jour. Réessaie.",
      );
    } else {
      void act(
        () => registerUpload({ structure_id: vat.filters.structure_id, quarter: vat.filters.quarter.key, filed_on: date, notes, restitution: refund }),
        `Dépôt du ${vat.filters.quarter.label} inscrit.`,
        "Le dépôt n'a pas pu être inscrit. Réessaie.",
      );
    }
  };

  return (
    <div className="flex flex-col gap-3 border-t border-encre/7 pt-4" data-testid="gestes-depot">
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <form onSubmit={send} aria-label={decl ? "Suivre le dépôt" : "Inscrire le dépôt"} noValidate className="grid items-end gap-4 sm:grid-cols-3">
        {error && (
          <p ref={alert} id={`${id}-erreur`} role="alert" tabIndex={-1} className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm font-bold text-ton-erreur focus:outline-none sm:col-span-3">
            {error}
          </p>
        )}
        {(!decl || decl.to_pay) && (
          <label className={label}>
            {decl ? "Payée le" : "Déposée le"}
            <input type="date" value={date} onChange={(e) => setDate(e.target.value)} className={field} {...aria} />
          </label>
        )}
        <label className={`${label} ${!decl || decl.to_pay ? "sm:col-span-2" : "sm:col-span-3"}`}>
          Notes
          <input value={notes} onChange={(e) => setNotes(e.target.value)} placeholder={decl ? undefined : "Référence du dépôt, remarque"} className={field} />
        </label>
        <div className="flex flex-wrap items-center gap-3 sm:col-span-3">
          <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {sending ? "Enregistrement…" : decl ? "Enregistrer" : "Inscrire le dépôt"}
          </button>
          {!decl && <span className="text-xs text-texte-discret">Les grilles d'aujourd'hui sont figées à l'inscription : ce qui change ensuite se régularise au trimestre suivant.</span>}
        </div>
      </form>
      {decl &&
        (removal ? (
          <div className="flex flex-wrap items-center gap-2" role="group" aria-label="Retirer l'inscription du dépôt">
            <span className="text-sm text-encre">Retirer l'inscription du dépôt du {vat.filters.quarter.label} ? Les grilles figées sont perdues.</span>
            <button type="button" onClick={() => void act(() => removeUpload(decl.id), "Inscription du dépôt retirée.", "L'inscription n'a pas pu être retirée. Réessaie.")} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
              Confirmer le retrait
            </button>
            <button type="button" onClick={() => setRemoval(false)} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
              Garder
            </button>
          </div>
        ) : (
          <button type="button" onClick={() => setRemoval(true)} className={`inline-flex min-h-11 items-center self-start px-2 text-xs font-bold text-ton-erreur underline ${focus}`}>
            Retirer l'inscription du dépôt
          </button>
        ))}
    </div>
  );
}
