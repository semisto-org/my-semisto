import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent, type RefObject } from "react";
import {
  useAddMembers,
  useCreateGroup,
  useGroupSettings,
  useRenameGroup,
  useRemoveMember,
  useDeleteGroup,
  type Group,
  type ShortPerson,
} from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, focus, subtleLink as subtleLinkClass, reason, useHubAdmin } from "./SettingsLayout";

// Les Groupes des Réglages du hub, d'après l'écran v1 `/hub_settings/groups` :
// un groupe rassemble des personnes du hub pour les mentionner (@poignée) et
// les inviter ensemble. On crée, renomme et supprime un groupe, on y ajoute
// plusieurs personnes d'un coup et on en retire une. Les refus du modèle (un
// projet lié se retrouverait sans personne) sont dits tels quels. Admins du hub.

const withoutAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

export function Groups() {
  const admin = useHubAdmin();
  const query = useGroupSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");
  const [search, setSearch] = useState("");
  // Après une suppression, une fois la liste relue sans le groupe, le focus va
  // au groupe suivant (ou au titre de la liste).
  const [deleted, setDeleted] = useState<{ id: number; index: number; n: number } | null>(null);
  const focusSet = useRef(0);
  // Après une création, le focus va au nouveau groupe quand il apparaît.
  const [created, setCreated] = useState<number | null>(null);
  const d = query.data;

  const visible = useMemo(() => {
    if (!d) return [];
    const q = withoutAccents(search.trim());
    return q ? d.groupes.filter((g) => withoutAccents(`${g.nom} ${g.handle}`).includes(q)) : d.groupes;
  }, [d, search]);

  useEffect(() => {
    if (!deleted || !d || focusSet.current === deleted.n) return;
    if (d.groupes.some((g) => g.id === deleted.id)) return;
    focusSet.current = deleted.n;
    const next = visible[Math.min(deleted.index, visible.length - 1)];
    ((next && document.getElementById(`groupe-${next.id}-titre`)) ?? document.getElementById("groupes-liste"))?.focus();
  }, [d, deleted, visible]);

  useEffect(() => {
    if (created === null || !d?.groupes.some((g) => g.id === created)) return;
    document.getElementById(`groupe-${created}-titre`)?.focus();
    setCreated(null);
  }, [d, created]);

  return (
    <SettingsFrame titre="Groupes" screen="groupes" admin={admin} query={query}>
      {(data) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <Create
            created={(id, name) => {
              setSearch("");
              setAnnouncement(`Groupe « ${name} » créé.`);
              setCreated(id);
            }}
            announce={setAnnouncement}
          />
          <section aria-labelledby="groupes-liste" className="flex flex-col gap-3">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <h2 id="groupes-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
                Groupes du hub <span className="font-normal text-texte-discret">({data.groupes.length})</span>
              </h2>
              {data.groupes.length > 0 && (
                <div className="flex w-full min-w-0 flex-col gap-1 sm:w-72">
                  <label htmlFor="groupes-recherche" className={labelClass}>
                    Chercher un groupe
                  </label>
                  <input id="groupes-recherche" type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={fieldClass} />
                </div>
              )}
            </div>
            {data.groupes.length === 0 ? (
              <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">
                Aucun groupe pour l'instant. Un groupe rassemble des personnes du hub pour les mentionner et les inviter ensemble.
              </p>
            ) : visible.length === 0 ? (
              <p className="m-0 rounded-vide bg-fond-vide px-5 py-6 text-center text-secondaire text-texte-discret">Aucun groupe ne correspond à « {search.trim()} ».</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {visible.map((g, index) => (
                  <GroupCard
                    key={g.id}
                    g={g}
                    personnes={data.personnes}
                    announce={setAnnouncement}
                    deleted={(text) => {
                      setAnnouncement(text);
                      setDeleted((s) => ({ id: g.id, index, n: (s?.n ?? 0) + 1 }));
                    }}
                  />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </SettingsFrame>
  );
}

// Un refus porte son numéro : le même message répété se rejoue (clé n) et
// reprend le focus, dans un effet qui suit le rendu de l'alerte.
type Refusal = { texte: string; n: number } | null;
function useRefusal(): [Refusal, (text: string | null) => void, RefObject<HTMLParagraphElement | null>] {
  const [refusal, set] = useState<Refusal>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const tour = refusal?.n;
  useEffect(() => {
    if (tour !== undefined) alert.current?.focus();
  }, [tour]);
  const setRefusal = useCallback((text: string | null) => set((av) => (text ? { texte: text, n: (av?.n ?? 0) + 1 } : null)), []);
  return [refusal, setRefusal, alert];
}

function Create({ created, announce }: { created: (id: number, name: string) => void; announce: (t: string) => void }) {
  const create = useCreateGroup();
  const [name, setName] = useState("");
  // Chaque refus porte son numéro : le même refus répété se rejoue, et le
  // focus ne part qu'après le rendu qui pose aria-invalid et aria-describedby.
  const [error, showError] = useState<{ champ: boolean; message: string; n: number } | null>(null);
  const setError = (e: { champ: boolean; message: string } | null) => showError((av) => (e ? { ...e, n: (av?.n ?? 0) + 1 } : null));
  const input = useRef<HTMLInputElement>(null);
  const alert = useRef<HTMLParagraphElement>(null);
  const tour = error?.n;
  useEffect(() => {
    if (tour === undefined) return;
    (error?.champ ? input.current : alert.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const n = name.trim();
    if (!n) {
      setError({ champ: true, message: "Nom du groupe : à remplir." });
      return;
    }
    setError(null);
    announce("");
    create.mutate(n, {
      onSuccess: (r) => {
        setName("");
        created(r.group.id, n);
      },
      onError: (x) => setError({ champ: false, message: `Pas créé : ${reason(x, "le groupe n'a pas pu être créé. Réessaie.")}` }),
    });
  };

  return (
    <section aria-labelledby="groupe-creer" className={`${cardClass} p-4 sm:p-5`}>
      <h2 id="groupe-creer" className="m-0 mb-3 text-lg font-bold text-encre">
        Nouveau groupe
      </h2>
      <form onSubmit={send} noValidate aria-labelledby="groupe-creer" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="groupe-creer-nom" className={labelClass}>
            Nom du groupe
          </label>
          <input
            ref={input}
            id="groupe-creer-nom"
            value={name}
            aria-required="true"
            aria-invalid={error?.champ || undefined}
            aria-describedby={error?.champ ? "groupe-creer-erreur" : undefined}
            onChange={(e) => {
              setName(e.target.value);
              if (error?.champ) setError(null);
            }}
            placeholder="Équipe design"
            className={fieldClass}
          />
          {error?.champ && (
            <p key={error.n} id="groupe-creer-erreur" role="alert" className="m-0 text-sm font-bold text-alerte">
              {error.message}
            </p>
          )}
        </div>
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {create.isPending ? "Création…" : "Créer le groupe"}
        </button>
        {error && !error.champ && (
          <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            {error.message}
          </p>
        )}
      </form>
    </section>
  );
}

function GroupCard({
  g,
  personnes: people,
  announce,
  deleted,
}: {
  g: Group;
  personnes: ShortPerson[];
  announce: (t: string) => void;
  deleted: (t: string) => void;
}) {
  const rename = useRenameGroup();
  const remove = useDeleteGroup();
  const [name, setName] = useState(g.nom);
  const [modeRename, setModeRename] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [error, setError, alert] = useRefusal();
  const title = useRef<HTMLHeadingElement>(null);
  const renameButton = useRef<HTMLButtonElement>(null);
  const deleteButton = useRef<HTMLButtonElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `groupe-${g.id}-titre`;

  useEffect(() => {
    if (modeRename) input.current?.focus();
  }, [modeRename]);
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  const sendName = (e: FormEvent) => {
    e.preventDefault();
    if (rename.isPending) return;
    const n = name.trim();
    if (!n) {
      setError("Nom du groupe : à remplir.");
      return;
    }
    setError(null);
    announce("");
    rename.mutate(
      { id: g.id, name: n },
      {
        onSuccess: () => {
          setModeRename(false);
          announce(`Groupe renommé en « ${n} ».`);
          requestAnimationFrame(() => renameButton.current?.focus());
        },
        onError: (x) => setError(`Pas renommé : ${reason(x, "le nom n'a pas pu être enregistré. Réessaie.")}`),
      },
    );
  };

  const launchDeletion = () => {
    if (remove.isPending) return;
    setError(null);
    // Une promesse et non les rappels de `mutate` : la carte disparaît avec la
    // liste relue, et les rappels d'un composant démonté ne sont jamais appelés.
    remove.mutateAsync(g.id).then(
      () => deleted(`Groupe « ${g.nom} » supprimé.`),
      (x: unknown) => {
        setConfirm(false);
        setError(`Pas supprimé. ${reason(x, "Le groupe n'a pas pu être supprimé. Réessaie.")}`);
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <h3 ref={title} id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-encre focus:outline-none">
            {g.nom}
          </h3>
          <span className="break-all text-sm text-texte-discret">
            Mention : <code>@{g.handle}</code>
          </span>
          {g.projets.length > 0 && <span className="text-sm text-texte-discret">Projets liés : {g.projets.map((p) => p.nom).join(", ")}</span>}
        </div>
        {!modeRename && !confirm && (
          <div className="flex flex-wrap gap-1">
            <button
              ref={renameButton}
              type="button"
              onClick={() => {
                setName(g.nom);
                setError(null);
                setModeRename(true);
              }}
              aria-label={`Renommer ${g.nom}`}
              className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
            >
              Renommer
            </button>
            <button
              ref={deleteButton}
              type="button"
              onClick={() => {
                setError(null);
                setConfirm(true);
              }}
              aria-label={`Supprimer ${g.nom}`}
              className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
            >
              Supprimer
            </button>
          </div>
        )}
      </div>

      {modeRename && (
        <form onSubmit={sendName} noValidate className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
            <label htmlFor={`groupe-${g.id}-nom`} className={labelClass}>
              Nouveau nom
            </label>
            <input
              ref={input}
              id={`groupe-${g.id}-nom`}
              value={name}
              aria-required="true"
              onChange={(e) => setName(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Escape") {
                  setModeRename(false);
                  requestAnimationFrame(() => renameButton.current?.focus());
                }
              }}
              className={fieldClass}
            />
          </div>
          <button type="submit" aria-disabled={rename.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {rename.isPending ? "Enregistrement…" : "Renommer"}
          </button>
          <button
            type="button"
            onClick={() => {
              setModeRename(false);
              setError(null);
              requestAnimationFrame(() => renameButton.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </form>
      )}

      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            Supprimer le groupe « {g.nom} » ? Ses membres restent dans le hub ; la mention @{g.handle} ne les touchera plus.
          </p>
          <button type="button" onClick={launchDeletion} aria-disabled={remove.isPending || undefined} className={`${buttonClass} border-2 border-alerte bg-white text-alerte`}>
            {remove.isPending ? "Suppression…" : "Supprimer le groupe"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              requestAnimationFrame(() => deleteButton.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}

      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}

      <Members g={g} announce={announce} focusBack={() => title.current} />
      <AddMembers g={g} personnes={people} announce={announce} />
    </li>
  );
}

function Members({ g, announce, focusBack }: { g: Group; announce: (t: string) => void; focusBack: () => HTMLElement | null }) {
  const remove = useRemoveMember();
  const [toConfirm, setToConfirm] = useState<ShortPerson | null>(null);
  const [error, setError, alert] = useRefusal();
  const [removed, setRemoved] = useState<{ userId: number; index: number } | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const listId = `groupe-${g.id}-membres`;

  useEffect(() => {
    if (toConfirm) question.current?.focus();
  }, [toConfirm]);
  // Une fois la personne partie de la liste relue : le bouton de la voisine, sinon le titre du groupe.
  useEffect(() => {
    if (!removed || g.membres.some((m) => m.user_id === removed.userId)) return;
    const neighbourRecord = g.membres[Math.min(removed.index, g.membres.length - 1)];
    ((neighbourRecord && document.getElementById(`retirer-${g.id}-${neighbourRecord.user_id}`)) ?? focusBack())?.focus();
    setRemoved(null);
  }, [g, removed, focusBack]);

  const launch = () => {
    if (!toConfirm || remove.isPending) return;
    const m = toConfirm;
    const index = g.membres.findIndex((x) => x.user_id === m.user_id);
    setError(null);
    announce("");
    remove.mutate(
      { id: g.id, userId: m.user_id },
      {
        onSuccess: () => {
          setToConfirm(null);
          announce(`${m.nom} a été retiré·e du groupe « ${g.nom} ».`);
          setRemoved({ userId: m.user_id, index });
        },
        onError: (x) => {
          setToConfirm(null);
          setError(`Pas retiré·e. ${reason(x, "La personne n'a pas pu être retirée du groupe. Réessaie.")}`);
        },
      },
    );
  };

  return (
    <div className="flex flex-col gap-2">
      <h4 id={listId} className="m-0 text-sm font-bold text-encre-douce">
        Membres ({g.membres.length})
      </h4>
      {g.membres.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Personne dans ce groupe pour l'instant.</p>
      ) : (
        <ul aria-labelledby={listId} className="m-0 flex list-none flex-wrap gap-2 p-0">
          {g.membres.map((m) => (
            <li key={m.user_id} className="inline-flex min-w-0 max-w-full items-center gap-1 rounded-full bg-tuile-lavande pl-3">
              <span className="min-w-0 truncate text-sm text-encre">{m.nom}</span>
              <button
                id={`retirer-${g.id}-${m.user_id}`}
                type="button"
                onClick={() => {
                  setError(null);
                  setToConfirm(m);
                }}
                className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-encre-douce hover:bg-encre/10 ${focus}`}
              >
                <span aria-hidden="true">✕</span>
                <span className="sr-only">Retirer {m.nom} du groupe</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {toConfirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-encre/14 bg-fond-vide px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-encre focus:outline-none">
            Retirer {toConfirm.nom} du groupe « {g.nom} » ? Cette personne perdra ce que le groupe lui donne.
          </p>
          <button type="button" onClick={launch} aria-disabled={remove.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {remove.isPending ? "Retrait…" : "Retirer du groupe"}
          </button>
          <button
            type="button"
            onClick={() => {
              const id = toConfirm.user_id;
              setToConfirm(null);
              requestAnimationFrame(() => document.getElementById(`retirer-${g.id}-${id}`)?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}
    </div>
  );
}

function AddMembers({ g, personnes: people, announce }: { g: Group; personnes: ShortPerson[]; announce: (t: string) => void }) {
  const add = useAddMembers();
  const [open, setOpen] = useState(false);
  const [search, setSearch] = useState("");
  const [chosen, setChosen] = useState<number[]>([]);
  const [error, setError, alert] = useRefusal();
  const trigger = useRef<HTMLButtonElement>(null);
  const searchField = useRef<HTMLInputElement>(null);
  const idT = `groupe-${g.id}-ajouter`;

  useEffect(() => {
    if (open) searchField.current?.focus();
  }, [open]);

  const candidates = people.filter((p) => !g.membres.some((m) => m.user_id === p.user_id));
  const q = withoutAccents(search.trim());
  const visible = q ? candidates.filter((p) => withoutAccents(`${p.nom} ${p.email}`).includes(q)) : candidates;

  const close = () => {
    setOpen(false);
    setChosen([]);
    setSearch("");
    setError(null);
    // Le bouton n'existe plus quand tout le hub est dans le groupe : le titre du groupe.
    requestAnimationFrame(() => (trigger.current ?? document.getElementById(`groupe-${g.id}-titre`))?.focus());
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (chosen.length === 0) {
      setError("Coche au moins une personne.");
      return;
    }
    setError(null);
    announce("");
    add.mutate(
      { id: g.id, user_ids: chosen },
      {
        onSuccess: (r) => {
          announce(`${r.added.length === 1 ? "1 personne ajoutée" : `${r.added.length} personnes ajoutées`} au groupe « ${g.nom} ».`);
          close();
        },
        onError: () => setError("Personne n'a été ajouté·e : réessaie."),
      },
    );
  };

  if (candidates.length === 0) return <p className="m-0 text-sm text-texte-discret">Toutes les personnes du hub sont dans ce groupe.</p>;

  if (!open) {
    return (
      <div>
        <button
          ref={trigger}
          type="button"
          onClick={() => setOpen(true)}
          aria-label={`Ajouter des personnes au groupe ${g.nom}`}
          className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}
        >
          + Ajouter des personnes
        </button>
      </div>
    );
  }

  return (
    <form
      onSubmit={send}
      noValidate
      aria-labelledby={idT}
      className="flex flex-col gap-3 rounded-2xl border border-encre/10 p-3"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.stopPropagation();
          close();
        }
      }}
    >
      <h4 id={idT} className="m-0 text-sm font-bold text-encre">
        Ajouter au groupe « {g.nom} »
      </h4>
      <div className="flex flex-col gap-1 sm:w-80">
        <label htmlFor={`${idT}-recherche`} className={labelClass}>
          Chercher une personne
        </label>
        <input ref={searchField} id={`${idT}-recherche`} type="search" value={search} onChange={(e) => setSearch(e.target.value)} className={fieldClass} />
      </div>
      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="sr-only">Personnes du hub hors du groupe</legend>
        <ul className="m-0 flex max-h-64 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-encre/10 p-1">
          {visible.map((p) => (
            <li key={p.user_id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-3 hover:bg-survol-liste focus-within:outline-2 focus-within:outline-prune">
                <input
                  type="checkbox"
                  checked={chosen.includes(p.user_id)}
                  onChange={(e) => {
                    setChosen((c) => (e.target.checked ? [...c, p.user_id] : c.filter((x) => x !== p.user_id)));
                    setError(null);
                  }}
                  className="h-4 w-4 flex-none focus:outline-none"
                />
                <span className="flex min-w-0 flex-col">
                  <span className="break-words text-encre">{p.nom}</span>
                  <span className="break-all text-xs text-texte-discret">{p.email}</span>
                </span>
              </label>
            </li>
          ))}
          {visible.length === 0 && <li className="px-3 py-2 text-texte-discret">Personne ne correspond.</li>}
        </ul>
      </fieldset>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {add.isPending ? "Ajout…" : chosen.length > 1 ? `Ajouter ${chosen.length} personnes` : "Ajouter au groupe"}
        </button>
        <button type="button" onClick={close} className={subtleLinkClass}>
          Annuler
        </button>
      </div>
      {error && (
        <p key={error.n} ref={alert} role="alert" tabIndex={-1} className="m-0 font-bold text-encre focus:outline-none">
          {error.texte}
        </p>
      )}
    </form>
  );
}
