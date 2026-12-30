import { useEffect, useId, useRef, useState, type ChangeEvent, type FormEvent, type ReactNode } from "react";
import { useLocation } from "react-router";
import {
  useAccount,
  useClearAway,
  useRemoveAvatar,
  useSaveAway,
  useSaveLanguage,
  useSaveNotifications,
  useSaveProfile,
  useSaveTimeFormat,
  useSilence,
  useUploadAvatar,
  type Account,
  type AccountChoices,
  type TimesheetRatio,
} from "../../api/account";
import { initial } from "../../ui/Avatar";
import { SearchableList } from "../../ui/SearchableList";
import { buttonClass, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, reason, useFocusAfter } from "../hub/SettingsLayout";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";
import { AppLink } from "../academy/AcademyLayout";
import { sendFile } from "../../api/directUpload";
import { Breadcrumb } from "../../ui/Navigation";
import { BlockEmails } from "./AccountSecurity";
import { PushDevice } from "./PushDevice";
import { RatioHours } from "../../ui/HoursRatio";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// « Compte et réglages » (v2), d'après les écrans v1 `/account/…` : le profil,
// les préférences (langue, format de l'heure, absence) et les notifications,
// toujours sur le compte de la personne connectée. Les portes d'accès (mot de
// passe, adresses, dépôt d'un avatar, jetons API) sont dans AccountSecurity.tsx :
// à l'écran seulement, jamais sous impersonation.

export type Section = "profile" | "password" | "preferences" | "notifications" | "api_tokens";

const SECTIONS: { cle: Section; libelle: string; url: string }[] = [
  { cle: "profile", libelle: "Profil", url: "/app/account" },
  { cle: "password", libelle: "Mot de passe", url: "/app/account/password" },
  { cle: "preferences", libelle: "Préférences", url: "/app/account/preferences" },
  { cle: "notifications", libelle: "Notifications", url: "/app/account/notifications" },
  { cle: "api_tokens", libelle: "Jetons API", url: "/app/account/api_tokens" },
];

const SHORTCUTS: [string, string][] = [
  ["Mon activité", "/app/my/activity"],
];

export const sectionTitle = "m-0 text-xl font-black text-encre";
export const help = "m-0 text-sm text-texte-discret";
export const checkbox = "h-5 w-5 flex-none accent-prune";
export const choiceRow = `flex min-h-11 items-center gap-3 rounded-xl px-1 text-[15px] text-encre ${focus}`;

let previousSection: string | null = null;

export function AccountFrame({ section, children }: { section: Section; children: (a: Account, c: AccountChoices) => ReactNode }) {
  const query = useAccount();
  const h1 = useRef<HTMLHeadingElement>(null);
  const { pathname } = useLocation();
  // D'une section à l'autre, le focus va au titre, qui nomme la section ouverte ;
  // au premier chargement, rien ne bouge.
  useEffect(() => {
    const sectionCome = previousSection !== null && previousSection !== pathname;
    previousSection = pathname;
    if (sectionCome) h1.current?.focus();
  }, [pathname]);
  const label = SECTIONS.find((s) => s.cle === section)?.libelle ?? "";
  // Une arrivée directe (adresse tapée, lien d'ailleurs) ne laisse pas le focus
  // sur BODY : le titre le prend dès que le compte est là.
  useFocusToArrival(query.data ? "compte" : null, h1);

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <div className="flex min-w-0 flex-col gap-1">
        <Breadcrumb
          items={[
            { libelle: "Compte et réglages", to: section === "profile" ? undefined : "/account" },
            { libelle: label },
          ]}
        />
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
          Compte et réglages<span className="sr-only"> : {label}</span>
        </h1>
        <p className="m-0 text-encre-douce">Gère ton profil, ton mot de passe, ta langue et tes préférences.</p>
      </div>
      <nav aria-label="Sections du compte">
        <ul className="m-0 flex list-none flex-wrap gap-1 p-0">
          {SECTIONS.map((s) => (
            <li key={s.cle}>
              <AppLink
                url={s.url}
                aria-current={s.cle === section ? "page" : undefined}
                data-testid={`compte-onglet-${s.cle}`}
                className={`${buttonClass} ${s.cle === section ? "bg-encre text-white" : "bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste"}`}
              >
                {s.libelle}
              </AppLink>
            </li>
          ))}
        </ul>
      </nav>
      {/* The v1 "Mon compte" menu also leads to my activity: the page the
          avatar opens carries that shortcut too. Bookmarks stay in My Bar. */}
      <nav aria-label="Mes raccourcis" data-testid="compte-raccourcis">
        <ul className="m-0 flex list-none flex-wrap gap-x-4 p-0">
          {SHORTCUTS.map(([label, url]) => (
            <li key={url}>
              <AppLink url={url} className={subtleLinkClass}>
                {label}
              </AppLink>
            </li>
          ))}
        </ul>
      </nav>
      <section aria-labelledby="compte-section" className="flex min-w-0 flex-col gap-6">
        <h2 id="compte-section" className="sr-only">
          {label}
        </h2>
        {query.isPending ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement…
          </p>
        ) : query.data ? (
          children(query.data.account, query.data.choices)
        ) : (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger ton compte.</p>
            <button type="button" onClick={() => void query.refetch().then(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        )}
      </section>
    </div>
  );
}

