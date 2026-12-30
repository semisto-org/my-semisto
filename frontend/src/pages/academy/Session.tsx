import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useInscrire, usePageSession, type Inscription, type PageSession } from "../../api/academySession";
import { Breadcrumb as FilReunion } from "../meetings/Common";
import { EnteteSession, Lien, euros, registerLook } from "./EnteteSession";
import { FilSession } from "./Presences";
import { Icon } from "../../ui/Icon";
import { RegistrationRow } from "./RegistrationRow";
import { GestesContexte, bouton, focus, jourCourt, messageErreur, pastille, type Cible, type Gestes } from "./registrationGestures";
import { SessionFunnel } from "./SessionFunnel";

export { dates, euros } from "./EnteteSession";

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

const carte = "rounded-carte bg-white shadow-carte-douce";

const pluriel = (n: number, un: string, plusieurs: string) => `${n} ${n > 1 ? plusieurs : un}`;

export function Session({ outil = false }: { outil?: boolean }) {
  const params = useParams();
  // Une session : `/academy/sessions/:id` ; un outil Participants : `/projects/:id/participants/:listeId`.
  const id = outil ? params.listeId : params.id;
  const page = usePageSession(id, outil);
  const titre = useRef<HTMLHeadingElement>(null);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);
  const nom = page.data?.session.nom;

  return (
    <div className="flex max-w-page flex-col gap-6">
      {outil ? (
        <FilReunion steps={[{ label: page.data?.outil?.projet.nom ?? "Projet", to: `/projects/${page.data?.outil?.projet.id ?? params.id}` }]} current={page.data?.outil?.titre ?? "Participants"} />
      ) : (
        <FilSession id={id} nom={nom} page="Inscriptions" />
      )}

      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-texte-discret">
          {outil ? "Chargement de la liste…" : "Chargement de la session…"}
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">{outil ? "Impossible de charger la liste." : "Impossible de charger la session."}</p>
            <button type="button" onClick={() => void page.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-encre-douce">{outil ? "Cette liste est introuvable, ou tu n'y as pas accès." : "Cette session est introuvable, ou tu n'y as pas accès."}</p>
        )
      ) : (
        <Contenu page={page.data} titre={titre} />
      )}
    </div>
  );
}

function trouverCible(c: Cible): HTMLElement | null {
  const bouton = document.getElementById("bouton-inscrire");
  if (c === "inscrire") return bouton;
  const ligne = document.querySelector<HTMLElement>(`[data-ligne="${c.inscription}"]`);
  // Sortie du filtre ouvert (« À confirmer » une fois confirmée) : le filtre, pas le vide.
  if (!ligne) return (c.quoi !== "nouvelle" && document.querySelector<HTMLElement>('[data-filtre][aria-pressed="true"]')) || bouton;
  // Un groupe replié (les annulées) : son résumé, pas une ligne cachée.
  const replie = ligne.closest("details:not([open])");
  if (replie) return replie.querySelector<HTMLElement>("summary");
  const nom = ligne.querySelector<HTMLElement>("[data-nom]");
  if (c.quoi === "encaisser") return ligne.querySelector<HTMLElement>("[data-enregistrer]") ?? nom;
  if (c.quoi === "echeance") return ligne.querySelector<HTMLElement>("[data-marquer-payee]") ?? ligne.querySelector<HTMLElement>("[data-titre-echeancier]") ?? nom;
  if (c.quoi === "plan") return ligne.querySelector<HTMLElement>("[data-titre-echeancier]") ?? nom;
  return nom;
}

