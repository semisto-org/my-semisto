import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useBuyFromOutlet, useSemosOutlet, type SemosOutlet as Debouche } from "../../api/mySemosOutlet";
import { useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { montant } from "../../lib/semos";
import { Vouchers } from "./Vouchers";

// Un débouché des pôles dans la marketplace v2, d'après l'écran My Semisto
// (app/views/my_semisto/semos_outlets/show.html.erb) : ce qu'il donne, son prix,
// le plafond et le stock qui restent, l'achat, et les bons du membre pour ce
// débouché. Acheter est immédiat et définitif (P33) : la case de confirmation
// est obligatoire, et le serveur (`Semos::Purchase`) garde toutes les règles.

const bouton =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const lien = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const pastille = "inline-flex items-center rounded-full px-2 py-0.5 text-xs font-bold";

export function SemosOutlet() {
  const { id } = useParams();
  const outletId = Number(id);
  const requete = useSemosOutlet(outletId);
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const code = requete.error instanceof ApiError ? requete.error.code : null;
  const echec = echecInitial(requete);
  // Arriving on the page (or once it has loaded), focus goes to its title. The
  // failure stays on screen while « Réessayer » works (`ui/Echec`), so the
  // focus never falls to <body> during the retry.
  useFocusALArrivee(d ? `debouche-${d.id}` : echec ? "echec" : null, titre);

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
        <Page d={d} titre={titre} />
      ) : echec ? (
        <>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            {code === "not_found" ? "Débouché introuvable" : "Proposé par Semisto"}
          </h1>
          {code === "asbl_members_only" ? (
            <p className={`${carte} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
          ) : code === "not_found" ? (
            <p className="m-0 text-encre-douce">Ce débouché n'existe pas, ou il n'est plus en vente.</p>
          ) : (
            <Echec quoi="ce débouché" requete={requete} testId="semos-outlet-echec" />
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

function Page({ d, titre }: { d: Debouche; titre: RefObject<HTMLHeadingElement | null> }) {
  const bons = useRef<HTMLHeadingElement>(null);
  const [achete, setAchete] = useState<{ code: string; message: string } | null>(null);
  // Le bon s'affiche sous la page : le focus va à « Mes bons pour ce débouché »,
  // une fois la page relue avec lui (une fois par achat).
  const focusDu = useRef<string | null>(null);
  useEffect(() => {
    if (!achete || focusDu.current === achete.code || !d.vouchers.some((v) => v.code === achete.code)) return;
    focusDu.current = achete.code;
    bons.current?.focus();
  }, [achete, d.vouchers]);
  return (
    <>
      <article className="grid gap-6 md:grid-cols-5" data-testid="marketplace-outlet-page">
        <div className="flex flex-col gap-4 md:order-2 md:col-span-2">
          <p className="m-0 flex flex-wrap items-center gap-2">
            <span className={`${pastille} bg-tuile-lavande text-prune`}>Semisto</span>
            <span className={`${pastille} bg-encre/7 text-encre-douce`}>{d.pole}</span>
          </p>
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,5vw,2.6rem)] font-black leading-tight text-encre focus:outline-none [overflow-wrap:anywhere]">
            {d.title}
          </h1>
          <p className="m-0 text-xl font-bold tabular-nums text-prune" data-testid="marketplace-price">
            {montant(d.price_cents)} Semos l'unité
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
          <Achat d={d} onBought={(r) => setAchete(r)} achete={achete} />
          <p className="m-0 text-sm">
            <Link to="/semos/guide" className={lien}>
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
      {d.vouchers.length > 0 && <Vouchers ref={bons} vouchers={d.vouchers} title="Mes bons pour ce débouché" highlight={achete?.code ?? null} />}
    </>
  );
}

function Achat({ d, onBought, achete }: { d: Debouche; onBought: (r: { code: string; message: string }) => void; achete: { code: string; message: string } | null }) {
  const p = d.purchase;
  return (
    <section aria-labelledby="t-acheter" className={`${carte} flex flex-col gap-3 p-4`} data-testid="semos-outlet">
      <h2 id="t-acheter" className="sr-only">
        Acheter
      </h2>
      {/* Toujours montée : le message de l'achat y est lu dès qu'il arrive. */}
      <p role="status" className={achete ? "m-0 rounded-xl bg-tuile-pousse px-4 py-3 text-sm font-semibold text-ton-succes" : "sr-only"} data-testid="semos-outlet-bought">
        {achete?.message ?? ""}
      </p>
      {p.state === "no_wallet" ? (
        <>
          <p className="m-0 text-sm text-encre-douce">{p.message}</p>
          <p className="m-0">
            <Link to="/semos/charter" className={lien}>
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
              Ton solde : {montant(d.wallet.balance_cents)} Semos. Avec le découvert, tu peux dépenser jusqu'à {montant(d.wallet.spendable_cents)} Semos.
            </p>
          )}
          {p.state === "open" ? (
            <Formulaire d={d} onBought={onBought} />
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

function Formulaire({ d, onBought }: { d: Debouche; onBought: (r: { code: string; message: string }) => void }) {
  const achat = useBuyFromOutlet(d.id);
  const max = d.purchase.max_quantity ?? 1;
  const [quantite, setQuantite] = useState("1");
  const [confirme, setConfirme] = useState(false);
  // One key per filled form: a retry after a lost answer cannot pay twice. A new
  // purchase (after one went through) gets a new key.
  const [cle, setCle] = useState(() => crypto.randomUUID());
  const [probleme, setProbleme] = useState<{ champ: "quantite" | "confirme" | "form"; texte: string; n: number } | null>(null);
  const [annonce, annoncer] = useAnnouncer();
  const refs = { quantite: useRef<HTMLInputElement>(null), confirme: useRef<HTMLInputElement>(null), form: useRef<HTMLParagraphElement>(null) };
  const n = probleme?.n ?? 0;
  useEffect(() => {
    if (probleme) refs[probleme.champ].current?.focus();
  }, [n]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuser = (champ: "quantite" | "confirme" | "form", texte: string) => {
    setProbleme((x) => ({ champ, texte, n: (x?.n ?? 0) + 1 }));
    if (champ !== "form") annoncer(texte);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (achat.isPending) return;
    const q = /^\d+$/.test(quantite.trim()) ? Number(quantite.trim()) : NaN;
    if (!(q >= 1 && q <= max)) return refuser("quantite", max === 1 ? "La quantité est de 1." : `Choisis une quantité entre 1 et ${max}.`);
    if (!confirme) return refuser("confirme", "Coche la case de confirmation avant d'acheter.");
    setProbleme(null);
    annoncer("");
    achat.mutate(
      { quantity: q, idempotencyKey: cle },
      {
        onSuccess: (r) => {
          setConfirme(false);
          setQuantite("1");
          setCle(crypto.randomUUID());
          onBought(r.purchase);
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "screen_only") return refuser("form", "L'achat se fait depuis l'écran de My Semisto.");
          if (!(x instanceof ApiError) || x.status === 0 || x.status >= 500)
            return refuser("form", "L'achat n'a pas abouti, ou sa réponse s'est perdue. Regarde tes bons et ton historique dans Mes Semos avant de réessayer.");
          const message = (x.details.error as { message?: string } | undefined)?.message;
          refuser("form", message ?? "L'achat a été refusé.");
        },
      },
    );
  };

  const decrit = (champ: "quantite" | "confirme") => (probleme?.champ === champ ? `semos-outlet-error-${champ}` : undefined);

  return (
    <form noValidate onSubmit={envoyer} className="flex flex-col gap-3" data-testid="semos-outlet-form">
      <div>
        <label className="flex min-h-11 items-start gap-3 text-sm text-encre">
          <input
            ref={refs.confirme}
            type="checkbox"
            checked={confirme}
            onChange={(e) => {
              setConfirme(e.target.checked);
              if (probleme?.champ === "confirme") setProbleme(null);
            }}
            aria-invalid={probleme?.champ === "confirme" || undefined}
            aria-describedby={decrit("confirme")}
            className="mt-0.5 h-5 w-5 flex-none accent-prune"
            data-testid="semos-outlet-confirm"
          />
          <span>{d.purchase.confirm}</span>
        </label>
        {probleme?.champ === "confirme" && (
          <p id="semos-outlet-error-confirme" className="m-0 mt-1 text-sm font-semibold text-alerte">
            {probleme.texte}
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
          value={quantite}
          onChange={(e) => setQuantite(e.target.value)}
          aria-invalid={probleme?.champ === "quantite" || undefined}
          aria-describedby={decrit("quantite")}
          className="min-h-11 w-20 rounded-lg border border-filet-champ bg-white px-3 text-[15px] tabular-nums text-encre focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte"
          data-testid="semos-outlet-quantity"
        />
        <button type="submit" aria-disabled={achat.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`} data-testid="semos-outlet-buy">
          {achat.isPending ? "Achat en cours…" : "Acheter"}
        </button>
      </div>
      {probleme?.champ === "quantite" && (
        <p id="semos-outlet-error-quantite" className="m-0 text-sm font-semibold text-alerte">
          {probleme.texte}
        </p>
      )}
      {probleme?.champ === "form" && (
        <p key={probleme.n} ref={refs.form} tabIndex={-1} role="alert" className="m-0 font-semibold text-alerte focus:outline-none">
          {probleme.texte}
        </p>
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
      <p role="status" className="sr-only">
        {achat.isPending ? "Achat en cours…" : ""}
      </p>
    </form>
  );
}
