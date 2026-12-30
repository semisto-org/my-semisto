import { useEffect, useId, useRef, useState } from "react";
import { euros, reconciliationRefusalMessage, refusalOf, useOpenRegistrations, type TransactionToReconcile, type OpenRegistration, type OpenSession, type RegistrationPart } from "../../api/administration";
import { readAmount, toInput } from "../../lib/enteredAmount";
import { SearchableList, type Option } from "../../ui/SearchableList";
import { button as buttonClass, focus, AppLink } from "../academy/AcademyLayout";
import { field as fieldClass, labelClass, secondary as secondaryClass } from "./ExpenseForm";

// One transfer that settles several Academy registrations (Michael, 2026-12-29):
// pick the activity, check the registrations it pays. Each one checked takes its
// balance, or what is left of the transfer; amounts can be corrected. The gesture
// only leaves when the shares add up to the movement, exactly.

const LABEL = "Répartir sur des inscriptions Academy";

// A folded panel of « Ou bien »: its title, and a chevron that says it opens.
export const summary = "flex min-h-11 cursor-pointer list-none items-center justify-between gap-3 px-4 text-sm font-bold text-encre [&::-webkit-details-marker]:hidden";
export const Chevron = () => (
  <span aria-hidden="true" className="flex-none text-texte-discret transition-transform group-open:rotate-180 motion-reduce:transition-none">
    ▾
  </span>
);

// What is typed for each checked registration (participant id → text).
type Shares = Record<number, string>;

const centsOf = (text: string) => readAmount(text) ?? 0;
const totalOf = (shares: Shares) => Object.values(shares).reduce((sum, text) => sum + centsOf(text), 0);
const add = (shares: Shares, r: OpenRegistration, amount: number): Shares => {
  const left = Math.max(amount - totalOf(shares), 0);
  return { ...shares, [r.participant_id]: left > 0 ? toInput(Math.min(r.due_cents, left)) : "" };
};
// The people named in the transfer are checked beforehand.
const namedShares = (session: OpenSession | undefined, amount: number) =>
  (session?.registrations ?? []).filter((r) => r.named).reduce<Shares>((shares, r) => (totalOf(shares) < amount ? add(shares, r, amount) : shares), {});

const problemOf = (text: string, r: OpenRegistration) => {
  const cents = readAmount(text);
  if (cents === null || cents <= 0) return "Indique un montant.";
  if (cents > r.due_cents) return `Plus que les ${euros(r.due_cents)} dus.`;
  return null;
};

