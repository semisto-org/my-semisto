import type { ProjectHome } from "../../api/myProjects";
import { Avatar } from "../../ui/Avatar";

// The people active in the last 24 hours, on the home page. `hubName` only
// answers when I belong to several hubs.

type HubName = (id: number) => string | null;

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
