import { forwardRef } from "react";
import type { SemosVoucher } from "../../api/mySemosOutlet";
import { amount } from "../../lib/semos";

// « Mes bons », d'après la v1 (app/views/my_semisto/semos_outlets/_redemptions) :
// dans la marketplace filtrée sur « Proposé par Semisto », et sur la page d'un
// débouché pour les bons de ce débouché. Le code se présente au pôle.

const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";

type Props = { vouchers: SemosVoucher[]; title?: string; highlight?: string | null };

export const Vouchers = forwardRef<HTMLHeadingElement, Props>(function Vouchers({ vouchers, title = "Mes bons", highlight = null }, ref) {
  return (
    <section aria-labelledby="t-bons" className={`${cardClass} flex flex-col gap-2`} data-testid="semos-redemptions">
      <h2 id="t-bons" ref={ref} tabIndex={-1} className="m-0 text-xl font-black text-encre focus:outline-none">
        {title}
      </h2>
      <p className="m-0 text-sm text-texte-discret">
        Présente le code au pôle quand tu viens chercher ce que tu as acheté. Un bon pas encore remis peut être annulé par le pôle, qui te rend tes Semos.
      </p>
      {vouchers.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Tu n'as encore rien acheté en Semos.</p>
      ) : (
        <ul className="m-0 list-none p-0">
          {vouchers.map((b) => (
            <li
              key={b.code}
              className={`flex items-start gap-3 border-b border-encre/10 py-3 last:border-b-0 ${b.code === highlight ? "-mx-2 rounded-lg bg-tuile-pousse px-2" : ""}`}
              data-testid="semos-redemption"
            >
              <div className="min-w-0 flex-1">
                <p className="m-0 text-sm font-semibold text-encre [overflow-wrap:anywhere]">
                  {b.quantity} × {b.title}
                </p>
                <p className="m-0 mt-0.5 text-xs text-texte-discret">
                  {b.pole} · {b.date_text} · {amount(b.amount_cents)} Semos
                </p>
                {b.promo_codes.map((p) => (
                  <p key={p.code} className="m-0 mt-1 text-xs text-encre-douce" data-testid="semos-redemption-promo">
                    {p.label} :{" "}
                    <span className={`font-mono font-bold tracking-wider ${p.used ? "text-texte-discret line-through" : "text-encre"}`}>{p.code}</span>
                    {p.used && <span className="text-texte-discret"> (déjà utilisé)</span>}
                  </p>
                ))}
              </div>
              <div className="flex-none text-right">
                <p className="m-0 font-mono text-sm font-bold tracking-widest text-encre" data-testid="semos-redemption-code">
                  <span className="sr-only">Code du bon : </span>
                  {b.code}
                </p>
                <p className={`m-0 mt-0.5 text-xs ${b.status === "pending" ? "font-bold text-prune" : "text-texte-discret"}`}>{b.status_label}</p>
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
});
