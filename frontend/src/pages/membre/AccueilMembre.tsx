import { useEffect, useRef, useState } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAccueilMembre, useInvitationAnnuaire, type AccueilMembre as Donnees, type Billet, type Tampon, type Visage } from "../../api/memberHome";
import { montant } from "../../lib/semos";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/espace-membre.css";
import alisma from "../../../../app/assets/images/my_semisto/alisma.webp";
import foretComestible from "../../../../app/assets/images/my_semisto/foret-comestible.webp";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import pommier from "../../../../app/assets/images/my_semisto/pommier.webp";

// L'accueil de l'Espace Membre v2, « l'accueil vivant » de la refonte « forêt
// comestible », d'après l'écran My Semisto (app/views/my_semisto/dashboard/) :
// la scène (le ciel suit le moment, les strates épinglées sur l'aquarelle, les
// racines dans le sol), ce qui t'attend (billets, sondages, invitation à
// l'annuaire, quête), l'herbier, le bocal de Semos et les mercis, les nouvelles
// du mois, les nouveaux visages. Les classes `mh-*` et `hb-*` sont celles de la
// v1 (styles/espace-membre.css). Les écrans pas encore portés s'ouvrent en v1.

const PLANTES: Record<string, string> = { alisma, oxalis, pommier };

// Les lucioles de la nuit, aux places de la v1.
const LUCIOLES: [number, number, number][] = [
  [52, 62, 0],
  [60, 46, 2.1],
  [70, 70, 4.4],
  [78, 54, 1.2],
  [86, 66, 3.3],
  [30, 72, 5.1],
  [40, 58, 6.2],
];

// Où chaque strate est épinglée sur l'illustration : [x %, y %, étiquette à droite].
const EPINGLES: Record<string, [number, number, boolean]> = { canopee: [47, 12, false], arbustes: [22, 44, true], herbacees: [47, 74, false] };

const MOIS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"];

const fr = (options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: "UTC", ...options });
const jourDe = (iso: string) => new Date(`${iso}T00:00:00Z`);
const heuresDeJour = (h: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 1 }).format(h);

function Fleche() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      <path d="M5 12h14M13 6l6 6-6 6" />
    </svg>
  );
}

// Un visage : la photo, sinon les initiales sur la couleur stable du membre.
function Face({ v }: { v: Visage }) {
  return (
    <span className="mh-face" style={{ background: v.couleur }} title={v.nom}>
      {v.avatar_url ? <img src={v.avatar_url} alt="" /> : <span aria-hidden="true">{v.initiales}</span>}
    </span>
  );
}

