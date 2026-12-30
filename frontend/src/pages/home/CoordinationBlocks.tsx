import { useAcademyHome, type SessionAcademy } from "../../api/academy";
import { euros, useAdministrationHome, type ToProcessRow } from "../../api/administration";
import { useMe } from "../../api/me";
import { dayOf, shortMonth, dayNumber, shortRange } from "../../lib/dates";
import { AppLink } from "../academy/AcademyLayout";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { actionLook, CardHead, HeadLink, homeCard, line, muted } from "./parts";

// Les blocs de coordination de l'accueil : « Sessions Academy à venir » pour qui
// a la lentille Academy, « Administratif à traiter » pour qui a la lentille
// Administratif. Chacun lit l'API de l'accueil de sa lentille (mêmes chiffres que
// là-bas, mêmes droits) et ne s'affiche que s'il a quelque chose à dire.

const SESSIONS_MAX = 3;
const MAX_ROWS = 4;

const rowClass = `group flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline ${FOCUS}`;
const tileClass = "flex size-[46px] flex-none flex-col items-center justify-center rounded-menu text-h3-carte font-black leading-none";

export function UpcomingSessions() {
  const me = useMe();
  const academy = useAcademyHome(null, (me.data?.grants ?? []).includes("academio"));
  // « À venir » côté serveur veut dire « ni terminée ni annulée » : une session
  // passée qu'on n'a pas clôturée y reste. L'accueil ne garde que celles qui
  // finissent aujourd'hui ou plus tard ; les sessions sans date viennent après.
  const today = dayOf(new Date());
  const all = (academy.data?.a_venir ?? []).filter((s) => !s.annulee);
  const sessions = [...all.filter((s) => s.du && (s.au ?? s.du) >= today), ...all.filter((s) => !s.du)].slice(0, SESSIONS_MAX);
  if (sessions.length === 0) return null;
  return <SessionCard sessions={sessions} />;
}

// Le serveur range les lignes dans l'ordre du geste ; l'accueil met l'urgent
// en tête pour ne jamais le couper, et compte ce qu'il ne montre pas.
export function useToProcessAdministration(): { lignes: ToProcessRow[]; autres: number } {
  const me = useMe();
  const administration = useAdministrationHome({}, (me.data?.grants ?? []).includes("administratio"));
  const all = administration.data?.a_traiter?.lignes ?? [];
  const rows = [...all.filter((l) => l.ton === "urgent"), ...all.filter((l) => l.ton !== "urgent")];
  return { lignes: rows.slice(0, MAX_ROWS), autres: Math.max(0, rows.length - MAX_ROWS) };
}

function SessionCard({ sessions }: { sessions: SessionAcademy[] }) {
  return (
    <Card className={homeCard} aria-labelledby="t-sessions">
      <CardHead id="t-sessions" title="Sessions Academy à venir">
        <HeadLink to="/academy">
          <span className="max-md:sr-only">Toute l'</span>Academy
        </HeadLink>
      </CardHead>
      <ul className="m-0 list-none p-0">
        {sessions.map((s) => (
          <li key={s.id} className={line}>
            <AppLink url={s.url} className={rowClass}>
              {s.du ? (
                <span aria-hidden="true" className={`${tileClass} bg-pole-academy-teinte text-pole-academy-texte`}>
                  {dayNumber(s.du)}
                  <span className="mt-0.5 text-sur-titre">{shortMonth(s.du)}</span>
                </span>
              ) : (
                <span aria-hidden="true" className={`${tileClass} bg-canevas`} />
              )}
              <span className="min-w-0 flex-1">
                {s.du && <span className="sr-only">{shortRange(s.du, s.au)} : </span>}
                <b className="block text-corps font-bold leading-snug group-hover:underline">{s.nom}</b>
                <span className="block text-secondaire text-texte-discret">{s.lieu ?? "Lieu à préciser"}</span>
              </span>
              <span className="flex-none text-right text-secondaire font-bold text-encre-douce">
                {s.capacite ? `${s.inscrits} sur ${s.capacite} places` : `${s.inscrits} inscrit${s.inscrits > 1 ? "s" : ""}`}
              </span>
            </AppLink>
          </li>
        ))}
      </ul>
    </Card>
  );
}

const YOUR: Record<ToProcessRow["ton"], string> = {
  urgent: "bg-tuile-rose text-ton-erreur",
  a_faire: "bg-tuile-ble text-ton-attention",
  association: "bg-encre/7 text-encre-douce",
};

export function AdministrationToProcess({ lignes: rows, autres: other }: { lignes: ToProcessRow[]; autres: number }) {
  return (
    <Card className={homeCard} aria-labelledby="t-administratif">
      <CardHead id="t-administratif" title="Administratif à traiter">
        <HeadLink to="/administration">Tout l'Administratif</HeadLink>
      </CardHead>
      <ul className="m-0 list-none p-0">
        {rows.map((l) => (
          <li key={l.cle} className={line}>
            <AppLink url={l.url} className={rowClass}>
              <span className={`${tileClass} ${YOUR[l.ton]}`}>{l.nombre}</span>{" "}
              <span className="min-w-0 flex-1">
                <b className="block text-corps font-bold leading-snug group-hover:underline">{l.libelle}</b>
                {(l.montant_cents || l.indice) && (
                  <span className="block text-secondaire text-texte-discret">{[l.montant_cents ? euros(l.montant_cents) : null, l.indice].filter(Boolean).join(" · ")}</span>
                )}
              </span>
              <span className={actionLook}>Traiter</span>
            </AppLink>
          </li>
        ))}
      </ul>
      {other > 0 && (
        <p className={`${muted} py-3 ${line}`}>
          Et {other} autre{other > 1 ? "s" : ""} chose{other > 1 ? "s" : ""} à traiter dans l'Administratif.
        </p>
      )}
    </Card>
  );
}
