import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import {
  useDeliverPaymentPlan,
  usePaidDueDate,
  useRemovePaymentPlan,
  useSavePaymentPlan,
  useUnmarkInstallment,
  type RegistrationDetails,
  type PaymentPlanRow,
} from "../../api/academySession";
import { readPositifAmount, toShortInput } from "../../lib/enteredAmount";
import { euros } from "./SessionHeader";

// The payment plan of one registration, in its « Encaisser » panel, after the
// v1 `participant_lists/_payment_plan`. You can:
// - read every installment and its state;
// - tick an unpaid one paid, or untick one that was ticked by hand;
// - send the plan to the person, or remove it after confirming;
// - pose or rewrite it: one row per installment (amount, date, optional
//   label), with the total against what is due.
// Amounts are read like everywhere (`readPositifAmount`, the twin of the
// server's `EnteredAmount`). The server refuses what does not read with the row
// named; the screen says it first, on that field. Rewriting a plan never
// touches what is already paid: it covers the new installments in order.

const focusRing = "focus-visible:outline-2 focus-visible:outline-prune";
const button = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline ${focusRing}`;
const secondary = `${button} border border-encre/14 bg-white text-sm text-prune aria-disabled:opacity-60`;
const input = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre aria-[invalid=true]:border-alerte ${focusRing}`;
const fieldLabel = "flex min-w-0 flex-col gap-1 text-sm font-semibold text-encre-douce";

const PILL: Record<string, string> = {
  paid: "bg-tuile-pousse text-ton-succes ring-ton-succes/20",
  overdue: "bg-tuile-rose text-ton-erreur ring-ton-erreur/15",
  partial: "bg-tuile-ble text-ton-attention ring-ton-attention/20",
  upcoming: "bg-fond-vide text-texte-discret ring-encre/10",
};

const longDay = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

const IMPERSONATION_REFUSAL = "En prise d'identité, tu regardes les paiements sans pouvoir encaisser, rembourser, envoyer un lien, relancer l'acompte ni poser, envoyer ou retirer l'échéancier au nom de la personne.";

// What the server says when it refuses, in words for the person.
export function planErrorText(e: unknown, tool = false): string {
  if (e instanceof ApiError) {
    const message = (e.details as { error?: { message?: string } } | undefined)?.error?.message;
    if (e.code === "impersonation_refused") return message || IMPERSONATION_REFUSAL;
    if (e.code === "invalid_payment_plan" && message) return message;
    if (e.code === "no_email") return "Rien n'est parti : pas d'adresse e-mail, ou l'inscription est annulée.";
    if (e.code === "no_payment_plan") return "Cette inscription n'a plus d'échéancier.";
    if (e.code === "already_paid") return "Cette échéance est déjà payée.";
    if (e.code === "not_unmarkable") return message ?? "Seul un paiement coché à la main se décoche ici.";
    if (e.code === "read_only_project") return `Tu ne fais que lire ${tool ? "cette liste" : "cette session"} : ce geste ne t'est pas ouvert.`;
  }
  return "Ça n'a pas marché : réessaie.";
}

type Row = { key: number; amount: string; dueOn: string; label: string };
type Fault = { row: number; field: "amount" | "due_on"; text: string; n: number };

export type PaymentPlanProps = {
  registration: RegistrationDetails;
  listId: number;
  reminderDays: { before: number; after: number };
  // The Academy inbox that gets a copy of the plan and its reminders (AcademyMailer::ACADEMY_INBOX).
  ccEmail: string;
  announce: (message: string) => void;
  // Puts the focus on the row's plan (its heading, or the next box to tick)
  // once the page is read again, unless the person went elsewhere meanwhile.
  focusAfterReread: (what: "plan" | "echeance", from: Element | null) => void;
  // Dans l'outil Participants d'un projet, on parle de « cette liste », pas de « cette session ».
  tool?: boolean;
};