export function Block({ titre: title, intro, testId, children, id }: { titre: string; intro?: ReactNode; testId?: string; id?: string; children: ReactNode }) {
  const titleId = useId();
  return (
    <section id={id} aria-labelledby={titleId} className={`${cardClass} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid={testId}>
      <div className="flex flex-col gap-1">
        <h3 id={titleId} tabIndex={id ? -1 : undefined} className={`${sectionTitle} focus:outline-none`}>
          {title}
        </h3>
        {intro && <p className={help}>{intro}</p>}
      </div>
      {children}
    </section>
  );
}

export function Save({ pending, children = "Enregistrer", testId }: { pending: boolean; children?: ReactNode; testId?: string }) {
  return (
    <button type="submit" aria-disabled={pending} className={`${buttonClass} self-start bg-encre text-white aria-disabled:opacity-60`} data-testid={testId}>
      {pending ? "Enregistrement…" : children}
    </button>
  );
}

// ── Profil ─────────────────────────────────────────────────────────────────

export function Profile() {
  return <AccountFrame section="profile">{(a, c) => <ContentProfile a={a} c={c} />}</AccountFrame>;
}

function ContentProfile({ a, c }: { a: Account; c: AccountChoices }) {
  const ratio = useAccount().data?.timesheet_ratio;
  return (
    <>
      <AvatarBlock a={a} />
      {ratio && <ProfileRatio r={ratio} />}
      <FormProfile a={a} c={c} />
      <BlockEmails a={a} />
    </>
  );
}

// ── Facturé vs bénévole (#747) ─────────────────────────────────────────────
// Le bloc du profil v1 (shared/_timesheet_ratio), sur l'année en cours : le même
// bloc que « Mes heures » (`ui/RatioHeures`), qui mène à toutes les plages.

function ProfileRatio({ r }: { r: TimesheetRatio }) {
  return (
    <RatioHours
      r={r}
      niveau={3}
      titre="Facturé vs bénévole"
      intro={`Tes heures depuis le 1er janvier ${r.from.slice(0, 4)}.`}
      testId="compte-ratio"
      footer={
        <AppLink url="/app/my/timesheets" className={`${subtleLinkClass} self-start`}>
          Voir mes heures sur une autre période
        </AppLink>
      }
    />
  );
}

const TYPES_AVATAR = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const AVATAR_MAX = 5 * 1024 * 1024;

function AvatarBlock({ a }: { a: Account }) {
  const remove = useRemoveAvatar();
  const drop = useUploadAvatar();
  const [sending, setSending] = useState(false);
  const [message, announce, alertRef] = useAnnouncement();
  const focusAfter = useFocusAfter();
  const fileId = useId();
  const busy = sending || drop.isPending || remove.isPending;
  const removeAvatar = () => {
    if (busy) return;
    remove.mutate(undefined, {
      onSuccess: () => {
        announce("Avatar retiré : tes initiales s'affichent à sa place.");
        // Le bouton disparaît avec l'avatar : le focus passe au choix d'une image.
        focusAfter(fileId);
      },
      onError: (x) => announce(reason(x, "L'avatar n'a pas pu être retiré. Réessaie dans un instant."), true),
    });
  };
  // Le fichier choisi part tout de suite (envoi direct, puis son `signed_id`), comme le formulaire v1.
  const choose = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file || busy) return;
    if (!TYPES_AVATAR.includes(file.type)) return announce("Choisis une image PNG, JPEG, WebP ou GIF.", true);
    if (file.size > AVATAR_MAX) return announce("Cette image dépasse 5 Mo. Choisis-en une plus légère.", true);
    setSending(true);
    announce("Envoi de l'avatar…");
    try {
      const sign = await sendFile(file, { hubId: null });
      await drop.mutateAsync(sign);
      announce("Avatar mis à jour.");
    } catch (x) {
      announce(reason(x, "L'avatar n'a pas pu être envoyé. Réessaie dans un instant."), true);
    } finally {
      setSending(false);
    }
  };

  return (
    <Block titre="Avatar" intro="PNG, JPEG, WebP ou GIF, 5 Mo maximum. Sans avatar, tes initiales s'affichent." testId="compte-avatar">
      <div className="flex min-w-0 flex-wrap items-center gap-4">
        {a.avatar_url ? (
          <img src={a.avatar_url} alt="Ton avatar" className="h-16 w-16 flex-none rounded-full object-cover" data-testid="compte-avatar-image" />
        ) : (
          <span
            role="img"
            aria-label={`Tes initiales : ${initial(a.name)}`}
            className="inline-flex h-16 w-16 flex-none items-center justify-center rounded-full bg-encre text-xl font-bold text-white"
          >
            {initial(a.name)}
          </span>
        )}
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          {/* Le vrai champ fichier, visuellement caché, garde le focus et le clavier ; son libellé fait le bouton. */}
          <input
            id={fileId}
            type="file"
            accept={TYPES_AVATAR.join(",")}
            onChange={(e) => void choose(e)}
            aria-disabled={busy}
            className="peer sr-only"
            data-testid="compte-avatar-fichier"
          />
          <label
            htmlFor={fileId}
            className={`${buttonClass} cursor-pointer bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste peer-focus-visible:outline-2 peer-focus-visible:outline-prune`}
          >
            {sending || drop.isPending ? "Envoi…" : "Mettre à jour l'avatar"}
          </label>
          {a.avatar && (
            <button
              type="button"
              onClick={removeAvatar}
              aria-disabled={busy}
              className={`${buttonClass} text-alerte ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60`}
              data-testid="compte-avatar-retirer"
            >
              Retirer l'avatar
            </button>
          )}
        </div>
      </div>
      <Announcement message={message} alertRef={alertRef} />
    </Block>
  );
}

function FormProfile({ a, c }: { a: Account; c: AccountChoices }) {
  const [v, setV] = useState({
    first_name: a.first_name ?? "",
    last_name: a.last_name ?? "",
    timezone: a.timezone ?? "",
    day: a.birthday ? String(a.birthday.day) : "",
    month: a.birthday ? String(a.birthday.month) : "",
  });
  const save = useSaveProfile();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    save.mutate(
      {
        first_name: v.first_name,
        last_name: v.last_name,
        timezone: v.timezone || null,
        birthday_day: v.day ? Number(v.day) : null,
        birthday_month: v.month ? Number(v.month) : null,
      },
      {
        onSuccess: () => announce("Profil enregistré."),
        onError: (x) => announce(reason(x, "Le profil n'a pas pu être enregistré. Réessaie dans un instant."), true),
      },
    );
  };
  const timezones = [{ valeur: "", libelle: "Choisis un fuseau" }, ...c.timezones.map((z) => ({ valeur: z.key, libelle: z.label }))];

  return (
    <Block titre="Profil" testId="compte-profil">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-5" noValidate>
        <div className="grid min-w-0 gap-5 sm:grid-cols-2">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={`${id}-prenom`} className={labelClass}>
              Prénom
            </label>
            <input
              id={`${id}-prenom`}
              autoComplete="given-name"
              value={v.first_name}
              onChange={(e) => setV({ ...v, first_name: e.target.value })}
              className={fieldClass}
              data-testid="compte-prenom"
            />
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={`${id}-nom`} className={labelClass}>
              Nom
            </label>
            <input
              id={`${id}-nom`}
              autoComplete="family-name"
              value={v.last_name}
              onChange={(e) => setV({ ...v, last_name: e.target.value })}
              className={fieldClass}
              data-testid="compte-nom"
            />
          </div>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          {/* La liste porte son propre libellé (invisible) : celui-ci se lit à l'œil. */}
          <span aria-hidden="true" className={labelClass}>
            Fuseau horaire
          </span>
          <SearchableList
            etiquette="Fuseau horaire"
            options={timezones}
            valeur={v.timezone}
            onChoose={(timezone) => setV({ ...v, timezone })}
            describedBy={`${id}-fuseau-aide`}
            testId="compte-fuseau"
          />
          <p id={`${id}-fuseau-aide`} className={help}>
            Utilisé pour afficher les dates et les heures à ton heure locale.
          </p>
        </div>
        <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={`${id}-anniv-aide`}>
          <legend className={`${labelClass} mb-1 p-0`}>Date d'anniversaire</legend>
          <div className="flex flex-wrap gap-3">
            <select aria-label="Jour" value={v.day} onChange={(e) => setV({ ...v, day: e.target.value })} className={`${fieldClass} w-28`} data-testid="compte-anniv-jour">
              <option value="">Jour</option>
              {Array.from({ length: 31 }, (_, i) => i + 1).map((d) => (
                <option key={d} value={d}>
                  {d}
                </option>
              ))}
            </select>
            <select aria-label="Mois" value={v.month} onChange={(e) => setV({ ...v, month: e.target.value })} className={`${fieldClass} w-44`} data-testid="compte-anniv-mois">
              <option value="">Mois</option>
              {c.months.map((m) => (
                <option key={m.key} value={m.key}>
                  {m.label}
                </option>
              ))}
            </select>
          </div>
          <p id={`${id}-anniv-aide`} className={help}>
            Facultatif. Le jour et le mois seulement, sans l'année : ton anniversaire s'affiche sur le calendrier du hub.
          </p>
        </fieldset>
        <Announcement message={message} alertRef={alertRef} />
        <Save pending={save.isPending} testId="compte-profil-enregistrer" />
      </form>
    </Block>
  );
}

function FormLanguage({ a, c }: { a: Account; c: AccountChoices }) {
  const [locale, setLocale] = useState(a.locale);
  const save = useSaveLanguage();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    save.mutate(locale, {
      onSuccess: () => announce(`Langue enregistrée : ${c.locales.find((l) => l.key === locale)?.label ?? locale}.`),
      onError: (x) => announce(reason(x, "La langue n'a pas pu être enregistrée. Réessaie dans un instant."), true),
    });
  };
  return (
    <Block titre="Langue" testId="compte-langue">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${id}-locale`} className={labelClass}>
            Langue de l'interface
          </label>
          <select
            id={`${id}-locale`}
            value={locale}
            onChange={(e) => setLocale(e.target.value)}
            aria-describedby={`${id}-aide`}
            className={`${fieldClass} sm:max-w-xs`}
            data-testid="compte-locale"
          >
            {c.locales.map((l) => (
              <option key={l.key} value={l.key} lang={l.key}>
                {l.label}
              </option>
            ))}
          </select>
          <p id={`${id}-aide`} className={help}>
            La langue des e-mails que tu reçois et des pages qu'ils ouvrent.
          </p>
        </div>
        <Announcement message={message} alertRef={alertRef} />
        <Save pending={save.isPending} testId="compte-langue-enregistrer" />
      </form>
    </Block>
  );
}

