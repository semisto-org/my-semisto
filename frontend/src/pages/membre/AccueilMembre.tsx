import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAccueilMembre, type AccueilMembre as Donnees, type Merci, type Tampon } from "../../api/memberHome";
import { dateLongue, ilYa } from "../../lib/dates";
import { montant } from "../../lib/semos";
import { Avatar } from "../../ui/Avatar";
import { classesBouton, ContenuBouton } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { Echec, echecInitial } from "../../ui/Echec";
import { PoleChip } from "../../ui/PoleChip";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/espace-membre.css";
import { TamponHerbier } from "./Herbier";
import { InvitationAnnuaire } from "./InvitationAnnuaire";

// #377: the member space home, the « Membre » profile of the single home (v2
// mockup, « Accueil » canvas, profile 2). It replaced « l'accueil vivant »
// (scene, sky, jar, tickets) by owner decision; the directory invitation and
// the thank-yous stay. « Agir, puis s'informer, puis toi »: the invitation,
// the hub news and the thank-yous, then « Ton espace » and the herbarium. A
// block with nothing to show is not drawn.

const eyebrow = "m-0 mb-2.5 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret";
const sectionTitle = "m-0 mb-4 text-h2 font-black leading-tight text-encre";
const cardTitle = "m-0 text-h3-carte font-black leading-tight text-encre";
const muted = "m-0 text-courant text-texte-discret";
const textLink =
  "inline-flex min-h-11 items-center self-start text-corps font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
// Buttons keep their 38 px row height on a desktop, and reach 44 px on a phone.
const button = (variant: "primary" | "secondary") => `${classesBouton(variant)} max-md:h-11`;
// A light gesture of a card (« Envoyer », « Le guide »): a text link.
const smallLink =
  "inline-flex min-h-11 items-center text-courant font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-prune";

// The API speaks the app's full paths (/app/…); the router lives under /app.
const appPath = (url: string) => url.replace(/^\/app(?=\/)/, "");

const monthYear = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { month: "long", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));

export function AccueilMembre() {
  const requete = useAccueilMembre();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const sansFiche = requete.error instanceof ApiError && requete.error.status === 404;
  // The title (the greeting, or « Espace membre » without data) takes the focus on arrival.
  useFocusALArrivee(d && !d.vers_designs ? "accueil" : sansFiche ? "sans-fiche" : requete.isError ? "erreur" : null, titre);
  // As v1 (`redirect_holder_home`), a garden holder who is not an association
  // member lands on their designs, still in v1.
  useEffect(() => {
    if (d?.vers_designs) window.location.replace("/my/designs");
  }, [d?.vers_designs]);
  if (d?.vers_designs) return null;

  if (!d)
    return (
      <div className="flex max-w-2xl flex-col gap-4 pb-10">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-h1-mobile font-black leading-tight text-encre focus:outline-none md:text-h1">
          Espace membre
        </h1>
        {sansFiche ? (
          <Card>
            <p className="m-0 text-encre-douce">Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
          </Card>
        ) : echecInitial(requete) ? (
          <Echec quoi="ton accueil" requete={requete} testId="accueil-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de ton accueil…
          </p>
        )}
      </div>
    );

  const hasSpace = Boolean(d.activity || d.semos || d.notebooks.length > 0);
  return (
    <div className="flex max-w-page flex-col gap-sections pb-10" data-testid="accueil-membre">
      <header>
        <h1
          ref={titre}
          tabIndex={-1}
          className="m-0 text-h1-mobile font-black leading-[1.1] text-encre focus:outline-none md:text-h1 md:leading-[1.08] md:tracking-[-.02em]"
        >
          Bonjour {d.first_name}
        </h1>
        <p className="m-0 mt-1.5 text-corps text-encre-douce" data-testid="accueil-date">
          {dateLongue(d.today)}
          {d.member_since && ` · membre depuis ${monthYear(d.member_since)}`}
        </p>
      </header>

      <InvitationAnnuaire ouverte={d.invitation_annuaire} />
      {d.news && <NewsCard news={d.news} />}
      {d.mercis.length > 0 && <Thanks thanks={d.mercis} />}

      {hasSpace && (
        <section aria-labelledby="accueil-espace">
          <h2 id="accueil-espace" className={sectionTitle}>
            Ton espace
          </h2>
          <div className="grid items-stretch gap-5 md:grid-cols-2 lg:grid-cols-3">
            {d.activity && <AcademyCard activity={d.activity} />}
            {d.semos && <SemosCard semos={d.semos} />}
            {d.notebooks.length > 0 && <NotebooksCard notebooks={d.notebooks} />}
          </div>
        </section>
      )}

      {d.herbarium && <HerbariumCard herbarium={d.herbarium} />}

      <p className="m-0 border-t border-encre/10 pt-5 text-courant text-encre-douce" data-testid="accueil-missions">
        Envie de t'impliquer davantage dans ton hub ?{" "}
        <Link to="/member/missions" className="inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
          Découvre les missions bénévoles
        </Link>
        .
      </p>
    </div>
  );
}

