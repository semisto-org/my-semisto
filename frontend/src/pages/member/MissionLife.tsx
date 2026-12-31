import { createContext, useContext, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { sendFile, readableSize } from "../../api/directUpload";
import type { Mission } from "../../api/memberMissions";
import { useLifeAction, type LifeAction, type LifeAnswer } from "../../api/missionLife";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import type { EditorHandle } from "../messaging/RichEditor";
import { textOf } from "../messaging/rich";
import { field as fieldClass, Body } from "../project/editing";
import { card as cardClass, focus, messageOf, NBSP, lightPill as lightPillClass, darkPill as darkPillClass } from "./Missions";

// La vie d'une mission (v1 `MySemisto::MissionLifeController` et
// `HeroesTogetherController#thank`) : « Je continue », la pause, passer le
// relais, les nouvelles, retirer un Hero et « Mission accomplie » (admins), et
// les mercis. Chaque geste annonce la phrase de la v1, dit son refus dans
// une alerte, et rend le focus à un endroit qui existe encore.

const refusalOf = (e: unknown, defaultValue: string) => {
  if (e instanceof ApiError && e.code === "impersonation_refused") return messageOf(e, "Ce geste est celui du membre : il est refusé pendant une prise d'identité.");
  if (e instanceof ApiError && e.code === "screen_only") return "Ce geste se fait depuis l'écran de My Semisto, pas avec un jeton.";
  return messageOf(e, defaultValue);
};

// L'annonce d'un geste vit dans la page, pas dans le panneau qui l'a lancé : un
// relais, un retrait ou « Mission accomplie » font disparaître ce panneau, et
// une annonce montée dedans ne serait jamais lue.
const Announcement = createContext<{ announce: (text: string) => void; aim: (id: string) => void }>({ announce: () => {}, aim: () => {} });

// La zone vit autant que la page : elle lit l'annonce, et rend le focus APRÈS
// le rendu de la mission relue (l'élément visé existe alors), même quand le
// panneau qui a lancé le geste a disparu avec lui.
// L'annonce de la zone, pour les gestes d'à côté (décision d'une idée).
export function useLifeAnnouncement() {
  return useContext(Announcement).announce;
}

export function AnnouncementZone({ m, children }: { m: Mission; children: ReactNode }) {
  const [announcement, announce] = useAnnouncer();
  const [target, setTarget] = useState<{ id: string; since: Mission } | null>(null);
  const aim = (id: string) => setTarget({ id, since: m });
  useEffect(() => {
    if (!target || target.since === m) return;
    (document.getElementById(target.id) ?? document.getElementById("mission-titre"))?.focus();
    setTarget(null);
  }, [target, m]);
  return (
    <Announcement.Provider value={{ announce, aim }}>
      <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-4 py-2 text-sm font-bold text-encre empty:sr-only" data-testid="vie-annonce">
        {announcement}
      </p>
      {children}
    </Announcement.Provider>
  );
}

// Un geste : le refus, et le focus à rendre une fois la mission relue.
function useLife(m: Mission) {
  const action = useLifeAction(m.id);
  const { announce, aim } = useContext(Announcement);
  const [refusal, setRefusal] = useState<{ text: string; n: number } | null>(null);
  const launch = (g: LifeAction, defaultValue: string, { after: after, onRefusal, onSuccess }: { after?: string; onRefusal?: () => void; onSuccess?: () => void } = {}) => {
    if (action.isPending) return;
    setRefusal(null);
    action.mutate(g, {
      onSuccess: ({ notice }: LifeAnswer) => {
        announce(notice);
        onSuccess?.();
        if (after) aim(after);
      },
      onError: (e) => {
        setRefusal((r) => ({ text: refusalOf(e, defaultValue), n: (r?.n ?? 0) + 1 }));
        onRefusal?.();
      },
    });
  };
  return { gesture: action, refusal: refusal, launch, clear: () => setRefusal(null) };
}

function Back({ refusal: refusal, id }: { refusal: { text: string; n: number } | null; id: string }) {
  if (!refusal) return null;
  return (
    <p key={refusal.n} role="alert" id={id} className="m-0 text-sm font-bold text-alerte" data-testid="vie-refus">
      {refusal.text}
    </p>
  );
}

const summaryClass = `flex min-h-11 cursor-pointer list-none items-center text-sm font-semibold text-encre-douce ${focus}`;

// `missions/_hero_banner` : souffler, continuer, passer le relais.
export function HeroLife({ m, a }: { m: Mission; a: NonNullable<Mission["assignment"]> }) {
  const life = useLife(m);
  const ids = useId();
  const [confirm, setConfirm] = useState(false);
  const [note, setNote] = useState("");
  const [day, setDay] = useState(a.pause_default);
  const dayField = useRef<HTMLInputElement>(null);
  const noteField = useRef<HTMLTextAreaElement>(null);
  const relayRef = useRef<HTMLButtonElement>(null);
  const relayBack = useRef(false);
  // Le champ date n'est « invalide » que pour le refus de la pause.
  const [pauseRefused, setPauseRefused] = useState(false);
  useEffect(() => {
    if (confirm || !relayBack.current) return;
    relayBack.current = false;
    relayRef.current?.focus();
  }, [confirm]);
  if (!a.active) return null;
  const errorId = `${ids}-erreur`;
  const refuse = life.refusal ? errorId : undefined;

  const pause = (e: FormEvent) => {
    e.preventDefault();
    setPauseRefused(false);
    life.launch({ gesture: "pause", until: day }, "Ta pause n'a pas pu être enregistrée.", {
      after: "mission-resume",
      onRefusal: () => {
        setPauseRefused(true);
        dayField.current?.focus();
      },
    });
  };

  return (
    <div className="mt-4 flex flex-col gap-3 border-t border-encre/7 pt-4" data-testid="mission-vie-gestes">
      <Back refusal={life.refusal} id={errorId} />
      {a.renewal_due && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre" data-testid="mission-renewal">
          <p className="m-0 min-w-48 flex-1">
            <strong>Six mois déjà{NBSP}!</strong> On continue ensemble{NBSP}? Dis-le en un clic, ou passe le relais plus bas.
          </p>
          <button
            id="mission-renew"
            type="button"
            disabled={!a.can_act}
            aria-disabled={life.gesture.isPending || undefined}
            onClick={() => setPauseRefused(false) ?? life.launch({ gesture: "renouveler" }, "Ton renouvellement n'a pas pu être enregistré.", { after: "mission-vie-titre" })}
            className={`${darkPillClass} disabled:opacity-60`}
            data-testid="mission-renew"
          >
            Je continue
          </button>
        </div>
      )}
      {a.paused && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-encre-douce" data-testid="mission-paused">
          <p className="m-0 min-w-48 flex-1">{a.paused_until}</p>
          <button
            id="mission-resume"
            type="button"
            disabled={!a.can_act}
            aria-disabled={life.gesture.isPending || undefined}
            onClick={() => setPauseRefused(false) ?? life.launch({ gesture: "reprendre" }, "Ton retour n'a pas pu être enregistré.", { after: "mission-vie-titre" })}
            className={`${lightPillClass} disabled:opacity-60`}
            data-testid="mission-resume"
          >
            Je reprends
          </button>
        </div>
      )}
      <h3 id="mission-vie-titre" tabIndex={-1} className="m-0 text-xs font-bold uppercase tracking-wide text-texte-discret focus:outline-none">
        Ta place sur la mission
      </h3>
      {!a.can_act && (
        <p className="m-0 text-sm text-texte-discret" data-testid="mission-vie-impersonation">
          Tu regardes My Semisto à la place d'un membre : continuer, souffler et passer le relais sont des gestes du membre.
        </p>
      )}
      <div className="grid gap-3 sm:grid-cols-2">
        {!a.paused && (
          <details className="rounded-xl border border-encre/10 p-3" data-testid="mission-pause">
            <summary className={summaryClass}>Faire une pause</summary>
            <p className="m-0 mt-1 text-xs text-texte-discret">Tu gardes ta place{NBSP}; ni rappel ni relance jusqu'à ton retour (trois mois au plus).</p>
            <form onSubmit={pause} className="mt-2 flex flex-wrap items-end gap-2" noValidate>
              <label htmlFor={`${ids}-jour`} className="flex flex-col gap-1 text-xs text-encre-douce">
                Jusqu'au
                <input
                  ref={dayField}
                  id={`${ids}-jour`}
                  type="date"
                  value={day}
                  min={a.pause_min}
                  max={a.pause_max}
                  onChange={(e) => setDay(e.target.value)}
                  aria-invalid={pauseRefused && life.refusal ? true : undefined}
                  aria-describedby={refuse}
                  className={fieldClass}
                  data-testid="mission-pause-until"
                />
              </label>
              <button type="submit" disabled={!a.can_act} aria-disabled={life.gesture.isPending || undefined} className={`${darkPillClass} disabled:opacity-60`} data-testid="mission-pause-submit">
                Je fais une pause
              </button>
            </form>
          </details>
        )}
        <details className="rounded-xl border border-encre/10 p-3" data-testid="mission-handover">
          <summary className={summaryClass}>Passer le relais</summary>
          <p className="m-0 mt-1 text-xs text-texte-discret">Ta place se rouvre, ton histoire reste. Un mot pour la suite aide la personne qui reprend.</p>
          <label htmlFor={`${ids}-relais`} className="mt-2 block text-xs font-semibold text-encre-douce">
            Un mot pour la suite (facultatif)
          </label>
          <textarea
            ref={noteField}
            id={`${ids}-relais`}
            rows={3}
            maxLength={2000}
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Ex. Les clés sont chez Anne, le carnet de la grainothèque est sur l'étagère du haut."
            aria-describedby={refuse}
            className={`${fieldClass} mt-1 py-2`}
            data-testid="mission-handover-note"
          />
          <div className="mt-2">
            {confirm ? (
              <ConfirmationOnline
                text="Passer le relais sur cette mission ?"
                label="Je passe le relais"
                danger
                sending={life.gesture.isPending}
                onConfirm={() => setPauseRefused(false) ?? life.launch({ gesture: "relais", note }, "Ton relais n'a pas pu être enregistré.", { after: "mission-titre", onRefusal: () => setConfirm(false) })}
                onCancel={() => {
                  relayBack.current = true;
                  setConfirm(false);
                }}
                testId="mission-handover-confirm"
              />
            ) : (
              <button
                ref={relayRef}
                type="button"
                disabled={!a.can_act}
                onClick={() => setConfirm(true)}
                className={`${lightPillClass} disabled:opacity-60`}
                data-testid="mission-handover-submit"
              >
                Je passe le relais
              </button>
            )}
          </div>
        </details>
      </div>
    </div>
  );
}

