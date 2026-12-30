import { useMemo, useState } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import {
  useContactDashboard,
  type ContactDashboard,
  type DashboardCounts,
} from "../../api/contactDashboard";
import { useMe } from "../../api/me";
import { Card, StatTile } from "../../ui/Card";
import { Failure, initialFailure } from "../../ui/Failure";
import { SearchableList } from "../../ui/SearchableList";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton } from "../../ui/Feedback";
import { ContactsLens } from "./LensNav";
import { amount } from "./Requests";

// « Tableau de bord » of the CRM (lot 4, 2026-12-24): what came in during a
// year, what was won and lost, by month and by pole, why it was lost and how
// long people waited before a first call. The table by pole carries the same
// numbers as the chart, so nothing is read from colour alone.

// Validated with the dataviz checker on white: won and lost are the two series,
// « en cours » is context (a quiet neutral), each segment named in the legend
// and in the tooltip.
const SERIESES = [
  { key: "won", label: "Gagnées", color: "#3d7d42" },
  { key: "lost", label: "Perdues ou sans suite", color: "#e8a33a" },
  { key: "open", label: "En cours", color: "#d9d6e8" },
] as const;

const MONTHS = [
  "janv.",
  "févr.",
  "mars",
  "avr.",
  "mai",
  "juin",
  "juil.",
  "août",
  "sept.",
  "oct.",
  "nov.",
  "déc.",
];
const LONG_MONTHS = [
  "janvier",
  "février",
  "mars",
  "avril",
  "mai",
  "juin",
  "juillet",
  "août",
  "septembre",
  "octobre",
  "novembre",
  "décembre",
];
const plural = (n: number, one: string, many: string) =>
  `${n} ${n > 1 ? many : one}`;
const days = (n: number | null) =>
  n === null ? "–" : plural(n, "jour", "jours");

export function Dashboard() {
  return (
    <ContactsLens>
      <DashboardPage />
    </ContactsLens>
  );
}

function DashboardPage() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const [address, setAddress] = useSearchParams();
  const params = useMemo(() => {
    const p = new URLSearchParams();
    for (const key of ["year", "pole_id"]) {
      const v = address.get(key);
      if (v) p.set(key, v);
    }
    return p;
  }, [address]);
  const board = useContactDashboard(params, lens === true);
  const set = (key: string, v: string) =>
    setAddress(
      (before) => {
        const p = new URLSearchParams(before);
        if (v) p.set(key, v);
        else p.delete(key);
        return p;
      },
      { replace: true },
    );
  const refused =
    lens === false ||
    (board.error instanceof ApiError && board.error.status === 403);
  const d = board.data;

  return (
    <div className="flex min-w-0 flex-col gap-5">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0">
          <h1
            tabIndex={-1}
            className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
          >
            Tableau de bord
          </h1>
          <p className="m-0 mt-1 text-encre-douce">
            Les demandes de l'année : ce qui arrive, ce qu'on gagne et pourquoi
            on perd.
          </p>
        </div>
        {d && (
          <div className="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto">
            <div className="sm:w-36">
              <SearchableList
                compact
                etiquette="Année"
                options={d.years.map((y) => ({
                  valeur: String(y),
                  libelle: String(y),
                }))}
                valeur={String(d.year)}
                onChoose={(v) => set("year", v)}
              />
            </div>
            <div className="sm:w-48">
              <SearchableList
                compact
                etiquette="Pôle"
                options={[
                  { valeur: "", libelle: "Pôle : tous" },
                  ...d.poles.map((p) => ({
                    valeur: String(p.id),
                    libelle: p.label,
                  })),
                ]}
                valeur={address.get("pole_id") ?? ""}
                onChoose={(v) => set("pole_id", v)}
              />
            </div>
          </div>
        )}
      </header>

      {refused ? (
        <div role="alert" className="rounded-[22px] bg-white p-6">
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">
            Le tableau de bord est réservé aux personnes qui ont la lentille
            Contacts dans ce hub.
          </p>
        </div>
      ) : initialFailure(board) ? (
        <Failure quoi="le tableau de bord" query={board} />
      ) : !d ? (
        <Skeleton lignes={6} label="Chargement du tableau de bord" />
      ) : (
        <Board d={d} />
      )}
    </div>
  );
}

