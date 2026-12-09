import { useEffect, useId, useRef, useState, type ChangeEvent, type FormEvent, type KeyboardEvent } from "react";
import { ApiError } from "../../api/client";
import { Echec, echecInitial } from "../../ui/Echec";
import { envoyerFichier } from "../../api/envoiDirect";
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
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Avis, EnteteProfil, Interrupteur, boutonClair, boutonPlein, champ, erreursDe, focus, messageDe, refusMembre } from "./ProfilCommun";

// « Mon profil » de l'Espace Membre v2, d'après la v1 /my/profile
// (`my_semisto/profile/show` et ses contrôleurs Stimulus) : la visibilité dans
// l'annuaire, le stage au Design Labs (pour une personne invitée), son prénom
// dans « Qui a semé » (membre de l'association), puis la fiche : photo, prénom
// et nom, bio (gras et italique), e-mail, téléphone, ville (la position se
// calcule à l'enregistrement), LinkedIn, compétences. La page v1 du profil reste
// servie : la photo se dépose par un envoi direct, que la session du portail
// (sans compte d'équipe) ne peut pas réserver.

const TYPES_PHOTO = ["image/png", "image/jpeg", "image/webp", "image/gif"];
const PHOTO_MAX = 5 * 1024 * 1024;

type Champ = "first_name" | "last_name" | "bio" | "email" | "phone" | "city" | "linkedin_url" | "expertise";
const ORDRE: Champ[] = ["first_name", "last_name", "bio", "email", "phone", "city", "linkedin_url", "expertise"];

export function MonProfil() {
  const requete = useMemberProfile();
  const h1 = useRef<HTMLHeadingElement>(null);
  const p = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(p ? "mon-profil" : echec ? "mon-profil-echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-xl flex-col gap-6 pb-10" data-testid="mon-profil">
      <div>
        <EnteteProfil h1={h1} courant="profile" carte={p?.asbl_member ?? false} />
      </div>
      {echec ? (
        (refusMembre(code, "Ton profil vit dans l'Espace Membre, réservé aux membres de l'association.") ?? (
          <Echec quoi="ton profil" requete={requete} testId="profile-echec" />
        ))
      ) : !p ? (
        <p role="status" className="m-0 text-loam-600">
          Chargement de ton profil…
        </p>
      ) : (
        <>
          <Visibilite p={p} />
          {p.internship && <Stage stage={p.internship} />}
          {p.heroes && <Heroes heroes={p.heroes} />}
          <Fiche key={p.id} p={p} />
        </>
      )}
    </div>
  );
}

// Un geste d'interrupteur : il se dit (ou dit son refus) dans une région à lui.
function useGesteDit() {
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const dire = (notice: string) => {
    setRefus(null);
    annoncer(notice);
  };
  const refuser = (e: unknown, defaut: string) => setRefus((r) => ({ texte: messageDe(e, defaut), n: (r?.n ?? 0) + 1 }));
  const zone = (
    <>
      <Avis texte={annonce} />
      {refus && (
        <p key={refus.n} role="alert" className="m-0 mt-3 text-sm font-semibold text-danger-700">
          {refus.texte}
        </p>
      )}
    </>
  );
  return { dire, refuser, zone };
}

function IconeLivre() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M4 19.5v-15A2.5 2.5 0 0 1 6.5 2H20v20H6.5a2.5 2.5 0 0 1 0-5H20" />
      <circle cx="12" cy="8" r="2" />
      <path d="M15 13a3 3 0 1 0-6 0" />
    </svg>
  );
}

function IconeEtincelle() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 3l1.9 5.1L19 10l-5.1 1.9L12 17l-1.9-5.1L5 10l5.1-1.9z" />
    </svg>
  );
}

function IconeArbre() {
  return (
    <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M12 22v-7M12 15l-4-4M12 13l4-4" />
      <path d="M7 15a5 5 0 1 1 1.2-9.9A5 5 0 0 1 17 7a4 4 0 0 1 0 8z" />
    </svg>
  );
}

