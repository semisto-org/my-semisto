import { useId } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import {
  searchContacts,
  searchProjects,
  saveRevenueField,
  euros,
  deleteRevenue,
  useRevenueForm,
  useRevenue,
  useRevenues,
  type RevenueRecord,
  type RevenueRow,
  type RevenueList,
  type RevenueOptions,
} from "../../api/administration";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { RevenueForm } from "./RevenueForm";
import type { Reconciled } from "./ExpenseForm";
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
  link as linkClass,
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

// v2 : les Recettes d'Administratif (v1 `administratio/revenues`), sur le
// patron des Dépenses : onglets À encaisser, Brouillons, Encaissées ; les
// filtres de la v1 ; le tableau aux colonnes choisies et aux cellules qui se
// modifient sur place ; le tiroir (`?record=`) avec la fiche (client, facture
// de vente et son envoi Peppol, contribution au fonctionnement, origine
// interne), Modifier, Dupliquer (ou Dupliquer la facture) et Nouvelle recette.

const SCREEN: Screen = {
  base: "/administration/revenues",
  memory: "revenues",
  singulier: "recette",
  plural: "recettes",
  allocated: "recettes",
  Name: "Recette",
  search_query: "Libellé, client, catégorie",
  empty: "Enregistre ici les ventes, subsides, dons et autres entrées d'argent du hub.",
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);

// Les couleurs de statut de la v1 (`REVENUE_STATUS_BADGE`).
const STATUSES: Record<string, string> = {
  draft: "bg-encre/7 text-encre-douce",
  confirmed: "bg-tuile-lavande text-prune",
  received: "bg-tuile-pousse text-ton-succes",
};

