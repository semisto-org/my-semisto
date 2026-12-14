import { useEffect, useRef } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAccueilMembre, type AccueilMembre as Donnees, type Merci, type Tampon } from "../../api/memberHome";
import { dateLongue, ilYa } from "../../lib/dates";
import { montant } from "../../lib/semos";
import { Avatar } from "../../ui/Avatar";
import { classesBouton, ContenuBouton } from "../../ui/Button";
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

const carte = "rounded-carte bg-surface px-carte-x py-carte-y shadow-carte-douce";
const surtitre = "m-0 mb-2.5 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret";
const titreSection = "m-0 mb-4 text-h2 font-black leading-tight text-encre";
const titreCarte = "m-0 text-h3-carte font-black leading-tight text-encre";
const discret = "m-0 text-courant text-texte-discret";
const lien =
  "inline-flex min-h-11 items-center self-start text-corps font-bold text-prune underline underline-offset-2 hover:text-encre focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
// Buttons keep their 38 px row height on a desktop, and reach 44 px on a phone.
const bouton = (variante: "primary" | "secondary") => `${classesBouton(variante)} max-md:h-11`;

// The API speaks the app's full paths (/app/…); the router lives under /app.
const route = (url: string) => url.replace(/^\/app(?=\/)/, "");

const moisAnnee = (iso: string) =>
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
          <p className={`${carte} m-0 text-encre-douce`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : echecInitial(requete) ? (
          <Echec quoi="ton accueil" requete={requete} testId="accueil-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de ton accueil…
          </p>
        )}
      </div>
    );

  const espace = Boolean(d.activity || d.semos || d.notebooks.length > 0);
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
          {d.member_since && ` · membre depuis ${moisAnnee(d.member_since)}`}
        </p>
      </header>

      <InvitationAnnuaire ouverte={d.invitation_annuaire} />
      {d.news && <Nouvelle n={d.news} />}
      {d.mercis.length > 0 && <Mercis mercis={d.mercis} />}

      {espace && (
        <section aria-labelledby="accueil-espace">
          <h2 id="accueil-espace" className={titreSection}>
            Ton espace
          </h2>
          <div className="grid items-stretch gap-5 md:grid-cols-2 lg:grid-cols-3">
            {d.activity && <Academy a={d.activity} />}
            {d.semos && <Semos s={d.semos} />}
            {d.notebooks.length > 0 && <Carnets carnets={d.notebooks} />}
          </div>
        </section>
      )}

      {d.herbarium && <Herbier h={d.herbarium} />}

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
function Nouvelle({ n }: { n: NonNullable<Donnees["news"]> }) {
  return (
    <section aria-labelledby="accueil-nouvelle" data-testid="accueil-nouvelle">
      {n.hub && <p className={surtitre}>{n.hub}</p>}
      <article className={`${carte} flex flex-col gap-2`}>
        <h2 id="accueil-nouvelle" className="m-0 text-h2 font-black leading-tight text-encre">
          {n.title}
        </h2>
        <p className={discret}>{[n.author && `Par ${n.author}`, ilYa(n.published_at)].filter(Boolean).join(" · ")}</p>
        {n.lead && <p className="m-0 text-corps text-encre">{n.lead}</p>}
        <Link to={route(n.url)} className={lien}>
          Lire la suite<span className="sr-only"> : {n.title}</span>
        </Link>
      </article>
    </section>
  );
}

// ── Ton espace ────────────────────────────────────────────────────────────
function Academy({ a }: { a: NonNullable<Donnees["activity"]> }) {
  const fiche = route(a.url);
  return (
    <article className={`${carte} flex flex-col gap-2.5`} aria-labelledby="accueil-activite" data-testid="accueil-activite">
      <span className="self-start">
        <PoleChip pole="academy" />
      </span>
      <h3 id="accueil-activite" className={titreCarte}>
        <Link to={fiche} className="inline-flex min-h-11 items-center text-encre no-underline hover:underline md:min-h-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune">
          {a.name}
        </Link>
      </h3>
      <p className={discret}>{[a.dates, a.place].filter(Boolean).join(" · ")}</p>
      <div className="mt-auto flex flex-wrap items-center gap-2 pt-1">
        {a.carpooling && (
          <Link to={`${fiche}#covoiturage`} className={bouton("primary")}>
            <ContenuBouton variante="primary">Covoiturage</ContenuBouton>
          </Link>
        )}
        {a.documents > 0 && (
          <Link to={`${fiche}#documents`} className={bouton("secondary")}>
            Documents ({a.documents})
          </Link>
        )}
      </div>
      <Link to="/member/activities" className={lien}>
        Toutes mes activités
      </Link>
    </article>
  );
}