// ── Préférences ────────────────────────────────────────────────────────────

export function Preferences() {
  return (
    <AccountFrame section="preferences">
      {(a, c) => (
        <>
          <FormLanguage a={a} c={c} />
          <FormatHour a={a} c={c} />
          <Absence a={a} />
        </>
      )}
    </AccountFrame>
  );
}

function FormatHour({ a, c }: { a: Account; c: AccountChoices }) {
  const [format, setFormat] = useState(a.time_format);
  const save = useSaveTimeFormat();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const chosen = c.time_formats.find((f) => f.key === format);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    save.mutate(format, {
      onSuccess: () => announce(`Format de l'heure enregistré : ${chosen?.label ?? format}.`),
      onError: (x) => announce(reason(x, "Le format n'a pas pu être enregistré. Réessaie dans un instant."), true),
    });
  };
  return (
    <Block titre="Format de l'heure" intro="Comment les heures s'affichent dans toute l'application." testId="compte-format-heure">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4">
        <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
          <legend className="sr-only">Format de l'heure</legend>
          {c.time_formats.map((f) => (
            <label key={f.key} className={choiceRow}>
              <input
                type="radio"
                name={`${id}-format`}
                value={f.key}
                checked={format === f.key}
                onChange={() => setFormat(f.key)}
                className={checkbox}
                data-testid={`compte-format-${f.key}`}
              />
              {f.label}
            </label>
          ))}
        </fieldset>
        <p className="m-0 rounded-xl bg-encre/5 px-4 py-3 text-[15px] text-encre-douce" data-testid="compte-format-apercu">
          Aperçu : <span className="font-bold tabular-nums text-encre">{chosen?.preview}</span>
        </p>
        <Announcement message={message} alertRef={alertRef} />
        <Save pending={save.isPending} testId="compte-format-enregistrer" />
      </form>
    </Block>
  );
}

