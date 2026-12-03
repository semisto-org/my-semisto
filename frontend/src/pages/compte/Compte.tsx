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
import { initials } from "../../ui/Avatar";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { bouton, carte, champ, etiquette, focus, lienDiscret, raison, useFocusApres } from "../hub/CadreReglages";
import { Announcement, useAnnouncement } from "../hub/SimpleSettings";
import { Lien } from "../academy/CadreAcademy";
import { envoyerFichier } from "../../api/envoiDirect";
import { EmailsBloc } from "./CompteSecurite";
import { V1 } from "../../lib/v1";

// « Compte et réglages » (v2), d'après les écrans v1 `/account/…` : le profil,
// la langue, les préférences (format de l'heure, absence) et les notifications,
// toujours sur le compte de la personne connectée. Les portes d'accès (mot de
// passe, adresses, dépôt d'un avatar, jetons API) sont dans CompteSecurite.tsx :
// à l'écran seulement, jamais sous impersonation. L'appareil push reste en v1.

export type Section = "profile" | "password" | "language" | "preferences" | "notifications" | "api_tokens";

const SECTIONS: { cle: Section; libelle: string; url: string }[] = [
  { cle: "profile", libelle: "Profil", url: "/app/account" },
  { cle: "password", libelle: "Mot de passe", url: "/app/account/password" },
  { cle: "language", libelle: "Langue", url: "/app/account/language" },
  { cle: "preferences", libelle: "Préférences", url: "/app/account/preferences" },
  { cle: "notifications", libelle: "Notifications", url: "/app/account/notifications" },
  { cle: "api_tokens", libelle: "Jetons API", url: "/app/account/api_tokens" },
];

const RACCOURCIS: [string, string][] = [
  ["Signets", "/app/bookmarks"],
  ["Mon activité", "/app/my/activity"],
];

export const titreSection = "m-0 text-xl font-black text-loam-900";
export const aide = "m-0 text-sm text-loam-600";
export const caseACocher = "h-5 w-5 flex-none accent-brand-600";
export const ligneChoix = `flex min-h-11 items-center gap-3 rounded-xl px-1 text-[15px] text-loam-800 ${focus}`;

let sectionPrecedente: string | null = null;