// ── The hub card: the latest news of the month ────────────────────────────
function NewsCard({ news }: { news: NonNullable<Donnees["news"]> }) {
  return (
    <section aria-labelledby="accueil-nouvelle" data-testid="accueil-nouvelle">
      {news.hub && <p className={eyebrow}>{news.hub}</p>}
      <Card as="article" className="flex flex-col gap-2">
        <h2 id="accueil-nouvelle" className="m-0 text-h2 font-black leading-tight text-encre">
          {news.title}
        </h2>
        <p className={muted}>{[news.author && `Par ${news.author}`, ilYa(news.published_at)].filter(Boolean).join(" · ")}</p>
        {news.lead && <p className="m-0 text-corps text-encre">{news.lead}</p>}
        <Link to={appPath(news.url)} className={textLink}>
          Lire la suite<span className="sr-only"> : {news.title}</span>
        </Link>
      </Card>
    </section>
  );
}

// ── Ton espace ────────────────────────────────────────────────────────────
function AcademyCard({ activity }: { activity: NonNullable<Donnees["activity"]> }) {
  const page = appPath(activity.url);
  return (
    <Card as="article" className="flex flex-col gap-2.5" aria-labelledby="accueil-activite" data-testid="accueil-activite">
      <span className="self-start">
        <PoleChip pole="academy" />
      </span>
      <h3 id="accueil-activite" className={cardTitle}>
        <Link
          to={page}
          className="inline-flex min-h-11 items-center text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune md:min-h-0"
        >
          {activity.name}
        </Link>
      </h3>
      <p className={muted}>{[activity.dates, activity.place].filter(Boolean).join(" · ")}</p>
      <div className="mt-auto flex flex-wrap items-center gap-2 pt-1">
        {activity.carpooling && (
          <Link to={`${page}#covoiturage`} className={button("primary")}>
            <ContenuBouton variante="primary">Covoiturage</ContenuBouton>
          </Link>
        )}
        {activity.documents > 0 && (
          <Link to={`${page}#documents`} className={button("secondary")}>
            Documents ({activity.documents})
          </Link>
        )}
      </div>
      <Link to="/member/activities" className={textLink}>
        Toutes mes activités
      </Link>
    </Card>
  );
}

// The three states of the v1 jar: no wallet yet (the charter opens it), or the
// balance with « Dépenser », « Envoyer » and « Le guide ».
function SemosCard({ semos }: { semos: NonNullable<Donnees["semos"]> }) {
  return (
    <Card as="article" titre="Mes Semos" niveau={3} className="flex flex-col gap-2.5" data-testid="accueil-semos">
      {semos.state === "activate" ? (
        <>
          <p className={muted}>Accepte la charte et ton portefeuille reçoit ses premiers Semos.</p>
          <div className="mt-auto flex flex-wrap items-center gap-x-4 gap-y-2 pt-1">
            <Link to="/semos/charter" className={button("primary")}>
              <ContenuBouton variante="primary">Activer mon portefeuille</ContenuBouton>
            </Link>
            <Link to="/semos/guide" className={smallLink}>
              Le guide
            </Link>
          </div>
        </>
      ) : (
        <>
          <p className="m-0 text-chiffre font-black leading-none tabular-nums text-encre">
            {montant(semos.balance_cents)} <span className="text-h3-carte">Semos</span>
          </p>
          {semos.month_gain_cents > 0 && (
            <p className={muted}>
              {montant(semos.month_gain_cents, { signe: true })} ce mois-ci
              {semos.month_gain_reason && <>, dernier gain : {semos.month_gain_reason}</>}
            </p>
          )}
          <div className="mt-auto flex flex-wrap items-center gap-x-4 gap-y-2 pt-1">
            <Link to="/marketplace?filter=semisto" className={button("secondary")}>
              Dépenser mes Semos
            </Link>
            <Link to="/semos/send" className={smallLink}>
              Envoyer
            </Link>
            <Link to="/semos/guide" className={smallLink}>
              Le guide
            </Link>
          </div>
        </>
      )}
    </Card>
  );
}

