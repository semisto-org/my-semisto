import { useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useFollowUps,
  usePostpone,
  useUpdateRequest,
  type ContactRequestRow,
} from "../../api/contactRequests";
import { useMe } from "../../api/me";
import { Avatar } from "../../ui/Avatar";
import { Button, FOCUS } from "../../ui/Button";
import { Echec, echecInitial } from "../../ui/Echec";
import { Icon } from "../../ui/Icon";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { Skeleton, ToastProvider, useToast } from "../../ui/Retours";
import { ContactsLens } from "./LensNav";
import { amount, NoteFollowUp, PoleOf, SECTION, shortDay } from "./Requests";

// « À relancer » (CRM lot 2, decision of 2026-12-24): the offers sent without
// news for 14 days, or whose postponed day has come. Nothing goes to the client
// by itself: the owner calls or writes, then notes it, postpones it or drops it.

const SEGMENT =
  "inline-flex h-9 items-center gap-1.5 rounded-full px-3.5 text-[14px] font-bold";

export function FollowUps() {
  return (
    <ToastProvider>
      <ContactsLens>
        <FollowUpsPage />
      </ContactsLens>
    </ToastProvider>
  );
}

function FollowUpsPage() {
  const me = useMe();
  const lens = me.data ? me.data.grants.includes("contacto") : null;
  const [mine, setMine] = useState(false);
  const list = useFollowUps(mine, lens === true);
  const refused =
    lens === false ||
    (list.error instanceof ApiError && list.error.status === 403);
  const d = list.data;
  return (
    <div className="flex min-w-0 flex-col gap-5">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div className="min-w-0 max-w-2xl">
          <h1
            tabIndex={-1}
            className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none"
          >
            À relancer
          </h1>
          <p className="m-0 mt-1 text-encre-douce">
            Les offres sans nouvelles depuis 14 jours. Rien ne part tout seul
            vers le client : c'est à la porteuse ou au porteur d'appeler ou
            d'écrire.
          </p>
        </div>
        {d && (
          <div
            role="group"
            aria-label="Relances"
            className="inline-flex rounded-full border border-encre/14 bg-white p-1"
          >
            <button
              type="button"
              aria-pressed={mine}
              onClick={() => setMine(true)}
              className={`${SEGMENT} ${FOCUS} ${mine ? "bg-prune text-white" : "text-encre"}`}
            >
              À moi <span className="tabular-nums opacity-80">{d.mine}</span>
            </button>
            <button
              type="button"
              aria-pressed={!mine}
              onClick={() => setMine(false)}
              className={`${SEGMENT} ${FOCUS} ${!mine ? "bg-prune text-white" : "text-encre"}`}
            >
              Toute l'équipe{" "}
              <span className="tabular-nums opacity-80">{d.all}</span>
            </button>
          </div>
        )}
      </header>
      {refused ? (
        <div role="alert" className="rounded-[22px] bg-white p-6">
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">
            Les relances sont réservées aux personnes qui ont la lentille
            Contacts dans ce hub.
          </p>
        </div>
      ) : echecInitial(list) ? (
        <Echec quoi="les relances" requete={list} />
      ) : !d ? (
        <Skeleton lignes={5} label="Chargement des relances" />
      ) : (
        <div className="grid gap-6 xl:grid-cols-[minmax(0,1fr)_20rem]">
          <div className="flex min-w-0 flex-col gap-3">
            {d.rows.length === 0 ? (
              <div className="rounded-[22px] border border-dashed border-encre/20 px-6 py-10 text-center">
                <p className="m-0 font-black text-encre">Rien à relancer</p>
                <p className="m-0 mt-1 text-encre-douce">
                  {mine
                    ? "Aucune de tes offres n'attend de nouvelles."
                    : "Toutes les offres envoyées ont eu des nouvelles ces 14 derniers jours."}
                </p>
              </div>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-3 p-0">
                {d.rows.map((r) => (
                  <Card
                    key={r.id}
                    r={r}
                    me={me.data?.id}
                    days={d.postpone_days}
                  />
                ))}
              </ul>
            )}
            <p className="m-0 text-sm text-encre-douce">
              Reportée, une demande revient ici à la date choisie. Notée, son
              délai repart de zéro.
            </p>
          </div>
          <aside className="flex flex-col gap-3">
            <h2 className={SECTION}>Ce que reçoit la porteuse</h2>
            <div className="rounded-[20px] bg-encre p-3.5 text-texte-sur-encre">
              <p className="m-0 flex items-center gap-2 px-1 pb-3 text-sm font-bold">
                <Icon name="cloche" size={14} />
                Notifications
              </p>
              <div className="flex gap-2.5 rounded-2xl bg-white p-3.5 text-encre">
                <span className="mt-0.5 inline-flex h-7 w-7 flex-none items-center justify-center rounded-full bg-tuile-rose text-alerte">
                  <Icon name="cloche" size={14} />
                </span>
                <p className="m-0 text-[15px] leading-snug">
                  <span className="font-black">À relancer :</span> le titre de
                  la demande, et un lien qui ramène ici.
                </p>
              </div>
            </div>
            <p className="m-0 text-sm leading-relaxed text-encre-douce">
              Une seule notification par offre. Si rien ne bouge, la demande
              reste ici jusqu'à ce qu'on note la relance, la reporte ou la
              classe.
            </p>
          </aside>
        </div>
      )}
    </div>
  );
}