export function AccueilMembre() {
  const requete = useAccueilMembre();
  const titre = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const sansFiche = requete.error instanceof ApiError && requete.error.status === 404;
  // Le titre (le salut de la scène, ou « Espace membre » sans données) prend le focus à l'arrivée.
  useFocusALArrivee(d && !d.vers_designs ? "accueil" : sansFiche ? "sans-fiche" : requete.isError ? "erreur" : null, titre);
  // Comme la v1 (`redirect_holder_home`), un porteur de jardin qui n'est pas
  // membre de l'association arrive sur ses designs, encore en v1.
  useEffect(() => {
    if (d?.vers_designs) window.location.replace("/my/designs");
  }, [d?.vers_designs]);
  if (d?.vers_designs) return null;

  if (!d)
    return (
      <div className="flex max-w-2xl flex-col gap-4 pb-10">
        <h1 ref={titre} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none">
          Espace membre
        </h1>
        {requete.isPending ? (
          <p role="status" className="m-0 text-loam-600">
            Chargement de ton accueil…
          </p>
        ) : sansFiche ? (
          <p className="m-0 rounded-2xl border border-loam-900/10 bg-white p-5 text-loam-700">
            Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.
          </p>
        ) : (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger ton accueil.</p>
            <button
              type="button"
              onClick={() => void requete.refetch()}
              className="inline-flex min-h-11 items-center rounded-lg bg-brand-600 px-4 text-[15px] font-bold text-white focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Réessayer
            </button>
          </div>
        )}
      </div>
    );

  return (
    <div className="pb-10" data-testid="accueil-membre">
      <Scene d={d} titre={titre} />
      <Attend d={d} />
      <Herbier d={d} />
      <section className="mh-section mh-duo">
        <div className="mh-fade" style={{ ["--i" as string]: 1 }}>
          <Bocal d={d} />
        </div>
        {d.mercis.length > 0 ? (
          <div className="mh-fade" style={{ ["--i" as string]: 2 }} data-testid="accueil-mercis">
            <h2 className="mh-h2 mb-3">Les mercis de la semaine</h2>
            <div className="mh-thanks">
              {d.mercis.map((m, i) => (
                <figure key={i} className="mh-thank m-0" data-testid="accueil-merci">
                  <figcaption className="mh-thank__who">
                    <Face v={m.de} />
                    {m.de.prenom} à {m.a ? m.a.prenom : "toi"}
                  </figcaption>
                  <blockquote className="mh-thank__note m-0">« {m.note} »</blockquote>
                  <a href={m.mission.lien} className="mh-thank__mission link-plain" title={m.mission.titre}>
                    {m.mission.titre}
                  </a>
                </figure>
              ))}
            </div>
          </div>
        ) : (
          <Nouveaux d={d} compact />
        )}
      </section>
      <Nouvelles d={d} />
      {d.mercis.length > 0 && (
        <section className="mh-section">
          <Nouveaux d={d} compact={false} />
        </section>
      )}
      <footer className="mh-foot">
        <span className="mh-foot__motto">En route vers l'ère des forêts comestibles</span>
        <span>Une question ? Écris-nous, on te répond.</span>
      </footer>
    </div>
  );
}

