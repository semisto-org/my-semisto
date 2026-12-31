import { useEffect, useId, useMemo, useRef, useState, type FormEvent } from "react";
import { useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import {
  useAllocate,
  useToggleLens,
  useChangeRole,
  useInvite,
  useConnectionLink,
  useSetAvatar,
  usePeopleSettings,
  useRemoveAvatar,
  useRemovePerson,
  type Lens,
  type Person,
  type AllocatableProject,
  type ProjectsAccess,
  useSetProjectsAccess,
} from "../../api/hubSettingsScreens";
import { initial } from "../../ui/Avatar";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, useHubAdmin } from "./SettingsLayout";

// C0: the projects level of a person, as the screen names it.
const PROJECTS_ACCESS_LABELS: Record<ProjectsAccess, string> = { own: "Ses projets", all: "Tous les projets" };

// « Personnes et rôles » des Réglages du hub, d'après l'écran v1
// `/hub_settings/people` (qui redirige ici, comme l'étape `invitation_assignments/new` vers `?assign=`) : la liste des personnes du hub (nom, adresse de
// connexion, dernière visite), leur rôle, leurs lentilles, et par personne le
// lien de connexion, l'avatar et le retrait du hub. Puis l'invitation de
// plusieurs personnes avec un mot d'accompagnement, suivie de l'étape « Et
// maintenant, dans quels projets ? ». Réservé aux admins du hub.

const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

const ERROR_MESSAGES: Record<string, string> = {
  last_admin: "Le hub garde au moins un·e admin : nomme quelqu'un d'autre avant.",
};
const errorMessage = (x: unknown, defaultValue: string) => (x instanceof ApiError && ERROR_MESSAGES[x.code]) || defaultValue;

export function People() {
  const admin = useHubAdmin();
  const query = usePeopleSettings(admin === true);
  const h1 = useRef<HTMLHeadingElement>(null);
  const [announcement, setAnnouncement] = useState("");
  const [search, setSearch] = useState("");
  // Après un retrait, le focus va à la ligne qui prend sa place (ou au titre de
  // la liste), une fois la liste relue sans la personne.
  const [removed, setRemoved] = useState<{ id: number; index: number; n: number } | null>(null);
  const focusSet = useRef(0);
  const [, setParams] = useSearchParams();
  const d = query.data;

  const visible = useMemo(() => {
    const q = withoutAccents(search.trim());
    if (!d) return [];
    return q ? d.people.filter((p) => withoutAccents(`${p.name} ${p.email}`).includes(q)) : d.people;
  }, [d, search]);

  useEffect(() => {
    if (!removed || !d || focusSet.current === removed.n) return;
    if (d.people.some((p) => p.membership_id === removed.id)) return;
    focusSet.current = removed.n;
    const next = visible[Math.min(removed.index, visible.length - 1)];
    const target = (next && document.getElementById(`actions-${next.membership_id}`)) ?? document.getElementById("personnes-liste");
    target?.focus();
  }, [d, removed, visible]);

  return (
    <SettingsFrame title="Personnes et rôles" screen="personnes" admin={admin} query={query} h1={h1}>
      {(data) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <section aria-labelledby="personnes-liste" className="flex flex-col gap-3">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <h2 id="personnes-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                Personnes du hub <span className="font-normal text-texte-discret">({data.people.length})</span>
              </h2>
              <div className="flex w-full min-w-0 flex-col gap-1 sm:w-72">
                <label htmlFor="personnes-recherche" className={labelClass}>
                  Chercher une personne
                </label>
                <input
                  id="personnes-recherche"
                  type="search"
                  value={search}
                  onChange={(e) => setSearch(e.target.value)}
                  placeholder="Nom ou adresse"
                  className={fieldClass}
                />
              </div>
            </div>
            <LenseNote lenses={data.lenses} />
            {visible.length === 0 ? (
              <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Personne ne correspond à « {search.trim()} ».</p>
            ) : (
              <ul className={`${cardClass} m-0 list-none divide-y divide-encre/10 p-0`}>
                {visible.map((p, index) => (
                  <Row
                    key={p.membership_id}
                    p={p}
                    lenses={data.lenses}
                    announce={setAnnouncement}
                    removed={(text) => {
                      setAnnouncement(text);
                      setRemoved((r) => ({ id: p.membership_id, index, n: (r?.n ?? 0) + 1 }));
                    }}
                    removedRole={() => h1.current?.focus()}
                    allocate={() => setParams({ assign: String(p.user_id) })}
                  />
                ))}
              </ul>
            )}
          </section>
          <Invite projects={data.projects} people={data.people} calmPeriod={data.quiet_period} announce={setAnnouncement} />
        </>
      )}
    </SettingsFrame>
  );
}

