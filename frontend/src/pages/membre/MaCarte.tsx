import { useEffect, useId, useRef, useState, type FormEvent, type PointerEvent } from "react";
import { ApiError } from "../../api/client";
import { Echec, echecInitial } from "../../ui/Echec";
import { useMemberCard, useUpdateCard, type MemberCard } from "../../api/memberProfile";
import { useAnnouncer } from "../../lib/announce";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { offrirCarte } from "./carteImage";
import { Avis, EnteteProfil, erreursDe, messageDe, refusMembre } from "./ProfilCommun";
import alisma from "../../../../app/assets/images/my_semisto/alisma.webp";
import foretComestible from "../../../../app/assets/images/my_semisto/foret-comestible.webp";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import pommier from "../../../../app/assets/images/my_semisto/pommier.webp";

// « Ma carte de membre » de l'Espace Membre v2, d'après la v1 /my/card
// (`my_semisto/member_card/show` et `member_card_controller.js`) : la carte
// suit la main (ou le téléphone qu'on penche), se retourne d'un geste, et se
// fait à l'image du membre (plante, couleur de fruit, phrase, verso). Les
// réglages s'appliquent en direct, « Enregistrer » les garde, « Ajouter à mon
// téléphone » en fait une image. Rien ne bouge quand on a demandé moins d'animations.

const PLANTES: Record<string, string> = { pommier, alisma, oxalis, foret: foretComestible };
const FICHIER = "carte-de-membre-semisto.png";

export function MaCarte() {
  const requete = useMemberCard();
  const h1 = useRef<HTMLHeadingElement>(null);
  const c = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(c ? "ma-carte" : echec ? "ma-carte-echec" : null, h1);
  const code = requete.error instanceof ApiError ? requete.error.code : null;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-5xl flex-col pb-10" data-testid="ma-carte">
      <EnteteProfil h1={h1} courant="card" carte />
      <div>
        {echec ? (
          (refusMembre(code, "La carte de membre est réservée aux membres de l'association.") ?? (
            <Echec quoi="ta carte" requete={requete} testId="profile-echec" />
          ))
        ) : !c ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de ta carte…
          </p>
        ) : (
          <Carte c={c} />
        )}
      </div>
      <footer className="mh-foot">
        <span className="mh-foot__motto">Une carte, des racines dans une forêt comestible.</span>
        <span>Elle se met à jour toute seule, à chaque activité et chaque cotisation.</span>
      </footer>
    </div>
  );
}

type Reglages = { plant: string; fruit: string; phrase: string; show_stamps: boolean; show_semos: boolean };
const reglagesDe = (c: MemberCard): Reglages => ({
  plant: c.plant,
  fruit: c.fruit,
  phrase: c.phrase ?? "",
  show_stamps: c.show_stamps,
  show_semos: c.show_semos,
});

const calme = () => typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