export function Revenues() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const ready = useRememberedFilters("revenues", lens === true);
  const query = useRevenues(params, lens === true && ready);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const duplicate = Number(params.get("duplicate")) || null;
  // Le mouvement du Rapprochement dont on crée la recette (`?record=new&from=`).
  const from = fresh ? Number(params.get("from")) || null : null;
  const t = useRecordTable({ screen: SCREEN, list: query.data, key: "recettes", recordKey: "recette", saveField: saveRevenueField });
  const form = useRevenueForm({ active: lens === true && t.lists });
  const cell: Cells<RevenueRow, RevenueOptions> = { ...t.cellule, options: form.data?.options ?? null };

  return (
    <AdministrationFrame
      title="Recettes"
      screen="revenues"
      lens={lens}
      query={query}
      subtitle={(l) => [l.context.structure?.name ?? "Toutes les structures", l.context.fiscal_year ? `Exercice ${l.context.fiscal_year}` : "Tous les exercices"].join(" · ")}
      actions={() => (
        <Link to={withIt(params, { record: "new", mode: null, duplicate: null, from: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
          <span aria-hidden="true">+</span>Nouvelle recette
        </Link>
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
                  Les {l.cap.toLocaleString("fr-BE")} recettes les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<RevenueRow>
                caption="Recettes"
                columns={l.columns}
                definitions={definitions(l, params, cell)}
                rows={l.rows}
                itemKey={(d) => d.id}
                current={record}
                labelFooter={`Total · ${l.total === 1 ? "1 recette" : `${l.total.toLocaleString("fr-BE")} recettes`}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null, duplicate: null }))}
                open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null, duplicate: null })} name={d.name} />}
              />
            </>
          )}
          {(record !== null || fresh) && (
            <RevenueDrawer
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

function definitions(list: RevenueList, params: URLSearchParams, cell: Cells<RevenueRow, RevenueOptions>): Record<string, DefinitionColumn<RevenueRow>> {
  const o = cell.options;
  const editable = editableFields<RevenueRow>(list.columns.labels, cell);
  const severalRate = (d: RevenueRow) => (d.multi_rate ? "plusieurs taux : se modifie depuis la fiche" : null);
  const record = (d: RevenueRow) => withIt(params, { record: String(d.id), mode: null, duplicate: null });
  const client = (d: RevenueRow) =>
    d.client || d.species ? (
      <span className="flex min-w-0 items-center gap-1.5">
        {d.client && (
          <AppLink url={d.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
            {d.client.name}
          </AppLink>
        )}
        {d.species && <span className="flex-none rounded-md bg-tuile-ble px-1.5 text-xs font-bold text-ton-attention">Espèces</span>}
      </span>
    ) : null;
  const pole = (d: RevenueRow) => d.pole && <span className="rounded-md bg-tuile-pousse px-1.5 text-xs font-bold leading-5 text-ton-succes">{d.pole.name}</span>;
  const status = (d: RevenueRow) => <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${STATUSES[d.status.key] ?? STATUSES.draft}`}>{d.status.label}</span>;

  return {
    date: { render: editable("date", "date", (d) => day(d.date), (d) => d.field_values.date ?? "", { type: "date" }) },
    number: { render: (d) => d.number && <span className="font-mono text-xs text-encre-douce">{d.number}</span> },
    allocation: { render: (d) => (d.allocation ? "Oui" : "Non") },
    pole: { render: editable("pole", "pole_id", pole, (d) => d.field_values.pole_id ?? "", o && { type: "choix", options: o.poles, empty: "Sans pôle" }) },
    amount_excl_vat: {
      right: true,
      render: editable("amount_excl_vat", "amount_excl_vat", (d) => euros(d.amount_excl_vat), (d) => d.field_values.amount_excl_vat, { type: "montant" }, { frozen: severalRate }),
      total: euros(list.totals.amount_excl_vat),
    },
    category: { render: editable("category", "category", (d) => d.category, (d) => d.field_values.category, { type: "texte", suggestions: o?.categories }) },
    name: { render: editable("name", "name", (d) => <OpeningLabel to={record(d)} name={d.name} />, (d) => d.field_values.name, { type: "texte" }, { trigger: "crayon" }) },
    client: {
      render: editable("client", "contact_id", client, (d) => d.field_values.contact_id ?? "", { type: "recherche", search: searchContacts, empty: "Aucun client" }, {
        trigger: "crayon",
        label: (d) => (d.field_values.contact_id ? (d.client?.name ?? null) : null),
      }),
    },
    project: {
      render: editable("project", "project_id", (d) => d.project.join(", "), (d) => d.field_values.project_id ?? "", { type: "recherche", search: (q, signal) => searchProjects(q, signal), empty: "Aucun projet" }, {
        frozen: (d) => (d.field_values.several_projects ? "plusieurs projets : se répartit depuis la fiche" : null),
        label: (d) => (d.field_values.project_id ? (d.project[0] ?? null) : null),
      }),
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
    received_at: { render: editable("received_at", "received_at", (d) => day(d.received_at), (d) => d.field_values.received_at ?? "", { type: "date" }) },
    payment_method: { render: editable("payment_method", "payment_method", (d) => d.payment_method, (d) => d.field_values.payment_method, o && { type: "choix", options: o.collections }) },
    piece: { render: (d) => <Receipt row={d} recordLink={record(d)} /> },
    total_incl_vat: {
      right: true,
      render: editable(
        "total_incl_vat",
        "total_incl_vat",
        (d) => (
          <span className="flex flex-col items-end">
            <span className="font-bold text-encre">{euros(d.total_incl_vat)}</span>
            {d.contribution !== null && d.contribution > 0 && <span className="text-xs font-normal text-texte-discret">dont {euros(d.contribution)} de contribution</span>}
          </span>
        ),
        (d) => d.field_values.total_incl_vat,
        { type: "montant" },
        { frozen: severalRate },
      ),
      total: euros(list.totals.total_incl_vat),
    },
  };
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

// La fiche (`id`), son formulaire (`modifier`), ou une nouvelle recette (`id`
// nul, éventuellement la copie de `dupliquer`).
function RevenueDrawer({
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
  const query = useRevenue(id !== null && !edit ? id : null);
  const titleId = useId();
  const saved = (record: RevenueRecord, created: boolean, reconciliation?: Reconciled) => {
    const name = record.label ?? "Sans libellé";
    if (reconciliation?.done) {
      // Née d'un mouvement et rapprochée : retour au Rapprochement, sur le mouvement suivant.
      toReconciliation(`Recette « ${name} » créée et rapprochée du mouvement.`);
      return;
    }
    announce(
      reconciliation
        ? `Recette « ${name} » créée, mais le rapprochement a échoué : ${reconciliation.message}`
        : created
          ? `Recette « ${name} » créée.`
          : "Recette enregistrée.",
    );
    go({ record: String(record.id) });
  };
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {id === null || edit ? (
        <RevenueForm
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
        <RecordLoading titleId={titleId} title={title ?? "Recette"} error={query.isError ? "Impossible de charger cette recette." : null} onClose={onClose} />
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
  record_sheet: RevenueRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const dt = "text-xs text-texte-discret";
  const title = useRecordTitle();
  const sending = record.invoice?.sending;
  const secondary = `${buttonClass} border border-encre/10 bg-white text-encre`;
  return (
    <article className="flex flex-col" data-testid="fiche-recette">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {record.number && <span className="font-mono">{record.number}</span>}
          <span className={`rounded-full px-2 py-0.5 font-bold ${STATUSES[record.status.key] ?? STATUSES.draft}`}>{record.status.label}</span>
          {record.client && (
            <AppLink url={record.client.url} className={`inline-flex min-h-11 min-w-0 items-center truncate underline ${focus}`}>
              {record.client.name}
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
        <p className="m-0 mt-1 flex flex-wrap items-center gap-x-2 text-sm" data-testid="facture">
          {record.invoice ? (
            <>
              <AppLink url={record.invoice.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                {record.invoice.label}
              </AppLink>
              {sending?.status && (
                <span className="text-xs text-encre-douce">
                  {sending.channel ? `${sending.channel} : ` : ""}
                  {sending.status.label}
                </span>
              )}
            </>
          ) : (
            record.issue_invoice && (
              <AppLink url={record.issue_invoice} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                Émettre une facture
              </AppLink>
            )
          )}
          {record.peppol && <span className="rounded-md bg-fond-vide px-1.5 text-xs font-bold text-encre-douce">Reprise de Billit (Peppol)</span>}
        </p>
        <div className="mt-3 flex flex-wrap gap-2">
          <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`${buttonClass} bg-encre text-white hover:bg-encre-douce`}>
            Modifier
          </button>
          {/* v1 : une recette facturée se duplique par sa facture (un brouillon neuf). */}
          {record.links.duplicate_invoice ? (
            <AppLink url={record.links.duplicate_invoice} className={secondary}>
              Dupliquer la facture
            </AppLink>
          ) : (
            <button type="button" onClick={() => go({ record: "new", duplicate: String(record.id) })} className={secondary}>
              Dupliquer
            </button>
          )}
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
            <dt className={dt}>Date</dt>
            <dd className="m-0 tabular-nums">{day(record.date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Date d'encaissement</dt>
            <dd className="m-0 tabular-nums">{day(record.collection_date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Mode d'encaissement</dt>
            <dd className="m-0">{record.collection_mode}</dd>
          </div>
          <div>
            <dt className={dt}>Catégorie</dt>
            <dd className="m-0">{record.category ?? <Empty />}</dd>
          </div>
          {record.section && (
            <div>
              <dt className={dt}>Rubrique des comptes annuels</dt>
              <dd className="m-0">{record.section}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Pôle</dt>
            <dd className="m-0">{record.pole?.name ?? <Empty />}</dd>
          </div>
          {record.structure && (
            <div>
              <dt className={dt}>Structure</dt>
              <dd className="m-0">{record.structure}</dd>
            </div>
          )}
          <div>
            <dt className={dt}>Contribution au fonctionnement</dt>
            <dd className="m-0 tabular-nums">{record.contribution_cents ? euros(record.contribution_cents) : <Empty />}</dd>
          </div>
          {record.allocation.length > 0 && (
            <div className="col-span-2">
              <dt className={dt}>Ventilation par projet</dt>
              <dd className="m-0">{record.allocation.map((v) => `${v.project ?? "Projet retiré"} : ${euros(v.amount_cents)}`).join(" · ")}</dd>
            </div>
          )}
          {record.registrations && (
            <div className="col-span-2">
              <dt className={dt}>Recette d'inscriptions</dt>
              <dd className="m-0">Déjà comptée dans Academy par les paiements des inscriptions.</dd>
            </div>
          )}
        </dl>

        <Receipts
          record_sheet={record}
          after={record.origine_interne && !record.receipts.length ? <p className="m-0 text-sm text-encre-douce">{record.origine_interne}. Pas de justificatif attendu.</p> : undefined}
        />
        <Transactions record_sheet={record} />
        <Journal journal={record.journal} />
        <Deletion screen={SCREEN} record_sheet={record} delete_item={deleteRevenue} announce={announce} onDeleted={onDeleted} />
      </div>
    </article>
  );
}