// Ce que donne une lentille, dit là où on l'attribue (v1 #1059) : seule celle
// du design en a besoin, sa portée dépasse les projets dont on est membre.
function LenseNote({ lenses }: { lenses: Lens[] }) {
  const design = lenses.find((l) => l.key === "conceptio");
  if (!design) return null;
  return (
    <p className="m-0 rounded-xl border border-encre/10 bg-fond-vide px-4 py-3 text-sm text-encre-douce">
      L'accès « {design.label} » est le droit de coordination de l'équipe design : la personne voit et coordonne tous les chantiers design du hub, même
      ceux dont elle n'est pas membre (noter la prochaine étape, faire passer une phase). Un étudiant du cursus n'en a pas besoin : son exercice s'ouvre par son
      projet.
    </p>
  );
}

// L'image de l'avatar, et ses initiales quand elle ne charge pas (fichier absent du disque : repli de la v1, #254).
function Badge({ p }: { p: Person }) {
  const [broken, setBroken] = useState(false);
  if (p.avatar_url && !broken) return <img src={p.avatar_url} alt="" onError={() => setBroken(true)} className="h-11 w-11 flex-none rounded-full object-cover" />;
  return (
    <span aria-hidden="true" className="inline-flex h-11 w-11 flex-none items-center justify-center rounded-full bg-encre text-sm font-bold text-white">
      {initial(p.name)}
    </span>
  );
}

type Confirmation = "retirer" | "avatar" | "role" | null;

