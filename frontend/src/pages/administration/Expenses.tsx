import { useEffect, useId, useRef } from "react";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  searchContacts,
  searchProjects,
  saveField,
  euros,
  deleteExpense,
  useExpense,
  useExpenses,
  useExpenseForm,
  type ExpenseRecord,
  type ExpenseRow,
  type ExpenseList,
  type ExpenseOptions,
} from "../../api/administration";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { ExpenseForm, type Reconciled } from "./ExpenseForm";
import {
  RecordLoading,
  Close,
  Filters,
  Journal,
  Receipt,
  Receipts,
  OpeningLabel,
  Transactions,
  Tabs,
  OpenDetail,
  Deletion,
  EmptyState,
  withIt as withBase,
  editableFields,
  day,
  useRememberedFilters,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
  reconciliationBack,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 : les Dépenses d'Administratif (v1 `administratio/expenses`, dont la liste et la fiche redirigent ici ; les filtres sont retenus d'une visite à l'autre, `useRememberedFilters`). Les onglets
// de statut comptés dans les autres filtres, les filtres de la v1 (mêmes
// paramètres d'adresse), le tableau aux colonnes choisies par la personne et
// aux cellules qui se modifient sur place, ses totaux sur tout le filtre, et le
// tiroir (`?record=`, un lien qui se partage) : la fiche d'une pièce, son
// journal et sa suppression ; Modifier (`&mode=edit`), Dupliquer
// (`?record=new&duplicate=`) et Nouvelle dépense (`?record=new`).

const SCREEN: Screen = {
  base: "/administration/expenses",
  memory: "expenses",
  singulier: "dépense",
  plural: "dépenses",
  allocated: "depenses",
  Name: "Dépense",
  search_query: "Libellé, fournisseur, catégorie",
  empty: "Enregistre ici les factures, frais et autres sorties d'argent du hub.",
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);

const STATUSES: Record<string, string> = {
  planned: "bg-encre/7 text-encre-douce",
  processing: "bg-tuile-ble text-ton-attention",
  ready_for_payment: "bg-tuile-lavande text-prune",
  paid: "bg-tuile-pousse text-ton-succes",
};

export function Expenses() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const ready = useRememberedFilters("expenses", lens === true);
  const query = useExpenses(params, lens === true && ready);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const duplicate = Number(params.get("duplicate")) || null;
  // Le mouvement du Rapprochement dont on crée la dépense (`?record=new&from=`).
  const from = fresh ? Number(params.get("from")) || null : null;
  const t = useRecordTable({ screen: SCREEN, list: query.data, key: "depenses", recordKey: "depense", saveField });
  const form = useExpenseForm({ active: lens === true && t.lists });
  const cell: Cells<ExpenseRow, ExpenseOptions> = { ...t.cellule, options: form.data?.options ?? null };
  // Un écran qui mène ici après un geste (Peppol : « Créer la dépense ») passe
  // son message dans l'état de navigation ; on le dit une fois, la liste là.
  const venue = useLocation();
  const received = (venue.state as { announcement?: string } | null)?.announcement;
  const dite = useRef<string | null>(null);
  const { setAnnouncement } = t;
  const loaded = query.data !== undefined;
  useEffect(() => {
    if (!received || !loaded || dite.current === venue.key) return;
    dite.current = venue.key;
    setAnnouncement(received);
  }, [received, loaded, venue.key, setAnnouncement]);

  return (
    <AdministrationFrame
      title="Dépenses"
      screen="expenses"
      lens={lens}
      query={query}
      subtitle={(l) => [l.context.structure?.name ?? "Toutes les structures", l.context.fiscal_year ? `Exercice ${l.context.fiscal_year}` : "Tous les exercices"].join(" · ")}
      actions={(l) => (
        <>
          {/* La boîte Peppol se relève depuis son écran (v1 : le bouton « Récupérer » de la liste). */}
          <a href={l.links.peppol} className={`${buttonClass} border border-encre/15 bg-white text-encre hover:bg-canevas`}>
            {l.peppol_a_traiter === 0 ? "Factures Peppol" : l.peppol_a_traiter === 1 ? "1 facture Peppol à traiter" : `${l.peppol_a_traiter} factures Peppol à traiter`}
          </a>
          <Link to={withIt(params, { record: "new", mode: null, duplicate: null, from: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouvelle dépense
          </Link>
        </>
      )}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {t.announcement}
          </p>
          <Tabs screen={SCREEN} list={l} />
          <Filters screen={SCREEN} list={l} />
          {l.rows.length === 0 ? (
            <EmptyState screen={SCREEN} list={l} />
          ) : (
            <>
              {l.truncated && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.cap.toLocaleString("fr-BE")} dépenses les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<ExpenseRow>
                caption="Dépenses"
                columns={l.columns}
                definitions={definitions(l, params, cell)}
                rows={l.rows}
                itemKey={(d) => d.id}
                current={record}
                labelFooter={`Total · ${l.total === 1 ? "1 dépense" : `${l.total.toLocaleString("fr-BE")} dépenses`}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null, duplicate: null }))}
                open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} name={d.name} />}
              />
            </>
          )}
          {(record !== null || fresh) && (
            <ExpenseDrawer
              id={record}
              edit={edit}
              duplicate={fresh ? duplicate : null}
              since={from}
              title={l.rows.find((d) => d.id === record)?.name ?? null}
              go={(changes) => navigate(withIt(params, { mode: null, duplicate: null, from: null, ...changes }), { replace: true })}
              toReconciliation={(announcement) => navigate(reconciliationBack(params), { replace: true, state: { announcement: announcement } })}
              announce={t.setAnnouncement}
              onClose={t.closeDrawer}
              onDeleted={t.deleted}
              return_to={t.return_to}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function definitions(list: ExpenseList, params: URLSearchParams, cell: Cells<ExpenseRow, ExpenseOptions>): Record<string, DefinitionColumn<ExpenseRow>> {
  const o = cell.options;
  const editable = editableFields<ExpenseRow>(list.columns.labels, cell);
  const severalRate = (d: ExpenseRow) => (d.multi_rate ? "plusieurs taux : se modifie depuis la fiche" : null);
  const open = (d: ExpenseRow) => <OpeningLabel to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} name={d.name} />;
  const supplier = (d: ExpenseRow) =>
    d.supplier || d.species ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.supplier && (
          <AppLink url={d.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.supplier.name}
          </AppLink>
        )}
        {d.species && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const poles = (d: ExpenseRow) =>
    d.poles.length ? (
      <span className="flex gap-1">
        {d.poles.map((p) => (
          <span key={p.id} className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">
            {p.name}
          </span>
        ))}
      </span>
    ) : null;
  const status = (d: ExpenseRow) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUSES[d.status.key] ?? STATUSES.planned}`}>{d.status.label}</span>;

  return {
    date: { render: editable("date", "invoice_date", (d) => day(d.date), (d) => d.field_values.invoice_date ?? "", { type: "date" }) },
    number: { render: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { render: (d) => (d.allocation ? "Oui" : "Non") },
    supplier: {
      render: editable("supplier", "supplier_contact_id", supplier, (d) => d.field_values.supplier_contact_id ?? "", { type: "recherche", search: searchContacts, empty: "Aucun fournisseur" }, {
        trigger: "crayon",
        label: (d) => (d.field_values.supplier_contact_id ? (d.supplier?.name ?? null) : null),
      }),
    },
    name: { render: editable("name", "name", open, (d) => d.field_values.name, { type: "texte" }, { trigger: "crayon" }) },
    category: { render: editable("category", "category", (d) => d.category, (d) => d.field_values.category, { type: "texte", suggestions: o?.categories }) },
    poles: { render: editable("poles", "pole_ids", poles, (d) => d.field_values.pole_ids, o && { type: "multiple", options: o.poles }) },
    project: {
      render: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.field_values.project_id ?? "", { type: "recherche", search: (q, signal) => searchProjects(q, signal), empty: "Aucun projet" }, {
        frozen: (d) => (d.field_values.several_projects ? "plusieurs projets : se répartit depuis la fiche" : null),
        label: (d) => (d.field_values.project_id ? (d.project[0] ?? null) : null),
      }),
    },
    amount_excl_vat: {
      right: true,
      render: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.field_values.amount_excl_vat, { type: "montant" }, { frozen: severalRate }),
      total: euros(list.totals.amount_excl_vat),
    },
    vat_rate: {
      render: editable(
        "vat_rate",
        "vat_rate",
        (d) => (
          <span className="text-xs text-encre-douce">
            {d.vat_rate}
            {d.multi_rate && <span className="ml-1 rounded-md bg-tuile-lavande px-1.5 font-bold text-prune">Multi-taux</span>}
          </span>
        ),
        (d) => d.field_values.vat_rate,
        o && { type: "choix", options: o.rate },
        { frozen: severalRate },
      ),
    },
    status: { render: editable("status", "status", status, (d) => d.field_values.status, o && { type: "choix", options: o.statuses }) },
    payment_date: { render: editable("payment_date", "payment_date", (d) => day(d.payment_date), (d) => d.field_values.payment_date ?? "", { type: "date" }) },
    payment_type: { render: editable("payment_type", "payment_type", (d) => d.payment_type, (d) => d.field_values.payment_type, o && { type: "choix", options: o.payments }) },
    piece: { render: (d) => <Receipt row={d} recordLink={withIt(params, { record: String(d.id), mode: null, duplicate: null })} /> },
    total_incl_vat: {
      right: true,
      render: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>,
        (d) => d.field_values.total_incl_vat,
        { type: "montant" },
        { frozen: severalRate },
      ),
      total: euros(list.totals.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// Le tiroir : la fiche (`id`), son formulaire (`modifier`), ou une nouvelle
// dépense (`id` nul, éventuellement la copie de `dupliquer`). `titre` : le
// libellé de la rangée, pour nommer le tiroir pendant le chargement.
function ExpenseDrawer({
  id,
  edit: edit,
  duplicate: duplicate,
  since: from,
  title: title,
  go,
  toReconciliation,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  id: number | null;
  edit: boolean;
  duplicate: number | null;
  since: number | null;
  title: string | null;
  go: Go;
  toReconciliation: (announcement: string) => void;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const query = useExpense(id !== null && !edit ? id : null);
  const titleId = useId();
  const saved = (record: ExpenseRecord, created: boolean, reconciliation?: Reconciled) => {
    const name = record.label ?? "Sans libellé";
    if (reconciliation?.done) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      toReconciliation(`Dépense « ${name} » créée et rapprochée du mouvement.`);
      return;
    }
    announce(
      reconciliation
        ? `Dépense « ${name} » créée, mais le rapprochement a échoué : ${reconciliation.message}`
        : created
          ? `Dépense « ${name} » créée.`
          : "Dépense enregistrée.",
    );
    go({ record: String(record.id) });
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {id === null || edit ? (
        <ExpenseForm
          id={id}
          duplicate={duplicate}
          since={from}
          titleId={titleId}
          header={<Close onClose={onClose} />}
          onSaved={saved}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
        />
      ) : query.data ? (
        <RecordView key={query.data.id} record_sheet={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading titleId={titleId} title={title ?? "Dépense"} error={query.isError ? "Impossible de charger cette dépense." : null} onClose={onClose} />
      )}
    </SideDrawer>
  );
}

function RecordView({
  record_sheet: record,
  titleId,
  go,
  announce,
  onClose,
  onDeleted,
}: {
  record_sheet: ExpenseRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const title = useRecordTitle();
  return (
    <article className="flex flex-col" data-testid="fiche-depense">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {record.number && <span className="font-mono">{record.number}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUSES[record.status.key] ?? STATUSES.planned}`}>{record.status.label}</span>
          {record.supplier && (
            <AppLink url={record.supplier.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.supplier.name}
            </AppLink>
          )}
          {record.species && <span className="rounded-md bg-tuile-ble px-1.5 font-bold text-ton-attention">Espèces</span>}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.label ?? "Sans libellé"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">
          HT {euros(record.ht_cents)} · TVA {euros(record.vat_cents)} ({record.rate})
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          <button type="button" onClick={() => go({ record: "new", duplicate: String(record.id) })} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
            Dupliquer
          </button>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {record.rows.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">Lignes</h3>
            <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
              {record.rows.map((l, i) => (
                <li key={i} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">{l.label ?? "Sans libellé"}</span>
                  <span className="flex-none tabular-nums">
                    {l.rate} · <strong>{euros(l.ht_cents)}</strong>
                  </span>
                </li>
              ))}
            </ul>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date de facture</dt>
            <dd className="m-0 tabular-nums">{day(record.invoice_date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date de paiement</dt>
            <dd className="m-0 tabular-nums">{day(record.payment_date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{record.category ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Pôles</dt>
            <dd className="m-0">{record.poles.length ? record.poles.map((p) => p.name).join(", ") : <Empty />}</dd>
          </div>
          {record.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{record.structure}</dd>
            </div>
          )}
          {record.allocation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{record.allocation.map((v) => `${v.project ?? "Projet retiré"} : ${euros(v.amount_cents)}`).join(" · ")}</dd>
            </div>
          )}
        </dl>


        <Receipts record_sheet={record} />
        <Transactions record_sheet={record} />
        <Journal journal={record.journal} />
        <Deletion screen={SCREEN} record_sheet={record} delete_item={deleteExpense} announce={announce} onDeleted={onDeleted} />
      </div>
    </article>
  );
}
