import { useEffect, useId, useRef, useState, type FormEvent, type RefObject } from "react";
import { useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useAjouterGroupe, useArchiverGroupe, useDeplacerOutil, useRenommerGroupe } from "../../api/projectTodoset";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { useFocusApres } from "./cartes";

// Organiser l'outil Tâches d'un projet : déplacer toutes ses listes vers un autre
// projet (v1 `todosets#move`, ISC-889), ajouter et renommer un groupe dans une
// liste (v1 `todo_groups`, #649), monter ou descendre une liste ou un groupe
// (v1 `reorder` par glisser-déposer, #738) : ici par deux boutons, au clavier.

const focusable = "focus-visible:outline-2 focus-visible:outline-prune";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-3 text-[15px] font-bold ${focusable}`;
const discret = `${bouton} border border-encre/14 bg-white text-encre-douce hover:text-encre`;
const refusDe = (e: unknown, defaut: string) => (e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : defaut);

type Destination = { id: number; name: string; hq: boolean };

// « Déplacer… » du ••• de la page v1 : l'outil entier change de projet, avec ses
// listes ET ses tâches libres. Ce que le geste emmène est dit avant d'être commis.
export function DeplacerLesListes({
  todosetId,
  hubId,
  projetId,
  nbListes,
  destinations,
  annoncer,
}: {
  todosetId: number;
  hubId: number;
  projetId: string;
  nbListes: number;
  destinations: Destination[];
  annoncer: (message: string) => void;
}) {
  const deplacer = useDeplacerOutil(projetId);
  const navigate = useNavigate();
  const id = useId();
  const [ouvert, setOuvert] = useState(false);
  const [choix, setChoix] = useState("");
  const [manque, setManque] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  const champ = `${id}-projet`;

  useEffect(() => {
    if (ouvert) titre.current?.focus();
  }, [ouvert]);

  if (destinations.length === 0) return null;

  const fermer = () => {
    setOuvert(false);
    setChoix("");
    setManque(false);
    setErreur(null);
    window.setTimeout(() => declencheur.current?.focus());
  };

  const valider = (e: FormEvent) => {
    e.preventDefault();
    if (deplacer.isPending) return;
    const d = destinations.find((x) => String(x.id) === choix);
    if (!d) {
      setManque(true);
      window.setTimeout(() => document.getElementById(champ)?.focus());
      return;
    }
    setErreur(null);
    deplacer.mutate(
      { todosetId, cible: d.id, hubId },
      {
        onSuccess: () => navigate(`/projets/${d.id}/taches`, { state: { annonce: `Listes déplacées dans le projet ${d.name}.` } }),
        onError: (err) => {
          setErreur(refusDe(err, "Les listes n'ont pas pu être déplacées. Rien n'a été changé."));
          annoncer("Le déplacement n'a pas pu être fait.");
        },
      },
    );
  };

  return (
    <div className="flex flex-col gap-2">
      {/* A migration gesture: a quiet link, not the widest button of the page (audit design, lot 6). */}
      <button
        ref={declencheur}
        type="button"
        aria-expanded={ouvert}
        onClick={() => (ouvert ? fermer() : setOuvert(true))}
        className="inline-flex min-h-11 items-center self-start text-sm text-texte-discret underline decoration-encre/20 underline-offset-4 hover:text-encre md:min-h-8 focus-visible:outline-2 focus-visible:outline-prune"
      >
        Déplacer les listes vers un autre projet
      </button>
      {ouvert && (
        <form
          noValidate
          onSubmit={valider}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              fermer();
            }
          }}
          aria-labelledby={`${id}-titre`}
          className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4"
        >
          <h2 id={`${id}-titre`} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
            Déplacer les listes vers un autre projet
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            {nbListes === 0
              ? "Les tâches libres de cet outil partent dans le projet choisi."
              : nbListes === 1
                ? "La liste de cet outil et ses tâches partent dans le projet choisi, avec les tâches libres."
                : `Les ${nbListes} listes de cet outil et leurs tâches partent dans le projet choisi, avec les tâches libres.`}
          </p>
          <ListeCherchable
            etiquette="Projet de destination"
            etiquetteVisible="text-sm font-bold text-encre"
            options={[{ valeur: "", libelle: "Choisir un projet" }, ...destinations.map((d) => ({ valeur: String(d.id), libelle: d.hq ? `${d.name} (agenda du hub)` : d.name }))]}
            valeur={choix}
            onChoisir={(v) => {
              setChoix(v);
              setManque(false);
            }}
            inputId={champ}
            invalid={manque}
            describedBy={manque ? `${id}-manque` : undefined}
          />
          {manque && (
            <p id={`${id}-manque`} className="m-0 text-sm font-bold text-alerte">
              Choisis le projet de destination.
            </p>
          )}
          {erreur && (
            <p role="alert" className="m-0 text-sm font-bold text-alerte">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button type="submit" aria-disabled={deplacer.isPending || undefined} className={`${bouton} bg-encre px-4 text-white aria-disabled:opacity-60`}>
              {deplacer.isPending ? "Déplacement…" : "Déplacer"}
            </button>
            <button type="button" onClick={fermer} className={discret}>
              Annuler
            </button>
          </div>
        </form>
      )}
    </div>
  );
}

// « Ajouter un groupe » (v1 #649) : un titre, un conteneur nommé dans la liste.
// Créé, le groupe prend le focus sur son titre une fois l'onglet rechargé.
// Optional controlled open (sansBouton) when the trigger lives in a ··· menu.
export function AjouterGroupe({
  listeId,
  listeTitre,
  hubId,
  projetId,
  annoncer,
  ouvert: ouvertProp,
  onOuvertChange,
  sansBouton = false,
  focusRetour,
}: {
  listeId: number;
  listeTitre: string;
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
  ouvert?: boolean;
  onOuvertChange?: (ouvert: boolean) => void;
  sansBouton?: boolean;
  focusRetour?: RefObject<HTMLElement | null>;
}) {
  const ajouter = useAjouterGroupe(projetId);
  const id = useId();
  const [ouvertInterne, setOuvertInterne] = useState(false);
  const controle = ouvertProp !== undefined;
  const ouvert = controle ? !!ouvertProp : ouvertInterne;
  const poserOuvert = (v: boolean) => {
    if (!controle) setOuvertInterne(v);
    onOuvertChange?.(v);
  };
  const [titre, setTitre] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const [cible, setCible] = useState<string | null>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const refermer = useRef(false);

  useEffect(() => {
    if (ouvert) champ.current?.focus();
    else if (refermer.current) {
      refermer.current = false;
      (declencheur.current ?? focusRetour?.current)?.focus();
    }
  }, [ouvert, focusRetour]);

  // Le groupe créé apparaît au rechargement de l'onglet : son titre prend le focus.
  useEffect(() => {
    if (cible === null) return;
    const el = document.getElementById(cible);
    if (!el) return;
    el.focus();
    setCible(null);
  });

  const fermer = () => {
    refermer.current = true;
    poserOuvert(false);
    setTitre("");
    setErreur(null);
  };

  const echouer = (texte: string) => {
    setErreur(texte);
    setNErreur((n) => n + 1);
    champ.current?.focus();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    const nom = titre.trim();
    if (!nom) return echouer("Donne un nom au groupe.");
    setErreur(null);
    ajouter.mutate(
      { listeId, title: nom, hubId },
      {
        onSuccess: (r) => {
          poserOuvert(false);
          setTitre("");
          annoncer(`Groupe « ${nom} » ajouté à la liste « ${listeTitre} ».`);
          setCible(`groupe-${r.recording.id}`);
        },
        onError: (err) => echouer(refusDe(err, "Le groupe n'a pas pu être ajouté. Réessaie.")),
      },
    );
  };

  if (!ouvert) {
    if (sansBouton) return null;
    return (
      <button ref={declencheur} type="button" onClick={() => poserOuvert(true)} className={discret}>
        Ajouter un groupe <span className="sr-only">à la liste {listeTitre}</span>
      </button>
    );
  }
  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          fermer();
        }
      }}
      aria-label={`Ajouter un groupe à la liste ${listeTitre}`}
      className="flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3"
    >
      <label htmlFor={`${id}-titre`} className="text-sm font-bold text-encre">
        Nom du groupe
      </label>
      <input
        ref={champ}
        id={`${id}-titre`}
        type="text"
        value={titre}
        autoComplete="off"
        maxLength={500}
        readOnly={ajouter.isPending}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? `${id}-erreur` : undefined}
        onChange={(e) => setTitre(e.target.value)}
        className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
      />
      {erreur && (
        <p key={nErreur} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-encre px-4 text-white aria-disabled:opacity-60`}>
          {ajouter.isPending ? "Ajout…" : "Ajouter le groupe"}
        </button>
        <button type="button" onClick={fermer} className={discret}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Renommer un groupe (v1 `todo_groups#update`) : le titre se corrige en place.
