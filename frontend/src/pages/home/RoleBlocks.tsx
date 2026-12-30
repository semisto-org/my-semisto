import { useMe, isSingleMemberSession } from "../../api/me";
import { useTrainerSpace, type TrainerCard } from "../../api/trainerSpace";
import { AppLink } from "../academy/AcademyLayout";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";

// Les blocs de l'accueil qui dépendent du rôle (interface unique, PR 2) :
// « Tu animes bientôt » pour qui anime des activités Academy (Espace
// formateur), « Rejoins l'aventure » pour qui n'est pas encore membre de
// l'association. Les blocs de coordination (Academy, Administratif) vivent
// dans BlocsCoordination. Un bloc sans contenu ne s'affiche pas.

const ANIMATIONS_MAX = 3;

const headClass = "mb-3 flex items-baseline justify-between gap-3";
const titleClass = "m-0 text-h2 font-black leading-tight text-encre";
const headLinkClass = `inline-flex min-h-11 items-center text-corps font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;
const item = "border-t border-encre/10 first:border-t-0";
const rowClass = `flex min-h-11 items-center gap-4 py-3 text-encre no-underline hover:bg-canevas ${FOCUS}`;
const animationRowClass = `grid min-h-11 grid-cols-[auto_minmax(0,1fr)] gap-x-4 py-3 text-encre no-underline hover:bg-canevas sm:grid-cols-[auto_minmax(0,1fr)_auto] ${FOCUS}`;

export function RoleBlocks() {
  const me = useMe();
  const trainer = me.data?.espace_membre === true && me.data.espace_formateur === true;
  const space = useTrainerSpace(trainer);
  const upcoming = (space.data?.sections.find((s) => s.key === "upcoming")?.activities ?? []).slice(0, ANIMATIONS_MAX);
  const notStillMember = isSingleMemberSession(me.data) && me.data?.asbl_member === false;

  if (upcoming.length === 0 && !notStillMember) return null;
  return (
    <div className={`grid grid-cols-1 gap-5 ${upcoming.length > 0 && notStillMember ? "lg:grid-cols-2" : ""}`}>
      {upcoming.length > 0 && <YouAnimesSoon activites={upcoming} />}
      {notStillMember && <JoinAdventure />}
    </div>
  );
}

function YouAnimesSoon({ activites: activities }: { activites: TrainerCard[] }) {
  return (
    <Card aria-labelledby="t-animes">
      <div className={headClass}>
        <h2 id="t-animes" className={titleClass}>
          Tu animes bientôt
        </h2>
        <AppLink url="/app/member/trainer" className={headLinkClass}>
          Mon espace formateur
        </AppLink>
      </div>
      <ul className="m-0 list-none p-0">
        {activities.map((a) => (
          <li key={a.id} className={item}>
            {/* Sur mobile, les places passent sous les dates : à côté, elles écrasaient le titre. */}
            <AppLink url={a.href} className={animationRowClass}>
              <span aria-hidden="true" className="size-2.5 flex-none self-center rounded-full" style={{ background: a.status.color }} />
              <span className="min-w-0">
                <b className="block truncate text-h3-carte font-black">{a.name}</b>
                <span className="block truncate text-sm text-texte-discret">{[a.dates, a.place].filter(Boolean).join(" · ")}</span>
              </span>
              <span className="col-start-2 text-sm text-texte-discret sm:col-start-3 sm:row-start-1 sm:self-center sm:text-right">{a.confirmed}</span>
            </AppLink>
          </li>
        ))}
      </ul>
    </Card>
  );
}

function JoinAdventure() {
  return (
    <Card aria-labelledby="t-aventure">
      <h2 id="t-aventure" className={`${titleClass} mb-3`}>
        Rejoins l'aventure
      </h2>
      <ul className="m-0 list-none p-0">
        <li className={item}>
          <a href="https://www.semisto.org/fr/contribuer" className={rowClass}>
            <span className="min-w-0 flex-1">
              <b className="block text-h3-carte font-black">Deviens membre de l'association</b>
              <span className="block text-sm text-texte-discret">L'annuaire, la marketplace, les Semos et l'assemblée générale</span>
            </span>
          </a>
        </li>
        <li className={item}>
          <a href="https://www.semisto.org/fr/formations" className={rowClass}>
            <span className="min-w-0 flex-1">
              <b className="block text-h3-carte font-black">Le catalogue de l'Academy</b>
              <span className="block text-sm text-texte-discret">Les prochaines activités ouvertes</span>
            </span>
          </a>
        </li>
      </ul>
    </Card>
  );
}
