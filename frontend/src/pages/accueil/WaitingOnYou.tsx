import type { HomeWaiting } from "../../api/home";
import { ouvrirMention } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { TextLink } from "../../ui/Navigation";
import { actionLook, CardHead, homeCard, HubPill, line, muted, plural } from "./parts";

// « On t'attend »: what someone asks of me and I have not opened yet. Opening a
// line marks its notification read, so it leaves the card by itself.

const ASKS: Record<HomeWaiting["kind"], { says: string; action: string }> = {
  mention: { says: "t'a mentionné·e", action: "Ouvrir" },
  task: { says: "t'a confié une tâche", action: "Voir" },
  event: { says: "t'invite à un événement", action: "Voir" },
  email: { says: "t'a confié un email", action: "Ouvrir" },
  mail_review: { says: "te demande de relire un email", action: "Relire" },
};

export function WaitingOnYou({ waiting, others, hubName }: { waiting: HomeWaiting[]; others: number; hubName: (id: number | null) => string | null }) {
  if (waiting.length === 0) return null;
  return (
    <Card className={homeCard} data-testid="home-waiting" aria-labelledby="t-waiting">
      <CardHead id="t-waiting" title="On t'attend" />
      <ul className="m-0 list-none p-0">
        {waiting.map((w) => (
          <li key={w.id} className={line}>
            <a href={ouvrirMention(w.id)} className={`group flex min-h-11 items-center gap-3 py-3 text-encre no-underline ${FOCUS}`}>
              <Avatar name={w.actor} />
              <span className="min-w-0 flex-1">
                <span className="block text-corps font-bold leading-snug">
                  {w.actor_short} {ASKS[w.kind].says}
                  <HubPill name={hubName(w.hub_id)} />
                </span>
                {w.title && <span className={`${muted} line-clamp-2`}>{w.title}</span>}
              </span>
              <span className={actionLook}>{ASKS[w.kind].action}</span>
            </a>
          </li>
        ))}
      </ul>
      {others > 0 && (
        <p className={`${muted} flex flex-wrap items-center gap-x-1 text-courant! ${line}`}>
          {`Et ${others} ${plural(others, "autre", "autres")}.`}
          <TextLink to="/notifications" className="inline-flex min-h-11 items-center">
            Tout voir
          </TextLink>
        </p>
      )}
    </Card>
  );
}