// Une erreur de saisie posée sur UN champ : il la porte (aria-invalid, son
// message en aria-describedby, juste dessous) et prend le focus, dans un effet
// keyé par un compteur pour qu'une même erreur répétée se redise. Toucher au
// champ l'efface.
export function useFieldError() {
  const [error, setError] = useState<{ champ: string; texte: string; n: number } | null>(null);
  const tour = error?.n;
  useEffect(() => {
    if (tour !== undefined && error) document.getElementById(error.champ)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  const set = (field: string, text: string) => setError((e) => ({ champ: field, texte: text, n: (e?.n ?? 0) + 1 }));
  const clear = (field: string) => setError((e) => (e?.champ === field ? null : e));
  const mark = (field: string) =>
    error?.champ === field ? { "aria-invalid": true as const, "aria-describedby": `${field}-erreur` } : { "aria-invalid": undefined, "aria-describedby": undefined };
  const message = (field: string) =>
    error?.champ === field ? (
      // role=alert et une clé par erreur : redite même quand le focus est déjà dans le champ (Entrée dans Du ou À).
      <p key={error.n} id={`${field}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte" data-testid="compte-erreur-champ">
        {error.texte}
      </p>
    ) : null;
  return { set, clear, mark, message };
}

// Une date ou une heure à moitié tapée : le navigateur la garde pour lui (valeur vide, `badInput`).
const unreadable = (id: string) => (document.getElementById(id) as HTMLInputElement | null)?.validity.badInput === true;

function Absence({ a }: { a: Account }) {
  const [v, setV] = useState({ from: a.away.from ?? "", until: a.away.until ?? "", message: a.away.message ?? "" });
  const save = useSaveAway();
  const clear = useClearAway();
  const [message, announce, alertRef] = useAnnouncement();
  const focusAfter = useFocusAfter();
  const id = useId();
  const error = useFieldError();
  // Arrivée par « Signaler une absence » (la fiche d'une personne) : l'adresse
  // porte #absence ; le bloc vient au-dessous du format de l'heure, on l'amène
  // et son titre prend le focus.
  const { hash } = useLocation();
  useEffect(() => {
    if (hash !== "#absence") return;
    const title = document.querySelector<HTMLElement>("#absence h3");
    title?.scrollIntoView?.({ block: "start" });
    title?.focus({ preventScroll: true });
  }, [hash]);
  const du = `${id}-du`;
  const to = `${id}-au`;
  // Ce que le serveur refuserait, dit sur le bon champ avant l'envoi ; son alerte reste le repli.
  const check = () => {
    if (unreadable(du)) return error.set(du, "Cette date est incomplète : choisis le premier jour d'absence."), false;
    if (unreadable(to)) return error.set(to, "Cette date est incomplète : choisis le dernier jour d'absence."), false;
    if (!v.from && v.until) return error.set(du, "Choisis aussi le premier jour d'absence."), false;
    if (v.from && !v.until) return error.set(to, "Choisis aussi le dernier jour d'absence."), false;
    if (v.from && v.until && v.until < v.from) return error.set(to, "Le dernier jour ne peut pas précéder le premier."), false;
    if (!v.from && !v.until) return error.set(du, "Choisis le premier et le dernier jour d'absence."), false;
    return true;
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || !check()) return;
    save.mutate(
      { away_from: v.from, away_until: v.until, away_message: v.message },
      {
        onSuccess: (r) => announce(r.account.away.text ? `Absence enregistrée. ${r.account.away.text}` : "Absence enregistrée."),
        onError: (x) => announce(reason(x, "L'absence n'a pas pu être enregistrée. Réessaie dans un instant."), true),
      },
    );
  };
  const back = () => {
    if (clear.isPending) return;
    clear.mutate(undefined, {
      onSuccess: () => {
        setV({ from: "", until: "", message: "" });
        announce("Bon retour ! Ton absence est effacée.");
        // Le bouton disparaît : le focus revient au premier champ.
        error.clear(du);
        error.clear(to);
        focusAfter(du);
      },
      onError: (x) => announce(reason(x, "L'absence n'a pas pu être effacée. Réessaie dans un instant."), true),
    });
  };
  return (
    <Block
      id="absence"
      titre="Absence"
      intro="Dis à l'équipe que tu ne seras pas là. Ton avatar portera la mention, et qui t'assigne une tâche pendant cette période en sera prévenu : rien n'est bloqué, et tes notifications ne changent pas."
      testId="compte-absence"
    >
      {a.away.text && (
        <p className="m-0 rounded-xl bg-tuile-ble px-4 py-3 text-[15px] font-bold text-encre" data-testid="compte-absence-actuelle">
          {a.away.text}
        </p>
      )}
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4" noValidate>
        <div className="flex flex-wrap items-start gap-4">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={du} className={labelClass}>
              Du
            </label>
            <input
              id={du}
              type="date"
              value={v.from}
              onChange={(e) => (setV({ ...v, from: e.target.value }), error.clear(du))}
              {...error.mark(du)}
              className={`${fieldClass} w-auto`}
              data-testid="compte-absence-du"
            />
            {error.message(du)}
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={to} className={labelClass}>
              Au
            </label>
            <input
              id={to}
              type="date"
              value={v.until}
              onChange={(e) => (setV({ ...v, until: e.target.value }), error.clear(to))}
              {...error.mark(to)}
              className={`${fieldClass} w-auto`}
              data-testid="compte-absence-au"
            />
            {error.message(to)}
          </div>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${id}-message`} className={labelClass}>
            Message (facultatif)
          </label>
          <input
            id={`${id}-message`}
            value={v.message}
            onChange={(e) => setV({ ...v, message: e.target.value })}
            placeholder="En congé, de retour le 13. Pour les urgences : Louis."
            className={fieldClass}
            data-testid="compte-absence-message"
          />
        </div>
        <Announcement message={message} alertRef={alertRef} />
        <div className="flex flex-wrap gap-3">
          <Save pending={save.isPending} testId="compte-absence-enregistrer">
            Enregistrer l'absence
          </Save>
          {a.away.from && (
            <button
              type="button"
              onClick={back}
              aria-disabled={clear.isPending}
              className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60`}
              data-testid="compte-absence-retour"
            >
              Je suis de retour
            </button>
          )}
        </div>
      </form>
    </Block>
  );
}

// ── Notifications ──────────────────────────────────────────────────────────

export function Notifications() {
  return (
    <AccountFrame section="notifications">
      {(a, c) => (
        <>
          <p className="m-0 text-encre-douce">Choisis ce qui te notifie, par quel canal, et quand le travail peut attendre.</p>
          <Silence a={a} />
          <Block
            titre="Sur cet appareil"
            intro="Les notifications arrivent sur chaque appareil où tu les as activées, même quand My Semisto est fermé."
            testId="compte-appareil"
          >
            <PushDevice activeChannel={a.notifications.web_push_enabled} />
          </Block>
          <NotificationsForm a={a} c={c} />
        </>
      )}
    </AccountFrame>
  );
}

function Silence({ a }: { a: Account }) {
  const silence = useSilence();
  const [message, announce, alertRef] = useAnnouncement();
  const cut = a.notifications_silenced;
  const toggle = () => {
    if (silence.isPending) return;
    silence.mutate(!cut, {
      onSuccess: (r) => announce(r.silenced ? "Silence total : tes alertes sont en pause." : "Notifications réactivées."),
      onError: (x) => announce(reason(x, "Le réglage n'a pas pu être changé. Réessaie dans un instant."), true),
    });
  };
  return (
    <section
      aria-label="Silence total"
      className={`flex min-w-0 flex-col gap-3 rounded-[22px] p-5 ring-1 ring-inset sm:p-6 ${cut ? "bg-tuile-ble ring-ton-attention/20" : "bg-tuile-pousse ring-ton-succes/20"}`}
      data-testid="compte-silence"
    >
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-3">
        <p className="m-0 flex items-center gap-2.5 font-bold text-encre" data-testid="compte-silence-etat">
          <span aria-hidden="true" className={`inline-block h-2.5 w-2.5 flex-none rounded-full ${cut ? "bg-point-miel ring-[1.5px] ring-encre" : "bg-ton-succes"}`} />
          {cut ? "Les notifications sont coupées" : "Les notifications sont activées"}
        </p>
        {/* Le même bouton change de libellé : le focus reste dessus. */}
        <button
          type="button"
          onClick={toggle}
          aria-disabled={silence.isPending}
          className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-encre/15 hover:bg-survol-liste aria-disabled:opacity-60`}
          data-testid="compte-silence-bouton"
        >
          {cut ? "Réactiver les notifications" : "Silencer les notifications"}
        </button>
      </div>
      <p className={help}>
        Met les alertes en pause, quel que soit le réglage ci-dessous. Tes notifications continuent d'arriver : tu les retrouveras toutes en levant le silence.
      </p>
      <Announcement message={message} alertRef={alertRef} />
    </section>
  );
}

function Group({ titre: title, textHelp, children, testId }: { titre: string; textHelp: string; children: ReactNode; testId?: string }) {
  const helpId = useId();
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={helpId} data-testid={testId}>
      <legend className="m-0 p-0 text-lg font-black text-encre">{title}</legend>
      <p id={helpId} className={`${help} mb-1`}>
        {textHelp}
      </p>
      {children}
    </fieldset>
  );
}

function Checkbox({ checked, onChange, children, testId }: { checked: boolean; onChange: (v: boolean) => void; children: ReactNode; testId?: string }) {
  return (
    <label className={choiceRow}>
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} className={checkbox} data-testid={testId} />
      <span className="min-w-0">{children}</span>
    </label>
  );
}

export function notificationInitialState(a: Account) {
  const n = a.notifications;
  return {
    notification_scope: n.notification_scope,
    notify_kinds: n.mutable_kinds.filter((k) => !n.muted_kinds.includes(k)),
    boost_notifications: n.boost_notifications,
    event_reminders: n.event_reminders,
    deadline_reminders: n.deadline_reminders,
    web_push_enabled: n.web_push_enabled,
    daily_digest_enabled: n.daily_digest_enabled,
    quiet_hours_enabled: n.quiet_hours_enabled,
    quiet_hours_start: n.quiet_hours_start,
    quiet_hours_end: n.quiet_hours_end,
    quiet_hours_days: n.quiet_hours_days,
  };
}

function NotificationsForm({ a, c }: { a: Account; c: AccountChoices }) {
  const [v, setV] = useState(() => notificationInitialState(a));
  const save = useSaveNotifications();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const toggle = <T,>(list: T[], x: T, on: boolean) => (on ? [...list.filter((y) => y !== x), x] : list.filter((y) => y !== x));
  const error = useFieldError();
  const de = `${id}-de`;
  const a_ = `${id}-a`;
  // Les heures de travail demandent un début et une fin lisibles, dits sur le champ.
  const check = () => {
    if (!v.quiet_hours_enabled) return true;
    if (unreadable(de)) return error.set(de, "Cette heure est incomplète : écris l'heure de début, par exemple 08:30."), false;
    if (unreadable(a_)) return error.set(a_, "Cette heure est incomplète : écris l'heure de fin, par exemple 18:00."), false;
    if (!v.quiet_hours_start) return error.set(de, "Choisis l'heure où commence ta journée de travail."), false;
    if (!v.quiet_hours_end) return error.set(a_, "Choisis l'heure où finit ta journée de travail."), false;
    return true;
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || !check()) return;
    save.mutate(v, {
      onSuccess: () => announce("Préférences de notification enregistrées."),
      onError: (x) => announce(reason(x, "Les préférences n'ont pas pu être enregistrées. Réessaie dans un instant."), true),
    });
  };

  return (
    <section aria-label="Préférences de notification" className={`${cardClass} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid="compte-notifications">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-8" noValidate>
        <Group titre="Portée des notifications" textHelp="L'ampleur de ce qui te parvient, tous fils confondus." testId="compte-portee">
          {c.notification_scopes.map((s) => (
            <label key={s.key} className={choiceRow}>
              <input
                type="radio"
                name={`${id}-portee`}
                checked={v.notification_scope === s.key}
                onChange={() => setV({ ...v, notification_scope: s.key })}
                className={checkbox}
                data-testid={`compte-portee-${s.key}`}
              />
              <span className="min-w-0">{s.label}</span>
            </label>
          ))}
        </Group>

        <Group titre="Ce qui me notifie" textHelp="Décoche ce dont tu ne veux plus être notifié·e." testId="compte-quoi">
          {c.notification_kinds.map((k) => (
            <Checkbox key={k.key} checked={v.notify_kinds.includes(k.key)} onChange={(on) => setV({ ...v, notify_kinds: toggle(v.notify_kinds, k.key, on) })} testId={`compte-type-${k.key}`}>
              {k.label}
            </Checkbox>
          ))}
        </Group>

        <Group titre="Rappels" textHelp="Reçois un rappel avant les événements et les échéances datées." testId="compte-rappels">
          <Checkbox checked={v.event_reminders} onChange={(on) => setV({ ...v, event_reminders: on })} testId="compte-rappel-evenements">
            Rappels d'événements à venir
          </Checkbox>
          <Checkbox checked={v.deadline_reminders} onChange={(on) => setV({ ...v, deadline_reminders: on })} testId="compte-rappel-echeances">
            Rappels d'échéances à venir
          </Checkbox>
        </Group>

        <Group titre="Par quel canal" textHelp="Les notifications restent toujours consultables dans l'application." testId="compte-canal">
          <Checkbox checked={v.web_push_enabled} onChange={(on) => setV({ ...v, web_push_enabled: on })} testId="compte-canal-push">
            Notifications push du navigateur
          </Checkbox>
          <Checkbox checked={v.daily_digest_enabled} onChange={(on) => setV({ ...v, daily_digest_enabled: on })} testId="compte-canal-resume">
            Résumé quotidien par email (ce que j'ai manqué, une fois par jour)
          </Checkbox>
        </Group>

        <Group titre="Quand ?" textHelp="Choisis si le travail peut attendre en dehors de tes heures actives." testId="compte-quand">
          <label className={choiceRow}>
            <input
              type="radio"
              name={`${id}-quand`}
              checked={!v.quiet_hours_enabled}
              onChange={() => setV({ ...v, quiet_hours_enabled: false })}
              className={checkbox}
              data-testid="compte-quand-toujours"
            />
            Toujours (24/7)
          </label>
          <label className={choiceRow}>
            <input
              type="radio"
              name={`${id}-quand`}
              checked={v.quiet_hours_enabled}
              onChange={() => setV({ ...v, quiet_hours_enabled: true })}
              className={checkbox}
              data-testid="compte-quand-heures"
            />
            Seulement pendant mes heures de travail
          </label>
          {v.quiet_hours_enabled && (
            <div className="mt-3 flex min-w-0 flex-col gap-4 border-l-4 border-encre/10 pl-4" data-testid="compte-quand-details">
              <div className="flex flex-wrap items-start gap-4">
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={de} className={labelClass}>
                    De
                  </label>
                  <input
                    id={de}
                    type="time"
                    value={v.quiet_hours_start ?? ""}
                    onChange={(e) => (setV({ ...v, quiet_hours_start: e.target.value || null }), error.clear(de))}
                    {...error.mark(de)}
                    className={`${fieldClass} w-auto`}
                    data-testid="compte-quand-de"
                  />
                  {error.message(de)}
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={a_} className={labelClass}>
                    À
                  </label>
                  <input
                    id={a_}
                    type="time"
                    value={v.quiet_hours_end ?? ""}
                    onChange={(e) => (setV({ ...v, quiet_hours_end: e.target.value || null }), error.clear(a_))}
                    {...error.mark(a_)}
                    className={`${fieldClass} w-auto`}
                    data-testid="compte-quand-a"
                  />
                  {error.message(a_)}
                </div>
              </div>
              <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={`${id}-jours-aide`} data-testid="compte-jours">
                <legend className={`${labelClass} p-0`}>Jours travaillés</legend>
                <p id={`${id}-jours-aide`} className={help}>
                  Hors de ces jours, les notifications push sont différées comme en heures calmes.
                </p>
                <div className="flex flex-wrap gap-x-3">
                  {c.days.map((d) => (
                    <Checkbox
                      key={d.key}
                      checked={v.quiet_hours_days.includes(d.key)}
                      onChange={(on) => setV({ ...v, quiet_hours_days: toggle(v.quiet_hours_days, d.key, on) })}
                      testId={`compte-jour-${d.key}`}
                    >
                      {d.label}
                    </Checkbox>
                  ))}
                </div>
              </fieldset>
            </div>
          )}
        </Group>

        <div className="flex flex-col gap-3">
          <Announcement message={message} alertRef={alertRef} />
          <Save pending={save.isPending} testId="compte-notifications-enregistrer" />
        </div>
      </form>
    </section>
  );
}