// ── La scène ──────────────────────────────────────────────────────────────
function Scene({ d, titre }: { d: Donnees; titre: React.RefObject<HTMLHeadingElement | null> }) {
  const s = d.scene;
  const nuit = d.moment === "nuit";
  return (
    <section className="mh-scene" data-moment={d.moment} data-testid="accueil-scene" aria-labelledby="accueil-salut">
      {s.etoiles.map(([x, y, delai], i) => (
        <span key={i} className="mh-star" style={{ left: `${x}%`, top: `${y}%`, animationDelay: `${delai}s` }} aria-hidden="true" />
      ))}
      <span className="mh-astre" aria-hidden="true" />

      <div className="mh-scene__inner">
        <div className="mh-hello">
          <p className="mh-eyebrow">{s.date}</p>
          <h1 ref={titre} className="mh-title focus:outline-none" id="accueil-salut" tabIndex={-1}>
            {s.salut}
          </h1>
          <p className="mh-lead" data-testid="accueil-saison">
            {s.saison}
            {s.prochain && ` ${s.prochain}`}
          </p>
          <div className="mh-ctas">
            <a className="mh-cta mh-cta--main" href="#ce-qui-t-attend">
              Ce qui m'attend
            </a>
            <a href="/my/directory" className="mh-cta mh-cta--ghost link-plain">
              Voir les membres
            </a>
          </div>

          {/* Les strates, en liste sur le téléphone (les épingles n'y tiennent pas). */}
          <div className="mh-strates-list">
            {s.strates.map((strate) => (
              <a key={strate.cle} href={strate.lien} className="link-plain">
                <b>{strate.nom}</b>
                <span>{strate.detail}</span>
              </a>
            ))}
          </div>

          <ol className="mh-months" aria-label="La longueur des jours, mois par mois">
            {s.heures_de_jour.map((h, i) => (
              <li key={i} aria-current={i + 1 === s.mois ? "date" : undefined} title={`${MOIS[i]} : ${heuresDeJour(h)} h de jour`}>
                <i style={{ height: `${Math.round(h * 2.6)}px` }} aria-hidden="true" />
                <span aria-hidden="true">{MOIS[i]?.[0]}</span>
                <span className="sr-only">
                  {MOIS[i]} : {heuresDeJour(h)} h de jour
                </span>
              </li>
            ))}
          </ol>
          <p className="mh-months__caption">Ce mois-ci, {heuresDeJour(s.heures_de_jour[s.mois - 1] ?? 0)} h de lumière par jour.</p>
        </div>

        <div className="mh-forest">
          <img
            src={foretComestible}
            alt="Une forêt comestible en aquarelle : grands arbres fruitiers, arbustes à petits fruits et plantes herbacées au sol."
            width={1600}
            height={1217}
            fetchPriority="high"
          />
          {nuit &&
            LUCIOLES.map(([x, y, delai], i) => (
              <span key={i} className="mh-fly" style={{ left: `${x}%`, top: `${y}%`, animationDelay: `${delai}s` }} aria-hidden="true" />
            ))}
          {s.strates.map((strate) => {
            const [x, y, droite] = EPINGLES[strate.cle] ?? [50, 50, false];
            return (
              <div
                key={strate.cle}
                className={`mh-pin${droite ? " mh-pin--right" : ""}`}
                style={{ left: `${x}%`, top: `${y}%` }}
                data-testid={`accueil-strate-${strate.cle}`}
              >
                <a href={strate.lien} className="mh-pin__label link-plain">
                  <span className="mh-pin__name">{strate.nom}</span>
                  {strate.detail}
                </a>
                <span className="mh-pin__line" aria-hidden="true" />
                <span className="mh-pin__dot" aria-hidden="true" />
              </div>
            );
          })}
        </div>
      </div>

      <div className="mh-sol" data-testid="accueil-racines">
        <svg viewBox="0 0 520 84" fill="none" stroke="currentColor" strokeWidth="1.4" strokeLinecap="round" aria-hidden="true">
          <path d="M260 0c-4 22-30 32-62 42s-60 24-72 42M260 0c6 24 36 28 70 40s58 28 66 44M260 0c0 28-4 50-14 84M200 44c-16 4-30 13-40 28M330 42c18 0 32 8 44 20M246 58c-16 9-22 18-26 26" />
          <path d="M110 0c-2 18-20 30-40 40M110 0c4 20 22 28 38 42M430 0c-2 15-16 26-34 33M430 0c6 18 20 26 36 37" opacity=".7" />
        </svg>
        <p className="mh-sol__text">
          <span className="mh-sol__label">Racines</span>
          <span className="mh-sol__main">{s.racines.principal}</span>
          <span>{s.racines.details.join(" · ")}</span>
          {s.racines.carte && (
            <a href="/my/card" className="mh-sol__card link-plain" data-testid="accueil-carte">
              Ma carte de membre
              <Fleche />
            </a>
          )}
        </p>
      </div>
    </section>
  );
}

// ── Ce qui t'attend ───────────────────────────────────────────────────────
function Attend({ d }: { d: Donnees }) {
  return (
    <section className="mh-section focus:outline-none" id="ce-qui-t-attend" tabIndex={-1} data-testid="accueil-attend">
      <div className="mh-section__head">
        <div>
          <h2 className="mh-h2">Ce qui t'attend</h2>
          <p className="mh-sub">Tes prochains rendez-vous dans la forêt comestible.</p>
        </div>
        {d.activites && (
          <a href="/my/academy" className="mh-more">
            Toutes mes activités
          </a>
        )}
      </div>

      {d.billets.length > 0 ? (
        <div className="mh-tickets" data-count={d.billets.length}>
          {d.billets.map((b, i) => (
            <Ticket key={b.activite_id} b={b} lead={i === 0 && d.billets.length > 1} index={i} />
          ))}
        </div>
      ) : (
        <div className="mh-empty" data-testid="accueil-billets-vide">
          <img src={alisma} alt="" width={64} height={80} />
          <div>
            <b>Rien de prévu pour l'instant.</b> Une activité, une mission ou un chantier participatif, et ton prochain billet apparaîtra ici.
          </div>
        </div>
      )}

      {d.sondages.length > 0 && (
        <div className="mt-6 rounded-2xl border border-brand-100 bg-brand-50/60 px-5 py-4" data-testid="polls-awaiting">
          <p className="m-0 text-sm font-semibold text-loam-900">
            {d.sondages.length === 1 ? "Un sondage attend ta réponse" : `${d.sondages.length} sondages attendent ta réponse`}
          </p>
          <ul className="m-0 mt-2 flex list-none flex-col gap-1.5 p-0">
            {d.sondages.map((p) => (
              <li key={p.id}>
                <a href={p.lien} className="inline-flex min-h-11 flex-wrap items-center gap-x-2 text-sm" data-testid="poll-awaiting-link">
                  <span className="font-medium text-brand-700">{p.titre}</span>
                  {p.jusqu_au && <span className="text-loam-500">avant le {fr({ day: "numeric", month: "short" }).format(jourDe(p.jusqu_au))}</span>}
                  <span className="text-brand-700" aria-hidden="true">
                    →
                  </span>
                </a>
              </li>
            ))}
          </ul>
        </div>
      )}

      <Annuaire ouverte={d.invitation_annuaire} />
      {d.quete && <Quete d={d} />}
    </section>
  );
}

