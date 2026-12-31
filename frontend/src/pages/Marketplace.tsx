import { useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useMyMarketplace, type Announcement, type Outlet, type MarketplaceFilters, type AnnouncementKind, type AnnouncementPayment } from "../api/myMarketplace";
import { amount } from "../lib/semos";
import { Breadcrumb } from "../ui/Navigation";
import { Vouchers } from "./semos/Vouchers";

// La marketplace des membres en v2, en lecture : la grille des annonces que
// la v1 me montre (`MySemisto::MarketplaceController#index`), tous mes hubs
// d'adhésion réunis, avec « Proposé par Semisto » (les débouchés des pôles,
// 2026-11-03). Les filtres de la v1 (Tout, Proposé par Semisto, un type, Mes
// annonces) et la recherche vivent dans l'URL. Une annonce s'ouvre en v2
// (`/marketplace/:id`), où son auteur la corrige ; on publie aussi en v2. Un
// débouché de Semisto aussi (`/marketplace/semisto/:id`), avec le solde et les
// bons sous « Proposé par Semisto » ; la modération des annonces aussi (`/marketplace/review`).

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune";
const badgeClass = "rounded-full px-2 py-0.5 text-xs font-bold";
const stretchedLinkClass =
  "text-encre no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-prune";

const KINDS: [AnnouncementKind, string][] = [
  ["product", "Produits"],
  ["service", "Services"],
  ["rental", "Locations"],
];

const PAYMENTS: [AnnouncementPayment, string][] = [
  ["semos", "En Semos"],
  ["donation", "Don à Semisto"],
];

const quoteMarks = (text: string) => `« ${text} »`;

function readFilters(params: URLSearchParams): MarketplaceFilters {
  const semisto = params.get("filter") === "semisto";
  const mine = !semisto && params.get("filter") === "mine";
  const kind = params.get("kind");
  const kindValue = !semisto && !mine && KINDS.some(([g]) => g === kind) ? (kind as AnnouncementKind) : null;
  const q = (params.get("q") ?? "").trim().slice(0, 100);
  const pay = PAYMENTS.find(([p]) => p === params.get("pay"))?.[0] ?? null;
  // « Validées seulement » retiré de l'écran (Michael, 2026-12-16) : un ancien lien `validated=1` est ignoré.
  const validated = false;
  return { semisto, mine, kind: kindValue, q: q || null, pay, validated };
}

// Les filtres actifs, nommés : « Locations, « figue » ».
function namedFilters(f: MarketplaceFilters): string {
  const parts: string[] = [];
  if (f.semisto) parts.push("Proposé par Semisto");
  if (f.mine) parts.push("Mes annonces");
  if (f.kind) parts.push(KINDS.find(([g]) => g === f.kind)![1]);
  if (f.q) parts.push(quoteMarks(f.q));
  if (f.pay) parts.push(PAYMENTS.find(([p]) => p === f.pay)![1]);
  if (f.validated) parts.push("Validées seulement");
  return parts.join(", ");
}

const plural = (n: number, word: string) => `${n} ${word}${n > 1 ? "s" : ""}`;