function Contenu({ page, titre }: { page: PageSession; titre: RefObject<HTMLHeadingElement | null> }) {
  const [annonce, setAnnonce] = useState("");
  const [cible, setCible] = useState<{ c: Cible; avant: PageSession | null; depuis: Element | null } | null>(null);
  const minuteur = useRef<number | undefined>(undefined);
  // La région se vide avant chaque annonce : la même phrase deux fois se relit.
  const annoncer = (message: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(message), 60);
  };
  useEffect(() => () => window.clearTimeout(minuteur.current), []);
  // Le focus attend la page relue (la ligne a pu changer de groupe). Si la
  // personne va ailleurs entre-temps, on ne le lui reprend pas : la cible tombe.
  useEffect(() => {
    if (!cible) return;
    if (cible.avant !== page) {
      setCible(null);
      const ici = document.activeElement;
      // On ne déplace le focus que s'il est resté sur le geste, ou s'il est tombé
      // (élément retiré) : jamais s'il est parti ailleurs.
      if (ici === cible.depuis || ici === null || ici === document.body) trouverCible(cible.c)?.focus();
      return;
    }
    const ailleurs = (e: FocusEvent) => {
      if (e.target !== cible.depuis) setCible(null);
    };
    document.addEventListener("focusin", ailleurs);
    return () => document.removeEventListener("focusin", ailleurs);
  }, [cible, page]);
  const gestes: Gestes | null =
    !page.lecture && page.formulaire
      ? { listeId: page.id, page, formulaire: page.formulaire, annoncer, viser: (c, avant, depuis) => setCible({ c, avant: avant ?? null, depuis: depuis === undefined ? document.activeElement : depuis }) }
      : null;
  const [params, setParams] = useSearchParams();
  const vise = Number(params.get("collect"));
  const filtres = filtrer(page);
  // `?filter=` : the overview opens the list on what it announced.
  const asked = params.get("filter");
  const [choisi, setChoisi] = useState<CleFiltre>(() => (page.liste_attente.some((l) => l.id === vise) ? "waitlist" : (filtres.find((f) => f.cle === asked)?.cle ?? "all")));
  // `?register=1` (« Inscrire quelqu'un » on the other pages of the session): the form is open on arrival.
  const [inscrire, setInscrire] = useState(params.has("register"));
  const register = () => {
    setInscrire((x) => !x);
    if (params.has("register")) setParams((p) => (p.delete("register"), p), { replace: true });
  };
  // Un filtre qui s'est vidé et n'est plus proposé (la liste d'attente) : retour à « Toutes ».
  const filtre = filtres.find((f) => f.cle === choisi) ?? filtres[0]!;

  const registerButton = gestes && (
    <button id="bouton-inscrire" type="button" aria-expanded={inscrire} aria-controls="formulaire-inscription" onClick={register} className={`inline-flex ${registerLook} max-md:w-full`}>
      <Icon name="ajouter" size={15} />
      Inscrire quelqu'un
    </button>
  );

  return (
    <GestesContexte.Provider value={gestes}>
      <p role="status" className="sr-only">
        {annonce}
      </p>
      {page.outil ? (
        <header className="flex flex-wrap items-end justify-between gap-x-8 gap-y-4" data-testid="outil-entete">
          <div className="min-w-0">
            <h1 ref={titre} tabIndex={-1} className="m-0 break-words text-[clamp(1.75rem,5vw,2.5rem)] font-extrabold leading-tight tracking-tight text-encre outline-none">
              {page.outil.titre}
            </h1>
            <p className="m-0 mt-1 text-texte-discret">{page.outil.projet.nom}</p>
          </div>
          <Jauges page={page} />
        </header>
      ) : (
        <EnteteSession entete={page} actif="inscrits" titre={titre} register={registerButton} />
      )}

      <section aria-labelledby="titre-inscrits" data-help="session-registrants" className={`${carte} flex flex-col gap-3.5 px-4 pb-1.5 pt-[18px] md:gap-5 md:px-6 md:pb-[18px] md:pt-6`}>
        <div className="grid grid-cols-[minmax(0,1fr)_auto] items-center gap-x-6 gap-y-1 md:items-start">
          <h2 id="titre-inscrits" className="m-0 text-h2 font-black text-encre">
            Inscrit·es
          </h2>
          <div className="flex items-center gap-2 md:row-span-2">
            {page.inscription_publique.lien && <CopierLien lien={page.inscription_publique.lien} />}
            {page.outil && registerButton}
          </div>
          {!page.outil && (
            <div className="col-span-2 md:col-span-1">
              <Prix page={page} />
              <InscriptionPublique page={page} />
            </div>
          )}
        </div>
        {gestes && inscrire && (
          <FormulaireInscription
            gestes={gestes}
            fermer={(nouvelle, depuis) => {
              setInscrire(false);
              if (nouvelle) setChoisi("all");
              gestes.viser(nouvelle ? { inscription: nouvelle, quoi: "nouvelle" } : "inscrire", nouvelle ? page : undefined, depuis);
            }}
          />
        )}

        <Filtres filtres={filtres} actif={filtre.cle} choisir={setChoisi} />
        {filtre.cle === "process" && (
          <p className="m-0 text-secondaire text-texte-discret">Rien reçu depuis plus de {page.jours_a_traiter} jours : une dernière relance, ou l'annulation.</p>
        )}
        {filtre.lignes.length === 0 ? (
          <p className="m-0 mb-3 rounded-vide bg-fond-vide p-[22px] text-texte-discret">
            {page.resume.inscriptions === 0 && filtre.cle === "all" ? "Aucune inscription pour l'instant." : "Personne ici pour le moment."}
          </p>
        ) : (
          <Lignes lignes={filtre.lignes} testid="inscriptions" entetes />
        )}
      </section>

      {page.annulees.length > 0 && <Annulees lignes={page.annulees} />}

      {!page.outil && <SessionFunnel id={String(page.id)} />}

      {!page.outil && <EmailsAuto page={page} />}
    </GestesContexte.Provider>
  );
}

