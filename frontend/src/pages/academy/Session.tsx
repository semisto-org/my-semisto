import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useRegister, usePageSession, type RegistrationDetails, type PageSession } from "../../api/academySession";
import { Breadcrumb as MeetingThread } from "../meetings/Common";
import { SessionHeader, AppLink, euros, registerLook } from "./SessionHeader";
import { SessionThread } from "./Attendances";
import { Icon } from "../../ui/Icon";
import { RegistrationRow } from "./RegistrationRow";
import { ContextActions, button as buttonClass, focus, shortDay, errorMessage, badge as badgeClass, type Target, type Actions } from "./registrationGestures";
import { SessionFunnel } from "./SessionFunnel";

export { dates, euros } from "./SessionHeader";

// La page d'une session Academy, onglet « Inscrit·es » (maquette validée le 2026-12-24) : l'en-tête de la session
// (parcours, type, dates, lieu, animateur·rices, jauges) et ses onglets, puis UNE liste. Les filtres disent en
// chiffres ce qui attend un geste (à confirmer, à encaisser, à traiter, liste d'attente) ; chaque ligne dit qui, où en
// est l'argent (l'icône = le moyen de paiement, sa couleur = payé, incomplet, en retard) et offre UN geste, celui qui
// manque (`RegistrationRow`). Les annulées restent repliées dessous.
// Les gestes passent par les points d'API existants et ne s'offrent qu'à qui écrit dans la session.
// `?collect=<inscription>` (la fiche d'une personne, les e-mails) ouvre « Encaisser » sur cette ligne.
// Après un geste, le focus va là où la ligne se trouve maintenant (elle change de filtre avec son statut), jamais dans le vide.
// Pas de texte d'intro sur les pages Academy.
// Le même écran sert la liste d'un ancien outil Participants posé sur un projet qui n'est PAS une session
// (`/projects/:id/participants/:liste`, `outil`) : son en-tête est celui du projet, sans parcours, onglets, prix, lien
// d'inscription publique ni e-mails prévus (rien de cela n'existe pour lui), et ses fiches mènent à sa propre fiche.

const cardClass = "rounded-carte bg-white shadow-carte-douce";

const plural = (n: number, a: string, several: string) => `${n} ${n > 1 ? several : a}`;

export function Session({ outil: tool = false }: { outil?: boolean }) {
  const params = useParams();
  // Une session : `/academy/sessions/:id` ; un outil Participants : `/projects/:id/participants/:listeId`.
  const id = tool ? params.listId : params.id;
  const page = usePageSession(id, tool);
  const title = useRef<HTMLHeadingElement>(null);
  const notFound = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);
  const name = page.data?.session.nom;

  return (
    <div className="flex max-w-page flex-col gap-6">
      {tool ? (
        <MeetingThread steps={[{ label: page.data?.outil?.projet.nom ?? "Projet", to: `/projects/${page.data?.outil?.projet.id ?? params.id}` }]} current={page.data?.outil?.titre ?? "Participants"} />
      ) : (
        <SessionThread id={id} nom={name} page="Inscriptions" />
      )}

      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          {tool ? "Chargement de la liste…" : "Chargement de la session…"}
        </p>
      ) : notFound || !page.data ? (
        page.isError && !notFound ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">{tool ? "Impossible de charger la liste." : "Impossible de charger la session."}</p>
            <button type="button" onClick={() => void page.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">{tool ? "Cette liste est introuvable, ou tu n'y as pas accès." : "Cette session est introuvable, ou tu n'y as pas accès."}</p>
        )
      ) : (
        <Content page={page.data} titre={title} />
      )}
    </div>
  );
}

