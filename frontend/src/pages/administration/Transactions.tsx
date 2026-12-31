import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router";
import {
  createTransaction,
  dismissTransaction,
  saveTransactionField,
  euros,
  transactionRefusalMessage,
  editTransaction,
  refusalOf,
  deleteTransaction,
  useTransaction,
  useTransactions,
  type AccountTransaction,
  type TransactionRecord,
  type TransactionRow,
  type TransactionList,
  type Refusal,
} from "../../api/administration";
import { toInput } from "../../lib/enteredAmount";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";
import {
  RecordLoading,
  Close,
  Journal,
  Tabs,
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

// v2 : les Mouvements d'Administratif, le grand livre (v1 `administratio/transactions`).
// Tous les mouvements du hub, tous comptes confondus : les onglets du
// rapprochement, la recherche et le compte, le tableau aux colonnes choisies,
// l'entrée et la sortie en deux colonnes avec leurs totaux, sept cellules qui
// se modifient sur place. Un mouvement venu de la banque, né d'une pièce payée
// en espèces ou rapproché garde sa date, son compte et son montant. Le tiroir
// (`?record=`) est sa fiche ET son formulaire, comme en v1, avec Écarter ou
// Remettre dans la file, le journal et la suppression ; `?record=new` saisit
// un mouvement à la main.

const SCREEN: Screen = {
  base: "/administration/transactions",
  singulier: "mouvement",
  plural: "mouvements",
  Name: "Mouvement",
  search_query: "Tiers, libellé ou catégorie",
  empty: "Le grand livre se remplira au fur et à mesure des mouvements.",
  masculin: true,
};
const withIt = (params: URLSearchParams, changes: Record<string, string | null>) => withBase(SCREEN.base, params, changes);

// Pourquoi une cellule ne bouge pas, dit en texte.
const FREEZE: Record<string, string> = {
  bank: "venu de l'extrait bancaire : la date, le compte et le montant suivent la banque",
  cash_piece: "né d'une pièce payée en espèces : la date, le compte et le montant suivent la pièce",
  reconciled: "rapproché d'une pièce : défais le rapprochement pour changer la date, le compte ou le montant",
};
const freezeReason = (d: TransactionRow) => (d.fiscal_locked ? "exercice clôturé" : d.frozen ? FREEZE[d.frozen] : null);

const SOURCES: Record<string, string> = { bank: "Extrait bancaire", manual: "Saisie manuelle", cash: "Pièce en espèces" };

const DELETION_REFUSAL: Record<string, string> = {
  rapprochee: "Ce mouvement est rapproché d'une pièce : défais d'abord le rapprochement, puis supprime-le.",
  piece_especes: "Ce mouvement est né d'une pièce payée en espèces : il suit sa pièce et ne se supprime pas seul.",
  exercice_cloture: "Ce mouvement est dans un exercice clôturé : il ne se supprime plus.",
};

const sign = (cents: number) => `${cents < 0 ? "−" : "+"}${euros(Math.abs(cents))}`;
const nameOf = (d: { counterpart: string | null; memo: string | null }) => d.counterpart || d.memo || null;

export function Transactions() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const lens = useAdministrationLens();
  const query = useTransactions(params, lens === true);
  const fresh = params.get("record") === "new";
  const record = fresh ? null : Number(params.get("record")) || null;
  const t = useRecordTable<TransactionRow>({
    screen: SCREEN,
    list: query.data,
    key: "mouvements",
    recordKey: "mouvement",
    saveField: saveTransactionField,
    name: nameOf,
  });
  const cell: Cells<TransactionRow, TransactionList> = { ...t.cellule, options: query.data ?? null };

  return (
    <AdministrationFrame
      title="Mouvements"
      screen="transactions"
      lens={lens}
      query={query}
      subtitle={(l) => [l.context.fiscal_year ? `Exercice ${l.context.fiscal_year}` : "Tous les exercices", "tous comptes confondus"].join(" · ")}
      actions={() => (
        <>
          <Link
            to={withBase("/administration/coda", new URLSearchParams(), { structure_id: params.get("structure_id"), fiscal_year: params.get("fiscal_year") })}
            className={`${buttonClass} border border-encre/10 bg-white text-encre`}
          >
            Importer un extrait
          </Link>
          <Link to={withIt(params, { record: "new" })} className={`${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau mouvement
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
          <Filters list={l} />
          {l.rows.length === 0 ? (
            <EmptyState list={l} />
          ) : (
            <>
              {l.truncated && l.cap && (
                <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                  Les {l.cap.toLocaleString("fr-BE")} mouvements les plus récents sont affichés, sur {l.totals.count.toLocaleString("fr-BE")}. Affine les filtres pour voir les autres. Les totaux portent sur tout le filtre.
                </p>
              )}
              <Table<TransactionRow>
                caption="Mouvements"
                columns={l.columns}
                definitions={definitions(l, params, cell)}
                rows={l.rows}
                itemKey={(d) => d.id}
                current={record}
                labelFooter={`Total · ${l.totals.count === 1 ? "1 mouvement" : `${l.totals.count.toLocaleString("fr-BE")} mouvements`}`}
                onColumns={t.setColumns}
                onOpen={(d) => navigate(withIt(params, { record: String(d.id) }))}
                open_action={(d) => <OpenDetail to={withIt(params, { record: String(d.id) })} name={nameOf(d)} />}
              />
            </>
          )}
          {(record !== null || fresh) && (
            <TransactionDrawer
              id={record}
              list={l}
              title={l.rows.find((d) => d.id === record) ?? null}
              go={(changes) => navigate(withIt(params, changes), { replace: true })}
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

// ── Filtres et liste vide ────────────────────────────────────────────────────

// « Réinitialiser les filtres » disparaît avec eux : le focus va au champ de
// recherche, à défaut au titre de la page (comme Dépenses et Recettes).
const reinitialisation = { requested: false };

// La recherche et le compte (v1 `liste_filtres`) s'appliquent au bouton « Filtrer ».
function Filters({ list: list }: { list: TransactionList }) {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const location = useLocation();
  const f = list.filters;
  // Lu dans l'adresse, jamais dans la réponse précédente encore affichée.
  const initial = () => ({ q: params.get("q") ?? "", cash_account_id: params.get("cash_account_id") ?? "" });
  const [v, setV] = useState(initial);
  useEffect(() => setV(initial()), [location.search]); // eslint-disable-line react-hooks/exhaustive-deps
  const search = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!reinitialisation.requested || f.active) return;
    reinitialisation.requested = false;
    (search.current ?? document.querySelector<HTMLElement>("main h1"))?.focus();
  }, [f.active]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    navigate(withIt(params, { ...v, record: null }));
  };
  const balance = list.totals.credit_cents - list.totals.debit_cents;
  return (
    <form role="search" aria-label="Filtrer les mouvements" onSubmit={send} className={`${cardClass} grid gap-3 p-4 sm:grid-cols-[2fr_1fr_auto]`}>
      <label className={labelClass}>
        Recherche
        <input ref={search} type="search" value={v.q} onChange={(e) => setV({ ...v, q: e.target.value })} placeholder={SCREEN.search_query} className={`${fieldClass} border-filet-champ`} />
      </label>
      {list.accounts.length > 1 ? (
        <label className={labelClass}>
          Compte
          <select value={v.cash_account_id} onChange={(e) => setV({ ...v, cash_account_id: e.target.value })} className={`${fieldClass} border-filet-champ`}>
            <option value="">Tous les comptes</option>
            {list.accounts.map((c) => (
              <option key={c.id} value={String(c.id)}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      ) : (
        <span className="hidden sm:block" />
      )}
      <div className="flex flex-wrap items-end gap-2">
        <button type="submit" className={`${buttonClass} bg-encre text-white`}>
          Filtrer
        </button>
        {f.active && (
          <Link to={withIt(params, { q: null, cash_account_id: null, record: null })} onClick={() => (reinitialisation.requested = true)} className={`inline-flex min-h-11 items-center px-2 text-sm ${linkClass}`}>
            Réinitialiser les filtres
          </Link>
        )}
      </div>
      <p className="m-0 text-xs text-texte-discret sm:col-span-3" data-testid="resume">
        {list.totals.count === 0 ? "Aucun mouvement" : list.totals.count === 1 ? "1 mouvement" : `${list.totals.count.toLocaleString("fr-BE")} mouvements`} · solde{" "}
        <strong className="tabular-nums text-encre">{sign(balance)}</strong>
      </p>
    </form>
  );
}

function EmptyState({ list: list }: { list: TransactionList }) {
  const [params] = useSearchParams();
  return (
    <div className={`${cardClass} p-6`} data-testid="liste-vide">
      {list.none ? (
        <>
          <h2 className="m-0 text-xl font-black text-encre">Aucun mouvement</h2>
          <p className="mb-0 mt-2 text-encre-douce">{SCREEN.empty}</p>
        </>
      ) : (
        <>
          <p className="m-0 text-encre-douce">Aucun mouvement dans ce filtre.</p>
          {list.filters.active && (
            <Link to={withIt(params, { q: null, cash_account_id: null })} onClick={() => (reinitialisation.requested = true)} className={`mt-2 inline-flex min-h-11 items-center ${linkClass}`}>
              Réinitialiser les filtres
            </Link>
          )}
        </>
      )}
    </div>
  );
}

// ── Les colonnes ─────────────────────────────────────────────────────────────

function Account({ account: account }: { account: AccountTransaction | null }) {
  return account ? <span className="inline-flex rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">{account.name}</span> : null;
}

// Les sept cellules de la v1 (`champs_en_ligne`) : date, compte, tiers,
// libellé, catégorie, entrée et sortie. Une cellule que le mouvement garde
// (`edit_fields` ne la nomme pas) se lit sans se modifier, et dit pourquoi.
function definitions(list: TransactionList, params: URLSearchParams, cell: Cells<TransactionRow, TransactionList>): Record<string, DefinitionColumn<TransactionRow>> {
  const editable = editableFields<TransactionRow>(list.columns.labels, cell);
  const guard = (field: string) => (d: TransactionRow) => (d.edit_fields.includes(field) ? null : (freezeReason(d) ?? "ne se modifie pas"));
  const accounts = list.accounts.map((c) => ({ key: String(c.id), label: c.name }));
  // Entrée et sortie : la colonne dit le sens ; taper dans la colonne vide
  // retourne le mouvement. Figé, le côté vide reste muet.
  const side = (column: "credit" | "debit") => {
    const direction = column === "credit" ? "in" : "out";
    const render = editable(
      column,
      column,
      (d) =>
        d.direction === direction ? (
          <span className={`tabular-nums ${direction === "in" ? "font-bold text-encre" : "text-encre"}`}>{euros(Math.abs(d.amount_cents))}</span>
        ) : null,
      (d) => (d.direction === direction ? toInput(d.amount_cents) : ""),
      { type: "montant" },
      { frozen: guard(column) },
    );
    return (d: TransactionRow) => (d.direction !== direction && !d.edit_fields.includes(column) ? null : render(d));
  };

  return {
    date: { render: editable("date", "date", (d) => day(d.date), (d) => d.date ?? "", { type: "date" }, { frozen: guard("date") }) },
    account: {
      render: editable("account", "cash_account_id", (d) => <Account account={d.cash_account} />, (d) => String(d.cash_account_id), { type: "choix", options: accounts }, {
        frozen: guard("cash_account_id"),
      }),
    },
    counterpart: {
      render: editable(
        "counterpart",
        "counterpart",
        (d) => (
          <Link
            to={withIt(params, { record: String(d.id) })}
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
          >
            {d.counterpart || "Sans tiers"}
          </Link>
        ),
        (d) => d.counterpart ?? "",
        { type: "texte" },
        { trigger: "crayon", frozen: guard("counterpart") },
      ),
    },
    memo: { render: editable("memo", "memo", (d) => d.memo && <span className="block max-w-72 truncate text-xs text-encre-douce">{d.memo}</span>, (d) => d.memo ?? "", { type: "texte" }, { frozen: guard("memo") }) },
    category: {
      render: editable(
        "category",
        "category",
        (d) => d.category && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-prune">{d.category}</span>,
        (d) => d.category ?? "",
        { type: "texte", suggestions: list.categories },
        { frozen: guard("category") },
      ),
    },
    reconciliation: { render: (d) => <Reconciliation row={d} /> },
    source: { render: (d) => <span className="text-xs text-texte-discret">{SOURCES[d.source_kind]}</span> },
    credit: { right: true, render: side("credit"), total: euros(list.totals.credit_cents) },
    debit: { right: true, render: side("debit"), total: euros(list.totals.debit_cents) },
  };
}

// La pièce rapprochée (un lien), écarté, ou né d'une pièce en espèces. Un
// mouvement à rapprocher n'est pas signalé ici : il a son onglet.
function Reconciliation({ row: row }: { row: TransactionRow }) {
  if (row.source_kind === "cash") return <span className="rounded-full bg-tuile-ble px-1.5 py-0.5 text-xs font-bold text-ton-attention">Espèces</span>;
  const doc = row.reconciled_document;
  if (doc)
    return doc.url ? (
      <AppLink url={doc.url} className={`inline-flex min-h-11 max-w-56 items-center truncate text-xs font-bold text-ton-succes underline ${focus}`}>
        Rapproché · {doc.name || "Sans libellé"}
      </AppLink>
    ) : (
      <span className="text-xs font-bold text-ton-succes">Rapproché · {doc.name || "Sans libellé"}</span>
    );
  if (row.status === "ignored") return <span className="rounded-full bg-tuile-lavande px-1.5 py-0.5 text-xs font-bold text-encre-douce">Écarté</span>;
  return null;
}

// ── Le tiroir ────────────────────────────────────────────────────────────────

function TransactionDrawer({
  id,
  list: list,
  title: title,
  go,
  announce,
  onClose,
  onDeleted,
  return_to: back,
}: {
  id: number | null;
  list: TransactionList;
  title: TransactionRow | null;
  go: Go;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: (id: number) => void;
  return_to: () => HTMLElement | null;
}) {
  const query = useTransaction(id);
  const titleId = useId();
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      {id === null ? (
        <New list={list} titleId={titleId} go={go} announce={announce} onClose={onClose} />
      ) : query.data ? (
        <RecordView key={query.data.id} record_sheet={query.data} list={list} titleId={titleId} announce={announce} onClose={onClose} onDeleted={() => onDeleted(query.data!.id)} />
      ) : (
        <RecordLoading
          titleId={titleId}
          title={(title && nameOf(title)) ?? "Mouvement"}
          error={query.isError ? "Impossible de charger ce mouvement." : null}
          onClose={onClose}
        />
      )}
    </SideDrawer>
  );
}

type Input = { cash_account_id: string; direction: "in" | "out"; amount_euros: string; date: string; counterpart: string; memo: string; category: string };

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

// Les champs d'un mouvement (v1 `transactions/_form` et le panneau) : compte,
// sens, montant tapé en texte, date, tiers, libellé, catégorie. `bloques` :
// ceux que le mouvement garde ; `figes` : tout sauf le libellé (exercice clôturé).
function TransactionFields({
  v,
  set,
  list: list,
  blocked,
  frozen,
  refusal: refusal,
  uid,
  leading: first,
}: {
  v: Input;
  set: <K extends keyof Input>(key: K, value: Input[K]) => void;
  list: TransactionList;
  blocked: boolean;
  frozen: boolean;
  refusal: Refusal | null;
  uid: string;
  leading?: React.Ref<HTMLSelectElement>;
}) {
  const invalid = (...keys: string[]) => keys.some((c) => (refusal?.fields?.[c]?.length ?? 0) > 0);
  const aria = (...keys: string[]) => (invalid(...keys) ? { "aria-invalid": true as const, "aria-describedby": `${uid}-refus` } : {});
  const grey = "border-encre/10 disabled:bg-fond-vide disabled:text-texte-discret";
  return (
    <div className="grid gap-4 sm:grid-cols-2">
      {list.accounts.length > 1 && (
        <label className={`${labelClass} sm:col-span-2`}>
          Compte
          <select ref={first} value={v.cash_account_id} onChange={(e) => set("cash_account_id", e.target.value)} disabled={blocked} className={`${fieldClass} ${grey}`}>
            {list.accounts.map((c) => (
              <option key={c.id} value={String(c.id)}>
                {c.name}
              </option>
            ))}
          </select>
        </label>
      )}
      <label className={labelClass}>
        Sens
        <select value={v.direction} onChange={(e) => set("direction", e.target.value as Input["direction"])} disabled={blocked} className={`${fieldClass} ${grey}`}>
          <option value="in">Entrée (+)</option>
          <option value="out">Sortie (−)</option>
        </select>
      </label>
      <label className={labelClass}>
        Montant, en euros
        <input
          type="text"
          inputMode="decimal"
          autoComplete="off"
          placeholder="0,00"
          value={v.amount_euros}
          onChange={(e) => set("amount_euros", e.target.value)}
          disabled={blocked}
          className={`${fieldClass} ${grey} tabular-nums`}
          {...aria("amount_euros", "amount_cents")}
        />
      </label>
      <label className={labelClass}>
        Date
        <input type="date" value={v.date} onChange={(e) => set("date", e.target.value)} disabled={blocked} className={`${fieldClass} ${grey}`} {...aria("date")} />
      </label>
      <label className={labelClass}>
        Tiers
        <input
          value={v.counterpart}
          onChange={(e) => set("counterpart", e.target.value)}
          placeholder="ex. Fournisseur, client…"
          disabled={frozen}
          className={`${fieldClass} ${grey}`}
          {...aria("counterpart")}
        />
      </label>
      <label className={`${labelClass} sm:col-span-2`}>
        Libellé
        <textarea value={v.memo} onChange={(e) => set("memo", e.target.value)} rows={3} placeholder="Communication ou note" className={`${fieldClass} ${grey} py-2`} />
      </label>
      <label className={labelClass}>
        Catégorie
        <input value={v.category} onChange={(e) => set("category", e.target.value)} list={`${uid}-categories`} autoComplete="off" disabled={frozen} className={`${fieldClass} ${grey}`} />
        <datalist id={`${uid}-categories`}>
          {list.categories.map((c) => (
            <option key={c} value={c} />
          ))}
        </datalist>
      </label>
    </div>
  );
}

function Alert({ refusal: refusal, uid, alert: alert }: { refusal: Refusal | null; uid: string; alert: React.RefObject<HTMLDivElement | null> }) {
  return refusal ? (
    <div id={`${uid}-refus`} ref={alert} tabIndex={-1} role="alert" className="rounded-xl bg-tuile-rose px-4 py-3 text-sm font-bold text-ton-erreur focus:outline-none">
      {transactionRefusalMessage(refusal)}
    </div>
  ) : null;
}

// Nouveau mouvement, saisi à la main : la caisse d'office quand le hub n'a qu'un compte.
function New({ list: list, titleId, go, announce, onClose }: { list: TransactionList; titleId: string; go: Go; announce: (t: string) => void; onClose: () => void }) {
  const uid = useId();
  const client = useQueryClient();
  const account = list.filters.cash_account_id ?? String(list.accounts.find((c) => c.kind === "cash")?.id ?? list.accounts[0]?.id ?? "");
  const [v, setV] = useState<Input>({ cash_account_id: account, direction: "out", amount_euros: "", date: today(), counterpart: "", memo: "", category: "" });
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const alert = useRef<HTMLDivElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const set = <K extends keyof Input>(key: K, value: Input[K]) => setV((x) => ({ ...x, [key]: value }));
  useEffect(() => title.current?.focus(), []);
  useEffect(() => {
    if (refusal) alert.current?.focus();
  }, [refusal]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending(true);
    setRefusal(null);
    createTransaction({ ...v, cash_account_id: v.cash_account_id || undefined }).then(
      (tx) => {
        client.invalidateQueries({ queryKey: ["administratif", "mouvements"] });
        announce(`Mouvement « ${v.counterpart || v.memo || "Sans tiers"} » créé.`);
        go({ record: String(tx.id) });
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
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
          Nouveau mouvement
        </h2>
        <Close onClose={onClose} />
      </header>
      <form onSubmit={send} noValidate className="flex flex-col gap-5 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5" data-testid="formulaire-mouvement">
        <Alert refusal={refusal} uid={uid} alert={alert} />
        <TransactionFields v={v} set={set} list={list} blocked={false} frozen={false} refusal={refusal} uid={uid} />
        <div className="sticky bottom-0 -mx-6 flex flex-wrap gap-2 border-t border-encre/7 bg-white px-6 py-3">
          <button type="submit" aria-disabled={sending || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
            {sending ? "Enregistrement…" : "Créer le mouvement"}
          </button>
          <button type="button" onClick={onClose} className={secondaryClass}>
            Annuler
          </button>
        </div>
      </form>
    </div>
  );
}

// La fiche d'un mouvement EST son formulaire (v1 `transactions/show`).
function RecordView({
  record_sheet: record,
  list: list,
  titleId,
  announce,
  onClose,
  onDeleted,
}: {
  record_sheet: TransactionRecord;
  list: TransactionList;
  titleId: string;
  announce: (text: string) => void;
  onClose: () => void;
  onDeleted: () => void;
}) {
  const uid = useId();
  const client = useQueryClient();
  const title = useRecordTitle();
  const initial = (): Input => ({
    cash_account_id: String(record.cash_account_id),
    direction: record.direction,
    amount_euros: toInput(record.amount_cents),
    date: record.date ?? "",
    counterpart: record.counterpart ?? "",
    memo: record.memo ?? "",
    category: record.category ?? "",
  });
  const [v, setV] = useState<Input>(initial);
  const [sending, setSending] = useState<"enregistrer" | "ecarter" | null>(null);
  const [refusal, setRefusal] = useState<Refusal | null>(null);
  const [saved, setSaved] = useState(false);
  const alert = useRef<HTMLDivElement>(null);
  const action = useRef<HTMLButtonElement>(null);
  const set = <K extends keyof Input>(key: K, value: Input[K]) => {
    setSaved(false);
    setV((x) => ({ ...x, [key]: value }));
  };
  useEffect(() => {
    if (refusal) alert.current?.focus();
  }, [refusal]);

  const blocked = Boolean(record.frozen) || record.fiscal_locked;
  const reread = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["administratif", "mouvements"] }),
      client.invalidateQueries({ queryKey: ["administratif", "mouvement", record.id] }),
    ]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    setSending("enregistrer");
    setRefusal(null);
    // N'envoie que ce que le mouvement laisse changer.
    const body: Record<string, unknown> = { memo: v.memo };
    if (!record.fiscal_locked) Object.assign(body, { counterpart: v.counterpart, category: v.category });
    if (!blocked) Object.assign(body, { cash_account_id: v.cash_account_id, direction: v.direction, amount_euros: v.amount_euros, date: v.date });
    editTransaction(record.id, body).then(
      () =>
        reread().then(() => {
          setSending(null);
          // Le statut visible du formulaire l'annonce : une seule fois.
          setSaved(true);
        }),
      (err) => {
        setSending(null);
        setRefusal(refusalOf(err));
      },
    );
  };

  // Écarter (frais bancaires, virement interne…) ou remettre dans la file. Le
  // bouton change de nom sans disparaître : le focus reste dessus.
  const dismissed = record.status === "ignored";
  const canDismiss = !record.reconciled_document && record.source_kind !== "cash";
  const toggle = () => {
    if (sending) return;
    setSending("ecarter");
    setRefusal(null);
    dismissTransaction(record.id, !dismissed).then(
      () =>
        reread().then(() => {
          setSending(null);
          announce(dismissed ? "Mouvement remis dans la file à rapprocher." : "Mouvement écarté : il quitte la file à rapprocher.");
        }),
      (err) => {
        setSending(null);
        setRefusal(refusalOf(err));
      },
    );
  };

  const doc = record.reconciled_document;
  return (
    <article className="flex flex-col" data-testid="fiche-mouvement">
      <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
        <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
          <Account account={record.cash_account} />
          <span>{SOURCES[record.source_kind]}</span>
          <span className="ml-auto">
            <Close onClose={onClose} />
          </span>
        </div>
        <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
          {nameOf(record) ?? "Sans tiers"}
        </h2>
        <p className={`m-0 mt-2 text-2xl font-black tabular-nums ${record.amount_cents < 0 ? "text-encre" : "text-encre"}`}>{sign(record.amount_cents)}</p>
        <p className="m-0 mt-0.5 text-xs tabular-nums text-encre-douce">{day(record.date)}</p>
      </header>

      <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
        {record.closed_fiscal_year ? (
          <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention">Exercice clôturé ({record.closed_fiscal_year}) : seul le libellé se corrige encore.</p>
        ) : (
          record.frozen && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">Ce mouvement est {FREEZE[record.frozen]}.</p>
        )}

        <section className="flex flex-col gap-2" data-testid="rapprochement">
          <h3 className="m-0 text-sm font-black text-encre">Rapprochement</h3>
          {doc ? (
            <p className="m-0 text-sm text-encre-douce">
              Rapproché avec{" "}
              {doc.url ? (
                <AppLink url={doc.url} className={linkClass}>
                  {doc.name || "Sans libellé"}
                </AppLink>
              ) : (
                (doc.name ?? "Sans libellé")
              )}
            </p>
          ) : record.source_kind === "cash" ? (
            <p className="m-0 text-sm text-encre-douce">Né d'une pièce payée en espèces.</p>
          ) : (
            <p className="m-0 text-sm text-encre-douce">{dismissed ? "Écarté : il n'attend pas de pièce." : "À rapprocher."}</p>
          )}
          {canDismiss && (
            <button ref={action} type="button" onClick={toggle} aria-disabled={sending !== null || undefined} className={`${secondaryClass} self-start aria-disabled:opacity-50`}>
              {sending === "ecarter" ? "Un instant…" : dismissed ? "Remettre dans la file" : "Écarter"}
            </button>
          )}
        </section>

        <form onSubmit={send} noValidate className="flex flex-col gap-4" data-testid="formulaire-mouvement">
          <p role="status" className="m-0 text-sm font-bold text-ton-succes">
            {saved ? "Mouvement enregistré." : ""}
          </p>
          <Alert refusal={refusal} uid={uid} alert={alert} />
          <TransactionFields v={v} set={set} list={list} blocked={blocked} frozen={record.fiscal_locked} refusal={refusal} uid={uid} />
          <div>
            <button type="submit" aria-disabled={sending !== null || undefined} className={`inline-flex min-h-11 items-center rounded-full bg-encre px-5 text-sm font-bold text-white aria-disabled:opacity-50 ${focus}`}>
              {sending === "enregistrer" ? "Enregistrement…" : "Enregistrer"}
            </button>
          </div>
        </form>

        <Journal journal={record.journal} />
        <Deletion
          screen={SCREEN}
          record_sheet={{ id: record.id, label: nameOf(record), deletion: record.deletion }}
          delete_item={deleteTransaction}
          announce={announce}
          onDeleted={onDeleted}
          refusal={DELETION_REFUSAL}
          explanation="Le mouvement quitte le grand livre ; le journal des pièces le garde."
          reasonLabel="Motif de la suppression (mouvement saisi à la main)"
        />
      </div>
    </article>
  );
}