// `missions/_updates` : un mot, une photo, et retirer sa propre nouvelle.
export function WriteANew({ m }: { m: Mission }) {
  const u = m.updates;
  const life = useLife(m);
  const ids = useId();
  const editor = useRef<EditorHandle>(null);
  const [file, setFile] = useState<File | null>(null);
  const [photoField, setPhotoField] = useState(0);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<{ field: "corps" | "photo"; text: string; n: number } | null>(null);
  const photoRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!error) return;
    if (error.field === "photo") photoRef.current?.focus();
    else editor.current?.focus();
  }, [error]);
  if (!u.can_post) return null;
  const refuse = (field: "corps" | "photo", text: string) => setError((e) => ({ field: field, text: text, n: (e?.n ?? 0) + 1 }));

  const choose = (f: File | null) => {
    setError(null);
    if (f && !u.photo_types.includes(f.type)) {
      setFile(null);
      setPhotoField((n) => n + 1);
      return refuse("photo", "Cette photo n'est pas une image reconnue (JPEG, PNG, WebP ou HEIC).");
    }
    if (f && f.size > u.photo_max_bytes) {
      setFile(null);
      setPhotoField((n) => n + 1);
      return refuse("photo", `Cette photo pèse ${readableSize(f.size)} : le maximum est ${readableSize(u.photo_max_bytes)}.`);
    }
    setFile(f);
  };

  const publish = async (e: FormEvent) => {
    e.preventDefault();
    if (!u.can_act) return;
    if (sending || life.gesture.isPending) return;
    setError(null);
    const html = editor.current?.html() ?? "";
    if (!textOf(html)) return refuse("corps", "Écris un mot avant de publier.");
    let photo: string | undefined;
    if (file) {
      setSending(true);
      try {
        photo = await sendFile(file, { hubId: m.hub_id, usage: "mission_update_photo" });
      } catch {
        setSending(false);
        return refuse("photo", "La photo n'a pas pu être envoyée. Ton texte est gardé : réessaie.");
      }
      setSending(false);
    }
    // Une nouvelle publiée vide le formulaire ; un refus garde le texte.
    life.launch({ gesture: "nouvelle", body: html, photo }, "Ta nouvelle n'a pas pu être publiée. Ton texte est gardé : réessaie.", {
      after: `${ids}-titre`,
      onSuccess: () => {
        editor.current?.empty();
        setFile(null);
        setPhotoField((n) => n + 1);
      },
    });
  };

  return (
    <form onSubmit={publish} noValidate className="flex flex-col gap-3 rounded-[22px] bg-white p-4 shadow-sm" data-testid="mission-update-form" aria-labelledby={`${ids}-titre`}>
      <p id={`${ids}-titre`} tabIndex={-1} className="m-0 text-sm text-encre-douce focus:outline-none">
        {u.prompt}
      </p>
      {!u.can_act && (
        <p className="m-0 text-sm text-texte-discret" data-testid="mission-update-impersonation">
          Tu regardes My Semisto à la place d'un membre : publier une nouvelle est un geste du membre.
        </p>
      )}
      <Back refusal={life.refusal} id={`${ids}-refus`} />
      <Body ids={ids} editor={editor} initial="" label="Tes nouvelles" error={error?.field === "corps" ? error.text : undefined} itemKey={error?.n ?? 0} />
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-photo`} className="text-sm font-bold text-encre">
          Une photo (facultatif)
        </label>
        <input
          key={photoField}
          ref={photoRef}
          id={`${ids}-photo`}
          type="file"
          disabled={!u.can_act}
          accept={u.photo_types.join(",")}
          onChange={(e) => choose(e.target.files?.[0] ?? null)}
          aria-invalid={error?.field === "photo" ? true : undefined}
          aria-describedby={error?.field === "photo" ? `${ids}-photo-erreur` : undefined}
          className="min-h-11 text-sm"
          data-testid="mission-update-photo"
        />
        {error?.field === "photo" && (
          <p key={error.n} id={`${ids}-photo-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error.text}
          </p>
        )}
      </div>
      <button type="submit" disabled={!u.can_act} aria-disabled={sending || life.gesture.isPending || undefined} className={`${darkPillClass} self-start disabled:opacity-60 aria-disabled:opacity-60`} data-testid="mission-update-submit">
        {sending ? "Envoi de la photo…" : "Publier"}
      </button>
    </form>
  );
}

