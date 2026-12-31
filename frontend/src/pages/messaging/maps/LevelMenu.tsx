import { useRef } from "react";
import { useMapLevel, type Level, type MapRef } from "../../../api/mapRooms";
import { Icon } from "../../../ui/Icon";
import { menuItem as menuItemClass, FloatingMenu } from "../FloatingMenu";
import { whyRefused } from "./refusals";

const LEVELS = [
  { level: "all", icon: "bell", label: "Tous les messages", hint: "Chaque message te prévient." },
  { level: "mentions", icon: "at", label: "Seulement mes mentions", hint: "Quand quelqu'un écrit ton nom." },
  { level: "none", icon: "mute", label: "Rien", hint: "Ni alerte, ni pastille." },
] as const;

type Props = { hubId: number | null; map: MapRef; name: string; level: Level; onSaid: (sentence: string) => void; onFailed: (why: string) => void };

// What of a map's discussion reaches me: one choice for My Semisto and Terranova.
export function LevelMenu({ hubId, map, name, level, onSaid, onFailed }: Props) {
  const button = useRef<HTMLButtonElement>(null);
  const change = useMapLevel(hubId, map);
  const shown = (change.isPending && change.variables) || level;
  const current = LEVELS.find((l) => l.level === shown) ?? LEVELS[0];
  const choose = (next: Level) => {
    if (next === shown) return;
    change.mutate(next, {
      onSuccess: () => onSaid("Notifications réglées, ici et dans Terranova."),
      onError: (error) => onFailed(whyRefused(error, "Rien n'a changé.")),
    });
  };
  return (
    <FloatingMenu
      button={button}
      label={`Notifications de ${name} : ${current.label.toLowerCase()}`}
      trigger={{
        content: <Icon name={current.icon} size={20} />,
        title: `Notifications : ${current.label.toLowerCase()}`,
        className: `inline-flex h-11 w-11 flex-none items-center justify-center rounded-ligne hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune md:h-9 md:w-9 ${
          shown === "all" ? "text-texte-discret" : "bg-survol-liste text-encre"
        }`,
      }}
    >
      {(pick) => (
        <>
          <p className="m-0 px-4 pb-1 pt-2 text-pastille font-bold text-texte-discret">Ce qui te prévient</p>
          {LEVELS.map((l) => (
            <button key={l.level} type="button" role="menuitemradio" aria-checked={l.level === shown} onClick={pick(() => choose(l.level))} className={`${menuItemClass} gap-3 py-2`}>
              <Icon name={l.icon} size={18} />
              <span className="min-w-0 flex-1">
                <span className="block font-bold">{l.label}</span>
                <span className="block text-pastille text-texte-discret">{l.hint}</span>
              </span>
              {l.level === shown && (
                <span className="text-prune">
                  <Icon name="check" size={18} />
                </span>
              )}
            </button>
          ))}
        </>
      )}
    </FloatingMenu>
  );
}