// Un billet perforé : un rendez-vous à venir (ou en cours).
function Ticket({ b, lead, index }: { b: Billet; lead: boolean; index: number }) {
  const jour = b.jour ? jourDe(b.jour) : null;
  return (
    <a
      href={b.lien}
      className={`mh-ticket mh-fade link-plain${lead ? " mh-ticket--lead" : ""}`}
      style={{ ["--i" as string]: index }}
      data-testid="accueil-billet"
    >
      <span className="mh-ticket__stub" aria-hidden={jour ? "true" : "false"}>
        {jour ? (
          <>
            <span className="mh-ticket__day">{jour.getUTCDate()}</span>
            <span className="mh-ticket__month">{fr({ month: "short" }).format(jour).replace(".", "")}</span>
            <span className="mh-ticket__weekday">{fr({ weekday: "long" }).format(jour)}</span>
          </>
        ) : (
          <span className="mh-ticket__month">Date à venir</span>
        )}
      </span>
      <span className="mh-ticket__body">
        <span className="mh-ticket__pole">Semisto Academy</span>
        <span className="mh-ticket__title">{b.nom}</span>
        <span className="mh-ticket__meta">
          {jour && <span className="sr-only">{fr({ weekday: "long", day: "numeric", month: "long" }).format(jour)}, </span>}
          {[b.heures, b.lieu].filter(Boolean).join(" · ")}
        </span>
        <span className="mh-ticket__foot">
          {b.visages.length > 0 || b.autres > 0 ? (
            <span className="flex items-center gap-2">
              <span className="mh-faces">
                {b.visages.map((v) => (
                  <Face key={v.id} v={v} />
                ))}
                {b.autres > 0 && <span className="mh-face mh-face--more">+{b.autres}</span>}
              </span>
              <span className="sr-only">{b.inscrits === 1 ? "1 personne inscrite" : `${b.inscrits} personnes inscrites`}</span>
            </span>
          ) : (
            <span />
          )}
          {b.compte_a_rebours && <span className="mh-countdown">{b.compte_a_rebours}</span>}
        </span>
      </span>
    </a>
  );
}

// L'invitation à l'annuaire, puis ce que la v1 dit après le geste (son avis
// flash) : la réponse remplace l'invitation et prend le focus.
function Annuaire({ ouverte }: { ouverte: boolean }) {
  const [fait, setFait] = useState<"join" | "snooze" | null>(null);
  const retour = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (fait) retour.current?.focus();
  }, [fait]);
  return (
    <>
      {ouverte && !fait && <InvitationAnnuaire onFait={setFait} />}
      {/* Le focus y est posé après le rendu (effet) : la phrase est lue une fois, à l'arrivée. */}
      {fait && (
        <p
          ref={retour}
          tabIndex={-1}
          className="m-0 mt-6 rounded-2xl border border-loam-900/10 bg-white p-5 text-sm text-loam-700 focus:outline-2 focus:outline-brand-600"
          data-testid="directory-invite-done"
        >
          {fait === "join" ? (
            <>
              Tu apparais maintenant dans l'annuaire. Ajoute une photo, ta ville et tes compétences pour qu'on te trouve facilement.{" "}
              <a href="/my/profile" className="font-semibold text-brand-700 underline">
                Compléter ma fiche
              </a>
            </>
          ) : (
            "C'est noté, on te le reproposera dans un mois."
          )}
        </p>
      )}
    </>
  );
}

