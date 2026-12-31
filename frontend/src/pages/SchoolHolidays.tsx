import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../api/client";
import { useSchoolHolidays, useSetPeriod, useRemovePeriod, type Period } from "../api/schoolHolidays";
import { useMe } from "../api/me";
import { Breadcrumb } from "../ui/Navigation";

// Les congés scolaires du hub, d'après l'écran v1 des Paramètres du hub
// `/hub_settings/school_holidays` (l'ancienne adresse d'Academy,
// `/academio/holidays`, y mène) : on pose une PÉRIODE (du, au, libellé), on
// retire une période entière après confirmation, on voit les périodes à venir
// et, repliées, les passées. Réservé aux admins du hub.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const buttonClass = `inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton no-underline aria-disabled:opacity-60 ${focus}`;
const cardClass = "rounded-[22px] bg-white shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const labelClass = "text-sm font-bold text-encre";
const subtleLinkClass = `inline-flex min-h-11 items-center text-[15px] text-encre-douce underline ${focus}`;

function day(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}
const shortDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" }).format(day(iso));
const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(day(iso));

// « 21 déc. – 3 janv. 2027 », ou « 15 févr. 2027 » pour un seul jour, comme la v1.
export const range = (p: Period) => (p.from === p.until ? longDay(p.from) : `${shortDay(p.from)} – ${longDay(p.until)}`);
const periodName = (p: Period) => p.label ?? (p.from === p.until ? longDay(p.from) : shortDay(p.from));

const plural = (n: number, a: string, several: string) => (n === 1 ? a : several.replace("%n", String(n)));

