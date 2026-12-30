import { useEffect, useId, useRef, useState, type ChangeEvent, type FormEvent, type KeyboardEvent } from "react";
import { ApiError } from "../../api/client";
import { Failure, initialFailure } from "../../ui/Failure";
import { sendFile } from "../../api/directUpload";
import {
  useDirectoryVisibility,
  useHeroesShown,
  useInternship,
  useMemberProfile,
  useRemoveProfileAvatar,
  useUpdateProfile,
  type MemberProfile,
  type ProfileChanges,
} from "../../api/memberProfile";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { RichEditor, type EditorHandle } from "../messaging/RichEditor";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { Review, ProfileHeader, Switch, lightButton as lightButtonClass, fullButton as fullButtonClass, field as fieldClass, errorsOf, focus, messageOf, memberRefusal } from "./SharedProfile";

// « Mon profil » de l'Espace Membre v2, d'après la v1 /my/profile
// (`my_semisto/profile/show` et ses contrôleurs Stimulus) : la visibilité dans
// l'annuaire, le stage au Design Labs (pour une personne invitée), son prénom
// dans « Qui a semé » (membre de l'association), puis la fiche : photo, prénom
// et nom, bio (gras et italique), e-mail, téléphone, ville (la position se
// calcule à l'enregistrement), LinkedIn, compétences. La photo se dépose par un
// envoi direct réservé au nom du membre (`member_avatar`), avec ou sans compte d'équipe.

const TYPES_PHOTO = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const PHOTO_MAX = 5 * 1024 * 1024;

type Field = "first_name" | "last_name" | "bio" | "email" | "phone" | "city" | "linkedin_url" | "expertise";
const ORDER: Field[] = ["first_name", "last_name", "bio", "email", "phone", "city", "linkedin_url", "expertise"];

export function MyProfile() {
  const query = useMemberProfile();
  const h1 = useRef<HTMLHeadingElement>(null);
  const p = query.data;
  const failure = initialFailure(query);
  useFocusToArrival(p ? "mon-profil" : failure ? "mon-profil-echec" : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-xl flex-col gap-6 pb-10" data-testid="mon-profil">
      <div>
        <ProfileHeader h1={h1} courant="profile" carte={p?.asbl_member ?? false} />
      </div>
      {failure ? (
        (memberRefusal(code, "Ton profil vit dans l'Espace Membre, réservé aux membres de l'association.") ?? (
          <Failure quoi="ton profil" query={query} testId="profile-echec" />
        ))
      ) : !p ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement de ton profil…
        </p>
      ) : (
        <>
          <Visibility p={p} />
          {p.internship && <Stage stage={p.internship} />}
          {p.heroes && <Heroes heroes={p.heroes} />}
          <RecordView key={p.id} p={p} />
        </>
      )}
    </div>
  );
}

// Un geste d'interrupteur : il se dit (ou dit son refus) dans une région à lui.
function useSaysAction() {
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  const say = (notice: string) => {
    setRefusal(null);
    announce(notice);
  };
  const refuse = (e: unknown, defaultValue: string) => setRefusal((r) => ({ texte: messageOf(e, defaultValue), n: (r?.n ?? 0) + 1 }));
  const zone = (
    <>
      <Review texte={announcement} />
      {refusal && (
        <p key={refusal.n} role="alert" className="m-0 mt-3 text-sm font-semibold text-alerte">
          {refusal.texte}
        </p>
      )}
    </>
  );
  return { say, refuser: refuse, zone };
}

function BookIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1 0-5H20" />
      <circle cx="12" cy="8" r="2" />
      <path d="M15 13a3 3 0 1 0-6 0" />
    </svg>
  );
}

function SparkIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z" />
    </svg>
  );
}

function TreeIcon() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 22v-7M12 15l-4-4M12 13l4-4" />
      <path d="M7 15a5 5 0 1 1 1.2-9.9A5 5 0 0 1 17 7a4 4 0 0 1 0 8z" />
    </svg>
  );
}

