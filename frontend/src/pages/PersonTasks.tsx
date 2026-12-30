import { useRef } from "react";
import { Link, useParams, useSearchParams } from "react-router";
import { usePersonTasks, type AssignedWork } from "../api/personTasks";
import { Failure, initialFailure } from "../ui/Failure";
import { Breadcrumb } from "../ui/Navigation";
import { useFocusToArrival } from "./project/arrivalAnnouncement";

// « Les tâches de X » (v2), d'après la v1 `/reports/assignments?person_id=` :
// le travail ouvert (to-dos et cartes) assigné à une personne du hub, dans les
// projets que TU peux voir. Ouvert depuis la fiche d'une personne, dans le hub
// où tu l'as croisée (`?hub=`). Lecture seulement.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const linkClass = `inline-flex min-h-11 items-center ${focus}`;

export function PersonTasks() {
  const id = Number(useParams().id);
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const query = usePersonTasks(id, hubId);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(query.data ? `taches-${id}-${hubId}` : null, h1);

  const who = query.data?.person;
  const items = query.data?.items ?? [];
  const title = !who ? "Tâches" : who.me ? "Mes tâches assignées" : `Les tâches de ${who.display_name}`;
  const hubSuffix = hubId ? `?hub=${hubId}` : "";

  return (
    <div className="flex min-w-0 max-w-3xl flex-col gap-5 pb-10">
      <Breadcrumb items={[{ libelle: title }]} />
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none">
        {title}
      </h1>
      {who && (
        <p className="m-0 text-encre-douce">
          Le travail ouvert qui {who.me ? "t'est" : "lui est"} assigné, dans les projets de ce hub que tu peux voir.
        </p>
      )}
      {who && !who.me && (
        <p className="m-0">
          <Link to={`/people/${who.id}/activity${hubSuffix}`} className={`${linkClass} text-[15px] font-bold text-prune`} data-testid="taches-personne-activite">
            Voir ce que {who.display_name} a fait récemment
          </Link>
        </p>
      )}

      {initialFailure(query) ? (
        <Failure quoi="ces tâches" query={query} testId="taches-personne-echec" />
      ) : query.isPending ? null : items.length === 0 ? (
        <p className="m-0 rounded-2xl bg-white p-5 text-encre-douce ring-1 ring-inset ring-encre/10" data-testid="taches-personne-vide">
          {who?.me ? "Rien ne t'est assigné en ce moment." : `Rien n'est assigné à ${who?.display_name ?? "cette personne"} en ce moment.`}
        </p>
      ) : (
        <ul className="m-0 flex min-w-0 list-none flex-col gap-3 p-0" aria-label={title}>
          {items.map((t) => (
            <Work key={t.id} work={t} personId={id} />
          ))}
        </ul>
      )}
    </div>
  );
}

const today = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const longDate = (iso: string) => new Date(`${iso}T12:00:00`).toLocaleDateString("fr-BE", { day: "numeric", month: "long", year: "numeric" });

function Work({ work: t, personId }: { work: AssignedWork; personId: number }) {
  const title = t.title?.trim() || "Sans titre";
  const overdue = t.due_on !== null && t.due_on < today();
  const other = t.assignees.filter((a) => a.id !== personId);
  const classeTitle = `${linkClass} text-[16px] font-bold text-encre no-underline hover:underline [overflow-wrap:anywhere]`;
  return (
    <li className="flex min-w-0 flex-col gap-1 rounded-2xl bg-white px-4 py-3 ring-1 ring-inset ring-encre/10" data-testid="taches-personne-item">
      <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
        {t.kind === "todo" ? (
          <Link to={`/projects/${t.project.id}/todos/${t.id}`} className={classeTitle}>
            {title}
          </Link>
        ) : (
          <a href={`/open/recording/${t.id}`} className={classeTitle}>
            {title}
          </a>
        )}
        <span className="text-xs font-bold uppercase tracking-[0.08em] text-texte-discret">{t.kind === "todo" ? "To-do" : "Carte"}</span>
      </div>
      <p className="m-0 text-sm text-encre-douce">
        <Link to={`/projects/${t.project.id}`} className={`${linkClass} text-encre-douce underline-offset-2 hover:underline [overflow-wrap:anywhere]`}>
          {t.project.name}
        </Link>
      </p>
      <p className="m-0 flex flex-wrap gap-x-3 text-sm">
        {t.due_on ? (
          <span className={overdue ? "font-bold text-alerte" : "text-encre-douce"} data-testid="taches-personne-echeance">
            {overdue ? `En retard, pour le ${longDate(t.due_on)}` : `Pour le ${longDate(t.due_on)}`}
          </span>
        ) : (
          <span className="text-texte-discret">Sans échéance</span>
        )}
        {other.length > 0 && <span className="text-texte-discret [overflow-wrap:anywhere]">Avec {other.map((a) => a.display_name).join(", ")}</span>}
      </p>
    </li>
  );
}
