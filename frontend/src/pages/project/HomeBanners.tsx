import { Link } from "react-router";
import type { ProjectHome, Project } from "../../api/myProjects";
import { Avatar } from "../../ui/Avatar";

// Ce que l'accueil v1 (`projects#index`) montrait au-dessus des listes : le bandeau du QG du hub, les
// projets mis en avant (un par pôle), les modèles (« créer à partir d'un modèle »), et les personnes
// actives des dernières 24 h (désormais sur `/`, Accueil). Les données viennent de `accueil` dans
// GET /my/projects, hub par hub sur la règle de lecture de la v1 ; `hubName` ne répond que si j'ai
// plusieurs hubs.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";

type HubName = (id: number) => string | null;

export function QGBanner({ project: p, hubName }: { project: Project; hubName: HubName }) {
  const hub = hubName(p.hub_id);
  const remainder = p.members_total - p.members.length;
  return (
    <Link
      to={`/projects/${p.id}`}
      data-testid="home-hq-band"
      className={`group relative flex flex-wrap items-center gap-x-5 gap-y-3 overflow-hidden rounded-carte bg-encre px-6 py-5 text-white no-underline ${focus}`}
    >
      <div className="min-w-0 flex-1 basis-56">
        <span className="block text-xl font-bold [overflow-wrap:anywhere]">{p.name}</span>
        <span className="block text-sm text-white/80">
          Accessible à toutes et tous{hub ? ` · ${hub}` : ""}
        </span>
      </div>
      {p.members.length > 0 && (
        <span className="flex flex-none items-center -space-x-1.5" role="img" aria-label={`Membres : ${p.members.map((m) => m.name).join(", ")}${remainder > 0 ? ` et ${remainder} autre${remainder > 1 ? "s" : ""}` : ""}`}>
          {p.members.map((m) => (
            <Avatar key={m.id} name={m.name} size={28} />
          ))}
          {remainder > 0 && <span className="pl-3 text-xs text-white/80">+{remainder}</span>}
        </span>
      )}
    </Link>
  );
}

export function FeaturedPut({ projects: projects, hubName }: { projects: Project[]; hubName: HubName }) {
  if (projects.length === 0) return null;
  return (
    <section aria-labelledby="t-mis-en-avant">
      <h2 id="t-mis-en-avant" className="sr-only">
        Projets mis en avant
      </h2>
      <ul data-testid="home-featured" className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2 xl:grid-cols-4">
        {projects.map((p) => {
          const color = p.pole?.color ?? "#5b5781";
          const hub = hubName(p.hub_id);
          return (
            <li key={`${p.hub_id}-${p.id}`}>
              <Link
                to={`/projects/${p.id}`}
                data-testid={`featured-project-${p.id}`}
                className={`relative flex min-h-11 items-center gap-3 overflow-hidden rounded-2xl border border-encre/10 bg-white py-3.5 pl-5 pr-4 no-underline ${focus}`}
              >
                <span aria-hidden="true" className="pointer-events-none absolute inset-y-0 left-0 w-1" style={{ background: color }} />
                <span className="min-w-0 flex-1">
                  <span className="block text-xs font-bold uppercase tracking-[.14em]" style={{ color: color }}>
                    {p.pole ? "Pôle" : "Mis en avant"}
                  </span>
                  <span className="block break-words text-base font-bold leading-snug text-encre [overflow-wrap:anywhere]">{p.name}</span>
                  {hub && <span className="block text-xs text-texte-discret">{hub}</span>}
                </span>
              </Link>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// « N personnes actives ces dernières 24 h » : a quiet mention per hub on `/` (Accueil); nothing when nobody moved.
export function ActivePeople({ active: active, hubName }: { active: ProjectHome["active"]; hubName: HubName }) {
  const rows = active.filter((a) => a.total > 0);
  if (rows.length === 0) return null;
  return (
    <ul data-testid="home-active-people" className="m-0 flex list-none flex-wrap items-center gap-x-6 gap-y-2 p-0">
      {rows.map((a) => {
        const hub = hubName(a.hub_id);
        return (
          <li key={a.hub_id} className="flex items-center gap-2.5">
            <span className="flex flex-none -space-x-1.5" aria-hidden="true">
              {a.people.map((u) => (
                <Avatar key={u.id} name={u.name} size={26} />
              ))}
            </span>
            <span className="text-sm text-encre-douce">
              {a.total} personne{a.total > 1 ? "s" : ""} active{a.total > 1 ? "s" : ""} ces dernières 24 h
              {hub ? ` (${hub})` : ""}
              <span className="sr-only"> : {a.people.map((u) => u.name).join(", ")}</span>
            </span>
          </li>
        );
      })}
    </ul>
  );
}

// « Créer à partir d'un modèle » : un lien par modèle actif du hub, vers le formulaire qui garde le
// choix du modèle (le nom du nouveau projet s'y donne, comme dans la v1).
export function FromATemplate({ templates: templates, hubName }: { templates: ProjectHome["templates"]; hubName: HubName }) {
  if (templates.length === 0) return null;
  return (
    <section aria-labelledby="t-modeles" className="flex flex-col gap-2">
      <h2 id="t-modeles" className="m-0 text-xl font-black text-encre">
        Créer à partir d'un modèle
      </h2>
      <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
        {templates.map((m) => {
          const hub = hubName(m.hub_id);
          return (
            <li key={`${m.hub_id}-${m.id}`}>
              <Link
                to={`/projects/new?hub=${m.hub_id}&template=${m.id}`}
                className={`inline-flex min-h-11 items-center gap-2 rounded-xl border border-encre/14 bg-white px-3 text-[15px] font-bold text-encre no-underline hover:bg-survol-liste ${focus}`}
              >
                <span className="[overflow-wrap:anywhere]">Utiliser « {m.name} »</span>
                {hub && <span className="text-xs font-normal text-texte-discret">{hub}</span>}
              </Link>
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// « Récemment visités » (v1 H4) : les projets que j'ai ouverts, du plus récent, en raccourcis sous les bandeaux.
// Rien quand je n'en ai ouvert aucun ; dix au plus (le serveur les borne).
export function VisitRecently({ projects: projects, hubName }: { projects: ProjectHome["recent"]; hubName: HubName }) {
  if (projects.length === 0) return null;
  return (
    <section aria-labelledby="t-recents" className="flex flex-col gap-2">
      <h2 id="t-recents" className="m-0 text-xs font-bold uppercase tracking-[0.12em] text-texte-discret">
        Récemment visités
      </h2>
      <ul data-testid="home-recents" className="m-0 flex list-none flex-wrap gap-2 p-0">
        {projects.map((p) => {
          const hub = hubName(p.hub_id);
          return (
            <li key={`${p.hub_id}-${p.id}`}>
              <Link
                to={`/projects/${p.id}`}
                className={`inline-flex min-h-11 items-center gap-2 rounded-full border border-encre/14 bg-white px-4 text-sm font-bold text-encre no-underline hover:border-encre/30 ${focus}`}
              >
                <span className="[overflow-wrap:anywhere]">{p.name}</span>
                {hub && <span className="text-xs font-normal text-texte-discret">{hub}</span>}
              </Link>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
