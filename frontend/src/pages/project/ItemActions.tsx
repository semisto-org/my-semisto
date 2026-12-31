import { useEffect, useId, useRef, useState, type RefObject } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useRecordingAction, useRecordingActions, type ItemEvent, type RecordingActions } from "../../api/recordingActions";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { SearchableList } from "../../ui/SearchableList";
import { linkInLibrary } from "../../api/library";
import { dateAndHour, type Announce } from "./RecordingThread";
import { FileInLibrary } from "./FileInLibrary";
import { Icon, type IconName } from "../../ui/Icon";

// Les gestes ••• communs à tout élément d'un projet, écrits une fois sur la
// spine et rendus ici une fois pour toutes les pages d'élément : mettre en
// avant sur la page du projet, déplacer, copier vers un autre projet (liste
// avec recherche des projets où l'on écrit, le QG en tête), lien public et
// historique. Ce que la personne peut faire, le serveur le dit (`gestures`) :
// sans écriture dans le projet, seul l'historique reste lisible.

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full bg-white px-4 text-[15px] font-bold text-encre ring-1 ring-inset ring-encre/14 hover:ring-prune/40 focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60";

// En colonne (la page d'un message du collectif) : une liste de gestes comme un menu.
const menuRowClass =
  "flex min-h-11 w-full items-center gap-3 rounded-[10px] px-3 text-left text-[14px] font-bold text-encre hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 md:min-h-10";

const ACTIONS: Record<string, string> = {
  created: "a créé l'élément",
  updated: "a modifié l'élément",
  commented: "a commenté",
  moved: "a déplacé l'élément",
  trashed: "a mis l'élément à la corbeille",
  restored: "a restauré l'élément",
  pinned: "a épinglé l'élément",
  spotlighted: "a mis l'élément en avant",
  unspotlighted: "a retiré la mise en avant",
  comments_closed: "a clos les commentaires",
  comments_reopened: "a rouvert les commentaires",
  completed: "a terminé l'élément",
  reopened: "a rouvert l'élément",
  published: "a publié l'élément",
  unpublished: "a dépublié l'élément",
  forwarded: "a transféré l'élément",
  answered: "a répondu",
};

// Copie dans le presse-papiers et l'annonce : un seul chemin pour l'adresse de
// l'élément et pour celle du lien public.
export function copyText(text: string, announce: Announce) {
  const impossible = () => announce("Le lien n'a pas pu être copié : copie-le à la main.");
  // Sans presse-papiers (page non sécurisée, vieux navigateur), la personne est prévenue au lieu de ne rien entendre.
  if (!navigator.clipboard?.writeText) return impossible();
  navigator.clipboard.writeText(text).then(() => announce("Lien copié."), impossible);
}

const sentence = (e: ItemEvent) => `${e.actor ?? "Quelqu'un"} ${ACTIONS[e.action] ?? "a modifié l'élément"}`;

type Props = {
  recordingId: number;
  hubId: number;
  // Les requêtes de la page à recharger après un geste (mise en avant…).
  announce: Announce;
  // « ce message », « ce document » : le texte des confirmations.
  name: string;
  // La page où l'on tombe après un déplacement hors du projet.
  afterMove?: (targetProjectId: number) => string;
  // Le signet vit ailleurs sur la page (l'icône à côté du titre d'une liste).
  withoutBookmark?: boolean;
  // « Copier le lien » vit ailleurs sur la page (l'icône à côté du titre d'une liste).
  withoutLinkCopy?: boolean;
  // L'historique s'ouvre depuis un menu de la page : chaque nouvelle `demande` l'ouvre, et le focus revient à `retour`.
  history?: { request: number; return_to: RefObject<HTMLElement | null> };
  // Les gestes en une colonne de lignes de menu, au lieu d'une rangée de boutons.
  column?: boolean;
};

export function ItemActions({ recordingId, hubId, announce, name: name, afterMove, withoutBookmark, withoutLinkCopy, history: history, column: column }: Props) {
  const query = useRecordingActions(recordingId, hubId);
  const actions = query.data;
  // Les écrans voisins (ou une réponse inattendue) ne doivent rien casser.
  if (!actions || typeof actions.writable !== "boolean") return null;
  return <Body gestures={actions} recordingId={recordingId} hubId={hubId} announce={announce} name={name} afterMove={afterMove} withoutBookmark={withoutBookmark} withoutLinkCopy={withoutLinkCopy} history={history} column={column} />;
}