function Visibilite({ p }: { p: MemberProfile }) {
  const geste = useDirectoryVisibility();
  const { dire, refuser, zone } = useGesteDit();
  // Comme la v1, l'interrupteur bascule tout de suite et dit « Enregistrement… » ;
  // un refus le remet où il était.
  const [voulu, setVoulu] = useState<boolean | null>(null);
  const actif = voulu ?? p.visible_in_directory;
  return (
    <Interrupteur
      titre="Visible dans l'annuaire"
      etat={geste.isPending ? "Enregistrement…" : actif ? "Ton profil apparaît dans l'annuaire Semisto" : "Ton profil n'est pas visible dans l'annuaire"}
      actif={actif}
      occupe={geste.isPending}
      onBasculer={() => {
        setVoulu(!actif);
        geste.mutate(!actif, {
          onSuccess: (r) => dire(r.notice),
          onError: (e) => refuser(e, "Ta visibilité n'a pas pu changer. Réessaie dans un instant."),
          onSettled: () => setVoulu(null),
        });
      }}
      icone={<IconeLivre />}
      testId="visibility"
    >
      {zone}
    </Interrupteur>
  );
}

function Stage({ stage }: { stage: NonNullable<MemberProfile["internship"]> }) {
  const geste = useInternship();
  const { dire, refuser, zone } = useGesteDit();
  return (
    <Interrupteur
      titre="Stage au Design Labs"
      etat={stage.status}
      actif={stage.available}
      occupe={geste.isPending}
      onBasculer={() =>
        geste.mutate(!stage.available, {
          onSuccess: (r) => dire(r.notice),
          onError: (e) => refuser(e, "Ta disponibilité n'a pas pu changer. Réessaie dans un instant."),
        })
      }
      icone={<IconeEtincelle />}
      testId="internship"
    >
      <p className="m-0 mt-3 text-sm text-loam-700">
        L'équipe du Design Labs voit alors ta présentation, tes coordonnées et ta localisation sur sa carte des stagiaires. Tu peux retirer ta
        disponibilité à tout moment.
      </p>
      {stage.location_missing && (
        <p className="m-0 mt-2 text-sm font-semibold text-danger-700" data-testid="internship-location-missing">
          Ta localisation est obligatoire pour te rendre disponible. Indique ta ville ci-dessous et enregistre ton profil.
        </p>
      )}
      {zone}
    </Interrupteur>
  );
}

function Heroes({ heroes }: { heroes: NonNullable<MemberProfile["heroes"]> }) {
  const geste = useHeroesShown();
  const { dire, refuser, zone } = useGesteDit();
  return (
    <Interrupteur
      titre="Mon prénom dans « Qui a semé »"
      etat={heroes.status}
      actif={heroes.shown}
      occupe={geste.isPending}
      onBasculer={() =>
        geste.mutate(!heroes.shown, {
          onSuccess: (r) => dire(r.notice),
          onError: (e) => refuser(e, "Ce choix n'a pas pu changer. Réessaie dans un instant."),
        })
      }
      icone={<IconeArbre />}
      testId="heroes"
    >
      {zone}
    </Interrupteur>
  );
}

type Valeurs = { first_name: string; last_name: string; email: string; phone: string; city: string; linkedin_url: string };
const valeursDe = (p: MemberProfile): Valeurs => ({
  first_name: p.first_name ?? "",
  last_name: p.last_name ?? "",
  email: p.email,
  phone: p.phone ?? "",
  city: p.city ?? "",
  linkedin_url: p.linkedin_url ?? "",
});

