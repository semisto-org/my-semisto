import { useRef, useState, type FormEvent } from "react";
import { Link, useSearchParams } from "react-router";
import { useMaMarketplace, type Annonce, type Debouche, type FiltresMarketplace, type GenreAnnonce, type PaiementAnnonce } from "../api/myMarketplace";
import { montant } from "../lib/semos";
import { Vouchers } from "./semos/Vouchers";

// La marketplace des membres en v2, en lecture : la grille des annonces que
// la v1 me montre (`MySemisto::MarketplaceController#index`), tous mes hubs
// d'adhésion réunis, avec « Proposé par Semisto » (les débouchés des pôles,
// 2026-11-03). Les filtres de la v1 (Tout, Proposé par Semisto, un type, Mes
// annonces) et la recherche vivent dans l'URL. Une annonce s'ouvre en v2
// (`/marketplace/:id`), où son auteur la corrige ; on publie aussi en v2. Un
// débouché de Semisto aussi (`/marketplace/semisto/:id`), avec le solde et les
// bons sous « Proposé par Semisto » ; la modération des annonces aussi (`/marketplace/review`).

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-3 text-[15px] font-bold no-underline focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const lienEtire =
  "text-loam-900 no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] hover:underline focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-brand-600";

const GENRES: [GenreAnnonce, string][] = [
  ["product", "Produits"],
  ["service", "Services"],
  ["rental", "Locations"],
];

const PAIEMENTS: [PaiementAnnonce, string][] = [
  ["semos", "En Semos"],
  ["donation", "Don à Semisto"],
];

const guillemets = (texte: string) => `« ${texte} »`;

function lireFiltres(params: URLSearchParams): FiltresMarketplace {
  const semisto = params.get("filter") === "semisto";
  const mine = !semisto && params.get("filter") === "mine";
  const kind = params.get("kind");
  const genre = !semisto && !mine && GENRES.some(([g]) => g === kind) ? (kind as GenreAnnonce) : null;
  const q = (params.get("q") ?? "").trim().slice(0, 100);
  const pay = PAIEMENTS.find(([p]) => p === params.get("pay"))?.[0] ?? null;
  const validated = ["1", "true"].includes(params.get("validated") ?? "");
  return { semisto, mine, kind: genre, q: q || null, pay, validated };
}

// Les filtres actifs, nommés : « Locations, « figue » ».
function filtresNommes(f: FiltresMarketplace): string {
  const parts: string[] = [];
  if (f.semisto) parts.push("Proposé par Semisto");
  if (f.mine) parts.push("Mes annonces");
  if (f.kind) parts.push(GENRES.find(([g]) => g === f.kind)![1]);
  if (f.q) parts.push(guillemets(f.q));
  if (f.pay) parts.push(PAIEMENTS.find(([p]) => p === f.pay)![1]);
  if (f.validated) parts.push("Validées seulement");
  return parts.join(", ");
}

const pluriel = (n: number, mot: string) => `${n} ${mot}${n > 1 ? "s" : ""}`;