function Jauges({ page }: { page: PageSession }) {
  return (
    <div className="flex w-full flex-wrap gap-6 sm:w-auto" data-testid="jauges">
      <Jauge
        libelle={page.places.capacite ? `Places prises ${page.places.prises} / ${page.places.capacite}` : `Places prises ${page.places.prises} · illimitées`}
        part={page.places.capacite ? page.places.prises / page.places.capacite : 0}
        couleur="bg-prune"
      />
      <Jauge
        libelle={`Encaissé ${euros(page.resume.encaisse_cents)} / ${euros(page.resume.attendu_cents)}`}
        part={page.resume.attendu_cents ? page.resume.encaisse_cents / page.resume.attendu_cents : 0}
        couleur="bg-vert-action"
      />
    </div>
  );
}

function Jauge({ libelle, part, couleur }: { libelle: string; part: number; couleur: string }) {
  return (
    <div className="min-w-40 grow sm:grow-0">
      <div className="text-xs tabular-nums text-texte-discret">{libelle}</div>
      <div aria-hidden="true" className="mt-1 h-1.5 overflow-hidden rounded-full bg-tuile-lavande">
        <span className={`block h-full rounded-full ${couleur}`} style={{ width: `${Math.round(Math.min(Math.max(part, 0), 1) * 100)}%` }} />
      </div>
    </div>
  );
}

type CleFiltre = "all" | "confirm" | "collect" | "process" | "waitlist";
type Filtre = { cle: CleFiltre; nom: string; compte: string; lignes: Inscription[] };

// Les filtres remplacent les trois tuiles de chiffres : chacun compte ce qui attend un geste.
function filtrer(page: PageSession): Filtre[] {
  const vivantes = [...page.inscriptions, ...page.a_traiter];
  const aEncaisser = vivantes.filter((l) => l.paiement.etat === "unpaid" || l.paiement.etat === "partial");
  const reste = aEncaisser.reduce((t, l) => t + l.paiement.du_cents - l.paiement.paye_cents, 0);
  const f = (cle: CleFiltre, nom: string, lignes: Inscription[], suite = ""): Filtre => ({ cle, nom, lignes, compte: `${lignes.length}${suite}` });
  return [
    f("all", "Toutes", vivantes),
    f("confirm", "À confirmer", vivantes.filter((l) => l.statut === "registered")),
    f("collect", "À encaisser", aEncaisser, reste > 0 ? ` · ${euros(reste)}` : ""),
    ...(page.a_traiter.length ? [f("process", "À traiter", page.a_traiter)] : []),
    ...(page.liste_attente.length ? [f("waitlist", "Liste d'attente", page.liste_attente)] : []),
  ];
}

function Filtres({ filtres, actif, choisir }: { filtres: Filtre[]; actif: CleFiltre; choisir: (c: CleFiltre) => void }) {
  return (
    <div role="group" aria-label="Filtrer les inscriptions" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-0.5 [scrollbar-width:none] md:mx-0 md:flex-wrap md:overflow-visible md:p-0 [&::-webkit-scrollbar]:hidden">
      {filtres.map((f) => (
        <button
          key={f.cle}
          type="button"
          data-filtre
          data-help={f.cle === "process" ? "session-to-process" : undefined}
          aria-pressed={f.cle === actif}
          onClick={() => choisir(f.cle)}
          className={`h-11 flex-none whitespace-nowrap rounded-full border border-encre/14 px-[13px] text-secondaire font-bold md:h-[34px] ${f.cle === actif ? "bg-encre text-white" : "bg-white text-encre hover:bg-canevas"} ${focus}`}
        >
          {f.nom} <span className={`font-normal ${f.cle === actif ? "text-texte-sur-encre" : "text-texte-discret"}`}>{f.compte}</span>
        </button>
      ))}
    </div>
  );
}