function Board({ d }: { d: ContactDashboard }) {
  const t = d.totals;
  const decided = t.won + t.lost + t.dropped;
  return (
    <>
      <div className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <StatTile
          rang={1}
          valeur={t.received}
          legende={t.open > 0 ? `reçues, dont ${t.open} en cours` : "reçues"}
        />
        <StatTile
          rang={4}
          valeur={t.won}
          legende={
            t.won_rate === null
              ? "gagnées"
              : `gagnées, ${t.won_rate} % des ${plural(decided, "demande tranchée", "demandes tranchées")}`
          }
        />
        <StatTile
          rang={2}
          valeur={t.lost + t.dropped}
          legende={
            t.dropped > 0 ? `perdues, dont ${t.dropped} sans suite` : "perdues"
          }
        />
        <StatTile
          rang={3}
          valeur={days(t.median_days_to_first_contact)}
          legende={
            t.waiting_first_contact > 0
              ? `avant le premier contact, ${t.waiting_first_contact} attendent encore`
              : "avant le premier contact (médiane)"
          }
        />
      </div>

      <Card
        className="min-w-0"
        titre="Par mois"
        compteur={
          t.amount_won_cents > 0
            ? `${amount(t.amount_won_cents)} HTVA gagnés`
            : undefined
        }
      >
        {t.received === 0 ? (
          <p className="m-0 text-encre-douce">Aucune demande cette année-là.</p>
        ) : (
          <Months d={d} />
        )}
      </Card>

      <div className="grid min-w-0 gap-5 xl:grid-cols-[minmax(0,3fr)_minmax(0,2fr)] xl:items-start">
        <Card className="min-w-0" titre="Par pôle">
          <Poles d={d} />
        </Card>
        <div className="flex min-w-0 flex-col gap-5">
          <Card
            className="min-w-0"
            titre="Pourquoi on perd"
            compteur={
              t.lost + t.dropped > 0
                ? plural(t.lost + t.dropped, "demande", "demandes")
                : undefined
            }
          >
            {d.loss_reasons.length === 0 ? (
              <p className="m-0 text-encre-douce">
                Rien de perdu cette année-là.
              </p>
            ) : (
              <Bars
                rows={d.loss_reasons.map((r) => ({
                  label: r.reason,
                  count: r.count,
                }))}
                color="#e8a33a"
                label="Raisons de perte"
              />
            )}
          </Card>
          <Card className="min-w-0" titre="D'où elles viennent">
            {d.origins.length === 0 ? (
              <p className="m-0 text-encre-douce">
                Aucune demande cette année-là.
              </p>
            ) : (
              <Bars
                rows={d.origins.map((o) => ({
                  label: o.label,
                  count: o.count,
                }))}
                color="#5b5781"
                label="Origines"
              />
            )}
          </Card>
        </div>
      </div>
      <p className="m-0 text-secondaire text-texte-discret">
        Les demandes du Design Lab se suivent et se comptent dans Terranova.
      </p>
    </>
  );
}

