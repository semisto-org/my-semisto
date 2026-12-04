import { useEffect, useRef } from "react";
import { Link, useLocation } from "react-router";
import { ApiError } from "../../api/client";
import { useMesSemos, useReleve, type HistoriqueReconnu, type MesSemos as Donnees, type Portefeuille } from "../../api/mySemos";
import { dateLigne, dateSemos, lendemain, montant } from "../../lib/semos";

// « Mes Semos » v2, en lecture, d'après l'écran My Semisto
// (app/views/my_semisto/semos/show.html.erb) : le solde et ce qui l'attend,
// les liens pour dépenser et envoyer, l'historique reconnu, le relevé ; ou,
// sans portefeuille, l'invitation à l'activer ; ou « pas encore ouverts ».
// Chaque geste a son écran v2 : envoyer (`SendSemos`), activer ou accepter la
// charte (`SemosCharter`), dépenser dans la marketplace (`SemosOutlet`) et le
// guide (`SemosGuide`) ; ici, seulement des liens.

// L'espace insécable que la v1 met avant « : ».
const INSECABLE = "\u00a0";

const bouton =
  "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const carte = "rounded-2xl border border-loam-900/10 bg-white p-5 shadow-sm";
const lien = "inline-flex min-h-11 items-center font-bold text-brand-700 underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-brand-600";
const titreSection = "m-0 text-xl font-black text-brand-800";

export function MesSemos() {
  const requete = useMesSemos();
  const titre = useRef<HTMLHeadingElement>(null);
  const location = useLocation();
  // Arriving with a message (a transfer just left), focus goes to the title, so
  // it never stays on <body>; the Shell (`MessageDeNavigation`) reads the message.
  const arrival = useRef(Boolean((location.state as { message?: string } | null)?.message));
  useEffect(() => {
    if (arrival.current) titre.current?.focus();
  }, []);
  const donnees = requete.data;
  const reserve = requete.error instanceof ApiError && requete.error.code === "asbl_members_only";
  const activation = donnees?.etat === "activation";

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <header className="flex flex-col gap-1">
        <p className="m-0 text-[13px] font-bold uppercase tracking-[.12em] text-brand-600">La monnaie de la communauté</p>
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          {activation ? "Activer mon portefeuille" : "Mes Semos"}
        </h1>
        <p className="m-0 text-loam-700">
          {activation ? "Les Semos reconnaissent le temps donné à Semisto" : "Ton portefeuille de la monnaie interne Semisto"}
        </p>
      </header>

      {requete.isPending ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement de tes Semos…
        </p>
      ) : reserve ? (
        <p className={`${carte} m-0 text-loam-700`}>Cet espace est réservé aux membres de l'association.</p>
      ) : requete.isError || !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger tes Semos.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : donnees.etat === "portefeuille" && donnees.portefeuille ? (
        <Ouvert donnees={donnees} p={donnees.portefeuille} />
      ) : donnees.etat === "activation" && donnees.activation ? (
        <Activation credit={donnees.activation.initial_credit_cents} />
      ) : (
        <section className={carte} data-testid="semos-pas-ouvert">
          <p className="m-0 text-loam-700">Les Semos ne sont pas encore ouverts. Tu pourras activer ton portefeuille ici dès leur lancement.</p>
        </section>
      )}
    </div>
  );
}

function Activation({ credit }: { credit: number | null }) {
  return (
    <section aria-label="Activer mon portefeuille" className={`${carte} flex flex-col gap-3`}>
      <p className="m-0 leading-relaxed text-loam-700">
        {`Pour ouvrir ton portefeuille, lis la charte des Semos. L'activer, c'est l'accepter${INSECABLE}: elle dit ce que sont les Semos, comment on en gagne, comment on les dépense et ce qu'ils ne sont jamais.`}
      </p>
      <p className="m-0">
        <Link to="/semos/guide" className={lien}>
          Lire le guide des Semos
        </Link>
      </p>
      {credit !== null && (
        <p className="m-0 rounded-xl bg-humus-50 px-4 py-3 text-sm text-loam-800">À l'activation, tu reçois {montant(credit)} Semos pour commencer.</p>
      )}
      <p className="m-0">
        <Link to="/semos/charter" className={`${bouton} bg-brand-600 text-white no-underline`}>
          Lire la charte et activer mon portefeuille
        </Link>
      </p>
    </section>
  );
}

