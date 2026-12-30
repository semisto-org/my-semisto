import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import {
  useShowTool,
  useAddTool,
  useOrderTools,
  useRenameTool,
  useRemoveTool,
  type Tool,
  type ProjectSettings as Data,
} from "../../api/projectSettings";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, label as labelClass, focus, useAlert } from "./editing";

// Les onglets du projet, d'après la v1 (`projects/edit`) : afficher ou masquer,
// renommer, réordonner (boutons Monter et Descendre, sans glisser-déposer),
// ajouter un outil (messages, tâches, documents, rétrospective, lien externe) et retirer un
// lien externe. Les réglages propres à un outil (adresse, description, options,
// retrait d'un outil vide) ont leur écran : « Réglages de l'outil ».

const cardTitleClass = "m-0 text-lg font-black text-encre";
const fieldErrorClass = "m-0 text-sm font-bold text-alerte";

const refusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, changent ses onglets.";
    case "url_required":
      return "Un lien externe a besoin d'une adresse.";
    case "tool_not_installable":
      return "Cet outil n'est pas proposé dans ce hub.";
    case "tool_not_empty":
      return "Cet outil contient des éléments : il se masque, il ne se retire pas.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaultValue} ${messages.join(" ")}` : defaultValue;
    }
  }
};

type Section = { r: Data; announce: (t: string) => void };