export function Marketplace() {
  // Les filtres sont un état de l'écran, lu dans l'URL à l'arrivée puis recopié
  // dans l'URL par `history.replaceState` : le lien reste partageable, sans
  // navigation du routeur à chaque clic.
  const [params] = useSearchParams();
  const [filtres, setFiltres] = useState(() => lireFiltres(params));
  const requete = useMaMarketplace(filtres);
  const [saisie, setSaisie] = useState(filtres.q ?? "");
  const titre = useRef<HTMLHeadingElement>(null);
  // Un choix de filtre s'annonce, « Tout » compris ; l'arrivée sans filtre, non.
  const [annoncer, setAnnoncer] = useState(false);
  // Après un « Réessayer » qui échoue encore, l'alerte change de texte.
  const [relance, setRelance] = useState(false);

  const reessayer = () => {
    if (requete.isFetching) return;
    setRelance(true);
    // Le focus va au titre seulement si la liste revient ; sinon il reste sur le bouton.
    void requete.refetch().then((r) => {
      if (r.isError) return;
      setRelance(false);
      titre.current?.focus();
    });
  };

  const donnees = requete.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const filtre = filtres.semisto || !!filtres.mine || filtres.kind !== null || filtres.q !== null || !!filtres.pay || !!filtres.validated;
  // « Proposé par Semisto » et « Mes annonces » seuls ne sont pas une recherche : leur texte vide est le leur.
  const recherche = filtres.q !== null || !!filtres.pay || !!filtres.validated;

  const appliquer = (suivants: FiltresMarketplace) => {
    setAnnoncer(true);
    setFiltres(suivants);
    setSaisie(suivants.q ?? "");
    const n = new URLSearchParams();
    if (suivants.semisto) n.set("filter", "semisto");
    else if (suivants.mine) n.set("filter", "mine");
    else if (suivants.kind) n.set("kind", suivants.kind);
    if (suivants.q) n.set("q", suivants.q);
    if (suivants.pay) n.set("pay", suivants.pay);
    if (suivants.validated) n.set("validated", "1");
    const recherche = n.toString();
    window.history.replaceState(window.history.state, "", `${window.location.pathname}${recherche ? `?${recherche}` : ""}${window.location.hash}`);
  };

  const changer = (suite: {
    semisto?: boolean;
    mine?: boolean;
    kind?: GenreAnnonce | null;
    q?: string | null;
    pay?: PaiementAnnonce | null;
    validated?: boolean;
  }) => {
    const semisto = suite.semisto ?? false;
    const mine = !semisto && (suite.mine ?? false);
    appliquer({
      semisto,
      mine,
      kind: semisto || mine ? null : (suite.kind ?? null),
      q: suite.q === undefined ? filtres.q : suite.q,
      pay: suite.pay === undefined ? filtres.pay : suite.pay,
      validated: suite.validated === undefined ? filtres.validated : suite.validated,
    });
  };

  const chercher = (e: FormEvent) => {
    e.preventDefault();
    changer({ semisto: filtres.semisto, mine: filtres.mine, kind: filtres.kind, q: saisie.trim().slice(0, 100) || null });
  };

  const toutRetirer = () => {
    appliquer({ semisto: false, mine: false, kind: null, q: null, pay: null, validated: false });
    titre.current?.focus();
  };

  // Sans données, une relance repasse la requête en « pending » : on garde
  // l'alerte et son bouton à l'écran (et le focus dessus) tant qu'elle court.
  const enRelance = relance && requete.isFetching && !donnees;
  const annonces = donnees?.annonces ?? [];
  const debouches = donnees?.debouches ?? [];
  const resultat =
    donnees && !requete.isPlaceholderData && (filtre || annoncer)
      ? `${filtresNommes(filtres) || "Tout"} : ${filtres.semisto ? pluriel(debouches.length, "proposition") : pluriel(annonces.length, "annonce")}.`
      : "";

  const onglets: { libelle: string; actif: boolean; aller: () => void }[] = [
    { libelle: "Tout", actif: !filtres.semisto && !filtres.mine && !filtres.kind, aller: () => changer({}) },
    { libelle: "Proposé par Semisto", actif: filtres.semisto, aller: () => changer({ semisto: true }) },
    ...GENRES.map(([g, libelle]) => ({ libelle, actif: filtres.kind === g, aller: () => changer({ kind: g }) })),
    { libelle: "Mes annonces", actif: !!filtres.mine, aller: () => changer({ mine: true }) },
  ];

  return (
    <div className="flex max-w-[1280px] flex-col gap-5 pb-10">
      <header className="flex flex-wrap items-start justify-between gap-3">
        <div className="min-w-0 flex-1 basis-72">
          <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
            Marketplace
          </h1>
          <p className="m-0 mt-1 max-w-2xl text-loam-700">
            Ce que les membres proposent aux membres : produits, savoir-faire et outils en lien avec le jardin-forêt, en Semos ou contre un don à Semisto.
          </p>
        </div>
        <nav aria-label="Actions de la marketplace" className="flex flex-wrap gap-2">
          {donnees?.moderation && (
            <Link to="/marketplace/review" className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
              Modération
              {donnees.moderation.a_relire > 0 && " "}
              {donnees.moderation.a_relire > 0 && <span className="ml-1 font-normal text-loam-700">({donnees.moderation.a_relire} à relire)</span>}
            </Link>
          )}
          <Link to="/marketplace/orders" className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
            Mes échanges
          </Link>
          <Link to="/marketplace/new" className={`${bouton} gap-2 bg-brand-600 px-4 text-white`}>
            <span aria-hidden="true">+</span>Proposer une annonce
          </Link>
        </nav>
      </header>

      <p role="status" className="sr-only">
        {resultat}
      </p>

      <form role="search" onSubmit={chercher} className="flex flex-wrap items-center gap-2">
        <label className="flex min-w-0 flex-1 basis-56 items-center">
          <span className="sr-only">Chercher dans la marketplace</span>
          <input
            type="search"
            value={saisie}
            maxLength={100}
            onChange={(e) => setSaisie(e.target.value)}
            placeholder="Confiture, greffe, taille-haie…"
            className="min-h-11 w-full rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 focus-visible:outline-2 focus-visible:outline-brand-600"
          />
        </label>
        <label className="flex items-center">
          <span className="sr-only">Mode de paiement</span>
          <select
            value={filtres.pay ?? ""}
            onChange={(e) => changer({ semisto: filtres.semisto, mine: filtres.mine, kind: filtres.kind, pay: (PAIEMENTS.find(([p]) => p === e.target.value)?.[0] ?? null) as PaiementAnnonce | null })}
            className="min-h-11 rounded-lg border border-loam-900/15 bg-white px-3 text-[15px] text-loam-900 focus-visible:outline-2 focus-visible:outline-brand-600"
          >
            <option value="">Tous les paiements</option>
            {PAIEMENTS.map(([valeur, libelle]) => (
              <option key={valeur} value={valeur}>
                {libelle}
              </option>
            ))}
          </select>
        </label>
        <label className="inline-flex min-h-11 items-center gap-2 text-sm text-loam-700">
          <input
            type="checkbox"
            checked={!!filtres.validated}
            onChange={(e) => changer({ semisto: filtres.semisto, mine: filtres.mine, kind: filtres.kind, validated: e.target.checked })}
            className="h-5 w-5 accent-brand-600 focus-visible:outline-2 focus-visible:outline-brand-600"
          />
          Validées seulement
        </label>
        <button type="submit" className={`${bouton} bg-brand-600 px-4 text-white`}>
          Chercher
        </button>
      </form>

      <div role="group" aria-label="Filtrer les annonces" className="flex flex-wrap gap-2">
        {onglets.map((o) => (
          <button
            key={o.libelle}
            type="button"
            aria-pressed={o.actif}
            onClick={o.aller}
            className={`inline-flex min-h-11 items-center rounded-full border px-3 text-sm font-bold focus-visible:outline-2 focus-visible:outline-brand-600 ${o.actif ? "border-brand-600 bg-brand-600 text-white" : "border-loam-900/15 bg-white text-loam-700 hover:border-brand-600 hover:text-brand-700"}`}
          >
            {o.libelle}
          </button>
        ))}
      </div>

      {requete.isError || enRelance ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">{relance && !enRelance ? "Toujours impossible de charger la marketplace." : "Impossible de charger la marketplace."}</p>
          <button
            type="button"
            onClick={reessayer}
            aria-disabled={enRelance}
            aria-busy={enRelance}
            className={`${bouton} bg-brand-600 px-4 text-white aria-disabled:cursor-wait`}
          >
            Réessayer
          </button>
        </div>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-600">
          Chargement de la marketplace…
        </p>
      ) : filtre && !((filtres.semisto || filtres.mine) && !recherche) && annonces.length === 0 && debouches.length === 0 ? (
        <Vide filtres={filtres} toutRetirer={toutRetirer} />
      ) : (
        <>
          {(filtres.semisto || debouches.length > 0) && (
            <section aria-labelledby="t-semisto" className="flex flex-col gap-3">
              <div className="flex flex-wrap items-baseline justify-between gap-2">
                <h2 id="t-semisto" className="m-0 text-xl font-black text-brand-800">
                  Proposé par Semisto
                </h2>
                {!filtres.semisto && (
                  <button type="button" onClick={() => changer({ semisto: true })} className="min-h-11 text-sm font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
                    Tout ce que propose Semisto
                  </button>
                )}
              </div>
              <p className="m-0 text-sm text-loam-700">
                Ce que les pôles de Semisto te proposent en Semos : plants, places aux activités, visites. Tes Semos partent à l'achat, et tu reçois un bon à présenter au pôle.
              </p>
              {filtres.semisto && donnees?.semos && (
                <p className="m-0 text-sm text-loam-700" data-testid="semos-outlets-spendable">
                  {donnees.semos.wallet ? (
                    `Ton solde : ${montant(donnees.semos.wallet.balance_cents)} Semos. Avec le découvert, tu peux dépenser jusqu'à ${montant(donnees.semos.wallet.spendable_cents)} Semos.`
                  ) : (
                    <>
                      Pour dépenser des Semos, active d'abord ton portefeuille.{" "}
                      <Link to="/semos/charter" className="inline-flex min-h-11 items-center font-bold text-brand-700 underline focus-visible:outline-2 focus-visible:outline-brand-600">
                        Activer mon portefeuille
                      </Link>
                    </>
                  )}
                </p>
              )}
              {debouches.length === 0 ? (
                <p className="m-0 text-loam-700">Aucun pôle ne propose encore de débouché en Semos. Ils apparaîtront ici dès qu'un pôle en ouvre un.</p>
              ) : (
                <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 xl:grid-cols-3">
                  {debouches.map((d) => (
                    <CarteDebouche key={d.id} d={d} hub={nomDuHub(d.hub_id)} />
                  ))}
                </ul>
              )}
            </section>
          )}
          {filtres.semisto && donnees?.semos && (
            <>
              <Vouchers vouchers={donnees.semos.vouchers} />
              <p className="m-0 text-sm">
                <Link to="/semos/guide" className="inline-flex min-h-11 items-center font-bold text-brand-700 underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600">
                  Lire le guide des Semos
                </Link>
              </p>
            </>
          )}
          {!filtres.semisto && (
            <section aria-labelledby="t-annonces" className="flex flex-col gap-3">
              <h2 id="t-annonces" className="m-0 text-xl font-black text-brand-800">
                Annonces des membres
              </h2>
              <p className="m-0 text-sm font-bold text-loam-700">
                {annonces.length === 0 ? "Aucune annonce" : pluriel(annonces.length, "annonce")}
              </p>
              {annonces.length === 0 ? (
                filtres.mine && !recherche ? (
                  <p className="m-0 text-loam-700">Tu n'as encore publié aucune annonce.</p>
                ) : filtre ? (
                  <Vide filtres={filtres} toutRetirer={toutRetirer} />
                ) : (
                  <p className="m-0 text-loam-700">Aucune annonce pour le moment. Tu fais de la confiture, des greffes ou tu prêtes un outil ? Lance-toi.</p>
                )
              ) : (
                <ul className="m-0 grid list-none grid-cols-1 gap-4 p-0 sm:grid-cols-2 xl:grid-cols-3">
                  {annonces.map((a) => (
                    <CarteAnnonce key={a.id} a={a} hub={nomDuHub(a.hub_id)} />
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

function Vide({ filtres, toutRetirer }: { filtres: FiltresMarketplace; toutRetirer: () => void }) {
  return (
    <div className="flex flex-wrap items-center gap-3">
      <p className="m-0 text-loam-700 [overflow-wrap:anywhere]">
        {filtres.semisto ? "Semisto ne propose rien" : "Aucune annonce"} pour ces filtres : {filtresNommes(filtres)}. Essaie un autre mot, ou retire un filtre.
      </p>
      <button type="button" onClick={toutRetirer} className={`${bouton} border border-loam-900/15 bg-white text-brand-700`}>
        Retirer les filtres
      </button>
    </div>
  );
}

function CarteAnnonce({ a, hub }: { a: Annonce; hub: string | null }) {
  return (
    <li className="relative flex flex-col overflow-hidden rounded-2xl border border-loam-900/10 bg-white shadow-sm">
      <div className="aspect-[4/3] w-full overflow-hidden bg-brand-50">
        {a.photo_url ? (
          <img src={a.photo_url} alt="" loading="lazy" className="h-full w-full object-cover" />
        ) : (
          <span aria-hidden="true" className="flex h-full w-full items-center justify-center text-4xl text-brand-300">
            ❦
          </span>
        )}
      </div>
      <div className="flex flex-1 flex-col gap-2 p-4">
        <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
          <Link to={`/marketplace/${a.id}`} className={lienEtire}>
            {a.title}
          </Link>
        </h3>
        <p className="order-first m-0 flex flex-wrap items-center gap-2">
          <span className={`${pastille} bg-loam-100 text-loam-700`}>{a.kind_label}</span>
          {a.status === "withdrawn" ? (
            <span className={`${pastille} bg-danger-50 text-danger-700`}>Retirée par la modération</span>
          ) : a.status === "archived" ? (
            <span className={`${pastille} bg-loam-100 text-loam-700`}>Retirée</span>
          ) : a.validated ? (
            <span className={`${pastille} bg-feuille-50 text-feuille-700`}>Validée</span>
          ) : (
            <span className={`${pastille} bg-humus-100 text-humus-700`}>Pas encore validée</span>
          )}
          {hub && <span className={`${pastille} bg-brand-50 text-brand-700`}>{hub}</span>}
        </p>
        <p className="m-0 text-sm text-loam-700 [overflow-wrap:anywhere]">
          par {a.author.name}
        </p>
        <p className="m-0 font-bold tabular-nums text-brand-700 [overflow-wrap:anywhere]">{a.price}</p>
        <p className="m-0 mt-auto flex flex-wrap gap-x-4 gap-y-1 pt-1 text-xs text-loam-700 [overflow-wrap:anywhere]">
          <span>{a.location}</span>
          <span>{a.stock}</span>
        </p>
      </div>
    </li>
  );
}

function CarteDebouche({ d, hub }: { d: Debouche; hub: string | null }) {
  return (
    <li className="relative flex flex-col gap-2 overflow-hidden rounded-2xl border border-loam-900/10 bg-white p-4 shadow-sm">
      <h3 className="m-0 text-base font-bold leading-snug [overflow-wrap:anywhere]">
        <Link to={`/marketplace/semisto/${d.id}`} className={lienEtire}>
          {d.title}
        </Link>
      </h3>
      <p className="order-first m-0 flex flex-wrap items-center gap-2">
        <span className={`${pastille} bg-brand-50 text-brand-700`}>Semisto</span>
        <span className={`${pastille} bg-loam-100 text-loam-700`}>{d.pole}</span>
        {hub && <span className={`${pastille} bg-brand-50 text-brand-700`}>{hub}</span>}
      </p>
      {d.description && <p className="m-0 line-clamp-2 text-sm text-loam-700 [overflow-wrap:anywhere]">{d.description}</p>}
      <p className="m-0 font-bold tabular-nums text-brand-700">{d.price}</p>
      <p className="m-0 mt-auto flex flex-wrap gap-x-4 gap-y-1 pt-1 text-xs text-loam-700">
        {d.details.map((x) => (
          <span key={x}>{x}</span>
        ))}
        <span className="ml-auto font-bold text-brand-700">
          Voir et acheter
        </span>
      </p>
    </li>
  );
}
