import { useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useHubPage, type HubPage, type HubPageEvent } from "../../api/hubPage";
import { useOuvrirDirect } from "../../api/messagerie";
import { jourDe, jourEcheance } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { ContenuBouton, FOCUS, classesBouton } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb, TextLink } from "../../ui/Navigation";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton } from "../../ui/Retours";
import { lienMessagerie } from "../messagerie/Fil";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// The hub page (#376, « Page du hub » of the v2 mockup canvas): the latest monthly news, what is coming up at the hub,
// the newcomers and, at the bottom, the hub's admins. Reached from « Mes hubs » in the sidebar. A block only shows when
// it has something to say (the canvas rule: never an empty block). A hub I am not a member of reads as not found.

const titreClasse =
  "m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none";
const titreCarte = "m-0 text-h3-carte font-black leading-[1.2] text-encre";
const lienEnTete = `inline-flex min-h-11 items-center text-courant font-bold text-prune underline-offset-2 hover:text-encre hover:underline ${FOCUS}`;

export function PageDuHub() {
  const { id } = useParams();
  const hubId = Number(id);
  const valide = Number.isInteger(hubId) && hubId > 0;
  const requete = useHubPage(hubId);
  const titre = useRef<HTMLHeadingElement>(null);
  const page = requete.data;
  const introuvable = !valide || (requete.error instanceof ApiError && requete.error.status === 404);
  const echec = !introuvable && echecInitial(requete);
  useFocusALArrivee(page ? `hub-${page.id}` : introuvable ? "introuvable" : echec ? "echec" : null, titre);

  return (
    <div className="flex max-w-page flex-col gap-sections pb-10">
      <header className="flex flex-col gap-2">
        <Breadcrumb items={[{ libelle: "Mes hubs", to: "/hubs" }, ...(page ? [{ libelle: page.name }] : [])]} />
        <h1 ref={titre} tabIndex={-1} className={titreClasse}>
          {page?.name ?? (introuvable ? "Hub introuvable" : "Page du hub")}
        </h1>
      </header>
      {introuvable ? (
        <p className="m-0 text-corps text-encre-douce" data-testid="hub-introuvable">
          Ce hub n'existe pas, ou tu n'en es pas membre. <TextLink to="/hubs">Voir mes hubs</TextLink>
        </p>
      ) : echec ? (
        <Echec quoi="la page du hub" requete={requete} testId="hub-echec" />
      ) : !page ? (
        <Skeleton lignes={5} label="Chargement de la page du hub" />
      ) : (
        <Blocs key={page.id} page={page} />
      )}
    </div>
  );
}