export function Marketplace() {
  // Les filtres sont un état de l'écran, lu dans l'URL à l'arrivée puis recopié
  // dans l'URL par `history.replaceState` : le lien reste partageable, sans
  // navigation du routeur à chaque clic.
  const [params] = useSearchParams();
  const [filters, setFilters] = useState(() => readFilters(params));
  const query = useMyMarketplace(filters);
  const [input, setInput] = useState(filters.q ?? "");
  const title = useRef<HTMLHeadingElement>(null);
  // Un choix de filtre s'annonce, « Tout » compris ; l'arrivée sans filtre, non.
  const [announce, setAnnounce] = useState(false);
  // Après un « Réessayer » qui échoue encore, l'alerte change de texte.
  const [followUp, setFollowUp] = useState(false);

  const retry = () => {
    if (query.isFetching) return;
    setFollowUp(true);
    // Le focus va au titre seulement si la liste revient ; sinon il reste sur le bouton.
    void query.refetch().then((r) => {
      if (r.isError) return;
      setFollowUp(false);
      title.current?.focus();
    });
  };

  const data = query.data;
  const severalHubs = (data?.hubs.length ?? 0) > 1;
  const hubName = (id: number) => (severalHubs ? (data?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const filter = filters.semisto || !!filters.mine || filters.kind !== null || filters.q !== null || !!filters.pay || !!filters.validated;
  // « Proposé par Semisto » et « Mes annonces » seuls ne sont pas une recherche : leur texte vide est le leur.
  const search = filters.q !== null || !!filters.pay || !!filters.validated;

  const apply = (next: MarketplaceFilters) => {
    setAnnounce(true);
    setFilters(next);
    setInput(next.q ?? "");
    const n = new URLSearchParams();
    if (next.semisto) n.set("filter", "semisto");
    else if (next.mine) n.set("filter", "mine");
    else if (next.kind) n.set("kind", next.kind);
    if (next.q) n.set("q", next.q);
    if (next.pay) n.set("pay", next.pay);
    if (next.validated) n.set("validated", "1");
    const search = n.toString();
    window.history.replaceState(window.history.state, "", `${window.location.pathname}${search ? `?${search}` : ""}${window.location.hash}`);
  };

  const change = (continuation: {
    semisto?: boolean;
    mine?: boolean;
    kind?: AnnouncementKind | null;
    q?: string | null;
    pay?: AnnouncementPayment | null;
    validated?: boolean;
  }) => {
    const semisto = continuation.semisto ?? false;
    const mine = !semisto && (continuation.mine ?? false);
    apply({
      semisto,
      mine,
      kind: semisto || mine ? null : (continuation.kind ?? null),
      q: continuation.q === undefined ? filters.q : continuation.q,
      pay: continuation.pay === undefined ? filters.pay : continuation.pay,
      validated: continuation.validated === undefined ? filters.validated : continuation.validated,
    });
  };

  const runSearch = (e: FormEvent) => {
    e.preventDefault();
    change({ semisto: filters.semisto, mine: filters.mine, kind: filters.kind, q: input.trim().slice(0, 100) || null });
  };

  const allRemove = () => {
    apply({ semisto: false, mine: false, kind: null, q: null, pay: null, validated: false });
    title.current?.focus();
  };

  // Sans données, une relance repasse la requête en « pending » : on garde
  // l'alerte et son bouton à l'écran (et le focus dessus) tant qu'elle court.
  const inFollowUp = followUp && query.isFetching && !data;
  const announcements = data?.announcements ?? [];
  const outlets = data?.debouches ?? [];
  const result =
    data && !query.isPlaceholderData && (filter || announce)
      ? `${namedFilters(filters) || "Tout"} : ${filters.semisto ? plural(outlets.length, "proposition") : plural(announcements.length, "annonce")}.`
      : "";

  const tabs: { libelle: string; actif: boolean; go: () => void }[] = [
    { libelle: "Tout", actif: !filters.semisto && !filters.mine && !filters.kind, go: () => change({}) },
    { libelle: "Proposé par Semisto", actif: filters.semisto, go: () => change({ semisto: true }) },
    ...KINDS.map(([g, label]) => ({ libelle: label, actif: filters.kind === g, go: () => change({ kind: g }) })),
    { libelle: "Mes annonces", actif: !!filters.mine, go: () => change({ mine: true }) },
  ];

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: "Marketplace" }]} />
      <header className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1 basis-72">
          <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
            Marketplace
          </h1>
          <p className="m-0 mt-1 max-w-2xl text-encre-douce">
            Ce que les membres proposent aux membres : produits, savoir-faire et outils en lien avec le jardin-forêt, en Semos ou contre un don à Semisto.
          </p>
        </div>
        <nav data-page-actions="" aria-label="Actions de la marketplace" className="flex flex-wrap gap-2">
          {data?.moderation && (
            <Link to="/marketplace/review" className={`${buttonClass} border border-encre/14 bg-white text-prune`}>
              Modération
              {data.moderation.to_reread > 0 && " "}
              {data.moderation.to_reread > 0 && <span className="ml-1 font-normal text-encre-douce">({data.moderation.to_reread} à relire)</span>}
            </Link>
          )}
          <Link to="/marketplace/orders" className={`${buttonClass} border border-encre/14 bg-white text-prune`}>
            Mes échanges
          </Link>
          <Link to="/marketplace/new" className={`${buttonClass.replace("rounded-full", "rounded-icone")} gap-2 bg-vert-action px-4 text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Proposer une annonce
          </Link>
        </nav>
      </header>

      <p role="status" className="sr-only">
        {result}
      </p>

      <form role="search" onSubmit={runSearch} className="flex flex-wrap items-center gap-2">
        <label className="flex min-w-0 flex-1 basis-56 items-center">
          <span className="sr-only">Chercher dans la marketplace</span>
          <input
            type="search"
            value={input}
            maxLength={100}
            onChange={(e) => setInput(e.target.value)}
            placeholder="Confiture, greffe, taille-haie…"
            className="min-h-11 w-full rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune"
          />
        </label>
        <label className="flex items-center">
          <span className="sr-only">Mode de paiement</span>
          <select
            value={filters.pay ?? ""}
            onChange={(e) => change({ semisto: filters.semisto, mine: filters.mine, kind: filters.kind, pay: (PAYMENTS.find(([p]) => p === e.target.value)?.[0] ?? null) as AnnouncementPayment | null })}
            className="min-h-11 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre focus-visible:outline-2 focus-visible:outline-prune"
          >
            <option value="">Tous les paiements</option>
            {PAYMENTS.map(([value, label]) => (
              <option key={value} value={value}>
                {label}
              </option>
            ))}
          </select>
        </label>
        <button type="submit" className={`${buttonClass} bg-encre px-4 text-white`}>
          Chercher
        </button>
      </form>

      <div role="group" aria-label="Filtrer les annonces" className="flex flex-wrap gap-2">
        {tabs.map((o) => (
          <button
            key={o.libelle}
            type="button"
            aria-pressed={o.actif}
            onClick={o.go}
            className={`inline-flex min-h-11 items-center rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-prune ${o.actif ? "border-prune bg-encre text-white" : "border-encre/14 bg-white text-encre-douce hover:border-prune hover:text-encre"}`}
          >
            {o.libelle}
          </button>
        ))}
      </div>

      {query.isError || inFollowUp ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{followUp && !inFollowUp ? "Toujours impossible de charger la marketplace." : "Impossible de charger la marketplace."}</p>
          <button
            type="button"
            onClick={retry}
            aria-disabled={inFollowUp}
            aria-busy={inFollowUp}
            className={`${buttonClass} bg-encre px-4 text-white aria-disabled:cursor-wait`}
          >
            Réessayer
          </button>
        </div>
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement de la marketplace…
        </p>
      ) : filter && !((filters.semisto || filters.mine) && !search) && announcements.length === 0 && outlets.length === 0 ? (
        <EmptyState filtres={filters} allRemove={allRemove} />
      ) : (
        <>
          {(filters.semisto || outlets.length > 0) && (
            <section aria-labelledby="t-semisto" className="flex flex-col gap-3">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <h2 id="t-semisto" className="m-0 text-xl font-black text-encre">
                  Proposé par Semisto
                </h2>
                {!filters.semisto && (
                  <button type="button" onClick={() => change({ semisto: true })} className="min-h-11 text-sm font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
                    Tout ce que propose Semisto
                  </button>
                )}
              </div>
              <p className="m-0 text-sm text-encre-douce">
                Ce que les pôles de Semisto te proposent en Semos : plants, places aux activités, visites. Tes Semos partent à l'achat, et tu reçois un bon à présenter au pôle.
              </p>
              {filters.semisto && data?.semos && (
                <p className="m-0 text-sm text-encre-douce" data-testid="semos-outlets-spendable">
                  {data.semos.wallet ? (
                    `Ton solde : ${amount(data.semos.wallet.balance_cents)} Semos. Avec le découvert, tu peux dépenser jusqu'à ${amount(data.semos.wallet.spendable_cents)} Semos.`
                  ) : (
                    <>
                      Pour dépenser des Semos, active d'abord ton portefeuille.{" "}
                      <Link to="/semos/charter" className="inline-flex min-h-11 items-center font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune">
                        Activer mon portefeuille
                      </Link>
                    </>
                  )}
                </p>
              )}
              {outlets.length === 0 ? (
                <p className="m-0 text-encre-douce">Aucun pôle ne propose encore de débouché en Semos. Ils apparaîtront ici dès qu'un pôle en ouvre un.</p>
              ) : (
                <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 xl:grid-cols-3">
                  {outlets.map((d) => (
                    <OutletCard key={d.id} d={d} hub={hubName(d.hub_id)} />
                  ))}
                </ul>
              )}
            </section>
          )}
          {filters.semisto && data?.semos && (
            <>
              <Vouchers vouchers={data.semos.vouchers} />
              <p className="m-0 text-sm">
                <Link to="/semos/guide" className="inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune">
                  Lire le guide des Semos
                </Link>
              </p>
            </>
          )}
          {!filters.semisto && (
            <section aria-labelledby="t-annonces" className="flex flex-col gap-3">
              <h2 id="t-annonces" className="m-0 text-xl font-black text-encre">
                Annonces des membres
              </h2>
              <p className="m-0 text-sm font-bold text-encre-douce">
                {announcements.length === 0 ? "Aucune annonce" : plural(announcements.length, "annonce")}
              </p>
              {announcements.length === 0 ? (
                filters.mine && !search ? (
                  <p className="m-0 text-encre-douce">Tu n'as encore publié aucune annonce.</p>
                ) : filter ? (
                  <EmptyState filtres={filters} allRemove={allRemove} />
                ) : (
                  <p className="m-0 text-encre-douce">Aucune annonce pour le moment. Tu fais de la confiture, des greffes ou tu prêtes un outil ? Lance-toi.</p>
                )
              ) : (
                <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 xl:grid-cols-3">
                  {announcements.map((a) => (
                    <AnnouncementCard key={a.id} a={a} hub={hubName(a.hub_id)} />
                  ))}
                </ul>
              )}
            </section>
          )}
        </>
      )}
    </div>
  );
}