function Semos({ s }: { s: NonNullable<Donnees["semos"]> }) {
  return (
    <article className={`${carte} flex flex-col gap-2.5`} aria-labelledby="accueil-semos" data-testid="accueil-semos">
      <h3 id="accueil-semos" className={titreCarte}>
        Mes Semos
      </h3>
      <p className="m-0 text-chiffre font-black leading-none tabular-nums text-encre">
        {montant(s.balance_cents)} <span className="text-h3-carte">Semos</span>
      </p>
      {s.month_gain_cents > 0 && (
        <p className={discret}>
          {montant(s.month_gain_cents, { signe: true })} ce mois-ci
          {s.month_gain_reason && <>, dernier gain : {s.month_gain_reason}</>}
        </p>
      )}
      <div className="mt-auto pt-1">
        <Link to="/semos" className={bouton("secondary")}>
          Dépenser mes Semos
        </Link>
      </div>
    </article>
  );
}

function Carnets({ carnets }: { carnets: Donnees["notebooks"] }) {
  return (
    <article className={`${carte} flex flex-col gap-1`} aria-labelledby="accueil-carnets" data-testid="accueil-carnets">
      <h3 id="accueil-carnets" className={titreCarte}>
        Nouveaux Carnets
      </h3>
      <ul className="m-0 mt-2 flex list-none flex-col p-0">
        {carnets.map((c) => (
          <li key={c.id} className="border-t border-encre/10 first:border-t-0">
            <Link
              to={route(c.url)}
              className="flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline hover:bg-canevas focus-visible:outline-2 focus-visible:outline-prune"
              data-testid="accueil-carnet"
            >
              {c.cover ? (
                <img src={c.cover} alt="" loading="lazy" className="h-14 w-14 flex-none rounded-icone bg-tuile-pousse object-cover" />
              ) : (
                <span aria-hidden="true" className="h-14 w-14 flex-none rounded-icone bg-tuile-pousse" />
              )}
              <span className="min-w-0">
                <b className="block text-corps font-bold [overflow-wrap:anywhere]">{c.title}</b>
                {c.authors && <span className={`block ${discret}`}>{c.authors}</span>}
              </span>
            </Link>
          </li>
        ))}
      </ul>
      <Link to="/member/notebooks" className={`${lien} mt-auto`}>
        Tous les Carnets
      </Link>
    </article>
  );
}

// ── The herbarium: stamps grouped by year ─────────────────────────────────
function Herbier({ h }: { h: NonNullable<Donnees["herbarium"]> }) {
  const annees: [number, Tampon[]][] = [];
  for (const t of h.stamps) {
    const derniere = annees[annees.length - 1];
    if (derniere && derniere[0] === t.annee) derniere[1].push(t);
    else annees.push([t.annee, [t]]);
  }
  let rang = 0;
  return (
    <section aria-labelledby="accueil-herbier" className={carte} data-testid="accueil-herbier">
      <div className="mb-4 flex flex-wrap items-baseline justify-between gap-x-3">
        <h2 id="accueil-herbier" className="m-0 text-h2 font-black leading-tight text-encre">
          Ton herbier · {h.lived} {h.lived === 1 ? "activité vécue" : "activités vécues"}
        </h2>
        <Link to="/member/herbarium" className={lien} data-testid="accueil-herbier-ouvrir">
          Ouvrir l'herbier
        </Link>
      </div>
      <div className="flex flex-wrap gap-x-8 gap-y-4">
        {annees.map(([annee, tampons]) => (
          <div key={annee} role="group" aria-label={String(annee)} className="flex flex-wrap items-start gap-4">
            <span aria-hidden="true" className="inline-flex items-center self-center rounded-full bg-tuile-pousse px-2.5 py-1 text-pastille font-bold text-ton-succes">
              {annee}
            </span>
            {tampons.map((t) => (
              <TamponHerbier key={t.cle} t={t} i={rang++} />
            ))}
          </div>
        ))}
      </div>
    </section>
  );
}

// ── The thank-yous of the week ────────────────────────────────────────────
function Mercis({ mercis }: { mercis: Merci[] }) {
  return (
    <section aria-labelledby="accueil-mercis" data-testid="accueil-mercis">
      <h2 id="accueil-mercis" className={titreSection}>
        Les mercis de la semaine
      </h2>
      <ul className="m-0 grid list-none gap-5 p-0 md:grid-cols-2">
        {mercis.map((m, i) => (
          <li key={i} className={carte} data-testid="accueil-merci">
            <figure className="m-0 flex flex-col gap-2">
              <figcaption className="flex items-center gap-2.5 text-courant font-bold text-encre">
                {m.de.avatar_url ? <img src={m.de.avatar_url} alt="" className="h-9 w-9 flex-none rounded-full object-cover" /> : <Avatar name={m.de.nom} />}
                {m.de.prenom} à {m.a ? m.a.prenom : "toi"}
              </figcaption>
              <blockquote className="m-0 text-corps text-encre">« {m.note} »</blockquote>
            </figure>
            <Link to={route(m.mission.lien)} className={lien}>
              {m.mission.titre}
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}
