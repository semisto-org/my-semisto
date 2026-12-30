import { useRef } from "react";
import { ApiError } from "../../api/client";
import { useMyHerbarium } from "../../api/memberHome";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { EmptyHerbarium, POLES, HerbariumStamp } from "./Herbarium";
import "../../styles/herbarium.css";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";

// « Mon herbier » de l'Espace Membre v2, d'après l'écran My Semisto
// (my_semisto/herbarium/show.html.erb) : un tampon par activité vécue, rangé
// par année du plus récent au plus ancien, et d'abord les cercles vides des
// rendez-vous à venir. Les classes `mp-*`, `mh-*` et `hb-*` sont celles de la v1.

const plural = (n: number, a: string, several: string) => (n <= 1 ? a : several);

export function MyHerbarium() {
  const query = useMyHerbarium();
  const title = useRef<HTMLHeadingElement>(null);
  const h = query.data;
  const refusal = query.error instanceof ApiError ? query.error : null;
  useFocusToArrival(h ? "herbier" : refusal?.status === 404 ? "sans-fiche" : refusal?.status === 403 ? "reserve" : query.isError ? "erreur" : null, title);

  if (!h)
    return (
      <div className="flex max-w-2xl flex-col gap-4 pb-10">
        
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-encre focus:outline-none">
          Mon herbier
        </h1>
        {refusal?.status === 404 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce">
            Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
          </p>
        ) : refusal?.status === 403 ? (
          <p className="m-0 rounded-2xl border border-encre/10 bg-white p-5 text-encre-douce" data-testid="herbier-reserve">
            L'herbier est réservé aux membres de l'association.{" "}
            <a href="/my/designs" className="font-semibold text-prune underline">
              Voir mes designs
            </a>
          </p>
        ) : initialFailure(query) ? (
          <Failure quoi="ton herbier" query={query} testId="herbier-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de ton herbier…
          </p>
        )}
      </div>
    );

  const c = h.compteurs;
  return (
    <div className="hb-page mx-auto max-w-5xl pb-10" data-testid="mon-herbier">
      
      <section className="mp-hero" data-testid="herbier-entete">
        <div className="mp-hero__text">
          <p className="mh-eyebrow">Ton chemin dans la forêt comestible</p>
          <h1 ref={title} tabIndex={-1} className="mp-hero__title focus:outline-none">
            Mon herbier
          </h1>
          <p className="mp-hero__lead">Chaque activité vécue laisse un tampon. Les cercles vides t'attendent.</p>
          {!h.vide && (
            <ul className="mp-stats" data-testid="herbier-compteurs">
              <li>
                <b>{c.cueillis}</b> {plural(c.cueillis, "tampon cueilli", "tampons cueillis")}
              </li>
              {c.depuis && (
                <li>
                  depuis <b>{c.depuis}</b>
                </li>
              )}
              {c.a_cueillir > 0 && (
                <li>
                  <b>{c.a_cueillir}</b> à cueillir
                </li>
              )}
            </ul>
          )}
        </div>
        <img src={oxalis} alt="" className="mp-hero__pic" width={210} height={262} />
      </section>

      {h.vide ? (
        <div className="mh-section">
          <EmptyHerbarium activites={h.activites} />
        </div>
      ) : (
        <ul className="hb-legend" aria-label="Les couleurs des tampons">
          <li className="hb-legend__academy">
            <i aria-hidden="true" />
            {POLES.academy}
          </li>
          <li className="hb-legend__heroes">
            <i aria-hidden="true" />
            {POLES.heroes}
          </li>
        </ul>
      )}

      {h.a_cueillir.length > 0 && (
        <section className="mh-section" aria-labelledby="herbier-a-cueillir" data-testid="herbier-section-a-cueillir">
          <div className="hb-year">
            <h2 id="herbier-a-cueillir">À cueillir</h2>
            <span>{h.a_cueillir.length} rendez-vous</span>
          </div>
          <p className="hb-note">Tes prochains rendez-vous. Le tampon se pose le jour venu.</p>
          <div className="hb-grid">
            {h.a_cueillir.map((t, i) => (
              <HerbariumStamp key={t.cle} t={t} i={i} />
            ))}
          </div>
        </section>
      )}

      {h.annees.map(({ annee: year, tampons: stamps }) => (
        <section key={year} className="mh-section" aria-labelledby={`herbier-${year}`} data-testid={`herbier-annee-${year}`}>
          <div className="hb-year">
            <h2 id={`herbier-${year}`}>{year}</h2>
            <span>{plural(stamps.length, `${stamps.length} tampon`, `${stamps.length} tampons`)}</span>
          </div>
          <div className="hb-grid">
            {stamps.map((t, i) => (
              <HerbariumStamp key={t.cle} t={t} i={i} />
            ))}
          </div>
        </section>
      ))}

      <footer className="mh-foot">
        <span className="mh-foot__motto">Un herbier se remplit à la main, une saison après l'autre.</span>
        <span>Chaque activité vécue y pose son tampon, tout seul.</span>
      </footer>
    </div>
  );
}
