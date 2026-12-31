import { useEffect, useId, useRef, useState, type FormEvent, type PointerEvent } from "react";
import { ApiError } from "../../api/client";
import { Failure, initialFailure } from "../../ui/Failure";
import { useMemberCard, useUpdateCard, type MemberCard } from "../../api/memberProfile";
import { useAnnouncer } from "../../lib/announce";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { offrirCard } from "./cardImage";
import { Review, ProfileHeader, errorsOf, messageOf, memberRefusal } from "./SharedProfile";
import alisma from "../../../../app/assets/images/my_semisto/alisma.webp";
import edibleForest from "../../../../app/assets/images/my_semisto/foret-comestible.webp";
import oxalis from "../../../../app/assets/images/my_semisto/oxalis.webp";
import appleTree from "../../../../app/assets/images/my_semisto/pommier.webp";

// « Ma carte de membre » de l'Espace Membre v2, d'après la v1 /my/card
// (`my_semisto/member_card/show` et `member_card_controller.js`) : la carte
// suit la main (ou le téléphone qu'on penche), se retourne d'un geste, et se
// fait à l'image du membre (plante, couleur de fruit, phrase, verso). Les
// réglages s'appliquent en direct, « Enregistrer » les garde, « Ajouter à mon
// téléphone » en fait une image. Rien ne bouge quand on a demandé moins d'animations.

const PLANTS: Record<string, string> = { pommier: appleTree, alisma, oxalis, foret: edibleForest };
const FILE = "carte-de-membre-semisto.png";

export function MyCard() {
  const query = useMemberCard();
  const h1 = useRef<HTMLHeadingElement>(null);
  const c = query.data;
  const failure = initialFailure(query);
  useFocusToArrival(c ? "ma-carte" : failure ? "ma-carte-echec" : null, h1);
  const code = query.error instanceof ApiError ? query.error.code : null;

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-5xl flex-col pb-10" data-testid="ma-carte">
      <ProfileHeader h1={h1} courant="card" carte />
      <div>
        {failure ? (
          (memberRefusal(code, "La carte de membre est réservée aux membres de l'association.") ?? (
            <Failure quoi="ta carte" query={query} testId="profile-echec" />
          ))
        ) : !c ? (
          <p role="status" className="m-0 text-texte-discret">
            Chargement de ta carte…
          </p>
        ) : (
          <Card c={c} />
        )}
      </div>
      <footer className="mh-foot">
        <span className="mh-foot__motto">Une carte, des racines dans une forêt comestible.</span>
        <span>Elle se met à jour toute seule, à chaque activité et chaque cotisation.</span>
      </footer>
    </div>
  );
}

type Settings = { plant: string; fruit: string; sentence: string; show_stamps: boolean; show_semos: boolean };
const settingsOf = (c: MemberCard): Settings => ({
  plant: c.plant,
  fruit: c.fruit,
  sentence: c.sentence ?? "",
  show_stamps: c.show_stamps,
  show_semos: c.show_semos,
});

const calm = () => typeof window.matchMedia === "function" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

