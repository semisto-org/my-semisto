import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useProjectSettings, useSettleTool, useRemoveTool, type Tool } from "../../api/projectSettings";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { help as helpClass, button as buttonClass, secondaryButton as secondaryButtonClass, card as cardClass, field as fieldClass, label as labelClass, focus, useAlert } from "./editing";

// « Réglages de l'outil », d'après la v1 (`tools#edit`, #808 / #825) : renommer
// l'outil dans CE projet (vidé, il reprend son nom par défaut dans le hub),
// l'adresse d'un lien externe ou d'une carte du Designer, la phrase d'un lien
// externe, les cases propres au type, et le retrait d'un outil vide. Réservé
// aux admins du projet et du hub. Les onglets, le Chat (chaque salon) et le
// Calendrier ont ce même écran.

const fieldErrorClass = "m-0 text-sm font-bold text-alerte";
const MISSING_ADDRESS = "Colle l'adresse du lien.";
const MISSING_CARD = "Colle l'adresse de la carte du Designer.";

const refusal = (e: unknown, defaultValue: string) => {
  if (!(e instanceof ApiError)) return defaultValue;
  switch (e.code) {
    case "project_admins_only":
      return "Seuls les admins du projet, ou du hub, règlent ses outils.";
    case "tool_not_empty":
      return "Cet outil contient du travail : retire-le d'abord de la liste des onglets, ou vide-le.";
    case "read_only_project":
      return "Tu lis ce projet sans pouvoir y écrire.";
    default: {
      const messages = (e.details as { error?: { messages?: string[] } }).error?.messages;
      return messages?.length ? `${defaultValue} ${messages.join(" ")}` : defaultValue;
    }
  }
};

export function ToolSettings() {
  const { id, toolId: currentToolId } = useParams();
  const projectId = Number(id);
  const toolId = Number(currentToolId);
  const valid = [projectId, toolId].every((n) => Number.isInteger(n) && n > 0);
  const query = useProjectSettings(projectId);
  const h1 = useRef<HTMLHeadingElement>(null);
  const r = query.data;
  // Un onglet, ou le Chat et le Calendrier (hors des onglets, mêmes réglages d'instance).
  const tool = r ? [...r.outils, ...r.outils_hors_onglets].find((o) => o.id === toolId) : undefined;
  const error = query.error instanceof ApiError ? query.error : null;
  const closed = !valid || (error && [403, 404].includes(error.status)) || (r && !tool);
  const back = valid ? `/projects/${projectId}/settings` : "/projects";
  const ready = Boolean(tool) || Boolean(closed) || query.isError;
  const set = useRef(false);
  useEffect(() => {
    if (!ready || set.current) return;
    set.current = true;
    h1.current?.focus();
  }, [ready]);

  return (
    <div className="flex max-w-[860px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={back} className={`inline-flex min-h-11 min-w-0 items-center gap-1 font-bold text-prune no-underline [overflow-wrap:anywhere] hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          Réglages du projet
        </Link>
        {r && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{r.projet.name}</span>}
      </nav>
      <h1 ref={h1} tabIndex={-1} className="m-0 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre focus:outline-none">
        Réglages de l'outil
      </h1>
      {closed ? (
        <p className="m-0 text-encre-douce">
          {error?.code === "project_admins_only" ? "Seuls les admins du projet, ou du hub, règlent ses outils." : "Cet outil est introuvable, ou tu n'y as pas accès."}{" "}
          <Link to={error?.status === 403 && valid ? `/projects/${projectId}` : back} className={`font-bold text-prune underline ${focus}`}>
            {error?.status === 403 && valid ? "Revenir au projet" : valid ? "Revenir aux réglages du projet" : "Voir les projets"}
          </Link>
        </p>
      ) : r && tool ? (
        <Form key={tool.id} projetId={projectId} hubId={r.projet.hub_id} outil={tool} retour={back} />
      ) : query.isError ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les réglages.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => h1.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement des réglages…
        </p>
      )}
    </div>
  );
}