function Visibility({ p }: { p: MemberProfile }) {
  const action = useDirectoryVisibility();
  const { say, refuser: refuse, zone } = useSaysAction();
  // Comme la v1, l'interrupteur bascule tout de suite et dit « Enregistrement… » ;
  // un refus le remet où il était.
  const [wanted, setWanted] = useState<boolean | null>(null);
  const active = wanted ?? p.visible_in_directory;
  return (
    <Switch
      titre="Visible dans l'annuaire"
      etat={action.isPending ? "Enregistrement…" : active ? "Ton profil apparaît dans l'annuaire Semisto" : "Ton profil n'est pas visible dans l'annuaire"}
      actif={active}
      busy={action.isPending}
      onToggle={() => {
        setWanted(!active);
        action.mutate(!active, {
          onSuccess: (r) => say(r.notice),
          onError: (e) => refuse(e, "Ta visibilité n'a pas pu changer. Réessaie dans un instant."),
          onSettled: () => setWanted(null),
        });
      }}
      icon={<BookIcon />}
      testId="visibility"
    >
      {zone}
    </Switch>
  );
}

function Stage({ stage }: { stage: NonNullable<MemberProfile["internship"]> }) {
  const action = useInternship();
  const { say, refuser: refuse, zone } = useSaysAction();
  return (
    <Switch
      titre="Stage au Design Labs"
      etat={stage.status}
      actif={stage.available}
      busy={action.isPending}
      onToggle={() =>
        action.mutate(!stage.available, {
          onSuccess: (r) => say(r.notice),
          onError: (e) => refuse(e, "Ta disponibilité n'a pas pu changer. Réessaie dans un instant."),
        })
      }
      icon={<SparkIcon />}
      testId="internship"
    >
      <p className="m-0 mt-3 text-sm text-encre-douce">
        L'équipe du Design Labs voit alors ta présentation, tes coordonnées et ta localisation sur sa carte des stagiaires. Tu peux retirer ta
        disponibilité à tout moment.
      </p>
      {stage.location_missing && (
        <p className="m-0 mt-2 text-sm font-semibold text-alerte" data-testid="internship-location-missing">
          Ta localisation est obligatoire pour te rendre disponible. Indique ta ville ci-dessous et enregistre ton profil.
        </p>
      )}
      {zone}
    </Switch>
  );
}

function Heroes({ heroes }: { heroes: NonNullable<MemberProfile["heroes"]> }) {
  const action = useHeroesShown();
  const { say, refuser: refuse, zone } = useSaysAction();
  return (
    <Switch
      titre="Mon prénom dans « Qui a semé »"
      etat={heroes.status}
      actif={heroes.shown}
      busy={action.isPending}
      onToggle={() =>
        action.mutate(!heroes.shown, {
          onSuccess: (r) => say(r.notice),
          onError: (e) => refuse(e, "Ce choix n'a pas pu changer. Réessaie dans un instant."),
        })
      }
      icon={<TreeIcon />}
      testId="heroes"
    >
      {zone}
    </Switch>
  );
}

type Values = { first_name: string; last_name: string; email: string; phone: string; city: string; linkedin_url: string };
const valuesOf = (p: MemberProfile): Values => ({
  first_name: p.first_name ?? "",
  last_name: p.last_name ?? "",
  email: p.email,
  phone: p.phone ?? "",
  city: p.city ?? "",
  linkedin_url: p.linkedin_url ?? "",
});