// A notebook's cover, or the pastel tile with its initial when there is none
// or it fails to load. A failure that happened before React attached
// `onError` (a fast or cached 404) is caught by the ref: complete, no width.
function Cover({ src, title }: { src: string | null; title: string }) {
  const [failed, setFailed] = useState(false);
  const tile = "h-14 w-14 flex-none rounded-icone bg-tuile-pousse";
  if (!src || failed)
    return (
      <span aria-hidden="true" className={`${tile} flex items-center justify-center text-h3-carte font-black text-ton-succes`} data-testid="carnet-tuile">
        {title.trim().charAt(0).toUpperCase()}
      </span>
    );
  return (
    <img
      src={src}
      alt=""
      loading="lazy"
      ref={(img) => {
        if (img?.complete && img.naturalWidth === 0 && img.currentSrc) setFailed(true);
      }}
      onError={() => setFailed(true)}
      className={`${tile} object-cover object-top`}
    />
  );
}

function NotebooksCard({ notebooks }: { notebooks: Donnees["notebooks"] }) {
  return (
    <Card as="article" titre="Nouveaux Carnets" niveau={3} className="flex flex-col gap-1" data-testid="accueil-carnets">
      <ul className="m-0 flex list-none flex-col p-0">
        {notebooks.map((notebook) => (
          <li key={notebook.id} className="border-t border-encre/10 first:border-t-0">
            <Link
              to={appPath(notebook.url)}
              className="flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
              data-testid="accueil-carnet"
            >
              <Cover src={notebook.cover} title={notebook.title} />
              <span className="min-w-0">
                <b className="block text-corps font-bold [overflow-wrap:anywhere]">{notebook.title}</b>
                {notebook.authors && <span className={`block ${muted}`}>{notebook.authors}</span>}
              </span>
            </Link>
          </li>
        ))}
      </ul>
      <Link to="/member/notebooks" className={`${textLink} mt-auto`}>
        Tous les Carnets
      </Link>
    </Card>
  );
}

// ── The herbarium: stamps grouped by year ─────────────────────────────────
function HerbariumCard({ herbarium }: { herbarium: NonNullable<Donnees["herbarium"]> }) {
  const years: [number, Tampon[]][] = [];
  for (const stamp of herbarium.stamps) {
    const last = years[years.length - 1];
    if (last && last[0] === stamp.annee) last[1].push(stamp);
    else years.push([stamp.annee, [stamp]]);
  }
  let index = 0;
  return (
    <Card aria-labelledby="accueil-herbier" data-testid="accueil-herbier">
      <div className="mb-4 flex flex-wrap items-baseline justify-between gap-x-3">
        <h2 id="accueil-herbier" className="m-0 text-h2 font-black leading-tight text-encre">
          Ton herbier · {herbarium.lived} {herbarium.lived === 1 ? "activité vécue" : "activités vécues"}
        </h2>
        <Link to="/member/herbarium" className={textLink} data-testid="accueil-herbier-ouvrir">
          Ouvrir l'herbier
        </Link>
      </div>
      <div className="flex flex-wrap gap-x-8 gap-y-4">
        {years.map(([year, stamps]) => (
          <div key={year} role="group" aria-label={String(year)} className="flex flex-wrap items-start gap-4">
            <span aria-hidden="true" className="inline-flex items-center self-center rounded-full bg-tuile-pousse px-2.5 py-1 text-pastille font-bold text-ton-succes">
              {year}
            </span>
            {stamps.map((stamp) => (
              <TamponHerbier key={stamp.cle} t={stamp} i={index++} />
            ))}
          </div>
        ))}
      </div>
    </Card>
  );
}

// ── The thank-yous of the week ────────────────────────────────────────────
function Thanks({ thanks }: { thanks: Merci[] }) {
  return (
    <section aria-labelledby="accueil-mercis" data-testid="accueil-mercis">
      <h2 id="accueil-mercis" className={sectionTitle}>
        Les mercis de la semaine
      </h2>
      <ul className="m-0 grid list-none gap-5 p-0 md:grid-cols-2">
        {thanks.map((thank, i) => (
          <Card as="li" key={i} data-testid="accueil-merci">
            <figure className="m-0 flex flex-col gap-2">
              <figcaption className="flex items-center gap-2.5 text-courant font-bold text-encre">
                {thank.de.avatar_url ? <img src={thank.de.avatar_url} alt="" className="h-9 w-9 flex-none rounded-full object-cover" /> : <Avatar name={thank.de.nom} />}
                {thank.de.prenom} à {thank.a ? thank.a.prenom : "toi"}
              </figcaption>
              <blockquote className="m-0 text-corps text-encre">« {thank.note} »</blockquote>
            </figure>
            <Link to={appPath(thank.mission.lien)} className={textLink}>
              {thank.mission.titre}
            </Link>
          </Card>
        ))}
      </ul>
    </section>
  );
}