// L'invitation à rejoindre l'annuaire : s'y ajouter d'un clic, ou dans un mois.
function InvitationAnnuaire({ onFait }: { onFait: (geste: "join" | "snooze") => void }) {
  const geste = useInvitationAnnuaire(onFait);
  return (
    <section
      className="mt-6 flex flex-col gap-4 rounded-2xl border border-l-4 border-loam-900/10 border-l-feuille-600 bg-white p-5 sm:flex-row sm:items-center"
      data-testid="directory-invite"
    >
      <div className="min-w-0 flex-1">
        <h2 className="m-0 text-base font-semibold text-loam-900">Tu n'es pas encore dans l'annuaire</h2>
        <p className="m-0 mt-0.5 text-sm text-loam-600">
          Ajoute-toi pour que les autres membres te trouvent par tes compétences et ta région. Tu pourras compléter ta fiche ou te retirer à tout moment depuis
          Mon Profil.
        </p>
        {geste.isError && (
          <p role="alert" className="m-0 mt-2 text-sm font-bold text-danger-700">
            Ça n'a pas marché. Réessaie dans un instant.
          </p>
        )}
      </div>
      <div className="flex flex-none flex-wrap items-center gap-2">
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("snooze")}
          className="min-h-11 rounded-xl px-4 text-sm font-semibold text-loam-600 hover:bg-loam-100 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="directory-invite-snooze"
        >
          Plus tard
        </button>
        <button
          type="button"
          aria-disabled={geste.isPending || undefined}
          onClick={() => !geste.isPending && geste.mutate("join")}
          className="min-h-11 rounded-xl bg-brand-600 px-4 text-sm font-semibold text-white hover:bg-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600"
          data-testid="directory-invite-join"
        >
          M'ajouter à l'annuaire
        </button>
      </div>
    </section>
  );
}

// La quête du Welcome Day : trois pas, le badge « Semeur ».
function Quete({ d }: { d: Donnees }) {
  const q = d.quete;
  if (!q) return null;
  if (q.etat === "gagnee")
    return (
      <section className="mt-6 rounded-2xl border border-loam-900/10 bg-white p-5" data-testid="welcome-quest-done">
        <p className="m-0 font-[family-name:var(--font-display)] text-xl text-brand-800">Badge Semeur gagné</p>
        <p className="m-0 text-sm text-loam-600">Tu as fait tes premiers pas chez les Food Forest Heroes. La suite : une mission qui te parle.</p>
        <a href="/my/missions/journey" className="mt-1 inline-flex min-h-11 items-center text-sm font-semibold text-brand-700 hover:underline">
          Mon parcours
        </a>
      </section>
    );
  return (
    <section className="mt-6 overflow-hidden rounded-2xl border border-loam-900/10 bg-white" data-testid="welcome-quest">
      <div className="bg-brand-50 px-5 py-4">
        <h2 className="m-0 font-[family-name:var(--font-display)] text-xl font-medium text-brand-800">Ta quête de Semeur</h2>
        <p className="m-0 text-sm text-loam-600">
          Trois pas pour rejoindre les Food Forest Heroes, faisables aujourd'hui. {q.faits} sur {q.total}.
        </p>
      </div>
      <ol className="m-0 list-none divide-y divide-loam-100 p-0">
        {q.pas.map((pas, i) => (
          <li key={pas.cle} className="flex flex-wrap items-center gap-3 px-5 py-3" data-testid={`quest-step-${pas.cle}`}>
            <span
              className={`flex h-7 w-7 flex-none items-center justify-center rounded-full text-sm font-semibold ${pas.fait ? "bg-brand-600 text-white" : "border border-loam-300 text-loam-500"}`}
              aria-hidden="true"
            >
              {pas.fait ? "✓" : i + 1}
            </span>
            <div className="min-w-0 flex-1">
              <p className={`m-0 text-sm font-semibold ${pas.fait ? "text-loam-500 line-through" : "text-loam-800"}`}>
                {pas.titre}
                {pas.fait && <span className="sr-only"> (fait)</span>}
              </p>
              <p className="m-0 text-xs text-loam-500">{pas.aide}</p>
            </div>
            {!pas.fait && pas.action && (
              <a href={pas.action.lien} className="inline-flex min-h-11 flex-none items-center text-sm font-semibold text-brand-700 hover:underline">
                {pas.action.libelle}
              </a>
            )}
          </li>
        ))}
      </ol>
    </section>
  );
}