export function CadreCompte({ section, children }: { section: Section; children: (a: Account, c: AccountChoices) => ReactNode }) {
  const requete = useAccount();
  const h1 = useRef<HTMLHeadingElement>(null);
  const { pathname } = useLocation();
  // D'une section à l'autre, le focus va au titre, qui nomme la section ouverte ;
  // au premier chargement, rien ne bouge.
  useEffect(() => {
    const venuDuneSection = sectionPrecedente !== null && sectionPrecedente !== pathname;
    sectionPrecedente = pathname;
    if (venuDuneSection) h1.current?.focus();
  }, [pathname]);
  const libelle = SECTIONS.find((s) => s.cle === section)?.libelle ?? "";

  return (
    <div className="flex min-w-0 max-w-[960px] flex-col gap-6">
      <div className="flex min-w-0 flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.75rem,6vw,2.6rem)] font-black leading-tight text-loam-900 focus:outline-none">
          Compte et réglages<span className="sr-only"> : {libelle}</span>
        </h1>
        <p className="m-0 text-loam-700">Gère ton profil, ton mot de passe, ta langue et tes préférences.</p>
      </div>
      <nav aria-label="Sections du compte">
        <ul className="m-0 flex list-none flex-wrap gap-1 p-0">
          {SECTIONS.map((s) => (
            <li key={s.cle}>
              <Lien
                url={s.url}
                aria-current={s.cle === section ? "page" : undefined}
                data-testid={`compte-onglet-${s.cle}`}
                className={`${bouton} ${s.cle === section ? "bg-brand-600 text-white" : "bg-white text-loam-800 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5"}`}
              >
                {s.libelle}
              </Lien>
            </li>
          ))}
        </ul>
      </nav>
      {/* Le menu « Mon compte » de la v1 mène aussi à mes signets et à mon
          activité : ici, la page qu'ouvre l'avatar les porte à son tour. */}
      <nav aria-label="Mes raccourcis" data-testid="compte-raccourcis">
        <ul className="m-0 flex list-none flex-wrap gap-x-4 p-0">
          {RACCOURCIS.map(([libelle, url]) => (
            <li key={url}>
              <Lien url={url} className={lienDiscret}>
                {libelle}
              </Lien>
            </li>
          ))}
        </ul>
      </nav>
      <section aria-labelledby="compte-section" className="flex min-w-0 flex-col gap-6">
        <h2 id="compte-section" className="sr-only">
          {libelle}
        </h2>
        {requete.isPending ? (
          <p role="status" className="m-0 text-loam-600">
            Chargement…
          </p>
        ) : requete.data ? (
          children(requete.data.account, requete.data.choices)
        ) : (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger ton compte.</p>
            <button type="button" onClick={() => void requete.refetch().then(() => h1.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        )}
      </section>
    </div>
  );
}

export function Bloc({ titre, intro, testId, children, id }: { titre: string; intro?: ReactNode; testId?: string; id?: string; children: ReactNode }) {
  const idTitre = useId();
  return (
    <section id={id} aria-labelledby={idTitre} className={`${carte} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid={testId}>
      <div className="flex flex-col gap-1">
        <h3 id={idTitre} className={titreSection}>
          {titre}
        </h3>
        {intro && <p className={aide}>{intro}</p>}
      </div>
      {children}
    </section>
  );
}

export function Enregistrer({ pending, children = "Enregistrer", testId }: { pending: boolean; children?: ReactNode; testId?: string }) {
  return (
    <button type="submit" aria-disabled={pending} className={`${bouton} self-start bg-brand-600 text-white aria-disabled:opacity-60`} data-testid={testId}>
      {pending ? "Enregistrement…" : children}
    </button>
  );
}

// ── Profil ─────────────────────────────────────────────────────────────────

export function Profil() {
  return <CadreCompte section="profile">{(a, c) => <ProfilContenu a={a} c={c} />}</CadreCompte>;
}

function ProfilContenu({ a, c }: { a: Account; c: AccountChoices }) {
  const ratio = useAccount().data?.timesheet_ratio;
  return (
    <>
      <AvatarBloc a={a} />
      {ratio && <RatioHeures r={ratio} />}
      <ProfilFormulaire a={a} c={c} />
      <EmailsBloc a={a} />
    </>
  );
}

// ── Facturé vs bénévole (#747) ─────────────────────────────────────────────
// Le bloc du profil v1 (shared/_timesheet_ratio), sur l'année en cours : la part
// d'abord, puis les trois volumes qui s'additionnent au total, puis la
// valorisation s'il y a des taux. Une année sans heure le dit (et non « 0 % »).

const nombre = (n: number, max = 2) => n.toLocaleString("fr-BE", { maximumFractionDigits: max }).replace(/[\u00a0\u202f]/g, " ");
const heures = (h: number) => `${nombre(h)} h`;
const euros = (cents: number) =>
  `${(cents / 100).toLocaleString("fr-BE", { minimumFractionDigits: 2, maximumFractionDigits: 2 }).replace(/[\u00a0\u202f]/g, " ")} €`;

function RatioHeures({ r }: { r: TimesheetRatio }) {
  const volumes: [string, number, string][] = [
    ["Facturable · dans le forfait", r.within_package_hours, "text-brand-700"],
    ["Hors forfait", r.beyond_package_hours, "text-brand-700"],
    ["Bénévole", r.volunteer_hours, "text-loam-700"],
  ];
  return (
    <Bloc titre="Facturé vs bénévole" intro={`Tes heures depuis le 1er janvier ${r.from.slice(0, 4)}.`} testId="compte-ratio">
      {r.share === null ? (
        <p className="m-0 text-loam-600" data-testid="compte-ratio-vide">
          Aucune heure sur cette période.
        </p>
      ) : (
        <>
          <p className="m-0 flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <span className="text-3xl font-black text-brand-700" data-testid="compte-ratio-part">
              {r.share} % facturé
            </span>
            <span className="text-sm text-loam-600">sur {heures(r.total_hours)}</span>
          </p>
          {/* La barre redit la part : elle est décorative, le texte au-dessus la porte. */}
          <div className="flex h-2.5 overflow-hidden rounded-full bg-loam-900/10" aria-hidden="true">
            <span className="block bg-brand-600" style={{ width: `${r.share}%` }} />
            <span className="block bg-humus-300" style={{ width: `${100 - r.share}%` }} />
          </div>
          <dl className="m-0 grid gap-3 sm:grid-cols-3">
            {volumes.map(([libelle, h, teinte]) => (
              <div key={libelle} className="min-w-0">
                <dt className="text-sm text-loam-600">{libelle}</dt>
                <dd className={`m-0 text-lg font-bold ${teinte}`}>{heures(h)}</dd>
              </div>
            ))}
          </dl>
          {r.value_cents !== null && (
            <p className="m-0 flex flex-col border-t border-loam-900/10 pt-3">
              <span className="text-lg font-bold text-loam-900" data-testid="compte-ratio-valeur">
                {euros(r.value_cents)}
              </span>
              <span className="text-sm text-loam-600">
                {r.valued_hours === r.billable_hours ? "Valorisation des heures facturables" : `Valorisation de ${heures(r.valued_hours ?? 0)} tarifées`}
              </span>
            </p>
          )}
        </>
      )}
      <a href={V1.mesHeures} className={`${lienDiscret} self-start`}>
        Voir mes heures sur une autre période
      </a>
    </Bloc>
  );
}

const TYPES_AVATAR = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const AVATAR_MAX = 5 * 1024 * 1024;

function AvatarBloc({ a }: { a: Account }) {
  const retirer = useRemoveAvatar();
  const deposer = useUploadAvatar();
  const [envoi, setEnvoi] = useState(false);
  const [message, announce, alertRef] = useAnnouncement();
  const focusApres = useFocusApres();
  const idFichier = useId();
  const occupe = envoi || deposer.isPending || retirer.isPending;
  const retirerAvatar = () => {
    if (occupe) return;
    retirer.mutate(undefined, {
      onSuccess: () => {
        announce("Avatar retiré : tes initiales s'affichent à sa place.");
        // Le bouton disparaît avec l'avatar : le focus passe au choix d'une image.
        focusApres(idFichier);
      },
      onError: (x) => announce(raison(x, "L'avatar n'a pas pu être retiré. Réessaie dans un instant."), true),
    });
  };
  // Le fichier choisi part tout de suite (envoi direct, puis son `signed_id`), comme le formulaire v1.
  const choisir = async (e: ChangeEvent<HTMLInputElement>) => {
    const fichier = e.target.files?.[0];
    e.target.value = "";
    if (!fichier || occupe) return;
    if (!TYPES_AVATAR.includes(fichier.type)) return announce("Choisis une image PNG, JPEG, WebP ou GIF.", true);
    if (fichier.size > AVATAR_MAX) return announce("Cette image dépasse 5 Mo. Choisis-en une plus légère.", true);
    setEnvoi(true);
    announce("Envoi de l'avatar…");
    try {
      const signe = await envoyerFichier(fichier, { hubId: null });
      await deposer.mutateAsync(signe);
      announce("Avatar mis à jour.");
    } catch (x) {
      announce(raison(x, "L'avatar n'a pas pu être envoyé. Réessaie dans un instant."), true);
    } finally {
      setEnvoi(false);
    }
  };

  return (
    <Bloc titre="Avatar" intro="PNG, JPEG, WebP ou GIF, 5 Mo maximum. Sans avatar, tes initiales s'affichent." testId="compte-avatar">
      <div className="flex min-w-0 flex-wrap items-center gap-4">
        {a.avatar_url ? (
          <img src={a.avatar_url} alt="Ton avatar" className="h-16 w-16 flex-none rounded-full object-cover" data-testid="compte-avatar-image" />
        ) : (
          <span
            role="img"
            aria-label={`Tes initiales : ${initials(a.name)}`}
            className="inline-flex h-16 w-16 flex-none items-center justify-center rounded-full bg-brand-600 text-xl font-bold text-white"
          >
            {initials(a.name)}
          </span>
        )}
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          {/* Le vrai champ fichier, visuellement caché, garde le focus et le clavier ; son libellé fait le bouton. */}
          <input
            id={idFichier}
            type="file"
            accept={TYPES_AVATAR.join(",")}
            onChange={(e) => void choisir(e)}
            aria-disabled={occupe}
            className="peer sr-only"
            data-testid="compte-avatar-fichier"
          />
          <label
            htmlFor={idFichier}
            className={`${bouton} cursor-pointer bg-white text-loam-800 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 peer-focus-visible:outline-2 peer-focus-visible:outline-brand-600`}
          >
            {envoi || deposer.isPending ? "Envoi…" : "Mettre à jour l'avatar"}
          </label>
          {a.avatar && (
            <button
              type="button"
              onClick={retirerAvatar}
              aria-disabled={occupe}
              className={`${bouton} text-danger-700 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60`}
              data-testid="compte-avatar-retirer"
            >
              Retirer l'avatar
            </button>
          )}
        </div>
      </div>
      <Announcement message={message} alertRef={alertRef} />
    </Bloc>
  );
}

function ProfilFormulaire({ a, c }: { a: Account; c: AccountChoices }) {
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
        onError: (x) => announce(raison(x, "Le profil n'a pas pu être enregistré. Réessaie dans un instant."), true),
      },
    );
  };
  const fuseaux = [{ valeur: "", libelle: "Choisis un fuseau" }, ...c.timezones.map((z) => ({ valeur: z.key, libelle: z.label }))];

  return (
    <Bloc titre="Profil" testId="compte-profil">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-5" noValidate>
        <div className="grid min-w-0 gap-5 sm:grid-cols-2">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={`${id}-prenom`} className={etiquette}>
              Prénom
            </label>
            <input
              id={`${id}-prenom`}
              autoComplete="given-name"
              value={v.first_name}
              onChange={(e) => setV({ ...v, first_name: e.target.value })}
              className={champ}
              data-testid="compte-prenom"
            />
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={`${id}-nom`} className={etiquette}>
              Nom
            </label>
            <input
              id={`${id}-nom`}
              autoComplete="family-name"
              value={v.last_name}
              onChange={(e) => setV({ ...v, last_name: e.target.value })}
              className={champ}
              data-testid="compte-nom"
            />
          </div>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          {/* La liste porte son propre libellé (invisible) : celui-ci se lit à l'œil. */}
          <span aria-hidden="true" className={etiquette}>
            Fuseau horaire
          </span>
          <ListeCherchable
            etiquette="Fuseau horaire"
            options={fuseaux}
            valeur={v.timezone}
            onChoisir={(timezone) => setV({ ...v, timezone })}
            describedBy={`${id}-fuseau-aide`}
            testId="compte-fuseau"
          />
          <p id={`${id}-fuseau-aide`} className={aide}>
            Utilisé pour afficher les dates et les heures à ton heure locale.
          </p>
        </div>
        <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={`${id}-anniv-aide`}>
          <legend className={`${etiquette} mb-1 p-0`}>Date d'anniversaire</legend>
          <div className="flex flex-wrap gap-3">
            <select aria-label="Jour" value={v.day} onChange={(e) => setV({ ...v, day: e.target.value })} className={`${champ} w-28`} data-testid="compte-anniv-jour">
              <option value="">Jour</option>
              {Array.from({ length: 31 }, (_, i) => i + 1).map((d) => (
                <option key={d} value={d}>
                  {d}
                </option>
              ))}
            </select>
            <select aria-label="Mois" value={v.month} onChange={(e) => setV({ ...v, month: e.target.value })} className={`${champ} w-44`} data-testid="compte-anniv-mois">
              <option value="">Mois</option>
              {c.months.map((m) => (
                <option key={m.key} value={m.key}>
                  {m.label}
                </option>
              ))}
            </select>
          </div>
          <p id={`${id}-anniv-aide`} className={aide}>
            Facultatif. Le jour et le mois seulement, sans l'année : ton anniversaire s'affiche sur le calendrier du hub.
          </p>
        </fieldset>
        <Announcement message={message} alertRef={alertRef} />
        <Enregistrer pending={save.isPending} testId="compte-profil-enregistrer" />
      </form>
    </Bloc>
  );
}

// ── Langue ─────────────────────────────────────────────────────────────────

export function Langue() {
  return <CadreCompte section="language">{(a, c) => <LangueFormulaire a={a} c={c} />}</CadreCompte>;
}

function LangueFormulaire({ a, c }: { a: Account; c: AccountChoices }) {
  const [locale, setLocale] = useState(a.locale);
  const save = useSaveLanguage();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    save.mutate(locale, {
      onSuccess: () => announce(`Langue enregistrée : ${c.locales.find((l) => l.key === locale)?.label ?? locale}.`),
      onError: (x) => announce(raison(x, "La langue n'a pas pu être enregistrée. Réessaie dans un instant."), true),
    });
  };
  return (
    <Bloc titre="Langue" testId="compte-langue">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4">
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${id}-locale`} className={etiquette}>
            Langue de l'interface
          </label>
          <select
            id={`${id}-locale`}
            value={locale}
            onChange={(e) => setLocale(e.target.value)}
            aria-describedby={`${id}-aide`}
            className={`${champ} sm:max-w-xs`}
            data-testid="compte-locale"
          >
            {c.locales.map((l) => (
              <option key={l.key} value={l.key} lang={l.key}>
                {l.label}
              </option>
            ))}
          </select>
          <p id={`${id}-aide`} className={aide}>
            La langue des écrans de l'ancienne interface et des e-mails que tu reçois.
          </p>
        </div>
        <Announcement message={message} alertRef={alertRef} />
        <Enregistrer pending={save.isPending} testId="compte-langue-enregistrer" />
      </form>
    </Bloc>
  );
}

// ── Préférences ────────────────────────────────────────────────────────────

export function Preferences() {
  return (
    <CadreCompte section="preferences">
      {(a, c) => (
        <>
          <FormatHeure a={a} c={c} />
          <Absence a={a} />
        </>
      )}
    </CadreCompte>
  );
}

function FormatHeure({ a, c }: { a: Account; c: AccountChoices }) {
  const [format, setFormat] = useState(a.time_format);
  const save = useSaveTimeFormat();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const choisi = c.time_formats.find((f) => f.key === format);
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    save.mutate(format, {
      onSuccess: () => announce(`Format de l'heure enregistré : ${choisi?.label ?? format}.`),
      onError: (x) => announce(raison(x, "Le format n'a pas pu être enregistré. Réessaie dans un instant."), true),
    });
  };
  return (
    <Bloc titre="Format de l'heure" intro="Comment les heures s'affichent dans toute l'application." testId="compte-format-heure">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4">
        <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
          <legend className="sr-only">Format de l'heure</legend>
          {c.time_formats.map((f) => (
            <label key={f.key} className={ligneChoix}>
              <input
                type="radio"
                name={`${id}-format`}
                value={f.key}
                checked={format === f.key}
                onChange={() => setFormat(f.key)}
                className={caseACocher}
                data-testid={`compte-format-${f.key}`}
              />
              {f.label}
            </label>
          ))}
        </fieldset>
        <p className="m-0 rounded-xl bg-loam-900/5 px-4 py-3 text-[15px] text-loam-700" data-testid="compte-format-apercu">
          Aperçu : <span className="font-bold tabular-nums text-loam-900">{choisi?.preview}</span>
        </p>
        <Announcement message={message} alertRef={alertRef} />
        <Enregistrer pending={save.isPending} testId="compte-format-enregistrer" />
      </form>
    </Bloc>
  );
}

// Une erreur de saisie posée sur UN champ : il la porte (aria-invalid, son
// message en aria-describedby, juste dessous) et prend le focus, dans un effet
// keyé par un compteur pour qu'une même erreur répétée se redise. Toucher au
// champ l'efface.
export function useErreurChamp() {
  const [erreur, setErreur] = useState<{ champ: string; texte: string; n: number } | null>(null);
  const tour = erreur?.n;
  useEffect(() => {
    if (tour !== undefined && erreur) document.getElementById(erreur.champ)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);
  const poser = (champ: string, texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 }));
  const effacer = (champ: string) => setErreur((e) => (e?.champ === champ ? null : e));
  const marque = (champ: string) =>
    erreur?.champ === champ ? { "aria-invalid": true as const, "aria-describedby": `${champ}-erreur` } : { "aria-invalid": undefined, "aria-describedby": undefined };
  const message = (champ: string) =>
    erreur?.champ === champ ? (
      // role=alert et une clé par erreur : redite même quand le focus est déjà dans le champ (Entrée dans Du ou À).
      <p key={erreur.n} id={`${champ}-erreur`} role="alert" className="m-0 text-sm font-bold text-danger-700" data-testid="compte-erreur-champ">
        {erreur.texte}
      </p>
    ) : null;
  return { poser, effacer, marque, message };
}

