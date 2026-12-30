import { useEffect, useId, useMemo, useRef, useState, type FormEvent, type KeyboardEvent, type PointerEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { deplacerDansLOrdre, useOrdonnerListes, useRetenirListesTerminees, useTachesDuProjet, type ListeTaches, type TacheProjet, type TodosetProjet } from "../../api/projectTodoset";
import { useCreateTodolist } from "../../api/projectTodolist";
import { ecartEnJours, echeance } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { Modale } from "../../ui/Modale";
import { PageHeader } from "../../ui/PageHeader";
import { EmptyState } from "../../ui/Retours";
import { focus } from "./ecriture";
import { GestesDeLOutil } from "./Taches";
import { TodoDetail } from "./TodoDetail";
import { TodolistPage } from "./TodolistPage";
import { TasksTabs } from "./TasksTabs";
import { COLLECTIF } from "./seauDesTaches";

// La section « Tâches » du collectif (Michael, 2026-12-16) : une carte par liste,
// plus les tâches elles-mêmes. Une carte dit ce qui reste à faire, l'avancement,
// les deux tâches les plus proches de leur échéance (sinon les deux premières),
// le retard, les groupes et les personnes assignées. Cliquer ouvre la liste dans
// une modale ; cliquer une tâche la montre dans la même modale, avec le retour à
// sa liste et la tâche voisine. L'adresse suit (/tasks/todolists/:id,
// /tasks/todos/:id) : un lien partagé rouvre la même modale sur les cartes.
// L'ordre des cartes est celui des listes ; tout membre le change en glissant une
// carte (ou au clavier, flèches sur sa poignée). Une liste neuve arrive à la fin.

const SECTION = "/tasks";

type Filtre = "toutes" | "moi" | "echeance";

export function SectionTaches() {
  const { todolistId, todoId } = useParams();
  const requete = useTachesDuProjet(COLLECTIF);
  const donnees = requete.data;
  const titre = useRef<HTMLHeadingElement>(null);
  const navigate = useNavigate();
  const fermer = () => navigate(SECTION);
  const todoset = donnees?.todoset ?? null;
  const reservee = requete.error instanceof ApiError && requete.error.status === 403;

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      {reservee ? (
        <>
          <PageHeader title="Tâches" titleRef={titre} />
          <TasksTabs />
          <p className="m-0 text-encre-douce">Les tâches du collectif sont réservées à ses membres actifs.</p>
        </>
      ) : requete.isPending ? (
        <>
          <PageHeader title="Tâches" titleRef={titre} />
          <p role="status" className="m-0 text-texte-discret">
            Chargement des tâches…
          </p>
        </>
      ) : requete.isError || !donnees || !todoset ? (
        <>
          <PageHeader title="Tâches" titleRef={titre} />
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les tâches.</p>
            <Button variant="primary" onClick={() => void requete.refetch()}>
              Réessayer
            </Button>
          </div>
        </>
      ) : (
        <Cartes todoset={todoset} date={donnees.date} hubId={donnees.projet.hub_id} lectureSeule={donnees.projet.read_only} titre={titre} />
      )}

      {todolistId && (
        <Modale key="liste" onFermer={fermer} barre={<BarreDeListe onFermer={fermer} />}>
          <TodolistPage enModale />
        </Modale>
      )}
      {todoId && (
        <Modale key="tache" onFermer={fermer} barre={<BarreDeTache todoId={Number(todoId)} todoset={todoset} onFermer={fermer} />}>
          <TodoDetail enModale />
        </Modale>
      )}
    </div>
  );
}

// ── Les cartes ───────────────────────────────────────────────────────────────

const ouvertesDe = (l: ListeTaches): TacheProjet[] => [...l.taches, ...l.groupes.flatMap((g) => g.taches)];

// Les deux tâches de l'aperçu : les plus proches de leur échéance (le retard
// d'abord, c'est le plus proche), puis, s'il en manque, les premières de la liste.
export function apercuDe(l: ListeTaches): TacheProjet[] {
  const ouvertes = ouvertesDe(l);
  const datees = ouvertes.filter((t) => t.due_on).sort((a, b) => (a.due_on! < b.due_on! ? -1 : a.due_on! > b.due_on! ? 1 : 0));
  return [...datees, ...ouvertes.filter((t) => !t.due_on)].slice(0, 2);
}

