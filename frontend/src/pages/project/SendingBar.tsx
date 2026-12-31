import { useEffect, useRef } from "react";
import type { Announce } from "./RecordingThread";

// La progression d'un envoi de fichier, lisible au lecteur d'écran : une vraie
// barre (`role="progressbar"`, valeur et texte de valeur) et une annonce polie
// tous les 25 %, jamais à chaque octet. `fraction` vaut 0 à 1 ; `preparation`
// dit que le fichier est encore lu pour son empreinte (avant le premier octet).
export const PERCENT = (fraction: number) => Math.min(100, Math.max(0, Math.floor(fraction * 100)));

export function SendingBar({
  name: name,
  fraction,
  preparation = false,
  announce,
}: {
  name: string;
  fraction: number;
  preparation?: boolean;
  announce?: Announce;
}) {
  const percent = PERCENT(fraction);
  const lastTier = useRef(0);
  useEffect(() => {
    if (preparation || !announce) return;
    const tier = Math.floor(percent / 25) * 25;
    if (tier > 0 && tier < 100 && tier > lastTier.current) {
      lastTier.current = tier;
      announce(`Envoi de ${name} : ${tier} %.`);
    }
  }, [percent, preparation, announce, name]);

  const text = preparation ? "Préparation du fichier…" : `${percent} %`;
  return (
    <div className="flex flex-col gap-1">
      <div
        role="progressbar"
        aria-label={`Envoi de ${name}`}
        aria-valuemin={0}
        aria-valuemax={100}
        {...(preparation ? { "aria-valuetext": text } : { "aria-valuenow": percent, "aria-valuetext": text })}
        className="h-2 w-full overflow-hidden rounded-full bg-encre/10"
      >
        <div className="h-full bg-encre transition-[width]" style={{ width: preparation ? "0%" : `${percent}%` }} />
      </div>
      <span aria-hidden="true" className="text-xs text-texte-discret">
        {text}
      </span>
    </div>
  );
}
