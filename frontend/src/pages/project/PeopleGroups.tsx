import { useEffect, useId, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useOpenDirect } from "../../api/messaging";
import {
  useChangeAccess,
  useCreateGroup,
  useLinkGroup,
  useMute,
  type HubGroup,
  type ProjectMember,
  type ProjectPeople as Data,
} from "../../api/projectPeople";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { messagingLink } from "../messaging/Thread";
import { help as helpClass, button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, label as labelClass, focus, useAlert } from "./editing";

// Les gestes de la page « Personnes » de la v1 (`projects/people#show`) qui
// n'étaient pas encore en React : la bascule d'accès de la phrase « Ce projet
// est… », la grille des groupes du hub (créer, lier au projet, délier), la
// sourdine (« Shhh ») et le message à une personne.

const cardTitleClass = "m-0 text-lg font-black text-encre";
const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

type Section = { d: Data; announce: (t: string) => void };

const accessRefusal = (e: unknown) => {
  if (e instanceof ApiError) {
    if (e.code === "forbidden" || e.code === "screen_only") return "Seul·e un·e admin du hub change l'accès d'un projet.";
    if (e.code === "hq_access_fixed") return "L'accès de ce projet ne se change pas : il reste ouvert à tout le hub.";
  }
  return "L'accès n'a pas pu être changé. Réessaie dans un instant.";
};