function Carte({ c }: { c: MemberCard }) {
  const enregistrer = useUpdateCard();
  const [r, setR] = useState<Reglages>(() => reglagesDe(c));
  const [retournee, setRetournee] = useState(false);
  const [annonce, annoncer] = useAnnouncer();
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  // Le refus de la phrase est porté par son champ, qui prend le focus à chaque refus.
  const [erreurPhrase, setErreurPhrase] = useState<{ texte: string; n: number } | null>(null);
  const champPhrase = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (erreurPhrase) champPhrase.current?.focus();
  }, [erreurPhrase]);
  const [offre, setOffre] = useState(false);
  const tilt = useRef<HTMLDivElement>(null);
  const flip = useRef<HTMLDivElement>(null);
  const face = useRef<HTMLDivElement>(null);
  const plante = useRef<HTMLImageElement>(null);
  const nom = useRef<HTMLSpanElement>(null);
  const phraseRef = useRef<HTMLSpanElement>(null);
  const demande = useRef(false);
  const id = useId();
  const phrase = r.phrase.trim();

  // Le relief suit le téléphone qu'on penche (pointeur grossier), sauf si l'on
  // a demandé moins d'animations ; iOS ne le donne qu'après un geste.
  const pencher = (x: number, y: number) => {
    const s = flip.current?.style;
    if (!s) return;
    s.setProperty("--ry", `${((x - 0.5) * 24).toFixed(2)}deg`);
    s.setProperty("--rx", `${((0.5 - y) * 18).toFixed(2)}deg`);
    s.setProperty("--gx", (x * 100).toFixed(1));
    s.setProperty("--gy", (y * 100).toFixed(1));
    tilt.current?.classList.add("is-moving");
  };
  const orientation = useRef((e: DeviceOrientationEvent) => {
    if (e.gamma == null || e.beta == null) return;
    pencher(Math.min(Math.max((e.gamma + 30) / 60, 0), 1), Math.min(Math.max((e.beta - 20) / 50, 0), 1));
  });
  useEffect(() => {
    const ecoute = orientation.current;
    const Orientation = (window as { DeviceOrientationEvent?: { requestPermission?: unknown } }).DeviceOrientationEvent;
    if (!calme() && Orientation && typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches && typeof Orientation.requestPermission !== "function") {
      window.addEventListener("deviceorientation", ecoute);
    }
    return () => window.removeEventListener("deviceorientation", ecoute);
  }, []);
  const demanderOrientation = () => {
    const Orientation = (window as { DeviceOrientationEvent?: { requestPermission?: () => Promise<string> } }).DeviceOrientationEvent;
    if (demande.current || calme() || typeof Orientation?.requestPermission !== "function") return;
    demande.current = true;
    Orientation.requestPermission()
      .then((etat) => {
        if (etat === "granted") window.addEventListener("deviceorientation", orientation.current);
      })
      .catch(() => {});
  };

  const suivre = (e: PointerEvent<HTMLDivElement>) => {
    if (calme() || e.pointerType === "touch" || !tilt.current) return;
    const b = tilt.current.getBoundingClientRect();
    pencher((e.clientX - b.left) / b.width, (e.clientY - b.top) / b.height);
  };
  const reposer = () => {
    tilt.current?.classList.remove("is-moving");
    ["--rx", "--ry", "--gx", "--gy"].forEach((n) => flip.current?.style.removeProperty(n));
  };
  const retourner = () => {
    demanderOrientation();
    setRetournee((t) => !t);
  };

  // Un réglage change la carte en direct : le recto pour la plante, le fruit
  // et la phrase, le verso pour ce qu'il montre.
  const regler = (x: Partial<Reglages>, verso = false) => {
    setR((v) => ({ ...v, ...x }));
    setRetournee(verso);
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (enregistrer.isPending || !c.can_edit) return;
    setRefus(null);
    enregistrer.mutate(
      { card_plant: r.plant, card_fruit: r.fruit, card_phrase: r.phrase, card_show_stamps: r.show_stamps, card_show_semos: r.show_semos },
      {
        onSuccess: (x) => {
          setErreurPhrase(null);
          setR(reglagesDe(x.member_card));
          annoncer(x.notice);
        },
        onError: (x) => {
          const champs = erreursDe(x);
          if (champs.card_phrase) {
            const texte = champs.card_phrase;
            setErreurPhrase((v) => ({ texte, n: (v?.n ?? 0) + 1 }));
            annoncer(`Ta carte n'est pas enregistrée : ${texte.charAt(0).toLowerCase()}${texte.slice(1)}`);
          } else {
            setErreurPhrase(null);
            setRefus((v) => ({ texte: messageDe(x, "Ta carte n'a pas pu être enregistrée. Réessaie dans un instant."), n: (v?.n ?? 0) + 1 }));
          }
        },
      },
    );
  };

  const echouer = () => setRefus((v) => ({ texte: "Ta carte n'a pas pu devenir une image. Réessaie dans un instant.", n: (v?.n ?? 0) + 1 }));
  const telephone = async () => {
    if (offre || !face.current || !flip.current || !plante.current || !nom.current) return;
    setOffre(true);
    try {
      const fait = await offrirCarte(
        { face: face.current, flip: flip.current, plant: plante.current, name: nom.current, phrase: phraseRef.current },
        FICHIER,
        "Ma carte de membre Semisto",
      );
      if (fait === "telechargee") annoncer("Ta carte est téléchargée en image.");
      else if (fait === "partagee") annoncer("Ta carte est partagée.");
      else if (fait === "annulee") annoncer("Partage annulé.");
      else if (fait === "echec") echouer();
    } catch {
      echouer();
    } finally {
      setOffre(false);
    }
  };

  const statut = c.status;
  const plantSrc = PLANTES[r.plant] ?? pommier;

  return (
    <div className="mc-page">
      <section className="mc-scene" aria-labelledby={`${id}-titre`}>
        <h2 id={`${id}-titre`} className="sr-only">
          Ta carte de membre
        </h2>
        <div ref={tilt} className="mc-tilt" onPointerMove={suivre} onPointerLeave={reposer}>
          <div ref={flip} className={`mc-flip${retournee ? " is-turned" : ""}`} onClick={retourner} data-testid="carte-membre">
            <div ref={face} className={`mc mc--front mc-fruit--${r.fruit}`} aria-hidden={retournee || undefined} data-testid="carte-recto">
              <span className="mc__holo" aria-hidden="true" />
              <span className="mc__glare" aria-hidden="true" />
              <img ref={plante} src={plantSrc} alt="" className={`mc__plant mc__plant--${r.plant}`} />
              <span className="mc__top">
                <span className="mc__logo">
                  semisto<small>forêt comestible · membre</small>
                </span>
                <span className="mc__chip" aria-hidden="true" />
              </span>
              <div className="mc__who">
                <span className="mc__id">
                  <span className="mh-face mc__face" style={{ background: c.color }}>
                    {c.avatar_url ? <img src={c.avatar_url} alt="" /> : c.initials}
                  </span>
                  <span className="mc__id-text">
                    <span ref={nom} className="mc__name" data-testid="carte-nom">
                      {c.name}
                    </span>
                    <span ref={phraseRef} className="mc__phrase" hidden={!phrase} data-testid="carte-phrase">
                      {phrase ? `« ${phrase} »` : ""}
                    </span>
                  </span>
                </span>
                <span className="mc__meta">
                  <span>
                    <i aria-hidden="true" />
                    {statut}
                  </span>
                  {c.since && <span>{c.since}</span>}
                  <span>{c.number}</span>
                </span>
              </div>
            </div>

            <div className="mc mc--back" aria-hidden={!retournee || undefined} data-testid="carte-verso">
              <div className="mc__back-in">
                <dl className="mc__facts">
                  <dt>Membre</dt>
                  <dd>{c.name}</dd>
                  <dt>Statut</dt>
                  <dd>{statut}</dd>
                  {c.hubs.length > 0 && (
                    <>
                      <dt>Hub</dt>
                      <dd>{c.hubs.join(", ")}</dd>
                    </>
                  )}
                  <dt>Cotisation</dt>
                  <dd>{c.valid}</dd>
                  {c.semos !== null && r.show_semos && (
                    <>
                      <dt>Semos</dt>
                      <dd data-testid="carte-semos">{c.semos}</dd>
                    </>
                  )}
                </dl>
                {c.qr_svg ? (
                  // Le QR vient du serveur (RQRCode), un SVG sans script, à la couleur du texte.
                  <span className="mc__qr-box" data-testid="carte-qr" dangerouslySetInnerHTML={{ __html: c.qr_svg }} />
                ) : (
                  <span className="mc__qr-box mc__qr-box--off" data-testid="carte-qr-off">
                    Ton QR apparaît quand tu figures dans l'annuaire.
                  </span>
                )}
              </div>
              {r.show_stamps && (
                <div className="mc__stamps" data-testid="carte-tampons">
                  {c.stamps.map((s, i) => (
                    <span key={`${s.label}-${i}`} role="img" aria-label={s.label} title={s.label} className={`mc__stamp mc__stamp--${s.pole}`} />
                  ))}
                  {c.stamps.length === 0 && <span className="mc__stamps-empty">Tes tampons arrivent avec ta première activité.</span>}
                </div>
              )}
            </div>
          </div>
        </div>
        <button type="button" className="mc-turn" onClick={retourner} aria-pressed={retournee} data-testid="carte-retourner">
          <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <path d="M21 12a9 9 0 1 1-3-6.7L21 8M21 3v5h-5" />
          </svg>
          Retourner la carte
        </button>
        <p className="mc-caption">
          <span>
            <b>Penche-la</b>, le reflet suit ta main.
          </span>
          <span>
            <b>Touche-la</b>, elle se retourne.
          </span>
        </p>
      </section>

      <form className="mc-custom" onSubmit={envoyer} data-testid="carte-reglages" aria-labelledby={`${id}-reglages`}>
        <h2 id={`${id}-reglages`} className="mc-custom__title">
          À ton image
        </h2>

        <fieldset>
          <legend>Ta plante</legend>
          <div className="mc-plants">
            {c.choices.plants.map((p) => (
              <label key={p.key} className="mc-plants__item" title={p.label}>
                <input type="radio" name={`${id}-plant`} value={p.key} checked={r.plant === p.key} onChange={() => regler({ plant: p.key })} className="sr-only" />
                <img src={PLANTES[p.key]} alt="" loading="lazy" />
                <span className="sr-only">{p.label}</span>
              </label>
            ))}
          </div>
        </fieldset>

        <fieldset>
          <legend>Ta couleur de fruit</legend>
          <div className="mc-swatches">
            {c.choices.fruits.map((f) => (
              <label key={f.key} className={`mc-swatches__item mc-fruit--${f.key}`} title={f.label}>
                <input type="radio" name={`${id}-fruit`} value={f.key} checked={r.fruit === f.key} onChange={() => regler({ fruit: f.key })} className="sr-only" />
                <span className="sr-only">{f.label}</span>
              </label>
            ))}
          </div>
        </fieldset>

        <div>
          <label htmlFor={`${id}-phrase`} className="mc-custom__label">
            Ta phrase
          </label>
          <input
            ref={champPhrase}
            id={`${id}-phrase`}
            type="text"
            value={r.phrase}
            maxLength={c.choices.phrase_max}
            onChange={(e) => regler({ phrase: e.target.value })}
            placeholder="Je plante pour mes petits-enfants."
            aria-describedby={erreurPhrase ? `${id}-phrase-compte ${id}-phrase-erreur` : `${id}-phrase-compte`}
            aria-invalid={erreurPhrase ? true : undefined}
            className="mc-custom__field min-h-11"
            data-testid="carte-phrase-champ"
          />
          <p id={`${id}-phrase-compte`} className="m-0 mt-1.5 text-xs text-texte-discret">
            {r.phrase.length} / {c.choices.phrase_max} caractères
          </p>
          {erreurPhrase && (
            <p id={`${id}-phrase-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-ton-erreur" data-testid="carte-phrase-erreur">
              {erreurPhrase.texte}
            </p>
          )}
        </div>

        <fieldset className="mc-toggles">
          <legend>Au verso</legend>
          <label>
            <span>Mes tampons</span>
            <input
              type="checkbox"
              role="switch"
              className="mc-toggle"
              checked={r.show_stamps}
              onChange={(e) => regler({ show_stamps: e.target.checked }, true)}
              data-testid="carte-montrer-tampons"
            />
          </label>
          {c.semos !== null && (
            <label>
              <span>Mon nombre de Semos</span>
              <input
                type="checkbox"
                role="switch"
                className="mc-toggle"
                checked={r.show_semos}
                onChange={(e) => regler({ show_semos: e.target.checked }, true)}
                data-testid="carte-montrer-semos"
              />
            </label>
          )}
        </fieldset>

        {refus && (
          <p key={refus.n} role="alert" className="m-0 text-sm font-semibold text-ton-erreur" data-testid="carte-refus">
            {refus.texte}
          </p>
        )}
        <Avis texte={annonce} visible={!erreurPhrase} testId="carte-annonce" />
        <div className="mc-custom__actions">
          {c.can_edit ? (
            <button type="submit" className="mh-btn-main" aria-disabled={enregistrer.isPending || undefined} data-testid="carte-enregistrer">
              {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
            </button>
          ) : (
            <p className="m-0 text-sm text-encre-douce" data-testid="carte-prise-identite">
              Une carte se fait à l'image de son membre, pas pendant une prise d'identité.
            </p>
          )}
          <button type="button" className="mh-btn-ghost gap-1.5" onClick={() => void telephone()} aria-disabled={offre || undefined} data-testid="carte-telephone">
            <svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
              <path d="M12 3v12M7 10l5 5 5-5M5 21h14" />
            </svg>
            Ajouter à mon téléphone
          </button>
        </div>
        <p className="mc-custom__hint">Ta carte devient une image à garder dans tes photos ou à partager.</p>
      </form>
    </div>
  );
}
