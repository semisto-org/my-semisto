import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Columns } from "../../api/administration";
import {
  peppolAction,
  recordPeppol,
  usePeppolRecord,
  usePeppol,
  type CandidateExpense,
  type PeppolRecord,
  type ToProcessRow,
  type ProcessedRow,
  type PeppolList,
  type Proposal,
} from "../../api/administrationPeppol";
import { ApiError } from "../../api/client";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A11) : les factures d'achat reçues par Peppol (v1
// `administratio/peppol_invoices`). Deux vues, « À traiter » et « Traitées »,
// chacune dans le tableau d'Administratif (colonnes choisies par la personne,
// total TTC en pied) ; une facture s'ouvre dans le tiroir (`?invoice=`, un
// lien qui se partage) avec ce qu'elle dit, les dépenses proposées au
// rattachement et les gestes de la v1 : rattacher, créer la dépense, écarter,
// remettre à traiter. « Récupérer les factures Peppol » relève la boîte.
// La boîte est une file du hub : ni la structure ni l'exercice ne la filtrent.

const linkClass = `font-bold text-prune underline ${focus}`;
const accent = `${buttonClass} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondaryClass = `${buttonClass} border border-encre/10 bg-white text-encre aria-disabled:opacity-60`;

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
export const day = (iso: string | null) =>
  iso ? new Intl.DateTimeFormat("fr-BE", { day: "2-digit", month: "2-digit", year: "numeric", timeZone: "UTC" }).format(toDate(iso)) : null;

function withIt(params: URLSearchParams, changes: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changes)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/peppol${q ? `?${q}` : ""}`;
}

export function Peppol() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = usePeppol(params, lens === true);
  const invoice = Number(params.get("invoice")) || null;
  const [announcement, setAnnouncement] = useState("");
  // Après un geste qui sort la facture de la vue, le focus va à la rangée
  // voisine (lu par le tiroir à sa fermeture) ; undefined : l'ouvreur.
  const backAfter = useRef<number | null | undefined>(undefined);
  // « Remettre à traiter » depuis une rangée des Traitées : la rangée s'en va,
  // le focus va à sa voisine une fois la liste relue (sinon au titre).
  const discount = useRef<{ removed: number; target: number | null } | null>(null);
  const list = query.data;
  useEffect(() => {
    const r = discount.current;
    if (!r || !list || list.rows.some((f) => f.id === r.removed)) return;
    discount.current = null;
    rowLink(r.target)?.focus();
  }, [list]);

  const setColumns = (c: Columns) =>
    client.setQueriesData<PeppolList>({ queryKey: ["administratif", "peppol"] }, (d) => (d ? { ...d, columns: c } : d));
  const closeDrawer = () => navigate(withIt(params, { invoice: null }), { replace: true });
  const reread = () => client.invalidateQueries({ queryKey: ["administratif"] });

  return (
    <AdministrationFrame
      title="Factures Peppol"
      screen="peppol_invoices"
      lens={lens}
      query={query}
      notFilter
      actions={() => <RecordEntry announce={setAnnouncement} after={reread} />}
    >
      {(l) => (
        <div className="flex min-w-0 flex-col gap-4" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <Tabs list={l} />
          {l.rows.length === 0 ? (
            <div className={`${cardClass} p-6`} data-testid="vide">
              {l.view === "processed" ? (
                <p className="m-0 text-encre-douce">Aucune facture traitée pour l'instant.</p>
              ) : (
                <>
                  <h2 className="m-0 text-lg font-black text-encre">Rien à traiter</h2>
                  <p className="mb-0 mt-1 text-encre-douce">Les nouvelles factures d'achat arrivent ici chaque heure, ou d'un clic sur « Récupérer les factures Peppol ».</p>
                </>
              )}
            </div>
          ) : (
            <>
              {l.truncated && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.cap.toLocaleString("fr-BE")} factures les plus récentes sont affichées, sur {l.total.toLocaleString("fr-BE")}. Le total porte sur toutes.
                </p>
              )}
              {l.view === "processed" ? (
                <Table<ProcessedRow>
                  caption="Factures Peppol traitées"
                  columns={l.columns}
                  definitions={definitionsProcessed(l, params, setAnnouncement, reread, (id) => {
                    discount.current = id === null ? null : { removed: id, target: neighbourRecord(l, id) };
                  })}
                  rows={l.rows as ProcessedRow[]}
                  itemKey={(f) => f.id}
                  current={invoice}
                  labelFooter={`Total (${l.total.toLocaleString("fr-BE")})`}
                  onColumns={setColumns}
                  onOpen={(f) => navigate(withIt(params, { invoice: String(f.id) }))}
                  open_action={(f) => <Open to={withIt(params, { invoice: String(f.id) })} name={f.name} />}
                />
              ) : (
                <Table<ToProcessRow>
                  caption="Factures Peppol à traiter"
                  columns={l.columns}
                  definitions={definitionsToProcess(l, params)}
                  rows={l.rows as ToProcessRow[]}
                  itemKey={(f) => f.id}
                  current={invoice}
                  labelFooter={`Total à traiter (${l.total.toLocaleString("fr-BE")})`}
                  onColumns={setColumns}
                  onOpen={(f) => navigate(withIt(params, { invoice: String(f.id) }))}
                  open_action={(f) => <Open to={withIt(params, { invoice: String(f.id) })} name={f.supplier} />}
                />
              )}
            </>
          )}
          {invoice !== null && (
            <InvoiceDrawer
              id={invoice}
              title={rowName(l, invoice)}
              announce={setAnnouncement}
              onClose={closeDrawer}
              after={(result, output) => {
                setAnnouncement(result);
                void reread();
                if (output) {
                  backAfter.current = neighbourRecord(l, invoice);
                  closeDrawer();
                }
              }}
              goExpense={(url, message) => navigate(url.replace(/^\/app/, ""), { state: { announcement: message } })}
              return_to={() => {
                const target = backAfter.current;
                if (target === undefined) return null;
                backAfter.current = undefined;
                return rowLink(target);
              }}
            />
          )}
        </div>
      )}
    </AdministrationFrame>
  );
}