export function RenommerGroupe({
  groupeId,
  titreActuel,
  hubId,
  projetId,
  annoncer,
}: {
  groupeId: number;
  titreActuel: string;
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
}) {
  const renommer = useRenommerGroupe(projetId);
  const id = useId();
  const [ouvert, setOuvert] = useState(false);
  const [titre, setTitre] = useState(titreActuel);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);
  const declencheur = useRef<HTMLButtonElement>(null);
  const champ = useRef<HTMLInputElement>(null);
  const retour = useRef<"declencheur" | "titre" | null>(null);

  useEffect(() => {
    if (ouvert) {
      champ.current?.focus();
      champ.current?.select();
    } else if (retour.current) {
      const ou = retour.current;
      retour.current = null;
      (ou === "titre" ? document.getElementById(`groupe-${groupeId}`) : declencheur.current)?.focus();
    }
  }, [ouvert, groupeId]);

  const fermer = (ou: "declencheur" | "titre") => {
    retour.current = ou;
    setOuvert(false);
    setErreur(null);
  };

  const echouer = (texte: string) => {
    setErreur(texte);
    setNErreur((n) => n + 1);
    champ.current?.focus();
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (renommer.isPending) return;
    const nom = titre.trim();
    if (!nom) return echouer("Donne un nom au groupe.");
    if (nom === titreActuel) return fermer("declencheur");
    setErreur(null);
    renommer.mutate(
      { groupeId, title: nom, hubId },
      {
        onSuccess: () => {
          annoncer(`Groupe renommé : « ${nom} ».`);
          fermer("titre");
        },
        onError: (err) => echouer(refusDe(err, "Le groupe n'a pas pu être renommé. Réessaie.")),
      },
    );
  };

  if (!ouvert) {
    return (
      <button
        ref={declencheur}
        type="button"
        onClick={() => {
          setTitre(titreActuel);
          setOuvert(true);
        }}
        className={discret}
      >
        Renommer <span className="sr-only">le groupe {titreActuel}</span>
      </button>
    );
  }
  return (
    <form
      noValidate
      onSubmit={envoyer}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          fermer("declencheur");
        }
      }}
      aria-label={`Renommer le groupe ${titreActuel}`}
      className="flex w-full flex-col gap-2"
    >
      <label htmlFor={`${id}-titre`} className="text-sm font-bold text-encre">
        Nouveau nom du groupe
      </label>
      <input
        ref={champ}
        id={`${id}-titre`}
        type="text"
        value={titre}
        autoComplete="off"
        maxLength={500}
        readOnly={renommer.isPending}
        aria-invalid={erreur ? true : undefined}
        aria-describedby={erreur ? `${id}-erreur` : undefined}
        onChange={(e) => setTitre(e.target.value)}
        className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
      />
      {erreur && (
        <p key={nErreur} id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={renommer.isPending || undefined} className={`${bouton} bg-encre px-4 text-white aria-disabled:opacity-60`}>
          {renommer.isPending ? "Enregistrement…" : "Renommer"}
        </button>
        <button type="button" onClick={() => fermer("declencheur")} className={discret}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Archiver un groupe (v1 `_todo_group_menu` « Archiver », direct : un rangement réversible). Le groupe
// et ses tâches quittent l'onglet ; le focus passe au titre de la liste, qui reste.
export function ArchiverGroupe({
  groupeId,
  groupeTitre,
  listeId,
  hubId,
  projetId,
  annoncer,
}: {
  groupeId: number;
  groupeTitre: string;
  listeId: number;
  hubId: number;
  projetId: string;
  annoncer: (message: string) => void;
}) {
  const archiver = useArchiverGroupe(projetId);
  const id = useId();
  const apres = useFocusApres();
  const [erreur, setErreur] = useState<string | null>(null);
  const [nErreur, setNErreur] = useState(0);

  const envoyer = () => {
    if (archiver.isPending) return;
    setErreur(null);
    archiver.mutate(
      { groupeId, hubId },
      {
        onSuccess: () => {
          annoncer(`Groupe « ${groupeTitre} » archivé.`);
          apres(() => document.getElementById(`liste-${listeId}`));
        },
        onError: (err) => {
          setErreur(refusDe(err, "Le groupe n'a pas pu être archivé. Réessaie."));
          setNErreur((n) => n + 1);
        },
      },
    );
  };

  return (
    <>
      <button type="button" aria-disabled={archiver.isPending || undefined} aria-describedby={erreur ? `${id}-erreur` : undefined} onClick={envoyer} className={discret}>
        Archiver <span className="sr-only">le groupe {groupeTitre}</span>
      </button>
      {erreur && (
        <p key={nErreur} id={`${id}-erreur`} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          {erreur}
        </p>
      )}
    </>
  );
}

// Monter ou descendre d'un cran, l'équivalent clavier du glisser-déposer v1.
// Un bouton au bout de sa course reste là, désactivé pour les lecteurs d'écran
// (`aria-disabled`) : le focus ne s'envole pas quand on atteint le haut ou le bas.
export function BoutonsOrdre({
  idBase,
  genre,
  nom,
  index,
  total,
  occupe,
  onBouger,
}: {
  // Les boutons s'appellent `${idBase}-haut` et `${idBase}-bas` (le focus y revient).
  idBase: string;
  genre: "liste" | "groupe";
  nom: string;
  index: number;
  total: number;
  occupe: boolean;
  onBouger: (vers: "haut" | "bas") => void;
}) {
  if (total < 2) return null;
  const premier = index === 0;
  const dernier = index === total - 1;
  const classe = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-lg border border-encre/14 bg-white px-3 text-[15px] font-bold text-encre-douce hover:text-encre aria-disabled:opacity-40 ${focusable}`;
  const article = genre === "liste" ? "la liste" : "le groupe";
  return (
    <span role="group" aria-label={`Ordre ${genre === "liste" ? "de la liste" : "du groupe"} ${nom}`} className="inline-flex flex-wrap gap-1">
      <button
        id={`${idBase}-haut`}
        type="button"
        aria-disabled={premier || occupe || undefined}
        onClick={() => !premier && !occupe && onBouger("haut")}
        aria-label={`Monter ${article} ${nom}`}
        className={classe}
      >
        <span aria-hidden="true">↑</span>
        <span className="ml-1">Monter</span>
      </button>
      <button
        id={`${idBase}-bas`}
        type="button"
        aria-disabled={dernier || occupe || undefined}
        onClick={() => !dernier && !occupe && onBouger("bas")}
        aria-label={`Descendre ${article} ${nom}`}
        className={classe}
      >
        <span aria-hidden="true">↓</span>
        <span className="ml-1">Descendre</span>
      </button>
    </span>
  );
}