// ── Mon herbier : les derniers tampons, puis les cercles à cueillir ────────
function Herbier({ d }: { d: Donnees }) {
  const h = d.herbier;
  return (
    <section className="mh-section" data-testid="accueil-herbier">
      <div className="mh-section__head">
        <div>
          <h2 className="mh-h2">Mon herbier</h2>
          <p className="mh-sub">Chaque activité vécue laisse un tampon. Les cercles vides t'attendent.</p>
        </div>
        {!h.vide && (
          <a href="/my/herbarium" className="mh-more" data-testid="accueil-herbier-ouvrir">
            Ouvrir mon herbier
          </a>
        )}
      </div>
      {h.vide ? (
        <div className="hb-empty" data-testid="herbier-vide">
          <span className="hb-empty__discs" aria-hidden="true">
            <span />
            <span />
            <span />
          </span>
          <div className="hb-empty__text">
            <b>Ton herbier attend son premier tampon</b> Vis une activité ou engage-toi dans une mission Food Forest Heroes, le tampon se posera ici le jour
            venu.
            <div className="hb-empty__actions">
              {d.activites && (
                <a href="/my/academy" className="mh-btn-ghost link-plain">
                  Voir mes activités
                </a>
              )}
              <a href="/app/member/missions" className="mh-btn-ghost link-plain">
                Voir les missions
              </a>
            </div>
          </div>
        </div>
      ) : (
        <div className="hb-strip">
          {h.tampons.map((t, i) => (
            <TamponHerbier key={t.cle} t={t} i={i} />
          ))}
        </div>
      )}
    </section>
  );
}

const POLES: Record<string, string> = { academy: "Semisto Academy", heroes: "Food Forest Heroes" };

function TamponHerbier({ t, i }: { t: Tampon; i: number }) {
  const classes = `hb-stamp hb-stamp--${t.pole}${t.a_cueillir ? " hb-stamp--empty" : ""} hb-press link-plain`;
  const style = { ["--hb-tilt" as string]: `${t.inclinaison}deg`, ["--i" as string]: i };
  const testid = t.a_cueillir ? "herbier-a-cueillir" : "herbier-tampon";
  const contenu = (
    <>
      <span className="hb-stamp__disc" aria-hidden="true">
        {t.a_cueillir ? (
          "?"
        ) : (
          <>
            <span className="hb-stamp__year">{t.annee}</span>
            <img src={PLANTES[t.plante]} alt="" loading="lazy" className={`hb-stamp__plant hb-stamp__plant--${t.plante}`} />
          </>
        )}
      </span>
      <span className="sr-only">{POLES[t.pole]} :</span>
      <b className="hb-stamp__title">{t.titre}</b>
      <span className="hb-stamp__date">{t.date}</span>
    </>
  );
  return t.lien ? (
    <a href={t.lien} className={classes} style={style} title={t.titre} data-testid={testid} data-pole={t.pole}>
      {contenu}
    </a>
  ) : (
    <div className={classes} style={style} title={t.titre} data-testid={testid} data-pole={t.pole}>
      {contenu}
    </div>
  );
}