function Row({
  p,
  lenses,
  announce,
  removed,
  removedRole,
  allocate,
}: {
  p: Person;
  lenses: Lens[];
  announce: (t: string) => void;
  removed: (t: string) => void;
  removedRole: () => void;
  allocate: () => void;
}) {
  const changeRole = useChangeRole();
  const setProjectsAccess = useSetProjectsAccess();
  const remove = useRemovePerson();
  const link = useConnectionLink();
  const set = useSetAvatar();
  const removeAvatar = useRemoveAvatar();
  const [menu, setMenu] = useState(false);
  const [confirm, setConfirm] = useState<Confirmation>(null);
  const [avatarSending, setAvatarSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const idMenu = useId();
  const actions = useRef<HTMLButtonElement>(null);
  const file = useRef<HTMLInputElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const busy = changeRole.isPending || setProjectsAccess.isPending || remove.isPending || link.isPending || set.isPending || removeAvatar.isPending || avatarSending;

  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  const closeMenu = (render = true) => {
    setMenu(false);
    if (render) requestAnimationFrame(() => actions.current?.focus());
  };
  const cancel = () => {
    setConfirm(null);
    requestAnimationFrame(() => actions.current?.focus());
  };

  const role = (fresh: "admin" | "member") => {
    if (busy) return;
    setError(null);
    announce("");
    // Une promesse : se retirer le rôle d'admin ferme l'écran (la ligne se démonte).
    changeRole.mutateAsync({ id: p.membership_id, role: fresh }).then(
      () => {
        setConfirm(null);
        announce(`Rôle mis à jour : ${p.name} est ${fresh === "admin" ? "admin" : "membre"}.`);
        if (p.me && fresh === "member") removedRole();
      },
      (x: unknown) => setError(`Rôle inchangé. ${errorMessage(x, "Le rôle n'a pas pu être changé. Réessaie.")}`),
    );
  };

  const changeProjectsAccess = (level: ProjectsAccess) => {
    if (busy) return;
    setError(null);
    announce("");
    setProjectsAccess.mutate(
      { id: p.membership_id, projectsAccess: level },
      {
        onSuccess: () => announce(`Projets de ${p.name} : ${PROJECTS_ACCESS_LABELS[level]}.`),
        onError: (x: unknown) => setError(`Niveau inchangé. ${errorMessage(x, "Le niveau Projets n'a pas pu être changé. Réessaie.")}`),
      },
    );
  };

  const launchRemoval = () => {
    if (busy) return;
    setError(null);
    // Une promesse et non les rappels de `mutate` : la ligne disparaît avec la
    // liste relue, et les rappels d'un composant démonté ne sont jamais appelés.
    remove.mutateAsync(p.membership_id).then(
      () => removed(`${p.name} a été retiré·e du hub.`),
      (x: unknown) => setError(`Pas retiré·e. ${errorMessage(x, "La personne n'a pas pu être retirée. Réessaie.")}`),
    );
  };

  const sendLink = () => {
    closeMenu();
    if (busy) return;
    setError(null);
    announce("");
    link.mutate(p.membership_id, {
      onSuccess: () => announce(`Lien de connexion envoyé à ${p.name}.`),
      onError: () => setError("Le lien de connexion n'est pas parti. Réessaie."),
    });
  };

  const chooseAvatar = async (f: File | undefined) => {
    if (!f) return;
    if (file.current) file.current.value = "";
    setError(null);
    announce("");
    if (!["image/png", "image/jpeg", "image/webp", "image/gif"].includes(f.type)) {
      setError("Avatar inchangé : choisis une image PNG, JPEG, WebP ou GIF.");
      return;
    }
    if (f.size > 5 * 1024 * 1024) {
      setError("Avatar inchangé : l'image dépasse 5 Mo.");
      return;
    }
    setAvatarSending(true);
    try {
      const signedId = await sendFile(f, { hubId: null });
      await set.mutateAsync({ id: p.membership_id, signedId });
      announce(`Avatar de ${p.name} mis à jour.`);
      actions.current?.focus();
    } catch {
      setError("Avatar inchangé : l'image n'a pas pu être envoyée. Réessaie.");
    } finally {
      setAvatarSending(false);
    }
  };

  const launchAvatarRemoval = () => {
    if (busy) return;
    setError(null);
    removeAvatar.mutate(p.membership_id, {
      onSuccess: () => {
        announce(`Avatar de ${p.name} retiré.`);
        cancel();
      },
      onError: () => setError("Avatar toujours là : il n'a pas pu être retiré. Réessaie."),
    });
  };

  return (
    <li className="relative flex flex-col gap-3 px-4 py-3" data-testid="personne">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <span className="flex min-w-0 flex-1 basis-56 items-center gap-3">
          <Badge p={p} />
          <span className="flex min-w-0 flex-col">
            <span className="break-words font-bold text-encre">
              {p.name}
              {p.me && <span className="font-normal text-texte-discret"> (toi)</span>}
            </span>
            <span className="break-all text-sm text-texte-discret">
              <span className="text-texte-discret">Connexion : </span>
              {p.email}
            </span>
            <span className="text-sm text-texte-discret">{p.seen}</span>
          </span>
        </span>
        <div className="flex min-w-0 flex-wrap items-end gap-x-3 gap-y-2">
          <div className="flex flex-col gap-0.5">
            <label htmlFor={`role-${p.membership_id}`} className="text-xs font-bold text-texte-discret">
              Rôle <span className="sr-only">de {p.name}</span>
            </label>
            <select
              id={`role-${p.membership_id}`}
              value={p.role}
              aria-disabled={changeRole.isPending || undefined}
              aria-describedby={p.only_admin ? `seul-admin-${p.membership_id}` : undefined}
              onChange={(e) => {
                const v = e.target.value as "admin" | "member";
                // Se retirer soi-même le rôle d'admin ferme cet écran : on le confirme.
                if (p.me && v === "member") setConfirm("role");
                else role(v);
              }}
              className={`${fieldClass} w-auto`}
            >
              <option value="member">Membre</option>
              <option value="admin">Admin</option>
            </select>
          </div>
          {/* C0 : le niveau Projets, en boutons radio comme sur la maquette. */}
          <fieldset className="m-0 flex min-w-0 flex-col gap-0.5 border-0 p-0" data-testid="projects-access" aria-disabled={setProjectsAccess.isPending || undefined}>
            <legend className="mb-0.5 p-0 text-xs font-bold text-texte-discret">
              Niveau Projets <span className="sr-only">de {p.name}</span>
            </legend>
            <div className="flex flex-wrap gap-x-3">
              {(["own", "all"] as const).map((level) => (
                <label key={level} className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
                  <input
                    type="radio"
                    name={`projects-access-${p.membership_id}`}
                    value={level}
                    checked={p.projects_access === level}
                    onChange={() => changeProjectsAccess(level)}
                    className="h-4 w-4 accent-prune"
                  />
                  {PROJECTS_ACCESS_LABELS[level]}
                </label>
              ))}
            </div>
          </fieldset>
          {/* Le menu se place par rapport à la ligne : sur téléphone, il en prend la largeur. */}
          <div
            onKeyDown={(e) => {
              if (e.key === "Escape" && menu) {
                e.stopPropagation();
                closeMenu();
              }
            }}
            onBlur={(e) => {
              if (menu && !e.currentTarget.contains(e.relatedTarget as Node | null)) setMenu(false);
            }}
          >
            <button
              ref={actions}
              id={`actions-${p.membership_id}`}
              type="button"
              aria-expanded={menu}
              aria-controls={idMenu}
              onClick={() => setMenu((m) => !m)}
              className={`${buttonClass} border border-encre/10 px-3 text-encre hover:bg-survol-liste`}
            >
              <span aria-hidden="true">···</span>
              <span className="sr-only">Actions pour {p.name}</span>
            </button>
            {menu && (
              <ul id={idMenu} className="absolute left-4 right-4 z-10 m-0 mt-1 flex list-none sm:left-auto sm:w-64 flex-col gap-0.5 rounded-xl border border-encre/10 bg-white p-1 shadow-lg">
                <li>
                  <button type="button" onClick={sendLink} className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}>
                    Envoyer un lien de connexion
                  </button>
                </li>
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      closeMenu(false);
                      allocate();
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    Mettre dans des projets
                  </button>
                </li>
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      closeMenu();
                      file.current?.click();
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    {p.avatar_url ? "Changer l'avatar" : "Ajouter un avatar"}
                  </button>
                </li>
                {p.avatar_url && (
                  <li>
                    <button
                      type="button"
                      onClick={() => {
                        closeMenu(false);
                        setConfirm("avatar");
                      }}
                      className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                    >
                      Retirer l'avatar
                    </button>
                  </li>
                )}
                <li>
                  <button
                    type="button"
                    onClick={() => {
                      closeMenu(false);
                      setConfirm("retirer");
                    }}
                    className={`flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`}
                  >
                    Retirer du hub
                  </button>
                </li>
              </ul>
            )}
            <input
              ref={file}
              type="file"
              accept="image/png,image/jpeg,image/webp,image/gif"
              tabIndex={-1}
              aria-hidden="true"
              className="sr-only"
              onChange={(e) => void chooseAvatar(e.target.files?.[0])}
            />
          </div>
        </div>
      </div>
      {p.only_admin && (
        <p id={`seul-admin-${p.membership_id}`} className="m-0 text-sm text-texte-discret">
          Seul·e admin du hub : ce rôle reste tant qu'il n'y a pas d'autre admin.
        </p>
      )}
      {avatarSending && (
        <p role="status" className="m-0 text-sm text-texte-discret">
          Envoi de l'avatar…
        </p>
      )}
      <LenseAccess membershipId={p.membership_id} name={p.name} granted={p.lenses} lenses={lenses} announce={announce} />
      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            {confirm === "retirer"
              ? `Retirer ${p.name} de ce hub ? Ses accès au hub et à ses projets sont coupés ; son compte et ce qu'elle a écrit restent.`
              : confirm === "avatar"
                ? `Retirer l'avatar de ${p.name} ? Ses initiales le remplacent.`
                : "Redevenir membre ? Tu ne pourras plus ouvrir les réglages du hub."}
          </p>
          <button
            type="button"
            onClick={confirm === "retirer" ? launchRemoval : confirm === "avatar" ? launchAvatarRemoval : () => role("member")}
            aria-disabled={busy || undefined}
            className={`${buttonClass} bg-encre text-white`}
          >
            {confirm === "retirer" ? (remove.isPending ? "Retrait…" : "Retirer du hub") : confirm === "avatar" ? (removeAvatar.isPending ? "Retrait…" : "Retirer l'avatar") : changeRole.isPending ? "Changement…" : "Redevenir membre"}
          </button>
          <button type="button" onClick={cancel} className={subtleLinkClass}>
            Annuler
          </button>
        </div>
      )}
      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error}
        </p>
      )}
    </li>
  );
}

