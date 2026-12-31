import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administration";
import {
  saveSaleField,
  deleteSale,
  useSale,
  useSales,
  type SaleRecord,
  type SaleRow,
  type SaleList,
} from "../../api/administrationCounterSales";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { SaleForm } from "./SaleForm";
import {
  RecordLoading,
  Close,
  OpeningLabel,
  OpenDetail,
  Deletion,
  withIt as withBase,
  editableFields,
  day,
  link as linkClass,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";
import { Empty } from "../../ui/Empty";

// v2 : les Ventes du comptoir (v1 `administratio/sales`) : les ventes de
// l'exercice de la barre, les plus récentes d'abord, au tableau aux colonnes
// choisies (date, paiement et note se corrigent sur place), le total TTC en
// pied. Le tiroir (`?record=`) montre la fiche : articles, TVA par taux,
// acheteur, recettes générées ; Modifier corrige la vente, « Nouvelle vente »
// la saisit. Une vente d'un exercice clôturé est figée et le dit.

const SCREEN: Screen = {
  base: "/administration/sales",
  singulier: "vente",
  plural: "ventes",
  Name: "Vente",
  search_query: "",
  empty: "Enregistre ici les ventes du comptoir : chacune alimente les recettes et la caisse.",
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);
const account = (n: number) => (n === 1 ? "1 vente" : `${n.toLocaleString("fr-BE")} ventes`);

// Pourquoi une vente ne se supprime pas (v1 `destroy`).
const REFUSAL: Record<string, string> = {
  exercice_cloture: "Cette vente est dans un exercice clôturé : elle ne se supprime plus.",
  rapprochee: "Une recette de cette vente est rapprochée d'un mouvement : défais d'abord le rapprochement, puis supprime la vente.",
};

export function Sales() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useSales(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const t = useRecordTable({ screen: SCREEN, list: query.data, key: "ventes", recordKey: "vente", saveField: saveSaleField, name: (l) => l.articles });

  return (
    <AdministrationFrame
      title="Ventes"
      screen="sales"
      lens={lens}
      query={query}
      subtitle={(l) => [l.context.structure?.name ?? "Toutes les structures", l.context.fiscal_year ? `Exercice ${l.context.fiscal_year}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={withIt(params, { record: "new", mode: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle vente
        </Link>
      )}
    >
      {(l) => {
        const cell: Cells<SaleRow, SaleList["options"]> = { ...t.cellule, options: l.options };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.announcement}
            </p>
            {l.rows.length === 0 ? (
              <div className={`${cardClass} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucune vente</h2>
                <p className="mb-0 mt-1 text-encre-douce">{l.none ? SCREEN.empty : "Aucune vente sur cet exercice."}</p>
              </div>
            ) : (
              <>
                {l.truncated && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.cap.toLocaleString("fr-BE")} ventes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur tout l'exercice.
                  </p>
                )}
                <Table<SaleRow>
                  caption="Ventes"
                  columns={l.columns}
                  definitions={definitions(l, params, cell)}
                  rows={l.rows}
                  itemKey={(d) => d.id}
                  current={record}
                  labelFooter={`Total · ${account(l.total)}`}
                  onColumns={t.setColumns}
                  onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null }))}
                  open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null })} name={d.articles} />}
                />
              </>
            )}
            {(record !== null || fresh) && (
              <SaleDrawer
                id={record}
                edit={edit}
                title={l.rows.find((d) => d.id === record)?.articles ?? null}
                go={(changes) => navigate(withIt(params, { mode: null, ...changes }), { replace: true })}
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

function definitions(list: SaleList, params: URLSearchParams, cell: Cells<SaleRow, SaleList["options"]>): Record<string, DefinitionColumn<SaleRow>> {
  const o = cell.options;
  const editable = editableFields<SaleRow>(list.columns.labels, cell);
  const record = (d: SaleRow) => withIt(params, { record: String(d.id), mode: null });
  // Exercice clôturé : la vente ne se corrige plus (la raison est dite).
  const frozen = (d: SaleRow) => (d.frozen ? "exercice clôturé : la vente ne se corrige plus" : null);
  return {
    date: { render: editable("date", "sold_at", (d) => <span className="tabular-nums">{day(d.date)}</span>, (d) => d.field_values.sold_at ?? "", { type: "date" }, { frozen: frozen }) },
    articles: {
      render: (d) => (
        <span className="flex min-w-0 max-w-[28rem] items-center gap-2">
          <span className="min-w-0 truncate">
            <OpeningLabel to={record(d)} name={d.articles} />
          </span>
          {d.frozen && <span className="flex-none rounded-md bg-tuile-lavande px-1.5 text-xs font-bold leading-5 text-encre-douce">Exercice clôturé</span>}
        </span>
      ),
    },
    buyer: {
      render: (d) =>
        d.buyer.url ? (
          <AppLink url={d.buyer.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.buyer.name}
          </AppLink>
        ) : (
          <span className="text-encre-douce">{d.buyer.name}</span>
        ),
    },
    payment_method: { render: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.field_values.payment_method, o && { type: "choix", options: o.payments }, { frozen: frozen }) },
    note: {
      render: editable("note", "note", (d) => d.note && <span className="block max-w-72 truncate">{d.note}</span>, (d) => d.field_values.note, { type: "texte" }, {
        frozen: (d) => frozen(d) ?? (d.note_multiligne ? "note sur plusieurs lignes : elle se corrige depuis la fiche" : null),
      }),
    },
    total: { right: true, render: (d) => <strong className="tabular-nums">{euros(d.total)}</strong>, total: euros(list.totals.total) },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function SaleDrawer({
  id,
  edit: edit,
  title: title,
  go,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  id: number | null;
  edit: boolean;
  title: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const query = useSale(id);
  const titleId = useId();
  const saved = (record: SaleRecord, created: boolean) => {
    announce(created ? `Vente enregistrée : ${record.articles}, ${euros(record.total_cents)}.` : "Vente enregistrée.");
    go({ record: String(record.id) });
  };
  const form = id === null || (edit && query.data && !query.data.closed_fiscal_year);
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {form ? (
        <SaleForm
          record_sheet={id === null ? null : query.data!}
          titleId={titleId}
          header={<Close onClose={onClose} />}
          onSaved={saved}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
        />
      ) : query.data ? (
        <RecordView record_sheet={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading titleId={titleId} title={title ?? "Vente"} error={query.isError ? "Impossible de charger cette vente." : null} onClose={onClose} />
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
  record_sheet: SaleRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const title = useRecordTitle();
  const dt = "text-xs text-texte-discret";
  const th = "px-3 py-2 text-left text-xs font-bold text-texte-discret";
  return (
    <article className="flex flex-col" data-testid="fiche-vente">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <span>{record.payment.label}</span>
          {record.purchaser.url ? (
            <AppLink url={record.purchaser.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.purchaser.name}
            </AppLink>
          ) : (
            <span>{record.purchaser.name}</span>
          )}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.date ? `Vente du ${day(record.date)}` : "Vente"}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.total_cents)}</p>
        {record.closed_fiscal_year ? (
          <p className="m-0 mt-2 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce" data-testid="exercice-cloture">
            {record.closed_fiscal_year}
          </p>
        ) : (
          <div className="mt-3 flex flex-wrap gap-2">
            <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
              Modifier
            </button>
          </div>
        )}
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Articles</h3>
          <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
            {record.rows.map((l) => (
              <li key={l.id} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                <span className="min-w-0 break-words">
                  {l.product}
                  <span className="block text-xs text-encre-douce">
                    {l.quantity} × {euros(l.price_cents)} · TVA {l.rate}
                  </span>
                </span>
                <strong className="flex-none tabular-nums">{euros(l.total_cents)}</strong>
              </li>
            ))}
          </ul>
        </section>

        {record.allocation.length > 0 && (
          <section>
            <h3 className="m-0 mb-2 text-sm font-black text-encre">TVA par taux</h3>
            <div className="overflow-x-auto rounded-xl border border-encre/7">
              <table className="min-w-full text-sm tabular-nums">
                <thead className="bg-fond-vide">
                  <tr>
                    <th scope="col" className={th}>
                      Taux
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      HTVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TVA
                    </th>
                    <th scope="col" className={`${th} text-right`}>
                      TTC
                    </th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-encre/7">
                  {record.allocation.map((v) => (
                    <tr key={v.rate}>
                      <th scope="row" className="px-3 py-2 text-left font-normal">
                        {v.rate}
                      </th>
                      <td className="px-3 py-2 text-right">{euros(v.ht_cents)}</td>
                      <td className="px-3 py-2 text-right">{euros(v.vat_cents)}</td>
                      <td className="px-3 py-2 text-right font-bold">{euros(v.ttc_cents)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>
        )}

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{day(record.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Moyen de paiement</dt>
            <dd className="m-0">{record.payment.label}</dd>
          </div>
          <div className="col-span-2">
            <dt className={dt}>Acheteur</dt>
            <dd className="m-0">{record.purchaser.name}</dd>
          </div>
          {record.note && (
            <div className="col-span-2">
              <dt className={dt}>Note</dt>
              <dd className="m-0 whitespace-pre-line break-words">{record.note}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Recettes liées</h3>
          {record.revenues.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Aucune recette liée à cette vente.</p>
          ) : (
            <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm">
              {record.revenues.map((r) => (
                <li key={r.id} className="flex flex-wrap items-center justify-between gap-x-3">
                  <span className="flex flex-wrap items-center gap-x-2">
                    <Link to={`/administration/revenues?record=${r.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                      {r.number ?? "Sans numéro"}
                    </Link>
                    <span className="text-xs text-encre-douce">TVA {r.rate}</span>
                    {r.reconciled && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold text-ton-succes">Rapprochée</span>}
                  </span>
                  <span className="tabular-nums">{euros(r.total_cents)}</span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <Deletion
          screen={SCREEN}
          record_sheet={{ id: record.id, label: record.articles, deletion: record.deletion }}
          delete_item={(id) => deleteSale(id)}
          refusal={REFUSAL}
          explanation="La vente quitte les comptes : ses recettes sont supprimées (le motif reste au journal), le stock est rendu et, en espèces, la caisse suit."
          announce={announce}
          onDeleted={onDeleted}
        />
      </div>
    </article>
  );
}
