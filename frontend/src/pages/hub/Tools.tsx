import { useEffect, useRef, useState, type FormEvent } from "react";
import { useToggleTool, useNameTool, useToolSettings, type Tool } from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useRefusal } from "./SettingsLayout";

// Les Outils des Réglages du hub, d'après l'écran v1 `/hub_settings/tools`.
// Deux gestes, qui ne valent pas pour la même chose : le NOM vaut pour les
// prochains projets ; la BASCULE vaut tout de suite, dans tout le hub, y compris
// dans les projets qui ont déjà l'outil. Rien n'est supprimé : réactiver ramène
// l'outil et son contenu. Un outil posé par un autre outil (palette, liste de
// participants) n'a pas de bascule, il reste renommable. Admins du hub.

const usage = (n: number) => (n === 0 ? "Aucun projet ne l'utilise" : n === 1 ? "1 projet l'utilise" : `${n} projets l'utilisent`);

export function Tools() {
  const admin = useHubAdmin();
  const query = useToolSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame title="Outils" screen="outils" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
          </p>
          <section aria-labelledby="outils-liste" className="flex flex-col gap-3">
            <h2 id="outils-liste" className="m-0 text-lg font-bold text-encre">
              Outils des projets <span className="font-normal text-texte-discret">({d.tools.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Un nouveau nom vaut pour les prochains projets. Désactiver un outil le retire tout de suite de tous les projets du hub, y compris ceux qui
              l'ont déjà, et il cesse d'être proposé à l'installation. Rien n'est supprimé : le réactiver le ramène avec son contenu.
            </p>
            <ul className="m-0 flex list-none flex-col gap-3 p-0">
              {d.tools.map((o) => (
                <ToolRow key={o.key} tool={o} announce={setAnnouncement} />
              ))}
            </ul>
          </section>
        </>
      )}
    </SettingsFrame>
  );
}

function ToolRow({ tool, announce }: { tool: Tool; announce: (t: string) => void }) {
  const rename = useNameTool();
  const toggle = useToggleTool();
  const [name, setName] = useState(tool.custom_name ?? "");
  const [confirm, setConfirm] = useState(false);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const idT = `outil-${tool.key}-titre`;
  const nameId = `outil-${tool.key}-nom`;
  const { set: setError, message } = useRefusal(`${nameId}-erreur`);
  // Après une bascule, la liste relue redonne le bouton (son libellé change) : le focus y revient.
  const [returnFocus, setRenderFocus] = useState(0);
  useEffect(() => setName(tool.custom_name ?? ""), [tool.custom_name]);
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);
  useEffect(() => {
    if (returnFocus) trigger.current?.focus();
  }, [returnFocus, tool.active]);

  const save = (e: FormEvent) => {
    e.preventDefault();
    if (rename.isPending) return;
    const n = name.trim();
    if (n === (tool.custom_name ?? "")) return;
    setError(null);
    announce("");
    rename.mutate(
      { key: tool.key, name: n },
      {
        onSuccess: () => announce(n ? `Outil renommé en « ${n} » pour les prochains projets.` : `L'outil reprend son nom d'origine, « ${tool.default_name} ».`),
        onError: (x) => setError(`Pas renommé : ${reason(x, "réessaie.")}`),
      },
    );
  };

  const launchToggle = () => {
    if (toggle.isPending) return;
    const enable = !tool.active;
    setError(null);
    announce("");
    toggle.mutate(
      { key: tool.key, enabled: enable },
      {
        onSuccess: () => {
          setConfirm(false);
          announce(
            enable
              ? `« ${tool.name} » est de nouveau actif dans ce hub.`
              : `« ${tool.name} » est désactivé dans ce hub. Rien n'a été supprimé : le réactiver ramènera tout.`,
          );
          setRenderFocus((n) => n + 1);
        },
        onError: (x) => {
          setConfirm(false);
          setError(`L'outil n'a pas changé d'état : ${reason(x, "réessaie.")}`);
        },
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-3 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-1 basis-48 flex-col">
          <h3 id={idT} className="m-0 break-words text-lg font-bold text-encre">
            {tool.name}
          </h3>
          <span className="text-sm text-texte-discret">Par défaut : {tool.default_name}</span>
          {tool.togglable && tool.projects !== null && <span className="text-sm text-encre-douce">{usage(tool.projects)}</span>}
        </div>
        {tool.togglable && (
          <div className="flex items-center gap-3">
            <span className={`text-sm font-bold ${tool.active ? "text-ton-succes" : "text-ton-attention"}`}>{tool.active ? "Actif" : "Désactivé"}</span>
            {!confirm && (
              <button
                ref={trigger}
                type="button"
                onClick={() => (tool.active ? setConfirm(true) : launchToggle())}
                aria-disabled={toggle.isPending || undefined}
                aria-label={`${tool.active ? "Désactiver" : "Réactiver"} ${tool.name}`}
                className={`${buttonClass} ${tool.active ? "border border-encre/10 text-encre hover:bg-survol-liste" : "bg-encre text-white"} aria-disabled:opacity-60`}
              >
                {tool.active ? "Désactiver" : toggle.isPending ? "Réactivation…" : "Réactiver"}
              </button>
            )}
          </div>
        )}
      </div>
      {tool.togglable && tool.consequence && <p className="m-0 rounded-lg bg-tuile-ble px-3 py-2 text-sm text-ton-attention">{tool.consequence}</p>}
      {!tool.togglable && (
        <p className="m-0 text-sm text-texte-discret">Pas de bascule : cet outil se pose tout seul, à la demande d'un autre outil. Il reste renommable.</p>
      )}
      {confirm && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-fond-vide p-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Désactiver « {tool.name} » dans tout le hub ? L'outil quitte les projets qui l'ont, sans rien perdre : tu pourras le réactiver.
          </p>
          <button type="button" onClick={launchToggle} aria-disabled={toggle.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
            {toggle.isPending ? "Désactivation…" : "Désactiver l'outil"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      <form onSubmit={save} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={nameId} className={labelClass}>
            Nom pour les prochains projets
          </label>
          <input id={nameId} value={name} onChange={(e) => setName(e.target.value)} placeholder={tool.default_name} aria-describedby={`${nameId}-aide`} className={fieldClass} />
          <span id={`${nameId}-aide`} className="text-sm text-texte-discret">
            Vide, l'outil reprend son nom d'origine.
          </span>
        </div>
        <button
          type="submit"
          aria-disabled={rename.isPending || undefined}
          aria-label={`Enregistrer le nom de ${tool.name}`}
          className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste aria-disabled:opacity-60`}
        >
          {rename.isPending ? "Envoi…" : "Enregistrer"}
        </button>
        {message}
      </form>
    </li>
  );
}