// Une date ou une heure à moitié tapée : le navigateur la garde pour lui (valeur vide, `badInput`).
const illisible = (id: string) => (document.getElementById(id) as HTMLInputElement | null)?.validity.badInput === true;

function Absence({ a }: { a: Account }) {
  const [v, setV] = useState({ from: a.away.from ?? "", until: a.away.until ?? "", message: a.away.message ?? "" });
  const save = useSaveAway();
  const clear = useClearAway();
  const [message, announce, alertRef] = useAnnouncement();
  const focusApres = useFocusApres();
  const id = useId();
  const erreur = useErreurChamp();
  const du = `${id}-du`;
  const au = `${id}-au`;
  // Ce que le serveur refuserait, dit sur le bon champ avant l'envoi ; son alerte reste le repli.
  const verifier = () => {
    if (illisible(du)) return erreur.poser(du, "Cette date est incomplète : choisis le premier jour d'absence."), false;
    if (illisible(au)) return erreur.poser(au, "Cette date est incomplète : choisis le dernier jour d'absence."), false;
    if (!v.from && v.until) return erreur.poser(du, "Choisis aussi le premier jour d'absence."), false;
    if (v.from && !v.until) return erreur.poser(au, "Choisis aussi le dernier jour d'absence."), false;
    if (v.from && v.until && v.until < v.from) return erreur.poser(au, "Le dernier jour ne peut pas précéder le premier."), false;
    if (!v.from && !v.until) return erreur.poser(du, "Choisis le premier et le dernier jour d'absence."), false;
    return true;
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || !verifier()) return;
    save.mutate(
      { away_from: v.from, away_until: v.until, away_message: v.message },
      {
        onSuccess: (r) => announce(r.account.away.text ? `Absence enregistrée. ${r.account.away.text}` : "Absence enregistrée."),
        onError: (x) => announce(raison(x, "L'absence n'a pas pu être enregistrée. Réessaie dans un instant."), true),
      },
    );
  };
  const deRetour = () => {
    if (clear.isPending) return;
    clear.mutate(undefined, {
      onSuccess: () => {
        setV({ from: "", until: "", message: "" });
        announce("Bon retour ! Ton absence est effacée.");
        // Le bouton disparaît : le focus revient au premier champ.
        erreur.effacer(du);
        erreur.effacer(au);
        focusApres(du);
      },
      onError: (x) => announce(raison(x, "L'absence n'a pas pu être effacée. Réessaie dans un instant."), true),
    });
  };
  return (
    <Bloc
      id="absence"
      titre="Absence"
      intro="Dis à l'équipe que tu ne seras pas là. Ton avatar portera la mention, et qui t'assigne une tâche pendant cette période en sera prévenu : rien n'est bloqué, et tes notifications ne changent pas."
      testId="compte-absence"
    >
      {a.away.text && (
        <p className="m-0 rounded-xl bg-humus-50 px-4 py-3 text-[15px] font-bold text-loam-900" data-testid="compte-absence-actuelle">
          {a.away.text}
        </p>
      )}
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-4" noValidate>
        <div className="flex flex-wrap items-start gap-4">
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={du} className={etiquette}>
              Du
            </label>
            <input
              id={du}
              type="date"
              value={v.from}
              onChange={(e) => (setV({ ...v, from: e.target.value }), erreur.effacer(du))}
              {...erreur.marque(du)}
              className={`${champ} w-auto`}
              data-testid="compte-absence-du"
            />
            {erreur.message(du)}
          </div>
          <div className="flex min-w-0 flex-col gap-1">
            <label htmlFor={au} className={etiquette}>
              Au
            </label>
            <input
              id={au}
              type="date"
              value={v.until}
              onChange={(e) => (setV({ ...v, until: e.target.value }), erreur.effacer(au))}
              {...erreur.marque(au)}
              className={`${champ} w-auto`}
              data-testid="compte-absence-au"
            />
            {erreur.message(au)}
          </div>
        </div>
        <div className="flex min-w-0 flex-col gap-1">
          <label htmlFor={`${id}-message`} className={etiquette}>
            Message (facultatif)
          </label>
          <input
            id={`${id}-message`}
            value={v.message}
            onChange={(e) => setV({ ...v, message: e.target.value })}
            placeholder="En congé, de retour le 13. Pour les urgences : Louis."
            className={champ}
            data-testid="compte-absence-message"
          />
        </div>
        <Announcement message={message} alertRef={alertRef} />
        <div className="flex flex-wrap gap-3">
          <Enregistrer pending={save.isPending} testId="compte-absence-enregistrer">
            Enregistrer l'absence
          </Enregistrer>
          {a.away.from && (
            <button
              type="button"
              onClick={deRetour}
              aria-disabled={clear.isPending}
              className={`${bouton} bg-white text-loam-800 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60`}
              data-testid="compte-absence-retour"
            >
              Je suis de retour
            </button>
          )}
        </div>
      </form>
    </Bloc>
  );
}

