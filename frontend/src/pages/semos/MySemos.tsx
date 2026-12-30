import { useEffect, useRef } from "react";
import { Link, useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { useMySemos, useStatement, type RecognizedHistory, type MySemos as Data, type Wallet } from "../../api/mySemos";
import { rowDate, dateSemos, nextDay, amount } from "../../lib/semos";
import { Breadcrumb } from "../../ui/Navigation";

// « Mes Semos » v2, en lecture, d'après l'écran My Semisto
// (app/views/my_semisto/semos/show.html.erb) : le solde et ce qui l'attend,
// les liens pour dépenser et envoyer, l'historique reconnu, le relevé ; ou,
// sans portefeuille, l'invitation à l'activer ; ou « pas encore ouverts ».
// Chaque geste a son écran v2 : envoyer (`SendSemos`), activer ou accepter la
// charte (`SemosCharter`), dépenser dans la marketplace (`SemosOutlet`) et le
// guide (`SemosGuide`) ; ici, seulement des liens.

// L'espace insécable que la v1 met avant « : ».
const NON_BREAKING = "\u00a0";

const buttonClass =
  "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const cardClass = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const linkClass = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const sectionTitleClass = "m-0 text-xl font-black text-encre";

export function MySemos() {
  const query = useMySemos();
  const title = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  // Arriving with a message (a transfer just left), focus goes to the title, so
  // it never stays on <body>; the Shell (`NavigationMessage`) reads the message.
  const arrival = useRef(Boolean((location.state as { message?: string } | null)?.message));
  useEffect(() => {
    if (arrival.current) title.current?.focus();
  }, []);
  const data = query.data;
  const restricted = query.error instanceof ApiError && query.error.code === "asbl_members_only";
  const activation = data?.etat === "activation";

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: activation ? "Activer mon portefeuille" : "Mes Semos" }]} />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          {activation ? "Activer mon portefeuille" : "Mes Semos"}
        </h1>
        <p className="m-0 text-encre-douce">
          {activation ? "Les Semos reconnaissent le temps donné à Semisto" : "Ton portefeuille de la monnaie interne Semisto"}
        </p>
      </header>

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de tes Semos…
        </p>
      ) : restricted ? (
        <p className={`${cardClass} m-0 text-encre-douce`}>Cet espace est réservé aux membres de l'association.</p>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes Semos.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : data.etat === "portefeuille" && data.portefeuille ? (
        <Open data={data} p={data.portefeuille} />
      ) : data.etat === "activation" && data.activation ? (
        <Activation credit={data.activation.initial_credit_cents} />
      ) : (
        <section className={cardClass} data-testid="semos-pas-ouvert">
          <p className="m-0 text-encre-douce">Les Semos ne sont pas encore ouverts. Tu pourras activer ton portefeuille ici dès leur lancement.</p>
        </section>
      )}
    </div>
  );
}

function Activation({ credit }: { credit: number | null }) {
  return (
    <section aria-label="Activer mon portefeuille" className={`${cardClass} flex flex-col gap-3`}>
      <p className="m-0 leading-relaxed text-encre-douce">
        {`Pour ouvrir ton portefeuille, lis la charte des Semos. L'activer, c'est l'accepter${NON_BREAKING}: elle dit ce que sont les Semos, comment on en gagne, comment on les dépense et ce qu'ils ne sont jamais.`}
      </p>
      <p className="m-0">
        <Link to="/semos/guide" className={linkClass}>
          Lire le guide des Semos
        </Link>
      </p>
      {credit !== null && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-sm text-encre">À l'activation, tu reçois {amount(credit)} Semos pour commencer.</p>
      )}
      <p className="m-0">
        <Link to="/semos/charter" className={`${buttonClass} bg-encre text-white no-underline`}>
          Lire la charte et activer mon portefeuille
        </Link>
      </p>
    </section>
  );
}