function Ouvert({ donnees, p }: { donnees: Donnees; p: Portefeuille }) {
  const fonte = p.next_demurrage && p.next_demurrage.amount_cents > 0 ? p.next_demurrage : null;
  return (
    <>
      {p.nouvelle_charte !== null && (
        <section aria-labelledby="t-charte" className={`${carte} flex flex-col gap-2 border-humus-400`}>
          <h2 id="t-charte" className={titreSection}>
            Une nouvelle version de la charte (version {p.nouvelle_charte})
          </h2>
          <p className="m-0 text-loam-700">
            La charte a changé. Prends le temps de la relire, puis donne ton accord pour continuer à utiliser tes Semos.
          </p>
          <p className="m-0">
            <Link to="/semos/charter" className={`${bouton} bg-brand-600 text-white no-underline`}>
              Relire et accepter la charte
            </Link>
          </p>
        </section>
      )}

      <section aria-labelledby="t-solde" className="flex flex-col gap-2 rounded-2xl bg-brand-700 p-6 text-white shadow-sm" data-testid="semos-solde">
        <h2 id="t-solde" className="m-0 text-sm font-normal text-white/80">
          Ton solde
        </h2>
        <p className="m-0 text-4xl font-semibold tracking-tight [overflow-wrap:anywhere]">{montant(p.balance_cents)} Semos</p>
        {p.floor_cents < 0 && <p className="m-0 text-sm text-white/80">Tu peux descendre jusqu'à {montant(p.floor_cents)} Semos pour dépenser avant d'avoir donné.</p>}
        {p.pending_hours_cents > 0 && <p className="m-0 text-sm text-white/80">+{montant(p.pending_hours_cents)} Semos de tes heures données arrivent cette nuit.</p>}
        {p.held_hours_cents > 0 && (
          <p className="m-0 text-sm text-white/80">
            {`${montant(p.held_hours_cents)} Semos attendent une relecture du groupe de pilotage${INSECABLE}: le contrôle de nuit a retenu des heures, tu as reçu un email.`}
          </p>
        )}
        {p.pending_client_share_cents > 0 && (
          <p className="m-0 text-sm text-white/80">+{montant(p.pending_client_share_cents)} Semos offerts sur ta facture payée arrivent cette nuit.</p>
        )}
        {fonte && (
          <p className="m-0 text-sm text-white/80">
            {`Prochaine fonte le ${dateSemos(fonte.on, { annee: false })}${INSECABLE}: environ ${montant(fonte.amount_cents)} Semos, à ton solde d'aujourd'hui.`}
          </p>
        )}
        {p.status === "frozen" && <p className="m-0 mt-1 text-sm font-semibold text-white">{`Ton portefeuille est gelé${INSECABLE}: il ne peut plus dépenser.`}</p>}
      </section>

      <ul className="m-0 flex list-none flex-col gap-4 p-0">
        <LienCarte to="/marketplace?filter=semisto" titre="Dépenser mes Semos" aide={`Dans la marketplace${INSECABLE}: plants, places aux activités et visites proposés par les pôles`} />
        <LienCarte to="/semos/send" titre="Envoyer des Semos" aide="Un coup de main au jardin, une greffe, des boutures… 1 heure = 1 Semos" />
      </ul>

      {p.historique_reconnu && <Reconnu h={p.historique_reconnu} aujourdhui={donnees.aujourdhui} />}

      <Releve />

      <p className="m-0 flex flex-wrap gap-x-6 text-sm">
        <Link to="/semos/guide" className={lien}>
          Lire le guide des Semos
        </Link>
        <Link to="/semos/charter" className={lien}>
          Relire la charte des Semos
        </Link>
      </p>
    </>
  );
}

// `to` : un écran v2, par le routeur ; `href` : la v1, par un rechargement.
function LienCarte({ href, to, titre, aide }: { href?: string; to?: string; titre: string; aide: string }) {
  const classe =
    "block font-bold text-loam-900 no-underline after:absolute after:inset-0 after:rounded-2xl after:content-[''] focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-brand-600";
  return (
    <li className={`${carte} relative flex items-center justify-between gap-3 p-4 hover:border-brand-600`}>
      <span className="min-w-0">
        {to ? (
          <Link to={to} className={classe}>
            {titre}
          </Link>
        ) : (
          <a href={href} className={classe}>
            {titre}
          </a>
        )}
        <span className="block text-sm text-loam-600">{aide}</span>
      </span>
      <span aria-hidden="true" className="flex-none text-xl text-brand-700">
        ›
      </span>
    </li>
  );
}

