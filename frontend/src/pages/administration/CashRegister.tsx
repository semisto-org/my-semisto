import { useCallback, useEffect, useId, useRef, useState, type FormEvent, type ReactNode, type RefObject } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { euros, refusalMessage, refusalOf, type Columns } from "../../api/administration";
import {
  transactionField,
  createTransaction,
  editTransaction,
  deleteTransaction,
  useCashRegister,
  type CashRegister as CashRegisterData,
  type Closing,
  type TransactionRow,
  type TransactionInput,
} from "../../api/administrationCashRegister";
import { readAmount, toInput } from "../../lib/enteredAmount";
import { button as buttonClass, card as cardClass, focus, AppLink } from "../academy/AcademyLayout";
import { AdministrationFrame, useAdministrationLens } from "./AdministrationLayout";
import { EditableCell, type Editor, type Value } from "./EditableCell";
import { Table, type DefinitionColumn } from "./Table";
import { SideDrawer } from "../../ui/Drawer";

// v2 (A7) : la Caisse d'Administratif (v1 `administratio/caisse`, dont la page redirige ici). UNE
// structure à la fois (pas de « Toutes »), la carte de solde (toutes les
// dates : le solde reste le solde), la saisie rapide d'un mouvement d'espèces,
// et les mouvements de l'exercice au tableau partagé, entrée et sortie en deux
// colonnes avec leurs totaux. Une cellule se corrige sur place, la ligne
// s'ouvre dans le tiroir (`?transaction=`) pour être modifiée ou supprimée.
//
// Le verrou d'exercice vient du serveur : une ligne d'un exercice clôturé ne
// propose plus que son libellé, et une saisie datée dans un exercice clôturé
// est signalée avant l'envoi (le serveur la refuserait de toute façon).

const linkClass = `font-bold text-prune underline ${focus}`;
const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre disabled:bg-fond-vide disabled:text-texte-discret ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-xs font-bold text-texte-discret";

const toDate = (iso: string) => {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};
const day = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", {
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
    timeZone: "UTC",
  }).format(toDate(iso));
const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const transactions = (n: number) => (n === 1 ? "1 mouvement" : `${n.toLocaleString("fr-BE")} mouvements`);

// L'exercice clôturé qui couvre une date, s'il y en a un.
const closingOf = (closings: Closing[], date: string) => closings.find((c) => c.from <= date && date <= c.until) ?? null;
const closingMessage = (c: Closing) => `L'exercice ${c.label} est clôturé : aucun mouvement ne s'y écrit plus. Passe la correction dans l'exercice ouvert.`;

const ORIGINS: Record<TransactionRow["source_kind"], string> = {
  manual: "Saisie",
  bank: "Banque",
  cash: "Pièce en espèces",
};
const FROZEN: Record<NonNullable<TransactionRow["frozen"]>, string> = {
  cash_piece: "Ce mouvement suit sa pièce payée en espèces : sa date, son sens et son montant changent avec elle.",
  bank: "Ce mouvement vient d'un extrait bancaire : sa date, son sens et son montant sont ceux de la banque.",
  reconciled: "Ce mouvement est rapproché : défais le rapprochement avant de changer sa date ou son montant.",
};

function withIt(params: URLSearchParams, changes: Record<string, string | null>) {
  const p = new URLSearchParams(params);
  for (const [key, value] of Object.entries(changes)) {
    if (value === null || value === "") p.delete(key);
    else p.set(key, value);
  }
  const q = p.toString();
  return `/administration/cash${q ? `?${q}` : ""}`;
}

const refusal = (e: unknown, defaultValue: string) => {
  const r = refusalOf(e);
  if (r.code === "movement_frozen") return "Ce mouvement garde sa date, son sens et son montant (banque, pièce en espèces ou rapprochement).";
  return refusalMessage(r, defaultValue);
};

