import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useSemosTransferForm, useSendSemos, type SemosRecipient, type SemosTransferForm } from "../../api/mySemosTransfer";
import { useAnnouncer } from "../../lib/announce";
import { readPositifAmount } from "../../lib/enteredAmount";
import { amount as amountText } from "../../lib/semos";
import { Breadcrumb } from "../../ui/Navigation";

// « Envoyer des Semos » v2, d'après l'écran My Semisto
// (app/views/my_semisto/semos_transfers/new.html.erb) : payer un autre membre
// pour un service lié aux plantes. À qui (les membres de l'annuaire au
// portefeuille ouvert), combien, pour quoi, et la case qui confirme que l'envoi
// est immédiat et définitif (P33). Les règles sont celles du serveur
// (`Semos::Transfer`) : l'écran ne fait que les dire avant d'envoyer. Après
// l'envoi, retour à « Mes Semos » avec le message de la v1.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const linkClass = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const fieldClass =
  "min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte";
const labelClass = "text-sm font-bold text-encre";
const helpClass = "m-0 mt-0.5 text-xs text-texte-discret";
const fieldErrorClass = "m-0 mt-1 text-sm font-semibold text-alerte";

type Field = "recipient" | "amount" | "memo" | "confirm" | "form";
type Problem = { field: Field; text: string; n: number };