function Card({ c }: { c: MemberCard }) {
  const save = useUpdateCard();
  const [r, setR] = useState<Settings>(() => settingsOf(c));
  const [returned, setReturned] = useState(false);
  const [announcement, announce] = useAnnouncer();
  const [refusal, setRefusal] = useState<{ texte: string; n: number } | null>(null);
  // Le refus de la phrase est porté par son champ, qui prend le focus à chaque refus.
  const [sentenceError, setSentenceError] = useState<{ texte: string; n: number } | null>(null);
  const sentenceField = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (sentenceError) sentenceField.current?.focus();
  }, [sentenceError]);
  const [offer, setOffer] = useState(false);
  const tilt = useRef<HTMLDivElement>(null);
  const flip = useRef<HTMLDivElement>(null);
  const face = useRef<HTMLDivElement>(null);
  const plant = useRef<HTMLImageElement>(null);
  const name = useRef<HTMLSpanElement>(null);
  const sentenceRef = useRef<HTMLSpanElement>(null);
  const request = useRef(false);
  const id = useId();
  const sentence = r.sentence.trim();

  // Le relief suit le téléphone qu'on penche (pointeur grossier), sauf si l'on
  // a demandé moins d'animations ; iOS ne le donne qu'après un geste.
  const lean = (x: number, y: number) => {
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
    lean(Math.min(Math.max((e.gamma + 30) / 60, 0), 1), Math.min(Math.max((e.beta - 20) / 50, 0), 1));
  });
  useEffect(() => {
    const heard = orientation.current;
    const Orientation = (window as { DeviceOrientationEvent?: { requestPermission?: unknown } }).DeviceOrientationEvent;
    if (!calm() && Orientation && typeof window.matchMedia === "function" && window.matchMedia("(pointer: coarse)").matches && typeof Orientation.requestPermission !== "function") {
      window.addEventListener("deviceorientation", heard);
    }
    return () => window.removeEventListener("deviceorientation", heard);
  }, []);
  const requestOrientation = () => {
    const Orientation = (window as { DeviceOrientationEvent?: { requestPermission?: () => Promise<string> } }).DeviceOrientationEvent;
    if (request.current || calm() || typeof Orientation?.requestPermission !== "function") return;
    request.current = true;
    Orientation.requestPermission()
      .then((state) => {
        if (state === "granted") window.addEventListener("deviceorientation", orientation.current);
      })
      .catch(() => {});
  };

  const follow = (e: PointerEvent<HTMLDivElement>) => {
    if (calm() || e.pointerType === "touch" || !tilt.current) return;
    const b = tilt.current.getBoundingClientRect();
    lean((e.clientX - b.left) / b.width, (e.clientY - b.top) / b.height);
  };
  const rest = () => {
    tilt.current?.classList.remove("is-moving");
    ["--rx", "--ry", "--gx", "--gy"].forEach((n) => flip.current?.style.removeProperty(n));
  };
  const back = () => {
    requestOrientation();
    setReturned((t) => !t);
  };

  // Un réglage change la carte en direct : le recto pour la plante, le fruit
  // et la phrase, le verso pour ce qu'il montre.
  const settle = (x: Partial<Settings>, verso = false) => {
    setR((v) => ({ ...v, ...x }));
    setReturned(verso);
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || !c.can_edit) return;
    setRefusal(null);
    save.mutate(
      { card_plant: r.plant, card_fruit: r.fruit, card_phrase: r.sentence, card_show_stamps: r.show_stamps, card_show_semos: r.show_semos },
      {
        onSuccess: (x) => {
          setSentenceError(null);
          setR(settingsOf(x.member_card));
          announce(x.notice);
        },
        onError: (x) => {
          const fields = errorsOf(x);
          if (fields.card_phrase) {
            const text = fields.card_phrase;
            setSentenceError((v) => ({ texte: text, n: (v?.n ?? 0) + 1 }));
            announce(`Ta carte n'est pas enregistrée : ${text.charAt(0).toLowerCase()}${text.slice(1)}`);
          } else {
            setSentenceError(null);
            setRefusal((v) => ({ texte: messageOf(x, "Ta carte n'a pas pu être enregistrée. Réessaie dans un instant."), n: (v?.n ?? 0) + 1 }));
          }
        },
      },
    );
  };

  const fail = () => setRefusal((v) => ({ texte: "Ta carte n'a pas pu devenir une image. Réessaie dans un instant.", n: (v?.n ?? 0) + 1 }));
  const phone = async () => {
    if (offer || !face.current || !flip.current || !plant.current || !name.current) return;
    setOffer(true);
    try {
      const done = await offrirCard(
        { face: face.current, flip: flip.current, plant: plant.current, name: name.current, sentence: sentenceRef.current },
        FILE,
        "Ma carte de membre Semisto",
      );
      if (done === "telechargee") announce("Ta carte est téléchargée en image.");
      else if (done === "partagee") announce("Ta carte est partagée.");
      else if (done === "annulee") announce("Partage annulé.");
      else if (done === "echec") fail();
    } catch {
      fail();
    } finally {
      setOffer(false);
    }
  };

  const status = c.status;
  const plantSrc = PLANTS[r.plant] ?? appleTree;

  return (
    <div className="mc-page">
      <section className="mc-scene" aria-labelledby={`${id}-titre`}>
        <h2 id={`${id}-titre`} className="sr-only">
          Ta carte de membre
        </h2>
        <div ref={tilt} className="mc-tilt" onPointerMove={follow} onPointerLeave={rest}>
          <div ref={flip} className={`mc-flip${returned ? " is-turned" : ""}`} onClick={back} data-testid="carte-membre">
            <div ref={face} className={`mc mc--front mc-fruit--${r.fruit}`} aria-hidden={returned || undefined} data-testid="carte-recto">
              <span className="mc__holo" aria-hidden="true" />
              <span className="mc__glare" aria-hidden="true" />
              <img ref={plant} src={plantSrc} alt="" className={`mc__plant mc__plant--${r.plant}`} />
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
                    <span ref={name} className="mc__name" data-testid="carte-nom">
                      {c.name}
                    </span>
                    <span ref={sentenceRef} className="mc__phrase" hidden={!sentence} data-testid="carte-phrase">
                      {sentence ? `« ${sentence} »` : ""}
                    </span>
                  </span>
                </span>
                <span className="mc__meta">
                  <span>
                    <i aria-hidden="true" />
                    {status}
                  </span>
                  {c.since && <span>{c.since}</span>}
                  <span>{c.number}</span>
                </span>
              </div>
            </div>

            <div className="mc mc--back" aria-hidden={!returned || undefined} data-testid="carte-verso">
              <div className="mc__back-in">
                <dl className="mc__facts">
                  <dt>Membre</dt>
                  <dd>{c.name}</dd>
                  <dt>Statut</dt>
                  <dd>{status}</dd>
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
        <button type="button" className="mc-turn" onClick={back} aria-pressed={returned} data-testid="carte-retourner">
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

      <form className="mc-custom" onSubmit={send} data-testid="carte-reglages" aria-labelledby={`${id}-reglages`}>
        <h2 id={`${id}-reglages`} className="mc-custom__title">
          À ton image
        </h2>

        <fieldset>
          <legend>Ta plante</legend>
          <div className="mc-plants">
            {c.choices.plants.map((p) => (
              <label key={p.key} className="mc-plants__item" title={p.label}>
                <input type="radio" name={`${id}-plant`} value={p.key} checked={r.plant === p.key} onChange={() => settle({ plant: p.key })} className="sr-only" />
                <img src={PLANTS[p.key]} alt="" loading="lazy" />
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
                <input type="radio" name={`${id}-fruit`} value={f.key} checked={r.fruit === f.key} onChange={() => settle({ fruit: f.key })} className="sr-only" />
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
            ref={sentenceField}
            id={`${id}-phrase`}
            type="text"
            value={r.sentence}
            maxLength={c.choices.max_sentence}
            onChange={(e) => settle({ sentence: e.target.value })}
            placeholder="Je plante pour mes petits-enfants."
            aria-describedby={sentenceError ? `${id}-phrase-compte ${id}-phrase-erreur` : `${id}-phrase-compte`}
            aria-invalid={sentenceError ? true : undefined}
            className="mc-custom__field min-h-11"
            data-testid="carte-phrase-champ"
          />
          <p id={`${id}-phrase-compte`} className="m-0 mt-1.5 text-xs text-texte-discret">
            {r.sentence.length} / {c.choices.max_sentence} caractères
          </p>
          {sentenceError && (
            <p id={`${id}-phrase-erreur`} className="m-0 mt-1.5 text-sm font-semibold text-alerte" data-testid="carte-phrase-erreur">
              {sentenceError.texte}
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
              onChange={(e) => settle({ show_stamps: e.target.checked }, true)}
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
                onChange={(e) => settle({ show_semos: e.target.checked }, true)}
                data-testid="carte-montrer-semos"
              />
            </label>
          )}
        </fieldset>

        {refusal && (
          <p key={refusal.n} role="alert" className="m-0 text-sm font-semibold text-alerte" data-testid="carte-refus">
            {refusal.texte}
          </p>
        )}
        <Review texte={announcement} visible={!sentenceError} testId="carte-annonce" />
        <div className="mc-custom__actions">
          {c.can_edit ? (
            <button type="submit" className="mh-btn-main" aria-disabled={save.isPending || undefined} data-testid="carte-enregistrer">
              {save.isPending ? "Enregistrement…" : "Enregistrer"}
            </button>
          ) : (
            <p className="m-0 text-sm text-encre-douce" data-testid="carte-prise-identite">
              Une carte se fait à l'image de son membre, pas pendant une prise d'identité.
            </p>
          )}
          <button type="button" className="mh-btn-ghost gap-1.5" onClick={() => void phone()} aria-disabled={offer || undefined} data-testid="carte-telephone">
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