function Card({
  r,
  me,
  days,
}: {
  r: ContactRequestRow;
  me: number | undefined;
  days: number[];
}) {
  const [noting, setNoting] = useState(false);
  const [postponing, setPostponing] = useState(false);
  const postpone = usePostpone(r.id);
  const update = useUpdateRequest(r.id);
  const toast = useToast();
  const mineToo = r.owner?.id === me;
  return (
    <li
      className={`flex flex-col gap-3 rounded-[22px] bg-white p-4 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)] sm:flex-row sm:gap-5 sm:p-5 ${mineToo ? "ring-1 ring-prune/40" : ""}`}
    >
      <p className="m-0 flex flex-none items-baseline gap-1.5 text-alerte sm:w-14 sm:flex-col sm:items-center sm:gap-0">
        <span className="text-[1.9rem] font-black leading-none tabular-nums">
          {r.days_without_news}
        </span>
        <span className="text-sm">jours</span>
      </p>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <div className="flex items-start justify-between gap-3">
          <p className="m-0 flex flex-wrap items-center gap-2 text-sm text-encre-douce">
            <PoleOf pole={r.pole} />
            {r.offer_sent_at && `Offre envoyée le ${shortDay(r.offer_sent_at)}`}
          </p>
          {r.owner && (
            <span className="inline-flex flex-none items-center gap-2 text-[15px] font-bold text-encre">
              <Avatar name={r.owner.name} size={26} outline={false} />
              {mineToo ? "Toi" : r.owner.short_name}
            </span>
          )}
        </div>
        <Link
          to={`/contacts/requests?request=${r.id}`}
          className={`self-start rounded text-[17px] font-black leading-snug text-encre no-underline hover:underline ${FOCUS}`}
        >
          {r.title}
        </Link>
        <p className="m-0 text-[15px] text-encre-douce">
          {r.organisation?.name ?? r.contact.name}
          {r.amount_cents !== null && ` · ${amount(r.amount_cents)} HTVA`}
        </p>
        {noting ? (
          <div className="mt-2">
            <NoteFollowUp r={r} onDone={() => setNoting(false)} />
          </div>
        ) : postponing ? (
          <div className="mt-2 flex flex-wrap items-end gap-2">
            <div className="w-48">
              <ListeCherchable
                etiquette="Reporter de"
                etiquetteVisible="text-libelle font-black text-encre"
                compact
                options={[
                  { valeur: "", libelle: "Choisir…" },
                  ...days.map((n) => ({
                    valeur: String(n),
                    libelle: `${n} jours`,
                  })),
                ]}
                valeur=""
                onChoisir={(v) =>
                  v &&
                  postpone.mutate(Number(v), {
                    onSuccess: () => toast(`Reportée de ${v} jours`),
                  })
                }
              />
            </div>
            <Button onClick={() => setPostponing(false)}>Annuler</Button>
          </div>
        ) : (
          <span className="mt-2 flex flex-wrap gap-2">
            <Button
              onClick={() => setNoting(true)}
              icone={<Icon name="telephone" size={14} />}
            >
              Noter la relance
            </Button>
            <Button onClick={() => setPostponing(true)}>Reporter</Button>
            <Button
              onClick={() =>
                update.mutate(
                  { status: "dropped" },
                  { onSuccess: () => toast("Demande classée sans suite") },
                )
              }
              aria-disabled={update.isPending || undefined}
            >
              Sans suite
            </Button>
          </span>
        )}
      </div>
    </li>
  );
}