type Panel = "deplacer" | "copier" | "bibliotheque" | "lien" | "historique" | null;

function Body({ gestures: actions, recordingId, hubId, announce, name: name, afterMove, withoutBookmark, withoutLinkCopy, history: history, column: column }: Props & { gestures: RecordingActions }) {
  const b = column ? menuRowClass : buttonClass;
  // En colonne, chaque ligne porte son icône, comme un menu.
  const ic = (name: IconName) => (column ? <span className="inline-flex text-encre-douce"><Icon name={name} size={16} /></span> : null);
  const action = useRecordingAction(recordingId);
  const navigate = useNavigate();
  const [panel, setPanel] = useState<Panel>(null);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const panelTitle = useRef<HTMLHeadingElement>(null);
  const triggers = useRef<Partial<Record<Exclude<Panel, null>, HTMLButtonElement | null>>>({});

  const refusal = (e: unknown, defaultValue: string) => {
    const code = e instanceof ApiError ? e.code : "";
    setError(
      code === "read_only_project"
        ? "Tu lis ce projet sans pouvoir y écrire."
        : code === "spotlight_cap"
          ? "Dix éléments mis en avant au maximum sur la page du projet : retire-en un d'abord."
          : code === "spotlight_members_only"
            ? "Seuls les membres du projet peuvent mettre en avant."
            : code === "impersonation_refused"
              ? "Ce geste se fait en son nom propre, pas pendant une prise d'identité."
              : code === "not_shareable"
                ? "Cet élément ne peut pas être partagé par lien public."
                : defaultValue,
    );
    setNError((n) => n + 1);
  };

  const open = (p: Exclude<Panel, null>) => setPanel((current) => (current === p ? null : p));
  const close = () => {
    const p = panel;
    setPanel(null);
    if (p === "historique" && history) window.setTimeout(() => history.return_to.current?.focus());
    else if (p) window.setTimeout(() => triggers.current[p]?.focus());
  };
  const request = history?.request ?? 0;
  useEffect(() => {
    if (request > 0) setPanel("historique");
  }, [request]);
  useEffect(() => {
    if (panel) panelTitle.current?.focus();
  }, [panel]);

  const featured = () => {
    if (action.isPending) return;
    setError(null);
    const wanted = !actions.spotlighted;
    action.mutate(
      { hubId, path: "spotlight", method: wanted ? "POST" : "DELETE" },
      {
        onSuccess: () => announce(wanted ? `Mis en avant sur la page du projet.` : "Retiré de la page du projet."),
        onError: (e) => refusal(e, "La mise en avant n'a pas pu être enregistrée."),
      },
    );
  };

  // Le signet (v1 : « Signet » dans la barre de l'élément) : posé ou retiré par la même route que
  // la liste « Signets », aussi sur un projet qu'on ne fait que lire.
  const bookmark = () => {
    if (action.isPending) return;
    setError(null);
    const wanted = !actions.bookmarked;
    action.mutate(
      { hubId, path: "bookmark", method: wanted ? "POST" : "DELETE" },
      {
        onSuccess: () => announce(wanted ? "Signet posé." : "Signet retiré."),
        onError: (e) => refusal(e, "Le signet n'a pas pu être enregistré."),
      },
    );
  };

  return (
    <section id="gestes-de-l-element" aria-label="Autres gestes sur l'élément" className="flex flex-col gap-2 print:hidden">
      <ul className={column ? "m-0 flex list-none flex-col p-0" : "m-0 flex list-none flex-wrap items-center gap-2 p-0"}>
        {!withoutBookmark && (
          <li>
            <button type="button" aria-pressed={actions.bookmarked ?? false} aria-disabled={action.isPending || undefined} onClick={bookmark} className={b}>
              {ic("bookmarks")}
              {actions.bookmarked ? "Retirer le signet" : "Mettre un signet"}
            </button>
          </li>
        )}
        {(actions.spotlightable || (actions.spotlighted && actions.unspotlightable)) && (
          <li>
            <button type="button" aria-pressed={actions.spotlighted} aria-disabled={action.isPending || undefined} onClick={featured} className={b}>
              {ic("star")}
              {actions.spotlighted ? "Ne plus mettre en avant" : "Mettre en avant"}
            </button>
          </li>
        )}
        {actions.movable && (
          <li>
            <button ref={(n) => void (triggers.current.deplacer = n)} type="button" aria-expanded={panel === "deplacer"} onClick={() => open("deplacer")} className={b}>
              {ic("move")}
              Déplacer vers un autre projet
            </button>
          </li>
        )}
        {actions.library_movable && (
          <li>
            <button ref={(n) => void (triggers.current.bibliotheque = n)} type="button" aria-expanded={panel === "bibliotheque"} onClick={() => open("bibliotheque")} className={b}>
              {ic("library")}
              Ranger dans la Bibliothèque
            </button>
          </li>
        )}
        {actions.copyable && (
          <li>
            <button ref={(n) => void (triggers.current.copier = n)} type="button" aria-expanded={panel === "copier"} onClick={() => open("copier")} className={b}>
              {ic("copy")}
              Copier vers un autre projet
            </button>
          </li>
        )}
        {actions.shareable && (
          <li>
            <button ref={(n) => void (triggers.current.lien = n)} type="button" aria-expanded={panel === "lien"} onClick={() => open("lien")} className={b}>
              {ic("eye")}
              Lien public
            </button>
          </li>
        )}
        {!withoutLinkCopy && (
          <li>
            <button type="button" onClick={() => copyText(window.location.href, announce)} className={b}>
              {ic("link")}
              Copier le lien
            </button>
          </li>
        )}
        {!history && (
          <li>
            <button ref={(n) => void (triggers.current.historique = n)} type="button" aria-expanded={panel === "historique"} onClick={() => open("historique")} className={b}>
              {ic("hours")}
              Historique des modifications
            </button>
          </li>
        )}
      </ul>

      {(panel === "deplacer" || panel === "copier") && (
        <Destination
          copy={panel === "copier"}
          name={name}
          gestures={actions}
          title={panelTitle}
          inProgress={action.isPending}
          onCancel={close}
          onValidate={(projectId, nameProject) => {
            setError(null);
            const copy = panel === "copier";
            action.mutate(
              { hubId, path: copy ? "copy" : "move", method: copy ? "POST" : "PATCH", body: { target_project_id: projectId } },
              {
                onSuccess: () => {
                  if (copy) {
                    setPanel(null);
                    announce(`Copie faite dans le projet ${nameProject}.`);
                    window.setTimeout(() => triggers.current.copier?.focus());
                  } else {
                    navigate(afterMove ? afterMove(projectId) : `/projects/${projectId}`, { state: { announcement: `Déplacé dans le projet ${nameProject}.` } });
                  }
                },
                onError: (e) => refusal(e, copy ? "La copie n'a pas pu être faite." : "Le déplacement n'a pas pu être fait."),
              },
            );
          }}
        />
      )}

      {panel === "bibliotheque" && actions.library_movable && (
        <FileInLibrary
          ids={[recordingId]}
          name={name}
          title={panelTitle}
          onCancel={close}
          onFinished={(ranges, folder) => {
            const item = ranges[0];
            if (item) navigate(linkInLibrary(item), { state: { announcement: `Rangé dans la Bibliothèque : ${folder.path}.` } });
          }}
        />
      )}

      {panel === "lien" && actions.shareable && (
        <PublicLink gestures={actions} hubId={hubId} recordingId={recordingId} announce={announce} title={panelTitle} onClose={close} onRefusal={refusal} />
      )}

      {panel === "historique" && (
        <div role="region" aria-labelledby="historique-titre" className="rounded-xl border border-encre/10 bg-white p-4">
          <h2 id="historique-titre" ref={panelTitle} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
            Historique des modifications
          </h2>
          {actions.events.length === 0 ? (
            <p className="m-0 mt-2 text-sm text-texte-discret">Rien n'a encore été noté sur {name}.</p>
          ) : (
            <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0 text-sm text-encre">
              {actions.events.map((e) => (
                <li key={e.id} className="[overflow-wrap:anywhere]">
                  {sentence(e)} · <time dateTime={e.created_at}>{dateAndHour(e.created_at)}</time>
                </li>
              ))}
            </ul>
          )}
          <button type="button" onClick={close} className={`${buttonClass} mt-3`}>
            Fermer l'historique
          </button>
        </div>
      )}

      {actions.writable && actions.notified && (
        <p data-testid="notified" className={`m-0 text-sm text-texte-discret ${column ? "px-3 pb-2 pt-1" : ""}`}>
          {actions.notified.length > 0 ? (
            <>
              Prévenus : <span className="text-encre">{actions.notified.join(", ")}</span>
            </>
          ) : (
            "Personne n'a été prévenu"
          )}
        </p>
      )}

      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

function Destination({
  copy, name: name, gestures: actions, title: title, inProgress, onCancel, onValidate,
}: {
  copy: boolean;
  name: string;
  gestures: RecordingActions;
  title: React.RefObject<HTMLHeadingElement | null>;
  inProgress: boolean;
  onCancel: () => void;
  onValidate: (projectId: number, nameProject: string) => void;
}) {
  const [choice, setChoice] = useState("");
  const [missing, setMissing] = useState(false);
  const id = useId();
  const field = `${id}-projet`;
  const options = [
    { value: "", label: "Choisir un projet" },
    ...actions.destinations.map((d) => ({ value: String(d.id), label: d.hq ? `${d.name} (agenda du hub)` : d.name })),
  ];
  const verb = copy ? "Copier" : "Déplacer";
  return (
    <form
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
      onSubmit={(e) => {
        e.preventDefault();
        if (inProgress) return;
        const d = actions.destinations.find((x) => String(x.id) === choice);
        if (!d) {
          setMissing(true);
          window.setTimeout(() => document.getElementById(field)?.focus());
          return;
        }
        onValidate(d.id, d.name);
      }}
    >
      <h2 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        {copy ? `Copier ${name} vers un autre projet` : `Déplacer ${name} vers un autre projet`}
      </h2>
      {actions.destinations.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Tu n'écris dans aucun autre projet de ce hub.</p>
      ) : (
        <>
          <SearchableList
            label="Projet de destination"
            visibleLabel="text-sm font-bold text-encre"
            options={options}
            value={choice}
            onChoose={(v) => {
              setChoice(v);
              setMissing(false);
            }}
            inputId={field}
            invalid={missing}
            describedBy={missing ? `${id}-manque` : undefined}
          />
          {missing && (
            <p id={`${id}-manque`} className="m-0 text-sm font-bold text-alerte">
              Choisis le projet de destination.
            </p>
          )}
        </>
      )}
      <div className="flex flex-wrap gap-2">
        {actions.destinations.length > 0 && (
          <button type="submit" aria-disabled={inProgress || undefined} className="inline-flex min-h-11 items-center justify-center rounded-full bg-encre px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-prune">
            {verb}
          </button>
        )}
        <button type="button" onClick={onCancel} className={buttonClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function PublicLink({
  gestures: actions, hubId, recordingId, announce, title: title, onClose, onRefusal,
}: {
  gestures: RecordingActions;
  hubId: number;
  recordingId: number;
  announce: Announce;
  title: React.RefObject<HTMLHeadingElement | null>;
  onClose: () => void;
  onRefusal: (e: unknown, defaultValue: string) => void;
}) {
  const action = useRecordingAction(recordingId);
  const link = actions.public_link;
  const [comments, setComments] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const id = useId();
  // Le bouton qui bascule le lien (« Désactiver » puis « Réactiver ») : un seul
  // des deux existe à la fois, il reçoit le focus quand l'autre disparaît.
  const trigger = useRef<HTMLButtonElement>(null);
  const address = useRef<HTMLInputElement>(null);
  // Où poser le focus quand le lien aura changé (le bouton cliqué n'existe plus).
  const focusAfter = useRef<"bascule" | "adresse" | null>(null);
  useEffect(() => {
    const target = focusAfter.current;
    if (!target || !link) return;
    focusAfter.current = null;
    (target === "adresse" ? address.current : trigger.current)?.focus();
  }, [link?.active, link?.token]); // eslint-disable-line react-hooks/exhaustive-deps
  const create = () => {
    focusAfter.current = "adresse";
    action.mutate(
      { hubId, path: "public_link", method: "POST", body: { include_comments: actions.minutes_only ? false : comments } },
      {
        onSuccess: () => announce("Lien public créé."),
        onError: (e) => {
          focusAfter.current = null;
          onRefusal(e, "Le lien public n'a pas pu être créé.");
        },
      },
    );
  };
  const toggle = (active: boolean) => {
    focusAfter.current = "bascule";
    action.mutate(
      { hubId, path: "public_link", method: "PATCH", body: { active: active } },
      {
        onSuccess: () => {
          setConfirm(false);
          announce(active ? "Lien public réactivé." : "Lien public désactivé.");
        },
        onError: (e) => {
          focusAfter.current = null;
          onRefusal(e, "Le lien public n'a pas pu être modifié.");
        },
      },
    );
  };
  const copy = () => {
    if (link) copyText(link.url, announce);
  };
  return (
    <div role="region" aria-labelledby={`${id}-titre`} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4">
      <h2 id={`${id}-titre`} ref={title} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Lien public
      </h2>
      {!link ? (
        <>
          <p className="m-0 text-sm text-encre-douce">
            {actions.minutes_only
              ? "Le lien publie le compte rendu seul. Les commentaires ne sont jamais publiés."
              : "Toute personne qui a le lien peut lire cet élément, sans compte."}
          </p>
          {!actions.minutes_only && (
            <label className="inline-flex min-h-11 items-center gap-2 text-sm text-encre">
              <input type="checkbox" checked={comments} onChange={(e) => setComments(e.target.checked)} className="size-5" />
              Inclure les commentaires
            </label>
          )}
          <div>
            <button type="button" aria-disabled={action.isPending || undefined} onClick={() => !action.isPending && create()} className={buttonClass}>
              Obtenir un lien public
            </button>
          </div>
        </>
      ) : (
        <>
          <p className="m-0 text-sm text-encre">
            {link.active ? "Le lien est actif." : "Le lien est désactivé : l'adresse ne répond plus."}
            {!actions.minutes_only && (link.include_comments ? " Les commentaires sont inclus." : " Les commentaires ne sont pas inclus.")}
          </p>
          <label className="flex flex-col gap-1 text-sm font-bold text-encre">
            Adresse du lien
            <input ref={address} type="text" readOnly value={link.url} onFocus={(e) => e.currentTarget.select()} className="min-h-11 w-full max-w-xl rounded-lg border border-filet-champ bg-fond-vide px-3 text-sm font-normal text-encre-douce" />
          </label>
          <div className="flex flex-wrap gap-2">
            <button type="button" onClick={copy} className={buttonClass}>
              Copier le lien public
            </button>
            {link.active && (
              <a href={link.url} target="_blank" rel="noopener noreferrer" className={buttonClass}>
                Ouvrir
                <span className="sr-only"> (nouvel onglet)</span>
              </a>
            )}
            {link.active ? (
              <button ref={trigger} type="button" aria-expanded={confirm} onClick={() => setConfirm(true)} className={buttonClass}>
                Désactiver le lien
              </button>
            ) : (
              <button ref={trigger} type="button" aria-disabled={action.isPending || undefined} onClick={() => !action.isPending && toggle(true)} className={buttonClass}>
                Réactiver le lien
              </button>
            )}
          </div>
          {confirm && (
            <ConfirmationOnline
              text="Désactiver le lien public ? L'adresse ne répondra plus."
              label="Désactiver le lien"
              danger
              sending={action.isPending}
              onConfirm={() => toggle(false)}
              onCancel={() => {
                setConfirm(false);
                window.setTimeout(() => trigger.current?.focus());
              }}
            />
          )}
        </>
      )}
      <div>
        <button type="button" onClick={onClose} className={buttonClass}>
          Fermer
        </button>
      </div>
    </div>
  );
}
