import { useRef } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { useTachesDeLaPersonne, type TravailAssigne } from "../api/personTasks";
import { Echec, echecInitial } from "../ui/Echec";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusALArrivee } from "./projet/annonceDArrivee";

// « Les tâches de X » (v2), d'après la v1 `/reports/assignments?person_id=` :
// le travail ouvert (to-dos et cartes) assigné à une personne du hub, dans les
// projets que TU peux voir. Ouvert depuis la fiche d'une personne, dans le hub
// où tu l'as croisée (`?hub=`). Lecture seulement.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const lien = `inline-flex min-h-11 items-center ${focus}`;

export function TachesDeLaPersonne() {
  const id = Number(useParams().id);
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const requete = useTachesDeLaPersonne(id, hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(requete.data ? `taches-${id}-${hubId}` : null, h1);

  const qui = requete.data?.person;
  const items = requete.data?.items ?? [];
  const titre = !qui ? "Tâches" : qui.me ? "Mes tâches assignées" : `Les tâches de ${qui.display_name}`;
  const suffixeHub = hubId ? `?hub=${hubId}` : "";

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: titre }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
        {titre}
      </h1>
      {qui && (
        <p className="m-0 text-encre-douce">
          Le travail ouvert qui {qui.me ? "t'est" : "lui est"} assigné, dans les projets de ce hub que tu peux voir.
        </p>
      )}
      {qui && !qui.me && (
        <p className="m-0">
          <Link to={`/people/${qui.id}/activity${suffixeHub}`} className={`${lien} text-[15px] font-bold text-prune`} data-testid="taches-personne-activite">
            Voir ce que {qui.display_name} a fait récemment
          </Link>
        </p>
      )}

      {echecInitial(requete) ? (
        <Echec quoi="ces tâches" requete={requete} testId="taches-personne-echec" />
      ) : requete.isPending ? null : items.length === 0 ? (
        <p className="m-0 rounded-2xl bg-white p-5 text-encre-douce ring-1 ring-inset ring-encre/10" data-testid="taches-personne-vide">
          {qui?.me ? "Rien ne t'est assigné en ce moment." : `Rien n'est assigné à ${qui?.display_name ?? "cette personne"} en ce moment.`}
        </p>
      ) : (
        <ul className="m-0 flex min-w-0 list-none flex-col gap-3 p-0" aria-label={titre}>
          {items.map((t) => (
            <Travail key={t.id} travail={t} personId={id} />
          ))}
        </ul>
      )}
    </div>
  );
}

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const dateLongue = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" });

function Travail({ travail: t, personId }: { travail: TravailAssigne; personId: number }) {
  const titre = t.title?.trim() || "Sans titre";
  const enRetard = t.due_on !== null && t.due_on < aujourdhui();
  const autres = t.assignees.filter((a) => a.id !== personId);
  const classeTitre = `${lien} text-[16px] font-bold text-encre no-underline hover:underline [overflow-wrap:anywhere]`;
  return (
    <li className="flex min-w-0 flex-col gap-1 rounded-2xl bg-white px-4 py-3 ring-1 ring-inset ring-encre/10" data-testid="taches-personne-item">
      <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
        {t.kind === "todo" ? (
          <Link to={`/projects/${t.project.id}/todos/${t.id}`} className={classeTitre}>
            {titre}
          </Link>
        ) : (
          <a href={`/ouvrir/recording/${t.id}`} className={classeTitre}>
            {titre}
          </a>
        )}
        <span className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{t.kind === "todo" ? "To-do" : "Carte"}</span>
      </div>
      <p className="m-0 text-sm text-encre-douce">
        <Link to={`/projects/${t.project.id}`} className={`${lien} text-encre-douce underline-offset-2 hover:underline [overflow-wrap:anywhere]`}>
          {t.project.name}
        </Link>
      </p>
      <p className="m-0 flex flex-wrap gap-x-3 text-sm">
        {t.due_on ? (
          <span className={enRetard ? "font-bold text-alerte" : "text-encre-douce"} data-testid="taches-personne-echeance">
            {enRetard ? `En retard, pour le ${dateLongue(t.due_on)}` : `Pour le ${dateLongue(t.due_on)}`}
          </span>
        ) : (
          <span className="text-texte-discret">Sans échéance</span>
        )}
        {autres.length > 0 && <span className="text-texte-discret [overflow-wrap:anywhere]">Avec {autres.map((a) => a.display_name).join(", ")}</span>}
      </p>
    </li>
  );
}