const TITRE_COLONNE = "px-3 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret";

function Lignes({ lignes, testid, entetes = false }: { lignes: Inscription[]; testid: string; entetes?: boolean }) {
  return (
    <div>
      {entetes && (
        // Repères visuels seulement : chaque ligne se lit en entier sans eux.
        <div aria-hidden="true" className="hidden pb-2.5 md:grid md:grid-cols-[35fr_28fr_15fr_22fr]">
          <span className={TITRE_COLONNE}>Personne</span>
          <span className={TITRE_COLONNE}>Paiement</span>
          <span className={TITRE_COLONNE}>Statut</span>
          <span className={`${TITRE_COLONNE} text-right`}>Gestes</span>
        </div>
      )}
      <ul className="m-0 list-none p-0" data-testid={testid}>
        {lignes.map((l) => (
          <RegistrationRow key={l.id} l={l} />
        ))}
      </ul>
    </div>
  );
}

function Prix({ page }: { page: PageSession }) {
  const p = page.prix;
  const morceaux: string[] = [];
  if (p.base_cents !== null) {
    morceaux.push(euros(p.base_cents));
    if (p.acompte_cents) morceaux.push(`acompte ${euros(p.acompte_cents)}`);
    if (p.tva) morceaux.push(`TVA ${String(p.tva).replace(".", ",")} %`);
    if (p.autres_tarifs > 0) morceaux.push(pluriel(p.autres_tarifs, "autre tarif", "autres tarifs"));
    if (p.packs > 0) morceaux.push(pluriel(p.packs, "pack", "packs"));
  }
  const { prises, capacite } = page.places;
  return (
    <p className="m-0 text-courant text-texte-discret" data-testid="prix">
      {pluriel(prises, "place prise", "places prises")}
      {capacite ? ` sur ${capacite}` : ""}
      {" · "}
      {p.base_cents === null ? "Pas encore de prix" : morceaux.join(" · ")}
      {p.modifier && (
        <>
          {" · "}
          <Lien url={p.modifier} className={`text-prune underline hover:text-encre ${focus}`}>
            {p.base_cents === null ? "Fixer le prix" : "Modifier le prix"}
          </Lien>
        </>
      )}
    </p>
  );
}

// Le lien public à partager. Le champ ne se montre que si le navigateur refuse de copier.
function CopierLien({ lien }: { lien: string }) {
  const [copie, setCopie] = useState<"" | "ok" | "echec">("");
  const copier = async () => {
    try {
      await navigator.clipboard.writeText(lien);
      setCopie("ok");
    } catch {
      setCopie("echec");
    }
  };
  return (
    <div className="relative">
      <button
        type="button"
        onClick={() => void copier()}
        aria-label={copie === "ok" ? "Lien copié" : "Copier le lien d'inscription"}
        className={`${bouton} w-11 whitespace-nowrap border border-encre/14 bg-white px-0 text-encre hover:bg-canevas md:w-auto md:px-3.5 md:text-secondaire`}
      >
        <span className="md:hidden">
          <Icon name={copie === "ok" ? "check" : "lien"} />
        </span>
        <span className="hidden md:inline">{copie === "ok" ? "Lien copié" : "Copier le lien d'inscription"}</span>
      </button>
      <p role="status" className="sr-only">
        {copie === "ok" ? "Lien copié." : ""}
      </p>
      {copie === "echec" && (
        <div className="absolute right-0 top-full z-20 mt-1 flex w-72 flex-col gap-1.5 rounded-menu bg-white p-3 shadow-menu">
          <p role="alert" className="m-0 text-secondaire font-bold text-ton-erreur">
            Le lien n'a pas pu être copié : sélectionne-le ici.
          </p>
          <input aria-label="Lien d'inscription publique" type="text" readOnly value={lien} onFocus={(e) => e.currentTarget.select()} className={`${champ} font-mono text-xs`} />
        </div>
      )}
    </div>
  );
}

