import { useEffect, useRef } from "react";
import type { Annoncer } from "./FilDuRecording";

// La progression d'un envoi de fichier, lisible au lecteur d'écran : une vraie
// barre (`role="progressbar"`, valeur et texte de valeur) et une annonce polie
// tous les 25 %, jamais à chaque octet. `fraction` vaut 0 à 1 ; `preparation`
// dit que le fichier est encore lu pour son empreinte (avant le premier octet).
export const POURCENT = (fraction: number) => Math.min(100, Math.max(0, Math.floor(fraction * 100)));

export function BarreEnvoi({
  nom,
  fraction,
  preparation = false,
  annoncer,
}: {
  nom: string;
  fraction: number;
  preparation?: boolean;
  annoncer?: Annoncer;
}) {
  const pourcent = POURCENT(fraction);
  const dernierPalier = useRef(0);
  useEffect(() => {
    if (preparation || !annoncer) return;
    const palier = Math.floor(pourcent / 25) * 25;
    if (palier > 0 && palier < 100 && palier > dernierPalier.current) {
      dernierPalier.current = palier;
      annoncer(`Envoi de ${nom} : ${palier} %.`);
    }
  }, [pourcent, preparation, annoncer, nom]);

  const texte = preparation ? "Préparation du fichier…" : `${pourcent} %`;
  return (
    <div className="flex flex-col gap-1">
      <div
        role="progressbar"
        aria-label={`Envoi de ${nom}`}
        aria-valuemin={0}
        aria-valuemax={100}
        {...(preparation ? { "aria-valuetext": texte } : { "aria-valuenow": pourcent, "aria-valuetext": texte })}
        className="h-2 w-full overflow-hidden rounded-full bg-loam-200"
      >
        <div className="h-full bg-encre transition-[width]" style={{ width: preparation ? "0%" : `${pourcent}%` }} />
      </div>
      <span aria-hidden="true" className="text-xs text-texte-discret">
        {texte}
      </span>
    </div>
  );
}