function findTarget(c: Target): HTMLElement | null {
  const button = document.getElementById("bouton-inscrire");
  if (c === "inscrire") return button;
  const row = document.querySelector<HTMLElement>(`[data-line-item="${c.inscription}"]`);
  // Sortie du filtre ouvert (« À confirmer » une fois confirmée) : le filtre, pas le vide.
  if (!row) return (c.quoi !== "nouvelle" && document.querySelector<HTMLElement>('[data-filter][aria-pressed="true"]')) || button;
  // Un groupe replié (les annulées) : son résumé, pas une ligne cachée.
  const folded = row.closest("details:not([open])");
  if (folded) return folded.querySelector<HTMLElement>("summary");
  const name = row.querySelector<HTMLElement>("[data-name]");
  if (c.quoi === "encaisser") return row.querySelector<HTMLElement>("[data-save]") ?? name;
  if (c.quoi === "echeance") return row.querySelector<HTMLElement>("[data-mark-paid]") ?? row.querySelector<HTMLElement>("[data-schedule-title]") ?? name;
  if (c.quoi === "plan") return row.querySelector<HTMLElement>("[data-schedule-title]") ?? name;
  return name;
}

function Content({ page, titre: title }: { page: PageSession; titre: RefObject<HTMLHeadingElement | null> }) {
  const [announcement, setAnnouncement] = useState("");
  const [target, setTarget] = useState<{ c: Target; avant: PageSession | null; depuis: Element | null } | null>(null);
  const timer = useRef<number | undefined>(undefined);
  // La région se vide avant chaque annonce : la même phrase deux fois se relit.
  const announce = (message: string) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(message), 60);
  };
  useEffect(() => () => window.clearTimeout(timer.current), []);
  // Le focus attend la page relue (la ligne a pu changer de groupe). Si la
  // personne va ailleurs entre-temps, on ne le lui reprend pas : la cible tombe.
  useEffect(() => {
    if (!target) return;
    if (target.avant !== page) {
      setTarget(null);
      const here = document.activeElement;
      // On ne déplace le focus que s'il est resté sur le geste, ou s'il est tombé
      // (élément retiré) : jamais s'il est parti ailleurs.
      if (here === target.depuis || here === null || here === document.body) findTarget(target.c)?.focus();
      return;
    }
    const elsewhere = (e: FocusEvent) => {
      if (e.target !== target.depuis) setTarget(null);
    };
    document.addEventListener("focusin", elsewhere);
    return () => document.removeEventListener("focusin", elsewhere);
  }, [target, page]);
  const actions: Actions | null =
    !page.lecture && page.formulaire
      ? { listeId: page.id, page, formulaire: page.formulaire, announce, aim: (c, before, from) => setTarget({ c, avant: before ?? null, depuis: from === undefined ? document.activeElement : from }) }
      : null;
  const [params, setParams] = useSearchParams();
  const aimed = Number(params.get("collect"));
  const filters = filter(page);
  // `?filter=` : the overview opens the list on what it announced.
  const asked = params.get("filter");
  const [chosen, setChosen] = useState<FilterKey>(() => (page.liste_attente.some((l) => l.id === aimed) ? "waitlist" : (filters.find((f) => f.cle === asked)?.cle ?? "all")));
  // `?register=1` (« Inscrire quelqu'un » on the other pages of the session): the form is open on arrival.
  const [registering, setRegistering] = useState(params.has("register"));
  const register = () => {
    setRegistering((x) => !x);
    if (params.has("register")) setParams((p) => (p.delete("register"), p), { replace: true });
  };
  // Un filtre qui s'est vidé et n'est plus proposé (la liste d'attente) : retour à « Toutes ».
  const activeFilter = filters.find((f) => f.cle === chosen) ?? filters[0]!;

  const registerButton = actions && (
    <button id="bouton-inscrire" type="button" aria-expanded={registering} aria-controls="formulaire-inscription" onClick={register} className={`inline-flex ${registerLook} max-md:w-full`}>
      <Icon name="add" size={15} />
      Inscrire quelqu'un
    </button>
  );

  return (
    <ContextActions.Provider value={actions}>
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {page.outil ? (
        <header className="flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="outil-entete">
          <div className="min-w-0">
            <h1 ref={title} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre outline-none">
              {page.outil.titre}
            </h1>
            <p className="m-0 mt-1 text-texte-discret">{page.outil.projet.nom}</p>
          </div>
          <Gauges page={page} />
        </header>
      ) : (
        <SessionHeader entete={page} actif="inscrits" titre={title} register={registerButton} />
      )}

      <section aria-labelledby="titre-inscrits" data-help="session-registrants" className={`${cardClass} flex flex-col gap-3.5 px-4 pb-1.5 pt-[18px] md:gap-5 md:px-6 md:pb-[18px] md:pt-6`}>
        <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-6 gap-y-1 md:items-start">
          <h2 id="titre-inscrits" className="m-0 text-h2 font-black text-encre">
            Inscrit·es
          </h2>
          <div className="flex items-center gap-2 md:row-span-2">
            {page.inscription_publique.lien && <CopyLink lien={page.inscription_publique.lien} />}
            {page.outil && registerButton}
          </div>
          {!page.outil && (
            <div className="col-span-2 md:col-span-1">
              <Price page={page} />
              <PublicRegistration page={page} />
            </div>
          )}
        </div>
        {actions && registering && (
          <RegistrationForm
            gestes={actions}
            fermer={(fresh, from) => {
              setRegistering(false);
              if (fresh) setChosen("all");
              actions.aim(fresh ? { inscription: fresh, quoi: "nouvelle" } : "inscrire", fresh ? page : undefined, from);
            }}
          />
        )}

        <Filters filtres={filters} actif={activeFilter.cle} choose={setChosen} />
        {activeFilter.cle === "process" && (
          <p className="m-0 text-secondaire text-texte-discret">Rien reçu depuis plus de {page.jours_a_traiter} jours : une dernière relance, ou l'annulation.</p>
        )}
        {activeFilter.lignes.length === 0 ? (
          <p className="m-0 mb-3 rounded-vide bg-fond-vide p-[22px] text-texte-discret">
            {page.resume.inscriptions === 0 && activeFilter.cle === "all" ? "Aucune inscription pour l'instant." : "Personne ici pour le moment."}
          </p>
        ) : (
          <Rows lignes={activeFilter.lignes} testid="inscriptions" headers />
        )}
      </section>

      {page.annulees.length > 0 && <Cancelled lignes={page.annulees} />}

      {!page.outil && <SessionFunnel id={String(page.id)} />}

      {!page.outil && <EmailsAuto page={page} />}
    </ContextActions.Provider>
  );
}