// ── Le bocal de Semos ─────────────────────────────────────────────────────
function Bocal({ d }: { d: Donnees }) {
  const b = d.bocal;
  const dialogue = useRef<HTMLDialogElement>(null);
  const graines = b.ouvert && b.portefeuille ? b.graines : [];
  const bocal = (
    <svg viewBox="0 0 200 220" aria-hidden="true">
      <rect className="mh-jar__lid" x="62" y="10" width="76" height="22" rx="6" />
      <path className="mh-jar__glass" d="M56 36h88c10 0 16 8 16 18v128c0 18-14 30-32 30H72c-18 0-32-12-32-30V54c0-10 6-18 16-18z" />
      {graines.map(([x, y, r, teinte], i) => (
        <ellipse key={i} className={`mh-seed mh-seed--${teinte}`} cx={x} cy={y} rx="8.5" ry="5.5" transform={`rotate(${r} ${x} ${y})`} />
      ))}
      <path className="mh-jar__shine" d="M60 60c-4 30-4 80 0 120" />
    </svg>
  );

  if (b.ouvert)
    return (
      <div className="mh-jar" data-testid="semos-wallet-card">
        {bocal}
        <div className="min-w-0">
          <p className="mh-eyebrow">Mon bocal de Semos</p>
          {b.portefeuille ? (
            <>
              <Link to="/semos" className="mh-jar__amount link-plain">
                {montant(b.solde_cents)} <small>Semos</small>
                <span className="sr-only">, ouvrir mon portefeuille</span>
              </Link>
              <p className="mh-jar__tagline">Chaque graine, c'est du temps donné à une forêt comestible.</p>
              {b.lignes.length > 0 && (
                <div className="mh-jar__lines">
                  {b.lignes.map((l, i) => (
                    <div key={i}>
                      <span>{l.libelle}</span>
                      <b className={l.montant_cents < 0 ? "is-out" : undefined}>{montant(l.montant_cents, { signe: true })}</b>
                    </div>
                  ))}
                </div>
              )}
              <div className="mh-jar__actions">
                <Link to="/semos/send" className="link-plain">
                  Envoyer
                </Link>
                <Link to="/marketplace?filter=semisto" className="link-plain">
                  Dépenser
                </Link>
                <a href="/my/semos/guide" className="link-plain">
                  Le guide
                </a>
              </div>
            </>
          ) : (
            <>
              <p className="mh-jar__tagline">Accepte la charte et ton bocal reçoit ses premières graines.</p>
              <div className="mh-jar__actions">
                <a href="/my/semos" className="link-plain">
                  Activer mon portefeuille
                </a>
                <a href="/my/semos/guide" className="link-plain">
                  Le guide
                </a>
              </div>
            </>
          )}
        </div>
      </div>
    );

  return (
    <div>
      <button
        type="button"
        onClick={() => dialogue.current?.showModal()}
        className="mh-jar mh-jar--soon"
        aria-haspopup="dialog"
        aria-label="En savoir plus sur les Semos"
      >
        {bocal}
        <span className="block min-w-0">
          <span className="mh-eyebrow block">Mon bocal de Semos</span>
          <span className="mh-jar__amount block">0 Semos</span>
          <span className="mh-jar__tagline block">Bientôt, chaque coup de main déposera une graine dans ton bocal.</span>
          <span className="mh-jar__actions">
            <span>En savoir plus</span>
          </span>
        </span>
      </button>
      <dialog
        ref={dialogue}
        aria-labelledby="bocal-titre"
        onClick={(e) => e.target === e.currentTarget && dialogue.current?.close()}
        className="m-auto w-[min(28rem,calc(100vw-2rem))] rounded-2xl p-0 backdrop:bg-loam-900/40"
      >
        <div className="h-1.5 w-full bg-brand-600" />
        <div className="p-6">
          <h2 id="bocal-titre" className="mh-modal-title m-0">
            Les Semos
          </h2>
          <div className="mt-4 flex flex-col gap-3 text-sm leading-relaxed text-loam-600">
            <p className="m-0">
              Les Semos sont la monnaie complémentaire du mouvement Semisto. Ils reconnaissent ton engagement et ta participation aux activités, chantiers et
              événements.
            </p>
            <p className="m-0">
              Tu pourras bientôt utiliser tes Semos pour bénéficier de réductions sur les activités, échanger des plants dans la pépinière, et bien plus encore.
            </p>
          </div>
          <p className="mh-notice mt-4">Cette fonctionnalité est en cours de développement. Reste à l'écoute !</p>
          <button type="button" onClick={() => dialogue.current?.close()} className="mh-btn-main mt-5 w-full">
            Compris !
          </button>
        </div>
      </dialog>
    </div>
  );
}