// Ce que le lien public permet : l'ouvrir quand il est ouvert, sinon pourquoi il ne l'est pas.
function InscriptionPublique({ page }: { page: PageSession }) {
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

function Annulees({ lignes }: { lignes: Inscription[] }) {
  const aRembourser = lignes.filter((l) => l.paiement.etat === "refund_due").length;
  return (
    <details className={`${carte} group px-4 py-3 md:px-6 md:py-4`} data-testid="annulees">
      <summary className={`flex min-h-11 cursor-pointer list-none flex-wrap items-center gap-2 font-bold text-texte-discret hover:text-encre ${focus} [&::-webkit-details-marker]:hidden`}>
        <span aria-hidden="true" className="transition group-open:rotate-90">›</span>
        {lignes.length === 1 ? "1 inscription annulée" : `${lignes.length} inscriptions annulées`}
        {aRembourser > 0 && <span className={`${pastille} bg-tuile-rose text-ton-erreur ring-ton-erreur/15`}>{aRembourser} à rembourser</span>}
      </summary>
      <div className="mt-3">
        <Lignes lignes={lignes} testid="liste-annulees" />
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
            {m.libelle} · {jourCourt(m.date)}
          </span>
        ))
      ) : (
        <span>Aucun e-mail automatique prévu pour l'instant.</span>
      )}
      <Lien url={e.url} className={`ml-auto inline-flex min-h-11 items-center font-bold text-prune underline ${focus}`}>
        Voir les e-mails
      </Lien>
    </div>
  );
}

const champ = `min-h-11 w-full rounded-xl border border-filet-champ bg-white px-3 text-[15px] text-encre ${focus}`;
const etiquetteChamp = "flex min-w-0 flex-col gap-1 text-sm font-semibold text-encre-douce";

// « Inscrire quelqu'un à la main », comme la v1 : prénom, nom, e-mail, tarif
// (sans liste quand il n'y en a qu'un), statut. La personne du hub est retrouvée
// par son e-mail, ou créée (`Participant.register_manually!`).
function FormulaireInscription({ gestes, fermer }: { gestes: Gestes; fermer: (nouvelle?: number, depuis?: Element | null) => void }) {
  const inscrire = useInscrire(gestes.listeId);
  const tarifs = gestes.formulaire.tarifs;
  const [prenom, setPrenom] = useState("");
  const [nom, setNom] = useState("");
  const [email, setEmail] = useState("");
  const [tarif, setTarif] = useState<string>(tarifs[0] ? String(tarifs[0].id) : "");
  const [statut, setStatut] = useState("registered");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (inscrire.isPending) return;
    const depuis = document.activeElement;
    inscrire.mutate(
      { first_name: prenom.trim(), last_name: nom.trim(), email: email.trim(), participant_category_id: tarif ? Number(tarif) : null, status: statut },
      {
        onSuccess: (r) => {
          gestes.annoncer(`${[prenom.trim(), nom.trim()].filter(Boolean).join(" ") || email.trim()} est inscrit·e.`);
          fermer(r.participant.recording_id, depuis);
        },
      },
    );
  };

  return (
    <form id="formulaire-inscription" onSubmit={envoyer} className="flex flex-col gap-3 rounded-2xl border border-encre/10 bg-fond-vide p-4" aria-label="Inscrire quelqu'un à la main">
      <p className="m-0 text-sm text-texte-discret">L'inscription en ligne passe par le lien public, à copier juste au-dessus.</p>
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
        <label className={etiquetteChamp}>
          Prénom
          <input value={prenom} onChange={(e) => setPrenom(e.target.value)} className={champ} autoComplete="off" />
        </label>
        <label className={etiquetteChamp}>
          Nom
          <input value={nom} onChange={(e) => setNom(e.target.value)} className={champ} autoComplete="off" />
        </label>
        <label className={etiquetteChamp}>
          E-mail
          <input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} className={champ} autoComplete="off" />
        </label>
        {tarifs.length > 1 && (
          <label className={etiquetteChamp}>
            Tarif
            <select value={tarif} onChange={(e) => setTarif(e.target.value)} className={champ}>
              {tarifs.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.libelle}
                </option>
              ))}
            </select>
          </label>
        )}
        <label className={etiquetteChamp}>
          Statut
          <select value={statut} onChange={(e) => setStatut(e.target.value)} className={champ}>
            {gestes.formulaire.statuts.map((st) => (
              <option key={st.cle} value={st.cle}>
                {st.libelle}
              </option>
            ))}
          </select>
        </label>
      </div>
      {inscrire.isError && (
        <p role="alert" className="m-0 text-sm font-semibold text-alerte">
          {messageErreur(inscrire.error, !!gestes.page.outil)}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={inscrire.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {inscrire.isPending ? "Inscription…" : "Inscrire"}
        </button>
        <button type="button" onClick={() => fermer()} className={`${bouton} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}