function Reconnu({ h, aujourdhui }: { h: HistoriqueReconnu; aujourdhui: string }) {
  // Comme la v1 : division entière, bornée à 0..100.
  const pct = h.total_cents > 0 ? Math.min(100, Math.max(0, Math.floor((h.granted_cents * 100) / h.total_cents))) : 0;
  let suivant: string | null = null;
  if (h.next_on === null) suivant = h.left_cents === 0 ? "Ton historique est entièrement reconnu." : null;
  else if (h.next_on === lendemain(aujourdhui)) suivant = `Prochain crédit cette nuit${INSECABLE}: +${montant(h.next_cents)} Semos.`;
  else suivant = `Prochain crédit le ${dateSemos(h.next_on, { annee: false })}${INSECABLE}: +${montant(h.next_cents)} Semos.`;
  const avancement =
    h.months_elapsed > 0 ? `mois ${h.months_elapsed} sur ${h.spread_months}` : h.next_on ? `premier crédit le ${dateSemos(h.next_on, { annee: false })}` : null;

  return (
    <section aria-labelledby="t-reconnu" className={`${carte} flex flex-col gap-3`}>
      <h2 id="t-reconnu" className={titreSection}>
        Tes heures d'avant les Semos
      </h2>
      <p className="m-0 text-sm text-loam-700">
        Tu as donné {montant(h.hours_cents)} h avant le {dateSemos(h.cutoff_on)}. Elles valent {montant(h.total_cents)} Semos, reconnus un peu chaque mois pendant{" "}
        {h.spread_text}.
      </p>
      <div>
        <p className="m-0 flex flex-wrap items-baseline justify-between gap-x-3 text-xs text-loam-600">
          <span className="font-semibold tabular-nums text-loam-800">
            {montant(h.granted_cents)} Semos reçus sur {montant(h.total_cents)}
          </span>
          {avancement && <span className="tabular-nums">{avancement}</span>}
        </p>
        <div aria-hidden="true" className="mt-1.5 h-2 w-full overflow-hidden rounded-full bg-loam-100">
          <div className="h-full rounded-full bg-brand-600" style={{ width: `${pct}%` }} />
        </div>
      </div>
      {suivant && <p className="m-0 text-sm text-loam-700">{suivant}</p>}
    </section>
  );
}

function Releve() {
  const releve = useReleve(true);
  const titre = useRef<HTMLHeadingElement>(null);
  const lignes = (releve.data?.pages ?? []).flatMap((page) => page.lignes);
  // Une ligne arrivée entre deux pages décale le relevé : on ne la montre qu'une fois.
  const vues = new Set<number>();
  const uniques = lignes.filter((l) => (vues.has(l.id) ? false : (vues.add(l.id), true)));

  return (
    <section aria-labelledby="t-historique" className={`${carte} flex flex-col gap-2`}>
      <h2 id="t-historique" ref={titre} tabIndex={-1} className={`${titreSection} focus:outline-none`}>
        Historique
      </h2>
      {releve.isPending ? (
        <p role="status" className="m-0 text-sm text-loam-600">
          Chargement de l'historique…
        </p>
      ) : releve.isError && uniques.length === 0 ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0 text-sm">Impossible de charger l'historique.</p>
          <button type="button" onClick={() => void releve.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : uniques.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Aucun mouvement pour l'instant.</p>
      ) : (
        <>
          <ul className="m-0 list-none divide-y divide-loam-900/10 p-0">
            {uniques.map((l) => (
              <li key={l.id} className="flex items-start gap-3 py-3" data-testid="semos-ligne">
                <div className="min-w-0 flex-1">
                  <p className="m-0 text-sm font-medium text-loam-900 [overflow-wrap:anywhere]">{l.label}</p>
                  <p className="m-0 mt-0.5 text-xs text-loam-600 [overflow-wrap:anywhere]">
                    {dateLigne(l.occurred_on)}
                    {l.detail && ` · ${l.detail}`}
                  </p>
                </div>
                <div className="flex-none text-right">
                  <p className={`m-0 text-sm font-semibold tabular-nums ${l.amount_cents < 0 ? "text-pole-academy-texte" : "text-brand-700"}`}>
                    {montant(l.amount_cents, { signe: true })}
                  </p>
                  <p className="m-0 mt-0.5 text-xs tabular-nums text-loam-600">solde {montant(l.balance_after_cents)}</p>
                </div>
              </li>
            ))}
          </ul>
          {releve.isError && (
            <p role="alert" className="m-0 text-sm text-danger-700">
              Impossible de charger la suite de l'historique.
            </p>
          )}
          {releve.hasNextPage && (
            <p className="m-0">
              <button
                type="button"
                aria-disabled={releve.isFetchingNextPage}
                onClick={() => {
                  if (!releve.isFetchingNextPage) void releve.fetchNextPage();
                }}
                className={`${bouton} border border-loam-900/15 bg-white text-brand-700 aria-disabled:cursor-wait`}
              >
                Voir plus
              </button>
            </p>
          )}
          <p role="status" className="sr-only">
            {releve.isFetchingNextPage ? "Chargement de la suite de l'historique…" : ""}
          </p>
        </>
      )}
    </section>
  );
}