function Gauges({ page }: { page: PageSession }) {
  return (
    <div className="flex w-full flex-wrap gap-6 sm:w-auto" data-testid="jauges">
      <Gauge
        libelle={page.places.capacite ? `Places prises ${page.places.prises} / ${page.places.capacite}` : `Places prises ${page.places.prises} · illimitées`}
        part={page.places.capacite ? page.places.prises / page.places.capacite : 0}
        couleur="bg-prune"
      />
      <Gauge
        libelle={`Encaissé ${euros(page.resume.encaisse_cents)} / ${euros(page.resume.attendu_cents)}`}
        part={page.resume.attendu_cents ? page.resume.encaisse_cents / page.resume.attendu_cents : 0}
        couleur="bg-vert-action"
      />
    </div>
  );
}

function Gauge({ libelle: label, part, couleur: color }: { libelle: string; part: number; couleur: string }) {
  return (
    <div className="min-w-40 grow sm:grow-0">
      <div className="text-xs tabular-nums text-texte-discret">{label}</div>
      <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-tuile-lavande">
        <span className={`block h-full rounded-full ${color}`} style={{ width: `${Math.round(Math.min(Math.max(part, 0), 1) * 100)}%` }} />
      </div>
    </div>
  );
}

type FilterKey = "all" | "confirm" | "collect" | "process" | "waitlist";
type Filter = { cle: FilterKey; nom: string; compte: string; lignes: RegistrationDetails[] };