// ── Les nouveaux visages ──────────────────────────────────────────────────
function Nouveaux({ d, compact }: { d: Donnees; compact: boolean }) {
  const n = d.nouveaux;
  return (
    <div className={`mh-commu mh-fade${compact ? " mh-commu--compact" : ""}`} style={{ ["--i" as string]: 2 }} data-testid="accueil-nouveaux">
      <div className="mh-commu__text">
        <p className="mh-eyebrow">L'annuaire</p>
        <h2 className="mh-commu__title">{n.length === 0 ? "Les membres de Semisto" : n.length === 1 ? "Un nouveau visage" : `${n.length} nouveaux visages`}</h2>
        <p>
          {n.length > 0
            ? "Ils ont rejoint Semisto ces dernières semaines. Un petit mot de bienvenue fait toujours plaisir."
            : "Une compétence à trouver, un covoiturage, une greffe à apprendre ? L'annuaire te met en lien."}
        </p>
        <a href="/my/directory" className="mh-btn-ghost link-plain">
          Ouvrir l'annuaire
          <Fleche />
        </a>
      </div>
      {n.length > 0 && (
        <div className="mh-mosaic">
          {n.map((v) => {
            const contenu = (
              <>
                <Face v={v} />
                <span>{v.prenom}</span>
                {v.ville && <small>{v.ville}</small>}
              </>
            );
            // Sans fiche dans l'annuaire, le visage ne mène nulle part.
            return v.lien ? (
              <a key={v.id} href={v.lien} className="link-plain" data-testid="accueil-nouveau">
                {contenu}
              </a>
            ) : (
              <span key={v.id} data-testid="accueil-nouveau">
                {contenu}
              </span>
            );
          })}
        </div>
      )}
    </div>
  );
}

// ── Les nouvelles du mois ─────────────────────────────────────────────────
function Nouvelles({ d }: { d: Donnees }) {
  const n = d.nouvelles;
  if (!n) return null;
  return (
    <section className="mh-section">
      <article className="mh-edito mh-fade" style={{ ["--i" as string]: 3 }} data-testid="accueil-nouvelles">
        <div className="mh-edito__text">
          <p className="mh-eyebrow">Les nouvelles du mois</p>
          <h2 className="mh-edito__title">{n.titre}</h2>
          <p className="mh-edito__by">{n.par}</p>
          {/* Une nouvelle longue est coupée (fondu en bas) : la suite s'ouvre sur sa page. */}
          <div className={`mh-edito__body relative${n.longue ? " max-h-60 overflow-hidden" : ""}`} data-testid="accueil-nouvelles-corps">
            <div className="prose prose-sm max-w-none text-loam-700" dangerouslySetInnerHTML={{ __html: n.corps_html }} />
            {n.longue && <div className="pointer-events-none absolute inset-x-0 bottom-0 h-20 bg-gradient-to-t from-white to-transparent" aria-hidden="true" />}
          </div>
          {n.longue && (
            <a href={n.lien} className="mh-more mt-3 inline-flex items-center gap-1.5" data-testid="accueil-nouvelles-suite">
              Lire la suite
              <Fleche />
            </a>
          )}
        </div>
        <div className="mh-edito__pic" aria-hidden="true">
          <img src={pommier} alt="" width={200} height={308} />
        </div>
      </article>
    </section>
  );
}