function Blocs({ page }: { page: HubPage }) {
  const rien = !page.news && !page.upcoming && !page.newcomers && !page.admins;
  return (
    <div className="grid min-w-0 gap-sections md:grid-cols-2">
      {page.news && <Nouvelles news={page.news} />}
      {page.upcoming && <BientotAuHub hubId={page.id} nom={page.name} evenements={page.upcoming} />}
      {page.newcomers && <NouveauxMembres membres={page.newcomers} />}
      {page.admins && <Admins hubId={page.id} admins={page.admins} />}
      {rien && <p className="m-0 text-corps text-encre-douce md:col-span-2">Rien de neuf au hub pour l'instant.</p>}
    </div>
  );
}

// The dark card: the one highlight of the screen (DESIGN.md, « HighlightCard »), focus ring in bourgeon on ink.
function Nouvelles({ news }: { news: NonNullable<HubPage["news"]> }) {
  return (
    <section aria-labelledby="hub-nouvelles" className="flex min-w-0 flex-col gap-3 rounded-carte bg-encre px-carte-x py-carte-y shadow-carte-douce md:col-span-2 md:px-8 md:py-7" data-testid="hub-nouvelles">
      <p className="m-0 text-sur-titre font-black uppercase tracking-[.12em] text-texte-sur-encre">Nouvelles du mois · {news.month}</p>
      <h2 id="hub-nouvelles" className="m-0 max-w-3xl text-[clamp(1.375rem,4vw,1.875rem)] font-black leading-[1.15] text-white [overflow-wrap:anywhere]">
        {news.title}
      </h2>
      {news.lead && <p className="m-0 line-clamp-2 max-w-3xl text-corps leading-relaxed text-texte-sur-encre">{news.lead}</p>}
      <p className="m-0 mt-1">
        <Link to={`/news/${news.id}`} className={`${classesBouton("primary")} min-h-11 bg-white! text-encre! hover:bg-canevas! focus-visible:outline-bourgeon!`}>
          <ContenuBouton variante="primary">Lire les nouvelles</ContenuBouton>
        </Link>
      </p>
    </section>
  );
}

// « Sam. 5 déc. »
function dateCourte(startsAt: string) {
  const t = jourEcheance(jourDe(startsAt));
  return t.charAt(0).toUpperCase() + t.slice(1);
}

function Evenement({ e }: { e: HubPageEvent }) {
  const contenu = (
    <>
      <span className="min-w-0 flex-1">
        <span className="block text-courant font-black text-encre">{dateCourte(e.starts_at)}</span>
        <span className="block text-courant text-encre [overflow-wrap:anywhere]">{e.title}</span>
      </span>
      {e.pole && <PoleChip pole={poleFromKey(e.pole.key)} label={e.pole.label} />}
    </>
  );
  const classe = `flex min-h-11 items-center gap-3 rounded-lg px-1.5 py-1.5 no-underline hover:bg-survol-liste ${FOCUS}`;
  if (e.openable) return <a href={ouvrirRecording(e.id)} className={classe}>{contenu}</a>;
  if (e.website_url)
    return (
      <a href={e.website_url} className={classe} target="_blank" rel="noreferrer noopener">
        {contenu}
        <span className="sr-only"> (page de l'activité, nouvel onglet)</span>
      </a>
    );
  return <div className={classe}>{contenu}</div>;
}

function BientotAuHub({ hubId, nom, evenements }: { hubId: number; nom: string; evenements: HubPageEvent[] }) {
  return (
    <Card className="min-w-0">
      <div className="mb-2 flex flex-wrap items-center justify-between gap-x-3">
        <h2 className={titreCarte}>Bientôt au hub</h2>
        <Link to={`/agenda?hub=${hubId}`} aria-label={`Agenda de ${nom}`} className={lienEnTete}>
          Agenda
        </Link>
      </div>
      <ul className="m-0 flex list-none flex-col divide-y divide-encre/6 p-0" data-testid="hub-agenda">
        {evenements.map((e) => (
          <li key={e.id} className="py-0.5">
            <Evenement e={e} />
          </li>
        ))}
      </ul>
    </Card>
  );
}

function NouveauxMembres({ membres }: { membres: NonNullable<HubPage["newcomers"]> }) {
  return (
    <Card className="min-w-0">
      <div className="mb-2 flex flex-wrap items-center justify-between gap-x-3">
        <h2 className={titreCarte}>Nouveaux membres</h2>
        <Link to="/member/directory" className={lienEnTete}>
          Annuaire
        </Link>
      </div>
      <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="hub-nouveaux">
        {membres.map((m) => (
          <li key={m.id}>
            <Link to={`/member/directory/${m.id}`} className={`flex min-h-11 items-center gap-3 rounded-lg px-1.5 py-1.5 no-underline hover:bg-survol-liste ${FOCUS}`}>
              <Avatar name={m.name} size={36} />
              <span className="min-w-0 flex-1">
                <span className="block text-courant font-black text-encre [overflow-wrap:anywhere]">{m.name}</span>
                <span className="block text-secondaire text-texte-discret">{[m.role, m.commune].filter(Boolean).join(", ")}</span>
              </span>
            </Link>
          </li>
        ))}
      </ul>
    </Card>
  );
}

// On the page background, not a card (the mockup): the admins, then a direct message to all of them at once.
function Admins({ hubId, admins }: { hubId: number; admins: NonNullable<HubPage["admins"]> }) {
  const naviguer = useNavigate();
  const ouvrir = useOuvrirDirect(hubId);
  const [erreur, setErreur] = useState<string | null>(null);
  const autres = admins.filter((a) => !a.me);
  const ecrire = () => {
    if (ouvrir.isPending) return;
    setErreur(null);
    ouvrir.mutate(
      { personnes: autres.map((a) => a.id) },
      {
        onSuccess: (c) => naviguer(lienMessagerie("direct", c.id, hubId), { state: { focusTitre: true } }),
        onError: (e) =>
          setErreur(e instanceof ApiError && e.status === 403 ? "Tu ne peux pas leur écrire depuis ce hub." : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };
  return (
    <section aria-labelledby="hub-admins" className="flex min-w-0 flex-wrap items-center gap-x-4 gap-y-2 md:col-span-2" data-testid="hub-admins">
      <h2 id="hub-admins" className="m-0 text-secondaire font-bold text-encre-douce">
        Admins du hub
      </h2>
      <ul className="m-0 flex list-none flex-wrap items-center gap-x-4 gap-y-2 p-0">
        {admins.map((a) => (
          <li key={a.id} className="flex items-center gap-2 text-secondaire text-encre">
            <Avatar name={a.name} size={26} />
            <span className="[overflow-wrap:anywhere]">
              {a.name}
              {a.me && <span className="text-encre-douce"> (toi)</span>}
            </span>
          </li>
        ))}
      </ul>
      {autres.length > 0 && (
        <p className="m-0 text-secondaire text-encre-douce md:ml-auto">
          Une question sur le hub ?{" "}
          <button
            type="button"
            onClick={ecrire}
            aria-disabled={ouvrir.isPending || undefined}
            className={`inline-flex min-h-11 items-center font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`}
          >
            {ouvrir.isPending ? "Ouverture…" : "Écris-leur dans la Messagerie."}
          </button>
        </p>
      )}
      {erreur && (
        <p role="alert" className="m-0 w-full text-secondaire font-bold text-alerte">
          {erreur}
        </p>
      )}
    </section>
  );
}