function Open({ data, p }: { data: Data; p: Wallet }) {
  const font = p.next_demurrage && p.next_demurrage.amount_cents > 0 ? p.next_demurrage : null;
  return (
    <>
      {p.nouvelle_charte !== null && (
        <section aria-labelledby="t-charte" className={`${cardClass} flex flex-col gap-2 border-point-miel`}>
          <h2 id="t-charte" className={sectionTitleClass}>
            Une nouvelle version de la charte (version {p.nouvelle_charte})
          </h2>
          <p className="m-0 text-encre-douce">
            La charte a changé. Prends le temps de la relire, puis donne ton accord pour continuer à utiliser tes Semos.
          </p>
          <p className="m-0">
            <Link to="/semos/charter" className={`${buttonClass} bg-encre text-white no-underline`}>
              Relire et accepter la charte
            </Link>
          </p>
        </section>
      )}

      <section aria-labelledby="t-solde" className="flex flex-col gap-2 rounded-2xl bg-encre p-6 text-white shadow-sm" data-testid="semos-solde">
        <h2 id="t-solde" className="m-0 text-sm font-normal text-white/80">
          Ton solde
        </h2>
        <p className="m-0 text-4xl font-semibold tracking-tight [overflow-wrap:anywhere]">{amount(p.balance_cents)} Semos</p>
        {p.floor_cents < 0 && <p className="m-0 text-sm text-white/80">Tu peux descendre jusqu'à {amount(p.floor_cents)} Semos pour dépenser avant d'avoir donné.</p>}
        {p.pending_hours_cents > 0 && <p className="m-0 text-sm text-white/80">+{amount(p.pending_hours_cents)} Semos de tes heures données arrivent cette nuit.</p>}
        {p.held_hours_cents > 0 && (
          <p className="m-0 text-sm text-white/80">
            {`${amount(p.held_hours_cents)} Semos attendent une relecture du groupe de pilotage${NON_BREAKING}: le contrôle de nuit a retenu des heures, tu as reçu un email.`}
          </p>
        )}
        {p.pending_client_share_cents > 0 && (
          <p className="m-0 text-sm text-white/80">+{amount(p.pending_client_share_cents)} Semos offerts sur ta facture payée arrivent cette nuit.</p>
        )}
        {font && (
          <p className="m-0 text-sm text-white/80">
            {`Prochaine fonte le ${dateSemos(font.on, { annee: false })}${NON_BREAKING}: environ ${amount(font.amount_cents)} Semos, à ton solde d'aujourd'hui.`}
          </p>
        )}
        {p.status === "frozen" && <p className="m-0 mt-1 text-sm font-semibold text-white">{`Ton portefeuille est gelé${NON_BREAKING}: il ne peut plus dépenser.`}</p>}
      </section>

      <ul className="m-0 flex list-none flex-col gap-4 p-0">
        <CardLink to="/marketplace?filter=semisto" titre="Dépenser mes Semos" aide={`Dans la marketplace${NON_BREAKING}: plants, places aux activités et visites proposés par les pôles`} />
        <CardLink to="/semos/send" titre="Envoyer des Semos" aide="Un coup de main au jardin, une greffe, des boutures… 1 heure = 1 Semos" />
      </ul>

      {p.historique_reconnu && <Recognized h={p.historique_reconnu} aujourdhui={data.aujourdhui} />}

      <Statement />

      <p className="m-0 flex flex-wrap gap-x-6 text-sm">
        <Link to="/semos/guide" className={linkClass}>
          Lire le guide des Semos
        </Link>
        <Link to="/semos/charter" className={linkClass}>
          Relire la charte des Semos
        </Link>
      </p>
    </>
  );
}

// `to` : un écran v2, par le routeur ; `href` : la v1, par un rechargement.
function CardLink({ href, to, titre: title, aide: help }: { href?: string; to?: string; titre: string; aide: string }) {
  const classe =
    "block font-bold text-encre no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune";
  return (
    <li className={`${cardClass} relative flex items-center justify-between gap-3 p-4 hover:border-prune`}>
      <span className="min-w-0">
        {to ? (
          <Link to={to} className={classe}>
            {title}
          </Link>
        ) : (
          <a href={href} className={classe}>
            {title}
          </a>
        )}
        <span className="block text-sm text-texte-discret">{help}</span>
      </span>
      <span aria-hidden="true" className="flex-none text-xl text-prune">
        ›
      </span>
    </li>
  );
}