// ── Notifications ──────────────────────────────────────────────────────────

export function Notifications() {
  return (
    <CadreCompte section="notifications">
      {(a, c) => (
        <>
          <p className="m-0 text-loam-700">Choisis ce qui te notifie, par quel canal, et quand le travail peut attendre.</p>
          <Silence a={a} />
          <Bloc
            titre="Sur cet appareil"
            intro="Les notifications arrivent sur chaque appareil où tu les as activées, même quand My Semisto est fermé."
            testId="compte-appareil"
          >
            <a href="/account/notifications" className={lienDiscret} data-testid="compte-appareil-v1">
              Activer sur cet appareil (ancienne interface)
            </a>
          </Bloc>
          <NotificationsFormulaire a={a} c={c} />
        </>
      )}
    </CadreCompte>
  );
}

function Silence({ a }: { a: Account }) {
  const silence = useSilence();
  const [message, announce, alertRef] = useAnnouncement();
  const coupe = a.notifications_silenced;
  const basculer = () => {
    if (silence.isPending) return;
    silence.mutate(!coupe, {
      onSuccess: (r) => announce(r.silenced ? "Silence total : tes alertes sont en pause." : "Notifications réactivées."),
      onError: (x) => announce(raison(x, "Le réglage n'a pas pu être changé. Réessaie dans un instant."), true),
    });
  };
  return (
    <section
      aria-label="Silence total"
      className={`flex min-w-0 flex-col gap-3 rounded-[22px] p-5 ring-1 ring-inset sm:p-6 ${coupe ? "bg-humus-50 ring-humus-200" : "bg-success-50 ring-success-100"}`}
      data-testid="compte-silence"
    >
      <div className="flex min-w-0 flex-wrap items-center justify-between gap-3">
        <p className="m-0 flex items-center gap-2.5 font-bold text-loam-900" data-testid="compte-silence-etat">
          <span aria-hidden="true" className={`inline-block h-2.5 w-2.5 flex-none rounded-full ${coupe ? "bg-humus-500" : "bg-lichen-600"}`} />
          {coupe ? "Les notifications sont coupées" : "Les notifications sont activées"}
        </p>
        {/* Le même bouton change de libellé : le focus reste dessus. */}
        <button
          type="button"
          onClick={basculer}
          aria-disabled={silence.isPending}
          className={`${bouton} bg-white text-loam-800 ring-1 ring-inset ring-loam-900/15 hover:bg-loam-900/5 aria-disabled:opacity-60`}
          data-testid="compte-silence-bouton"
        >
          {coupe ? "Réactiver les notifications" : "Silencer les notifications"}
        </button>
      </div>
      <p className={aide}>
        Met les alertes en pause, quel que soit le réglage ci-dessous. Tes notifications continuent d'arriver : tu les retrouveras toutes en levant le silence.
      </p>
      <Announcement message={message} alertRef={alertRef} />
    </section>
  );
}

