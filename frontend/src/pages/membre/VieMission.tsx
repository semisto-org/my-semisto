import { createContext, useContext, useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ApiError } from "../../api/client";
import { envoyerFichier, tailleLisible } from "../../api/envoiDirect";
import type { Mission } from "../../api/memberMissions";
import { useGesteVie, type GesteVie, type ReponseVie } from "../../api/vieMission";
import { useAnnouncer } from "../../lib/announce";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import type { EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { champ, Corps } from "../projet/ecriture";
import { carte, focus, messageDe, NBSP, piluleClaire, piluleFoncee } from "./Missions";

// La vie d'une mission (v1 `MySemisto::MissionLifeController` et
// `HeroesTogetherController#thank`) : « Je continue », la pause, passer le
// relais, les nouvelles, retirer un Hero et « Mission accomplie » (admins), et
// les mercis. Chaque geste annonce la phrase de la v1, dit son refus dans
// une alerte, et rend le focus à un endroit qui existe encore.

const refusDe = (e: unknown, defaut: string) => {
  if (e instanceof ApiError && e.code === "impersonation_refused") return messageDe(e, "Ce geste est celui du membre : il est refusé pendant une prise d'identité.");
  if (e instanceof ApiError && e.code === "screen_only") return "Ce geste se fait depuis l'écran de My Semisto, pas avec un jeton.";
  return messageDe(e, defaut);
};

// L'annonce d'un geste vit dans la page, pas dans le panneau qui l'a lancé : un
// relais, un retrait ou « Mission accomplie » font disparaître ce panneau, et
// une annonce montée dedans ne serait jamais lue.
const Annonce = createContext<{ annoncer: (texte: string) => void; viser: (id: string) => void }>({ annoncer: () => {}, viser: () => {} });

// La zone vit autant que la page : elle lit l'annonce, et rend le focus APRÈS
// le rendu de la mission relue (l'élément visé existe alors), même quand le
// panneau qui a lancé le geste a disparu avec lui.
// L'annonce de la zone, pour les gestes d'à côté (décision d'une idée).
export function useAnnonceVie() {
  return useContext(Annonce).annoncer;
}

export function ZoneDAnnonce({ m, children }: { m: Mission; children: ReactNode }) {
  const [annonce, annoncer] = useAnnouncer();
  const [cible, setCible] = useState<{ id: string; depuis: Mission } | null>(null);
  const viser = (id: string) => setCible({ id, depuis: m });
  useEffect(() => {
    if (!cible || cible.depuis === m) return;
    (document.getElementById(cible.id) ?? document.getElementById("mission-titre"))?.focus();
    setCible(null);
  }, [cible, m]);
  return (
    <Annonce.Provider value={{ annoncer, viser }}>
      <p role="status" className="m-0 rounded-xl bg-tuile-lavande px-4 py-2 text-sm font-bold text-encre empty:sr-only" data-testid="vie-annonce">
        {annonce}
      </p>
      {children}
    </Annonce.Provider>
  );
}

// Un geste : le refus, et le focus à rendre une fois la mission relue.
function useVie(m: Mission) {
  const geste = useGesteVie(m.id);
  const { annoncer, viser } = useContext(Annonce);
  const [refus, setRefus] = useState<{ texte: string; n: number } | null>(null);
  const lancer = (g: GesteVie, defaut: string, { apres, surRefus, surSucces }: { apres?: string; surRefus?: () => void; surSucces?: () => void } = {}) => {
    if (geste.isPending) return;
    setRefus(null);
    geste.mutate(g, {
      onSuccess: ({ notice }: ReponseVie) => {
        annoncer(notice);
        surSucces?.();
        if (apres) viser(apres);
      },
      onError: (e) => {
        setRefus((r) => ({ texte: refusDe(e, defaut), n: (r?.n ?? 0) + 1 }));
        surRefus?.();
      },
    });
  };
  return { geste, refus, lancer, effacer: () => setRefus(null) };
}

function Retour({ refus, id }: { refus: { texte: string; n: number } | null; id: string }) {
  if (!refus) return null;
  return (
    <p key={refus.n} role="alert" id={id} className="m-0 text-sm font-bold text-ton-erreur" data-testid="vie-refus">
      {refus.texte}
    </p>
  );
}

const resume = `flex min-h-11 cursor-pointer list-none items-center text-sm font-semibold text-encre-douce ${focus}`;

// `missions/_hero_banner` : souffler, continuer, passer le relais.
export function VieDuHero({ m, a }: { m: Mission; a: NonNullable<Mission["assignment"]> }) {
  const vie = useVie(m);
  const ids = useId();
  const [confirmer, setConfirmer] = useState(false);
  const [note, setNote] = useState("");
  const [jour, setJour] = useState(a.pause_default);
  const champJour = useRef<HTMLInputElement>(null);
  const champNote = useRef<HTMLTextAreaElement>(null);
  const relaisRef = useRef<HTMLButtonElement>(null);
  const retourRelais = useRef(false);
  // Le champ date n'est « invalide » que pour le refus de la pause.
  const [pauseRefusee, setPauseRefusee] = useState(false);
  useEffect(() => {
    if (confirmer || !retourRelais.current) return;
    retourRelais.current = false;
    relaisRef.current?.focus();
  }, [confirmer]);
  if (!a.active) return null;
  const erreurId = `${ids}-erreur`;
  const refuse = vie.refus ? erreurId : undefined;

  const pause = (e: FormEvent) => {
    e.preventDefault();
    setPauseRefusee(false);
    vie.lancer({ geste: "pause", until: jour }, "Ta pause n'a pas pu être enregistrée.", {
      apres: "mission-resume",
      surRefus: () => {
        setPauseRefusee(true);
        champJour.current?.focus();
      },
    });
  };

  return (
    <div className="mt-4 flex flex-col gap-3 border-t border-encre/7 pt-4" data-testid="mission-vie-gestes">
      <Retour refus={vie.refus} id={erreurId} />
      {a.renewal_due && (
        <div className="flex flex-wrap items-center gap-3 rounded-xl bg-tuile-lavande px-4 py-3 text-sm text-brand-900" data-testid="mission-renewal">
          <p className="m-0 min-w-48 flex-1">
            <strong>Six mois déjà{NBSP}!</strong> On continue ensemble{NBSP}? Dis-le en un clic, ou passe le relais plus bas.
          </p>
          <button
            id="mission-renew"
            type="button"
            disabled={!a.can_act}
            aria-disabled={vie.geste.isPending || undefined}
            onClick={() => setPauseRefusee(false) ?? vie.lancer({ geste: "renouveler" }, "Ton renouvellement n'a pas pu être enregistré.", { apres: "mission-vie-titre" })}
            className={`${piluleFoncee} disabled:opacity-60`}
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
            aria-disabled={vie.geste.isPending || undefined}
            onClick={() => setPauseRefusee(false) ?? vie.lancer({ geste: "reprendre" }, "Ton retour n'a pas pu être enregistré.", { apres: "mission-vie-titre" })}
            className={`${piluleClaire} disabled:opacity-60`}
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
            <summary className={resume}>Faire une pause</summary>
            <p className="m-0 mt-1 text-xs text-texte-discret">Tu gardes ta place{NBSP}; ni rappel ni relance jusqu'à ton retour (trois mois au plus).</p>
            <form onSubmit={pause} className="mt-2 flex flex-wrap items-end gap-2" noValidate>
              <label htmlFor={`${ids}-jour`} className="flex flex-col gap-1 text-xs text-encre-douce">
                Jusqu'au
                <input
                  ref={champJour}
                  id={`${ids}-jour`}
                  type="date"
                  value={jour}
                  min={a.pause_min}
                  max={a.pause_max}
                  onChange={(e) => setJour(e.target.value)}
                  aria-invalid={pauseRefusee && vie.refus ? true : undefined}
                  aria-describedby={refuse}
                  className={champ}
                  data-testid="mission-pause-until"
                />
              </label>
              <button type="submit" disabled={!a.can_act} aria-disabled={vie.geste.isPending || undefined} className={`${piluleFoncee} disabled:opacity-60`} data-testid="mission-pause-submit">
                Je fais une pause
              </button>
            </form>
          </details>
        )}
        <details className="rounded-xl border border-encre/10 p-3" data-testid="mission-handover">
          <summary className={resume}>Passer le relais</summary>
          <p className="m-0 mt-1 text-xs text-texte-discret">Ta place se rouvre, ton histoire reste. Un mot pour la suite aide la personne qui reprend.</p>
          <label htmlFor={`${ids}-relais`} className="mt-2 block text-xs font-semibold text-encre-douce">
            Un mot pour la suite (facultatif)
          </label>
          <textarea
            ref={champNote}
            id={`${ids}-relais`}
            rows={3}
            maxLength={2000}
            value={note}
            onChange={(e) => setNote(e.target.value)}
            placeholder="Ex. Les clés sont chez Anne, le carnet de la grainothèque est sur l'étagère du haut."
            aria-describedby={refuse}
            className={`${champ} mt-1 py-2`}
            data-testid="mission-handover-note"
          />
          <div className="mt-2">
            {confirmer ? (
              <ConfirmationEnLigne
                texte="Passer le relais sur cette mission ?"
                libelle="Je passe le relais"
                danger
                envoi={vie.geste.isPending}
                onConfirmer={() => setPauseRefusee(false) ?? vie.lancer({ geste: "relais", note }, "Ton relais n'a pas pu être enregistré.", { apres: "mission-titre", surRefus: () => setConfirmer(false) })}
                onAnnuler={() => {
                  retourRelais.current = true;
                  setConfirmer(false);
                }}
                testId="mission-handover-confirm"
              />
            ) : (
              <button
                ref={relaisRef}
                type="button"
                disabled={!a.can_act}
                onClick={() => setConfirmer(true)}
                className={`${piluleClaire} disabled:opacity-60`}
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
export function EcrireUneNouvelle({ m }: { m: Mission }) {
  const u = m.updates;
  const vie = useVie(m);
  const ids = useId();
  const editeur = useRef<EditeurHandle>(null);
  const [fichier, setFichier] = useState<File | null>(null);
  const [champPhoto, setChampPhoto] = useState(0);
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<{ champ: "corps" | "photo"; texte: string; n: number } | null>(null);
  const photoRef = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (!erreur) return;
    if (erreur.champ === "photo") photoRef.current?.focus();
    else editeur.current?.focus();
  }, [erreur]);
  if (!u.can_post) return null;
  const refuser = (champ: "corps" | "photo", texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 }));

  const choisir = (f: File | null) => {
    setErreur(null);
    if (f && !u.photo_types.includes(f.type)) {
      setFichier(null);
      setChampPhoto((n) => n + 1);
      return refuser("photo", "Cette photo n'est pas une image reconnue (JPEG, PNG, WebP ou HEIC).");
    }
    if (f && f.size > u.photo_max_bytes) {
      setFichier(null);
      setChampPhoto((n) => n + 1);
      return refuser("photo", `Cette photo pèse ${tailleLisible(f.size)} : le maximum est ${tailleLisible(u.photo_max_bytes)}.`);
    }
    setFichier(f);
  };

  const publier = async (e: FormEvent) => {
    e.preventDefault();
    if (!u.can_act) return;
    if (envoi || vie.geste.isPending) return;
    setErreur(null);
    const html = editeur.current?.html() ?? "";
    if (!texteDe(html)) return refuser("corps", "Écris un mot avant de publier.");
    let photo: string | undefined;
    if (fichier) {
      setEnvoi(true);
      try {
        photo = await envoyerFichier(fichier, { hubId: m.hub_id, usage: "mission_update_photo" });
      } catch {
        setEnvoi(false);
        return refuser("photo", "La photo n'a pas pu être envoyée. Ton texte est gardé : réessaie.");
      }
      setEnvoi(false);
    }
    // Une nouvelle publiée vide le formulaire ; un refus garde le texte.
    vie.lancer({ geste: "nouvelle", body: html, photo }, "Ta nouvelle n'a pas pu être publiée. Ton texte est gardé : réessaie.", {
      apres: `${ids}-titre`,
      surSucces: () => {
        editeur.current?.vider();
        setFichier(null);
        setChampPhoto((n) => n + 1);
      },
    });
  };

  return (
    <form onSubmit={publier} noValidate className="flex flex-col gap-3 rounded-[22px] bg-white p-4 shadow-sm" data-testid="mission-update-form" aria-labelledby={`${ids}-titre`}>
      <p id={`${ids}-titre`} tabIndex={-1} className="m-0 text-sm text-encre-douce focus:outline-none">
        {u.prompt}
      </p>
      {!u.can_act && (
        <p className="m-0 text-sm text-texte-discret" data-testid="mission-update-impersonation">
          Tu regardes My Semisto à la place d'un membre : publier une nouvelle est un geste du membre.
        </p>
      )}
      <Retour refus={vie.refus} id={`${ids}-refus`} />
      <Corps ids={ids} editeur={editeur} initial="" libelle="Tes nouvelles" erreur={erreur?.champ === "corps" ? erreur.texte : undefined} cle={erreur?.n ?? 0} />
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-photo`} className="text-sm font-bold text-encre">
          Une photo (facultatif)
        </label>
        <input
          key={champPhoto}
          ref={photoRef}
          id={`${ids}-photo`}
          type="file"
          disabled={!u.can_act}
          accept={u.photo_types.join(",")}
          onChange={(e) => choisir(e.target.files?.[0] ?? null)}
          aria-invalid={erreur?.champ === "photo" ? true : undefined}
          aria-describedby={erreur?.champ === "photo" ? `${ids}-photo-erreur` : undefined}
          className="min-h-11 text-sm"
          data-testid="mission-update-photo"
        />
        {erreur?.champ === "photo" && (
          <p key={erreur.n} id={`${ids}-photo-erreur`} role="alert" className="m-0 text-sm font-bold text-red-700">
            {erreur.texte}
          </p>
        )}
      </div>
      <button type="submit" disabled={!u.can_act} aria-disabled={envoi || vie.geste.isPending || undefined} className={`${piluleFoncee} self-start disabled:opacity-60 aria-disabled:opacity-60`} data-testid="mission-update-submit">
        {envoi ? "Envoi de la photo…" : "Publier"}
      </button>
    </form>
  );
}

export function SupprimerUneNouvelle({ m, id }: { m: Mission; id: number }) {
  const vie = useVie(m);
  const [confirmer, setConfirmer] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const retour = useRef(false);
  useEffect(() => {
    if (confirmer || !retour.current) return;
    retour.current = false;
    bouton.current?.focus();
  }, [confirmer]);
  return (
    <div className="mt-2 flex flex-col items-start gap-1">
      {confirmer ? (
        <ConfirmationEnLigne
          texte="Supprimer cette nouvelle ?"
          libelle="Supprimer la nouvelle"
          danger
          envoi={vie.geste.isPending}
          onConfirmer={() => vie.lancer({ geste: "supprimer_nouvelle", id }, "Cette nouvelle n'a pas pu être supprimée.", { apres: "mission-titre", surRefus: () => setConfirmer(false) })}
          onAnnuler={() => {
            retour.current = true;
            setConfirmer(false);
          }}
          testId="mission-update-delete-confirm"
        />
      ) : (
        <button ref={bouton} type="button" onClick={() => setConfirmer(true)} className={`inline-flex min-h-11 items-center text-xs font-semibold text-texte-discret hover:text-danger-700 ${focus}`} data-testid="mission-update-delete">
          Supprimer
        </button>
      )}
      {vie.refus && (
        <p key={vie.refus.n} role="alert" className="m-0 text-xs font-bold text-ton-erreur">
          {vie.refus.texte}
        </p>
      )}
    </div>
  );
}

// « Mission accomplie » : un admin la déclare, chaque Hero reçoit un merci.
export function Accomplir({ m }: { m: Mission }) {
  const vie = useVie(m);
  const [confirmer, setConfirmer] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const retour = useRef(false);
  useEffect(() => {
    if (confirmer || !retour.current) return;
    retour.current = false;
    bouton.current?.focus();
  }, [confirmer]);
  if (!m.can_complete) return null;
  return (
    <div className="flex flex-col gap-2" data-testid="mission-accomplir">
      {confirmer ? (
        <ConfirmationEnLigne
          texte="Déclarer la mission accomplie ? Chaque Hero reçoit un merci."
          libelle="Mission accomplie"
          envoi={vie.geste.isPending}
          onConfirmer={() => vie.lancer({ geste: "accomplir" }, "La mission n'a pas pu être déclarée accomplie.", { apres: "mission-titre", surRefus: () => setConfirmer(false) })}
          onAnnuler={() => {
            retour.current = true;
            setConfirmer(false);
          }}
          testId="mission-complete-confirm"
        />
      ) : (
        <button ref={bouton} type="button" onClick={() => setConfirmer(true)} className={piluleFoncee} data-testid="mission-complete">
          Mission accomplie
        </button>
      )}
      <Retour refus={vie.refus} id="mission-accomplir-refus" />
    </div>
  );
}

// `missions/_crest` : l'écusson de la mission pour tous ; pour un admin, le générer (ou le
// refaire) avec Magnific. Sans clé, la page le dit en clair et rien ne part ; en cours, la page
// se relit toute seule jusqu'à ce que l'image arrive.
export function Ecusson({ m }: { m: Mission }) {
  const vie = useVie(m);
  const annoncer = useAnnonceVie();
  const c = m.crest;
  const enCours = c?.status === "pending";
  // Le paragraphe « en cours » disparaît quand l'écusson arrive : si le focus y était, il
  // tomberait sur BODY. Aucun `blur` ne part à la disparition d'un nœud : on note donc le focus
  // au `focus`/`blur`, et on le rend au bouton (ou à l'image) à la sortie de l'attente.
  const focusSurAttente = useRef(false);
  const etaitEnCours = useRef(enCours);
  useEffect(() => {
    if (etaitEnCours.current && !enCours) {
      if (c?.status === "failed") annoncer(c.error ?? "L'écusson n'a pas pu être créé.");
      else if (m.crest_url) annoncer("L'écusson est prêt.");
      if (focusSurAttente.current || document.activeElement === document.body) {
        (document.getElementById("mission-crest-generer") ?? document.getElementById("mission-crest-image"))?.focus();
      }
      focusSurAttente.current = false;
    }
    etaitEnCours.current = enCours;
  }, [enCours, annoncer, c, m.crest_url]);
  if (!m.crest_url && !c) return null;
  return (
    <div className={`${carte} p-5`} data-testid="mission-crest">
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
          onFocus={() => (focusSurAttente.current = true)}
          onBlur={() => (focusSurAttente.current = false)}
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
              onClick={() => vie.lancer({ geste: "ecusson" }, "L'écusson n'a pas pu être lancé.", { apres: "mission-crest-pending" })}
              aria-disabled={vie.geste.isPending || undefined}
              id="mission-crest-generer"
              className={`${piluleClaire} mt-3 w-full justify-center`}
              data-testid="mission-crest-generate"
            >
              {vie.geste.isPending ? "Envoi…" : c.attached ? "Refaire l'écusson" : "Générer l'écusson"}
            </button>
          ) : (
            <p className="m-0 mt-3 text-xs text-encre-douce" data-testid="mission-crest-no-key">
              La génération d'écussons attend sa clé : MAGNIFIC_API_KEY, à poser dans Coolify.
            </p>
          )}
          <Retour refus={vie.refus} id="mission-crest-refus" />
        </>
      )}
    </div>
  );
}

// `missions/_team` : remercier un Hero, ou (admin) le retirer.
export function GestesDuHero({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  if (!h.can_thank && !h.can_remove) return null;
  return (
    <div className="mt-1 flex flex-col gap-1">
      {h.can_thank && <Remercier m={m} h={h} />}
      {h.can_remove && <Retirer m={m} h={h} />}
    </div>
  );
}

function Panneau({ resume: titre, testId, children, ouvert, onToggle, label }: { resume: string; testId: string; label?: string; children: ReactNode; ouvert?: boolean; onToggle?: (ouvert: boolean) => void }) {
  return (
    <details className="max-w-full" data-testid={testId} open={ouvert}>
      <summary
        aria-label={label}
        onClick={
          onToggle &&
          ((e) => {
            e.preventDefault();
            onToggle(!ouvert);
          })
        }
        className={`${resume} text-xs font-bold text-prune`}
      >
        {titre}
      </summary>
      {children}
    </details>
  );
}

function Remercier({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  const vie = useVie(m);
  const ids = useId();
  const [note, setNote] = useState("");
  const champNote = useRef<HTMLInputElement>(null);
  const [ouvert, setOuvert] = useState(false);
  const trop = note.length > 280;
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (trop) {
      champNote.current?.focus();
      return;
    }
    vie.lancer({ geste: "remercier", toMemberId: h.id, note }, "Ton merci n'a pas pu être envoyé.", {
      apres: "mission-titre",
      surRefus: () => champNote.current?.focus(),
      surSucces: () => {
        setNote("");
        setOuvert(false);
      },
    });
  };
  return (
    <Panneau resume={h.thank_label} testId="mission-thank" ouvert={ouvert} onToggle={setOuvert}>
      <form onSubmit={envoyer} noValidate className="mt-1 flex flex-col gap-2">
        <label htmlFor={`${ids}-note`} className="text-xs font-semibold text-encre-douce">
          Un petit mot (facultatif)
        </label>
        <input
          ref={champNote}
          id={`${ids}-note`}
          type="text"
          maxLength={280}
          value={note}
          onChange={(e) => setNote(e.target.value)}
          placeholder="Ex. Merci pour l'accueil de samedi !"
          aria-invalid={trop || undefined}
          aria-describedby={[`${ids}-compte`, vie.refus ? `${ids}-refus` : null].filter(Boolean).join(" ")}
          className={champ}
          data-testid="mission-thank-note"
        />
        <p id={`${ids}-compte`} className={`m-0 text-xs ${trop ? "font-bold text-ton-erreur" : "text-texte-discret"}`}>{note.length} / 280 caractères</p>
        <Retour refus={vie.refus} id={`${ids}-refus`} />
        <button type="submit" aria-disabled={vie.geste.isPending || undefined} className={`${piluleFoncee} self-start aria-disabled:opacity-60`} data-testid="mission-thank-submit">
          Dire merci
        </button>
      </form>
    </Panneau>
  );
}

function Retirer({ m, h }: { m: Mission; h: NonNullable<Mission["team"]>["heroes"][number] }) {
  const vie = useVie(m);
  const ids = useId();
  const [motif, setMotif] = useState("");
  const [confirmer, setConfirmer] = useState(false);
  const bouton = useRef<HTMLButtonElement>(null);
  const retour = useRef(false);
  useEffect(() => {
    if (confirmer || !retour.current) return;
    retour.current = false;
    bouton.current?.focus();
  }, [confirmer]);
  return (
    <Panneau resume="Retirer de la mission" testId="mission-remove" label={`Retirer ${h.name} de la mission`}>
      <div className="mt-1 flex flex-col gap-2">
        <label htmlFor={`${ids}-motif`} className="text-xs font-semibold text-encre-douce">
          Le motif (privé)
        </label>
        <textarea id={`${ids}-motif`} rows={2} maxLength={2000} value={motif} onChange={(e) => setMotif(e.target.value)} className={`${champ} py-2`} data-testid="mission-remove-reason" />
        <p className="m-0 text-xs text-texte-discret">Le motif reste entre admins. En public, la personne « a passé le relais ».</p>
        <Retour refus={vie.refus} id={`${ids}-refus`} />
        {confirmer ? (
          <ConfirmationEnLigne
            texte={`Retirer ${h.name} de la mission ?`}
            libelle="Retirer"
            danger
            envoi={vie.geste.isPending}
            onConfirmer={() => vie.lancer({ geste: "retirer", assignmentId: h.assignment_id, reason: motif }, "Ce Hero n'a pas pu être retiré.", { apres: "mission-titre", surRefus: () => setConfirmer(false) })}
            onAnnuler={() => {
              retour.current = true;
              setConfirmer(false);
            }}
            testId="mission-remove-confirm"
          />
        ) : (
          <button ref={bouton} type="button" onClick={() => setConfirmer(true)} className={`${piluleClaire} self-start`} data-testid="mission-remove-submit">
            Retirer
          </button>
        )}
      </div>
    </Panneau>
  );
}