export function DeleteANew({ m, id }: { m: Mission; id: number }) {
  const life = useLife(m);
  const [confirm, setConfirm] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const back = useRef(false);
  useEffect(() => {
    if (confirm || !back.current) return;
    back.current = false;
    button.current?.focus();
  }, [confirm]);
  return (
    <div className="mt-2 flex flex-col items-start gap-1">
      {confirm ? (
        <ConfirmationOnline
          text="Supprimer cette nouvelle ?"
          label="Supprimer la nouvelle"
          danger
          sending={life.gesture.isPending}
          onConfirm={() => life.launch({ gesture: "supprimer_nouvelle", id }, "Cette nouvelle n'a pas pu être supprimée.", { after: "mission-titre", onRefusal: () => setConfirm(false) })}
          onCancel={() => {
            back.current = true;
            setConfirm(false);
          }}
          testId="mission-update-delete-confirm"
        />
      ) : (
        <button ref={button} type="button" onClick={() => setConfirm(true)} className={`inline-flex min-h-11 items-center text-xs font-semibold text-texte-discret hover:text-alerte ${focus}`} data-testid="mission-update-delete">
          Supprimer
        </button>
      )}
      {life.refusal && (
        <p key={life.refusal.n} role="alert" className="m-0 text-xs font-bold text-alerte">
          {life.refusal.text}
        </p>
      )}
    </div>
  );
}