function Fiche({ p }: { p: MemberProfile }) {
  const enregistrer = useUpdateProfile();
  const [v, setV] = useState<Valeurs>(() => valeursDe(p));
  const [competences, setCompetences] = useState<string[]>(p.expertise);
  const bio = useRef<string>(p.bio_html);
  const editeur = useRef<EditeurHandle>(null);
  const [erreurs, setErreurs] = useState<{ champs: Partial<Record<Champ, string>>; n: number }>({ champs: {}, n: 0 });
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const [annonce, annoncer] = useAnnouncer();
  const [enregistre, setEnregistre] = useState(false);
  // L'avis d'un enregistrement réussi se voit (le flash de la v1) ; un refus,
  // déjà écrit sous ses champs, ne fait que se dire.
  const [avisOk, setAvisOk] = useState(false);
  const refs = useRef(new Map<Champ, HTMLElement | null>());
  const id = useId();

  // La première erreur prend le focus, à chaque refus.
  useEffect(() => {
    if (erreurs.n === 0) return;
    const premier = ORDRE.find((c) => erreurs.champs[c]);
    if (premier === "bio") editeur.current?.focus();
    else if (premier) refs.current.get(premier)?.focus();
  }, [erreurs]);

  useEffect(() => {
    if (!enregistre) return;
    const t = window.setTimeout(() => setEnregistre(false), 2500);
    return () => window.clearTimeout(t);
  }, [enregistre]);

  const changer = (cle: keyof Valeurs) => (e: ChangeEvent<HTMLInputElement>) => {
    setV((x) => ({ ...x, [cle]: e.target.value }));
    setEnregistre(false);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending) return;
    const changes: ProfileChanges = { ...v, bio: bio.current, expertise: competences };
    setRefus(null);
    enregistrer.mutate(changes, {
      onSuccess: (r) => {
        setErreurs({ champs: {}, n: 0 });
        setV(valeursDe(r.member_profile));
        setCompetences(r.member_profile.expertise);
        setEnregistre(true);
        setAvisOk(true);
        annoncer(r.notice);
      },
      onError: (x) => {
        const champs = erreursDe(x) as Partial<Record<Champ, string>>;
        const connus = ORDRE.filter((c) => champs[c]);
        setErreurs((er) => ({ champs, n: er.n + 1 }));
        setAvisOk(false);
        if (connus.length === 0) setRefus((r) => ({ texte: messageDe(x, "Ton profil n'a pas pu être enregistré. Réessaie dans un instant."), n: (r?.n ?? 0) + 1 }));
        else annoncer(`Ton profil n'est pas enregistré : ${connus.map((c) => erreursDe(x)[c]).join(" ")}`);
      },
    });
  };

  const err = (c: Champ) => erreurs.champs[c];
  const decrit = (c: Champ, aide?: string) => [err(c) ? `${id}-${c}-erreur` : null, aide ?? null].filter(Boolean).join(" ") || undefined;
  const erreur = (c: Champ) =>
    err(c) ? (
      <p id={`${id}-${c}-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-danger-700" data-testid={`profile-error-${c}`}>
        {err(c)}
      </p>
    ) : null;
  const classeChamp = (c: Champ) => `${champ} ${err(c) ? "border-danger-600" : "border-loam-200"}`;
  const libelle = "mb-1.5 block text-sm font-medium text-loam-700";

  return (
    <div className="flex flex-col gap-6">
      <Photo p={p} />
      <form onSubmit={envoyer} noValidate className="flex flex-col gap-6" data-testid="profile-form" aria-label="Ta fiche">
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="min-w-0">
            <label htmlFor={`${id}-first_name`} className={libelle}>
              Prénom
            </label>
            <input
              id={`${id}-first_name`}
              ref={(el) => {
                refs.current.set("first_name", el);
              }}
              type="text"
              value={v.first_name}
              onChange={changer("first_name")}
              autoComplete="given-name"
              required
              aria-invalid={err("first_name") ? true : undefined}
              aria-describedby={decrit("first_name")}
              className={classeChamp("first_name")}
              data-testid="profile-first-name"
            />
            {erreur("first_name")}
          </div>
          <div className="min-w-0">
            <label htmlFor={`${id}-last_name`} className={libelle}>
              Nom
            </label>
            <input
              id={`${id}-last_name`}
              ref={(el) => {
                refs.current.set("last_name", el);
              }}
              type="text"
              value={v.last_name}
              onChange={changer("last_name")}
              autoComplete="family-name"
              aria-invalid={err("last_name") ? true : undefined}
              aria-describedby={decrit("last_name")}
              className={classeChamp("last_name")}
              data-testid="profile-last-name"
            />
            {erreur("last_name")}
          </div>
        </div>

        <div className="min-w-0">
          <span id={`${id}-bio-libelle`} className={libelle}>
            Bio
          </span>
          <div className={`rounded-xl border bg-white p-2 ${err("bio") ? "border-danger-600" : "border-loam-200"}`} data-testid="profile-bio">
            <EditeurRiche
              ref={editeur}
              id={`${id}-bio`}
              label="Bio"
              labelledBy={`${id}-bio-libelle`}
              describedBy={decrit("bio")}
              invalid={!!err("bio")}
              placeholder="Présente-toi en quelques mots..."
              initial={p.bio_html}
              minimal
              hauteur="min-h-28"
              onChange={(html) => {
                bio.current = html;
                setEnregistre(false);
              }}
            />
          </div>
          {erreur("bio")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-email`} className={libelle}>
            Adresse e-mail
          </label>
          <input
            id={`${id}-email`}
            ref={(el) => {
              refs.current.set("email", el);
            }}
            type="email"
            value={v.email}
            onChange={changer("email")}
            autoComplete="email"
            required
            aria-invalid={err("email") ? true : undefined}
            aria-describedby={decrit("email")}
            className={classeChamp("email")}
            data-testid="profile-email"
          />
          {erreur("email")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-phone`} className={libelle}>
            Téléphone
          </label>
          <input
            id={`${id}-phone`}
            ref={(el) => {
              refs.current.set("phone", el);
            }}
            type="tel"
            value={v.phone}
            onChange={changer("phone")}
            autoComplete="tel"
            placeholder="+32 xxx xx xx xx"
            aria-invalid={err("phone") ? true : undefined}
            aria-describedby={decrit("phone")}
            className={classeChamp("phone")}
            data-testid="profile-phone"
          />
          {erreur("phone")}
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-city`} className={libelle}>
            Localisation
          </label>
          <input
            id={`${id}-city`}
            ref={(el) => {
              refs.current.set("city", el);
            }}
            type="text"
            value={v.city}
            onChange={changer("city")}
            autoComplete="address-level2"
            placeholder="Bruxelles, Namur, Liège..."
            aria-invalid={err("city") ? true : undefined}
            aria-describedby={decrit("city", `${id}-city-aide`)}
            className={classeChamp("city")}
            data-testid="profile-city"
          />
          {erreur("city")}
          {p.located && v.city === (p.city ?? "") && (
            <p className="m-0 mt-2 inline-flex items-center gap-2 rounded-full bg-brand-50 px-3 py-1 text-sm font-medium text-brand-700" data-testid="geocode-saved">
              <span aria-hidden="true" className="h-2 w-2 rounded-full bg-brand-600" />
              Position enregistrée
            </p>
          )}
          <p id={`${id}-city-aide`} className="m-0 mt-1.5 text-xs text-loam-600">
            Ta ville te place sur la carte de l'annuaire, toute seule, dès que tu enregistres.
          </p>
        </div>

        <div className="min-w-0">
          <label htmlFor={`${id}-linkedin_url`} className={libelle}>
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
            onChange={changer("linkedin_url")}
            placeholder="https://www.linkedin.com/in/…"
            aria-invalid={err("linkedin_url") ? true : undefined}
            aria-describedby={decrit("linkedin_url", `${id}-linkedin-aide`)}
            className={classeChamp("linkedin_url")}
            data-testid="profile-linkedin"
          />
          {erreur("linkedin_url")}
          <p id={`${id}-linkedin-aide`} className="m-0 mt-1.5 text-xs text-loam-600">
            Il apparaît sur ta fiche de l'annuaire.
          </p>
        </div>

        <Competences
          id={id}
          valeurs={competences}
          onChange={(c) => {
            setCompetences(c);
            setEnregistre(false);
          }}
          erreur={err("expertise")}
          champRef={(el) => refs.current.set("expertise", el)}
        />

        {refus && (
          <p key={refus.n} role="alert" className="m-0 text-sm font-semibold text-danger-700" data-testid="profile-refus">
            {refus.texte}
          </p>
        )}
        <Avis texte={annonce} visible={avisOk} testId="profile-annonce" />
        <div>
          <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={boutonPlein} data-testid="profile-submit">
            {enregistre && (
              <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M20 6 9 17l-5-5" />
              </svg>
            )}
            {enregistrer.isPending ? "Enregistrement..." : enregistre ? "Enregistré !" : "Enregistrer"}
          </button>
        </div>
      </form>
    </div>
  );
}