export function RegistrationShare({
  movement,
  sending,
  blocked,
  describedBy,
  onConfirm,
}: {
  movement: TransactionToReconcile;
  sending: boolean;
  blocked: boolean;
  describedBy?: string;
  onConfirm: (parts: RegistrationPart[]) => void;
}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const query = useOpenRegistrations(movement.id, open);
  const [sessionId, setSessionId] = useState("");
  const [shares, setShares] = useState<Shares>({});
  const amount = movement.amount_cents;
  const sessions = query.data;

  // The first answer picks the activity by itself when only one has people named in the transfer.
  const started = useRef(false);
  useEffect(() => {
    if (!sessions || started.current) return;
    started.current = true;
    const named = sessions.filter((s) => s.named_count > 0);
    if (named.length !== 1) return;
    setSessionId(String(named[0]!.id));
    setShares(namedShares(named[0], amount));
  }, [sessions, amount]);

  const session = sessions?.find((s) => String(s.id) === sessionId);
  const choose = (value: string) => {
    setSessionId(value);
    setShares(namedShares(sessions?.find((s) => String(s.id) === value), amount));
  };

  const checked = (session?.registrations ?? []).filter((r) => r.participant_id in shares);
  const total = totalOf(shares);
  const gap = amount - total;
  const ready = checked.length > 0 && gap === 0 && checked.every((r) => problemOf(shares[r.participant_id]!, r) === null);
  const confirm = () => {
    if (!ready || blocked) return;
    onConfirm(checked.map((r) => ({ participant_id: r.participant_id, amount_cents: centsOf(shares[r.participant_id]!) })));
  };

  const grouped = (sessions ?? []).some((s) => s.named_count > 0);
  const options: Option[] = [
    { valeur: "", libelle: "Choisir une activité" },
    ...(sessions ?? []).map((s) => ({ valeur: String(s.id), libelle: s.name, groupe: grouped ? (s.named_count > 0 ? "Nom reconnu dans le virement" : "Autres activités") : undefined })),
  ];

  return (
    <details className="group rounded-xl border border-encre/10" onToggle={(e) => setOpen(e.currentTarget.open)} data-testid="registration-share">
      <summary className={`${summary} ${focus}`}>
        {LABEL}
        <Chevron />
      </summary>
      <div className="flex flex-col gap-3 px-4 pb-4">
        <p className="m-0 text-xs text-encre-douce">Pour un virement qui paie une ou plusieurs places. Seules les activités avec un solde à recevoir sont proposées.</p>
        {query.isError ? (
          <div role="alert" className="flex flex-wrap items-center gap-3 text-sm text-ton-erreur">
            {reconciliationRefusalMessage(refusalOf(query.error))}
            <button type="button" onClick={() => void query.refetch()} className={secondaryClass}>
              Réessayer
            </button>
          </div>
        ) : !sessions ? (
          <p role="status" className="m-0 text-sm text-encre-douce">
            Chargement des activités…
          </p>
        ) : sessions.length === 0 ? (
          <p className="m-0 text-sm text-encre-douce">Aucune inscription n'a de solde à recevoir.</p>
        ) : (
          <SearchableList etiquette="Activité Academy" visibleLabel={labelClass} options={options} valeur={sessionId} onChoose={choose} testId="share-session" />
        )}

        {session && (
          <>
            <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 rounded-xl border border-encre/10 p-0" aria-label="Inscriptions avec un solde à recevoir">
              {session.registrations.map((r) => (
                <Row
                  key={r.participant_id}
                  registration={r}
                  text={shares[r.participant_id]}
                  errorId={`${id}-${r.participant_id}`}
                  onToggle={(on) =>
                    setShares((current) => {
                      if (on) return add(current, r, amount);
                      const { [r.participant_id]: _removed, ...rest } = current;
                      return rest;
                    })
                  }
                  onType={(text) => setShares((current) => ({ ...current, [r.participant_id]: text }))}
                />
              ))}
            </ul>
            <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
              <p role="status" className="m-0 flex flex-col text-sm text-encre" data-testid="share-total">
                <span className="font-bold tabular-nums">
                  {euros(total)} répartis sur {euros(amount)}
                </span>
                <span className={`text-xs font-bold ${gap === 0 ? "text-ton-succes" : "text-ton-attention"}`}>
                  {gap === 0 ? "Le compte est bon." : gap > 0 ? `Encore ${euros(gap)} à répartir.` : `${euros(-gap)} de trop.`}
                </span>
              </p>
              <button
                type="button"
                aria-disabled={!ready || blocked || undefined}
                aria-describedby={describedBy}
                onClick={confirm}
                className={`${buttonClass} bg-encre text-white aria-disabled:opacity-50 max-sm:w-full max-sm:justify-center`}
              >
                {sending ? "Un instant…" : "Encaisser et rapprocher"}
              </button>
            </div>
          </>
        )}
      </div>
    </details>
  );
}

function Row({ registration: r, text, errorId, onToggle, onType }: { registration: OpenRegistration; text: string | undefined; errorId: string; onToggle: (on: boolean) => void; onType: (text: string) => void }) {
  const on = text !== undefined;
  const problem = on ? problemOf(text, r) : null;
  return (
    <li className="flex flex-wrap items-center gap-x-3 gap-y-1 px-3 py-2" data-testid="share-row">
      <label className="flex min-h-11 min-w-0 flex-[1_1_13rem] cursor-pointer items-center gap-3">
        <input type="checkbox" checked={on} onChange={(e) => onToggle(e.target.checked)} className={`size-4 flex-none accent-prune ${focus}`} />
        <span className="flex min-w-0 flex-col">
          <span className="break-words text-sm font-bold text-encre">{r.name}</span>
          {r.companions.length > 0 && <span className="text-xs text-encre-douce">Paie aussi la place de {r.companions.join(", ")}</span>}
          <span className="text-xs tabular-nums text-encre-douce">
            Doit {euros(r.due_cents)}
            {r.paid_cents > 0 && ` (${euros(r.paid_cents)} déjà reçus)`}
          </span>
        </span>
      </label>
      {on && (
        <span className="flex flex-none items-center gap-2 max-sm:pl-7">
          <input
            type="text"
            inputMode="decimal"
            aria-label={`Montant pour ${r.name}`}
            aria-invalid={problem ? true : undefined}
            aria-describedby={problem ? errorId : undefined}
            value={text}
            onChange={(e) => onType(e.target.value)}
            className={`${fieldClass} max-w-32 text-right tabular-nums ${problem ? "border-alerte" : "border-filet-champ"}`}
          />
          <span aria-hidden="true" className="text-sm text-encre-douce">
            €
          </span>
        </span>
      )}
      {r.url && (
        <AppLink url={r.url} className={`ml-auto inline-flex min-h-11 flex-none items-center text-xs font-bold text-encre underline decoration-encre/30 underline-offset-2 ${focus}`}>
          Fiche<span className="sr-only"> de {r.name}</span>
        </AppLink>
      )}
      {problem && (
        <span id={errorId} className="w-full pl-7 text-xs sm:pl-0 sm:text-right font-bold text-ton-erreur">
          {problem}
        </span>
      )}
    </li>
  );
}
