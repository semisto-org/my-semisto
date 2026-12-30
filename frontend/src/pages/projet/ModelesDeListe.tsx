import { useEffect, useRef, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { useModelesDeListe, useUtiliserModele, type ModeleDeListe } from "../../api/projectHillChart";
import { jourDe } from "../../lib/dates";
import { bouton, carte, champ, etiquette, focus } from "./ecriture";

// « Utiliser un modèle de liste… » (v1 todolist_template_copies/new) : les
// modèles du hub avec leurs premières tâches, la date d'ancrage sur laquelle
// les échéances relatives (« J-7 », « J+30 ») se calent, et la dépose dans le
// todoset du projet.

const READ_ONLY = "Tu lis ce projet sans pouvoir y écrire.";

export function ModelesDeListe() {
  const { id = "" } = useParams();
  const valide = /^[1-9]\d*$/.test(id);
  const requete = useModelesDeListe(valide ? id : "");
  const utiliser = useUtiliserModele(id);
  const navigate = useNavigate();
  const me = useMe();
  const titre = useRef<HTMLHeadingElement>(null);
  const [ancrage, setAncrage] = useState(() => jourDe(new Date()));
  const [erreur, setErreur] = useState("");
  const [choisi, setChoisi] = useState<number | null>(null);
  const donnees = requete.data;
  const introuvable = !valide || (requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  const pret = Boolean(donnees) || introuvable || requete.isError;
  const pose = useRef(false);
  useEffect(() => {
    if (!pret || pose.current) return;
    pose.current = true;
    titre.current?.focus();
  }, [pret]);

  const poser = (m: ModeleDeListe) => {
    if (!donnees || utiliser.isPending) return;
    setErreur("");
    setChoisi(m.id);
    utiliser.mutate(
      { hubId: donnees.projet.hub_id, templateId: m.id, anchor: ancrage },
      {
        onSuccess: (r) =>
          navigate(`/projects/${id}/tasks`, {
            state: { annonce: `Le modèle « ${m.name} » est déposé : une liste de ${r.liste.tasks} tâche${r.liste.tasks > 1 ? "s" : ""}.` },
          }),
        onError: (e) => setErreur(e instanceof ApiError && e.code === "read_only_project" ? READ_ONLY : "Le modèle n'a pas pu être déposé. Réessaie."),
      },
    );
  };

  return (
    <div className="flex max-w-[960px] flex-col gap-5 pb-10">
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link to={valide ? `/projects/${id}/tasks` : "/projects"} className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}>
          <span aria-hidden="true">←</span>
          {donnees ? donnees.todoset.title : "Tâches"}
        </Link>
        {donnees && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{donnees.projet.name}</span>}
      </nav>
      <h1 ref={titre} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
        {introuvable ? "Modèles introuvables" : "Modèles de listes de tâches"}
      </h1>
      {introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`font-bold text-prune underline ${focus}`}>
            Voir mes projets
          </Link>
        </p>
      ) : !donnees ? (
        requete.isError ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les modèles.</p>
            <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-encre text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des modèles…
          </p>
        )
      ) : donnees.read_only ? (
        <p className="m-0 text-encre-douce">{READ_ONLY}</p>
      ) : donnees.todolist_templates.length === 0 ? (
        <div className="flex flex-col gap-2" data-testid="template-copy-blank">
          <p className="m-0 max-w-xl text-encre-douce">
            Tu refais souvent les mêmes tâches ? Un modèle de liste les range une fois pour toutes, et tu le déposes dans n'importe quel projet.
          </p>
          {donnees.can_manage &&
            (me.data?.current_hub?.id === donnees.projet.hub_id ? (
              <Link to="/hub/settings/list-templates" className={`inline-flex min-h-11 items-center self-start font-bold text-prune underline ${focus}`}>
                Créer un modèle dans les réglages du hub
              </Link>
            ) : (
              <p className="m-0 max-w-xl text-sm text-texte-discret">
                Les modèles se créent dans les réglages du hub du projet, après être passé sur ce hub.
              </p>
            ))}
        </div>
      ) : (
        <>
          <p className="m-0 text-sm text-encre-douce">Choisis un modèle : il dépose une liste, avec ses tâches dans l'ordre.</p>
          <div className="flex flex-wrap items-center gap-2">
            <label htmlFor="modele-ancrage" className={etiquette}>
              Date d'ancrage
            </label>
            <input id="modele-ancrage" type="date" value={ancrage} onChange={(e) => setAncrage(e.target.value)} aria-describedby="modele-ancrage-aide" className={`${champ} w-auto`} />
            <span id="modele-ancrage-aide" className="text-xs text-texte-discret">
              Les échéances « J-7 », « J+30 » se calent sur cette date.
            </span>
          </div>
          {erreur && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <ul className="m-0 grid list-none gap-4 p-0 sm:grid-cols-2 lg:grid-cols-3">
            {donnees.todolist_templates.map((m) => (
              <li key={m.id} className={`${carte} flex flex-col`}>
                <h2 className="m-0 text-base font-bold text-encre">{m.name}</h2>
                <p className="m-0 mt-1 text-xs text-texte-discret">{m.tasks === 0 ? "Aucune tâche" : m.tasks === 1 ? "1 tâche" : `${m.tasks} tâches`}</p>
                <ul className="m-0 mt-2 flex list-none flex-col gap-0.5 p-0 text-sm text-encre-douce">
                  {m.items.map((i, n) => (
                    <li key={n} className="truncate">
                      · {i.title}
                      {i.offset && <span className="ml-1 text-xs text-texte-discret">{i.offset}</span>}
                    </li>
                  ))}
                  {m.tasks > m.items.length && <li className="text-texte-discret">…</li>}
                </ul>
                <button
                  type="button"
                  onClick={() => poser(m)}
                  aria-disabled={utiliser.isPending || undefined}
                  aria-label={`Utiliser ce modèle : ${m.name}`}
                  className={`${bouton} mt-3 self-start bg-encre text-white aria-disabled:opacity-60`}
                >
                  {utiliser.isPending && choisi === m.id ? "Dépose…" : "Utiliser ce modèle"}
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}
