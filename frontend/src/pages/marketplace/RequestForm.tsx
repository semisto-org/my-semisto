import { useEffect, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import type { ListingRequest } from "../../api/myMarketplaceListing";
import { useRequestOrder } from "../../api/myMarketplaceOrders";
import { useAlertText } from "../../lib/announce";

// « Je prends » on a listing, after the v1 form (`_request_form.html.erb`): a
// rental's booked dates, my request still open if there is one, or the request
// itself (a quantity, or a rental's dates; how I pay when the listing offers
// both; a word for the seller). The seller accepts first; nothing is paid
// before « Reçu ». The rules are the model's: a refusal comes back in its v1
// sentence, next to the quantity or the dates when it is about them.

const button =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";
const card = "rounded-2xl border border-loam-900/10 bg-white p-5 shadow-sm";
const input =
  "min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600";
const label = "text-sm font-bold text-loam-800";
const fieldError = "m-0 mt-1 text-sm font-semibold text-danger-700";
const link =
  "inline-flex min-h-11 items-center font-bold text-brand-700 underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600";

export function RequestForm({ listingId, r }: { listingId: number; r: ListingRequest }) {
  const send = useRequestOrder(listingId);
  const navigate = useNavigate();
  const [quantity, setQuantity] = useState("1");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [kind, setKind] = useState(r.payment_kinds[0]?.value ?? "semos");
  const [message, setMessage] = useState("");
  const [alert, setAlert, alertKey] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);
  // A refusal about the quantity or the dates is said under that field (a
  // keyed alert, read again when it repeats) and the field takes the focus;
  // any other refusal takes the focus in the form's alert.
  const [fieldErr, setFieldErr] = useState<{
    field: "quantity" | "dates";
    text: string;
    n: number;
  } | null>(null);
  const quantityRef = useRef<HTMLInputElement>(null);
  const fromRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (alertKey) alertRef.current?.focus();
  }, [alertKey]);
  const fieldN = fieldErr?.n ?? 0;
  useEffect(() => {
    if (fieldErr) (fieldErr.field === "quantity" ? quantityRef : fromRef).current?.focus();
  }, [fieldN]); // eslint-disable-line react-hooks/exhaustive-deps

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (send.isPending) return;
    setAlert(null);
    setFieldErr((f) => f && { ...f, text: "" });
    send.mutate(
      {
        ...(r.rental ? { starts_on: from, ends_on: to || from } : { quantity: Number(quantity) }),
        payment_kind: kind,
        message,
      },
      {
        onSuccess: (o) =>
          void navigate(`/marketplace/orders/${o.id}`, {
            state: { message: o.message },
          }),
        onError: (x) => {
          const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
          if (x instanceof ApiError && x.code === "screen_only") return setAlert("La demande se fait depuis l'écran de My Semisto.");
          if (x instanceof ApiError && x.code === "impersonation_refused") return setAlert(detail ?? "Tu ne peux pas demander à la place d'un membre.");
          const field = x instanceof ApiError ? (x.details.error as { field?: string } | undefined)?.field : undefined;
          if (x instanceof ApiError && x.status === 422 && detail && (field === "quantity" || field === "dates"))
            return setFieldErr((f) => ({
              field,
              text: `${detail}.`,
              n: (f?.n ?? 0) + 1,
            }));
          setAlert(x instanceof ApiError && x.status === 422 && detail ? `${detail}.` : "La demande n'a pas pu être envoyée. Réessaie.");
        },
      },
    );
  };

  const datesErr = fieldErr?.field === "dates" && !!fieldErr.text;
  const quantityErr = fieldErr?.field === "quantity" && !!fieldErr.text;

  return (
    <section aria-labelledby="marketplace-request-label" className={`${card} flex flex-col gap-3`} data-testid="marketplace-request">
      <h2 id="marketplace-request-label" className="m-0 text-lg font-black text-brand-800">
        Je prends
      </h2>
      {r.booked.length > 0 && (
        <div data-testid="marketplace-booked">
          <h3 className="m-0 text-xs font-bold uppercase tracking-wide text-loam-600">Déjà réservé</h3>
          <ul className="m-0 mt-1 list-none p-0 text-sm text-loam-700">
            {r.booked.map((b) => (
              <li key={b}>{b}</li>
            ))}
          </ul>
        </div>
      )}
      {r.open_order ? (
        <>
          <p className="m-0 text-sm text-loam-700">{r.open_order.text}</p>
          <p className="m-0">
            <Link to={`/marketplace/orders/${r.open_order.id}`} className={link} data-testid="marketplace-open-order">
              Voir ma demande
            </Link>
          </p>
        </>
      ) : r.sold_out ? (
        <p className="m-0 text-sm text-loam-700">Il n'en reste plus.</p>
      ) : (
        <form noValidate onSubmit={submit} className="flex flex-col gap-3">
          {alert && (
            <p
              key={alertKey}
              ref={alertRef}
              tabIndex={-1}
              role="alert"
              className="m-0 rounded-xl bg-danger-50 px-3 py-2 text-sm font-semibold text-danger-700 focus:outline-none"
            >
              {alert}
            </p>
          )}
          {r.rental ? (
            <>
              <div className="grid grid-cols-2 gap-3">
                <div className="min-w-0">
                  <label htmlFor="order-starts-on" className={label}>
                    Du
                  </label>
                  <input
                    ref={fromRef}
                    id="order-starts-on"
                    type="date"
                    min={r.today}
                    value={from}
                    onChange={(e) => setFrom(e.target.value)}
                    aria-invalid={datesErr || undefined}
                    aria-describedby={datesErr ? "order-dates-hint order-dates-error" : "order-dates-hint"}
                    className={`${input} mt-1`}
                  />
                </div>
                <div className="min-w-0">
                  <label htmlFor="order-ends-on" className={label}>
                    Au
                  </label>
                  <input
                    id="order-ends-on"
                    type="date"
                    min={from || r.today}
                    value={to}
                    onChange={(e) => setTo(e.target.value)}
                    aria-invalid={datesErr || undefined}
                    aria-describedby={datesErr ? "order-dates-hint order-dates-error" : "order-dates-hint"}
                    className={`${input} mt-1`}
                  />
                </div>
              </div>
              <p id="order-dates-hint" className="m-0 text-xs text-loam-600">
                Une seule journée ? Mets la même date deux fois.
              </p>
              {datesErr && (
                <p key={fieldErr!.n} id="order-dates-error" role="alert" className={fieldError}>
                  {fieldErr!.text}
                </p>
              )}
            </>
          ) : (
            <div>
              <div className="flex items-center gap-3">
                <label htmlFor="order-quantity" className={label}>
                  Quantité
                </label>
                <input
                  ref={quantityRef}
                  id="order-quantity"
                  type="number"
                  inputMode="numeric"
                  min={1}
                  max={r.max_quantity}
                  value={quantity}
                  onChange={(e) => setQuantity(e.target.value)}
                  aria-invalid={quantityErr || undefined}
                  aria-describedby={quantityErr ? "order-quantity-error" : undefined}
                  className={`${input} w-24 tabular-nums`}
                />
              </div>
              {quantityErr && (
                <p key={fieldErr!.n} id="order-quantity-error" role="alert" className={fieldError}>
                  {fieldErr!.text}
                </p>
              )}
            </div>
          )}
          {r.payment_kinds.length > 1 && (
            <fieldset className="m-0 min-w-0 border-0 p-0">
              <legend className={label}>Je paie</legend>
              {r.payment_kinds.map((p) => (
                <label key={p.value} className="mt-1 flex min-h-11 items-center gap-3 text-sm text-loam-800">
                  <input
                    type="radio"
                    name="payment_kind"
                    value={p.value}
                    checked={kind === p.value}
                    onChange={() => setKind(p.value)}
                    className="h-5 w-5 accent-brand-600"
                  />
                  {p.label}
                </label>
              ))}
            </fieldset>
          )}
          <div>
            <label htmlFor="order-message" className={label}>
              {r.message_label}
            </label>
            <textarea
              id="order-message"
              rows={3}
              maxLength={2000}
              value={message}
              onChange={(e) => setMessage(e.target.value)}
              placeholder={r.message_placeholder}
              className={`${input} mt-1 py-2`}
            />
          </div>
          <p id="order-hint" className="m-0 text-xs text-loam-600">
            {r.hint}
          </p>
          <p role="status" className="sr-only">
            {send.isPending ? "Envoi de la demande…" : ""}
          </p>
          <p className="m-0">
            <button
              type="submit"
              aria-describedby="order-hint"
              aria-disabled={send.isPending || undefined}
              className={`${button} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
            >
              {send.isPending ? "Envoi…" : "Envoyer ma demande"}
            </button>
          </p>
        </form>
      )}
    </section>
  );
}