// Les filtres remplacent les trois tuiles de chiffres : chacun compte ce qui attend un geste.
function filter(page: PageSession): Filter[] {
  const live = [...page.inscriptions, ...page.a_traiter];
  const toCollect = live.filter((l) => l.paiement.etat === "unpaid" || l.paiement.etat === "partial");
  const remainder = toCollect.reduce((t, l) => t + l.paiement.du_cents - l.paiement.paye_cents, 0);
  const f = (key: FilterKey, name: string, rows: RegistrationDetails[], continuation = ""): Filter => ({ cle: key, nom: name, lignes: rows, compte: `${rows.length}${continuation}` });
  return [
    f("all", "Toutes", live),
    f("confirm", "À confirmer", live.filter((l) => l.statut === "registered")),
    f("collect", "À encaisser", toCollect, remainder > 0 ? ` · ${euros(remainder)}` : ""),
    ...(page.a_traiter.length ? [f("process", "À traiter", page.a_traiter)] : []),
    ...(page.liste_attente.length ? [f("waitlist", "Liste d'attente", page.liste_attente)] : []),
  ];
}

function Filters({ filtres: filters, actif: active, choose }: { filtres: Filter[]; actif: FilterKey; choose: (c: FilterKey) => void }) {
  return (
    <div role="group" aria-label="Filtrer les inscriptions" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-0.5 [scrollbar-width:none] md:mx-0 md:flex-wrap md:overflow-visible md:p-0 [&::-webkit-scrollbar]:hidden">
      {filters.map((f) => (
        <button
          key={f.cle}
          type="button"
          data-filter
          data-help={f.cle === "process" ? "session-to-process" : undefined}
          aria-pressed={f.cle === active}
          onClick={() => choose(f.cle)}
          className={`h-11 flex-none whitespace-nowrap rounded-full border border-encre/14 px-[13px] text-secondaire font-bold md:h-[34px] ${f.cle === active ? "bg-encre text-white" : "bg-white text-encre hover:bg-canevas"} ${focus}`}
        >
          {f.nom} <span className={`font-normal ${f.cle === active ? "text-texte-sur-encre" : "text-texte-discret"}`}>{f.compte}</span>
        </button>
      ))}
    </div>
  );
}

const COLUMN_TITLE_CLASS = "px-3 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret";

function Rows({ lignes: rows, testid, headers = false }: { lignes: RegistrationDetails[]; testid: string; headers?: boolean }) {
  return (
    <div>
      {headers && (
        // Repères visuels seulement : chaque ligne se lit en entier sans eux.
        <div aria-hidden="true" className="hidden pb-2.5 md:grid md:grid-cols-[35fr_28fr_15fr_22fr]">
          <span className={COLUMN_TITLE_CLASS}>Personne</span>
          <span className={COLUMN_TITLE_CLASS}>Paiement</span>
          <span className={COLUMN_TITLE_CLASS}>Statut</span>
          <span className={`${COLUMN_TITLE_CLASS} text-right`}>Gestes</span>
        </div>
      )}
      <ul className="m-0 list-none p-0" data-testid={testid}>
        {rows.map((l) => (
          <RegistrationRow key={l.id} l={l} />
        ))}
      </ul>
    </div>
  );
}