function Groupe({ titre, aideTexte, children, testId }: { titre: string; aideTexte: string; children: ReactNode; testId?: string }) {
  const idAide = useId();
  return (
    <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={idAide} data-testid={testId}>
      <legend className="m-0 p-0 text-lg font-black text-loam-900">{titre}</legend>
      <p id={idAide} className={`${aide} mb-1`}>
        {aideTexte}
      </p>
      {children}
    </fieldset>
  );
}

function Case({ checked, onChange, children, testId }: { checked: boolean; onChange: (v: boolean) => void; children: ReactNode; testId?: string }) {
  return (
    <label className={ligneChoix}>
      <input type="checkbox" checked={checked} onChange={(e) => onChange(e.target.checked)} className={caseACocher} data-testid={testId} />
      <span className="min-w-0">{children}</span>
    </label>
  );
}

export function etatInitialNotifications(a: Account) {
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

function NotificationsFormulaire({ a, c }: { a: Account; c: AccountChoices }) {
  const [v, setV] = useState(() => etatInitialNotifications(a));
  const save = useSaveNotifications();
  const [message, announce, alertRef] = useAnnouncement();
  const id = useId();
  const basculer = <T,>(liste: T[], x: T, on: boolean) => (on ? [...liste.filter((y) => y !== x), x] : liste.filter((y) => y !== x));
  const erreur = useErreurChamp();
  const de = `${id}-de`;
  const a_ = `${id}-a`;
  // Les heures de travail demandent un début et une fin lisibles, dits sur le champ.
  const verifier = () => {
    if (!v.quiet_hours_enabled) return true;
    if (illisible(de)) return erreur.poser(de, "Cette heure est incomplète : écris l'heure de début, par exemple 08:30."), false;
    if (illisible(a_)) return erreur.poser(a_, "Cette heure est incomplète : écris l'heure de fin, par exemple 18:00."), false;
    if (!v.quiet_hours_start) return erreur.poser(de, "Choisis l'heure où commence ta journée de travail."), false;
    if (!v.quiet_hours_end) return erreur.poser(a_, "Choisis l'heure où finit ta journée de travail."), false;
    return true;
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || !verifier()) return;
    save.mutate(v, {
      onSuccess: () => announce("Préférences de notification enregistrées."),
      onError: (x) => announce(raison(x, "Les préférences n'ont pas pu être enregistrées. Réessaie dans un instant."), true),
    });
  };

  return (
    <section aria-label="Préférences de notification" className={`${carte} flex min-w-0 flex-col gap-4 p-5 sm:p-6`} data-testid="compte-notifications">
      <form onSubmit={submit} className="flex min-w-0 flex-col gap-8" noValidate>
        <Groupe titre="Portée des notifications" aideTexte="L'ampleur de ce qui te parvient, tous fils confondus." testId="compte-portee">
          {c.notification_scopes.map((s) => (
            <label key={s.key} className={ligneChoix}>
              <input
                type="radio"
                name={`${id}-portee`}
                checked={v.notification_scope === s.key}
                onChange={() => setV({ ...v, notification_scope: s.key })}
                className={caseACocher}
                data-testid={`compte-portee-${s.key}`}
              />
              <span className="min-w-0">{s.label}</span>
            </label>
          ))}
        </Groupe>

        <Groupe titre="Ce qui me notifie" aideTexte="Décoche ce dont tu ne veux plus être notifié·e." testId="compte-quoi">
          {c.notification_kinds.map((k) => (
            <Case key={k.key} checked={v.notify_kinds.includes(k.key)} onChange={(on) => setV({ ...v, notify_kinds: basculer(v.notify_kinds, k.key, on) })} testId={`compte-type-${k.key}`}>
              {k.label}
            </Case>
          ))}
          <Case checked={v.boost_notifications} onChange={(on) => setV({ ...v, boost_notifications: on })} testId="compte-type-boost">
            Boosts (regroupés toutes les 3 h)
          </Case>
        </Groupe>

        <Groupe titre="Rappels" aideTexte="Reçois un rappel avant les événements et les échéances datées." testId="compte-rappels">
          <Case checked={v.event_reminders} onChange={(on) => setV({ ...v, event_reminders: on })} testId="compte-rappel-evenements">
            Rappels d'événements à venir
          </Case>
          <Case checked={v.deadline_reminders} onChange={(on) => setV({ ...v, deadline_reminders: on })} testId="compte-rappel-echeances">
            Rappels d'échéances à venir
          </Case>
        </Groupe>

        <Groupe titre="Par quel canal" aideTexte="Les notifications restent toujours consultables dans l'application." testId="compte-canal">
          <Case checked={v.web_push_enabled} onChange={(on) => setV({ ...v, web_push_enabled: on })} testId="compte-canal-push">
            Notifications push du navigateur
          </Case>
          <Case checked={v.daily_digest_enabled} onChange={(on) => setV({ ...v, daily_digest_enabled: on })} testId="compte-canal-resume">
            Résumé quotidien par email (ce que j'ai manqué, une fois par jour)
          </Case>
        </Groupe>

        <Groupe titre="Quand ?" aideTexte="Choisis si le travail peut attendre en dehors de tes heures actives." testId="compte-quand">
          <label className={ligneChoix}>
            <input
              type="radio"
              name={`${id}-quand`}
              checked={!v.quiet_hours_enabled}
              onChange={() => setV({ ...v, quiet_hours_enabled: false })}
              className={caseACocher}
              data-testid="compte-quand-toujours"
            />
            Toujours (24/7)
          </label>
          <label className={ligneChoix}>
            <input
              type="radio"
              name={`${id}-quand`}
              checked={v.quiet_hours_enabled}
              onChange={() => setV({ ...v, quiet_hours_enabled: true })}
              className={caseACocher}
              data-testid="compte-quand-heures"
            />
            Seulement pendant mes heures de travail
          </label>
          {v.quiet_hours_enabled && (
            <div className="mt-3 flex min-w-0 flex-col gap-4 border-l-4 border-loam-900/10 pl-4" data-testid="compte-quand-details">
              <div className="flex flex-wrap items-start gap-4">
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={de} className={etiquette}>
                    De
                  </label>
                  <input
                    id={de}
                    type="time"
                    value={v.quiet_hours_start ?? ""}
                    onChange={(e) => (setV({ ...v, quiet_hours_start: e.target.value || null }), erreur.effacer(de))}
                    {...erreur.marque(de)}
                    className={`${champ} w-auto`}
                    data-testid="compte-quand-de"
                  />
                  {erreur.message(de)}
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={a_} className={etiquette}>
                    À
                  </label>
                  <input
                    id={a_}
                    type="time"
                    value={v.quiet_hours_end ?? ""}
                    onChange={(e) => (setV({ ...v, quiet_hours_end: e.target.value || null }), erreur.effacer(a_))}
                    {...erreur.marque(a_)}
                    className={`${champ} w-auto`}
                    data-testid="compte-quand-a"
                  />
                  {erreur.message(a_)}
                </div>
              </div>
              <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={`${id}-jours-aide`} data-testid="compte-jours">
                <legend className={`${etiquette} p-0`}>Jours travaillés</legend>
                <p id={`${id}-jours-aide`} className={aide}>
                  Hors de ces jours, les notifications push sont différées comme en heures calmes.
                </p>
                <div className="flex flex-wrap gap-x-3">
                  {c.days.map((d) => (
                    <Case
                      key={d.key}
                      checked={v.quiet_hours_days.includes(d.key)}
                      onChange={(on) => setV({ ...v, quiet_hours_days: basculer(v.quiet_hours_days, d.key, on) })}
                      testId={`compte-jour-${d.key}`}
                    >
                      {d.label}
                    </Case>
                  ))}
                </div>
              </fieldset>
            </div>
          )}
        </Groupe>

        <div className="flex flex-col gap-3">
          <Announcement message={message} alertRef={alertRef} />
          <Enregistrer pending={save.isPending} testId="compte-notifications-enregistrer" />
        </div>
      </form>
    </section>
  );
}

