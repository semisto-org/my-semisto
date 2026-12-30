import type { ReactNode } from "react";
import { NavLink, useLocation } from "react-router";
import { LIST_COLORS, useContactLists } from "../../api/contactLists";
import { useRequests } from "../../api/contactRequests";
import { useSuggestions } from "../../api/contactSuggestions";
import { useMe } from "../../api/me";
import { FOCUS } from "../../ui/Button";
import { Icon, type IconName } from "../../ui/Icon";

// The Contacts lens, around its lists (CRM lot 2, mock-up of 2026-12-24): on a
// wide screen a column (all the contacts, then « Suivi »: Demandes and
// À relancer with its count, then the network lists of lot 3 with their dot);
// on a phone the same places as pills on top.

const ALL = new URLSearchParams();

type Place = {
  to: string;
  label: string;
  icon: IconName;
  count?: number;
  alert?: boolean;
  end?: boolean;
};

export function ContactsLens({ children }: { children: ReactNode }) {
  const me = useMe();
  const { pathname } = useLocation();
  const lens = !!me.data?.grants.includes("contacto");
  const requests = useRequests(ALL, lens);
  const lists = useContactLists(lens);
  const suggestions = useSuggestions(lens);
  const d = requests.data;
  const network = lists.data?.lists ?? [];
  const places: Place[] = [
    {
      to: "/contacts",
      label: "Tous les contacts",
      icon: "contacts",
      end: true,
    },
    {
      to: "/contacts/to-complete",
      label: "À compléter",
      icon: "crayon",
      count: suggestions.data?.rows.length,
    },
    {
      to: "/contacts/requests",
      label: "Demandes",
      icon: "drapeau",
      count: d?.counts.open,
    },
    {
      to: "/contacts/follow-ups",
      label: "À relancer",
      icon: "cloche",
      count: d?.follow_ups,
      alert: true,
    },
    {
      to: "/contacts/dashboard",
      label: "Tableau de bord",
      icon: "finances",
    },
  ];
  return (
    <div className="flex min-w-0 flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
      <nav
        aria-label="Contacts"
        className="lg:sticky lg:top-6 lg:w-60 lg:flex-none"
      >
        <ul className="m-0 flex list-none gap-2 overflow-x-auto p-0 pb-1 lg:hidden">
          {places.map((p) => (
            <li key={p.to} className="flex-none">
              <NavLink
                to={p.to}
                end={p.end}
                className={({ isActive }) =>
                  `inline-flex h-10 items-center gap-1.5 rounded-full px-4 text-[15px] font-bold no-underline ${FOCUS} ${isActive ? "bg-encre text-white" : "border border-encre/14 bg-white text-encre"}`
                }
              >
                {p.end ? "Tous" : p.label}
                {!!p.count && p.alert && (
                  <span className="tabular-nums">{p.count}</span>
                )}
              </NavLink>
            </li>
          ))}
          {network.length > 0 && (
            <li className="flex-none">
              <NavLink
                to={`/contacts/lists/${network[0]!.id}`}
                className={({ isActive }) =>
                  `inline-flex h-10 items-center gap-1.5 rounded-full px-4 text-[15px] font-bold no-underline ${FOCUS} ${isActive || pathname.startsWith("/contacts/lists") ? "bg-encre text-white" : "border border-encre/14 bg-white text-encre"}`
                }
              >
                Réseau
              </NavLink>
            </li>
          )}
        </ul>
        {network.length > 0 && <MobileLists lists={network} />}
        <div className="hidden flex-col gap-1 lg:flex">
          <Item p={places[0]!} />
          <Item p={places[1]!} />
          <p className="m-0 mb-1 mt-5 px-3 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret">
            Suivi
          </p>
          <Item p={places[2]!} />
          <Item p={places[3]!} />
          <Item p={places[4]!} />
          {network.length > 0 && (
            <>
              <p className="m-0 mb-1 mt-5 px-3 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret">
                Listes réseau
              </p>
              {network.map((l) => (
                <NavLink
                  key={l.id}
                  to={`/contacts/lists/${l.id}`}
                  className={({ isActive }) =>
                    `flex h-10 items-center gap-2.5 rounded-xl px-3 text-[15px] no-underline ${FOCUS} ${isActive ? "bg-tuile-lavande font-black text-encre" : "font-semibold text-encre-douce hover:bg-encre/5 hover:text-encre"}`
                  }
                >
                  <span
                    aria-hidden="true"
                    className="mx-[3px] size-2.5 flex-none rounded-full"
                    style={{ background: LIST_COLORS[l.color] }}
                  />
                  <span className="min-w-0 flex-1 truncate">{l.name}</span>
                  <span className="text-sm tabular-nums text-texte-discret">
                    {l.count}
                  </span>
                </NavLink>
              ))}
              {lists.data?.admin && (
                <NavLink
                  to={`/contacts/lists/${network[0]!.id}?edit=new`}
                  className={`flex h-10 items-center gap-2.5 rounded-xl px-3 text-[15px] font-semibold text-encre-douce no-underline hover:bg-encre/5 hover:text-encre ${FOCUS}`}
                >
                  <Icon name="ajouter" size={16} />
                  Nouvelle liste
                </NavLink>
              )}
            </>
          )}
        </div>
      </nav>
      <div className="min-w-0 flex-1">{children}</div>
    </div>
  );
}

function Item({ p }: { p: Place }) {
  return (
    <NavLink
      to={p.to}
      end={p.end}
      className={({ isActive }) =>
        `flex h-10 items-center gap-2.5 rounded-xl px-3 text-[15px] no-underline ${FOCUS} ${isActive ? "bg-tuile-lavande font-black text-encre" : "font-semibold text-encre-douce hover:bg-encre/5 hover:text-encre"}`
      }
    >
      <Icon name={p.icon} size={16} />
      <span className="flex-1">{p.label}</span>
      {p.count !== undefined &&
        (p.alert ? (
          p.count > 0 && (
            <span
              className="inline-flex h-5 min-w-5 items-center justify-center rounded-full bg-alerte px-1.5 text-xs font-black text-white tabular-nums"
              aria-label={`${p.count} à relancer`}
            >
              {p.count}
            </span>
          )
        ) : (
          <span className="text-sm tabular-nums text-texte-discret">
            {p.count}
          </span>
        ))}
    </NavLink>
  );
}

// On a phone, inside « Réseau »: the lists as a second row of pills.
function MobileLists({
  lists,
}: {
  lists: { id: number; name: string; color: keyof typeof LIST_COLORS }[];
}) {
  const { pathname } = useLocation();
  if (!pathname.startsWith("/contacts/lists")) return null;
  return (
    <ul
      aria-label="Listes réseau"
      className="m-0 mt-2 flex list-none gap-2 overflow-x-auto p-0 pb-1 lg:hidden"
    >
      {lists.map((l) => (
        <li key={l.id} className="flex-none">
          <NavLink
            to={`/contacts/lists/${l.id}`}
            className={({ isActive }) =>
              `inline-flex h-9 items-center gap-2 rounded-full px-3.5 text-[14px] font-bold no-underline ${FOCUS} ${isActive ? "bg-tuile-lavande text-encre" : "text-encre-douce"}`
            }
          >
            <span
              aria-hidden="true"
              className="size-2.5 rounded-full"
              style={{ background: LIST_COLORS[l.color] }}
            />
            {l.name}
          </NavLink>
        </li>
      ))}
    </ul>
  );
}
