import type { ReactNode } from "react";
import { NavLink } from "react-router";
import { useRequests } from "../../api/contactRequests";
import { useMe } from "../../api/me";
import { FOCUS } from "../../ui/Button";
import { Icon, type IconName } from "../../ui/Icon";

// The Contacts lens, around its lists (CRM lot 2, mock-up of 2026-12-24): on a
// wide screen a column (all the contacts, then « Suivi »: Demandes and
// À relancer with its count); on a phone the same places as pills on top.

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
  const requests = useRequests(ALL, !!me.data?.grants.includes("contacto"));
  const d = requests.data;
  const places: Place[] = [
    {
      to: "/contacts",
      label: "Tous les contacts",
      icon: "contacts",
      end: true,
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
  ];
  return (
    <div className="flex min-w-0 flex-col gap-5 lg:flex-row lg:items-start lg:gap-8">
      <nav
        aria-label="Contacts"
        className="lg:sticky lg:top-6 lg:w-56 lg:flex-none"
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
        </ul>
        <div className="hidden flex-col gap-1 lg:flex">
          <Item p={places[0]!} />
          <p className="m-0 mb-1 mt-5 px-3 text-[11px] font-bold uppercase tracking-[0.14em] text-texte-discret">
            Suivi
          </p>
          <Item p={places[1]!} />
          <Item p={places[2]!} />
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