// « Mission accomplie » : un admin la déclare, chaque Hero reçoit un merci.
export function Complete({ m }: { m: Mission }) {
  const life = useLife(m);
  const [confirm, setConfirm] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const back = useRef(false);
  useEffect(() => {
    if (confirm || !back.current) return;
    back.current = false;
    button.current?.focus();
  }, [confirm]);
  if (!m.can_complete) return null;
  return (
    <div className="flex flex-col gap-2" data-testid="mission-accomplir">
      {confirm ? (
        <ConfirmationOnline
          text="Déclarer la mission accomplie ? Chaque Hero reçoit un merci."
          label="Mission accomplie"
          sending={life.gesture.isPending}
          onConfirm={() => life.launch({ gesture: "accomplir" }, "La mission n'a pas pu être déclarée accomplie.", { after: "mission-titre", onRefusal: () => setConfirm(false) })}
          onCancel={() => {
            back.current = true;
            setConfirm(false);
          }}
          testId="mission-complete-confirm"
        />
      ) : (
        <button ref={button} type="button" onClick={() => setConfirm(true)} className={darkPillClass} data-testid="mission-complete">
          Mission accomplie
        </button>
      )}
      <Back refusal={life.refusal} id="mission-accomplir-refus" />
    </div>
  );
}

// `missions/_crest` : l'écusson de la mission pour tous ; pour un admin, le générer (ou le
// refaire) avec Magnific. Sans clé, la page le dit en clair et rien ne part ; en cours, la page
// se relit toute seule jusqu'à ce que l'image arrive.
export function Crest({ m }: { m: Mission }) {
  const life = useLife(m);
  const announce = useLifeAnnouncement();
  const c = m.crest;
  const inProgress = c?.status === "pending";
  // Le paragraphe « en cours » disparaît quand l'écusson arrive : si le focus y était, il
  // tomberait sur BODY. Aucun `blur` ne part à la disparition d'un nœud : on note donc le focus
  // au `focus`/`blur`, et on le rend au bouton (ou à l'image) à la sortie de l'attente.
  const focusOnWaiting = useRef(false);
  const wasInProgress = useRef(inProgress);
  useEffect(() => {
    if (wasInProgress.current && !inProgress) {
      if (c?.status === "failed") announce(c.error ?? "L'écusson n'a pas pu être créé.");
      else if (m.crest_url) announce("L'écusson est prêt.");
      if (focusOnWaiting.current || document.activeElement === document.body) {
        (document.getElementById("mission-crest-generer") ?? document.getElementById("mission-crest-image"))?.focus();
      }
      focusOnWaiting.current = false;
    }
    wasInProgress.current = inProgress;
  }, [inProgress, announce, c, m.crest_url]);
  if (!m.crest_url && !c) return null;
  return (
    <div className={`${cardClass} p-5`} data-testid="mission-crest">
      <h2 className="m-0 text-xs font-bold uppercase tracking-wide text-encre-douce">L'écusson</h2>
      {m.crest_url && (
        <>
          <img id="mission-crest-image" tabIndex={-1} src={m.crest_url} alt={`Écusson de la mission ${m.title}`} className="mx-auto mt-3 block h-40 w-40 rounded-full object-cover shadow focus:outline-none" data-testid="mission-crest-image" />
          <p className="m-0 mt-2 text-center text-xs text-encre-douce">Les Heroes de la mission le collectionnent, et le reçoivent en vrai au Welcome Day.</p>
        </>
      )}
      {c?.status === "pending" && (
        <p
          id="mission-crest-pending"
          tabIndex={-1}
          onFocus={() => (focusOnWaiting.current = true)}
          onBlur={() => (focusOnWaiting.current = false)}
          className="m-0 mt-3 text-sm text-encre-douce focus:outline-none" role="status" data-testid="mission-crest-pending">
          Écusson en cours de création : il apparaît d'ici une minute.
        </p>
      )}
      {c && c.status !== "pending" && (
        <>
          {c.status === "failed" && c.error && (
            <p className="m-0 mt-3 rounded-lg bg-tuile-rose px-3 py-2 text-xs text-ton-erreur" data-testid="mission-crest-error">
              {c.error}
            </p>
          )}
          {c.configured ? (
            <button
              type="button"
              onClick={() => life.launch({ gesture: "ecusson" }, "L'écusson n'a pas pu être lancé.", { after: "mission-crest-pending" })}
              aria-disabled={life.gesture.isPending || undefined}
              id="mission-crest-generer"
              className={`${lightPillClass} mt-3 w-full justify-center`}
              data-testid="mission-crest-generate"
            >
              {life.gesture.isPending ? "Envoi…" : c.attached ? "Refaire l'écusson" : "Générer l'écusson"}
            </button>
          ) : (
            <p className="m-0 mt-3 text-xs text-encre-douce" data-testid="mission-crest-no-key">
              La génération d'écussons attend sa clé : MAGNIFIC_API_KEY, à poser dans Coolify.
            </p>
          )}
          <Back refusal={life.refusal} id="mission-crest-refus" />
        </>
      )}
    </div>
  );
}