function Price({ page }: { page: PageSession }) {
  const p = page.prix;
  const chunks: string[] = [];
  if (p.base_cents !== null) {
    chunks.push(euros(p.base_cents));
    if (p.acompte_cents) chunks.push(`acompte ${euros(p.acompte_cents)}`);
    if (p.tva) chunks.push(`TVA ${String(p.tva).replace(".", ",")} %`);
    if (p.autres_tarifs > 0) chunks.push(plural(p.autres_tarifs, "autre tarif", "autres tarifs"));
    if (p.packs > 0) chunks.push(plural(p.packs, "pack", "packs"));
  }
  const { prises: taken, capacite: capacity } = page.places;
  return (
    <p className="m-0 text-courant text-texte-discret" data-testid="prix">
      {plural(taken, "place prise", "places prises")}
      {capacity ? ` sur ${capacity}` : ""}
      {" · "}
      {p.base_cents === null ? "Pas encore de prix" : chunks.join(" · ")}
      {p.modifier && (
        <>
          {" · "}
          <AppLink url={p.modifier} className={`text-prune underline hover:text-encre ${focus}`}>
            {p.base_cents === null ? "Fixer le prix" : "Modifier le prix"}
          </AppLink>
        </>
      )}
    </p>
  );
}

// Le lien public à partager. Le champ ne se montre que si le navigateur refuse de copier.
function CopyLink({ lien: link }: { lien: string }) {
  const [copied, setCopy] = useState<"" | "ok" | "echec">("");
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(link);
      setCopy("ok");
    } catch {
      setCopy("echec");
    }
  };
  return (
    <div className="relative">
      <button
        type="button"
        onClick={() => void copy()}
        aria-label={copied === "ok" ? "Lien copié" : "Copier le lien d'inscription"}
        className={`${buttonClass} w-11 whitespace-nowrap border border-encre/14 bg-white px-0 text-encre hover:bg-canevas md:w-auto md:px-3.5 md:text-secondaire`}
      >
        <span className="md:hidden">
          <Icon name={copied === "ok" ? "check" : "link"} />
        </span>
        <span className="hidden md:inline">{copied === "ok" ? "Lien copié" : "Copier le lien d'inscription"}</span>
      </button>
      <p role="status" className="sr-only">
        {copied === "ok" ? "Lien copié." : ""}
      </p>
      {copied === "echec" && (
        <div className="absolute right-0 top-full z-20 mt-1 flex w-72 flex-col gap-1.5 rounded-menu bg-white p-3 shadow-menu">
          <p role="alert" className="m-0 text-secondaire font-bold text-ton-erreur">
            Le lien n'a pas pu être copié : sélectionne-le ici.
          </p>
          <input aria-label="Lien d'inscription publique" type="text" readOnly value={link} onFocus={(e) => e.currentTarget.select()} className={`${fieldClass} font-mono text-xs`} />
        </div>
      )}
    </div>
  );
}

// Ce que le lien public permet : l'ouvrir quand il est ouvert, sinon pourquoi il ne l'est pas.
function PublicRegistration({ page }: { page: PageSession }) {
  const i = page.inscription_publique;
  return (
    <p className="m-0 text-courant text-texte-discret" data-testid="inscription-publique">
      Inscriptions en ligne : <span className="font-bold text-encre-douce">{i.mode_libelle.toLowerCase()}</span>
      {i.apercu ? (
        <>
          {" · "}
          <a href={i.apercu} target="_blank" rel="noopener" className={`text-prune underline hover:text-encre ${focus}`}>
            Voir le formulaire
          </a>
        </>
      ) : i.mode === "past" ? (
        ". Les séances sont passées : on ne peut plus s'inscrire."
      ) : (
        ". Passe le mode d'inscription à « Ouverte » dans les Réglages pour obtenir un lien public."
      )}
    </p>
  );
}

function Cancelled({ lignes: rows }: { lignes: RegistrationDetails[] }) {
  const toRefund = rows.filter((l) => l.paiement.etat === "refund_due").length;
  return (
    <details className={`${cardClass} group px-4 py-3 md:px-6 md:py-4`} data-testid="annulees">
      <summary className={`flex min-h-11 cursor-pointer list-none flex-wrap items-center gap-2 font-bold text-texte-discret hover:text-encre ${focus} [&::-webkit-details-marker]:hidden`}>
        <span aria-hidden="true" className="transition group-open:rotate-90">›</span>
        {rows.length === 1 ? "1 inscription annulée" : `${rows.length} inscriptions annulées`}
        {toRefund > 0 && <span className={`${badgeClass} bg-tuile-rose text-ton-erreur ring-ton-erreur/15`}>{toRefund} à rembourser</span>}
      </summary>
      <div className="mt-3">
        <Rows lignes={rows} testid="liste-annulees" />
      </div>
    </details>
  );
}

