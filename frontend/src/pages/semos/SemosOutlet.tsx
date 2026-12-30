import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useBuyFromOutlet, useSemosOutlet, type SemosOutlet as Outlet } from "../../api/mySemosOutlet";
import { useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { amount } from "../../lib/semos";
import { Vouchers } from "./Vouchers";

// Un débouché des pôles dans la marketplace v2, d'après l'écran My Semisto
// (app/views/my_semisto/semos_outlets/show.html.erb) : ce qu'il donne, son prix,
// le plafond et le stock qui restent, l'achat, et les bons du membre pour ce
// débouché. Acheter est immédiat et définitif (P33) : la case de confirmation
// est obligatoire, et le serveur (`Semos::Purchase`) garde toutes les règles.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const linkClass = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const badgeClass = "inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold";

export function SemosOutlet() {
  const { id } = useParams();
  const outletId = Number(id);
  const query = useSemosOutlet(outletId);
  const title = useRef<HTMLHeadingElement>(null);
  const d = query.data;
  const code = query.error instanceof ApiError ? query.error.code : null;
  const failure = initialFailure(query);
  // Arriving on the page (or once it has loaded), focus goes to its title. The
  // failure stays on screen while « Réessayer » works (`ui/Echec`), so the
  // focus never falls to <body> during the retry.
  useFocusToArrival(d ? `debouche-${d.id}` : failure ? "echec" : null, title);

  return (
    <div className="flex max-w-4xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={[
          { libelle: "Marketplace", to: "/marketplace" },
          { libelle: "Proposé par Semisto", to: "/marketplace?filter=semisto" },
          { libelle: d?.title ?? (code === "not_found" ? "Débouché introuvable" : "Débouché") },
        ]}
      />
      {d ? (
        <Page d={d} titre={title} />
      ) : failure ? (
        <>
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            {code === "not_found" ? "Débouché introuvable" : "Proposé par Semisto"}
          </h1>
          {code === "asbl_members_only" ? (
            <p className={`${cardClass} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
          ) : code === "not_found" ? (
            <p className="m-0 text-encre-douce">Ce débouché n'existe pas, ou il n'est plus en vente.</p>
          ) : (
            <Failure quoi="ce débouché" query={query} testId="semos-outlet-echec" />
          )}
        </>
      ) : (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Page({ d, titre: title }: { d: Outlet; titre: RefObject<HTMLHeadingElement | null> }) {
  const vouchers = useRef<HTMLHeadingElement>(null);
  const [bought, setBought] = useState<{ code: string; message: string } | null>(null);
  // Le bon s'affiche sous la page : le focus va à « Mes bons pour ce débouché »,
  // une fois la page relue avec lui (une fois par achat).
  const focusOf = useRef<string | null>(null);
  useEffect(() => {
    if (!bought || focusOf.current === bought.code || !d.vouchers.some((v) => v.code === bought.code)) return;
    focusOf.current = bought.code;
    vouchers.current?.focus();
  }, [bought, d.vouchers]);
  return (
    <>
      <article className="grid gap-6 md:grid-cols-5" data-testid="marketplace-outlet-page">
        <div className="flex flex-col gap-4 md:order-2 md:col-span-2">
          <p className="m-0 flex flex-wrap items-center gap-2">
            <span className={`${badgeClass} bg-tuile-lavande text-prune`}>Semisto</span>
            <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>{d.pole}</span>
          </p>
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,5vw,2.6rem)] font-black leading-tight text-encre focus:outline-none [overflow-wrap:anywhere]">
            {d.title}
          </h1>
          <p className="m-0 text-xl font-bold tabular-nums text-prune" data-testid="marketplace-price">
            {amount(d.price_cents)} Semos l'unité
          </p>
          {d.promo_offer && (
            <p className="m-0 text-sm text-encre-douce" data-testid="semos-outlet-promo">
              {d.promo_offer}
            </p>
          )}
          {d.details.length > 0 && (
            <ul className="m-0 flex list-none flex-col gap-1 p-0 text-sm text-encre-douce" data-testid="marketplace-details">
              {d.details.map((x) => (
                <li key={x.kind} data-testid={`semos-outlet-${x.kind}`}>
                  {x.text}
                </li>
              ))}
            </ul>
          )}
          <Purchase d={d} onBought={(r) => setBought(r)} bought={bought} />
          <p className="m-0 text-sm">
            <Link to="/semos/guide" className={linkClass}>
              Lire le guide des Semos
            </Link>
          </p>
        </div>
        <div className="md:order-1 md:col-span-3">
          <div aria-hidden="true" className="flex aspect-[4/3] items-center justify-center rounded-xl bg-tuile-lavande text-6xl text-prune/40">
            ❦
          </div>
          {d.description && (
            <section aria-labelledby="t-description" className="mt-6">
              <h2 id="t-description" className="m-0 text-xl font-black text-encre">
                Description
              </h2>
              <p className="m-0 mt-2 whitespace-pre-line text-sm text-encre [overflow-wrap:anywhere]">{d.description}</p>
            </section>
          )}
        </div>
      </article>
      {d.vouchers.length > 0 && <Vouchers ref={vouchers} vouchers={d.vouchers} title="Mes bons pour ce débouché" highlight={bought?.code ?? null} />}
    </>
  );
}

function Purchase({ d, onBought, bought }: { d: Outlet; onBought: (r: { code: string; message: string }) => void; bought: { code: string; message: string } | null }) {
  const p = d.purchase;
  return (
    <section aria-labelledby="t-acheter" className={`${cardClass} flex flex-col gap-3 p-4`} data-testid="semos-outlet">
      <h2 id="t-acheter" className="sr-only">
        Acheter
      </h2>
      {/* Toujours montée : le message de l'achat y est lu dès qu'il arrive. */}
      <p role="status" className={bought ? "m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes" : "sr-only"} data-testid="semos-outlet-bought">
        {bought?.message ?? ""}
      </p>
      {p.state === "no_wallet" ? (
        <>
          <p className="m-0 text-sm text-encre-douce">{p.message}</p>
          <p className="m-0">
            <Link to="/semos/charter" className={linkClass}>
              Activer mon portefeuille
            </Link>
          </p>
        </>
      ) : p.state === "other_hub" ? (
        <p className="m-0 text-sm text-encre-douce">{p.message}</p>
      ) : (
        <>
          {d.wallet && (
            <p className="m-0 text-sm text-encre-douce" data-testid="semos-outlets-spendable">
              Ton solde : {amount(d.wallet.balance_cents)} Semos. Avec le découvert, tu peux dépenser jusqu'à {amount(d.wallet.spendable_cents)} Semos.
            </p>
          )}
          {p.state === "open" ? (
            <Form d={d} onBought={onBought} />
          ) : (
            <p className="m-0 text-sm font-semibold text-encre-douce" data-testid="semos-outlet-unavailable">
              {p.message}
            </p>
          )}
        </>
      )}
    </section>
  );
}

function Form({ d, onBought }: { d: Outlet; onBought: (r: { code: string; message: string }) => void }) {
  const purchase = useBuyFromOutlet(d.id);
  const max = d.purchase.max_quantity ?? 1;
  const [quantity, setQuantity] = useState("1");
  const [confirmed, setConfirmed] = useState(false);
  // One key per filled form: a retry after a lost answer cannot pay twice. A new
  // purchase (after one went through) gets a new key.
  const [key, setKey] = useState(() => crypto.randomUUID());
  const [problem, setProblem] = useState<{ champ: "quantite" | "confirme" | "form"; texte: string; n: number } | null>(null);
  const [announcement, announce] = useAnnouncer();
  const refs = { quantite: useRef<HTMLInputElement>(null), confirme: useRef<HTMLInputElement>(null), form: useRef<HTMLParagraphElement>(null) };
  const n = problem?.n ?? 0;
  useEffect(() => {
    if (problem) refs[problem.champ].current?.focus();
  }, [n]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuse = (field: "quantite" | "confirme" | "form", text: string) => {
    setProblem((x) => ({ champ: field, texte: text, n: (x?.n ?? 0) + 1 }));
    if (field !== "form") announce(text);
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (purchase.isPending) return;
    const q = /^\d+$/.test(quantity.trim()) ? Number(quantity.trim()) : NaN;
    if (!(q >= 1 && q <= max)) return refuse("quantite", max === 1 ? "La quantité est de 1." : `Choisis une quantité entre 1 et ${max}.`);
    if (!confirmed) return refuse("confirme", "Coche la case de confirmation avant d'acheter.");
    setProblem(null);
    announce("");
    purchase.mutate(
      { quantity: q, idempotencyKey: key },
      {
        onSuccess: (r) => {
          setConfirmed(false);
          setQuantity("1");
          setKey(crypto.randomUUID());
          onBought(r.purchase);
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "screen_only") return refuse("form", "L'achat se fait depuis l'écran de My Semisto.");
          if (!(x instanceof ApiError) || x.status === 0 || x.status >= 500)
            return refuse("form", "L'achat n'a pas abouti, ou sa réponse s'est perdue. Regarde tes bons et ton historique dans Mes Semos avant de réessayer.");
          const message = (x.details.error as { message?: string } | undefined)?.message;
          refuse("form", message ?? "L'achat a été refusé.");
        },
      },
    );
  };

  const described = (field: "quantite" | "confirme") => (problem?.champ === field ? `semos-outlet-error-${field}` : undefined);

  return (
    <form noValidate onSubmit={send} className="flex flex-col gap-3" data-testid="semos-outlet-form">
      <div>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre">
          <input
            ref={refs.confirme}
            type="checkbox"
            checked={confirmed}
            onChange={(e) => {
              setConfirmed(e.target.checked);
              if (problem?.champ === "confirme") setProblem(null);
            }}
            aria-invalid={problem?.champ === "confirme" || undefined}
            aria-describedby={described("confirme")}
            className="mt-0.5 h-5 w-5 flex-none accent-prune"
            data-testid="semos-outlet-confirm"
          />
          <span>{d.purchase.confirm}</span>
        </label>
        {problem?.champ === "confirme" && (
          <p id="semos-outlet-error-confirme" className="m-0 mt-1 text-sm font-semibold text-alerte">
            {problem.texte}
          </p>
        )}
      </div>
      <div className="flex flex-wrap items-center gap-3">
        <label htmlFor="semos-outlet-quantity" className="text-sm text-encre-douce">
          Quantité
        </label>
        <input
          ref={refs.quantite}
          id="semos-outlet-quantity"
          type="number"
          inputMode="numeric"
          min={1}
          max={max}
          value={quantity}
          onChange={(e) => setQuantity(e.target.value)}
          aria-invalid={problem?.champ === "quantite" || undefined}
          aria-describedby={described("quantite")}
          className="min-h-11 w-20 rounded-lg border border-filet-champ bg-white px-3 text-[15px] tabular-nums text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
          data-testid="semos-outlet-quantity"
        />
        <button type="submit" aria-disabled={purchase.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`} data-testid="semos-outlet-buy">
          {purchase.isPending ? "Achat en cours…" : "Acheter"}
        </button>
      </div>
      {problem?.champ === "quantite" && (
        <p id="semos-outlet-error-quantite" className="m-0 text-sm font-semibold text-alerte">
          {problem.texte}
        </p>
      )}
      {problem?.champ === "form" && (
        <p key={problem.n} ref={refs.form} tabIndex={-1} role="alert" className="m-0 font-semibold text-alerte focus:outline-none">
          {problem.texte}
        </p>
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <p role="status" className="sr-only">
        {purchase.isPending ? "Achat en cours…" : ""}
      </p>
    </form>
  );
}