export function Tabs({ r, announce }: Section) {
  const ids = useId();
  const title = useRef<HTMLHeadingElement>(null);
  const show = useShowTool(r.projet.id, r.projet.hub_id);
  const order = useOrderTools(r.projet.id, r.projet.hub_id);
  const rename = useRenameTool(r.projet.id, r.projet.hub_id);
  const remove = useRemoveTool(r.projet.id, r.projet.hub_id);
  const [alert, setAlert, nAlert] = useAlert();
  const [inProgress, setInProgress] = useState<number | null>(null);
  const [names, setNames] = useState<Record<number, string>>({});
  const [toRemove, setToRemove] = useState<number | null>(null);
  // Annuler la confirmation (bouton ou Échap) rend le focus au bouton « Retirer ».
  const removeButtons = useRef(new Map<number, HTMLButtonElement>());
  const [renderFocusA, setRenderFocusA] = useState<{ id: number; n: number } | null>(null);
  useEffect(() => {
    if (renderFocusA) removeButtons.current.get(renderFocusA.id)?.focus();
  }, [renderFocusA]);
  const cancelRemoval = (id: number) => {
    setToRemove(null);
    setRenderFocusA((x) => ({ id, n: (x?.n ?? 0) + 1 }));
  };
  // Le focus suit le geste : un bouton Monter ou Descendre garde le sien
  // (l'élément ne change pas, il est clé par id) ; un retrait le rend au titre.
  const name = (o: Tool) => names[o.id] ?? o.custom_name;
  const edited = r.outils.filter((o) => name(o).trim() !== o.custom_name.trim());

  const toggle = (tool: Tool) => {
    if (show.isPending) return;
    setAlert(null);
    setInProgress(tool.id);
    show.mutate(
      { outilId: tool.id, enabled: !tool.enabled },
      {
        onSuccess: () => announce(tool.enabled ? `${tool.name} masqué.` : `${tool.name} affiché.`),
        onError: (e) => setAlert(refusal(e, `${tool.name} n'a pas pu être ${tool.enabled ? "masqué" : "affiché"}.`)),
        onSettled: () => setInProgress(null),
      },
    );
  };

  const move = (index: number, direction: -1 | 1) => {
    if (order.isPending) return;
    const target = index + direction;
    if (target < 0 || target >= r.outils.length) return;
    const tool = r.outils[index];
    if (!tool) return;
    const ordering = r.outils.map((o) => o.id);
    ordering.splice(index, 1);
    ordering.splice(target, 0, tool.id);
    setAlert(null);
    order.mutate(ordering, {
      onSuccess: () => announce(`${tool.name} est en position ${target + 1} sur ${r.outils.length}.`),
      onError: (e) => setAlert(refusal(e, "L'ordre des onglets n'a pas pu être changé.")),
    });
  };

  const saveNames = async (e: FormEvent) => {
    e.preventDefault();
    if (rename.isPending || edited.length === 0) return;
    setAlert(null);
    try {
      for (const o of edited) await rename.mutateAsync({ outilId: o.id, name: name(o).trim() });
      setNames({});
      announce(edited.length === 1 ? "Nom de l'onglet enregistré." : "Noms des onglets enregistrés.");
    } catch (err) {
      setAlert(refusal(err, "Les noms n'ont pas tous pu être enregistrés. Ta saisie est gardée."));
    }
  };

  const removeLink = (tool: Tool) => {
    if (remove.isPending) return;
    setAlert(null);
    remove.mutate(tool.id, {
      onSuccess: () => {
        setToRemove(null);
        setRenderFocusA(null);
        announce(`${tool.name} retiré.`);
        title.current?.focus();
      },
      onError: (e) => setAlert(refusal(e, `${tool.name} n'a pas pu être retiré.`)),
    });
  };

  return (
    <section aria-labelledby={`${ids}-titre`} className={`${cardClass} flex flex-col gap-4`}>
      <h2 id={`${ids}-titre`} ref={title} tabIndex={-1} className={`${cardTitleClass} focus:outline-none`}>
        Onglets
      </h2>
      <p id={`${ids}-aide`} className="m-0 text-sm text-encre-douce">
        Masque les outils dont tu ne te sers pas, renomme-les et choisis leur ordre. Un outil masqué garde tout son contenu.
      </p>
      {r.outils.length === 0 ? (
        <p className="m-0 text-encre-douce">Ce projet n'a encore aucun outil.</p>
      ) : (
        <form onSubmit={saveNames} className="flex flex-col gap-3">
          <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-describedby={`${ids}-aide`}>
            {r.outils.map((o, i) => (
              <li key={o.id} className="flex flex-col gap-2 rounded-lg border border-encre/14 bg-white p-2">
                <div className="flex flex-wrap items-center gap-2">
                  <label className="flex min-h-11 min-w-0 flex-1 basis-48 flex-col justify-center gap-0.5 text-xs text-texte-discret">
                    <span className="sr-only">{`Nom de l'onglet ${o.name}`}</span>
                    <input
                      type="text"
                      value={name(o)}
                      placeholder={o.default_name}
                      onChange={(e) => setNames((x) => ({ ...x, [o.id]: e.target.value }))}
                      className={fieldClass}
                    />
                  </label>
                  <label className="flex min-h-11 cursor-pointer items-center gap-2 text-[15px] text-encre">
                    <input
                      type="checkbox"
                      checked={o.enabled}
                      aria-label={`Afficher ${o.name}`}
                      aria-disabled={show.isPending || undefined}
                      onChange={() => toggle(o)}
                      className="h-5 w-5 flex-none accent-prune"
                    />
                    <span aria-hidden="true">Afficher</span>
                    {inProgress === o.id && <span className="flex-none text-xs text-texte-discret">Enregistrement…</span>}
                  </label>
                  <span className="flex flex-none items-center gap-1">
                    <button
                      type="button"
                      aria-label={`Monter ${o.name}`}
                      aria-disabled={i === 0 || order.isPending || undefined}
                      onClick={() => move(i, -1)}
                      className={`${secondaryButtonClass} min-w-11 px-2`}
                    >
                      <span aria-hidden="true">↑</span>
                    </button>
                    <button
                      type="button"
                      aria-label={`Descendre ${o.name}`}
                      aria-disabled={i === r.outils.length - 1 || order.isPending || undefined}
                      onClick={() => move(i, 1)}
                      className={`${secondaryButtonClass} min-w-11 px-2`}
                    >
                      <span aria-hidden="true">↓</span>
                    </button>
                  </span>
                </div>
                {o.url && <p className="m-0 break-all text-xs text-texte-discret">{o.url}</p>}
                <div>
                  <Link to={`/projects/${r.projet.id}/settings/tools/${o.id}`} className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-prune underline ${focus}`}>
                    {`Réglages de ${o.name}`}
                  </Link>
                </div>
                {o.removable &&
                  (toRemove === o.id ? (
                    <ConfirmationOnline
                      texte={`Retirer « ${o.name} » du projet ?`}
                      libelle="Retirer"
                      danger
                      envoi={remove.isPending}
                      onConfirm={() => removeLink(o)}
                      onCancel={() => cancelRemoval(o.id)}
                      namedByQuestion
                    />
                  ) : (
                    <div>
                      <button
                        type="button"
                        ref={(el) => {
                          if (el) removeButtons.current.set(o.id, el);
                          else removeButtons.current.delete(o.id);
                        }}
                        onClick={() => setToRemove(o.id)}
                        className={`${buttonClass} text-alerte underline`}
                      >
                        {`Retirer ${o.name}`}
                      </button>
                    </div>
                  ))}
              </li>
            ))}
          </ul>
          <div>
            <button type="submit" aria-disabled={rename.isPending || edited.length === 0 || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
              {rename.isPending ? "Enregistrement…" : "Enregistrer les noms"}
            </button>
          </div>
        </form>
      )}
      {r.outils_hors_onglets.length > 0 && <ToolsOutsideTabs r={r} />}
      {r.ajoutables.length > 0 && <AddATool r={r} announce={announce} renderToTitle={() => title.current?.focus()} />}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
    </section>
  );
}

// Le Chat (un lien par salon) et le Calendrier n'ont pas d'onglet : leurs réglages d'instance (nom, abonnement
// d'office d'un salon, tâches datées d'un calendrier, retrait d'une instance vide) s'ouvrent d'ici.
function ToolsOutsideTabs({ r }: { r: Data }) {
  const id = useId();
  return (
    <section aria-labelledby={`${id}-titre`} className="flex flex-col gap-2 border-t border-encre/10 pt-4" data-testid="outils-hors-onglets">
      <h3 id={`${id}-titre`} className="m-0 text-base font-black text-encre">
        Chat et Calendrier
      </h3>
      <p className="m-0 text-sm text-encre-douce">Ces outils n'ont pas d'onglet. Leurs réglages se changent ici : nom, options, retrait quand ils sont vides.</p>
      <ul className="m-0 flex list-none flex-col gap-1 p-0">
        {r.outils_hors_onglets.map((o) => (
          <li key={o.id}>
            <Link to={`/projects/${r.projet.id}/settings/tools/${o.id}`} className={`inline-flex min-h-11 items-center px-2 text-sm font-bold text-prune underline ${focus}`}>
              {`Réglages de ${o.name}`}
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}

export function AddATool({ r, announce, renderToTitle }: Section & { renderToTitle: () => void }) {
  const ids = useId();
  const add = useAddTool(r.projet.id, r.projet.hub_id);
  const fieldUrl = useRef<HTMLInputElement>(null);
  const [kind, setKind] = useState(r.ajoutables[0]?.kind ?? "");
  const [name, setName] = useState("");
  const [url, setUrl] = useState("");
  const [errorUrl, setErrorUrl] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const chosen = (r.ajoutables.find((a) => a.kind === kind) ?? r.ajoutables[0])!;

  // L'outil ajouté sort de la liste : on garde un choix qui existe encore.
  useEffect(() => {
    const first = r.ajoutables[0];
    if (first && !r.ajoutables.some((a) => a.kind === kind)) setKind(first.kind);
  }, [r.ajoutables, kind]);
  useEffect(() => {
    if (nErrors > 0) fieldUrl.current?.focus();
  }, [nErrors]);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    setAlert(null);
    if (chosen.url_required && !url.trim()) {
      setErrorUrl(chosen.kind === "designer_map" ? "Colle l'adresse de la carte du Designer." : "Colle l'adresse du lien.");
      setNErrors((n) => n + 1);
      return;
    }
    setErrorUrl(null);
    add.mutate(
      { kind: chosen.kind, ...(name.trim() ? { name: name.trim() } : {}), ...(chosen.url_required ? { url: url.trim() } : {}) },
      {
        onSuccess: () => {
          setName("");
          setUrl("");
          announce(`${chosen.label} ajouté.`);
          // Le dernier outil ajoutable vient d'être posé : le formulaire disparaît
          // avec son bouton, le focus revient au titre « Onglets ».
          if (chosen.kind !== "external_link" && r.ajoutables.length === 1) renderToTitle();
        },
        onError: (err) => {
          // Une adresse refusée (pas une carte du Designer) se dit sur son champ.
          if (chosen.url_required && err instanceof ApiError && err.status === 422 && err.code === "invalid") {
            setErrorUrl(refusal(err, "Cette adresse n'est pas valide."));
            setNErrors((n) => n + 1);
            return;
          }
          setAlert(refusal(err, `${chosen.label} n'a pas pu être ajouté.`));
        },
      },
    );
  };

  return (
    <form onSubmit={send} noValidate aria-labelledby={`${ids}-titre`} className="flex flex-col gap-3 border-t border-encre/10 pt-4">
      <h3 id={`${ids}-titre`} className="m-0 text-base font-black text-encre">
        Ajouter un outil
      </h3>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-kind`} className={labelClass}>
          Outil
        </label>
        <select id={`${ids}-kind`} value={kind} onChange={(e) => setKind(e.target.value)} className={fieldClass}>
          {r.ajoutables.map((a) => (
            <option key={a.kind} value={a.kind}>
              {a.label}
            </option>
          ))}
        </select>
      </div>
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={labelClass}>
          Nom (facultatif)
        </label>
        <input id={`${ids}-nom`} type="text" value={name} onChange={(e) => setName(e.target.value)} className={fieldClass} />
      </div>
      {chosen.url_required && (
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-url`} className={labelClass}>
            {chosen.kind === "designer_map" ? "URL de la carte sur le Semisto Designer" : "Adresse du lien"}
          </label>
          <input
            ref={fieldUrl}
            id={`${ids}-url`}
            type="url"
            inputMode="url"
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            aria-invalid={errorUrl ? true : undefined}
            aria-describedby={errorUrl ? `${ids}-url-erreur` : undefined}
            className={fieldClass}
          />
          {errorUrl && (
            <p key={nErrors} id={`${ids}-url-erreur`} role="alert" className={fieldErrorClass}>
              {errorUrl}
            </p>
          )}
        </div>
      )}
      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}
      <div>
        <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {add.isPending ? "Ajout…" : "Ajouter"}
        </button>
      </div>
    </form>
  );
}