export function PaymentPlan({ registration: r, listId, reminderDays, ccEmail, announce, focusAfterReread, tool: tool = false }: PaymentPlanProps) {
  const plan = r.schedule;
  const markPaid = usePaidDueDate(listId);
  const unmark = useUnmarkInstallment(listId);
  const deliver = useDeliverPaymentPlan(listId);
  const remove = useRemovePaymentPlan(listId);
  // Without a plan, the form is simply there; with one, it opens on demand.
  const [editing, setEditing] = useState(false);
  const showForm = !plan || editing;
  const [confirming, setConfirming] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const prefix = `plan-${r.id}`;
  const confirmQuestion = useRef<HTMLParagraphElement>(null);
  const [focusTarget, setFocusTarget] = useState<{ id: string; n: number } | null>(null);
  // Focus moves after the render that shows its target, never in the click.
  useEffect(() => {
    if (focusTarget) document.getElementById(focusTarget.id)?.focus();
  }, [focusTarget]);
  const focusAfter = (id: string) => setFocusTarget((t) => ({ id, n: (t?.n ?? 0) + 1 }));
  useEffect(() => {
    if (confirming) confirmQuestion.current?.focus();
  }, [confirming]);

  const busy = markPaid.isPending || unmark.isPending || deliver.isPending || remove.isPending;
  const mismatch = plan && r.payment.due_cents > 0 && plan.total_cents !== r.payment.due_cents;

  const act = (run: () => Promise<unknown>, said: string, what: "plan" | "echeance") => {
    if (busy) return;
    setError(null);
    const from = document.activeElement;
    run().then(
      () => {
        announce(said);
        focusAfterReread(what, from);
      },
      (e) => setError(planErrorText(e, tool)),
    );
  };

  return (
    <div className="flex flex-col gap-3 sm:col-span-2" data-testid="payment-plan">
      <div className="flex flex-col gap-1">
        <h4 id={`${prefix}-heading`} data-schedule-title tabIndex={-1} className="m-0 text-sm font-bold text-encre-douce outline-none">
          Échéancier
        </h4>
        <p className="m-0 text-xs text-texte-discret">
          {plan?.auto_direct_debit
            ? `Échéancier choisi par la personne à l'inscription : prélèvement automatique${plan.auto_direct_debit.payment_method ? ` sur ${plan.auto_direct_debit.payment_method}` : ""} le jour de chaque échéance, avec un e-mail 7 jours avant. Un prélèvement refusé est retenté 3 jours plus tard ; après 14 jours sans paiement, ${ccEmail} est prévenu.`
            : plan
            ? `Rappel automatique ${reminderDays.before} jours avant chaque échéance, puis ${reminderDays.after} jours après si rien n'est arrivé, avec copie à ${ccEmail}. Un virement rapproché en banque coche l'échéance tout seul.`
            : "La personne paie en plusieurs fois ? Pose chaque échéance (montant et date) : My Semisto prépare un lien de paiement par échéance et envoie les rappels."}
        </p>
      </div>

      {plan && (
        <>
          <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 rounded-xl border border-encre/10 bg-white p-0" aria-label={`Échéances de ${r.name}`}>
            {plan.due_dates.map((e, i) => (
              <li key={e.id} className="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-1.5 text-sm" data-testid="plan-installment">
                <span className="min-w-0 grow basis-40 text-encre-douce">{e.label ?? `Échéance ${i + 1}`}</span>
                <span className="text-texte-discret">{e.due_date ? longDay(e.due_date) : "Sans date"}</span>
                <span className="font-semibold tabular-nums text-encre">{euros(e.amount_cents)}</span>
                <span className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset ${PILL[e.state] ?? PILL.upcoming}`}>{e.state_label}</span>
                {e.direct_debit && e.direct_debit.state !== "succeeded" && !e.paid && (
                  <span
                    data-testid="plan-debit"
                    className={`inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset ${e.direct_debit.state === "failed" ? PILL.overdue : PILL.partial}`}
                  >
                    {e.direct_debit.label}
                  </span>
                )}
                {e.direct_debit?.reason && !e.paid && (
                  <span className="order-last basis-full text-xs text-texte-discret">Motif : {e.direct_debit.reason}</span>
                )}
                {e.direct_debit?.state === "processing" && !e.paid ? null : !e.paid ? (
                  <button
                    type="button"
                    data-mark-paid
                    aria-disabled={busy || undefined}
                    aria-label={`Marquer payée l'échéance de ${euros(e.amount_cents)}, ${e.label ?? `échéance ${i + 1}`}, ${e.due_date ? longDay(e.due_date) : "sans date"}`}
                    onClick={() =>
                      act(
                        () => markPaid.mutateAsync({ inscriptionId: r.id, echeanceId: e.id }),
                        `Échéance de ${euros(e.amount_cents)} marquée payée pour ${r.name}.`,
                        "echeance",
                      )
                    }
                    className={secondary}
                  >
                    Marquer payée
                  </button>
                ) : e.unmarkable ? (
                  <button
                    type="button"
                    aria-disabled={busy || undefined}
                    aria-label={`Annuler le paiement coché de ${euros(e.amount_cents)}, ${e.label ?? `échéance ${i + 1}`}, ${e.due_date ? longDay(e.due_date) : "sans date"}`}
                    onClick={() =>
                      act(
                        () => unmark.mutateAsync({ registrationId: r.id, installmentId: e.id }),
                        `Échéance de ${euros(e.amount_cents)} remise à payer pour ${r.name}.`,
                        "echeance",
                      )
                    }
                    className={`${button} text-sm text-texte-discret hover:bg-survol-liste aria-disabled:opacity-60`}
                  >
                    Annuler
                  </button>
                ) : null}
              </li>
            ))}
          </ul>
          <p className="m-0 text-xs text-texte-discret">
            Total {euros(plan.total_cents)}
            {plan.remainder_cents > 0 && <> · reste {euros(plan.remainder_cents)}</>}
          </p>
          {mismatch && (
            <p className="m-0 text-xs font-semibold text-ton-attention" data-testid="plan-total-mismatch">
              Le total de l'échéancier ({euros(plan.total_cents)}) ne correspond pas au montant dû ({euros(r.payment.due_cents)}).
            </p>
          )}

          {confirming ? (
            <div key="confirm" className="flex flex-wrap items-center gap-3 rounded-xl bg-white p-3">
              <p ref={confirmQuestion} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre outline-none">
                Retirer l'échéancier de {r.name} ? Les liens de paiement des échéances non réglées ne fonctionneront plus ; ce qui est déjà payé reste payé.
              </p>
              <button
                type="button"
                aria-disabled={busy || undefined}
                onClick={() => {
                  if (busy) return;
                  setError(null);
                  remove.mutateAsync({ registrationId: r.id }).then(
                    () => {
                      setConfirming(false);
                      setEditing(false);
                      announce(`Échéancier de ${r.name} retiré.`);
                      focusAfter(`${prefix}-heading`);
                    },
                    (e) => {
                      setConfirming(false);
                      setError(planErrorText(e, tool));
                      focusAfter(`${prefix}-remove`);
                    },
                  );
                }}
                className={`${button} bg-encre text-white aria-disabled:opacity-60`}
              >
                {remove.isPending ? "Retrait…" : "Retirer l'échéancier"}
              </button>
              <button
                type="button"
                onClick={() => {
                  setConfirming(false);
                  focusAfter(`${prefix}-remove`);
                }}
                className={`${button} text-sm text-encre-douce underline`}
              >
                Garder l'échéancier
              </button>
            </div>
          ) : (
            <div key="actions" className="flex flex-wrap items-center gap-2">
              <button
                type="button"
                aria-disabled={busy || undefined}
                onClick={() => {
                  if (busy) return;
                  setError(null);
                  deliver.mutateAsync({ registrationId: r.id }).then(
                    (res) => announce(`Échéancier envoyé à ${res.sent_to}, copie à ${ccEmail}.`),
                    (e) => setError(planErrorText(e, tool)),
                  );
                }}
                className={secondary}
              >
                {deliver.isPending ? "Envoi…" : "Envoyer l'échéancier"}
              </button>
              <button
                id={`${prefix}-edit`}
                type="button"
                aria-expanded={showForm}
                aria-controls={`${prefix}-form`}
                onClick={() => setEditing((x) => !x)}
                className={secondary}
              >
                Modifier l'échéancier
              </button>
              <button
                id={`${prefix}-remove`}
                type="button"
                onClick={() => {
                  setError(null);
                  setConfirming(true);
                }}
                aria-label={`Retirer l'échéancier de ${r.name}`}
                className={`${button} text-sm text-encre-douce hover:bg-survol-liste`}
              >
                Retirer
              </button>
            </div>
          )}
        </>
      )}

      {error && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}

      {showForm && (
        <PlanForm
          key={plan ? plan.due_dates.map((e) => `${e.id}:${e.amount_cents}`).join(",") : "new"}
          id={`${prefix}-form`}
          prefix={prefix}
          registration={r}
          listId={listId}
          autoFocus={!!plan}
          tool={tool}
          onSaved={(from) => {
            announce(`Échéancier de ${r.name} enregistré.`);
            setEditing(false);
            focusAfterReread("plan", from);
          }}
          onCancel={
            plan
              ? () => {
                  setEditing(false);
                  focusAfter(`${prefix}-edit`);
                }
              : undefined
          }
        />
      )}
    </div>
  );
}

