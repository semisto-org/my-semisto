import type { PreviewPage } from "../../../api/academyPreview";
import { FOCUS } from "../../../ui/Button";
import { Card } from "../../../ui/Card";
import { CardHead, HeadLink, homeCard, line, muted } from "../../home/parts";
import { euros, AppLink } from "../SessionHeader";
import { longDay } from "./days";

// The right column of the overview: the two gauges, and the automatic e-mails with the day they leave.

export function Gauges({ page }: { page: PreviewPage }) {
  const { taken, capacity, free } = page.seats;
  const { paid_cents: paid, expected_cents: expected } = page.money;
  const url = (key: string) => page.entete.onglets.find((o) => o.cle === key)?.url;
  return (
    <div className="order-first grid grid-cols-2 gap-3 md:gap-5 lg:order-none">
      <Gauge
        testid="gauge-seats"
        url={url("inscrits")}
        label="Inscrit·es"
        value={capacity ? `${taken} sur ${capacity}` : String(taken)}
        detail={capacity === null ? "Sans limite de places" : free ? `${free} ${free > 1 ? "places libres" : "place libre"}` : "Complet"}
        part={capacity ? taken / capacity : 0}
      />
      <Gauge
        testid="gauge-money"
        url={url("finances")}
        label="Encaissé"
        value={euros(paid)}
        detail={expected ? `sur ${euros(expected)} attendus` : "Rien d'attendu"}
        part={expected ? paid / expected : 0}
      />
    </div>
  );
}

function Gauge({ testid, url, label, value, detail, part }: { testid: string; url: string | undefined; label: string; value: string; detail: string; part: number }) {
  const inside = (
    <>
      <span className="block text-secondaire font-bold text-texte-discret">{label}</span>
      <span className="mt-1 block whitespace-nowrap text-[22px] font-black leading-tight tabular-nums tracking-tight text-encre md:text-[26px]">{value}</span>
      <span className={`block ${muted}`}>{detail}</span>
      <span aria-hidden="true" className="mt-3 block h-2 overflow-hidden rounded-full bg-tuile-lavande">
        <span className="block h-full rounded-full bg-prune" style={{ width: `${Math.round(Math.min(Math.max(part, 0), 1) * 100)}%` }} />
      </span>
    </>
  );
  const look = "block min-w-0 rounded-carte bg-white px-4 py-4 shadow-carte-douce md:px-5";
  return url ? (
    <AppLink url={url} data-testid={testid} className={`${look} no-underline hover:bg-survol-liste ${FOCUS}`}>
      {inside}
    </AppLink>
  ) : (
    <div data-testid={testid} className={look}>
      {inside}
    </div>
  );
}

export function EmailsCard({ emails }: { emails: PreviewPage["emails_auto"] }) {
  if (emails.planned.length === 0) return null;
  return (
    <Card className={homeCard} aria-labelledby="emails-title" data-testid="emails-auto">
      <CardHead id="emails-title" title="Emails qui partiront seuls">
        <HeadLink to={emails.url.replace(/^\/app/, "")}>Voir</HeadLink>
      </CardHead>
      <ul className="m-0 list-none p-0">
        {emails.planned.map((m) => (
          <li key={`${m.genre}-${m.date}`} className={`flex items-center justify-between gap-3 py-2.5 text-courant ${line}`}>
            <span className="min-w-0 font-bold text-encre">{m.libelle}</span>
            <span className="flex-none text-texte-discret">{longDay(m.date)}</span>
          </li>
        ))}
      </ul>
    </Card>
  );
}
