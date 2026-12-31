import { Link } from "react-router";
import type { Stamp } from "../../api/memberHome";
import alisma from "../../../../app/assets/images/my_semisto/alisma.webp";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import appleTree from "../../../../app/assets/images/my_semisto/pommier.webp";

// L'herbier de l'Espace Membre, partagé par l'accueil (le bandeau) et « Mon
// herbier » : un tampon (classes `hb-*` de la v1, `herbarium/_stamp`) et
// l'herbier encore vide (`herbarium/_empty`).

const PLANTS: Record<string, string> = { alisma, oxalis, pommier: appleTree };

export function EmptyHerbarium({ activities: activities }: { activities: boolean }) {
  return (
    <div className="hb-empty" data-testid="herbier-vide">
      <span className="hb-empty__discs" aria-hidden="true">
        <span />
        <span />
        <span />
      </span>
      <div className="hb-empty__text">
        <b>Ton herbier attend son premier tampon</b> Vis une activité ou engage-toi dans une mission Food Forest Heroes, le tampon se posera ici le jour venu.
        <div className="hb-empty__actions">
          {activities && (
            <Link to="/member/activities" className="mh-btn-ghost link-plain">
              Voir mes activités
            </Link>
          )}
          <a href="/app/member/missions" className="mh-btn-ghost link-plain">
            Voir les missions
          </a>
        </div>
      </div>
    </div>
  );
}

export const POLES: Record<string, string> = { academy: "Semisto Academy", heroes: "Food Forest Heroes" };

export function HerbariumStamp({ t, i }: { t: Stamp; i: number }) {
  const classes = `hb-stamp hb-stamp--${t.pole}${t.to_pick ? " hb-stamp--empty" : ""} hb-press link-plain`;
  const style = { ["--hb-tilt" as string]: `${t.inclinaison}deg`, ["--i" as string]: i };
  const testid = t.to_pick ? "herbier-a-cueillir" : "herbier-tampon";
  const content = (
    <>
      <span className="hb-stamp__disc" aria-hidden="true">
        {t.to_pick ? (
          "?"
        ) : (
          <>
            <span className="hb-stamp__year">{t.year}</span>
            <img src={PLANTS[t.plant]} alt="" loading="lazy" className={`hb-stamp__plant hb-stamp__plant--${t.plant}`} />
          </>
        )}
      </span>
      <span className="sr-only">{POLES[t.pole]} :</span>
      <b className="hb-stamp__title">{t.title}</b>
      <span className="hb-stamp__date">{t.date}</span>
    </>
  );
  return t.link ? (
    <a href={t.link} className={classes} style={style} title={t.title} data-testid={testid} data-pole={t.pole}>
      {content}
    </a>
  ) : (
    <div className={classes} style={style} title={t.title} data-testid={testid} data-pole={t.pole}>
      {content}
    </div>
  );
}