export function SchoolHolidays() {
  const me = useMe();
  const admin = me.data ? me.data.hubs.find((h) => h.id === me.data.current_hub?.id)?.role === "admin" : null;
  const holidays = useSchoolHolidays(admin === true);
  const title = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const [target, setTarget] = useState<string | null>(null);
  const refuse = admin === false || (holidays.error instanceof ApiError && holidays.error.status === 403);
  const c = holidays.data;

  // Après une suppression (la liste est déjà relue), la ligne n'est plus là : le
  // focus va au titre de sa liste.
  useEffect(() => {
    if (!target) return;
    // La liste des passées peut disparaître avec sa dernière période : le titre « À venir », sinon celui de la page.
    const el = document.getElementById(target) ?? document.getElementById("conges-a-venir") ?? title.current;
    if (!el) return;
    const active = document.activeElement;
    if (!active || active === document.body || !active.isConnected) el.focus();
    setTarget(null);
  }, [c, target]);

  return (
    <div className="flex max-w-4xl flex-col gap-6">
      <Breadcrumb items={[{ label: "Réglages du hub", to: "/hub/settings" }, { label: "Congés scolaires" }]} />
      <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
        Congés scolaires
      </h1>
      <p className="m-0 text-encre-douce">Les vacances et congés scolaires du hub. Ils s'affichent sur le calendrier et sur la frise de l'Academy.</p>
      <p role="status" className="m-0 font-bold text-encre empty:sr-only">
        {announcement}
      </p>
      {refuse ? (
        <div role="alert" className={`${cardClass} p-6`}>
          <h2 className="m-0 text-xl font-black text-encre">Accès réservé</h2>
          <p className="mb-0 mt-2 text-encre-douce">Les congés scolaires se règlent par les admins du hub.</p>
        </div>
      ) : holidays.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des congés scolaires…
        </p>
      ) : holidays.isError && !c ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les congés scolaires.</p>
          <button type="button" onClick={() => void holidays.refetch().then(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : c ? (
        <>
          <Add announce={setAnnouncement} />
          {c.upcoming.length === 0 && c.past.length === 0 ? (
            <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">
              Aucun congé scolaire pour l'instant. Ajoute les vacances de l'année pour les voir sur le calendrier.
            </p>
          ) : (
            <section aria-labelledby="conges-a-venir" className="flex flex-col gap-3">
              <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
                <h2 id="conges-a-venir" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                  À venir
                </h2>
                {c.digest && <p className="m-0 text-sm text-texte-discret">{c.digest}</p>}
              </div>
              {c.upcoming.length > 0 ? (
                <List periods={c.upcoming} past={false} removed={(text) => {
                    setAnnouncement(text);
                    setTarget("conges-a-venir");
                  }} />
              ) : (
                <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucune période à venir.</p>
              )}
              {c.past.length > 0 && (
                <details className="group mt-4">
                  <summary
                    id="conges-passees"
                    className={`inline-flex min-h-11 cursor-pointer list-none items-center gap-1.5 font-bold text-encre-douce ${focus} [&::-webkit-details-marker]:hidden`}
                  >
                    <span aria-hidden="true" className="transition group-open:rotate-90">
                      ›
                    </span>
                    {c.past.length === 1 ? "Voir la période passée" : `Voir les ${c.past.length} périodes passées`}
                  </summary>
                  <div className="mt-3">
                    <List periods={c.past} past removed={(text) => {
                        setAnnouncement(text);
                        setTarget("conges-passees");
                      }} />
                  </div>
                </details>
              )}
            </section>
          )}
        </>
      ) : null}
    </div>
  );
}

function Add({ announce }: { announce: (s: string) => void }) {
  const set = useSetPeriod();
  const [v, setV] = useState({ from: "", until: "", label: "" });
  const [error, setError] = useState<{ field: "from" | "until" | null; message: string } | null>(null);
  const from = useRef<HTMLInputElement>(null);
  const to = useRef<HTMLInputElement>(null);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (set.isPending) return;
    if (!v.from) {
      setError({ field: "from", message: "Du : à remplir." });
      from.current?.focus();
      return;
    }
    if (v.until && v.until < v.from) {
      setError({ field: "until", message: "La date de fin doit suivre la date de début." });
      to.current?.focus();
      return;
    }
    // Arrondi : à travers un changement d'heure, l'écart entre deux minuits
    // locaux n'est pas un nombre entier de jours.
    if (v.until && Math.round((day(v.until).getTime() - day(v.from).getTime()) / 86_400_000) + 1 > 366) {
      setError({ field: "until", message: "Une période ne dépasse pas 366 jours." });
      to.current?.focus();
      return;
    }
    setError(null);
    set.mutate(
      { starts_on: v.from, ends_on: v.until, label: v.label.trim() },
      {
        onSuccess: (r) => {
          const n = r.created_count;
          announce(n === 0 ? "Ces jours étaient déjà posés." : `Période posée : ${plural(n, "1 jour ajouté", "%n jours ajoutés")}.`);
          setV({ from: "", until: "", label: "" });
        },
        onError: (x) =>
          setError({
            field: null,
            message:
              x instanceof ApiError && x.code === "invalid_range"
                ? "Pas ajoutée : la date de fin doit suivre la date de début, et une période ne dépasse pas 366 jours."
                : "Pas ajoutée : la période n'a pas pu être posée. Réessaie.",
          }),
      },
    );
  };

  const invalid = (k: "from" | "until") => error?.field === k;
  // Corriger le champ en erreur efface son erreur.
  const change = (k: "from" | "until", value: string) => {
    setV({ ...v, [k]: value });
    if (error?.field === k) setError(null);
  };
  return (
    <section aria-labelledby="conges-ajouter" className={`${cardClass} p-4 sm:p-5`}>
      <h2 id="conges-ajouter" className="m-0 mb-3 text-lg font-bold text-encre">
        Ajouter une période
      </h2>
      <form onSubmit={send} noValidate aria-labelledby="conges-ajouter" className="flex flex-col gap-4">
        <div className="grid grid-cols-1 gap-4 min-[420px]:grid-cols-2 sm:grid-cols-[11rem_11rem_minmax(0,1fr)]">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="conges-du" className={labelClass}>
              Du
            </label>
            <input
              ref={from}
              id="conges-du"
              type="date"
              required
              aria-required="true"
              aria-invalid={invalid("from") || undefined}
              aria-describedby={invalid("from") ? "conges-du-erreur" : undefined}
              value={v.from}
              onChange={(e) => change("from", e.target.value)}
              className={fieldClass}
            />
            {invalid("from") && (
              <p id="conges-du-erreur" className="m-0 text-sm font-bold text-alerte">
                {error?.message}
              </p>
            )}
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor="conges-au" className={labelClass}>
              Au
            </label>
            <input
              ref={to}
              id="conges-au"
              type="date"
              aria-invalid={invalid("until") || undefined}
              aria-describedby={invalid("until") ? "conges-au-erreur conges-au-aide" : "conges-au-aide"}
              value={v.until}
              onChange={(e) => change("until", e.target.value)}
              className={fieldClass}
            />
            <p id="conges-au-aide" className="m-0 text-sm text-texte-discret">
              Vide = un seul jour
            </p>
            {invalid("until") && (
              <p id="conges-au-erreur" className="m-0 text-sm font-bold text-alerte">
                {error?.message}
              </p>
            )}
          </div>
          <div className="flex min-w-0 flex-col gap-1 min-[420px]:col-span-2 sm:col-span-1">
            <label htmlFor="conges-libelle" className={labelClass}>
              Libellé
            </label>
            <input
              id="conges-libelle"
              placeholder="Vacances de Toussaint"
              value={v.label}
              onChange={(e) => setV({ ...v, label: e.target.value })}
              className={fieldClass}
            />
          </div>
        </div>
        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={set.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {set.isPending ? "Ajout…" : "Ajouter la période"}
          </button>
          {error && error.field === null && (
            <p role="alert" className="m-0 basis-full font-bold text-encre">
              {error.message}
            </p>
          )}
        </div>
      </form>
    </section>
  );
}

function List({ periods: periods, past: past, removed }: { periods: Period[]; past: boolean; removed: (announcement: string) => void }) {
  return (
    <ul className={`${cardClass} m-0 list-none divide-y divide-encre/10 p-0`}>
      {periods.map((p) => (
        <Row key={p.id} p={p} past={past} removed={removed} />
      ))}
    </ul>
  );
}

function Row({ p, past, removed }: { p: Period; past: boolean; removed: (announcement: string) => void }) {
  const remove = useRemovePeriod();
  const [confirm, setConfirm] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const name = periodName(p);

  const launch = () => {
    if (remove.isPending) return;
    setError(null);
    remove.mutate(p.id, {
      onSuccess: (r) => removed(`Période supprimée : ${plural(r.deleted_count, "1 jour retiré", "%n jours retirés")}.`),
      onError: () => setError("Pas supprimée : la période n'a pas pu être retirée. Réessaie."),
    });
  };

  return (
    <li className="flex flex-col gap-3 px-4 py-3">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="flex min-w-0 flex-1 basis-48 flex-col">
          <span className={`break-words font-bold ${past ? "text-texte-discret" : "text-encre"}`}>{range(p)}</span>
          {p.label && <span className="break-words text-sm text-texte-discret">{p.label}</span>}
        </span>
        <span className="flex-none text-sm tabular-nums text-texte-discret">{p.days_label}</span>
        {!confirm && (
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              setConfirm(true);
              setError(null);
              window.requestAnimationFrame(() => question.current?.focus());
            }}
            aria-label={`Supprimer ${name}`}
            className={`${buttonClass} flex-none px-3 text-encre-douce hover:bg-survol-liste`}
          >
            Supprimer
          </button>
        )}
      </div>
      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            Supprimer « {name} » ? {plural(p.days, "1 jour sera retiré", "%n jours seront retirés")} du calendrier.
          </p>
          <button type="button" onClick={launch} aria-disabled={remove.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {remove.isPending ? "Suppression…" : "Supprimer"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              setError(null);
              window.requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
          {error && (
            <p role="alert" className="m-0 basis-full font-bold text-encre">
              {error}
            </p>
          )}
        </div>
      )}
    </li>
  );
}