function Months({ d }: { d: ContactDashboard }) {
  const [hover, setHover] = useState<number | null>(null);
  const max = Math.max(1, ...d.months.map((m) => m.received));
  const value = (m: DashboardCounts, key: (typeof SERIESES)[number]["key"]) =>
    key === "lost" ? m.lost + m.dropped : m[key];
  return (
    <div>
      <ul
        aria-hidden="true"
        className="m-0 mb-4 flex list-none flex-wrap gap-x-5 gap-y-1 p-0 text-secondaire text-encre-douce"
      >
        {SERIESES.map((s) => (
          <li key={s.key} className="inline-flex items-center gap-2">
            <span
              className="size-3 rounded-[3px]"
              style={{ background: s.color }}
            />
            {s.label}
          </li>
        ))}
      </ul>
      <div className="overflow-x-auto">
        <ol
          aria-label="Demandes reçues par mois"
          className="m-0 grid h-56 list-none grid-cols-12 items-end gap-1 sm:gap-2 border-b border-encre/15 p-0"
        >
          {d.months.map((m, i) => {
            const label = `${LONG_MONTHS[i]} : ${plural(m.received, "demande reçue", "demandes reçues")}, ${m.won} gagnée${m.won > 1 ? "s" : ""}, ${m.lost + m.dropped} perdue${m.lost + m.dropped > 1 ? "s" : ""}, ${m.open} en cours`;
            return (
              <li
                key={m.month}
                tabIndex={0}
                aria-label={label}
                onMouseEnter={() => setHover(i)}
                onMouseLeave={() => setHover(null)}
                onFocus={() => setHover(i)}
                onBlur={() => setHover(null)}
                className="relative flex h-full flex-col justify-end rounded-md outline-none focus-visible:ring-2 focus-visible:ring-prune"
              >
                {m.received > 0 && (
                  <span className="mb-1 text-center text-[11px] font-bold sm:text-[13px] tabular-nums text-encre-douce">
                    {m.received}
                  </span>
                )}
                <span
                  className="flex flex-col-reverse gap-[2px] overflow-hidden rounded-t-[4px]"
                  style={{ height: `${(m.received / max) * 85}%` }}
                >
                  {SERIESES.map((s) => {
                    const v = value(m, s.key);
                    return v > 0 ? (
                      <span
                        key={s.key}
                        style={{ flexGrow: v, background: s.color }}
                      />
                    ) : null;
                  })}
                </span>
                {hover === i && m.received > 0 && (
                  <span
                    role="tooltip"
                    className={`pointer-events-none absolute bottom-full z-10 mb-2 w-44 rounded-xl ${i < 2 ? "left-0" : i > 9 ? "right-0" : "left-1/2 -translate-x-1/2"} bg-encre px-3 py-2 text-[13px] text-white shadow-infobulle`}
                  >
                    <b className="block capitalize">{LONG_MONTHS[i]}</b>
                    {plural(m.received, "reçue", "reçues")}
                    {SERIESES.map((s) => (
                      <span key={s.key} className="flex items-center gap-1.5">
                        <span
                          className="size-2 rounded-full"
                          style={{ background: s.color }}
                        />
                        {s.label} : {value(m, s.key)}
                      </span>
                    ))}
                  </span>
                )}
              </li>
            );
          })}
        </ol>
        <div
          aria-hidden="true"
          className="grid grid-cols-12 gap-1 pt-2 text-center text-[11px] sm:gap-2 sm:text-[13px] text-texte-discret"
        >
          {MONTHS.map((m) => (
            <span key={m}>
              <span className="sm:hidden">{m[0]!.toUpperCase()}</span>
              <span className="hidden sm:inline">{m}</span>
            </span>
          ))}
        </div>
      </div>
    </div>
  );
}

function Poles({ d }: { d: ContactDashboard }) {
  if (d.by_pole.length === 0)
    return (
      <p className="m-0 text-encre-douce">Aucune demande cette année-là.</p>
    );
  const CELL = "px-2 py-2.5 text-right tabular-nums";
  return (
    <div className="-mx-2 overflow-x-auto">
      <table className="w-full min-w-[34rem] border-collapse text-[15px]">
        <thead>
          <tr className="text-[13px] font-bold text-texte-discret">
            <th scope="col" className="px-2 pb-2 text-left font-bold">
              Pôle
            </th>
            {[
              "Reçues",
              "Gagnées",
              "Perdues",
              "En cours",
              "Réussite",
              "1er contact",
            ].map((h) => (
              <th
                key={h}
                scope="col"
                className="px-2 pb-2 text-right font-bold"
              >
                {h}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {d.by_pole.map((r) => (
            <tr key={r.pole?.id ?? "none"} className="border-t border-encre/10">
              <th scope="row" className="px-2 py-2.5 text-left font-normal">
                {r.pole ? (
                  <PoleChip
                    pole={poleFromKey(r.pole.key)}
                    label={r.pole.label}
                  />
                ) : (
                  <span className="text-encre-douce">Sans pôle</span>
                )}
              </th>
              <td className={`${CELL} font-black text-encre`}>{r.received}</td>
              <td className={CELL}>{r.won}</td>
              <td className={CELL}>{r.lost + r.dropped}</td>
              <td className={CELL}>{r.open}</td>
              <td className={CELL}>
                {r.won_rate === null ? "–" : `${r.won_rate} %`}
              </td>
              <td className={CELL}>{days(r.median_days_to_first_contact)}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function Bars({
  rows,
  color,
  label,
}: {
  rows: { label: string; count: number }[];
  color: string;
  label: string;
}) {
  const max = Math.max(1, ...rows.map((r) => r.count));
  return (
    <ul aria-label={label} className="m-0 flex list-none flex-col gap-2.5 p-0">
      {rows.map((r) => (
        <li
          key={r.label}
          className="grid grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)_2rem] items-center gap-3 text-[15px]"
        >
          <span className="truncate text-encre" title={r.label}>
            {r.label}
          </span>
          <span className="h-2.5 rounded-full bg-encre/5">
            <span
              className="block h-full rounded-full"
              style={{ width: `${(r.count / max) * 100}%`, background: color }}
            />
          </span>
          <span className="text-right font-bold tabular-nums text-encre">
            {r.count}
          </span>
        </li>
      ))}
    </ul>
  );
}