export function CashRegister() {
  const [params] = useSearchParams();
  const navigate = useNavigate();
  const client = useQueryClient();
  const lens = useAdministrationLens();
  const query = useCashRegister(params, lens === true);
  const current = Number(params.get("transaction")) || null;
  const [announcement, setAnnouncement] = useState("");
  const [editing, setEditing] = useState<{ id: number; field: string } | null>(null);
  // Après une suppression, le focus va à la rangée voisine (sinon au titre).
  const backAfter = useRef<number | null | undefined>(undefined);

  const reread = () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "caisse"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);

  const cell: Cells = {
    edition: editing,
    open_action: (id, c) => setEditing({ id, field: c }),
    close: () => setEditing(null),
    save: async (m, c, column, value) => {
      setAnnouncement("");
      await transactionField(m.id, c, String(value));
      await reread();
      setAnnouncement(`Modification enregistrée (${column.toLowerCase()}) pour le mouvement du ${day(m.date)}.`);
    },
  };

  const setColumns = (c: Columns) =>
    client.setQueriesData<CashRegisterData>({ queryKey: ["administratif", "caisse"] }, (d) => (d ? { ...d, columns: c } : d));

  return (
    <AdministrationFrame
      title="Caisse"
      screen="caisse"
      structureRequired
      lens={lens}
      query={query}
      subtitle={(c) => [c.cash_register.name, c.context.fiscal_year ? `Exercice ${c.context.fiscal_year}` : "Tous les exercices"].join(" · ")}
      actions={(c) => (
        <AppLink url={c.ledger_url} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
          Voir dans le grand livre
        </AppLink>
      )}
    >
      {(c) => (
        <div className="flex min-w-0 flex-col gap-6" aria-busy={query.isPlaceholderData || undefined}>
          <p role="status" className="sr-only">
            {query.isPlaceholderData ? "Mise à jour de la caisse…" : ""}
          </p>
          <p role="status" className="sr-only" data-testid="annonce">
            {announcement}
          </p>
          <div className="grid items-start gap-6 lg:grid-cols-[minmax(0,1fr)_18rem]">
            <Input
              cash_register={c}
              onSaved={async (text) => {
                await reread();
                setAnnouncement(text);
              }}
            />
            <Balance cash_register={c} />
          </div>

          <section aria-labelledby="titre-mouvements" className="flex min-w-0 flex-col gap-3">
            <h2 id="titre-mouvements" className="m-0 text-xl font-black text-encre">
              Mouvements <span className="text-base font-bold text-texte-discret">{c.totals.number.toLocaleString("fr-BE")}</span>
            </h2>
            {c.rows.length === 0 ? (
              <div className={`${cardClass} p-6`} data-testid="liste-vide">
                <h3 className="m-0 text-lg font-black text-encre">Aucun mouvement de caisse</h3>
                <p className="mb-0 mt-2 text-encre-douce">
                  {c.period ? "Aucun mouvement sur l'exercice. " : ""}
                  Enregistre ici les entrées et sorties d'espèces du hub.
                </p>
              </div>
            ) : (
              <>
                {c.truncated && (
                  <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-ton-attention" data-testid="plafond">
                    Les {c.cap.toLocaleString("fr-BE")} mouvements les plus récents sont affichés, sur {c.totals.number.toLocaleString("fr-BE")}. Les totaux
                    portent sur tout l'exercice.
                  </p>
                )}
                <Table<TransactionRow>
                  caption={`Mouvements de ${c.cash_register.name}`}
                  columns={c.columns}
                  definitions={definitions(c, params, cell)}
                  rows={c.rows}
                  itemKey={(m) => m.id}
                  current={current}
                  labelFooter={`Total · ${transactions(c.totals.number)}`}
                  onColumns={setColumns}
                  onOpen={(m) => navigate(withIt(params, { transaction: String(m.id) }))}
                />
              </>
            )}
          </section>

          {current !== null && (
            <TransactionDrawer
              cash_register={c}
              transaction={c.rows.find((m) => m.id === current) ?? null}
              onClose={() => navigate(withIt(params, { transaction: null }), { replace: true })}
              onEdited={async (text) => {
                await reread();
                setAnnouncement(text);
              }}
              onDeleted={(m) => {
                backAfter.current = neighbourRecord(c.rows, m.id);
                client.setQueriesData<CashRegisterData>({ queryKey: ["administratif", "caisse"] }, (x) =>
                  x ? { ...x, rows: x.rows.filter((r) => r.id !== m.id) } : x,
                );
                void reread();
                setAnnouncement(`Mouvement du ${day(m.date)} supprimé.`);
                navigate(withIt(params, { transaction: null }), { replace: true });
              }}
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

// La rangée voisine (la suivante, sinon la précédente) d'un mouvement qui quitte la liste.
function neighbourRecord(rows: TransactionRow[], id: number): number | null {
  const i = rows.findIndex((r) => r.id === id);
  if (i < 0) return null;
  return (rows[i + 1] ?? rows[i - 1])?.id ?? null;
}

// Le lien d'ouverture d'une rangée, sinon le titre de l'écran.
function rowLink(id: number | null): HTMLElement | null {
  const l = id === null ? null : document.querySelector<HTMLElement>(`tr[data-key="${id}"] [data-opens-drawer]`);
  return l ?? document.querySelector<HTMLElement>("main h1");
}

// Une alerte de refus prend le focus, après le rendu qui la montre, à chaque refus.
function useAlert() {
  const ref = useRef<HTMLParagraphElement>(null);
  const [n, setN] = useState(0);
  useEffect(() => {
    if (n) ref.current?.focus();
  }, [n]);
  return [ref, () => setN((x) => x + 1)] as const;
}

// Un refus de formulaire. Le champ fautif reçoit le focus APRÈS le rendu qui
// lui donne aria-invalid et aria-describedby (un effet, pas le même tic), pour
// que le lecteur d'écran le lise avec son erreur ; et le message est dit par
// une région toujours présente, même quand le focus ne bouge pas (Entrée
// dans « Montant » avec « 12,345 »). Une espace insécable alterne pour qu'un
// même message se redise au refus suivant.
function useRefusal() {
  const [state, setState] = useState<{ el: RefObject<HTMLElement | null> | null; message: string; n: number }>({ el: null, message: "", n: 0 });
  useEffect(() => {
    if (state.el) state.el.current?.focus();
  }, [state]);
  const target = useCallback((el: RefObject<HTMLElement | null> | null, message: string) => setState((e) => ({ el, message, n: e.n + 1 })), []);
  const clear = useCallback(() => setState((e) => (e.message || e.el ? { el: null, message: "", n: e.n } : e)), []);
  const announcement = (
    <p aria-live="assertive" className="sr-only" data-testid="annonce-refus">
      {state.message ? `${state.message}${state.n % 2 ? "\u00a0" : ""}` : ""}
    </p>
  );
  return { announcement: announcement, target, clear };
}

// ── La carte de solde ───────────────────────────────────────────────────────

function Balance({ cash_register: cashRegister }: { cash_register: CashRegisterData }) {
  const s = cashRegister.balance;
  return (
    <section aria-labelledby="titre-solde" className={`${cardClass} flex flex-col gap-1 p-5`} data-testid="solde">
      <h2 id="titre-solde" className="m-0 text-sm font-bold text-texte-discret">
        {cashRegister.cash_register.name}
      </h2>
      <p className={`m-0 text-4xl font-black tabular-nums ${s.negatif ? "text-ton-erreur" : "text-encre"}`}>{euros(s.cents)}</p>
      <p className="m-0 text-sm text-texte-discret">Solde en caisse, toutes dates</p>
      {s.negatif && (
        <p className="m-0 mt-2 rounded-lg bg-tuile-rose px-3 py-2 text-xs font-bold text-ton-erreur">
          Le solde de la caisse est négatif : un mouvement a-t-il été oublié ?
        </p>
      )}
      <dl className="m-0 mt-3 flex flex-col gap-1.5 border-t border-encre/7 pt-3 text-sm">
        <div className="flex items-center justify-between gap-3">
          <dt className="text-texte-discret">Total des entrées</dt>
          <dd className="m-0 font-bold tabular-nums text-encre">{euros(s.entries)}</dd>
        </div>
        <div className="flex items-center justify-between gap-3">
          <dt className="text-texte-discret">Total des sorties</dt>
          <dd className="m-0 font-bold tabular-nums text-ton-erreur">{euros(s.exits)}</dd>
        </div>
      </dl>
    </section>
  );
}

// ── La saisie rapide ────────────────────────────────────────────────────────

type Errors = Partial<Record<"amount_euros" | "date" | "general", string>>;

function Input({ cash_register: cashRegister, onSaved }: { cash_register: CashRegisterData; onSaved: (announcement: string) => Promise<void> }) {
  const id = useId();
  const empty = {
    direction: "out" as "in" | "out",
    amount_euros: "",
    date: today(),
    counterpart: "",
    memo: "",
    category: "",
  };
  const [v, setV] = useState(empty);
  const [errors, setErrors] = useState<Errors>({});
  const [sending, setSending] = useState(false);
  const [alert, report] = useAlert();
  const { announcement, target, clear } = useRefusal();
  const amount = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const e2: Errors = {};
    const cents = readAmount(v.amount_euros);
    if (cents === null || cents <= 0) e2.amount_euros = "Indique un montant en euros, deux décimales au plus, par exemple 12,50.";
    if (!v.date) e2.date = "Indique la date du mouvement.";
    else {
      const c = closingOf(cashRegister.closings, v.date);
      if (c) e2.date = closingMessage(c);
    }
    setErrors(e2);
    if (e2.amount_euros) return target(amount, e2.amount_euros);
    if (e2.date) return target(date, e2.date);
    clear();
    setSending(true);
    try {
      await createTransaction(cashRegister.cash_register.id, v);
      setV({ ...empty, direction: v.direction, date: v.date });
      await onSaved(`Mouvement enregistré : ${v.direction === "in" ? "entrée" : "sortie"} de ${euros(cents!)} le ${day(v.date)}.`);
      target(amount, "");
    } catch (err) {
      const r = refusalOf(err);
      const message = refusal(err, "Le mouvement n'a pas pu être enregistré. Réessaie.");
      if (r.fields?.amount_euros || r.fields?.amount_cents) {
        setErrors({ amount_euros: message });
        target(amount, message);
      } else if (r.code === "fiscal_year_closed" || r.fields?.date) {
        setErrors({ date: message });
        target(date, message);
      } else {
        setErrors({ general: message });
        clear();
        report();
      }
    } finally {
      setSending(false);
    }
  };

  const help = (key: "amount_euros" | "date") =>
    errors[key] ? (
      <span id={`${id}-${key}`} className="font-normal text-alerte">
        {errors[key]}
      </span>
    ) : null;

  return (
    <form onSubmit={send} aria-labelledby={`${id}-titre`} noValidate className={`${cardClass} flex flex-col gap-3 p-5`} data-testid="saisie">
      {announcement}
      <h2 id={`${id}-titre`} className="m-0 text-base font-black text-encre">
        Enregistrer un mouvement
      </h2>
      <div className="grid gap-3 sm:grid-cols-[9rem_9rem_11rem]">
        <label className={labelClass}>
          Sens
          <select value={v.direction} onChange={(e) => setV({ ...v, direction: e.target.value as "in" | "out" })} className={fieldClass}>
            <option value="out">Sortie</option>
            <option value="in">Entrée</option>
          </select>
        </label>
        <label className={labelClass}>
          Montant (€)
          <input
            ref={amount}
            inputMode="decimal"
            autoComplete="off"
            placeholder="0,00"
            value={v.amount_euros}
            onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
            aria-invalid={!!errors.amount_euros || undefined}
            aria-describedby={errors.amount_euros ? `${id}-amount_euros` : undefined}
            className={`${fieldClass} tabular-nums`}
          />
        </label>
        <label className={labelClass}>
          Date
          <input
            ref={date}
            type="date"
            value={v.date}
            onChange={(e) => setV({ ...v, date: e.target.value })}
            aria-invalid={!!errors.date || undefined}
            aria-describedby={errors.date ? `${id}-date` : undefined}
            className={fieldClass}
          />
        </label>
      </div>
      {help("amount_euros")}
      {help("date")}
      <div className="grid gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_10rem]">
        <label className={labelClass}>
          Tiers
          <input value={v.counterpart} onChange={(e) => setV({ ...v, counterpart: e.target.value })} placeholder="Fournisseur, client…" className={fieldClass} />
        </label>
        <label className={labelClass}>
          Libellé
          <input value={v.memo} onChange={(e) => setV({ ...v, memo: e.target.value })} placeholder="Communication, note" className={fieldClass} />
        </label>
        <label className={labelClass}>
          Catégorie
          <input value={v.category} onChange={(e) => setV({ ...v, category: e.target.value })} list={`${id}-categories`} className={fieldClass} />
        </label>
      </div>
      <datalist id={`${id}-categories`}>
        {cashRegister.categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      {errors.general && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {errors.general}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {sending ? "Enregistrement…" : "Ajouter le mouvement"}
        </button>
      </div>
    </form>
  );
}

// ── Le tableau ──────────────────────────────────────────────────────────────

type Cells = {
  edition: { id: number; field: string } | null;
  open_action: (id: number, field: string) => void;
  close: () => void;
  save: (m: TransactionRow, field: string, column: string, value: Value) => Promise<unknown>;
};

function Reconciliation({ m }: { m: TransactionRow }) {
  if (m.source_kind === "cash") return <span className="rounded-full bg-tuile-ble px-2 py-0.5 text-xs font-bold text-ton-attention">Pièce en espèces</span>;
  const doc = m.reconciled_document;
  if (doc) {
    const full = doc.name || "Pièce";
    // Coupé comme la v1 (22 signes) : les colonnes Entrée et Sortie restent à l'écran.
    const name = full.length > 22 ? `${full.slice(0, 21)}…` : full;
    // Une dépense s'ouvre dans le tiroir des Dépenses v2 ; les autres pièces, à l'écran v1.
    if (doc.type === "Expense")
      return (
        <Link to={`/administration/expenses?record=${doc.id}`} className={`inline-flex min-h-11 items-center text-xs ${linkClass}`}>
          <span>
            Rapproché · <span aria-hidden="true">{name}</span>
            <span className="sr-only">{full}</span>
          </span>
        </Link>
      );
    return doc.url ? (
      <AppLink url={doc.url} className={`inline-flex min-h-11 items-center text-xs ${linkClass}`}>
        <span>
          Rapproché · <span aria-hidden="true">{name}</span>
          <span className="sr-only">{full}</span>
        </span>
      </AppLink>
    ) : (
      <span className="text-xs text-encre-douce">
        <span>
          Rapproché · <span aria-hidden="true">{name}</span>
          <span className="sr-only">{full}</span>
        </span>
      </span>
    );
  }
  if (m.status === "ignored") return <span className="rounded-full bg-encre/7 px-2 py-0.5 text-xs font-bold text-encre-douce">Écarté</span>;
  return null;
}

function definitions(c: CashRegisterData, params: URLSearchParams, cell: Cells): Record<string, DefinitionColumn<TransactionRow>> {
  // Une cellule se corrige sur place quand le serveur le permet (`edit_fields`) ;
  // sinon elle s'affiche, et le tiroir dit pourquoi.
  const editable =
    (key: string, display: (m: TransactionRow) => ReactNode, value: (m: TransactionRow) => string, editor: Editor, trigger?: "cellule" | "crayon") =>
    (m: TransactionRow) => {
      if (!m.edit_fields.includes(key)) return display(m);
      const column = c.columns.labels[key] ?? key;
      return (
        <EditableCell
          column={column}
          display={display(m)}
          value={value(m)}
          editor={editor}
          trigger={trigger}
          opened={cell.edition?.id === m.id && cell.edition.field === key}
          onOpen={() => cell.open_action(m.id, key)}
          onClose={cell.close}
          onSave={(v) => cell.save(m, key, column, v)}
        />
      );
    };
  const amount = (direction: "in" | "out") => (m: TransactionRow) =>
    m.direction === direction ? (
      <span className={`font-bold ${direction === "in" ? "text-encre" : "text-ton-erreur"}`}>{euros(Math.abs(m.amount_cents))}</span>
    ) : null;
  return {
    date: {
      render: editable(
        "date",
        (m) => day(m.date),
        (m) => m.date,
        { type: "date" },
      ),
    },
    counterpart: {
      render: editable(
        "counterpart",
        (m) => (
          <Link
            to={withIt(params, { transaction: String(m.id) })}
            data-opens-drawer=""
            className={`inline-flex min-h-11 items-center font-bold text-encre underline decoration-encre/30 underline-offset-2 hover:decoration-prune ${focus}`}
          >
            {m.counterpart || m.memo || "Sans tiers"}
          </Link>
        ),
        (m) => m.counterpart ?? "",
        { type: "texte" },
        "crayon",
      ),
    },
    memo: {
      render: editable(
        "memo",
        (m) => m.memo,
        (m) => m.memo ?? "",
        { type: "texte" },
      ),
    },
    category: {
      render: editable(
        "category",
        (m) => m.category,
        (m) => m.category ?? "",
        { type: "texte", suggestions: c.categories },
      ),
    },
    reconciliation: { render: (m) => <Reconciliation m={m} /> },
    source: { render: (m) => ORIGINS[m.source_kind] },
    credit: {
      right: true,
      render: editable("credit", amount("in"), (m) => (m.direction === "in" ? toInput(m.amount_cents) : ""), { type: "montant" }),
      total: euros(c.totals.entries),
    },
    debit: {
      right: true,
      render: editable("debit", amount("out"), (m) => (m.direction === "out" ? toInput(m.amount_cents) : ""), { type: "montant" }),
      total: euros(c.totals.exits),
    },
  };
}

// ── Le tiroir ───────────────────────────────────────────────────────────────

function Close({ onClose }: { onClose: () => void }) {
  return (
    <button
      type="button"
      onClick={onClose}
      className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-xl text-encre-douce hover:bg-survol-liste ${focus}`}
    >
      <span aria-hidden="true" className="text-xl leading-none">
        ×
      </span>
      <span className="sr-only">Fermer</span>
    </button>
  );
}

type Action = null | "modifier" | "supprimer";

function TransactionDrawer({
  cash_register: cashRegister,
  transaction: m,
  onClose,
  onEdited,
  onDeleted,
  return_to: back,
}: {
  cash_register: CashRegisterData;
  transaction: TransactionRow | null;
  onClose: () => void;
  onEdited: (announcement: string) => Promise<void>;
  onDeleted: (m: TransactionRow) => void;
  return_to: () => HTMLElement | null;
}) {
  const titleId = useId();
  const [action, setAction] = useState<Action>(null);
  const [announcement, setAnnouncement] = useState("");
  const title = useRef<HTMLHeadingElement>(null);
  const dt = "text-xs text-texte-discret";
  // Les boutons des gestes : quand un formulaire se ferme, le focus va, après
  // le rendu, à son bouton (Annuler) ou au titre (enregistré). Jamais à la page.
  const buttons = useRef<Partial<Record<"modifier" | "supprimer", HTMLButtonElement | null>>>({});
  const [renderA, setRenderA] = useState<"modifier" | "supprimer" | "titre" | null>(null);
  useEffect(() => {
    if (action !== null || renderA === null) return;
    const b = renderA === "titre" ? null : buttons.current[renderA];
    (b?.isConnected ? b : title.current)?.focus();
    setRenderA(null);
  }, [action, renderA, m]);
  const close = (target: "modifier" | "supprimer" | "titre") => {
    setAction(null);
    setRenderA(target);
  };

  if (!m)
    return (
      <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
        <div className="flex flex-col gap-3 p-6">
          <div className="flex justify-end">
            <Close onClose={onClose} />
          </div>
          <h2 id={titleId} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            Mouvement
          </h2>
          <p className="m-0 text-encre-douce">Ce mouvement n'est pas dans l'exercice affiché, ou n'existe plus.</p>
        </div>
      </SideDrawer>
    );

  const canEdit = m.edit_fields.length > 0;
  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={back}>
      <article className="flex flex-col" data-testid="fiche-mouvement">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex flex-wrap items-center gap-2 text-xs text-encre-douce">
            <span className={`rounded-full px-2 py-0.5 font-bold ${m.direction === "in" ? "bg-tuile-lavande text-prune" : "bg-tuile-ble text-ton-attention"}`}>
              {m.direction === "in" ? "Entrée" : "Sortie"}
            </span>
            <span>{day(m.date)}</span>
            <span className="ml-auto">
              <Close onClose={onClose} />
            </span>
          </div>
          <h2 id={titleId} ref={title} tabIndex={-1} className="m-0 mt-1 text-lg font-black text-encre focus:outline-none">
            {m.counterpart || m.memo || "Mouvement de caisse"}
          </h2>
          <p className="m-0 mt-2 text-2xl font-black tabular-nums text-encre">{euros(Math.abs(m.amount_cents))}</p>
          <div className="mt-3 flex flex-wrap gap-2">
            {canEdit && (
              <button
                ref={(b) => {
                  buttons.current.modifier = b;
                }}
                type="button"
                aria-expanded={action === "modifier"}
                onClick={() => (action === "modifier" ? close("modifier") : setAction("modifier"))}
                className={`${buttonClass} border border-encre/10 bg-white text-encre`}
              >
                Modifier
              </button>
            )}
            {m.deletable && (
              <button
                ref={(b) => {
                  buttons.current.supprimer = b;
                }}
                type="button"
                aria-expanded={action === "supprimer"}
                onClick={() => (action === "supprimer" ? close("supprimer") : setAction("supprimer"))}
                className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}
              >
                Supprimer
              </button>
            )}
          </div>
          <p role="status" className="m-0 mt-2 text-sm text-ton-succes empty:hidden">
            {announcement}
          </p>
        </header>

        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          {action === "modifier" && (
            <ChangeForm
              cash_register={cashRegister}
              m={m}
              onCancel={() => close("modifier")}
              onSaved={async () => {
                await onEdited(`Mouvement du ${day(m.date)} modifié.`);
                setAnnouncement("Modifications enregistrées.");
                close("titre");
              }}
            />
          )}
          {action === "supprimer" && <DeletionForm m={m} onCancel={() => close("supprimer")} onDeleted={() => onDeleted(m)} />}

          <dl className="m-0 grid gap-3 text-sm sm:grid-cols-2">
            <div>
              <dt className={dt}>Libellé</dt>
              <dd className="m-0 text-encre">{m.memo || "Aucun"}</dd>
            </div>
            <div>
              <dt className={dt}>Catégorie</dt>
              <dd className="m-0 text-encre">{m.category || "Aucune"}</dd>
            </div>
            <div>
              <dt className={dt}>Origine</dt>
              <dd className="m-0 text-encre">{ORIGINS[m.source_kind]}</dd>
            </div>
            {(m.reconciled_document || m.source_kind === "cash" || m.status === "ignored") && (
              <div>
                <dt className={dt}>Rapprochement</dt>
                <dd className="m-0">
                  <Reconciliation m={m} />
                </dd>
              </div>
            )}
          </dl>
          {m.fiscal_locked && (
            <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">
              Ce mouvement est dans un exercice clôturé : seul son libellé se modifie encore, et il ne se supprime plus.
            </p>
          )}
          {!m.fiscal_locked && m.frozen && <p className="m-0 rounded-xl bg-fond-vide px-4 py-3 text-sm text-encre-douce">{FROZEN[m.frozen]}</p>}
        </div>
      </article>
    </SideDrawer>
  );
}

function Form({ title, onSubmit, children }: { title: string; onSubmit: (e: FormEvent) => void; children: ReactNode }) {
  const ref = useRef<HTMLFormElement>(null);
  // Le formulaire ouvert reçoit le focus sur son premier champ modifiable.
  useEffect(() => ref.current?.querySelector<HTMLElement>("input:not([disabled]), select:not([disabled]), textarea")?.focus(), []);
  return (
    <form ref={ref} onSubmit={onSubmit} aria-label={title} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-fond-vide/60 p-4" noValidate>
      <h3 className="m-0 text-sm font-black text-encre">{title}</h3>
      {children}
    </form>
  );
}

function Buttons({ sending, label, onCancel }: { sending: boolean; label: string; onCancel: () => void }) {
  return (
    <div className="flex flex-wrap gap-2">
      <button type="submit" aria-disabled={sending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
        {sending ? "Enregistrement…" : label}
      </button>
      <button type="button" onClick={onCancel} className={`${buttonClass} border border-encre/10 bg-white text-encre`}>
        Annuler
      </button>
    </div>
  );
}

// La modification, comme le formulaire v1 (`transactions/_form`) : seuls les
// champs que le serveur laisse bouger sont ouverts (`edit_fields`), et seuls
// ceux qui ont changé partent.
function ChangeForm({
  cash_register: cashRegister,
  m,
  onCancel,
  onSaved,
}: {
  cash_register: CashRegisterData;
  m: TransactionRow;
  onCancel: () => void;
  onSaved: () => Promise<void>;
}) {
  const id = useId();
  const open = (key: string) => m.edit_fields.includes(key);
  const openAmount = open("credit") && open("debit");
  const initial = {
    direction: m.direction,
    amount_euros: toInput(m.amount_cents),
    date: m.date.slice(0, 10),
    counterpart: m.counterpart ?? "",
    memo: m.memo ?? "",
    category: m.category ?? "",
  };
  const [v, setV] = useState(initial);
  const [errors, setErrors] = useState<Errors>({});
  const [sending, setSending] = useState(false);
  const [alert, report] = useAlert();
  const { announcement, target, clear } = useRefusal();
  const amount = useRef<HTMLInputElement>(null);
  const date = useRef<HTMLInputElement>(null);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (sending) return;
    const e2: Errors = {};
    if (openAmount) {
      const cents = readAmount(v.amount_euros);
      if (cents === null || cents <= 0) e2.amount_euros = "Indique un montant en euros, deux décimales au plus, par exemple 12,50.";
    }
    if (open("date") && v.date !== initial.date) {
      const c = v.date ? closingOf(cashRegister.closings, v.date) : null;
      if (!v.date) e2.date = "Indique la date du mouvement.";
      else if (c) e2.date = closingMessage(c);
    }
    setErrors(e2);
    if (e2.amount_euros) return target(amount, e2.amount_euros);
    if (e2.date) return target(date, e2.date);
    clear();
    const fields: TransactionInput = {};
    if (openAmount && v.direction !== initial.direction) fields.direction = v.direction;
    if (openAmount && v.amount_euros !== initial.amount_euros) {
      fields.amount_euros = v.amount_euros;
      fields.direction = v.direction;
    }
    if (open("date") && v.date !== initial.date) fields.date = v.date;
    for (const key of ["counterpart", "memo", "category"] as const) if (open(key) && v[key] !== initial[key]) fields[key] = v[key];
    if (Object.keys(fields).length === 0) return onCancel();
    setSending(true);
    try {
      await editTransaction(m.id, fields);
      await onSaved();
    } catch (err) {
      const r = refusalOf(err);
      const message = refusal(err, "La modification n'a pas pu être enregistrée. Réessaie.");
      if (r.fields?.amount_euros || r.fields?.amount_cents) {
        setErrors({ amount_euros: message });
        target(amount, message);
      } else if (r.code === "fiscal_year_closed" || r.fields?.date) {
        setErrors({ date: message });
        target(date, message);
      } else {
        setErrors({ general: message });
        clear();
        report();
      }
      setSending(false);
    }
  };

  return (
    <Form title="Modifier le mouvement" onSubmit={send}>
      {announcement}
      <div className="grid gap-3 sm:grid-cols-3">
        <label className={labelClass}>
          Sens
          <select value={v.direction} disabled={!openAmount} onChange={(e) => setV({ ...v, direction: e.target.value as "in" | "out" })} className={fieldClass}>
            <option value="out">Sortie</option>
            <option value="in">Entrée</option>
          </select>
        </label>
        <label className={labelClass}>
          Montant (€)
          <input
            ref={amount}
            inputMode="decimal"
            autoComplete="off"
            disabled={!openAmount}
            value={v.amount_euros}
            onChange={(e) => setV({ ...v, amount_euros: e.target.value })}
            aria-invalid={!!errors.amount_euros || undefined}
            aria-describedby={errors.amount_euros ? `${id}-amount_euros` : undefined}
            className={`${fieldClass} tabular-nums`}
          />
        </label>
        <label className={labelClass}>
          Date
          <input
            ref={date}
            type="date"
            disabled={!open("date")}
            value={v.date}
            onChange={(e) => setV({ ...v, date: e.target.value })}
            aria-invalid={!!errors.date || undefined}
            aria-describedby={errors.date ? `${id}-date` : undefined}
            className={fieldClass}
          />
        </label>
      </div>
      {errors.amount_euros && (
        <span id={`${id}-amount_euros`} className="text-xs text-alerte">
          {errors.amount_euros}
        </span>
      )}
      {errors.date && (
        <span id={`${id}-date`} className="text-xs text-alerte">
          {errors.date}
        </span>
      )}
      <label className={labelClass}>
        Tiers
        <input value={v.counterpart} disabled={!open("counterpart")} onChange={(e) => setV({ ...v, counterpart: e.target.value })} className={fieldClass} />
      </label>
      <label className={labelClass}>
        Libellé
        <input value={v.memo} disabled={!open("memo")} onChange={(e) => setV({ ...v, memo: e.target.value })} className={fieldClass} />
      </label>
      <label className={labelClass}>
        Catégorie
        <input
          value={v.category}
          disabled={!open("category")}
          onChange={(e) => setV({ ...v, category: e.target.value })}
          list={`${id}-categories`}
          className={fieldClass}
        />
      </label>
      <datalist id={`${id}-categories`}>
        {cashRegister.categories.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      {errors.general && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {errors.general}
        </p>
      )}
      <Buttons sending={sending} label="Enregistrer" onCancel={onCancel} />
    </Form>
  );
}

// La suppression, comme la v1 : un mouvement saisi à la main se supprime avec
// un motif, gardé au journal des pièces ; rapproché, né d'une pièce ou dans
// un exercice clôturé, il ne se supprime pas (le bouton n'est pas offert).
const MISSING_REASON = "Indique le motif de la suppression : le journal des pièces le garde avec le mouvement.";

function DeletionForm({ m, onCancel, onDeleted }: { m: TransactionRow; onCancel: () => void; onDeleted: () => void }) {
  const id = useId();
  const [reason, setReason] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [missing, setMissing] = useState(false);
  const [sending, setSending] = useState(false);
  const [alert, report] = useAlert();
  const { announcement, target, clear } = useRefusal();
  const reasonField = useRef<HTMLTextAreaElement>(null);
  return (
    <Form
      title="Supprimer le mouvement"
      onSubmit={(e) => {
        e.preventDefault();
        if (sending) return;
        if (!reason.trim()) {
          setMissing(true);
          target(reasonField, MISSING_REASON);
          return;
        }
        clear();
        setSending(true);
        setError(null);
        deleteTransaction(m.id, reason.trim()).then(onDeleted, (err) => {
          setError(refusal(err, "Le mouvement n'a pas pu être supprimé. Réessaie."));
          report();
          setSending(false);
        });
      }}
    >
      {announcement}
      <p className="m-0 text-sm text-encre-douce">Le mouvement quitte la caisse mais reste au journal des pièces, avec le motif donné ici.</p>
      <label className={labelClass}>
        Motif de la suppression
        <textarea
          ref={reasonField}
          value={reason}
          onChange={(e) => setReason(e.target.value)}
          rows={2}
          required
          aria-invalid={missing || undefined}
          aria-describedby={missing ? `${id}-motif` : undefined}
          className={`${fieldClass} py-2`}
        />
        {missing && (
          <span id={`${id}-motif`} className="font-normal text-alerte">
            {MISSING_REASON}
          </span>
        )}
      </label>
      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-alerte focus:outline-none">
          {error}
        </p>
      )}
      <Buttons sending={sending} label="Supprimer définitivement" onCancel={onCancel} />
    </Form>
  );
}