// Les lentilles d'une personne, une case à cocher par lentille gérable d'ici :
// cocher accorde, décocher retire (même grant tracé et même `Event` que la v1).
// Partagé avec l'onglet Accès de la fiche contact (C4).
export function LenseAccess({
  membershipId,
  name,
  granted,
  lenses,
  announce,
}: {
  membershipId: number;
  name: string;
  granted: string[];
  lenses: Lens[];
  announce: (t: string) => void;
}) {
  const toggle = useToggleLens();
  const [inProgress, setInProgress] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const titleId = useId();
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  const change = (l: Lens, grant: boolean) => {
    if (inProgress) return;
    setInProgress(l.key);
    setError(null);
    announce("");
    toggle.mutate(
      { id: membershipId, lens: l.key, grant: grant },
      {
        onSuccess: () => announce(grant ? `Accès « ${l.label} » donné à ${name}.` : `Accès « ${l.label} » retiré à ${name}.`),
        onError: () => setError(`Accès « ${l.label} » inchangé : réessaie.`),
        onSettled: () => setInProgress(null),
      },
    );
  };

  return (
    <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-x-1 gap-y-1 border-0 p-0">
      <legend id={titleId} aria-label={`Accès de ${name}`} className="float-left mr-2 p-0 text-sm font-bold text-encre-douce">
        Accès
      </legend>
      {lenses.map((l) => {
        // Pendant l'envoi, la case montre déjà ce qu'on a demandé ; un refus la remet.
        const checkmark = inProgress === l.key ? !granted.includes(l.key) : granted.includes(l.key);
        return (
          <label
            key={l.key}
            className={`inline-flex min-h-11 cursor-pointer items-center gap-2 rounded-full border px-3 text-sm font-bold focus-within:outline-2 focus-within:outline-prune ${
              checkmark ? "border-ton-succes/30 bg-tuile-pousse text-ton-succes" : "border-dashed border-encre/20 text-encre-douce"
            }`}
          >
            <input
              type="checkbox"
              checked={checkmark}
              aria-disabled={inProgress !== null || undefined}
              onChange={(e) => change(l, e.target.checked)}
              className="h-4 w-4 accent-vert-action focus:outline-none"
            />
            {l.label}
            {inProgress === l.key && <span className="sr-only">(en cours)</span>}
          </label>
        );
      })}
      {error && (
        <p ref={alert} role="alert" tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
          {error}
        </p>
      )}
    </fieldset>
  );
}