function personnesDe(l: ListeTaches) {
  const vues = new Map<number, string>();
  for (const t of ouvertesDe(l)) for (const a of t.assignees) vues.set(a.id, a.name);
  return [...vues].map(([id, name]) => ({ id, name }));
}

function Cartes({
  todoset,
  date,
  hubId,
  lectureSeule,
  titre,
}: {
  todoset: TodosetProjet;
  date: string;
  hubId: number;
  lectureSeule: boolean;
  titre: React.RefObject<HTMLHeadingElement | null>;
}) {
  const moi = useMe().data?.id;
  const [filtre, setFiltre] = useState<Filtre>("toutes");
  const [annonce, setAnnonce] = useState("");
  const minuteur = useRef<number | undefined>(undefined);
  const annoncer = (t: string) => {
    setAnnonce("");
    window.clearTimeout(minuteur.current);
    minuteur.current = window.setTimeout(() => setAnnonce(t), 50);
  };
  useEffect(() => () => window.clearTimeout(minuteur.current), []);

  // L'ordre montré : celui du serveur, ou celui qu'on vient de glisser en attendant sa relecture.
  const [ordre, setOrdre] = useState<number[] | null>(null);
  useEffect(() => setOrdre(null), [todoset]);
  const ordonner = useOrdonnerListes(COLLECTIF);
  const tous = ordre ?? todoset.listes.map((l) => l.id);
  const parId = useMemo(() => new Map(todoset.listes.map((l) => [l.id, l])), [todoset.listes]);
  const listes = tous.map((id) => parId.get(id)).filter((l): l is ListeTaches => !!l);

  // Les listes entièrement faites se replient ; le choix est retenu par personne (v1 #792).
  const [terminees, setTerminees] = useState(todoset.listes_terminees_affichees);
  const retenir = useRetenirListesTerminees(COLLECTIF);
  const nbTerminees = listes.filter((l) => l.terminee).length;
  const basculerTerminees = () => {
    const voulu = !terminees;
    setTerminees(voulu);
    retenir.mutate({ affichees: voulu, hubId });
  };

  const garder = (l: ListeTaches) => {
    if (l.terminee && !terminees) return false;
    if (filtre === "moi") return ouvertesDe(l).some((t) => t.assignees.some((a) => a.id === moi));
    if (filtre === "echeance") return ouvertesDe(l).some((t) => t.due_on);
    return true;
  };
  const visibles = listes.filter(garder);
  const glissable = filtre === "toutes" && !lectureSeule;

  const enregistrer = (nouveau: number[], dit: string) => {
    setOrdre(nouveau);
    ordonner.mutate(
      { todosetId: todoset.id, ids: nouveau, hubId },
      {
        onSuccess: () => annoncer(dit),
        onError: () => {
          setOrdre(null);
          annoncer("Le nouvel ordre n'a pas pu être enregistré. Réessaie.");
        },
      },
    );
  };

  const glisser = useGlisserCartes(visibles.map((l) => l.id), (ids, id) => {
    // L'ordre complet : les listes cachées (terminées repliées) gardent leur place relative.
    const restants = tous.filter((x) => !ids.includes(x));
    const complet = [...ids];
    tous.forEach((x, i) => {
      if (restants.includes(x)) complet.splice(Math.min(i, complet.length), 0, x);
    });
    if (complet.join() === tous.join()) return;
    const l = parId.get(id);
    enregistrer(complet, `« ${l?.title ?? "La liste"} » est en position ${ids.indexOf(id) + 1} sur ${ids.length}.`);
  });

  const auClavier = (e: KeyboardEvent<HTMLButtonElement>, l: ListeTaches) => {
    const vers = e.key === "ArrowLeft" || e.key === "ArrowUp" ? "haut" : e.key === "ArrowRight" || e.key === "ArrowDown" ? "bas" : null;
    if (!vers) return;
    e.preventDefault();
    const ids = visibles.map((x) => x.id);
    const nouveau = deplacerDansLOrdre(tous, ids, l.id, vers);
    if (!nouveau) return;
    const rang = ids.indexOf(l.id) + (vers === "haut" ? 0 : 2);
    enregistrer(nouveau, `« ${l.title} » est en position ${rang} sur ${ids.length}.`);
    requestAnimationFrame(() => document.getElementById(`poignee-liste-${l.id}`)?.focus());
  };

  const ouvertes = listes.filter((l) => !l.terminee).flatMap(ouvertesDe);
  const enRetard = ouvertes.filter((t) => t.due_on && ecartEnJours(t.due_on, date) < 0).length;
  const libres = todoset.libres.taches;
  const [creation, setCreation] = useState(false);

  return (
    <>
      <PageHeader
        title="Tâches"
        titleRef={titre}
        lead="Les listes du collectif, hors projet. Tous les membres actifs y ont accès et peuvent s'y assigner."
        actions={
          <>
            <GestesDeLOutil todoset={todoset} hubId={hubId} projetId={COLLECTIF} lectureSeule={lectureSeule} annoncer={annoncer} />
            {!lectureSeule && (
              <Button variant="create" onClick={() => setCreation(true)}>
                Nouvelle liste
              </Button>
            )}
          </>
        }
      />

      <TasksTabs />

      {todoset.listes.length === 0 && !creation ? (
        <EmptyState titre="Pas encore de liste" phrase="Une liste rassemble les tâches d'un même sujet. Crée la première." action={lectureSeule ? undefined : { libelle: "Nouvelle liste", onClick: () => setCreation(true) }} />
      ) : (
        <>
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="m-0 flex flex-wrap gap-x-4 gap-y-1 text-secondaire text-texte-discret" data-help="tasks-summary">
              <span>
                <b className="text-encre">{listes.filter((l) => !l.terminee).length}</b> liste{listes.filter((l) => !l.terminee).length > 1 ? "s" : ""}
              </span>
              <span>
                <b className="text-encre">{ouvertes.length}</b> tâche{ouvertes.length > 1 ? "s" : ""} à faire
              </span>
              {enRetard > 0 && (
                <span className="font-bold text-ton-erreur">
                  {enRetard} en retard
                </span>
              )}
            </p>
            <div role="group" aria-label="Montrer" data-help="tasks-filters" className="flex rounded-full bg-white p-[3px] ring-1 ring-inset ring-encre/10">
              {(
                [
                  ["toutes", "Toutes"],
                  ["moi", "Assignées à moi"],
                  ["echeance", "Avec échéance"],
                ] as const
              ).map(([id, libelle]) => (
                <button
                  key={id}
                  type="button"
                  aria-pressed={filtre === id}
                  onClick={() => setFiltre(id)}
                  className={`min-h-9 rounded-full px-3 text-secondaire font-bold sm:px-3.5 ${focus} ${filtre === id ? "bg-encre text-white" : "text-encre-douce hover:text-encre"}`}
                >
                  {libelle}
                </button>
              ))}
            </div>
          </div>

          <ul role="list" className="m-0 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2 sm:gap-4 xl:grid-cols-3 xl:gap-5" {...glisser.zone}>
            {visibles.map((l) => (
              <Carte
                key={l.id}
                liste={l}
                date={date}
                glissable={glissable}
                enCours={glisser.enCours === l.id}
                onPoignee={glisser.saisir(l.id)}
                onToucheP={(e) => auClavier(e, l)}
              />
            ))}
            {creation && (
              <li className="list-none">
                <NouvelleListe todosetId={todoset.id} hubId={hubId} onFermer={() => setCreation(false)} />
              </li>
            )}
            {!creation && !lectureSeule && filtre === "toutes" && (
              <li className="list-none" data-help="tasks-new-list">
                <button
                  type="button"
                  onClick={() => setCreation(true)}
                  className={`flex h-full min-h-[120px] w-full flex-col items-center justify-center gap-2 rounded-carte border-2 border-dashed border-encre/15 bg-transparent text-courant font-bold text-prune hover:bg-white/60 sm:min-h-[200px] ${focus}`}
                >
                  <Icon name="ajouter" size={22} />
                  Nouvelle liste
                </button>
              </li>
            )}
          </ul>

          {visibles.length === 0 && filtre !== "toutes" && (
            <p className="m-0 text-encre-douce">{filtre === "moi" ? "Aucune liste ne t'assigne une tâche à faire." : "Aucune liste n'a de tâche avec échéance."}</p>
          )}

          {nbTerminees > 0 && (
            <button type="button" onClick={basculerTerminees} className={`self-start rounded-full px-2 py-2 text-secondaire font-bold text-texte-discret hover:text-encre ${focus}`}>
              {terminees ? "Replier les listes terminées" : nbTerminees > 1 ? `Afficher les ${nbTerminees} listes terminées` : "Afficher la liste terminée"}
            </button>
          )}

          {libres.length > 0 && (
            <section aria-labelledby="taches-sans-liste" className="rounded-carte bg-white px-[22px] py-5 shadow-carte-douce">
              <h2 id="taches-sans-liste" className="m-0 mb-2 text-h3-carte font-black text-encre">
                Sans liste
              </h2>
              <ul className="m-0 flex list-none flex-col p-0">
                {libres.map((t) => (
                  <li key={t.id}>
                    <Link to={`${SECTION}/todos/${t.id}`} className={`flex min-h-11 items-center rounded-ligne px-2 text-corps text-encre no-underline hover:bg-survol-liste ${focus}`}>
                      {t.title}
                    </Link>
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {annonce}
      </p>
    </>
  );
}

function Carte({
  liste,
  date,
  glissable,
  enCours,
  onPoignee,
  onToucheP,
}: {
  liste: ListeTaches;
  date: string;
  glissable: boolean;
  enCours: boolean;
  onPoignee: (e: PointerEvent<HTMLButtonElement>) => void;
  onToucheP: (e: KeyboardEvent<HTMLButtonElement>) => void;
}) {
  const ouvertes = ouvertesDe(liste);
  const faites = liste.terminees.length;
  const total = ouvertes.length + faites;
  const pct = total ? Math.round((faites / total) * 100) : 0;
  const apercu = apercuDe(liste);
  const reste = ouvertes.length - apercu.length;
  const retard = ouvertes.filter((t) => t.due_on && ecartEnJours(t.due_on, date) < 0).length;
  const prochaine = apercu.find((t) => t.due_on && ecartEnJours(t.due_on, date) >= 0);
  const personnes = personnesDe(liste);
  const visibles = personnes.slice(0, 4);
  const titreId = `carte-liste-${liste.id}`;

  return (
    <li
      data-carte-liste={liste.id}
      className={`group relative list-none rounded-carte bg-white shadow-carte-douce transition-[box-shadow,transform,opacity] hover:-translate-y-0.5 hover:shadow-card-hover focus-within:shadow-card-hover ${enCours ? "z-10 scale-[1.02] opacity-80 shadow-card-hover" : ""}`}
    >
      <Link
        to={`${SECTION}/todolists/${liste.id}`}
        aria-labelledby={titreId}
        className={`flex h-full flex-col gap-3 rounded-carte px-[22px] pb-[18px] pt-5 text-encre no-underline sm:min-h-[212px] ${focus}`}
      >
        <span className="flex items-start justify-between gap-3">
          <h2 id={titreId} className="m-0 line-clamp-2 text-h3-carte font-black leading-[1.2] [overflow-wrap:anywhere]">
            {liste.title}
          </h2>
          <span className="shrink-0 text-[22px] font-black leading-none tabular-nums" aria-label={`${ouvertes.length} à faire`}>
            {ouvertes.length}
          </span>
        </span>

        <span className="block">
          <span className="block h-1.5 overflow-hidden rounded-full bg-terre" aria-hidden="true">
            <span className="block h-full rounded-full bg-vert-action" style={{ width: `${pct}%` }} />
          </span>
          <span className="mt-1.5 flex justify-between text-xs text-texte-discret">
            <span>{total === 0 ? "Liste vide" : liste.terminee ? "Tout est fait" : faites ? `${faites} faite${faites > 1 ? "s" : ""} sur ${total}` : "Rien de coché pour l'instant"}</span>
            {faites > 0 && ouvertes.length > 0 && <span className="tabular-nums">{pct} %</span>}
          </span>
        </span>

        <span className="flex flex-1 flex-col gap-1.5">
          {apercu.map((t) => {
            const enRetard = !!t.due_on && ecartEnJours(t.due_on, date) < 0;
            return (
              <span key={t.id} className="flex items-center gap-2 text-[13.5px] text-encre-douce">
                <span aria-hidden="true" className="size-[13px] shrink-0 rounded-[4px] ring-[1.5px] ring-inset ring-prune/40" />
                <span className="line-clamp-1 min-w-0 flex-1">{t.title}</span>
                {t.due_on && (
                  <span className={`shrink-0 text-[11.5px] font-bold ${enRetard ? "text-ton-erreur" : "text-ton-attention"}`}>
                    <span className="sr-only">{enRetard ? "En retard, échéance : " : "Échéance : "}</span>
                    {echeance(t.due_on, date)}
                  </span>
                )}
              </span>
            );
          })}
          {reste > 0 && <span className="pl-[21px] text-[12.5px] text-texte-discret">+ {reste} autre{reste > 1 ? "s" : ""}</span>}
          {total === 0 && <span className="text-[13.5px] italic text-texte-discret">Aucune tâche pour l'instant</span>}
        </span>

        {(retard > 0 || prochaine || liste.groupes.length > 0 || liste.terminee || personnes.length > 0) && (
        <span className="flex min-h-7 items-center justify-between gap-2">
          <span className="flex flex-wrap gap-1.5">
            {retard > 0 ? (
              <span className="inline-flex h-6 items-center rounded-full bg-tuile-rose px-2.5 text-pastille font-bold text-ton-erreur">{retard} en retard</span>
            ) : prochaine ? (
              <span className="inline-flex h-6 items-center rounded-full bg-tuile-ble px-2.5 text-pastille font-bold text-ton-attention">Échéance {echeance(prochaine.due_on!, date)}</span>
            ) : null}
            {liste.groupes.length > 0 && (
              <span className="inline-flex h-6 items-center rounded-full bg-tuile-lavande px-2.5 text-pastille font-bold text-encre-douce">
                {liste.groupes.length} groupe{liste.groupes.length > 1 ? "s" : ""}
              </span>
            )}
            {liste.terminee && <span className="inline-flex h-6 items-center rounded-full bg-tuile-pousse px-2.5 text-pastille font-bold text-ton-succes">Terminée</span>}
          </span>
          {personnes.length > 0 && (
            <span role="img" aria-label={`Tâches assignées à ${personnes.map((p) => p.name).join(", ")}`} className="flex items-center">
              <span className="flex -space-x-1.5">
                {visibles.map((p) => (
                  <Avatar key={p.id} name={p.name} size={28} />
                ))}
              </span>
              {personnes.length > visibles.length && <span className="ml-1 text-xs font-bold text-texte-discret">+{personnes.length - visibles.length}</span>}
            </span>
          )}
        </span>
        )}
      </Link>

      {glissable && (
        <button
          type="button"
          id={`poignee-liste-${liste.id}`}
          aria-label={`Déplacer la liste « ${liste.title} »`}
          title="Glisser pour déplacer la liste (ou flèches du clavier)"
          onPointerDown={onPoignee}
          onKeyDown={onToucheP}
          className={`absolute left-1/2 top-0.5 flex h-6 w-11 -translate-x-1/2 cursor-grab touch-none items-center justify-center rounded-full text-prune/50 opacity-100 hover:text-prune focus-visible:opacity-100 active:cursor-grabbing sm:opacity-0 sm:group-hover:opacity-100 ${focus}`}
        >
          <svg aria-hidden="true" width="22" height="10" viewBox="0 0 22 10" fill="currentColor">
            <circle cx="5" cy="3" r="1.4" />
            <circle cx="11" cy="3" r="1.4" />
            <circle cx="17" cy="3" r="1.4" />
            <circle cx="5" cy="7" r="1.4" />
            <circle cx="11" cy="7" r="1.4" />
            <circle cx="17" cy="7" r="1.4" />
          </svg>
        </button>
      )}
    </li>
  );
}

// Le glisser d'une carte : on saisit sa poignée, la carte suit l'ordre de la
// grille sous le pointeur (avant ou après la carte survolée), et on lâche pour
// enregistrer. Rien ne part tant que l'ordre n'a pas changé.
function useGlisserCartes(ids: number[], lacher: (ordre: number[], id: number) => void) {
  const [enCours, setEnCours] = useState<number | null>(null);
  const [apercu, setApercu] = useState<number[] | null>(null);
  const etat = useRef<{ id: number; ordre: number[] } | null>(null);

  const saisir = (id: number) => (e: PointerEvent<HTMLButtonElement>) => {
    if (e.button !== 0) return;
    e.preventDefault();
    etat.current = { id, ordre: [...ids] };
    setEnCours(id);
    setApercu([...ids]);
    const bouger = (ev: globalThis.PointerEvent) => {
      const s = etat.current;
      if (!s) return;
      const sous = document.elementFromPoint(ev.clientX, ev.clientY)?.closest<HTMLElement>("[data-carte-liste]");
      const cible = sous ? Number(sous.dataset.carteListe) : null;
      if (!sous || cible === null || cible === s.id) return;
      const r = sous.getBoundingClientRect();
      const apres = ev.clientX > r.left + r.width / 2 || ev.clientY > r.bottom - r.height / 4;
      const sans = s.ordre.filter((x) => x !== s.id);
      const j = sans.indexOf(cible);
      sans.splice(apres ? j + 1 : j, 0, s.id);
      if (sans.join() === s.ordre.join()) return;
      s.ordre = sans;
      setApercu(sans);
    };
    const finir = () => {
      window.removeEventListener("pointermove", bouger);
      window.removeEventListener("pointerup", finir);
      window.removeEventListener("pointercancel", finir);
      const s = etat.current;
      etat.current = null;
      setEnCours(null);
      setApercu(null);
      if (s) lacher(s.ordre, s.id);
    };
    window.addEventListener("pointermove", bouger);
    window.addEventListener("pointerup", finir);
    window.addEventListener("pointercancel", finir);
  };

  // Pendant le geste, la grille montre l'ordre en cours (CSS `order`).
  const zone = {
    ref: (el: HTMLUListElement | null) => {
      if (!el) return;
      el.querySelectorAll<HTMLElement>("[data-carte-liste]").forEach((li) => {
        const i = apercu ? apercu.indexOf(Number(li.dataset.carteListe)) : -1;
        li.style.order = i >= 0 ? String(i) : "";
      });
    },
  };
  return { enCours, saisir, zone };
}

function NouvelleListe({ todosetId, hubId, onFermer }: { todosetId: number; hubId: number; onFermer: () => void }) {
  const creer = useCreateTodolist(COLLECTIF);
  const navigate = useNavigate();
  const ids = useId();
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const champ = useRef<HTMLInputElement>(null);
  useEffect(() => champ.current?.focus(), []);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const titre = nom.trim();
    if (!titre) {
      setErreur("Donne un nom à la liste.");
      champ.current?.focus();
      return;
    }
    creer.mutate(
      { todosetId, hubId, title: titre, description: "" },
      {
        onSuccess: (r) => {
          onFermer();
          navigate(`${SECTION}/todolists/${r.recording.id}`);
        },
        onError: () => setErreur("La liste n'a pas pu être créée. Réessaie."),
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onFermer();
        }
      }}
      aria-label="Nouvelle liste"
      className="flex h-full flex-col gap-3 rounded-carte bg-white px-[22px] py-5 shadow-carte-douce sm:min-h-[212px]"
    >
      <label htmlFor={`${ids}-nom`} className="text-sm font-bold text-encre">
        Nom de la liste
      </label>
      <input
        ref={champ}
        id={`${ids}-nom`}
        type="text"
        value={nom}
        autoComplete="off"
        maxLength={500}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? `${ids}-erreur` : undefined}
        onChange={(e) => setNom(e.target.value)}
        className={`min-h-11 w-full rounded-champ border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focus}`}
      />
      {erreur && (
        <p id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <p className="m-0 text-xs text-texte-discret">Elle s'ajoute à la fin. Tu pourras la glisser ailleurs.</p>
      <span className="mt-auto flex flex-wrap gap-2">
        <Button type="submit" variant="create" aria-disabled={creer.isPending || undefined}>
          {creer.isPending ? "Création…" : "Créer la liste"}
        </Button>
        <Button onClick={onFermer}>Annuler</Button>
      </span>
    </form>
  );
}

// ── Les barres de la modale ──────────────────────────────────────────────────

const rond = `inline-flex size-11 shrink-0 items-center justify-center rounded-full text-encre sm:size-9 ${focus}`;

function Fermer({ onFermer }: { onFermer: () => void }) {
  return (
    <button type="button" onClick={onFermer} aria-label="Fermer" title="Fermer (Échap)" className={`${rond} bg-canevas hover:bg-terre`}>
      <Icon name="fermer" size={16} />
    </button>
  );
}

function BarreDeListe({ onFermer }: { onFermer: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3 px-4 py-2.5 sm:px-7 sm:py-3">
      <Link to={SECTION} className={`inline-flex min-h-11 items-center gap-1 rounded-full text-secondaire font-bold text-texte-discret no-underline hover:text-encre sm:min-h-9 ${focus}`}>
        <Icon name="chevronGauche" size={16} />
        Toutes les listes
      </Link>
      <Fermer onFermer={onFermer} />
    </div>
  );
}

// La tâche voisine : dans l'ordre de sa liste (à faire, puis faites).
function voisinage(todoset: TodosetProjet | null, todoId: number) {
  if (!todoset) return null;
  for (const l of todoset.listes) {
    const suite = [...ouvertesDe(l), ...l.terminees];
    const i = suite.findIndex((t) => t.id === todoId);
    if (i >= 0) return { liste: l, i, n: suite.length, avant: suite[i - 1]?.id, apres: suite[i + 1]?.id };
  }
  return null;
}

function BarreDeTache({ todoId, todoset, onFermer }: { todoId: number; todoset: TodosetProjet | null; onFermer: () => void }) {
  const v = voisinage(todoset, todoId);
  const navigate = useNavigate();
  const fleche = (cible: number | undefined, nom: "chevronGauche" | "chevronDroite", libelle: string) =>
    cible ? (
      <Link to={`${SECTION}/todos/${cible}`} aria-label={libelle} title={libelle} className={`${rond} hover:bg-canevas`}>
        <Icon name={nom} size={16} />
      </Link>
    ) : (
      <span aria-hidden="true" className={`${rond} text-encre/20`}>
        <Icon name={nom} size={16} />
      </span>
    );
  return (
    <div
      className="flex items-center justify-between gap-2 px-3 py-2.5 sm:px-5 sm:py-3"
      onKeyDown={(e) => {
        // ← et → passent d'une tâche à l'autre quand le focus est dans la barre.
        if (!v) return;
        if (e.key === "ArrowLeft" && v.avant) navigate(`${SECTION}/todos/${v.avant}`);
        if (e.key === "ArrowRight" && v.apres) navigate(`${SECTION}/todos/${v.apres}`);
      }}
    >
      {v ? (
        <Link
          to={`${SECTION}/todolists/${v.liste.id}`}
          className={`inline-flex min-h-11 min-w-0 max-w-[60%] items-center gap-1.5 rounded-full bg-canevas pl-2.5 pr-3.5 text-bouton font-bold text-encre no-underline hover:bg-terre sm:min-h-9 ${focus}`}
        >
          <Icon name="chevronGauche" size={16} />
          <span className="truncate">{v.liste.title}</span>
        </Link>
      ) : (
        <Link to={SECTION} className={`inline-flex min-h-11 items-center gap-1.5 rounded-full bg-canevas pl-2.5 pr-3.5 text-bouton font-bold text-encre no-underline hover:bg-terre sm:min-h-9 ${focus}`}>
          <Icon name="chevronGauche" size={16} />
          Toutes les listes
        </Link>
      )}
      <span className="flex items-center gap-1">
        {v && v.n > 1 && (
          <>
            {fleche(v.avant, "chevronGauche", "Tâche précédente")}
            <span className="min-w-[52px] text-center text-libelle tabular-nums text-texte-discret">
              {v.i + 1} sur {v.n}
            </span>
            {fleche(v.apres, "chevronDroite", "Tâche suivante")}
          </>
        )}
        <Fermer onFermer={onFermer} />
      </span>
    </div>
  );
}
