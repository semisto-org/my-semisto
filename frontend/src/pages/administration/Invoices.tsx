import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros } from "../../api/administration";
import {
  saveInvoiceField,
  invoiceAction,
  deleteInvoice,
  refusalText,
  useInvoice,
  useInvoices,
  type InvoiceRecord,
  type InvoiceAction,
  type InvoiceRow,
  type InvoiceList,
} from "../../api/administrationInvoices";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { Empty } from "../../ui/Empty";
import { button as buttonClass, card as cardClass, focus } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { InvoiceForm } from "./InvoiceForm";
import {
  RecordLoading,
  Close,
  OpeningLabel,
  OpenDetail,
  withIt as withBase,
  editableFields,
  day,
  link as linkClass,
  useRecordTable,
  useRecordTitle,
  type Go,
  type Cells,
  type Screen,
  Tabs,
} from "./SharedRecords";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// La date du jour de la personne (calendrier local), pas celle de Greenwich : le soir, toISOString donnerait demain.
function localToday(): string {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

// v2 : les factures de vente d'Administratif (v1 `administratio/invoices`) : un
// tableau « façon Airtable » (colonnes choisies et ordonnées, objet et échéance
// d'un brouillon corrigés sur place, totaux en pied, sans pagination) ; la
// facture s'ouvre dans le tiroir (`?record=`), où le brouillon se modifie, et d'où
// partent les gestes d'argent. Une facture émise est immuable (numéro légal) :
// seule une note de crédit la corrige. Envoi par Peppol (Recommand) ou par
// courriel pour un particulier, ou « Marquer comme envoyée » hors My Semisto.
// L'émission, la numérotation et la TVA restent celles du serveur.

const SCREEN: Screen = {
  base: "/administration/invoices",
  singulier: "facture",
  plural: "factures",
  Name: "Facture",
  search_query: "Rechercher un client, un objet, un numéro",
  empty: "Une facture se prépare en brouillon, puis s'émet : elle reçoit alors son numéro, son PDF et sa recette.",
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);
const account = (n: number) => (n === 1 ? "1 facture" : `${n.toLocaleString("fr-BE")} factures`);

const badgeClass = "inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold ring-1 ring-inset";

export function Status({ f }: { f: Pick<InvoiceRow, "status" | "sent"> }) {
  const text = f.status === "issued" ? (f.sent ? "Envoyée" : "Émise") : "Brouillon";
  const your = f.status === "issued" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : "bg-fond-vide text-encre-douce ring-encre/10";
  return <span className={`${badgeClass} ${your}`}>{text}</span>;
}

const DELIVERY: Record<string, string> = { delivered: "Livrée", failed: "Échec de livraison", pending: "En cours de livraison" };
const CHANNELS: Record<string, string> = { peppol: "Peppol", email: "Courriel", manual: "Hors My Semisto" };

export function Invoices() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useInvoices(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const edit = params.get("mode") === "edit";
  const t = useRecordTable({ screen: SCREEN, list: query.data, key: "factures", recordKey: "facture", saveField: saveInvoiceField, name: (l) => l.title });

  return (
    <AdministrationFrame
      title="Factures"
      screen="sales_invoices"
      lens={lens}
      query={query}
      notFilter
      subtitle={() => "Les factures de vente, écrites et émises ici. Le numéro est attribué à l'émission ; la recette suit."}
      actions={() => (
        <>
          <Link to="/administration/invoice-templates" className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
            Message des factures
          </Link>
          <Link to={withIt(params, { record: "new", mode: null, revenue: null, duplicate: null })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouvelle facture
          </Link>
        </>
      )}
    >
      {(l) => {
        const cell: Cells<InvoiceRow, null> = { ...t.cellule, options: null };
        return (
          <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
            <p role="status" className="sr-only">
              {query.isPlaceholderData ? "Mise à jour de la liste…" : ""}
            </p>
            <p role="status" className="sr-only" data-testid="annonce">
              {t.announcement}
            </p>
            <Tabs screen={SCREEN} list={l} />
            <Search value={l.filters.q ?? ""} issued={l.totals.issued_ttc_cents} />
            {l.rows.length === 0 ? (
              <div className={`${cardClass} p-6`} data-testid="liste-vide">
                <h2 className="m-0 text-lg font-black text-encre">Aucune facture</h2>
                <p className="mb-0 mt-1 text-encre-douce">{l.none ? SCREEN.empty : "Aucune facture ne correspond à ce filtre."}</p>
              </div>
            ) : (
              <>
                {l.truncated && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {l.cap.toLocaleString("fr-BE")} factures les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Les totaux portent sur tout le filtre.
                  </p>
                )}
                <Table<InvoiceRow>
                  caption="Factures"
                  columns={l.columns}
                  definitions={definitions(l, params, cell)}
                  rows={l.rows}
                  itemKey={(d) => d.id}
                  current={record}
                  labelFooter={`Total · ${account(l.total)}`}
                  onColumns={t.setColumns}
                  onOpen={(d) => navigate(withIt(params, { record: String(d.id), mode: null }))}
                  open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id), mode: null })} name={d.title} />}
                />
              </>
            )}
            {(record !== null || fresh) && (
              <InvoiceDrawer
                id={record}
                edit={edit}
                revenue={params.get("revenue")}
                duplicate={params.get("duplicate")}
                title={l.rows.find((d) => d.id === record)?.label ?? null}
                go={(changes) => navigate(withIt(params, { mode: null, revenue: null, duplicate: null, ...changes }), { replace: true })}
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

// ── La recherche ─────────────────────────────────────────────────────────────

function Search({ value: value, issued }: { value: string; issued: number }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const [q, setQ] = useState(value);
  const id = useId();
  useEffect(() => setQ(value), [value]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    navigate(withIt(params, { q: q.trim() || null, record: null }));
  };
  return (
    <form role="search" aria-label="Rechercher une facture" onSubmit={send} className="flex flex-wrap items-end gap-2">
      <label htmlFor={id} className="sr-only">
        Recherche
      </label>
      <input
        id={id}
        type="search"
        value={q}
        onChange={(e) => setQ(e.target.value)}
        placeholder={SCREEN.search_query}
        className={`min-h-11 min-w-0 flex-[1_1_16rem] rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
      />
      <button type="submit" className={`${buttonClass} bg-encre text-white`}>
        Rechercher
      </button>
      {value && (
        <Link to={withIt(params, { q: null, record: null })} className={`inline-flex min-h-11 items-center px-2 text-sm ${linkClass}`}>
          Effacer la recherche
        </Link>
      )}
      <span className="ml-auto text-xs text-encre-douce">
        Émis : <strong className="tabular-nums text-encre" data-testid="total-emis">{euros(issued)}</strong>
      </span>
    </form>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

const FROZEN = "facture émise : elle ne se corrige que par une note de crédit";

function definitions(list: InvoiceList, params: URLSearchParams, cell: Cells<InvoiceRow, null>): Record<string, DefinitionColumn<InvoiceRow>> {
  const editable = editableFields<InvoiceRow>(list.columns.labels, cell);
  const record = (d: InvoiceRow) => withIt(params, { record: String(d.id), mode: null });
  const frozen = (d: InvoiceRow) => (d.status === "draft" ? null : FROZEN);
  const object = (d: InvoiceRow) => (
    <span className="flex min-w-0 max-w-[28rem] items-center gap-2">
      <span className="min-w-0 truncate">
        <OpeningLabel to={record(d)} name={d.kind === "credit_note" ? `Note de crédit · ${d.title}` : d.title} />
      </span>
    </span>
  );
  return {
    number: { render: (d) => <span className="font-mono text-xs text-encre-douce">{d.reference ?? "–"}</span> },
    date: { render: (d) => <span className="tabular-nums">{day(d.issue_date)}</span> },
    client: { render: (d) => <span className="block max-w-52 truncate">{d.buyer_name}</span> },
    title: { render: (d) => (d.status === "draft" ? editable("title", "title", object, (x) => x.title, { type: "texte" }, { trigger: "crayon" })(d) : <span title={FROZEN}>{object(d)}</span>) },
    structure: { render: (d) => d.structure?.name },
    pole: { render: (d) => d.pole?.name },
    status: { render: (d) => <Status f={d} /> },
    delivery: { render: (d) => <Delivery f={d} /> },
    due_date: { render: editable("due_date", "due_date", (d) => <span className="tabular-nums">{day(d.due_date)}</span>, (d) => d.due_date ?? "", { type: "date" }, { frozen: frozen }) },
    amount_excl_vat: {
      right: true,
      render: (d) => <span className="tabular-nums">{euros(d.kind === "credit_note" ? -d.amount_excl_vat_cents : d.amount_excl_vat_cents)}</span>,
      total: euros(list.totals.ht_cents),
    },
    total: { right: true, render: (d) => <strong className="tabular-nums">{euros(d.signed_total_incl_vat_cents)}</strong>, total: euros(list.totals.ttc_cents) },
  };
}

function Delivery({ f }: { f: InvoiceRow }) {
  if (f.delivery_channel === "manual") return <span className={`${badgeClass} bg-tuile-pousse text-ton-succes ring-ton-succes/20`}>{CHANNELS.manual}</span>;
  if (f.delivery_status) {
    const your = f.delivery_status === "delivered" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : f.delivery_status === "failed" ? "bg-tuile-rose text-ton-erreur ring-alerte/30" : "bg-fond-vide text-encre-douce ring-encre/10";
    return (
      <span className={`${badgeClass} ${your}`}>
        {CHANNELS[f.delivery_channel ?? ""] ?? f.delivery_channel} · {DELIVERY[f.delivery_status] ?? f.delivery_status}
      </span>
    );
  }
  return f.status === "issued" ? <span className="text-texte-discret">Pas encore envoyée</span> : null;
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function InvoiceDrawer({
  id,
  edit: edit,
  revenue: revenue,
  duplicate: duplicate,
  title: title,
  go,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  id: number | null;
  edit: boolean;
  revenue: string | null;
  duplicate: string | null;
  title: string | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const query = useInvoice(id);
  const titleId = useId();
  const form = id === null || (edit && query.data?.status === "draft");
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {form ? (
        <InvoiceForm
          record_sheet={id === null ? null : query.data!}
          source={{ revenue: revenue, duplicate: duplicate }}
          titleId={titleId}
          header={<Close onClose={onClose} />}
          onSaved={(fresh, created) => {
            announce(created ? "Brouillon de facture enregistré." : "Brouillon enregistré.");
            go({ record: String(fresh) });
          }}
          onCancel={() => (id === null ? onClose() : go({ record: String(id) }))}
        />
      ) : query.data ? (
        <RecordView record_sheet={query.data} titleId={titleId} go={go} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading titleId={titleId} title={title ?? "Facture"} error={query.isError ? "Impossible de charger cette facture." : null} onClose={onClose} />
      )}
    </SideDrawer>
  );
}

type Request = "issue" | "send" | "credit-note" | "supprimer" | "remove-mention" | null;

function RecordView({
  record_sheet: record,
  titleId,
  go,
  announce,
  onClose,
  onDeleted,
}: {
  record_sheet: InvoiceRecord;
  titleId: string;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const title = useRecordTitle();
  const client = useQueryClient();
  const [requested, setRequest] = useState<Request>(null);
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<string | null>(null);
  const alert = useRef<HTMLDivElement>(null);
  const opener = useRef<HTMLElement | null>(null);
  useEffect(() => {
    if (refusal) alert.current?.focus();
  }, [refusal]);
  const a = record.actions;
  const draft = record.status === "draft";
  const note = record.kind === "credit_note";
  const dt = "text-xs text-texte-discret";

  const reread = () => client.invalidateQueries({ queryKey: ["administratif"] });
  const request = (d: Request) => (e: { currentTarget: HTMLElement }) => {
    opener.current = e.currentTarget;
    setRefusal(null);
    setRequest(d);
  };
  const cancel = () => {
    setRequest(null);
    requestAnimationFrame(() => opener.current?.focus());
  };
  // Un geste d'argent : un seul à la fois ; le refus s'affiche et prend le focus.
  const perform = (action: InvoiceAction, message: string, body?: Record<string, unknown>, continuation?: (fresh: { id: number }) => void) => {
    if (sending) return;
    setSending(true);
    setRefusal(null);
    invoiceAction(record.id, action, body).then(
      (r) => {
        setSending(false);
        setRequest(null);
        announce(message);
        void reread().then(() => (continuation ? continuation(r) : title.current?.focus()));
      },
      (e) => {
        setSending(false);
        setRequest(null);
        setRefusal(refusalText(e, "Le geste n'a pas abouti. Réessaie."));
      },
    );
  };
  const remove = () => {
    if (sending) return;
    setSending(true);
    deleteInvoice(record.id).then(
      () => {
        announce("Brouillon supprimé.");
        onDeleted();
      },
      (e) => {
        setSending(false);
        setRequest(null);
        setRefusal(refusalText(e, "Le brouillon n'a pas pu être supprimé."));
      },
    );
  };

  const main = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-50`;
  const secondary = `${buttonClass} border border-encre/10 bg-white text-encre`;

  return (
    <article className="flex flex-col" data-testid="fiche-facture">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {record.reference && <span className="font-mono">{record.reference}</span>}
          <Status f={{ status: record.status, sent: !!record.sent_at }} />
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.label}
        </h2>
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(note ? -record.total_incl_vat_cents : record.total_incl_vat_cents)}</p>
        <div className="mt-3 flex flex-wrap gap-2">
          <a href={record.pdf_path} target="_blank" rel="noopener" className={secondary}>
            Voir le PDF<span className="sr-only"> (nouvel onglet)</span>
          </a>
          {a.update && (
            <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={main}>
              Modifier le brouillon
            </button>
          )}
          {a.duplicate && (
            <button type="button" onClick={() => go({ record: "new", duplicate: String(record.id) })} className={secondary}>
              Dupliquer
            </button>
          )}
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {refusal && (
          <div ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none" data-testid="refus">
            {refusal}
          </div>
        )}

        {draft && record.issue_blockers.length > 0 && (
          <div className="rounded-xl border border-warning-200 bg-warning-50 p-4 text-sm text-warning-800" data-testid="bloquants">
            <p className="m-0 font-bold">Avant d'émettre</p>
            <ul className="mb-0 mt-1 list-disc pl-5">
              {record.issue_blockers.map((b) => (
                <li key={b}>{b}</li>
              ))}
            </ul>
            {record.contact && !record.purchaser?.complete_address && (
              <button type="button" onClick={() => go({ record: String(record.id), mode: "edit" })} className={`mt-2 inline-flex min-h-11 items-center ${linkClass}`}>
                Compléter la fiche du client
              </button>
            )}
          </div>
        )}

        {draft && (
          <section aria-label="Émission" className="flex flex-col gap-2">
            {requested === "issue" ? (
              <ConfirmationOnline
                text={note ? "Émettre la note de crédit ? Elle reçoit son numéro et ne pourra plus être modifiée." : "Émettre la facture ? Elle reçoit son numéro et ne pourra plus être modifiée."}
                label={note ? "Émettre la note de crédit" : "Émettre la facture"}
                sending={sending}
                onConfirm={() => perform("issue", note ? "Note de crédit émise." : "Facture émise : son numéro est attribué, la recette est en compta.")}
                onCancel={cancel}
                testId="confirmer-emission"
              />
            ) : (
              <button type="button" disabled={!a.issue} onClick={request("issue")} className={`${main} self-start disabled:opacity-50`}>
                {note ? "Émettre la note de crédit" : "Émettre la facture"}
              </button>
            )}
          </section>
        )}

        {!draft && a.credit_note && (
          <section aria-label="Note de crédit" className="flex flex-col gap-2">
            {record.creditable_cents !== null && <p className="m-0 text-sm text-encre-douce">Reste à créditer : {euros(record.creditable_cents)}</p>}
            {requested === "credit-note" ? (
              <ConfirmationOnline
                text="Créer un brouillon de note de crédit pour cette facture ? Il reprend toutes ses lignes ; tu pourras les ajuster avant de l'émettre."
                label="Créer la note de crédit"
                sending={sending}
                onConfirm={() => perform("credit-note", "Brouillon de note de crédit créé.", undefined, (n) => go({ record: String(n.id), mode: "edit" }))}
                onCancel={cancel}
                testId="confirmer-note"
              />
            ) : (
              <button type="button" onClick={request("credit-note")} className={`${secondary} self-start`}>
                Créer une note de crédit
              </button>
            )}
          </section>
        )}

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Facturé à</h3>
          {record.buyer.name ? (
            <p className="m-0 text-sm text-encre">
              <strong>{record.buyer.name}</strong>
              <br />
              {record.buyer.street}
              <br />
              {[record.buyer.postal_code, record.buyer.city].filter(Boolean).join(" ")}
              {record.buyer.vat_number && (
                <>
                  <br />
                  <span className="text-encre-douce">{record.buyer.vat_number}</span>
                </>
              )}
            </p>
          ) : (
            <p className="m-0 text-sm text-encre-douce">Choisis un client.</p>
          )}
          {!draft && <p className="m-0 mt-1 text-xs text-encre-douce">Coordonnées figées à l'émission.</p>}
        </section>

        <dl className="m-0 grid grid-cols-2 gap-x-6 gap-y-3 text-sm">
          <div>
            <dt className={dt}>Date de la facture</dt>
            <dd className="m-0 tabular-nums">{day(record.issue_date) ?? <Empty />}</dd>
          </div>
          <div>
            <dt className={dt}>Échéance</dt>
            <dd className="m-0 tabular-nums">{day(record.due_date) ?? <Empty />}</dd>
          </div>
          {record.structure && (
            <div>
              <dt className={dt}>Émise par</dt>
              <dd className="m-0">{record.structure.name}</dd>
            </div>
          )}
          {record.pole && (
            <div>
              <dt className={dt}>Pôle</dt>
              <dd className="m-0">{record.pole.name}</dd>
            </div>
          )}
          {record.buyer_reference && (
            <div className="col-span-2">
              <dt className={dt}>Référence du client</dt>
              <dd className="m-0">{record.buyer_reference}</dd>
            </div>
          )}
          {record.structured_communication && (
            <div className="col-span-2">
              <dt className={dt}>Communication structurée</dt>
              <dd className="m-0 font-mono tabular-nums">{record.structured_communication}</dd>
            </div>
          )}
          {record.note && (
            <div className="col-span-2">
              <dt className={dt}>Note</dt>
              <dd className="m-0 whitespace-pre-line break-words">{record.note}</dd>
            </div>
          )}
        </dl>

        <section>
          <h3 className="m-0 mb-2 text-sm font-black text-encre">Lignes</h3>
          <ul className="m-0 list-none divide-y divide-encre/7 rounded-xl border border-encre/7 p-0 text-sm">
            {record.lines.map((l) =>
              l.kind === "section" ? (
                <li key={l.id} className="bg-fond-vide px-3 py-2 font-bold text-encre">
                  {l.description}
                </li>
              ) : (
                <li key={l.id} className="flex flex-wrap justify-between gap-x-3 gap-y-1 px-3 py-2">
                  <span className="min-w-0 break-words">
                    {l.kind === "advance" && <span className={`${badgeClass} mr-2 bg-tuile-lavande text-prune ring-prune/20`}>Acompte</span>}
                    {l.description}
                    <span className="block text-xs text-encre-douce">
                      {l.kind === "advance" ? "" : `${l.quantity.replace(".", ",")} × ${euros(l.unit_price_cents)} · `}TVA {l.vat_rate} %
                    </span>
                  </span>
                  <strong className="flex-none tabular-nums">{euros(l.amount_excl_vat_cents)}</strong>
                </li>
              ),
            )}
          </ul>
          <dl className="m-0 mt-3 flex flex-col gap-1 border-t border-encre/7 pt-3 text-sm tabular-nums">
            <div className="flex justify-between">
              <dt className="text-encre-douce">Total HTVA</dt>
              <dd className="m-0">{euros(record.amount_excl_vat_cents)}</dd>
            </div>
            {record.vat_breakdown.map((g) => (
              <div key={g.rate} className="flex justify-between">
                <dt className="text-encre-douce">TVA {g.rate} %</dt>
                <dd className="m-0">{euros(g.vat_cents)}</dd>
              </div>
            ))}
            <div className="flex justify-between font-bold">
              <dt>Total TVAC</dt>
              <dd className="m-0">{euros(record.total_incl_vat_cents)}</dd>
            </div>
          </dl>
        </section>

        {(record.credited_invoice || record.credit_notes.length > 0 || record.revenue) && (
          <section className="flex flex-col gap-2 text-sm">
            {record.credited_invoice && (
              <p className="m-0">
                Annule la facture :{" "}
                <Link to={`/administration/invoices?record=${record.credited_invoice.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                  {record.credited_invoice.label}
                </Link>
              </p>
            )}
            {record.credit_notes.length > 0 && (
              <div data-testid="notes-de-credit">
                <h3 className="m-0 mb-1 text-sm font-black text-encre">Notes de crédit</h3>
                <ul className="m-0 flex list-none flex-col p-0">
                  {record.credit_notes.map((n) => (
                    <li key={n.id} className="flex flex-wrap items-center justify-between gap-2">
                      <Link to={`/administration/invoices?record=${n.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                        {n.label}
                      </Link>
                      <span className="tabular-nums text-encre-douce">{n.status === "draft" ? "Brouillon" : euros(-n.total_incl_vat_cents)}</span>
                    </li>
                  ))}
                </ul>
              </div>
            )}
            {record.revenue && (
              <p className="m-0">
                Recette :{" "}
                <Link to={`/administration/revenues?record=${record.revenue.id}`} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                  {record.revenue.name}
                </Link>
                {record.revenue.received && <span className={`${badgeClass} ml-2 bg-tuile-pousse text-ton-succes ring-ton-succes/20`}>Encaissée</span>}
              </p>
            )}
          </section>
        )}

        {!draft && (
          <Sending
            record_sheet={record}
            request={requested}
            sending={sending}
            askFor={request}
            cancel={cancel}
            perform={perform}
          />
        )}

        {a.destroy && (
          <section aria-label="Suppression">
            {requested === "supprimer" ? (
              <ConfirmationOnline
                text="Supprimer ce brouillon ? Aucun numéro n'a été pris."
                label="Supprimer le brouillon"
                danger
                sending={sending}
                onConfirm={remove}
                onCancel={cancel}
                testId="confirmer-suppression"
              />
            ) : (
              <button type="button" onClick={request("supprimer")} className={`inline-flex min-h-11 items-center text-sm font-bold text-ton-erreur underline ${focus}`}>
                Supprimer le brouillon
              </button>
            )}
          </section>
        )}
      </div>
    </article>
  );
}

// ── L'envoi (Peppol ou courriel, « Marquer comme envoyée ») ─────────────────

function Sending({
  record_sheet: record,
  request: requested,
  sending: sending,
  askFor: request,
  cancel,
  perform,
}: {
  record_sheet: InvoiceRecord;
  request: Request;
  sending: boolean;
  askFor: (d: Request) => (e: { currentTarget: HTMLElement }) => void;
  cancel: () => void;
  perform: (action: InvoiceAction, message: string, body?: Record<string, unknown>) => void;
}) {
  const a = record.actions;
  const manual = record.delivery_channel === "manual";
  const sent = !!record.sent_at;
  const email = record.buyer.email.trim();
  const [date, setDate] = useState(record.sent_at ? record.sent_at.slice(0, 10) : localToday());
  const [form, setForm] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const main = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-50`;
  const secondary = `${buttonClass} border border-encre/10 bg-white text-encre`;
  const failure = record.deliveries?.map((d) => d.failure?.message).find(Boolean);
  const sendingText = record.direct_email
    ? `Envoyer la facture par courriel à ${email} ?`
    : email
      ? `Envoyer la facture au client ? Par Peppol s'il y est inscrit, sinon par courriel à ${email}.`
      : "Envoyer la facture au client par Peppol ?";
  const your = record.delivery_status === "delivered" ? "bg-tuile-pousse text-ton-succes ring-ton-succes/20" : record.delivery_status === "failed" ? "bg-tuile-rose text-ton-erreur ring-alerte/30" : "bg-fond-vide text-encre-douce ring-encre/10";

  return (
    <section aria-labelledby="envoi-titre" className="flex flex-col gap-3 rounded-xl border border-encre/7 p-4 text-sm" data-testid="envoi">
      <div className="flex items-center justify-between gap-2">
        <h3 id="envoi-titre" className="m-0 text-sm font-black text-encre">
          Envoi au client
        </h3>
        {record.delivery_status && <span className={`${badgeClass} ${your}`}>{DELIVERY[record.delivery_status] ?? record.delivery_status}</span>}
      </div>

      {manual && record.sent_at ? (
        <p className="m-0 text-encre" data-testid="envoyee-hors">
          Envoyée le {day(record.sent_at.slice(0, 10))} en dehors de My Semisto.
          {record.sent_by && <span className="block text-xs text-encre-douce">Indiqué par {record.sent_by.name}.</span>}
        </p>
      ) : sent ? (
        <div className="text-encre">
          <p className="m-0">
            Envoyée le {day(record.sent_at!.slice(0, 10))} par {CHANNELS[record.delivery_channel ?? ""] ?? record.delivery_channel}
            {record.delivery_address ? ` à ${record.delivery_address}` : ""}.
          </p>
          {record.deliveries && record.deliveries.length > 1 && (
            <ul className="mb-0 mt-2 list-none p-0 text-xs text-encre-douce">
              {record.deliveries.map((d, i) => (
                <li key={i}>
                  {CHANNELS[d.channel ?? ""] ?? d.channel} · {d.address} : {DELIVERY[d.status ?? ""] ?? d.status}
                </li>
              ))}
            </ul>
          )}
          {failure && <p className="mb-0 mt-2 text-xs text-ton-erreur">{failure}</p>}
        </div>
      ) : (
        <p className="m-0 text-encre-douce">Pas encore envoyée.</p>
      )}

      {record.delivery_error && (
        <div className="rounded-lg bg-tuile-rose px-3 py-2 text-xs text-ton-erreur" data-testid="erreur-envoi">
          <p className="m-0 font-bold">Dernière erreur d'envoi</p>
          <p className="m-0 whitespace-pre-line">{record.delivery_error}</p>
        </div>
      )}

      {record.send_blockers.length > 0 && (
        <ul className="m-0 list-disc pl-5 text-xs text-warning-800" data-testid="bloquants-envoi">
          {record.send_blockers.map((b) => (
            <li key={b}>{b}</li>
          ))}
        </ul>
      )}

      {requested === "send" ? (
        <ConfirmationOnline
          text={sendingText}
          label={sent && !manual ? "Renvoyer" : "Envoyer"}
          sending={sending}
          onConfirm={() => perform("send", record.direct_email ? "Facture envoyée par courriel." : "Facture envoyée.")}
          onCancel={cancel}
          testId="confirmer-envoi"
        />
      ) : (
        <div className="flex flex-wrap items-center gap-2">
          <button type="button" aria-disabled={!a.deliver || undefined} onClick={a.deliver ? request("send") : undefined} className={main}>
            {sent && !manual ? "Renvoyer" : "Envoyer au client"}
          </button>
          {a.mark_sent && (
            <button ref={trigger} type="button" aria-expanded={form} onClick={() => setForm((o) => !o)} className={secondary}>
              {manual ? "Changer la date" : "Marquer comme envoyée"}
            </button>
          )}
          {a.refresh_delivery && (
            <button type="button" onClick={() => perform("refresh-delivery", "Suivi de livraison actualisé.")} className={`${secondary} border-0 text-encre-douce`}>
              Actualiser le suivi
            </button>
          )}
        </div>
      )}

      {form && a.mark_sent && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            perform("mark-sent", `Facture marquée comme envoyée le ${day(date)}.`, { sent_on: date });
            setForm(false);
          }}
          className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3"
          data-testid="marquer-envoyee"
        >
          <p className="m-0 text-xs text-encre-douce">Tu l'as envoyée au client par un autre moyen (ton courriel, en main propre) : note-le ici, rien ne part.</p>
          <label className="flex flex-col gap-1 text-xs font-bold text-texte-discret">
            Date d'envoi
            <input
              type="date"
              required
              value={date}
              min={record.issue_date ?? undefined}
              max={localToday()}
              onChange={(e) => setDate(e.target.value)}
              className={`min-h-11 rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
            />
          </label>
          <div className="flex gap-2">
            <button type="submit" className={main}>
              Marquer envoyée
            </button>
            <button type="button" onClick={() => setForm(false)} className={secondary}>
              Annuler
            </button>
          </div>
        </form>
      )}

      {a.unmark_sent &&
        (requested === "remove-mention" ? (
          <ConfirmationOnline
            text="Retirer la mention « envoyée » ? La facture redevient « pas encore envoyée »."
            label="Retirer la mention"
            sending={sending}
            onConfirm={() => perform("unmark-sent", "Mention « envoyée » retirée.")}
            onCancel={cancel}
            testId="confirmer-retrait"
          />
        ) : (
          <button type="button" onClick={request("remove-mention")} className={`inline-flex min-h-11 items-center self-start text-xs font-bold text-encre-douce underline ${focus}`}>
            Retirer la mention « envoyée »
          </button>
        ))}

      <Link to="/administration/invoice-templates" className={`inline-flex min-h-11 items-center self-start text-xs ${linkClass}`}>
        Le message des factures envoyées par courriel
      </Link>
    </section>
  );
}
