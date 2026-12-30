import { useAccueilAcademy, type SessionAcademy } from "../../api/academy";
import { euros, useAccueilAdministratif, type LigneATraiter } from "../../api/administratif";
import { useMe } from "../../api/me";
import { jourDe, moisCourt, numeroDuJour, plageCourte } from "../../lib/dates";
import { Lien } from "../academy/CadreAcademy";
import { FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { actionLook, CardHead, HeadLink, homeCard, line, muted } from "./parts";

// Les blocs de coordination de l'accueil : « Sessions Academy à venir » pour qui
// a la lentille Academy, « Administratif à traiter » pour qui a la lentille
// Administratif. Chacun lit l'API de l'accueil de sa lentille (mêmes chiffres que
// là-bas, mêmes droits) et ne s'affiche que s'il a quelque chose à dire.

const SESSIONS_MAX = 3;
const LIGNES_MAX = 4;

const ligne = `group flex min-h-11 items-center gap-3.5 py-3 text-encre no-underline ${FOCUS}`;
const tuile = "flex size-[46px] flex-none flex-col items-center justify-center rounded-menu text-h3-carte font-black leading-none";

export function SessionsAVenir() {
  const me = useMe();
  const academy = useAccueilAcademy(null, (me.data?.grants ?? []).includes("academio"));
  // « À venir » côté serveur veut dire « ni terminée ni annulée » : une session
  // passée qu'on n'a pas clôturée y reste. L'accueil ne garde que celles qui
  // finissent aujourd'hui ou plus tard ; les sessions sans date viennent après.
  const aujourdhui = jourDe(new Date());
  const toutes = (academy.data?.a_venir ?? []).filter((s) => !s.annulee);
  const sessions = [...toutes.filter((s) => s.du && (s.au ?? s.du) >= aujourdhui), ...toutes.filter((s) => !s.du)].slice(0, SESSIONS_MAX);
  if (sessions.length === 0) return null;
  return <CarteSessions sessions={sessions} />;
}

// Le serveur range les lignes dans l'ordre du geste ; l'accueil met l'urgent
// en tête pour ne jamais le couper, et compte ce qu'il ne montre pas.
export function useAdministratifATraiter(): { lignes: LigneATraiter[]; autres: number } {
  const me = useMe();
  const administratif = useAccueilAdministratif({}, (me.data?.grants ?? []).includes("administratio"));
  const toutes = administratif.data?.a_traiter?.lignes ?? [];
  const rangees = [...toutes.filter((l) => l.ton === "urgent"), ...toutes.filter((l) => l.ton !== "urgent")];
  return { lignes: rangees.slice(0, LIGNES_MAX), autres: Math.max(0, rangees.length - LIGNES_MAX) };
}

function CarteSessions({ sessions }: { sessions: SessionAcademy[] }) {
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
            <Lien url={s.url} className={ligne}>
              {s.du ? (
                <span aria-hidden="true" className={`${tuile} bg-pole-academy-teinte text-pole-academy-texte`}>
                  {numeroDuJour(s.du)}
                  <span className="mt-0.5 text-sur-titre">{moisCourt(s.du)}</span>
                </span>
              ) : (
                <span aria-hidden="true" className={`${tuile} bg-canevas`} />
              )}
              <span className="min-w-0 flex-1">
                {s.du && <span className="sr-only">{plageCourte(s.du, s.au)} : </span>}
                <b className="block text-corps font-bold leading-snug group-hover:underline">{s.nom}</b>
                <span className="block text-secondaire text-texte-discret">{s.lieu ?? "Lieu à préciser"}</span>
              </span>
              <span className="flex-none text-right text-secondaire font-bold text-encre-douce">
                {s.capacite ? `${s.inscrits} sur ${s.capacite} places` : `${s.inscrits} inscrit${s.inscrits > 1 ? "s" : ""}`}
              </span>
            </Lien>
          </li>
        ))}
      </ul>
    </Card>
  );
}

const TON: Record<LigneATraiter["ton"], string> = {
  urgent: "bg-tuile-rose text-ton-erreur",
  a_faire: "bg-tuile-ble text-ton-attention",
  association: "bg-encre/7 text-encre-douce",
};

export function AdministratifATraiter({ lignes, autres }: { lignes: LigneATraiter[]; autres: number }) {
  return (
    <Card className={homeCard} aria-labelledby="t-administratif">
      <CardHead id="t-administratif" title="Administratif à traiter">
        <HeadLink to="/administration">Tout l'Administratif</HeadLink>
      </CardHead>
      <ul className="m-0 list-none p-0">
        {lignes.map((l) => (
          <li key={l.cle} className={line}>
            <Lien url={l.url} className={ligne}>
              <span className={`${tuile} ${TON[l.ton]}`}>{l.nombre}</span>{" "}
              <span className="min-w-0 flex-1">
                <b className="block text-corps font-bold leading-snug group-hover:underline">{l.libelle}</b>
                {(l.montant_cents || l.indice) && (
                  <span className="block text-secondaire text-texte-discret">{[l.montant_cents ? euros(l.montant_cents) : null, l.indice].filter(Boolean).join(" · ")}</span>
                )}
              </span>
              <span className={actionLook}>Traiter</span>
            </Lien>
          </li>
        ))}
      </ul>
      {autres > 0 && (
        <p className={`${muted} py-3 ${line}`}>
          Et {autres} autre{autres > 1 ? "s" : ""} chose{autres > 1 ? "s" : ""} à traiter dans l'Administratif.
        </p>
      )}
    </Card>
  );
}
