import { useEffect, useRef, useState } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMarketplaceOrder, useOrderGesture, usePayOrder, type OrderPage } from "../../api/myMarketplaceOrders";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { Breadcrumb } from "../../ui/Navigation";
import { OrderStatusPill } from "./MarketplaceOrders";

// One exchange in v2, after the v1 page (`marketplace_orders/show.html.erb`):
// who asks whom, the listing, the price, the state and what happens now, the
// words of each, then the gestures open to the one looking. The seller accepts
// or refuses (with a word); the buyer confirms « Reçu » (Semos leave at once,
// once only: one key for this page) or pays the donation through Stripe, as in
// v1; either cancels while it is open. After a gesture the v1 sentence is said
// and the focus goes to the title.

const button =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune";
const card = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const input =
  "min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 py-2 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune";
const link = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const quiet = `${button} border border-encre/14 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-60`;
const primary = `${button} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;

export function MarketplaceOrder() {
  const id = Number(useParams().id);
  const paid = useSearchParams()[0].get("paid") != null;
  const query = useMarketplaceOrder(id, paid);
  const title = useRef<HTMLHeadingElement>(null);
  const [message, announce] = useAnnouncer();
  // The title takes the focus once the exchange is there, however one
  // arrives (from the list, from « Je prends »), and after each gesture (the
  // button pressed is gone). Each request is consumed once served: a refetch
  // (the payment poll, the window coming back) never moves the focus.
  const [focusN, setFocusN] = useState(1);
  const served = useRef(0);
  const data = query.data;
  useEffect(() => {
    if (!data || focusN === served.current) return;
    served.current = focusN;
    title.current?.focus();
  }, [focusN, data]);

  const notFound = query.error instanceof ApiError && query.error.status === 404;
  const notMember = query.error instanceof ApiError && query.error.code === "not_a_member";

  return (
    <div className="flex max-w-3xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Marketplace", to: "/marketplace" },
          { libelle: "Mes échanges", to: "/marketplace/orders" },
          { libelle: data?.listing.title ?? "Échange" },
        ]}
      />
      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de l'échange…
        </p>
      ) : notMember ? (
        <p className={`${card} m-0 text-encre-douce`}>La marketplace est réservée aux membres de l'association.</p>
      ) : notFound ? (
        <section className={`${card} flex flex-col gap-2`} data-testid="marketplace-order-not-found">
          <h1 className="m-0 text-2xl font-black text-prune">Échange introuvable</h1>
          <p className="m-0 text-encre-douce">Seuls l'acheteur et le vendeur voient un échange.</p>
        </section>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger l'échange.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${button} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <section className={`${card} flex flex-col gap-4`} data-testid="marketplace-order">
          <div className="flex flex-wrap items-start gap-3">
            <div className="min-w-0 flex-1">
              <p className="m-0 text-xs text-texte-discret">{data.heading}</p>
              <h1 ref={title} tabIndex={-1} className="m-0 mt-1 text-2xl font-black leading-tight text-prune [overflow-wrap:anywhere] focus:outline-none">
                {data.quantity != null && `${data.quantity} × `}
                <Link to={`/marketplace/${data.listing.id}`} className="text-inherit underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune">
                  {data.listing.title}
                </Link>
              </h1>
              {data.period && (
                <p className="m-0 mt-1 text-sm text-encre-douce" data-testid="marketplace-order-period">
                  {data.period}
                </p>
              )}
              <p className="m-0 mt-1 text-lg font-bold tabular-nums text-prune" data-testid="marketplace-order-price">
                {data.price}
              </p>
            </div>
            <OrderStatusPill status={data.status} label={data.status_label} />
          </div>

          <p className="m-0 text-sm text-encre-douce" data-testid="marketplace-order-next">
            {data.next_step}
          </p>
          {/* Back from Stripe the page looks again until the payment is confirmed: said as a status. */}
          <p role="status" className={data.payment_pending ? "m-0 text-sm text-encre-douce" : "sr-only"} data-testid="marketplace-order-payment-pending">
            {data.payment_pending ?? ""}
          </p>

          {[data.message && { ...data.message, testId: "marketplace-order-message" }, data.seller_note && { ...data.seller_note, testId: "marketplace-order-seller-note" }].map(
            (w) =>
              w && (
                <div key={w.testId}>
                  <h2 className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret">{w.label}</h2>
                  <p className="m-0 mt-1 whitespace-pre-line text-sm text-encre [overflow-wrap:anywhere]" data-testid={w.testId}>
                    {w.text}
                  </p>
                </div>
              ),
          )}

          <Gestures
            key={`${data.id}-${data.status}`}
            o={data}
            onDone={(flash) => {
              announce(flash);
              setFocusN((n) => n + 1);
            }}
          />
          <p role="status" className={message ? "m-0 text-sm font-semibold text-ton-succes" : "sr-only"} data-testid="marketplace-order-flash">
            {message}
          </p>
        </section>
      )}
    </div>
  );
}

function Gestures({ o, onDone }: { o: OrderPage; onDone: (flash: string) => void }) {
  const gesture = useOrderGesture(o.id);
  const pay = usePayOrder(o.id);
  const [note, setNote] = useState("");
  const [confirming, setConfirming] = useState<"receive" | "cancel" | null>(null);
  // One key for this page's « Reçu »: sent again after a lost answer, it gets
  // the first result and the Semos leave once.
  const [receiveKey] = useState(() => crypto.randomUUID());
  const [alert, setAlert, alertKey] = useAlertText();
  const alertRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (alertKey) alertRef.current?.focus();
  }, [alertKey]);
  const receiveButton = useRef<HTMLButtonElement>(null);
  const cancelButton = useRef<HTMLButtonElement>(null);
  const [back, setBack] = useState<{ to: "receive" | "cancel"; n: number } | null>(null);
  useEffect(() => {
    if (back) (back.to === "receive" ? receiveButton : cancelButton).current?.focus();
  }, [back]);
  const closeConfirm = (to: "receive" | "cancel") => {
    setConfirming(null);
    setBack((b) => ({ to, n: (b?.n ?? 0) + 1 }));
  };

  const busy = gesture.isPending || pay.isPending;
  const refusal = (x: unknown, fallback: string) => {
    const detail = x instanceof ApiError ? (x.details.error as { message?: string } | undefined)?.message : undefined;
    if (x instanceof ApiError && x.code === "screen_only") return "Ce geste se fait depuis l'écran de My Semisto.";
    return detail ? (detail.endsWith(".") ? detail : `${detail}.`) : fallback;
  };

  const run = (g: Parameters<typeof gesture.mutate>[0]) => {
    if (busy) return;
    setAlert(null);
    gesture.mutate(g, {
      onSuccess: (r) => onDone(r.flash),
      onError: (x) => {
        setConfirming(null);
        setAlert(refusal(x, "Le geste n'a pas pu aboutir. Réessaie."));
      },
    });
  };

  const checkout = (method: "bancontact" | "card") => {
    if (busy) return;
    setAlert(null);
    pay.mutate(method, {
      onSuccess: (url) => window.location.assign(url),
      onError: (x) => setAlert(refusal(x, "Le paiement n'a pas pu démarrer. Réessaie.")),
    });
  };

  const { answer, receive, pay: donation, cancel } = o.gestures;
  if (!answer && !receive && !donation && !cancel) return null;

  return (
    <div className="flex flex-col gap-3 border-t border-encre/10 pt-4" data-testid="marketplace-order-actions">
      {alert && (
        <p key={alertKey} ref={alertRef} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-3 py-2 text-sm font-semibold text-ton-erreur focus:outline-none">
          {alert}
        </p>
      )}
      <p role="status" className="sr-only">
        {busy ? "Envoi en cours…" : ""}
      </p>

      {answer && (
        <div className="flex flex-col gap-2">
          <label htmlFor="order-seller-note" className="text-sm font-bold text-encre">
            {answer.note_label}
          </label>
          <textarea
            id="order-seller-note"
            rows={2}
            maxLength={2000}
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Ex. Passe samedi entre 10 h et midi, au 12 rue du Bois."
            className={input}
          />
          <div className="flex flex-wrap gap-2">
            <button type="button" aria-disabled={busy || undefined} onClick={() => run({ kind: "accept", note })} className={primary}>
              Accepter
            </button>
            <button type="button" aria-disabled={busy || undefined} onClick={() => run({ kind: "refuse", note })} className={quiet}>
              Refuser
            </button>
          </div>
        </div>
      )}

      {receive && (
        <div className="flex flex-col gap-2">
          <p className="m-0">
            <button
              ref={receiveButton}
              type="button"
              aria-expanded={confirming === "receive"}
              aria-disabled={busy || undefined}
              onClick={() => !busy && setConfirming("receive")}
              className={primary}
            >
              {receive.label}
            </button>
          </p>
          {confirming === "receive" && (
            <ConfirmationEnLigne
              texte={receive.confirm}
              libelle="Confirmer « Reçu »"
              envoi={gesture.isPending}
              onConfirmer={() => run({ kind: "receive", idempotencyKey: receiveKey })}
              onAnnuler={() => closeConfirm("receive")}
              testId="marketplace-order-receive-confirm"
            />
          )}
        </div>
      )}

      {donation && (
        <div className="flex flex-col gap-2">
          <p className="m-0 text-sm text-encre-douce">{donation.hint}</p>
          <div className="flex flex-wrap gap-2">
            <button type="button" aria-disabled={busy || undefined} onClick={() => checkout("bancontact")} className={primary}>
              Reçu : payer mon don (Bancontact)
            </button>
            <button type="button" aria-disabled={busy || undefined} onClick={() => checkout("card")} className={quiet}>
              Payer par carte
            </button>
          </div>
        </div>
      )}

      {cancel && (
        <div className="flex flex-col gap-2">
          <p className="m-0">
            <button
              ref={cancelButton}
              type="button"
              aria-expanded={confirming === "cancel"}
              aria-disabled={busy || undefined}
              onClick={() => !busy && setConfirming("cancel")}
              className={quiet}
            >
              Annuler l'échange
            </button>
          </p>
          {confirming === "cancel" && (
            <ConfirmationEnLigne
              texte="Annuler cet échange ? L'autre personne est prévenue par email."
              libelle="Annuler l'échange"
              libelleRetour="Garder l'échange"
              danger
              envoi={gesture.isPending}
              onConfirmer={() => run({ kind: "cancel" })}
              onAnnuler={() => closeConfirm("cancel")}
              testId="marketplace-order-cancel-confirm"
            />
          )}
        </div>
      )}
    </div>
  );
}