function EmptyState({ filtres: filters, allRemove }: { filtres: MarketplaceFilters; allRemove: () => void }) {
  return (
    <div className="flex flex-wrap items-center gap-3">
      <p className="m-0 text-encre-douce [overflow-wrap:anywhere]">
        {filters.semisto ? "Semisto ne propose rien" : "Aucune annonce"} pour ces filtres : {namedFilters(filters)}. Essaie un autre mot, ou retire un filtre.
      </p>
      <button type="button" onClick={allRemove} className={`${buttonClass} border border-encre/14 bg-white text-prune`}>
        Retirer les filtres
      </button>
    </div>
  );
}

function AnnouncementCard({ a, hub }: { a: Announcement; hub: string | null }) {
  return (
    <li className="relative flex flex-col overflow-hidden rounded-2xl border border-encre/10 bg-white shadow-sm">
      <div className="aspect-[4/3] w-full overflow-hidden bg-tuile-lavande">
        {a.photo_url ? (
          <img src={a.photo_url} alt="" loading="lazy" className="h-full w-full object-cover" />
        ) : (
          <span aria-hidden="true" className="flex h-full w-full items-center justify-center text-4xl text-prune/40">
            ❦
          </span>
        )}
      </div>
      <div className="flex flex-1 flex-col gap-2 p-4">
        <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
          <Link to={`/marketplace/${a.id}`} className={stretchedLinkClass}>
            {a.title}
          </Link>
        </h3>
        <p className="order-first m-0 flex flex-wrap items-center gap-2">
          <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>{a.kind_label}</span>
          {a.status === "withdrawn" ? (
            <span className={`${badgeClass} bg-tuile-rose text-ton-erreur`}>Retirée par la modération</span>
          ) : a.status === "archived" ? (
            <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>Retirée</span>
          ) : a.validated ? (
            <span className={`${badgeClass} bg-tuile-pousse text-ton-succes`}>Validée</span>
          ) : (
            <span className={`${badgeClass} bg-tuile-ble text-ton-attention`}>Pas encore validée</span>
          )}
          {hub && <span className={`${badgeClass} bg-tuile-lavande text-prune`}>{hub}</span>}
        </p>
        <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
          par {a.author.name}
        </p>
        <p className="m-0 font-bold tabular-nums text-prune [overflow-wrap:anywhere]">{a.price}</p>
        <p className="m-0 mt-auto flex flex-wrap gap-x-4 gap-y-1 pt-1 text-xs text-encre-douce [overflow-wrap:anywhere]">
          <span>{a.location}</span>
          <span>{a.stock}</span>
        </p>
      </div>
    </li>
  );
}

function OutletCard({ d, hub }: { d: Outlet; hub: string | null }) {
  return (
    <li className="relative flex flex-col gap-2 overflow-hidden rounded-2xl border border-encre/10 bg-white p-4 shadow-sm">
      <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        <Link to={`/marketplace/semisto/${d.id}`} className={stretchedLinkClass}>
          {d.title}
        </Link>
      </h3>
      <p className="order-first m-0 flex flex-wrap items-center gap-2">
        <span className={`${badgeClass} bg-tuile-lavande text-prune`}>Semisto</span>
        <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>{d.pole}</span>
        {hub && <span className={`${badgeClass} bg-tuile-lavande text-prune`}>{hub}</span>}
      </p>
      {d.description && <p className="m-0 line-clamp-2 text-sm text-encre-douce [overflow-wrap:anywhere]">{d.description}</p>}
      <p className="m-0 font-bold tabular-nums text-prune">{d.price}</p>
      <p className="m-0 mt-auto flex flex-wrap gap-x-4 gap-y-1 pt-1 text-xs text-encre-douce">
        {d.details.map((x) => (
          <span key={x}>{x}</span>
        ))}
        <span className="ml-auto font-bold text-prune">
          Voir et acheter
        </span>
      </p>
    </li>
  );
}