export function SendSemos() {
  const form = useSemosTransferForm();
  const title = useRef<HTMLHeadingElement>(null);
  const reserved = form.error instanceof ApiError && form.error.code === "asbl_members_only";
  const noWallet = form.error instanceof ApiError && form.error.code === "no_wallet";
  // Arriving on the page, focus goes to its title.
  useEffect(() => {
    title.current?.focus();
  }, []);

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Mes Semos", to: "/semos" }, { libelle: "Envoyer des Semos" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Envoyer des Semos
        </h1>
        <p className="m-0 text-encre-douce">Payer un autre membre pour un service lié aux plantes</p>
      </header>

      {form.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : reserved ? (
        <p className={`${cardClass} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
      ) : noWallet ? (
        <section className={`${cardClass} flex flex-col gap-3`} data-testid="semos-transfer-no-wallet">
          <p className="m-0 text-encre-douce">Pour envoyer des Semos, active d'abord ton portefeuille.</p>
          <p className="m-0">
            <Link to="/semos" className={`${buttonClass} bg-encre text-white no-underline`}>
              Aller à Mes Semos
            </Link>
          </p>
        </section>
      ) : form.isError || !form.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire d'envoi.</p>
          <button type="button" onClick={() => void form.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Content d={form.data} />
      )}

      <p className="m-0 text-sm">
        <Link to="/semos/guide" className={linkClass}>
          Lire le guide des Semos
        </Link>
      </p>
    </div>
  );
}

function Content({ d }: { d: SemosTransferForm }) {
  return (
    <>
      <p className="m-0 text-sm text-encre-douce" data-testid="semos-transfer-spendable">
        Ton solde : {amountText(d.balance_cents)} Semos. Avec le découvert, tu peux envoyer jusqu'à {amountText(d.spendable_cents)} Semos.
      </p>
      {d.status !== "active" ? (
        <section className={cardClass}>
          <p className="m-0 text-sm font-semibold text-encre-douce">Ton portefeuille est gelé : il ne peut pas envoyer de Semos.</p>
        </section>
      ) : d.recipients.length === 0 ? (
        <section className={cardClass} data-testid="semos-transfer-empty">
          <p className="m-0 text-sm text-encre-douce">
            Personne d'autre n'a encore ouvert son portefeuille parmi les membres de l'annuaire. Dès que quelqu'un le fait, tu pourras lui envoyer des Semos.
          </p>
        </section>
      ) : (
        <TransferForm d={d} />
      )}
    </>
  );
}

function TransferForm({ d }: { d: SemosTransferForm }) {
  const send = useSendSemos();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const preselected = Number(params.get("to"));
  const [recipientId, setRecipientId] = useState<number | null>(d.recipients.some((r) => r.id === preselected) ? preselected : null);
  const [amount, setAmount] = useState("");
  const [memo, setMemo] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const [problem, setProblem] = useState<Problem | null>(null);
  // One key for this filled form: a retry after a lost answer cannot pay twice.
  const [idempotencyKey] = useState(() => crypto.randomUUID());
  // Le même refus deux fois se relit : l'annonce se vide puis se remplit, et
  // l'alerte du formulaire se remonte (`key`).
  const [announcement, announce] = useAnnouncer();
  const refs = {
    recipient: useRef<HTMLInputElement>(null),
    amount: useRef<HTMLInputElement>(null),
    memo: useRef<HTMLInputElement>(null),
    confirm: useRef<HTMLInputElement>(null),
    form: useRef<HTMLParagraphElement>(null),
  };

  const recipient = d.recipients.find((r) => r.id === recipientId) ?? null;
  const cents = readPositifAmount(amount);

  const refuse = (field: Field, text: string) => {
    setProblem((p) => ({ field, text, n: (p?.n ?? 0) + 1 }));
    if (field !== "form") announce(text);
  };
  // Focus moves once React has committed the refusal: the form alert remounts
  // under its new key, so a focus asked earlier would land on a node already gone.
  const problemN = problem?.n ?? 0;
  useEffect(() => {
    if (problem) refs[problem.field].current?.focus();
  }, [problemN]); // eslint-disable-line react-hooks/exhaustive-deps

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (send.isPending) return;
    // Dans l'ordre du formulaire, avec les mots du serveur.
    if (!recipient) return refuse("recipient", "Choisis un membre dont le portefeuille est ouvert.");
    if (cents === null) return refuse("amount", "Indique un montant positif, au centième près (par exemple 2 ou 1,5).");
    if (cents > d.spendable_cents) return refuse("amount", `Tu peux envoyer jusqu'à ${amountText(d.spendable_cents)} Semos.`);
    const text = memo.trim();
    if (!text) return refuse("memo", "Dis pour quoi tu envoies ces Semos.");
    if (!confirmed) return refuse("confirm", "Coche la case de confirmation avant d'envoyer.");
    setProblem(null);
    // A field error already read must not be read again after the answer.
    announce("");
    send.mutate(
      { recipientId: recipient.id, amountCents: cents, memo: text, idempotencyKey },
      {
        onSuccess: (r) => void navigate("/semos", { state: { message: r.message } }),
        onError: (x) => {
          const message = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          if (x instanceof ApiError && x.code === "screen_only") return refuse("form", "L'envoi se fait depuis l'écran de My Semisto.");
          // Sans réponse, on ne sait pas si l'envoi est parti : le relevé le dira.
          if (!(x instanceof ApiError) || x.status === 0 || x.status >= 500)
            return refuse("form", "L'envoi n'a pas abouti, ou sa réponse s'est perdue. Regarde ton historique dans Mes Semos avant de réessayer.");
          refuse("form", message ?? "L'envoi a été refusé.");
        },
      },
    );
  };

  const errorFor = (field: Field) => (problem?.field === field ? problem.text : null);
  const describedBy = (field: Field, hintId?: string) => [hintId, problem?.field === field ? `semos-transfer-error-${field}` : null].filter(Boolean).join(" ") || undefined;

  return (
    <form noValidate onSubmit={submit} className={`${cardClass} flex flex-col gap-6`} data-testid="semos-transfer-form">
      <fieldset className="m-0 min-w-0 border-0 p-0" aria-describedby={describedBy("recipient", "semos-transfer-recipient-hint")}>
        <legend className={labelClass}>À qui</legend>
        <p id="semos-transfer-recipient-hint" className={helpClass}>
          Les membres présents dans l'annuaire dont le portefeuille est ouvert.
        </p>
        <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2">
          {d.recipients.map((r, i) => (
            <RecipientCard
              key={r.id}
              r={r}
              checked={r.id === recipientId}
              inputRef={(recipientId === null ? i === 0 : r.id === recipientId) ? refs.recipient : undefined}
              describedBy={(recipientId === null ? i === 0 : r.id === recipientId) ? describedBy("recipient", "semos-transfer-recipient-hint") : undefined}
              onChoose={() => {
                setRecipientId(r.id);
                if (problem?.field === "recipient") setProblem(null);
              }}
            />
          ))}
        </div>
        {errorFor("recipient") && (
          <p id="semos-transfer-error-recipient" className={fieldErrorClass}>
            {errorFor("recipient")}
          </p>
        )}
      </fieldset>

      <div>
        <label htmlFor="semos-transfer-amount" className={labelClass}>
          Combien de Semos
        </label>
        <p id="semos-transfer-amount-hint" className={helpClass}>
          1 heure de service = 1 Semos. Au centième près : 1,5 pour une heure et demie.
        </p>
        <input
          ref={refs.amount}
          id="semos-transfer-amount"
          type="text"
          inputMode="decimal"
          autoComplete="off"
          value={amount}
          onChange={(e) => setAmount(e.target.value)}
          aria-invalid={problem?.field === "amount" || undefined}
          aria-describedby={describedBy("amount", "semos-transfer-amount-hint")}
          className={`${fieldClass} mt-2 max-w-40 tabular-nums`}
        />
        {errorFor("amount") && (
          <p id="semos-transfer-error-amount" className={fieldErrorClass}>
            {errorFor("amount")}
          </p>
        )}
      </div>

      <div>
        <label htmlFor="semos-transfer-memo" className={labelClass}>
          Pour quoi
        </label>
        <p id="semos-transfer-memo-hint" className={helpClass}>
          Obligatoire : la personne le lira dans son historique et dans l'email qui la prévient.
        </p>
        <input
          ref={refs.memo}
          id="semos-transfer-memo"
          type="text"
          autoComplete="off"
          maxLength={d.memo_max}
          value={memo}
          onChange={(e) => setMemo(e.target.value)}
          placeholder="Par exemple : greffe de trois pommiers, le 12 octobre"
          aria-invalid={problem?.field === "memo" || undefined}
          aria-describedby={describedBy("memo", "semos-transfer-memo-hint")}
          className={`${fieldClass} mt-2`}
        />
        {errorFor("memo") && (
          <p id="semos-transfer-error-memo" className={fieldErrorClass}>
            {errorFor("memo")}
          </p>
        )}
      </div>

      {recipient && cents !== null && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm font-semibold text-encre" data-testid="semos-transfer-recap">
          Tu envoies {amountText(cents)} Semos à {recipient.name}.
        </p>
      )}

      <div>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre">
          <input
            ref={refs.confirm}
            type="checkbox"
            checked={confirmed}
            onChange={(e) => {
              setConfirmed(e.target.checked);
              if (problem?.field === "confirm") setProblem(null);
            }}
            aria-invalid={problem?.field === "confirm" || undefined}
            aria-describedby={describedBy("confirm")}
            className="mt-0.5 h-5 w-5 flex-none accent-prune"
          />
          <span>Je confirme l'envoi : les Semos partent tout de suite et c'est définitif. Seule la personne qui les reçoit peut me les renvoyer.</span>
        </label>
        {errorFor("confirm") && (
          <p id="semos-transfer-error-confirm" className={fieldErrorClass}>
            {errorFor("confirm")}
          </p>
        )}
      </div>

      {errorFor("form") && (
        <p key={problem?.n} ref={refs.form} tabIndex={-1} role="alert" className="m-0 font-semibold text-alerte focus:outline-none">
          {errorFor("form")}
        </p>
      )}
      {/* Une erreur de champ s'annonce ici à chaque refus, le focus allant au champ. */}
      <p role="status" className="sr-only" data-testid="semos-transfer-announce">
        {announcement}
      </p>
      <p role="status" className="sr-only" data-testid="semos-transfer-pending">
        {send.isPending ? "Envoi en cours…" : ""}
      </p>

      <p className="m-0">
        <button type="submit" aria-disabled={send.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {send.isPending ? "Envoi en cours…" : "Envoyer"}
        </button>
      </p>
    </form>
  );
}

function RecipientCard({
  r,
  checked,
  inputRef,
  describedBy,
  onChoose,
}: {
  r: SemosRecipient;
  checked: boolean;
  inputRef?: RefObject<HTMLInputElement | null>;
  describedBy?: string;
  onChoose: () => void;
}) {
  return (
    <label
      className="flex min-h-11 cursor-pointer items-center gap-3 rounded-xl border border-encre/10 bg-white p-3 has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:checked]:ring-1 has-[:checked]:ring-inset has-[:checked]:ring-prune has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune"
      data-testid="semos-transfer-recipient"
    >
      <input
        ref={inputRef}
        type="radio"
        name="recipient"
        value={r.id}
        checked={checked}
        onChange={onChoose}
        aria-describedby={describedBy}
        aria-invalid={(describedBy && describedBy.includes("semos-transfer-error-recipient")) || undefined}
        className="sr-only"
      />
      <span aria-hidden="true" className="flex h-10 w-10 flex-none items-center justify-center overflow-hidden rounded-full text-sm font-bold text-white" style={{ background: r.color }}>
        {r.avatar_url ? <img src={r.avatar_url} alt="" className="h-full w-full object-cover" /> : r.initials}
      </span>
      <span className="min-w-0">
        <span className="block font-semibold text-encre [overflow-wrap:anywhere]">{r.name}</span>
        {r.city && <span className="block text-xs text-texte-discret [overflow-wrap:anywhere]">{r.city}</span>}
      </span>
    </label>
  );
}