// ── Inviter, puis « dans quels projets ? » ─────────────────────────────────

type LineRow = { key: number; first_name: string; last_name: string; email_address: string };
const empty = (key: number): LineRow => ({ key: key, first_name: "", last_name: "", email_address: "" });

function Invite({ projects, people, calmPeriod, announce }: { projects: AllocatableProject[]; people: Person[]; calmPeriod: boolean; announce: (t: string) => void }) {
  const invitee = useInvite();
  const [rows, setRows] = useState<LineRow[]>([empty(0)]);
  const [note, setNote] = useState("");
  const [role, setRole] = useState<"admin" | "member">("member");
  // Chaque refus porte son numéro (n) : répété, il se rejoue, et le focus
  // part dans un effet, après le rendu qui pose aria-invalid et le message.
  const [error, showError] = useState<{ key: number | null; message: string; n: number } | null>(null);
  const setError = (e: { key: number | null; message: string } | null) => showError((av) => (e ? { ...e, n: (av?.n ?? 0) + 1 } : null));
  // `?assign=12` (le geste « Mettre dans des projets » du menu d'une personne)
  // rouvre l'étape « dans quels projets ? » pour une personne DÉJÀ du hub, comme
  // la v1 `invitation_assignments/new` : les identifiants hors hub sont ignorés
  // (le serveur borne aussi au hub).
  const [params, setParams] = useSearchParams();
  const [afterInvitation, setStep] = useState<{ ids: number[]; names: string[]; digest: string } | null>(null);
  const targeted = (params.get("assign") ?? "").split(",").map(Number).filter(Number.isInteger);
  const views = people.filter((p) => targeted.includes(p.user_id));
  const fromAddress = views.length === 0 ? null : { ids: views.map((p) => p.user_id), names: views.map((p) => p.name), digest: views.length === 1 ? "1 personne du hub." : `${views.length} personnes du hub.` };
  const step = afterInvitation ?? fromAddress;
  const next = useRef(1);
  const title = useRef<HTMLHeadingElement>(null);
  // Le titre du formulaire reprend le focus une fois l'étape refermée (et l'adresse nettoyée).
  const focusTitle = useRef(false);
  useEffect(() => {
    if (!step && focusTitle.current) {
      focusTitle.current = false;
      title.current?.focus();
    }
  });
  const alert = useRef<HTMLParagraphElement>(null);
  const toFocus = useRef<string | null>(null);

  useEffect(() => {
    if (!toFocus.current) return;
    document.getElementById(toFocus.current)?.focus();
    toFocus.current = null;
  });
  const tour = error?.n;
  useEffect(() => {
    if (!error) return;
    const faulty = error.key === null ? undefined : rows.find((r) => r.key === error.key);
    (faulty ? document.getElementById(`${fields(faulty)}-email`) : alert.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);

  const fields = (r: LineRow) => `invite-${r.key}`;
  const edit = (key: number, k: keyof Omit<LineRow, "key">, v: string) => {
    setRows((rs) => rs.map((r) => (r.key === key ? { ...r, [k]: v } : r)));
    if (error?.key === key) setError(null);
  };
  const addRow = () => {
    const r = empty(next.current++);
    setRows((rs) => [...rs, r]);
    toFocus.current = `${fields(r)}-prenom`;
  };
  const removeRow = (i: number) => {
    const remainder = rows.filter((_, j) => j !== i);
    setRows(remainder);
    const neighbourRecord = remainder[Math.min(i, remainder.length - 1)];
    toFocus.current = neighbourRecord ? `${fields(neighbourRecord)}-email` : null;
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (invitee.isPending) return;
    const filled = rows.filter((r) => r.first_name.trim() || r.last_name.trim() || r.email_address.trim());
    const withoutAddress = filled.find((r) => !r.email_address.trim()) ?? (filled.length === 0 ? rows[0] : undefined);
    if (withoutAddress) {
      setError({ key: withoutAddress.key, message: "E-mail : à remplir." });
      return;
    }
    const malFormee = filled.find((r) => !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(r.email_address.trim()));
    if (malFormee) {
      setError({ key: malFormee.key, message: "E-mail : cette adresse n'a pas la bonne forme." });
      return;
    }
    setError(null);
    announce("");
    invitee.mutate(
      {
        invited: filled.map((r) => ({ first_name: r.first_name.trim(), last_name: r.last_name.trim(), email_address: r.email_address.trim() })),
        role,
        note: note.trim(),
      },
      {
        onSuccess: (res) => {
          const keys = [...res.invited, ...res.added];
          const parts = [
            res.invited.length > 0 && (res.invited.length === 1 ? "1 personne invitée" : `${res.invited.length} personnes invitées`),
            res.added.length > 0 && (res.added.length === 1 ? "1 compte existant ajouté" : `${res.added.length} comptes existants ajoutés`),
          ].filter(Boolean);
          setRows([empty(next.current++)]);
          setNote("");
          setRole("member");
          setStep({ ids: keys.map((u) => u.id), names: keys.map((u) => u.name), digest: `${parts.join(", ")}.` });
        },
        onError: () => setError({ key: null, message: "Personne n'a été ajouté·e : réessaie." }),
      },
    );
  };

  if (step) {
    return (
      <ProjectStep
        step={step}
        projects={projects}
        finish={(text) => {
          setStep(null);
          if (params.has("assign")) {
            const remainder = new URLSearchParams(params);
            remainder.delete("assign");
            setParams(remainder, { replace: true });
          }
          announce(text);
          focusTitle.current = true;
        }}
      />
    );
  }

  return (
    <section aria-labelledby="inviter-titre" className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`}>
      <h2 ref={title} id="inviter-titre" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
        Ajouter des personnes au hub
      </h2>
      <form onSubmit={send} noValidate aria-labelledby="inviter-titre" className="flex flex-col gap-4">
        <ol className="m-0 flex list-none flex-col gap-3 p-0">
          {rows.map((r, i) => {
            const id = fields(r);
            const inError = error?.key === r.key;
            return (
              <li key={r.key} className="grid grid-cols-1 items-end gap-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1fr)_minmax(0,1.4fr)_auto]" aria-label={`Personne ${i + 1}`}>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-prenom`} className={labelClass}>
                    Prénom
                  </label>
                  <input id={`${id}-prenom`} autoComplete="off" value={r.first_name} onChange={(e) => edit(r.key, "first_name", e.target.value)} className={fieldClass} />
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-nom`} className={labelClass}>
                    Nom
                  </label>
                  <input id={`${id}-nom`} autoComplete="off" value={r.last_name} onChange={(e) => edit(r.key, "last_name", e.target.value)} className={fieldClass} />
                </div>
                <div className="flex min-w-0 flex-col gap-1">
                  <label htmlFor={`${id}-email`} className={labelClass}>
                    E-mail
                  </label>
                  <input
                    id={`${id}-email`}
                    type="email"
                    inputMode="email"
                    autoComplete="off"
                    aria-required="true"
                    aria-invalid={inError || undefined}
                    aria-describedby={inError ? `${id}-erreur` : undefined}
                    value={r.email_address}
                    onChange={(e) => edit(r.key, "email_address", e.target.value)}
                    className={fieldClass}
                  />
                  {inError && (
                    <p key={error?.n} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
                      {error?.message}
                    </p>
                  )}
                </div>
                {rows.length > 1 ? (
                  <button type="button" onClick={() => removeRow(i)} aria-label={`Retirer la personne ${i + 1}`} className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}>
                    Retirer
                  </button>
                ) : (
                  <span className="hidden sm:block" />
                )}
              </li>
            );
          })}
        </ol>
        <div>
          <button type="button" onClick={addRow} className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}>
            + Une autre personne
          </button>
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor="inviter-note" className={labelClass}>
            Un mot d'accompagnement
          </label>
          <textarea id="inviter-note" rows={3} value={note} onChange={(e) => setNote(e.target.value)} aria-describedby="inviter-note-aide" className={`${fieldClass} py-2`} />
          <p id="inviter-note-aide" className="m-0 text-sm text-texte-discret">
            Facultatif. Repris tel quel dans l'e-mail d'invitation : c'est ce qui fait la différence avec un e-mail automatique.
          </p>
        </div>
        <div className="flex flex-wrap items-end gap-3">
          <div className="flex flex-col gap-1">
            <label htmlFor="inviter-role" className={labelClass}>
              Rôle
            </label>
            <select id="inviter-role" value={role} onChange={(e) => setRole(e.target.value as "admin" | "member")} className={`${fieldClass} w-auto min-w-32`}>
              <option value="member">Membre</option>
              <option value="admin">Admin</option>
            </select>
          </div>
          <button type="submit" aria-disabled={invitee.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {invitee.isPending ? "Ajout…" : "Ajouter au hub"}
          </button>
        </div>
        <p className="m-0 text-sm text-texte-discret">
          {calmPeriod
            ? "Période calme : les comptes sont créés mais aucun e-mail ne part. Utilise « Envoyer un lien de connexion » (menu ··· d'une personne) pour prévenir quelqu'un tout de suite."
            : "Chaque nouvelle personne reçoit une invitation avec un lien pour choisir son mot de passe. Un compte qui existe déjà est simplement ajouté au hub."}
        </p>
        {error && error.key === null && (
          <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {error.message}
          </p>
        )}
      </form>
    </section>
  );
}

function ProjectStep({ step, projects, finish: end }: { step: { ids: number[]; names: string[]; digest: string }; projects: AllocatableProject[]; finish: (announcement: string) => void }) {
  const allocate = useAllocate();
  const [chosen, setChosen] = useState<number[]>([]);
  const [search, setSearch] = useState("");
  const [error, setError] = useState<string | null>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  useEffect(() => title.current?.focus(), []);
  useEffect(() => {
    if (error) alert.current?.focus();
  }, [error]);

  const q = withoutAccents(search.trim());
  const visible = q ? projects.filter((p) => withoutAccents(p.name).includes(q)) : projects;
  const who = new Intl.ListFormat("fr", { type: "conjunction" }).format(step.names);

  const validate = (e: FormEvent) => {
    e.preventDefault();
    if (allocate.isPending) return;
    if (chosen.length === 0) {
      end(`${step.digest} Aucun projet choisi.`);
      return;
    }
    setError(null);
    allocate.mutate(
      { user_ids: step.ids, project_ids: chosen },
      {
        onSuccess: (r) => end(`${step.digest} Projets rejoints : ${r.project_ids.length}.`),
        onError: () => setError("Les projets n'ont pas été enregistrés : réessaie."),
      },
    );
  };

  return (
    <section aria-labelledby="projets-titre" className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`}>
      <div className="flex flex-col gap-1">
        <p className="m-0 font-bold text-ton-succes">{step.digest}</p>
        <h2 ref={title} id="projets-titre" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
          Et maintenant, dans quels projets ?
        </h2>
        <p className="m-0 text-sm text-texte-discret">Coche les projets où mettre {who}. Tu peux aussi passer cette étape.</p>
      </div>
      <form onSubmit={validate} aria-labelledby="projets-titre" className="flex flex-col gap-3">
        {projects.length > 0 ? (
          <>
            <div className="flex flex-col gap-1 sm:w-80">
              <label htmlFor="projets-recherche" className={labelClass}>
                Chercher un projet
              </label>
              <input id="projets-recherche" type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={fieldClass} />
            </div>
            <fieldset className="m-0 min-w-0 border-0 p-0">
              <legend className="sr-only">Projets actifs du hub</legend>
              <ul className="m-0 flex max-h-80 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 p-1">
                {visible.map((p) => (
                  <li key={p.id}>
                    <label className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-3 hover:bg-survol-liste focus-within:outline-2 focus-within:outline-prune`}>
                      <input
                        type="checkbox"
                        checked={chosen.includes(p.id)}
                        onChange={(e) => setChosen((c) => (e.target.checked ? [...c, p.id] : c.filter((x) => x !== p.id)))}
                        className="h-4 w-4 flex-none focus:outline-none"
                      />
                      <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ backgroundColor: p.color }} />
                      <span className="min-w-0 break-words">{p.name}</span>
                    </label>
                  </li>
                ))}
                {visible.length === 0 && <li className="px-3 py-2 text-texte-discret">Aucun projet ne correspond.</li>}
              </ul>
            </fieldset>
            <p className="m-0 text-sm text-texte-discret" aria-live="polite">
              {chosen.length === 0 ? "Aucun projet coché." : chosen.length === 1 ? "1 projet coché." : `${chosen.length} projets cochés.`}
            </p>
          </>
        ) : (
          <p className="m-0 text-encre-douce">Le hub n'a pas de projet actif pour l'instant.</p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          {projects.length > 0 && (
            <button type="submit" aria-disabled={allocate.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {allocate.isPending ? "Enregistrement…" : "Ajouter aux projets"}
            </button>
          )}
          <button type="button" onClick={() => end(`${step.digest} Aucun projet choisi.`)} className={subtleLinkClass}>
            Passer cette étape
          </button>
        </div>
        {error && (
          <p ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
            {error}
          </p>
        )}
      </form>
    </section>
  );
}