// La phrase d'accès, avec sa bascule pour les admins du hub. Changer l'accès
// ouvre ou ferme le projet à tout le hub : le geste est confirmé en disant ce
// qu'il change.
export function Access({ d, announce }: Section) {
  const open = d.projet.access === "all_access";
  const change = useChangeAccess(d.projet.id, d.projet.hub_id);
  const [confirm, setConfirm] = useState(false);
  const [alert, setAlert, nAlert] = useAlert();
  const toggle = useRef<HTMLButtonElement>(null);
  const [renderFocus, setRenderFocus] = useState(0);
  useEffect(() => {
    if (renderFocus > 0) toggle.current?.focus();
  }, [renderFocus]);
  const target = open ? "invite_only" : "all_access";

  return (
    <div className="flex flex-col gap-2" data-testid="acces-du-projet">
      <p className="m-0 text-[15px] text-encre">
        Ce projet est <strong>{open ? "accessible à tout le hub" : "sur invitation"}</strong>.{" "}
        {open ? "Tous les membres du hub y ont accès." : "Seules les personnes ci-dessous y ont accès."}{" "}
        {d.projet.hq && "L'Agenda et le fil du hub y vivent : son accès ne se change pas."}
      </p>
      {d.can_change_access && !confirm && (
        <div>
          <button
            ref={toggle}
            type="button"
            onClick={() => (setAlert(null), setConfirm(true))}
            className={`${secondaryButtonClass} aria-disabled:opacity-60`}
          >
            {open ? "Passer sur invitation" : "Passer en accès à tout le hub"}
          </button>
        </div>
      )}
      {confirm && (
        <ConfirmationOnline
          texte={
            open
              ? "Passer ce projet sur invitation ? Les membres du hub qui ne figurent pas dans la liste n'y auront plus accès."
              : "Ouvrir ce projet à tout le hub ? Tous les membres du hub y auront accès, sans invitation."
          }
          libelle={open ? "Passer sur invitation" : "Ouvrir à tout le hub"}
          danger={open}
          envoi={change.isPending}
          namedByQuestion
          onConfirm={() => {
            if (change.isPending) return;
            change.mutate(target, {
              onSuccess: () => {
                setConfirm(false);
                setRenderFocus((n) => n + 1);
                announce(target === "all_access" ? "Le projet est maintenant accessible à tout le hub." : "Le projet est maintenant sur invitation.");
              },
              onError: (e) => {
                setConfirm(false);
                setRenderFocus((n) => n + 1);
                setAlert(accessRefusal(e));
              },
            });
          }}
          onCancel={() => {
            setConfirm(false);
            setRenderFocus((n) => n + 1);
          }}
        />
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
    </div>
  );
}

// La sourdine et le message d'une personne, sur la ligne de chaque autre
// membre (v1 : cloche et bulle). Se met-on en sourdine soi-même ? Non.
export function PersonActions({ m, d, announce, alert }: { m: ProjectMember; d: Data; announce: (t: string) => void; alert: (t: string) => void }) {
  const navigate = useNavigate();
  const mute = useMute(d.projet.id, d.projet.hub_id);
  const open = useOpenDirect(d.projet.hub_id);
  if (m.moi) return null;

  const toggle = () => {
    if (mute.isPending) return;
    mute.mutate(
      { userId: m.id, muet: !m.sourdine },
      {
        onSuccess: () => announce(m.sourdine ? `Les notifications de ${m.name} sont réactivées.` : `${m.name} est en sourdine.`),
        onError: () => alert(`La sourdine de ${m.name} n'a pas pu être changée. Réessaie dans un instant.`),
      },
    );
  };
  const write = () => {
    if (open.isPending) return;
    open.mutate(
      { personnes: [m.id] },
      {
        onSuccess: (c) => navigate(messagingLink("direct", c.id, d.projet.hub_id), { state: { focusTitre: true } }),
        onError: (e) => alert(e instanceof ApiError && e.status === 403 ? `Tu ne peux pas écrire à ${m.name}.` : "La conversation n'a pas pu s'ouvrir. Réessaie dans un instant."),
      },
    );
  };

  return (
    <>
      <button
        type="button"
        aria-pressed={m.sourdine}
        aria-disabled={mute.isPending || undefined}
        onClick={toggle}
        className={`${buttonClass} ${m.sourdine ? "bg-tuile-ble text-ton-attention ring-1 ring-inset ring-ton-attention/30" : "bg-white text-encre ring-1 ring-inset ring-encre/14"}`}
      >
        {/* Le nom reste constant ; l'état se lit par aria-pressed. */}
        <span className="sr-only">Sourdine pour {m.name}</span>
        <span aria-hidden="true">{m.sourdine ? "En sourdine" : "Sourdine"}</span>
      </button>
      <button type="button" aria-disabled={open.isPending || undefined} onClick={write} className={`${buttonClass} bg-white text-encre ring-1 ring-inset ring-prune/40`}>
        Écrire <span className="sr-only">à {m.name}</span>
      </button>
    </>
  );
}

const nbPeople = (n: number) => (n < 2 ? `${n} personne` : `${n} personnes`);

// La grille des groupes du hub, en liste avec recherche. Lire : tout le monde.
// Créer, lier, délier : admins du hub. Un projet ouvert à tout le hub n'a rien
// à gagner d'un groupe lié : la phrase le dit à la place du bouton.
export function Groups({ d, announce }: Section) {
  const ids = useId();
  const [search, setSearch] = useState("");
  const [confirm, setConfirm] = useState<number | null>(null);
  const [target, setTarget] = useState<{ id: number; n: number } | null>(null);
  const link = useLinkGroup(d.projet.id, d.projet.hub_id);
  const [alert, setAlert, nAlert] = useAlert();
  const open = d.projet.access === "all_access";
  const canManage = d.can_manage_groups && !open;

  useEffect(() => {
    if (target) document.querySelector<HTMLButtonElement>(`[data-gesture-group="${target.id}"]`)?.focus();
  }, [target]);
  const aim = (id: number) => setTarget((x) => ({ id, n: (x?.n ?? 0) + 1 }));

  const q = withoutAccents(search.trim());
  const visible = d.hub_groups.filter((g) => !q || withoutAccents(`${g.name} ${g.handle}`).includes(q));

  const confirmAction = (g: HubGroup) => {
    if (link.isPending) return;
    setAlert(null);
    link.mutate(
      { groupId: g.id, lier: !g.linked },
      {
        onSuccess: () => {
          setConfirm(null);
          aim(g.id);
          announce(g.linked ? `Le groupe « ${g.name} » est retiré du projet.` : `Le groupe « ${g.name} » est ajouté au projet.`);
        },
        onError: (e) => {
          setConfirm(null);
          aim(g.id);
          setAlert(
            e instanceof ApiError && e.code === "last_human_member"
              ? "Ce groupe porte la dernière personne du projet : invite quelqu'un d'autre avant de le retirer."
              : e instanceof ApiError && (e.code === "forbidden" || e.status === 403)
                ? "Seul·e un·e admin du hub lie ou délie un groupe."
                : `Le groupe « ${g.name} » n'a pas pu être ${g.linked ? "retiré du" : "ajouté au"} projet.`,
          );
        },
      },
    );
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4`} data-testid="groupes-du-projet">
      <h2 id={`${ids}-titre`} className={cardTitleClass}>
        Groupes
      </h2>
      <p className={helpClass} data-testid="groupes-intro">
        {open ? "Ce projet est ouvert à tout le hub : y lier un groupe n'ajouterait aucun accès." : "Un groupe ajouté au projet y invite toutes ses personnes, et l'appartenance reste vivante."}
      </p>
      {d.hub_groups.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Aucun groupe pour l'instant.</p>
      ) : (
        <>
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-recherche`} className={labelClass}>
              Chercher un groupe
            </label>
            <input id={`${ids}-recherche`} type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={`${fieldClass} sm:w-80`} />
          </div>
          <p role="status" className="sr-only">
            {q ? `${visible.length} groupe${visible.length > 1 ? "s" : ""} trouvé${visible.length > 1 ? "s" : ""}.` : ""}
          </p>
          {visible.length === 0 ? (
            <p className="m-0 text-sm text-encre-douce">Aucun groupe ne correspond.</p>
          ) : (
            <ul className="m-0 grid list-none gap-3 p-0 sm:grid-cols-2">
              {visible.map((g) => (
                <li
                  key={g.id}
                  data-testid="groupe-du-projet"
                  data-linked={g.linked}
                  className={`flex flex-col gap-2 rounded-xl border p-3 ${g.linked ? "border-prune/30 bg-tuile-lavande/50" : "border-encre/10 bg-white"}`}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="min-w-0 font-bold text-encre [overflow-wrap:anywhere]">{g.name}</span>
                    <code className="flex-none text-xs text-texte-discret">@{g.handle}</code>
                  </div>
                  <p className="m-0 text-sm text-encre-douce [overflow-wrap:anywhere]">
                    {g.membres === 0 ? "Aucun membre" : `${g.apercu.join(", ")}${g.membres > g.apercu.length ? ` et ${g.membres - g.apercu.length} autre${g.membres - g.apercu.length > 1 ? "s" : ""}` : ""}`}
                  </p>
                  <p className="m-0 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs">
                    {g.linked ? (
                      <>
                        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 font-bold text-prune">Dans ce projet</span>
                        <span className="text-encre-douce">{g.drifted_here < 2 ? `${g.drifted_here} personne ici par ce groupe` : `${g.drifted_here} personnes ici par ce groupe`}</span>
                      </>
                    ) : (
                      g.membres > 0 && <span className="text-encre-douce">{nbPeople(g.membres)}</span>
                    )}
                  </p>
                  {canManage && confirm !== g.id && (
                    <div>
                      <button
                        type="button"
                        data-gesture-group={g.id}
                        aria-disabled={link.isPending || undefined}
                        onClick={() => (setAlert(null), setConfirm(g.id))}
                        className={g.linked ? `${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte` : `${secondaryButtonClass}`}
                      >
                        {g.linked ? "Retirer du projet" : "Ajouter au projet"} <span className="sr-only">: {g.name}</span>
                      </button>
                    </div>
                  )}
                  {canManage && confirm === g.id && (
                    <ConfirmationOnline
                      texte={
                        g.linked
                          ? `Retirer « ${g.name} » de ce projet ? Les personnes qui n'y sont que par ce groupe perdront l'accès.`
                          : `Ajouter « ${g.name} » à ce projet ? Toutes ses personnes y seront invitées.`
                      }
                      libelle={g.linked ? "Retirer le groupe" : "Ajouter le groupe"}
                      danger={g.linked}
                      envoi={link.isPending}
                      namedByQuestion
                      onConfirm={() => confirmAction(g)}
                      onCancel={() => {
                        setConfirm(null);
                        aim(g.id);
                      }}
                    />
                  )}
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
      {d.can_manage_groups && <NewGroup d={d} announce={announce} />}
    </section>
  );
}

function NewGroup({ d, announce }: Section) {
  const ids = useId();
  const create = useCreateGroup(d.projet.id, d.projet.hub_id);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const nameField = useRef<HTMLInputElement>(null);

  const send = () => {
    if (create.isPending) return;
    const own = name.trim();
    if (!own) {
      setError("Donne un nom au groupe.");
      nameField.current?.focus();
      return;
    }
    setError(null);
    create.mutate(own, {
      onSuccess: () => {
        setName("");
        announce(`Le groupe « ${own} » est créé. Ajoute-le au projet pour y inviter ses personnes.`);
        nameField.current?.focus();
      },
      onError: (e) => {
        const messages = e instanceof ApiError && Array.isArray(e.details.messages) ? (e.details.messages as string[]).join(" ") : null;
        setError(messages ?? (e instanceof ApiError && e.status === 403 ? "Seul·e un·e admin du hub crée un groupe." : "Le groupe n'a pas pu être créé. Ta saisie est gardée."));
        nameField.current?.focus();
      },
    });
  };

  return (
    <form
      noValidate
      onSubmit={(e) => {
        e.preventDefault();
        send();
      }}
      className="flex flex-col gap-1"
    >
      <label htmlFor={`${ids}-nom`} className={labelClass}>
        Nouveau groupe
      </label>
      <div className="flex flex-wrap items-start gap-2">
        <input
          ref={nameField}
          id={`${ids}-nom`}
          value={name}
          onChange={(e) => (setName(e.target.value), setError(null))}
          readOnly={create.isPending}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur` : undefined}
          placeholder="Ex. Cercle design"
          className={`${fieldClass} sm:w-72`}
        />
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60 ${focus}`}>
          {create.isPending ? "Création…" : "Créer"}
        </button>
      </div>
      {error && (
        <p id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </form>
  );
}
