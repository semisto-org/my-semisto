import { useMe, estSessionMembreSeule } from "../../api/me";
import { useEspaceFormateur, type CarteFormateur } from "../../api/trainerSpace";
import { Lien } from "../academy/CadreAcademy";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";

// Les blocs de l'accueil qui dépendent du rôle (interface unique, PR 2) :
// « Tu animes bientôt » pour qui anime des activités Academy (Espace
// formateur), « Rejoins l'aventure » pour qui n'est pas encore membre de
// l'association. Les blocs de coordination (Academy, Administratif) vivent
// dans BlocsCoordination. Un bloc sans contenu ne s'affiche pas.

const ANIMATIONS_MAX = 3;

const tete = "mb-3 flex items-baseline justify-between gap-3";
const titre = "m-0 text-h2 font-black leading-tight text-encre";
const lienTete = `inline-flex min-h-11 items-center text-corps font-bold text-prune underline underline-offset-2 hover:text-encre ${FOCUS}`;
const item = "border-t border-encre/10 first:border-t-0";
const ligne = `flex min-h-11 items-center gap-4 py-3 text-encre no-underline hover:bg-canevas ${FOCUS}`;
const ligneAnimation = `grid min-h-11 grid-cols-[auto_minmax(0,1fr)] gap-x-4 py-3 text-encre no-underline hover:bg-canevas sm:grid-cols-[auto_minmax(0,1fr)_auto] ${FOCUS}`;

export function BlocsRole() {
  const me = useMe();
  const formateur = me.data?.espace_membre === true && me.data.espace_formateur === true;
  const espace = useEspaceFormateur(formateur);
  const aVenir = (espace.data?.sections.find((s) => s.key === "upcoming")?.activities ?? []).slice(0, ANIMATIONS_MAX);
  const pasEncoreMembre = estSessionMembreSeule(me.data) && me.data?.asbl_member === false;

  if (aVenir.length === 0 && !pasEncoreMembre) return null;
  return (
    <div className={`grid grid-cols-1 gap-5 ${aVenir.length > 0 && pasEncoreMembre ? "lg:grid-cols-2" : ""}`}>
      {aVenir.length > 0 && <TuAnimesBientot activites={aVenir} />}
      {pasEncoreMembre && <RejoinsLAventure />}
    </div>
  );
}

function TuAnimesBientot({ activites }: { activites: CarteFormateur[] }) {
  return (
    <Card aria-labelledby="t-animes">
      <div className={tete}>
        <h2 id="t-animes" className={titre}>
          Tu animes bientôt
        </h2>
        <Lien url="/app/member/trainer" className={lienTete}>
          Mon espace formateur
        </Lien>
      </div>
      <ul className="m-0 list-none p-0">
        {activites.map((a) => (
          <li key={a.id} className={item}>
            {/* Sur mobile, les places passent sous les dates : à côté, elles écrasaient le titre. */}
            <Lien url={a.href} className={ligneAnimation}>
              <span aria-hidden="true" className="size-2.5 flex-none self-center rounded-full" style={{ background: a.status.color }} />
              <span className="min-w-0">
                <b className="block truncate text-h3-carte font-black">{a.name}</b>
                <span className="block truncate text-sm text-texte-discret">{[a.dates, a.place].filter(Boolean).join(" · ")}</span>
              </span>
              <span className="col-start-2 text-sm text-texte-discret sm:col-start-3 sm:row-start-1 sm:self-center sm:text-right">{a.confirmed}</span>
            </Lien>
          </li>
        ))}
      </ul>
    </Card>
  );
}

function RejoinsLAventure() {
  return (
    <Card aria-labelledby="t-aventure">
      <h2 id="t-aventure" className={`${titre} mb-3`}>
        Rejoins l'aventure
      </h2>
      <ul className="m-0 list-none p-0">
        <li className={item}>
          <a href="https://www.semisto.org/fr/contribuer" className={ligne}>
            <span className="min-w-0 flex-1">
              <b className="block text-h3-carte font-black">Deviens membre de l'association</b>
              <span className="block text-sm text-texte-discret">L'annuaire, la marketplace, les Semos et l'assemblée générale</span>
            </span>
          </a>
        </li>
        <li className={item}>
          <a href="https://www.semisto.org/fr/formations" className={ligne}>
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