function Recognized({ h, aujourdhui: today }: { h: RecognizedHistory; aujourdhui: string }) {
  // Comme la v1 : division entière, bornée à 0..100.
  const pct = h.total_cents > 0 ? Math.min(100, Math.max(0, Math.floor((h.granted_cents * 100) / h.total_cents))) : 0;
  let next: string | null = null;
  if (h.next_on === null) next = h.left_cents === 0 ? "Ton historique est entièrement reconnu." : null;
  else if (h.next_on === nextDay(today)) next = `Prochain crédit cette nuit${NON_BREAKING}: +${amount(h.next_cents)} Semos.`;
  else next = `Prochain crédit le ${dateSemos(h.next_on, { annee: false })}${NON_BREAKING}: +${amount(h.next_cents)} Semos.`;
  const progress =
    h.months_elapsed > 0 ? `mois ${h.months_elapsed} sur ${h.spread_months}` : h.next_on ? `premier crédit le ${dateSemos(h.next_on, { annee: false })}` : null;

  return (
    <section aria-labelledby="t-reconnu" className={`${cardClass} flex flex-col gap-3`}>
      <h2 id="t-reconnu" className={sectionTitleClass}>
        Tes heures d'avant les Semos
      </h2>
      <p className="m-0 text-sm text-encre-douce">
        Tu as donné {amount(h.hours_cents)} h avant le {dateSemos(h.cutoff_on)}. Elles valent {amount(h.total_cents)} Semos, reconnus un peu chaque mois pendant{" "}
        {h.spread_text}.
      </p>
      <div>
        <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-3 text-xs text-texte-discret">
          <span className="font-semibold tabular-nums text-encre">
            {amount(h.granted_cents)} Semos reçus sur {amount(h.total_cents)}
          </span>
          {progress && <span className="tabular-nums">{progress}</span>}
        </p>
        <div aria-hidden="true" className="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-tuile-lavande">
          <div className="h-full rounded-full bg-encre" style={{ width: `${pct}%` }} />
        </div>
      </div>
      {next && <p className="m-0 text-sm text-encre-douce">{next}</p>}
    </section>
  );
}

function Statement() {
  const statement = useStatement(true);
  const title = useRef<HTMLHeadingElement>(null);
  const rows = (statement.data?.pages ?? []).flatMap((page) => page.lignes);
  // Une ligne arrivée entre deux pages décale le relevé : on ne la montre qu'une fois.
  const views = new Set<number>();
  const unique = rows.filter((l) => (views.has(l.id) ? false : (views.add(l.id), true)));

  return (
    <section aria-labelledby="t-historique" className={`${cardClass} flex flex-col gap-2`}>
      <h2 id="t-historique" ref={title} tabIndex={-1} className={`${sectionTitleClass} focus:outline-none`}>
        Historique
      </h2>
      {statement.isPending ? (
        <p role="status" className="m-0 text-sm text-texte-discret">
          Chargement de l'historique…
        </p>
      ) : statement.isError && unique.length === 0 ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0 text-sm">Impossible de charger l'historique.</p>
          <button type="button" onClick={() => void statement.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : unique.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Aucun mouvement pour l'instant.</p>
      ) : (
        <>
          <ul className="m-0 list-none divide-y divide-encre/10 p-0">
            {unique.map((l) => (
              <li key={l.id} className="flex items-start gap-3 py-3" data-testid="semos-ligne">
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-sm font-medium text-encre [overflow-wrap:anywhere]">{l.label}</p>
                  <p className="m-0 mt-0.5 text-xs text-texte-discret [overflow-wrap:anywhere]">
                    {rowDate(l.occurred_on)}
                    {l.detail && ` · ${l.detail}`}
                  </p>
                </div>
                <div className="flex-none text-right">
                  <p className={`m-0 text-sm font-semibold tabular-nums ${l.amount_cents < 0 ? "text-encre" : "text-prune"}`}>
                    {amount(l.amount_cents, { sign: true })}
                  </p>
                  <p className="m-0 mt-0.5 text-xs tabular-nums text-texte-discret">solde {amount(l.balance_after_cents)}</p>
                </div>
              </li>
            ))}
          </ul>
          {statement.isError && (
            <p role="alert" className="m-0 text-sm text-alerte">
              Impossible de charger la suite de l'historique.
            </p>
          )}
          {statement.hasNextPage && (
            <p className="m-0">
              <button
                type="button"
                aria-disabled={statement.isFetchingNextPage}
                onClick={() => {
                  if (!statement.isFetchingNextPage) void statement.fetchNextPage();
                }}
                className={`${buttonClass} border border-encre/14 bg-white text-prune aria-disabled:cursor-wait`}
              >
                Voir plus
              </button>
            </p>
          )}
          <p role="status" className="sr-only">
            {statement.isFetchingNextPage ? "Chargement de la suite de l'historique…" : ""}
          </p>
        </>
      )}
    </section>
  );
}