function rowName(l: PeppolList, id: number): string | null {
  const row = l.rows.find((f) => f.id === id);
  if (!row) return null;
  return "name" in row ? row.name : row.supplier;
}

function neighbourRecord(l: PeppolList, id: number): number | null {
  const i = l.rows.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (l.rows[i + 1] ?? l.rows[i - 1])?.id ?? null;
}

function rowLink(id: number | null): HTMLElement | null {
  const el = id === null ? null : document.querySelector<HTMLElement>(`tr[data-key="${id}"] [data-opens-drawer]`);
  return el ?? document.querySelector<HTMLElement>("main h1");
}

// ── « Récupérer les factures Peppol » ───────────────────────────────────────

function RecordEntry({ announce, after: after }: { announce: (t: string) => void; after: () => void }) {
  const [inProgress, setInProgress] = useState(false);
  const [error, setError] = useState("");
  const record = () => {
    if (inProgress) return;
    setInProgress(true);
    setError("");
    announce("Récupération des factures Peppol…");
    recordPeppol().then(
      (r) => {
        setInProgress(false);
        announce(r.message);
        after();
      },
      (e) => {
        setInProgress(false);
        announce("");
        const r = refusalOf(e);
        setError(r.messages.length ? r.messages.join(" ") : "La boîte Peppol n'a pas pu être relevée. Réessaie.");
      },
    );
  };
  return (
    <div className="flex flex-col items-end gap-1">
      <button type="button" onClick={record} aria-disabled={inProgress || undefined} className={accent} data-testid="relever">
        {inProgress ? "Récupération…" : "Récupérer les factures Peppol"}
      </button>
      {error && (
        <p role="alert" className="m-0 max-w-sm text-right text-sm text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// ── Onglets ─────────────────────────────────────────────────────────────────

function Tabs({ list: list }: { list: PeppolList }) {
  const [params] = useSearchParams();
  const tabs = [
    { key: "to_process", label: "À traiter", number: list.counts.to_process },
    { key: "processed", label: "Traitées", number: list.counts.processed },
  ];
  return (
    <nav aria-label="Vues des factures Peppol" className="-mx-1 overflow-x-auto px-1">
      <ul className="m-0 flex list-none gap-1 p-0">
        {tabs.map((o) => {
          const current = o.key === list.view;
          return (
            <li key={o.key} className="flex-none">
              <Link
                to={withIt(params, { view: o.key === "to_process" ? null : o.key, invoice: null })}
                aria-current={current ? "page" : undefined}
                className={`inline-flex min-h-11 items-center gap-2 whitespace-nowrap rounded-full px-3 text-[15px] no-underline ${focus} ${
                  current ? "bg-encre font-bold text-white" : "text-encre-douce hover:bg-survol-liste"
                }`}
              >
                {o.label} <span className={`text-xs tabular-nums ${current ? "text-white/80" : "text-texte-discret"}`}>{o.number}</span>
              </Link>
            </li>
          );
        })}
      </ul>
    </nav>
  );
}

// ── Les tableaux ────────────────────────────────────────────────────────────

function Open({ to, name: name }: { to: string; name: string }) {
  return (
    <Link
      to={to}
      data-opens-drawer=""
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre ${focus}`}
    >
      <svg aria-hidden="true" viewBox="0 0 24 24" className="h-4 w-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
        <rect x="3" y="3" width="18" height="18" rx="2" />
        <path d="M15 3v18" />
      </svg>
      <span className="sr-only">Ouvrir la facture « {name} »</span>
    </Link>
  );
}

const badgeClass = "rounded-full px-2 py-0.5 text-xs font-bold";

function CreditNote() {
  return <span className={`${badgeClass} ml-2 bg-tuile-ble text-ton-attention`}>Note de crédit</span>;
}

function definitionsToProcess(l: PeppolList, params: URLSearchParams): Record<string, DefinitionColumn<ToProcessRow>> {
  return {
    date: { render: (f) => day(f.date) },
    fournisseur: {
      render: (f) => (
        <>
          <Link to={withIt(params, { invoice: String(f.id) })} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            {f.supplier}
          </Link>
          {f.credit_note && <CreditNote />}
        </>
      ),
    },
    tva: { render: (f) => f.vat },
    numero: { render: (f) => f.number },
    objet: { render: (f) => f.subject },
    paiement: {
      render: (f) => <span className={`${badgeClass} ${f.payment.paid ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{f.payment.label}</span>,
    },
    pdf: { render: (f) => (f.pdf ? "Oui" : "Sans PDF") },
    ttc: { right: true, render: (f) => euros(f.ttc_cents), total: euros(l.totals.ttc_cents) },
  };
}

function definitionsProcessed(
  l: PeppolList,
  params: URLSearchParams,
  announce: (t: string) => void,
  reread: () => void,
  noteDiscount: (id: number | null) => void,
): Record<string, DefinitionColumn<ProcessedRow>> {
  return {
    date: { render: (f) => day(f.date) },
    nom: {
      render: (f) => (
        <>
          <Link to={withIt(params, { invoice: String(f.id) })} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            {f.name}
          </Link>
          {f.credit_note && <CreditNote />}
        </>
      ),
    },
    statut: { render: (f) => f.status.label },
    par: { render: (f) => f.by },
    traitee_le: { render: (f) => day(f.processed_on) },
    depense: {
      render: (f) =>
        f.expense ? (
          <AppLink url={f.expense.url} className={`inline-flex min-h-11 items-center ${linkClass}`}>
            Voir la dépense
            <span className="sr-only"> « {f.expense.name} »</span>
          </AppLink>
        ) : f.put_back ? (
          <Restore id={f.id} name={f.name} announce={announce} note={noteDiscount} after={reread} />
        ) : null,
    },
    ttc: { right: true, render: (f) => euros(f.ttc_cents), total: euros(l.totals.ttc_cents) },
  };
}

// « Remettre à traiter », depuis la rangée d'une facture écartée.
function Restore({
  id,
  name: name,
  announce,
  note,
  after: after,
}: {
  id: number;
  name: string;
  announce: (t: string) => void;
  note: (id: number | null) => void;
  after: () => void;
}) {
  const [inProgress, setInProgress] = useState(false);
  return (
    <button
      type="button"
      aria-disabled={inProgress || undefined}
      aria-label={`Remettre à traiter « ${name} »`}
      onClick={() => {
        if (inProgress) return;
        setInProgress(true);
        note(id);
        peppolAction(id, "restore").then(
          (r) => {
            announce(`${r.message} « ${name} »`);
            after();
          },
          (e) => {
            note(null);
            setInProgress(false);
            announce(refusalMessage(refusalOf(e)));
          },
        );
      }}
      className={`inline-flex min-h-11 items-center ${linkClass}`}
    >
      Remettre à traiter
    </button>
  );
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

function InvoiceDrawer({
  id,
  title: title,
  announce,
  onClose,
  after: after,
  goExpense,
  return_to: back,
}: {
  id: number;
  title: string | null;
  announce: (t: string) => void;
  onClose: () => void;
  // Le message du geste ; `sortie` : la facture quitte la vue (fermer le tiroir).
  after: (message: string, output: boolean) => void;
  goExpense: (url: string, message: string) => void;
  return_to: () => HTMLElement | null;
}) {
  const [q, setQ] = useState("");
  const query = usePeppolRecord(id, q);
  const titleId = useId();
  const notFound = query.error instanceof ApiError && query.error.status === 404;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {query.data && !notFound ? (
        <RecordView record_sheet={query.data} titleId={titleId} q={q} search={setQ} announce={announce} onClose={onClose} after={after} goExpense={goExpense} />
      ) : (
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} className="m-0 text-lg font-black text-encre">
            {title ?? "Facture Peppol"}
          </h2>
          {query.isError ? (
            <p role="alert" className="m-0">
              {notFound ? "Cette facture n'existe pas dans ce hub." : "Impossible de charger cette facture."}
            </p>
          ) : (
            <p role="status" className="m-0 text-texte-discret">
              Chargement…
            </p>
          )}
        </div>
      )}
    </SideDrawer>
  );
}

function Close({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" onClick={onClose} className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}>
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Action = "create" | "attach" | "dismiss" | "restore";

function RecordView({
  record_sheet: record,
  titleId,
  q,
  search,
  announce,
  onClose,
  after: after,
  goExpense,
}: {
  record_sheet: PeppolRecord;
  titleId: string;
  q: string;
  search: (q: string) => void;
  announce: (t: string) => void;
  onClose: () => void;
  after: (message: string, output: boolean) => void;
  goExpense: (url: string, message: string) => void;
}) {
  const client = useQueryClient();
  const title = useRef<HTMLHeadingElement>(null);
  const [inProgress, setInProgress] = useState<string | null>(null);
  const [error, setError] = useState("");
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  // Un geste à la fois ; un refus s'affiche dans le tiroir et y prend le focus.
  const act = (action: Action, key: string, body: Record<string, unknown> = {}) => {
    if (inProgress) return;
    setInProgress(key);
    setError("");
    peppolAction(record.id, action, body).then(
      (r) => {
        setInProgress(null);
        client.setQueriesData<PeppolRecord>({ queryKey: ["administratif", "peppol-fiche", record.id] }, () => r.invoice);
        if (action === "create" && r.expense) {
          // Comme la v1 : la fiche de la dépense, à compléter (pôle, catégorie).
          announce(r.message);
          void client.invalidateQueries({ queryKey: ["administratif"] });
          goExpense(`${r.expense.url}&mode=edit`, r.message);
          return;
        }
        if (action === "restore") {
          after(r.message, false);
          title.current?.focus();
          return;
        }
        after(r.message, true);
      },
      (e) => {
        setInProgress(null);
        setError(refusalMessage(refusalOf(e), "Le geste n'a pas abouti. Réessaie."));
      },
    );
  };

  const waiting = record.status.key === "pending";
  const meta = [day(record.date), record.number && `n° ${record.number}`, record.communication && `communication ${record.communication}`].filter(Boolean).join(" · ");
  return (
    <article className="flex flex-col" data-testid="fiche-peppol">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          {meta && <span className="tabular-nums">{meta}</span>}
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {record.supplier.name ?? record.name}
        </h2>
        {record.subject && <p className="m-0 mt-0.5 text-sm text-encre-douce">{record.subject}</p>}
        <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(record.ttc_cents)}</p>
        <div className="mt-2 flex flex-wrap gap-1.5">
          <span className={`${badgeClass} bg-tuile-lavande text-encre`} data-testid="statut">
            {record.status.label}
          </span>
          {record.received && <span className={`${badgeClass} bg-tuile-lavande text-prune`}>{record.received}</span>}
          {record.credit_note && <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Note de crédit</span>}
          <span className={`${badgeClass} ${record.payment.paid ? "bg-tuile-pousse text-ton-succes" : "bg-encre/7 text-encre-douce"}`}>{record.payment.label}</span>
        </div>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {error && (
          <p ref={alert} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm text-ton-erreur focus:outline-none">
            {error}
          </p>
        )}

        <dl className="m-0 grid gap-x-6 gap-y-3 rounded-xl border border-encre/7 bg-fond-vide/60 px-4 py-3.5 text-sm sm:grid-cols-2" data-testid="facture">
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">Fournisseur</dt>
            <dd className="m-0 mt-0.5 text-encre">
              <span className="font-semibold">{record.supplier.name ?? "Inconnu"}</span>
              {record.supplier.vat && <span className="block text-xs tabular-nums text-encre-douce">TVA {record.supplier.vat}</span>}
              {record.supplier.email && <span className="block break-all text-xs text-encre-douce">{record.supplier.email}</span>}
            </dd>
          </div>
          <div className="min-w-0">
            <dt className="text-xs font-bold text-texte-discret">TVA selon la facture</dt>
            <dd className="m-0 mt-0.5">
              {record.vat_groups.length > 0 ? (
                <table className="w-full text-xs tabular-nums text-encre" data-testid="groupes-tva">
                  <thead className="text-texte-discret">
                    <tr>
                      <th scope="col" className="py-0.5 text-left font-medium">
                        Taux
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        HT
                      </th>
                      <th scope="col" className="py-0.5 text-right font-medium">
                        TVA
                      </th>
                    </tr>
                  </thead>
                  <tbody>
                    {record.vat_groups.map((g, i) => (
                      <tr key={i}>
                        <td className="py-0.5">{g.rate}</td>
                        <td className="py-0.5 text-right">{euros(g.ht_cents)}</td>
                        <td className="py-0.5 text-right">{euros(g.vat_cents)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              ) : (
                <span className="text-xs tabular-nums text-encre">
                  HT {euros(record.ht_cents)} · TVA {euros(record.vat_cents)}
                </span>
              )}
            </dd>
          </div>
        </dl>

        {waiting ? (
          <>
            <section aria-labelledby={`${titleId}-rattacher`} className="flex flex-col gap-2.5" data-testid="propositions">
              <h3 id={`${titleId}-rattacher`} className="m-0 text-sm font-black text-encre">
                La dépense est déjà en compta
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La facture devient le justificatif de la dépense choisie. Au même montant TTC, la dépense prend aussi la TVA et le fournisseur de la facture.
              </p>
              {record.proposals && record.proposals.length > 0 ? (
                <ul className="m-0 flex list-none flex-col gap-2 p-0">
                  {record.proposals.map((p) => (
                    <li key={p.id}>
                      <Candidate expense={p} proposal={p} inProgress={inProgress} attach={() => act("attach", `rattacher-${p.id}`, { expense_id: p.id })} />
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="m-0 text-sm text-encre-douce">Aucune dépense sans facture au même montant, ni chez ce fournisseur.</p>
              )}
              <Search
                q={q}
                search={search}
                results={record.search_query?.q ? record.search_query.results : null}
                inProgress={inProgress}
                attach={(d) => act("attach", `rattacher-${d.id}`, { expense_id: d.id })}
              />
            </section>

            <section aria-labelledby={`${titleId}-creer`} className="flex flex-col gap-2 rounded-xl border border-dashed border-encre/10 px-4 py-3.5">
              <h3 id={`${titleId}-creer`} className="m-0 text-sm font-black text-encre">
                C'est une nouvelle dépense
              </h3>
              <p className="m-0 text-xs text-encre-douce">
                La dépense est créée aux montants et aux taux de la facture, au nom du fournisseur (créé s'il n'existe pas), avec la facture en justificatif. Tu complètes ensuite le
                pôle et la catégorie.
              </p>
              {record.creation_lock && (
                <p id={`${titleId}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
                  {record.creation_lock}
                </p>
              )}
              <div>
                <button
                  type="button"
                  onClick={() => !record.creation_lock && act("create", "create")}
                  aria-disabled={Boolean(record.creation_lock) || inProgress !== null || undefined}
                  aria-describedby={record.creation_lock ? `${titleId}-verrou` : undefined}
                  className={secondaryClass}
                >
                  {inProgress === "create" ? "Création…" : "Créer la dépense"}
                </button>
              </div>
            </section>

            <div className="flex flex-wrap items-center gap-x-3 text-sm text-encre-douce">
              <span>Déjà en compta autrement ?</span>
              <button type="button" onClick={() => act("dismiss", "dismiss")} aria-disabled={inProgress !== null || undefined} className={`inline-flex min-h-11 items-center ${linkClass}`}>
                {inProgress === "dismiss" ? "Mise à l'écart…" : "Écarter cette facture"}
              </button>
            </div>
          </>
        ) : (
          <section aria-labelledby={`${titleId}-traitement`} className="flex flex-col gap-2" data-testid="traitement">
            <h3 id={`${titleId}-traitement`} className="m-0 text-sm font-black text-encre">
              Traitement
            </h3>
            <p className="m-0 text-sm text-encre">
              {[record.status.label, record.processing?.by && `par ${record.processing.by}`, record.processing?.le && `le ${day(record.processing.le)}`].filter(Boolean).join(" ")}
            </p>
            {record.processing?.expense && (
              <AppLink url={record.processing.expense.url} className={`inline-flex min-h-11 items-center text-sm ${linkClass}`}>
                Voir la dépense « {record.processing.expense.name} »
              </AppLink>
            )}
            {record.gestures.put_back && (
              <div>
                <button type="button" onClick={() => act("restore", "restore")} aria-disabled={inProgress !== null || undefined} className={secondaryClass}>
                  {inProgress === "restore" ? "Remise…" : "Remettre à traiter"}
                </button>
              </div>
            )}
          </section>
        )}

        <section aria-labelledby={`${titleId}-pdf`} className="flex flex-col gap-2">
          <h3 id={`${titleId}-pdf`} className="m-0 text-sm font-black text-encre">
            La facture
          </h3>
          {record.pdf ? (
            <>
              <a href={record.pdf.url} target="_blank" rel="noopener" className={`inline-flex min-h-11 min-w-0 items-center break-all text-sm ${linkClass}`}>
                Ouvrir {record.pdf.name}
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
              <iframe src={record.pdf.url} title={`Facture ${record.pdf.name}`} className="hidden h-[60vh] w-full rounded-xl border border-encre/7 bg-fond-vide sm:block" />
            </>
          ) : (
            <p className="m-0 text-sm text-encre-douce">Le PDF de cette facture n'a pas été fourni.</p>
          )}
        </section>
      </div>
    </article>
  );
}

// Une dépense proposée (notée) ou trouvée par la recherche.
function Candidate({
  expense: d,
  proposal: p,
  inProgress,
  attach: attach,
}: {
  expense: CandidateExpense;
  proposal?: Proposal;
  inProgress: string | null;
  attach: () => void;
}) {
  const id = useId();
  const gap = d.gap_cents !== 0 ? `écart ${d.gap_cents > 0 ? "+" : "−"}${euros(Math.abs(d.gap_cents))}` : null;
  const details = [d.date && `${day(d.date)}${d.gap ? ` (${d.gap})` : ""}`, d.supplier, d.reference, d.status.label].filter(Boolean).join(" · ");
  return (
    <div
      className={`flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl bg-white px-4 py-3 ${p?.best ? "border-2 border-prune" : "border border-encre/10"}`}
      data-testid={p ? "proposition" : "resultat"}
    >
      <div className="flex min-w-0 flex-[1_1_14rem] flex-col gap-1">
        <AppLink url={d.url} className={`inline-flex min-h-11 min-w-0 items-center break-words text-sm ${linkClass}`}>
          {d.name}
        </AppLink>
        <span className="text-xs text-encre-douce">{details}</span>
        {p && (p.reasons.length > 0 || p.alerts.length > 0) && (
          <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
            {p.reasons.map((r) => (
              <li key={r} className={`${badgeClass} bg-tuile-pousse text-ton-succes`}>
                {r}
              </li>
            ))}
            {p.alerts.map((a) => (
              <li key={a} className={`${badgeClass} bg-tuile-ble text-ton-attention`}>
                Attention : {a}
              </li>
            ))}
          </ul>
        )}
        {d.lock && (
          <p id={`${id}-verrou`} className="m-0 text-xs font-bold text-ton-attention">
            {d.lock}
          </p>
        )}
      </div>
      <div className="flex flex-col items-end">
        <span className="text-base font-black tabular-nums text-encre">{euros(d.ttc_cents)}</span>
        {gap && <span className="text-xs font-bold text-ton-attention">{gap}</span>}
        {p && <span className="text-xs font-bold text-encre-douce">{p.level.label}</span>}
      </div>
      <button
        type="button"
        onClick={() => !d.lock && attach()}
        aria-disabled={Boolean(d.lock) || inProgress !== null || undefined}
        aria-label={`Rattacher la facture à « ${d.name} »`}
        aria-describedby={d.lock ? `${id}-verrou` : undefined}
        className={p?.best ? accent : secondaryClass}
      >
        {inProgress === `rattacher-${d.id}` ? "Rattachement…" : "Rattacher"}
      </button>
    </div>
  );
}

function Search({
  q,
  search,
  results: results,
  inProgress,
  attach: attach,
}: {
  q: string;
  search: (q: string) => void;
  results: CandidateExpense[] | null;
  inProgress: string | null;
  attach: (d: CandidateExpense) => void;
}) {
  const [text, setText] = useState(q);
  const send = (e: FormEvent) => {
    e.preventDefault();
    search(text.trim());
  };
  let content: ReactNode = null;
  if (results)
    content =
      results.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Dépenses trouvées">
          {results.map((d) => (
            <li key={d.id}>
              <Candidate expense={d} inProgress={inProgress} attach={() => attach(d)} />
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-encre-douce">Aucune dépense ne correspond.</p>
      );
  return (
    <div className="flex flex-col gap-2">
      <form role="search" aria-label="Chercher une autre dépense" onSubmit={send} className="flex flex-wrap items-end gap-2">
        <label className="flex min-w-0 flex-[1_1_12rem] flex-col gap-1 text-xs font-bold text-texte-discret">
          Chercher une autre dépense
          <input
            type="search"
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder="Nom, fournisseur, référence ou montant"
            className={`min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`}
          />
        </label>
        <button type="submit" className={secondaryClass}>
          Chercher
        </button>
      </form>
      <p role="status" className="sr-only">
        {results ? (results.length === 1 ? "1 dépense trouvée." : `${results.length} dépenses trouvées.`) : ""}
      </p>
      {content}
    </div>
  );
}