let rowKey = 0;
const blankRow = (): Row => ({ key: ++rowKey, amount: "", dueOn: "", label: "" });

function PlanForm({
  id,
  prefix,
  registration: r,
  listId,
  autoFocus,
  tool: tool,
  onSaved,
  onCancel,
}: {
  id: string;
  prefix: string;
  registration: RegistrationDetails;
  listId: number;
  autoFocus: boolean;
  tool: boolean;
  onSaved: (from: Element | null) => void;
  onCancel?: () => void;
}) {
  const save = useSavePaymentPlan(listId);
  const plan = r.schedule;
  const [rows, setRows] = useState<Row[]>(() =>
    plan ? plan.due_dates.map((e) => ({ key: ++rowKey, amount: toShortInput(e.amount_cents), dueOn: e.due_date ?? "", label: e.label ?? "" })) : [blankRow(), blankRow()],
  );
  const [fault, setFault] = useState<Fault | null>(null);
  const [serverError, setServerError] = useState<string | null>(null);
  const errorId = useId();
  const [focusTarget, setFocusTarget] = useState<{ id: string; n: number } | null>(
    autoFocus ? { id: `${prefix}-row-0-amount`, n: 0 } : null,
  );
  useEffect(() => {
    if (focusTarget) document.getElementById(focusTarget.id)?.focus();
  }, [focusTarget]);
  const focusAfter = (target: string) => setFocusTarget((t) => ({ id: target, n: (t?.n ?? 0) + 1 }));
  const fieldId = (i: number, field: "amount" | "due_on") => `${prefix}-row-${i}-${field === "amount" ? "amount" : "due"}`;

  const update = (i: number, change: Partial<Row>) => {
    setRows((all) => all.map((row, j) => (j === i ? { ...row, ...change } : row)));
    if (fault?.row === i) setFault(null);
  };

  // The total of what reads, against what is due: said under the rows.
  const readable = rows.map((row) => readPositifAmount(row.amount));
  const total = readable.reduce<number>((sum, c) => sum + (c ?? 0), 0);
  const due = r.payment.due_cents;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    setServerError(null);
    const sent: PaymentPlanRow[] = [];
    for (const [i, row] of rows.entries()) {
      const typed = row.amount.trim() !== "" || row.dueOn !== "" || row.label.trim() !== "";
      const cents = readable[i] ?? null;
      if (typed && row.amount.trim() === "") return refuse({ row: i, field: "amount", text: `Échéance ${i + 1} : indique son montant, ou vide la ligne.` });
      if (row.amount.trim() !== "" && cents === null)
        return refuse({ row: i, field: "amount", text: `Échéance ${i + 1} : le montant ne se lit pas. Écris-le comme 120 ou 120,50, plus grand que zéro, deux décimales au plus.` });
      sent.push(cents === null ? { amount_euros: "", due_on: row.dueOn, label: row.label.trim() } : { amount_cents: cents, due_on: row.dueOn, label: row.label.trim() });
    }
    if (!sent.some((row) => row.amount_cents)) return refuse({ row: 0, field: "amount", text: "Indique au moins une échéance avec un montant." });
    setFault(null);
    const from = document.activeElement;
    save.mutate(
      { registrationId: r.id, installments: sent },
      {
        onSuccess: () => onSaved(from),
        onError: (x) => {
          const field = x instanceof ApiError ? (x.details as { error?: { field?: string } } | undefined)?.error?.field : undefined;
          const match = field?.match(/^installments\.(\d+)\.(amount|due_on)$/);
          if (match) refuse({ row: Number(match[1]), field: match[2] as "amount" | "due_on", text: planErrorText(x, tool) });
          else setServerError(planErrorText(x, tool));
        },
      },
    );
  };

  // Each refusal carries its number: the same refusal repeated is announced again.
  function refuse(f: Omit<Fault, "n">) {
    setFault((before) => ({ ...f, n: (before?.n ?? 0) + 1 }));
    focusAfter(fieldId(f.row, f.field));
  }

  const marks = (i: number, field: "amount" | "due_on") =>
    fault && fault.row === i && fault.field === field ? { "aria-invalid": true as const, "aria-describedby": errorId } : {};

  return (
    <form id={id} onSubmit={submit} noValidate aria-label={`${plan ? "Modifier" : "Poser"} l'échéancier de ${r.name}`} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-3" data-testid="plan-form">
      <ol className="m-0 flex list-none flex-col gap-3 p-0">
        {rows.map((row, i) => (
          <li key={row.key}>
            <fieldset className="m-0 flex min-w-0 flex-wrap items-end gap-2 border-0 p-0">
              <legend className="mb-1 p-0 text-xs font-bold uppercase tracking-wide text-texte-discret">Échéance {i + 1}</legend>
              <label className={`${fieldLabel} w-32`}>
                Montant (€)
                <input id={fieldId(i, "amount")} inputMode="decimal" autoComplete="off" value={row.amount} onChange={(e) => update(i, { amount: e.target.value })} className={input} {...marks(i, "amount")} />
              </label>
              <label className={`${fieldLabel} w-full sm:w-44`}>
                Date de l'échéance
                <input id={fieldId(i, "due_on")} type="date" value={row.dueOn} onChange={(e) => update(i, { dueOn: e.target.value })} className={input} {...marks(i, "due_on")} />
              </label>
              <label className={`${fieldLabel} min-w-40 grow basis-40`}>
                Libellé (facultatif)
                <input value={row.label} onChange={(e) => update(i, { label: e.target.value })} maxLength={120} className={input} />
              </label>
              {rows.length > 1 && (
                <button
                  type="button"
                  aria-label={`Retirer l'échéance ${i + 1}`}
                  onClick={() => {
                    setRows((all) => all.filter((_, j) => j !== i));
                    setFault(null);
                    focusAfter(fieldId(Math.min(i, rows.length - 2), "amount"));
                  }}
                  className={`${button} min-w-11 px-2 text-texte-discret hover:bg-survol-liste`}
                >
                  <span aria-hidden="true">×</span>
                </button>
              )}
            </fieldset>
            {fault?.row === i && (
              <p key={fault.n} id={errorId} role="alert" className="m-0 mt-1 text-sm font-semibold text-alerte">
                {fault.text}
              </p>
            )}
          </li>
        ))}
      </ol>
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="button"
          onClick={() => {
            setRows((all) => [...all, blankRow()]);
            focusAfter(fieldId(rows.length, "amount"));
          }}
          className={secondary}
        >
          <span aria-hidden="true">+</span>&nbsp;Ajouter une échéance
        </button>
        <p className="m-0 text-sm tabular-nums text-texte-discret" data-testid="plan-live-total">
          Total {euros(total)}
          {due > 0 && (total === due ? " · égal au montant dû" : ` · montant dû ${euros(due)}`)}
        </p>
      </div>
      {serverError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {serverError}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={save.isPending || undefined} className={`${button} bg-encre text-white aria-disabled:opacity-60`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer l'échéancier"}
        </button>
        {onCancel && (
          <button type="button" onClick={onCancel} className={`${button} text-sm text-encre-douce underline`}>
            Annuler
          </button>
        )}
      </div>
    </form>
  );
}