function Form({ projetId: projectId, hubId, outil: tool, retour: back }: { projetId: number; hubId: number; outil: Tool; retour: string }) {
  const ids = useId();
  const navigate = useNavigate();
  const settle = useSettleTool(projectId, hubId);
  const remove = useRemoveTool(projectId, hubId);
  const [announcement, announce] = useAnnouncer();
  const [name, setName] = useState(tool.custom_name);
  const [url, setUrl] = useState(tool.url ?? "");
  const [description, setDescription] = useState(tool.description ?? "");
  const [checkboxes, setCheckboxes] = useState<Record<string, boolean>>(() => Object.fromEntries(tool.reglages.map((x) => [x.cle, x.actif])));
  const [errorUrl, setErrorUrl] = useState<string | null>(null);
  const [nErrors, setNErrors] = useState(0);
  const [alert, setAlert, nAlert] = useAlert();
  const [confirm, setConfirm] = useState(false);
  const fieldUrl = useRef<HTMLInputElement>(null);
  const removeButton = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (nErrors > 0) fieldUrl.current?.focus();
  }, [nErrors]);

  const link = tool.kind === "external_link";
  const defaultValue = tool.default_name;

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (settle.isPending) return;
    setAlert(null);
    if (tool.url_kind && !url.trim()) {
      setErrorUrl(tool.kind === "designer_map" ? MISSING_CARD : MISSING_ADDRESS);
      setNErrors((n) => n + 1);
      return;
    }
    setErrorUrl(null);
    settle.mutate(
      {
        outilId: tool.id,
        name: name.trim(),
        ...(tool.url_kind ? { url: url.trim() } : {}),
        ...(link ? { description: description.trim() } : {}),
        ...(tool.reglages.length > 0 ? { settings: checkboxes } : {}),
      },
      {
        onSuccess: () => announce("Réglages de l'outil enregistrés."),
        onError: (err) => {
          // Une adresse refusée (pas une carte du Designer) se dit sur son champ.
          if (tool.url_kind && err instanceof ApiError && err.status === 422) {
            const messages = (err.details as { error?: { messages?: string[] } }).error?.messages;
            setErrorUrl(messages?.length ? messages.join(" ") : "Cette adresse n'est pas valide.");
            setNErrors((n) => n + 1);
            return;
          }
          setAlert(refusal(err, "Les réglages n'ont pas pu être enregistrés. Ta saisie est gardée."));
        },
      },
    );
  };

  const removeTool = () => {
    if (remove.isPending) return;
    setAlert(null);
    remove.mutate(tool.id, {
      onSuccess: () => navigate(back, { state: { annonce: `${tool.name} retiré.` } }),
      onError: (err) => {
        setConfirm(false);
        setAlert(refusal(err, `${tool.name} n'a pas pu être retiré.`));
        window.setTimeout(() => removeButton.current?.focus());
      },
    });
  };

  return (
    <>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <form onSubmit={save} noValidate data-testid="tool-settings-form" className={`${cardClass} flex flex-col gap-4`}>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-nom`} className={labelClass}>
            Nom
          </label>
          <input id={`${ids}-nom`} type="text" value={name} placeholder={defaultValue} onChange={(e) => setName(e.target.value)} aria-describedby={`${ids}-nom-aide`} className={fieldClass} />
          <p id={`${ids}-nom-aide`} className={helpClass}>
            {link
              ? "Vide, l'onglet porte l'adresse du lien."
              : `Vide, l'outil reprend son nom par défaut dans ce hub : « ${defaultValue} ».`}
          </p>
        </div>

        {tool.url_kind && (
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-url`} className={labelClass}>
              {tool.kind === "designer_map" ? "URL de la carte sur le Semisto Designer" : "Adresse du lien"}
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

        {link && (
          <div className="flex flex-col gap-1">
            <label htmlFor={`${ids}-description`} className={labelClass}>
              Description
            </label>
            <textarea
              id={`${ids}-description`}
              rows={2}
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              aria-describedby={`${ids}-description-aide`}
              className={`${fieldClass} py-2`}
            />
            <p id={`${ids}-description-aide`} className={helpClass}>
              Une phrase pour dire ce qu'on trouve au bout du lien. Facultatif.
            </p>
          </div>
        )}

        {tool.reglages.length > 0 && (
          <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="tool-settings-fieldset">
            <legend className="p-0 text-sm font-bold text-encre">Réglages de cette instance</legend>
            <p className={helpClass}>Ces réglages ne valent que pour cet outil-ci, dans ce projet.</p>
            {tool.reglages.map((x) => (
              <label key={x.cle} className="flex min-h-11 cursor-pointer items-start gap-3">
                <input
                  type="checkbox"
                  checked={checkboxes[x.cle] ?? x.actif}
                  onChange={(e) => setCheckboxes((c) => ({ ...c, [x.cle]: e.target.checked }))}
                  className="mt-1 h-5 w-5 flex-none accent-prune"
                />
                <span className="flex flex-col">
                  <span className="text-[15px] font-bold text-encre">{x.libelle}</span>
                  <span className={helpClass}>{x.aide}</span>
                </span>
              </label>
            ))}
          </fieldset>
        )}

        <div className="flex flex-wrap items-center gap-3">
          <button type="submit" aria-disabled={settle.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {settle.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <Link to={back} className={`${secondaryButtonClass}`}>
            Annuler
          </Link>
        </div>
      </form>

      {alert && (
        <p key={nAlert} role="alert" className="m-0 rounded-lg bg-tuile-rose p-3 text-sm font-bold text-ton-erreur">
          {alert}
        </p>
      )}

      <section aria-labelledby={`${ids}-retrait`} className={`${cardClass} flex flex-col gap-3`}>
        <h2 id={`${ids}-retrait`} className="m-0 text-lg font-black text-encre">
          Retirer l'outil
        </h2>
        {tool.removable ? (
          <>
            <p className="m-0 text-sm text-encre-douce">
              {link ? "Un lien externe n'a pas de contenu à perdre : il peut quitter ce projet à tout moment." : "Cet outil ne contient rien : il peut quitter ce projet sans rien emporter."}
            </p>
            {confirm ? (
              <ConfirmationOnline
                texte={`Retirer « ${tool.name} » de ce projet ? L'outil disparaît des onglets ; on peut le réinstaller plus tard.`}
                libelle="Retirer"
                danger
                namedByQuestion
                envoi={remove.isPending}
                onConfirm={removeTool}
                onCancel={() => {
                  setConfirm(false);
                  window.setTimeout(() => removeButton.current?.focus());
                }}
              />
            ) : (
              <div>
                <button ref={removeButton} type="button" aria-expanded={false} onClick={() => setConfirm(true)} className={`${buttonClass} bg-white text-alerte ring-2 ring-inset ring-alerte`}>
                  {`Retirer ${tool.name}`}
                </button>
              </div>
            )}
          </>
        ) : (
          <p className="m-0 text-sm text-encre-douce" data-testid="tool-remove-blocked">
            {`« ${tool.name} » contient du travail. Vide-le d'abord, ou laisse-le en place et masque-le dans la liste des onglets avec la case « Afficher ».`}
          </p>
        )}
      </section>

    </>
  );
}
