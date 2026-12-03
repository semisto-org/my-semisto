import { useEffect, useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useMarketplaceOrders, type OrderRow, type OrderStatus } from "../../api/myMarketplaceOrders";

// « Mes échanges » in v2, after the v1 list (`marketplace_orders/index.html.erb`):
// what I am asked for, what I asked for. Each row: the listing (with its
// quantity, or a rental's period), the other person, the price, the day and
// the state; it opens the exchange.

const button =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-sm font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";
const card = "rounded-2xl border border-loam-900/10 bg-white p-5 shadow-sm";
const link = "inline-flex min-h-11 items-center font-bold text-brand-700 underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600";

const tones: Partial<Record<OrderStatus, string>> = {
  requested: "bg-humus-100 text-humus-800",
  accepted: "bg-brand-50 text-brand-700",
  received: "bg-feuille-50 text-feuille-700",
};

export function OrderStatusPill({ status, label }: { status: OrderStatus; label: string }) {
  return (
    <span className={`flex-none rounded-full px-2 py-0.5 text-xs font-bold ${tones[status] ?? "bg-loam-100 text-loam-700"}`} data-testid="marketplace-order-status">
      {label}
    </span>
  );
}

export function MarketplaceOrders() {
  const query = useMarketplaceOrders();
  // Arriving on the page, the focus goes to its title once the list (or its
  // refusal) is there, never left on <body>.
  const title = useRef<HTMLHeadingElement>(null);
  const focused = useRef(false);
  useEffect(() => {
    if (query.isPending || focused.current) return;
    focused.current = true;
    title.current?.focus();
  }, [query.isPending]);
  const notMember = query.error instanceof ApiError && query.error.code === "not_a_member";
  return (
    <div className="flex max-w-4xl flex-col gap-5 pb-10">
      <p className="m-0">
        <Link to="/marketplace" className={link}>
          ‹ Toute la marketplace
        </Link>
      </p>
      <div>
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.8rem,5vw,2.4rem)] font-black leading-tight text-brand-700 focus:outline-none">
          Mes échanges
        </h1>
        <p className="m-0 mt-1 max-w-2xl text-sm text-loam-700">
          Ce qu'on te demande et ce que tu as demandé. Le vendeur accepte d'abord ; à la remise, l'acheteur confirme « Reçu » : les Semos partent à ce moment-là, ou
          le don à Semisto se paie en ligne.
        </p>
      </div>
      {query.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement de tes échanges…
        </p>
      ) : notMember ? (
        <p className={`${card} m-0 text-loam-700`}>La marketplace est réservée aux membres de l'association.</p>
      ) : query.isError || !query.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes échanges.</p>
          <button type="button" onClick={() => void query.refetch()} className={`${button} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <>
          <Section id="incoming" title="On me demande" empty="Personne ne t'a encore rien demandé." rows={query.data.incoming} />
          <Section id="outgoing" title="J'ai demandé" empty="Tu n'as encore rien demandé." rows={query.data.outgoing} />
        </>
      )}
    </div>
  );
}

function Section({ id, title, empty, rows }: { id: string; title: string; empty: string; rows: OrderRow[] }) {
  return (
    <section aria-labelledby={`marketplace-orders-${id}-label`} className={card} data-testid={`marketplace-orders-${id}`}>
      <h2 id={`marketplace-orders-${id}-label`} className="m-0 text-xl font-black text-brand-800">
        {title}
      </h2>
      {rows.length === 0 ? (
        <p className="m-0 mt-2 text-sm text-loam-700">{empty}</p>
      ) : (
        <ul className="m-0 mt-2 list-none divide-y divide-loam-200/70 p-0">
          {rows.map((o) => (
            <li key={o.id} data-testid="marketplace-order-row">
              <Link
                to={`/marketplace/orders/${o.id}`}
                className="flex min-h-11 items-center gap-3 py-3 text-loam-900 no-underline hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
              >
                <span className="min-w-0 flex-1">
                  <span className="block font-bold [overflow-wrap:anywhere]">
                    {o.quantity != null && `${o.quantity} × `}
                    {o.listing.title}
                  </span>
                  {o.period && <span className="mt-0.5 block text-xs text-loam-700">{o.period}</span>}
                  <span className="mt-0.5 block text-xs text-loam-600 [overflow-wrap:anywhere]">
                    {o.other.name} · {o.price} · {o.created_on}
                  </span>
                </span>
                <OrderStatusPill status={o.status} label={o.status_label} />
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}