function EmailsAuto({ page }: { page: PageSession }) {
  const e = page.emails_auto;
  return (
    <div className="flex flex-wrap items-center gap-2 text-sm text-texte-discret" data-testid="emails-auto">
      <span className="font-bold text-encre-douce">Partira tout seul :</span>
      {e.prevus.length ? (
        e.prevus.map((m) => (
          <span key={`${m.genre}-${m.date}`} className="rounded-md border border-dashed border-encre/20 px-2 py-0.5 text-xs">
            {m.libelle} · {shortDay(m.date)}
          </span>
        ))
      ) : (
        <span>Aucun e-mail automatique prévu pour l'instant.</span>
      )}
      <AppLink url={e.url} className={`ml-auto inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
        Voir les e-mails
      </AppLink>
    </div>
  );
}

const fieldClass = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const fieldLabelClass = "flex min-w-0 flex-col gap-1 text-sm font-semibold text-encre-douce";

// « Inscrire quelqu'un à la main », comme la v1 : prénom, nom, e-mail, tarif
// (sans liste quand il n'y en a qu'un), statut. La personne du hub est retrouvée
// par son e-mail, ou créée (`Participant.register_manually!`).
function RegistrationForm({ gestes: actions, fermer: close }: { gestes: Actions; fermer: (fresh?: number, from?: Element | null) => void }) {
  const registering = useRegister(actions.listeId);
  const rates = actions.formulaire.tarifs;
  const [firstName, setFirstName] = useState("");
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [rate, setRate] = useState<string>(rates[0] ? String(rates[0].id) : "");
  const [status, setStatus] = useState("registered");

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (registering.isPending) return;
    const from = document.activeElement;
    registering.mutate(
      { first_name: firstName.trim(), last_name: name.trim(), email: email.trim(), participant_category_id: rate ? Number(rate) : null, status: status },
      {
        onSuccess: (r) => {
          actions.announce(`${[firstName.trim(), name.trim()].filter(Boolean).join(" ") || email.trim()} est inscrit·e.`);
          close(r.participant.recording_id, from);
        },
      },
    );
  };

  return (
    <form id="formulaire-inscription" onSubmit={send} className="flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide p-4" aria-label="Inscrire quelqu'un à la main">
      <p className="m-0 text-sm text-texte-discret">L'inscription en ligne passe par le lien public, à copier juste au-dessus.</p>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
        <label className={fieldLabelClass}>
          Prénom
          <input value={firstName} onChange={(e) => setFirstName(e.target.value)} className={fieldClass} autoComplete="off" />
        </label>
        <label className={fieldLabelClass}>
          Nom
          <input value={name} onChange={(e) => setName(e.target.value)} className={fieldClass} autoComplete="off" />
        </label>
        <label className={fieldLabelClass}>
          E-mail
          <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} className={fieldClass} autoComplete="off" />
        </label>
        {rates.length > 1 && (
          <label className={fieldLabelClass}>
            Tarif
            <select value={rate} onChange={(e) => setRate(e.target.value)} className={fieldClass}>
              {rates.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={fieldLabelClass}>
          Statut
          <select value={status} onChange={(e) => setStatus(e.target.value)} className={fieldClass}>
            {actions.formulaire.statuts.map((st) => (
              <option key={st.cle} value={st.cle}>
                {st.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {registering.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {errorMessage(registering.error, !!actions.page.outil)}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={registering.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {registering.isPending ? "Inscription…" : "Inscrire"}
        </button>
        <button type="button" onClick={() => close()} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}