function RecordView({ p }: { p: MemberProfile }) {
  const save = useUpdateProfile();
  const [v, setV] = useState<Values>(() => valuesOf(p));
  const [skills, setSkills] = useState<string[]>(p.expertise);
  const bio = useRef<string>(p.bio_html);
  const editor = useRef<EditorHandle>(null);
  const [errors, setErrors] = useState<{ champs: Partial<Record<Field, string>>; n: number }>({ champs: {}, n: 0 });
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  const [announcement, announce] = useAnnouncer();
  const [saved, setSaved] = useState(false);
  // L'avis d'un enregistrement réussi se voit (le flash de la v1) ; un refus,
  // déjà écrit sous ses champs, ne fait que se dire.
  const [okReview, setOkReview] = useState(false);
  const refs = useRef(new Map<Field, HTMLElement | null>());
  const id = useId();

  // La première erreur prend le focus, à chaque refus.
  useEffect(() => {
    if (errors.n === 0) return;
    const first = ORDER.find((c) => errors.champs[c]);
    if (first === "bio") editor.current?.focus();
    else if (first) refs.current.get(first)?.focus();
  }, [errors]);

  useEffect(() => {
    if (!saved) return;
    const t = window.setTimeout(() => setSaved(false), 2500);
    return () => window.clearTimeout(t);
  }, [saved]);

  const change = (key: keyof Values) => (e: ChangeEvent<HTMLInputElement>) => {
    setV((x) => ({ ...x, [key]: e.target.value }));
    setSaved(false);
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    const changes: ProfileChanges = { ...v, bio: bio.current, expertise: skills };
    setRefusal(null);
    save.mutate(changes, {
      onSuccess: (r) => {
        setErrors({ champs: {}, n: 0 });
        setV(valuesOf(r.member_profile));
        setSkills(r.member_profile.expertise);
        setSaved(true);
        setOkReview(true);
        announce(r.notice);
      },
      onError: (x) => {
        const fields = errorsOf(x) as Partial<Record<Field, string>>;
        const known = ORDER.filter((c) => fields[c]);
        setErrors((er) => ({ champs: fields, n: er.n + 1 }));
        setOkReview(false);
        if (known.length === 0) setRefusal((r) => ({ texte: messageOf(x, "Ton profil n'a pas pu être enregistré. Réessaie dans un instant."), n: (r?.n ?? 0) + 1 }));
        else announce(`Ton profil n'est pas enregistré : ${known.map((c) => errorsOf(x)[c]).join(" ")}`);
      },
    });
  };

  const err = (c: Field) => errors.champs[c];
  const described = (c: Field, help?: string) => [err(c) ? `${id}-${c}-erreur` : null, help ?? null].filter(Boolean).join(" ") || undefined;
  const error = (c: Field) =>
    err(c) ? (
      <p id={`${id}-${c}-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-alerte" data-testid={`profile-error-${c}`}>
        {err(c)}
      </p>
    ) : null;
  const classeField = (c: Field) => `${fieldClass} ${err(c) ? "border-alerte" : "border-filet-champ"}`;
  const label = "mb-1.5 block text-sm font-medium text-encre-douce";

  return (
    <div className="flex flex-col gap-6">
      <Photo p={p} />
      <form onSubmit={send} noValidate className="flex flex-col gap-6" data-testid="profile-form" aria-label="Ta fiche">
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="min-w-0">
            <label htmlFor={`${id}-first_name`} className={label}>
              Prénom
            </label>
            <input
              id={`${id}-first_name`}
              ref={(el) => {
                refs.current.set("first_name", el);
              }}
              type="text"
              value={v.first_name}
              onChange={change("first_name")}
              autoComplete="given-name"
              required
              aria-invalid={err("first_name") ? true : undefined}
              aria-describedby={described("first_name")}
              className={classeField("first_name")}
              data-testid="profile-first-name"
            />
            {error("first_name")}
          </div>
          <div className="min-w-0">
            <label htmlFor={`${id}-last_name`} className={label}>
              Nom
            </label>
            <input
              id={`${id}-last_name`}
              ref={(el) => {
                refs.current.set("last_name", el);
              }}
              type="text"
              value={v.last_name}
              onChange={change("last_name")}
              autoComplete="family-name"
              aria-invalid={err("last_name") ? true : undefined}
              aria-describedby={described("last_name")}
              className={classeField("last_name")}
              data-testid="profile-last-name"
            />
            {error("last_name")}
          </div>
        </div>

        <div className="min-w-0">
          <span id={`${id}-bio-libelle`} className={label}>
            Bio
          </span>
          <div className={`rounded-xl border bg-white p-2 ${err("bio") ? "border-alerte" : "border-filet-champ"}`} data-testid="profile-bio">
            <RichEditor
              ref={editor}
              id={`${id}-bio`}
              label="Bio"
              labelledBy={`${id}-bio-libelle`}
              describedBy={described("bio")}
              invalid={!!err("bio")}
              placeholder="Présente-toi en quelques mots..."
              initial={p.bio_html}
              minimal
              hauteur="min-h-28"
              onChange={(html) => {
                bio.current = html;
                setSaved(false);
              }}
            />
          </div>
          {error("bio")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-email`} className={label}>
            Adresse e-mail
          </label>
          <input
            id={`${id}-email`}
            ref={(el) => {
              refs.current.set("email", el);
            }}
            type="email"
            value={v.email}
            onChange={change("email")}
            autoComplete="email"
            required
            aria-invalid={err("email") ? true : undefined}
            aria-describedby={described("email")}
            className={classeField("email")}
            data-testid="profile-email"
          />
          {error("email")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-phone`} className={label}>
            Téléphone
          </label>
          <input
            id={`${id}-phone`}
            ref={(el) => {
              refs.current.set("phone", el);
            }}
            type="tel"
            value={v.phone}
            onChange={change("phone")}
            autoComplete="tel"
            placeholder="+32 xxx xx xx xx"
            aria-invalid={err("phone") ? true : undefined}
            aria-describedby={described("phone")}
            className={classeField("phone")}
            data-testid="profile-phone"
          />
          {error("phone")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-city`} className={label}>
            Localisation
          </label>
          <input
            id={`${id}-city`}
            ref={(el) => {
              refs.current.set("city", el);
            }}
            type="text"
            value={v.city}
            onChange={change("city")}
            autoComplete="address-level2"
            placeholder="Bruxelles, Namur, Liège..."
            aria-invalid={err("city") ? true : undefined}
            aria-describedby={described("city", `${id}-city-aide`)}
            className={classeField("city")}
            data-testid="profile-city"
          />
          {error("city")}
          {p.located && v.city === (p.city ?? "") && (
            <p className="m-0 mt-2 inline-flex items-center gap-2 rounded-full bg-tuile-lavande px-3 py-1 text-sm font-medium text-prune" data-testid="geocode-saved">
              <span aria-hidden="true" className="h-2 w-2 rounded-full bg-encre" />
              Position enregistrée
            </p>
          )}
          <p id={`${id}-city-aide`} className="m-0 mt-1.5 text-xs text-texte-discret">
            Ta ville te place sur la carte de l'annuaire, toute seule, dès que tu enregistres.
          </p>
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-linkedin_url`} className={label}>
            Profil LinkedIn
          </label>
          <input
            id={`${id}-linkedin_url`}
            ref={(el) => {
              refs.current.set("linkedin_url", el);
            }}
            type="url"
            inputMode="url"
            value={v.linkedin_url}
            onChange={change("linkedin_url")}
            placeholder="https://www.linkedin.com/in/…"
            aria-invalid={err("linkedin_url") ? true : undefined}
            aria-describedby={described("linkedin_url", `${id}-linkedin-aide`)}
            className={classeField("linkedin_url")}
            data-testid="profile-linkedin"
          />
          {error("linkedin_url")}
          <p id={`${id}-linkedin-aide`} className="m-0 mt-1.5 text-xs text-texte-discret">
            Il apparaît sur ta fiche de l'annuaire.
          </p>
        </div>

        <Skills
          id={id}
          valeurs={skills}
          onChange={(c) => {
            setSkills(c);
            setSaved(false);
          }}
          erreur={err("expertise")}
          fieldRef={(el) => refs.current.set("expertise", el)}
        />

        {refusal && (
          <p key={refusal.n} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="profile-refus">
            {refusal.texte}
          </p>
        )}
        <Review texte={announcement} visible={okReview} testId="profile-annonce" />
        <div>
          <button type="submit" aria-disabled={save.isPending || undefined} className={fullButtonClass} data-testid="profile-submit">
            {saved && (
              <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M20 6 9 17l-5-5" />
              </svg>
            )}
            {save.isPending ? "Enregistrement..." : saved ? "Enregistré !" : "Enregistrer"}
          </button>
        </div>
      </form>
    </div>
  );
}

// `my-semisto-tags` : des compétences libres, ajoutées par Entrée (ou le
// bouton), retirées une à une ; le focus ne se perd jamais sous le doigt.
function Skills({
  id,
  valeurs: values,
  onChange,
  erreur: error,
  fieldRef,
}: {
  id: string;
  valeurs: string[];
  onChange: (v: string[]) => void;
  erreur?: string;
  fieldRef: (el: HTMLInputElement | null) => void;
}) {
  const [input, setInput] = useState("");
  const field_ = useRef<HTMLInputElement | null>(null);
  const [announcement, announce] = useAnnouncer();
  const add = () => {
    const t = input.trim();
    if (!t) return;
    if (!values.some((x) => x.toLowerCase() === t.toLowerCase())) {
      onChange([...values, t]);
      announce(`Compétence ajoutée : ${t}.`);
    } else announce(`« ${t} » est déjà dans tes compétences.`);
    setInput("");
  };
  const remove = (i: number) => {
    const t = values[i]!;
    onChange(values.filter((_, j) => j !== i));
    announce(`Compétence retirée : ${t}.`);
    field_.current?.focus();
  };
  const key = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Enter" || e.key === ",") {
      e.preventDefault();
      add();
    }
  };
  return (
    <div className="min-w-0">
      <label htmlFor={`${id}-expertise`} className="mb-1.5 block text-sm font-medium text-encre-douce">
        Compétences
      </label>
      {values.length > 0 && (
        <ul className="m-0 mb-2 flex list-none flex-wrap gap-2 p-0" data-testid="expertise-tags" aria-label="Tes compétences">
          {values.map((c, i) => (
            <li key={c} className="inline-flex min-w-0 max-w-full items-center gap-1 rounded-full bg-tuile-lavande pl-3 text-sm font-medium text-encre">
              <span className="min-w-0 [overflow-wrap:anywhere]">{c}</span>
              <button
                type="button"
                onClick={() => remove(i)}
                aria-label={`Retirer ${c}`}
                className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full hover:bg-tuile-lavande ${focus}`}
              >
                <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round">
                  <path d="M18 6 6 18M6 6l12 12" />
                </svg>
              </button>
            </li>
          ))}
        </ul>
      )}
      <div className="flex min-w-0 gap-2">
        <input
          id={`${id}-expertise`}
          ref={(el) => {
            field_.current = el;
            fieldRef(el);
          }}
          type="text"
          value={input}
          maxLength={80}
          onChange={(e) => setInput(e.target.value)}
          onKeyDown={key}
          placeholder="Ajoute une compétence et appuie sur Entrée..."
          aria-invalid={error ? true : undefined}
          aria-describedby={[error ? `${id}-expertise-erreur` : null, `${id}-expertise-aide`].filter(Boolean).join(" ")}
          className={`${fieldClass} min-w-0 flex-1 ${error ? "border-alerte" : "border-filet-champ"}`}
          data-testid="profile-expertise"
        />
        <button type="button" onClick={add} className={`${lightButtonClass} flex-none`}>
          Ajouter
        </button>
      </div>
      {error && (
        <p id={`${id}-expertise-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-alerte">
          {error}
        </p>
      )}
      <p id={`${id}-expertise-aide`} className="m-0 mt-1.5 text-xs text-texte-discret">
        Ex : greffe de fruitiers, permaculture, design, animation...
      </p>
      <p role="status" className="sr-only">
        {announcement}
      </p>
    </div>
  );
}

// La photo : elle part dès qu'on la choisit (envoi direct, puis son
// `signed_id`), et se supprime après une confirmation dans la page.
function Photo({ p }: { p: MemberProfile }) {
  const save = useUpdateProfile();
  const destroy = useRemoveProfileAvatar();
  const [sending, setSending] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  const fileId = useId();
  const fileRef = useRef<HTMLInputElement>(null);
  const deleteRef = useRef<HTMLButtonElement>(null);
  const renderDelete = useRef(false);
  const busy = sending || save.isPending || destroy.isPending;

  useEffect(() => {
    if (confirm || !renderDelete.current) return;
    renderDelete.current = false;
    deleteRef.current?.focus();
  }, [confirm]);

  const refuse = (text: string) => setRefusal((r) => ({ texte: text, n: (r?.n ?? 0) + 1 }));

  const choose = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file || busy) return;
    if (!TYPES_PHOTO.includes(file.type)) return refuse("Choisis une image PNG, JPEG, WebP ou GIF.");
    if (file.size > PHOTO_MAX) return refuse("Cette image dépasse 5 Mo. Choisis-en une plus légère.");
    setRefusal(null);
    setSending(true);
    announce("Envoi de ta photo…");
    try {
      const sign = await sendFile(file, { hubId: null, usage: "member_avatar" });
      const r = await save.mutateAsync({ avatar: sign });
      // La photo peut achever la quête de bienvenue : le badge se dit alors.
      announce(r.badge_won ? `Ta photo est à jour. ${r.notice}` : "Ta photo est à jour.");
    } catch (x) {
      refuse(messageOf(x, "Ta photo n'a pas pu être envoyée. Réessaie dans un instant."));
    } finally {
      setSending(false);
    }
  };

  const remove = () =>
    destroy.mutate(undefined, {
      onSuccess: () => {
        setConfirm(false);
        announce("Ta photo est supprimée : tes initiales s'affichent à sa place.");
        // Le bouton disparaît avec la photo : le focus va au choix d'une image.
        fileRef.current?.focus();
      },
      onError: (x) => refuse(messageOf(x, "Ta photo n'a pas pu être supprimée. Réessaie dans un instant.")),
    });

  return (
    <section aria-label="Ta photo" className="flex min-w-0 flex-col gap-2" data-testid="profile-photo">
      <div className="flex min-w-0 flex-wrap items-center gap-4">
        <span
          className="relative inline-flex h-20 w-20 flex-none items-center justify-center overflow-hidden rounded-full text-2xl font-semibold text-white"
          style={{ background: p.avatar.color }}
          data-testid="avatar"
        >
          {p.avatar.url ? <img src={p.avatar.url} alt="Ta photo de profil" className="h-full w-full object-cover" /> : <span aria-hidden="true">{p.avatar.initials}</span>}
        </span>
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          {/* Le vrai champ fichier, visuellement caché, garde le focus et le clavier ; son libellé fait le bouton. */}
          <input
            ref={fileRef}
            id={fileId}
            type="file"
            accept={TYPES_PHOTO.join(",")}
            onChange={(e) => void choose(e)}
            aria-disabled={busy || undefined}
            className="peer sr-only"
            data-testid="profile-avatar-file"
          />
          <label htmlFor={fileId} className={`${lightButtonClass} cursor-pointer peer-focus-visible:outline-2 peer-focus-visible:outline-prune`}>
            {sending || save.isPending ? "Envoi…" : "Changer la photo"}
          </label>
          {p.avatar.url && !confirm && (
            <button
              ref={deleteRef}
              type="button"
              onClick={() => setConfirm(true)}
              aria-disabled={busy || undefined}
              className={`${lightButtonClass} text-alerte`}
              data-testid="profile-avatar-remove"
            >
              Supprimer
            </button>
          )}
        </div>
      </div>
      {confirm && (
        <ConfirmationOnline
          texte="Supprimer ta photo de profil ?"
          libelle="Supprimer la photo"
          danger
          envoi={destroy.isPending}
          onConfirm={remove}
          onCancel={() => {
            renderDelete.current = true;
            setConfirm(false);
          }}
          testId="profile-avatar-confirm"
        />
      )}
      <p className="m-0 text-xs text-texte-discret">PNG, JPEG, WebP ou GIF, 5 Mo maximum. Sans photo, tes initiales s'affichent.</p>
      {refusal && (
        <p key={refusal.n} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="profile-avatar-error">
          {refusal.texte}
        </p>
      )}
      <Review texte={announcement} testId="profile-photo-annonce" />
    </section>
  );
}