// `my-semisto-tags` : des compétences libres, ajoutées par Entrée (ou le
// bouton), retirées une à une ; le focus ne se perd jamais sous le doigt.
function Competences({
  id,
  valeurs,
  onChange,
  erreur,
  champRef,
}: {
  id: string;
  valeurs: string[];
  onChange: (v: string[]) => void;
  erreur?: string;
  champRef: (el: HTMLInputElement | null) => void;
}) {
  const [saisie, setSaisie] = useState("");
  const champ_ = useRef<HTMLInputElement | null>(null);
  const [annonce, annoncer] = useAnnouncer();
  const ajouter = () => {
    const t = saisie.trim();
    if (!t) return;
    if (!valeurs.some((x) => x.toLowerCase() === t.toLowerCase())) {
      onChange([...valeurs, t]);
      annoncer(`Compétence ajoutée : ${t}.`);
    } else annoncer(`« ${t} » est déjà dans tes compétences.`);
    setSaisie("");
  };
  const retirer = (i: number) => {
    const t = valeurs[i]!;
    onChange(valeurs.filter((_, j) => j !== i));
    annoncer(`Compétence retirée : ${t}.`);
    champ_.current?.focus();
  };
  const touche = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Enter" || e.key === ",") {
      e.preventDefault();
      ajouter();
    }
  };
  return (
    <div className="min-w-0">
      <label htmlFor={`${id}-expertise`} className="mb-1.5 block text-sm font-medium text-loam-700">
        Compétences
      </label>
      {valeurs.length > 0 && (
        <ul className="m-0 mb-2 flex list-none flex-wrap gap-2 p-0" data-testid="expertise-tags" aria-label="Tes compétences">
          {valeurs.map((c, i) => (
            <li key={c} className="inline-flex min-w-0 max-w-full items-center gap-1 rounded-full bg-brand-50 pl-3 text-sm font-medium text-brand-800">
              <span className="min-w-0 [overflow-wrap:anywhere]">{c}</span>
              <button
                type="button"
                onClick={() => retirer(i)}
                aria-label={`Retirer ${c}`}
                className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full hover:bg-brand-100 ${focus}`}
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
            champ_.current = el;
            champRef(el);
          }}
          type="text"
          value={saisie}
          maxLength={80}
          onChange={(e) => setSaisie(e.target.value)}
          onKeyDown={touche}
          placeholder="Ajoute une compétence et appuie sur Entrée..."
          aria-invalid={erreur ? true : undefined}
          aria-describedby={[erreur ? `${id}-expertise-erreur` : null, `${id}-expertise-aide`].filter(Boolean).join(" ")}
          className={`${champ} min-w-0 flex-1 ${erreur ? "border-danger-600" : "border-loam-200"}`}
          data-testid="profile-expertise"
        />
        <button type="button" onClick={ajouter} className={`${boutonClair} flex-none`}>
          Ajouter
        </button>
      </div>
      {erreur && (
        <p id={`${id}-expertise-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-danger-700">
          {erreur}
        </p>
      )}
      <p id={`${id}-expertise-aide`} className="m-0 mt-1.5 text-xs text-loam-600">
        Ex : greffe de fruitiers, permaculture, design, animation...
      </p>
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </div>
  );
}

// La photo : elle part dès qu'on la choisit (envoi direct, puis son
// `signed_id`), et se supprime après une confirmation dans la page.
function Photo({ p }: { p: MemberProfile }) {
  const enregistrer = useUpdateProfile();
  const supprimer = useRemoveProfileAvatar();
  const [envoi, setEnvoi] = useState(false);
  const [confirmer, setConfirmer] = useState(false);
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const idFichier = useId();
  const fichierRef = useRef<HTMLInputElement>(null);
  const supprimerRef = useRef<HTMLButtonElement>(null);
  const rendreSupprimer = useRef(false);
  const occupe = envoi || enregistrer.isPending || supprimer.isPending;

  useEffect(() => {
    if (confirmer || !rendreSupprimer.current) return;
    rendreSupprimer.current = false;
    supprimerRef.current?.focus();
  }, [confirmer]);

  const refuser = (texte: string) => setRefus((r) => ({ texte, n: (r?.n ?? 0) + 1 }));

  const choisir = async (e: ChangeEvent<HTMLInputElement>) => {
    const fichier = e.target.files?.[0];
    e.target.value = "";
    if (!fichier || occupe) return;
    if (!TYPES_PHOTO.includes(fichier.type)) return refuser("Choisis une image PNG, JPEG, WebP ou GIF.");
    if (fichier.size > PHOTO_MAX) return refuser("Cette image dépasse 5 Mo. Choisis-en une plus légère.");
    setRefus(null);
    setEnvoi(true);
    annoncer("Envoi de ta photo…");
    try {
      const signe = await envoyerFichier(fichier, { hubId: null, usage: "member_avatar" });
      const r = await enregistrer.mutateAsync({ avatar: signe });
      // La photo peut achever la quête de bienvenue : le badge se dit alors.
      annoncer(r.badge_won ? `Ta photo est à jour. ${r.notice}` : "Ta photo est à jour.");
    } catch (x) {
      refuser(messageDe(x, "Ta photo n'a pas pu être envoyée. Réessaie dans un instant."));
    } finally {
      setEnvoi(false);
    }
  };

  const retirer = () =>
    supprimer.mutate(undefined, {
      onSuccess: () => {
        setConfirmer(false);
        annoncer("Ta photo est supprimée : tes initiales s'affichent à sa place.");
        // Le bouton disparaît avec la photo : le focus va au choix d'une image.
        fichierRef.current?.focus();
      },
      onError: (x) => refuser(messageDe(x, "Ta photo n'a pas pu être supprimée. Réessaie dans un instant.")),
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
            ref={fichierRef}
            id={idFichier}
            type="file"
            accept={TYPES_PHOTO.join(",")}
            onChange={(e) => void choisir(e)}
            aria-disabled={occupe || undefined}
            className="peer sr-only"
            data-testid="profile-avatar-file"
          />
          <label htmlFor={idFichier} className={`${boutonClair} cursor-pointer peer-focus-visible:outline-2 peer-focus-visible:outline-brand-600`}>
            {envoi || enregistrer.isPending ? "Envoi…" : "Changer la photo"}
          </label>
          {p.avatar.url && !confirmer && (
            <button
              ref={supprimerRef}
              type="button"
              onClick={() => setConfirmer(true)}
              aria-disabled={occupe || undefined}
              className={`${boutonClair} text-danger-700`}
              data-testid="profile-avatar-remove"
            >
              Supprimer
            </button>
          )}
        </div>
      </div>
      {confirmer && (
        <ConfirmationEnLigne
          texte="Supprimer ta photo de profil ?"
          libelle="Supprimer la photo"
          danger
          envoi={supprimer.isPending}
          onConfirmer={retirer}
          onAnnuler={() => {
            rendreSupprimer.current = true;
            setConfirmer(false);
          }}
          testId="profile-avatar-confirm"
        />
      )}
      <p className="m-0 text-xs text-loam-600">PNG, JPEG, WebP ou GIF, 5 Mo maximum. Sans photo, tes initiales s'affichent.</p>
      {refus && (
        <p key={refus.n} role="alert" className="m-0 text-sm font-semibold text-danger-700" data-testid="profile-avatar-error">
          {refus.texte}
        </p>
      )}
      <Avis texte={annonce} testId="profile-photo-annonce" />
    </section>
  );
}
