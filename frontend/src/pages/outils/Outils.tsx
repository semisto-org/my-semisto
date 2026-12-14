import { useRef } from "react";
import { Link } from "react-router";
import { useOutils } from "../../api/outils";
import { Icon } from "../../ui/Icon";
import { carte, focus } from "../academy/CadreAcademy";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { Echec, echecInitial } from "../../ui/Echec";
import { versApp } from "./Sondages";

// « Outils d'équipe », d'après l'écran v1 `/team-tools` : une tuile par outil
// dont toute l'équipe se sert, sans droit d'app à porter, qui mène à sa
// sous-page. Le premier : les Sondages, avec le nombre de sondages ouverts.

export function Outils() {
  const requete = useOutils();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(d ? "outils" : echec ? "erreur" : null, titre);

  return (
    <div className="flex min-w-0 max-w-[1280px] flex-col gap-6">
      <header className="flex min-w-0 flex-col gap-1">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          {d?.title ?? "Outils d'équipe"}
        </h1>
        {d && <p className="m-0 text-encre-douce">{d.subtitle}</p>}
      </header>

      {echec ? (
        <Echec quoi="les outils d'équipe" requete={requete} testId="outils-echec" />
      ) : requete.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement…
        </p>
      ) : d ? (
        <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2" data-testid="outils">
          {d.tools.map((o) => (
            <li key={o.key}>
              <Link to={versApp(o.href)} className={`${carte} group flex min-h-11 items-start gap-4 p-5 no-underline ${focus}`} data-testid={`outil-${o.key}`}>
                <span aria-hidden="true" className="flex h-11 w-11 flex-none items-center justify-center rounded-xl bg-fond-vide text-encre-douce">
                  <Icon name="sondages" />
                </span>
                <span className="flex min-w-0 flex-1 flex-col gap-1">
                  <span className="flex flex-wrap items-center gap-2">
                    <span className="font-bold text-encre group-hover:underline">{o.title}</span>
                    {o.badge && (
                      <span className="rounded-full bg-tuile-pousse px-2 py-0.5 text-xs font-semibold text-ton-succes" data-testid={`outil-${o.key}-badge`}>
                        {o.badge}
                      </span>
                    )}
                  </span>
                  <span className="text-sm text-encre-douce">{o.description}</span>
                </span>
                <span aria-hidden="true" className="flex-none self-center text-texte-discret">
                  ›
                </span>
              </Link>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