// `missions/_team` : remercier un Hero, ou (admin) le retirer.
export function HeroActions({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  if (!h.can_thank && !h.can_remove) return null;
  return (
    <div className="mt-1 flex flex-col gap-1">
      {h.can_thank && <Thank m={m} h={h} />}
      {h.can_remove && <Remove m={m} h={h} />}
    </div>
  );
}

function Panel({ digest: title, testId, children, opened: open, onToggle, label }: { digest: string; testId: string; label?: string; children: ReactNode; opened?: boolean; onToggle?: (open: boolean) => void }) {
  return (
    <details className="max-w-full" data-testid={testId} open={open}>
      <summary
        aria-label={label}
        onClick={
          onToggle &&
          ((e) => {
            e.preventDefault();
            onToggle(!open);
          })
        }
        className={`${summaryClass} text-xs font-bold text-prune`}
      >
        {title}
      </summary>
      {children}
    </details>
  );
}

function Thank({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  const life = useLife(m);
  const ids = useId();
  const [note, setNote] = useState("");
  const noteField = useRef<HTMLInputElement>(null);
  const [open, setOpen] = useState(false);
  const too = note.length > 280;
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (too) {
      noteField.current?.focus();
      return;
    }
    life.launch({ gesture: "remercier", toMemberId: h.id, note }, "Ton merci n'a pas pu être envoyé.", {
      after: "mission-titre",
      onRefusal: () => noteField.current?.focus(),
      onSuccess: () => {
        setNote("");
        setOpen(false);
      },
    });
  };
  return (
    <Panel digest={h.thank_label} testId="mission-thank" opened={open} onToggle={setOpen}>
      <form onSubmit={send} noValidate className="mt-1 flex flex-col gap-2">
        <label htmlFor={`${ids}-note`} className="text-xs font-semibold text-encre-douce">
          Un petit mot (facultatif)
        </label>
        <input
          ref={noteField}
          id={`${ids}-note`}
          type="text"
          maxLength={280}
          value={note}
          onChange={(e) => setNote(e.target.value)}
          placeholder="Ex. Merci pour l'accueil de samedi !"
          aria-invalid={too || undefined}
          aria-describedby={[`${ids}-compte`, life.refusal ? `${ids}-refus` : null].filter(Boolean).join(" ")}
          className={fieldClass}
          data-testid="mission-thank-note"
        />
        <p id={`${ids}-compte`} className={`m-0 text-xs ${too ? "font-bold text-alerte" : "text-texte-discret"}`}>{note.length} / 280 caractères</p>
        <Back refusal={life.refusal} id={`${ids}-refus`} />
        <button type="submit" aria-disabled={life.gesture.isPending || undefined} className={`${darkPillClass} self-start aria-disabled:opacity-60`} data-testid="mission-thank-submit">
          Dire merci
        </button>
      </form>
    </Panel>
  );
}

function Remove({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  const life = useLife(m);
  const ids = useId();
  const [reason, setReason] = useState("");
  const [confirm, setConfirm] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const back = useRef(false);
  useEffect(() => {
    if (confirm || !back.current) return;
    back.current = false;
    button.current?.focus();
  }, [confirm]);
  return (
    <Panel digest="Retirer de la mission" testId="mission-remove" label={`Retirer ${h.name} de la mission`}>
      <div className="mt-1 flex flex-col gap-2">
        <label htmlFor={`${ids}-motif`} className="text-xs font-semibold text-encre-douce">
          Le motif (privé)
        </label>
        <textarea id={`${ids}-motif`} rows={2} maxLength={2000} value={reason} onChange={(e) => setReason(e.target.value)} className={`${fieldClass} py-2`} data-testid="mission-remove-reason" />
        <p className="m-0 text-xs text-texte-discret">Le motif reste entre admins. En public, la personne « a passé le relais ».</p>
        <Back refusal={life.refusal} id={`${ids}-refus`} />
        {confirm ? (
          <ConfirmationOnline
            text={`Retirer ${h.name} de la mission ?`}
            label="Retirer"
            danger
            sending={life.gesture.isPending}
            onConfirm={() => life.launch({ gesture: "retirer", assignmentId: h.assignment_id, reason: reason }, "Ce Hero n'a pas pu être retiré.", { after: "mission-titre", onRefusal: () => setConfirm(false) })}
            onCancel={() => {
              back.current = true;
              setConfirm(false);
            }}
            testId="mission-remove-confirm"
          />
        ) : (
          <button ref={button} type="button" onClick={() => setConfirm(true)} className={`${lightPillClass} self-start`} data-testid="mission-remove-submit">
            Retirer
          </button>
        )}
      </div>
    </Panel>
  );
}
