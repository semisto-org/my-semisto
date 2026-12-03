import { useCallback, useEffect, useMemo, useRef, useState, type FormEvent, type RefObject } from "react";
import { ApiError } from "../../api/client";
import {
  useAjouterMembres,
  useCreerGroupe,
  useReglagesGroupes,
  useRenommerGroupe,
  useRetirerMembre,
  useSupprimerGroupe,
  type Groupe,
  type PersonneCourte,
} from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, focus, lienDiscret, useAdminDuHub } from "./CadreReglages";

// Les Groupes des Réglages du hub, d'après l'écran v1 `/hub_settings/groups` :
// un groupe rassemble des personnes du hub pour les mentionner (@poignée) et
// les inviter ensemble. On crée, renomme et supprime un groupe, on y ajoute
// plusieurs personnes d'un coup et on en retire une. Les refus du modèle (un
// projet lié se retrouverait sans personne) sont dits tels quels. Admins du hub.

const sansAccents = (t: string) =>
  t
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase();

// Le message que le modèle donne à un refus (422 avec `messages`), sinon le repli.
function raison(x: unknown, repli: string) {
  if (x instanceof ApiError) {
    const m = (x.details as { error?: { messages?: string[] } }).error?.messages;
    if (m && m.length > 0) return m.join(" ");
  }
  return repli;
}

export function Groupes() {
  const admin = useAdminDuHub();
  const requete = useReglagesGroupes(admin === true);
  const [annonce, setAnnonce] = useState("");
  const [recherche, setRecherche] = useState("");
  // Après une suppression, une fois la liste relue sans le groupe, le focus va
  // au groupe suivant (ou au titre de la liste).
  const [supprime, setSupprime] = useState<{ id: number; index: number; n: number } | null>(null);
  const focusPose = useRef(0);
  // Après une création, le focus va au nouveau groupe quand il apparaît.
  const [cree, setCree] = useState<number | null>(null);
  const d = requete.data;

  const visibles = useMemo(() => {
    if (!d) return [];
    const q = sansAccents(recherche.trim());
    return q ? d.groupes.filter((g) => sansAccents(`${g.nom} ${g.handle}`).includes(q)) : d.groupes;
  }, [d, recherche]);

  useEffect(() => {
    if (!supprime || !d || focusPose.current === supprime.n) return;
    if (d.groupes.some((g) => g.id === supprime.id)) return;
    focusPose.current = supprime.n;
    const suivant = visibles[Math.min(supprime.index, visibles.length - 1)];
    ((suivant && document.getElementById(`groupe-${suivant.id}-titre`)) ?? document.getElementById("groupes-liste"))?.focus();
  }, [d, supprime, visibles]);

  useEffect(() => {
    if (cree === null || !d?.groupes.some((g) => g.id === cree)) return;
    document.getElementById(`groupe-${cree}-titre`)?.focus();
    setCree(null);
  }, [d, cree]);

  return (
    <CadreReglages titre="Groupes" ecran="groupes" admin={admin} requete={requete}>
      {(donnees) => (
        <>
          <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
            {annonce}
          </p>
          <Creer
            creee={(id, nom) => {
              setRecherche("");
              setAnnonce(`Groupe « ${nom} » créé.`);
              setCree(id);
            }}
            annoncer={setAnnonce}
          />
          <section aria-labelledby="groupes-liste" className="flex flex-col gap-3">
            <div className="flex flex-wrap items-end justify-between gap-3">
              <h2 id="groupes-liste" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
                Groupes du hub <span className="font-normal text-loam-600">({donnees.groupes.length})</span>
              </h2>
              {donnees.groupes.length > 0 && (
                <div className="flex w-full min-w-0 flex-col gap-1 sm:w-72">
                  <label htmlFor="groupes-recherche" className={etiquette}>
                    Chercher un groupe
                  </label>
                  <input id="groupes-recherche" type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)} className={champ} />
                </div>
              )}
            </div>
            {donnees.groupes.length === 0 ? (
              <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">
                Aucun groupe pour l'instant. Un groupe rassemble des personnes du hub pour les mentionner et les inviter ensemble.
              </p>
            ) : visibles.length === 0 ? (
              <p className="m-0 rounded-xl border border-dashed border-loam-900/20 px-4 py-6 text-center text-loam-700">Aucun groupe ne correspond à « {recherche.trim()} ».</p>
            ) : (
              <ul className="m-0 flex list-none flex-col gap-4 p-0">
                {visibles.map((g, index) => (
                  <CarteGroupe
                    key={g.id}
                    g={g}
                    personnes={donnees.personnes}
                    annoncer={setAnnonce}
                    supprime={(texte) => {
                      setAnnonce(texte);
                      setSupprime((s) => ({ id: g.id, index, n: (s?.n ?? 0) + 1 }));
                    }}
                  />
                ))}
              </ul>
            )}
          </section>
        </>
      )}
    </CadreReglages>
  );
}

// Un refus porte son numéro : le même message répété se rejoue (clé n) et
// reprend le focus, dans un effet qui suit le rendu de l'alerte.
type Refus = { texte: string; n: number } | null;
function useRefus(): [Refus, (texte: string | null) => void, RefObject<HTMLParagraphElement | null>] {
  const [refus, poser] = useState<Refus>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const tour = refus?.n;
  useEffect(() => {
    if (tour !== undefined) alerte.current?.focus();
  }, [tour]);
  const setRefus = useCallback((texte: string | null) => poser((av) => (texte ? { texte, n: (av?.n ?? 0) + 1 } : null)), []);
  return [refus, setRefus, alerte];
}

function Creer({ creee, annoncer }: { creee: (id: number, nom: string) => void; annoncer: (t: string) => void }) {
  const creer = useCreerGroupe();
  const [nom, setNom] = useState("");
  // Chaque refus porte son numéro : le même refus répété se rejoue, et le
  // focus ne part qu'après le rendu qui pose aria-invalid et aria-describedby.
  const [erreur, poserErreur] = useState<{ champ: boolean; message: string; n: number } | null>(null);
  const setErreur = (e: { champ: boolean; message: string } | null) => poserErreur((av) => (e ? { ...e, n: (av?.n ?? 0) + 1 } : null));
  const saisie = useRef<HTMLInputElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const tour = erreur?.n;
  useEffect(() => {
    if (tour === undefined) return;
    (erreur?.champ ? saisie.current : alerte.current)?.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [tour]);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur({ champ: true, message: "Nom du groupe : à remplir." });
      return;
    }
    setErreur(null);
    annoncer("");
    creer.mutate(n, {
      onSuccess: (r) => {
        setNom("");
        creee(r.group.id, n);
      },
      onError: (x) => setErreur({ champ: false, message: `Pas créé : ${raison(x, "le groupe n'a pas pu être créé. Réessaie.")}` }),
    });
  };

  return (
    <section aria-labelledby="groupe-creer" className={`${carte} p-4 sm:p-5`}>
      <h2 id="groupe-creer" className="m-0 mb-3 text-lg font-bold text-loam-900">
        Nouveau groupe
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="groupe-creer" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="groupe-creer-nom" className={etiquette}>
            Nom du groupe
          </label>
          <input
            ref={saisie}
            id="groupe-creer-nom"
            value={nom}
            aria-required="true"
            aria-invalid={erreur?.champ || undefined}
            aria-describedby={erreur?.champ ? "groupe-creer-erreur" : undefined}
            onChange={(e) => {
              setNom(e.target.value);
              if (erreur?.champ) setErreur(null);
            }}
            placeholder="Équipe design"
            className={champ}
          />
          {erreur?.champ && (
            <p key={erreur.n} id="groupe-creer-erreur" role="alert" className="m-0 text-sm font-bold text-brand-700">
              {erreur.message}
            </p>
          )}
        </div>
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "Création…" : "Créer le groupe"}
        </button>
        {erreur && !erreur.champ && (
          <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 basis-full font-bold text-brand-800 focus:outline-none">
            {erreur.message}
          </p>
        )}
      </form>
    </section>
  );
}

function CarteGroupe({
  g,
  personnes,
  annoncer,
  supprime,
}: {
  g: Groupe;
  personnes: PersonneCourte[];
  annoncer: (t: string) => void;
  supprime: (t: string) => void;
}) {
  const renommer = useRenommerGroupe();
  const supprimer = useSupprimerGroupe();
  const [nom, setNom] = useState(g.nom);
  const [modeRenommer, setModeRenommer] = useState(false);
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur, alerte] = useRefus();
  const titre = useRef<HTMLHeadingElement>(null);
  const boutonRenommer = useRef<HTMLButtonElement>(null);
  const boutonSupprimer = useRef<HTMLButtonElement>(null);
  const saisie = useRef<HTMLInputElement>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const idT = `groupe-${g.id}-titre`;

  useEffect(() => {
    if (modeRenommer) saisie.current?.focus();
  }, [modeRenommer]);
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  const envoyerNom = (e: FormEvent) => {
    e.preventDefault();
    if (renommer.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom du groupe : à remplir.");
      return;
    }
    setErreur(null);
    annoncer("");
    renommer.mutate(
      { id: g.id, name: n },
      {
        onSuccess: () => {
          setModeRenommer(false);
          annoncer(`Groupe renommé en « ${n} ».`);
          requestAnimationFrame(() => boutonRenommer.current?.focus());
        },
        onError: (x) => setErreur(`Pas renommé : ${raison(x, "le nom n'a pas pu être enregistré. Réessaie.")}`),
      },
    );
  };

  const lancerSuppression = () => {
    if (supprimer.isPending) return;
    setErreur(null);
    // Une promesse et non les rappels de `mutate` : la carte disparaît avec la
    // liste relue, et les rappels d'un composant démonté ne sont jamais appelés.
    supprimer.mutateAsync(g.id).then(
      () => supprime(`Groupe « ${g.nom} » supprimé.`),
      (x: unknown) => {
        setConfirmer(false);
        setErreur(`Pas supprimé. ${raison(x, "Le groupe n'a pas pu être supprimé. Réessaie.")}`);
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <h3 ref={titre} id={idT} tabIndex={-1} className="m-0 break-words text-lg font-bold text-loam-900 focus:outline-none">
            {g.nom}
          </h3>
          <span className="break-all text-sm text-loam-600">
            Mention : <code>@{g.handle}</code>
          </span>
          {g.projets.length > 0 && <span className="text-sm text-loam-600">Projets liés : {g.projets.map((p) => p.nom).join(", ")}</span>}
        </div>
        {!modeRenommer && !confirmer && (
          <div className="flex flex-wrap gap-1">
            <button
              ref={boutonRenommer}
              type="button"
              onClick={() => {
                setNom(g.nom);
                setErreur(null);
                setModeRenommer(true);
              }}
              aria-label={`Renommer ${g.nom}`}
              className={`${bouton} px-3 text-loam-700 hover:bg-loam-900/5`}
            >
              Renommer
            </button>
            <button
              ref={boutonSupprimer}
              type="button"
              onClick={() => {
                setErreur(null);
                setConfirmer(true);
              }}
              aria-label={`Supprimer ${g.nom}`}
              className={`${bouton} px-3 text-loam-700 hover:bg-loam-900/5`}
            >
              Supprimer
            </button>
          </div>
        )}
      </div>

      {modeRenommer && (
        <form onSubmit={envoyerNom} noValidate className="flex flex-wrap items-end gap-3">
          <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
            <label htmlFor={`groupe-${g.id}-nom`} className={etiquette}>
              Nouveau nom
            </label>
            <input
              ref={saisie}
              id={`groupe-${g.id}-nom`}
              value={nom}
              aria-required="true"
              onChange={(e) => setNom(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Escape") {
                  setModeRenommer(false);
                  requestAnimationFrame(() => boutonRenommer.current?.focus());
                }
              }}
              className={champ}
            />
          </div>
          <button type="submit" aria-disabled={renommer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
            {renommer.isPending ? "Enregistrement…" : "Renommer"}
          </button>
          <button
            type="button"
            onClick={() => {
              setModeRenommer(false);
              setErreur(null);
              requestAnimationFrame(() => boutonRenommer.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </form>
      )}

      {confirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-loam-900/15 bg-loam-50 px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-loam-900 focus:outline-none">
            Supprimer le groupe « {g.nom} » ? Ses membres restent dans le hub ; la mention @{g.handle} ne les touchera plus.
          </p>
          <button type="button" onClick={lancerSuppression} aria-disabled={supprimer.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
            {supprimer.isPending ? "Suppression…" : "Supprimer le groupe"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              requestAnimationFrame(() => boutonSupprimer.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}

      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-brand-800 focus:outline-none">
          {erreur.texte}
        </p>
      )}

      <Membres g={g} annoncer={annoncer} retourFocus={() => titre.current} />
      <AjouterMembres g={g} personnes={personnes} annoncer={annoncer} />
    </li>
  );
}

function Membres({ g, annoncer, retourFocus }: { g: Groupe; annoncer: (t: string) => void; retourFocus: () => HTMLElement | null }) {
  const retirer = useRetirerMembre();
  const [aConfirmer, setAConfirmer] = useState<PersonneCourte | null>(null);
  const [erreur, setErreur, alerte] = useRefus();
  const [retire, setRetire] = useState<{ userId: number; index: number } | null>(null);
  const question = useRef<HTMLParagraphElement>(null);
  const idListe = `groupe-${g.id}-membres`;

  useEffect(() => {
    if (aConfirmer) question.current?.focus();
  }, [aConfirmer]);
  // Une fois la personne partie de la liste relue : le bouton de la voisine, sinon le titre du groupe.
  useEffect(() => {
    if (!retire || g.membres.some((m) => m.user_id === retire.userId)) return;
    const voisine = g.membres[Math.min(retire.index, g.membres.length - 1)];
    ((voisine && document.getElementById(`retirer-${g.id}-${voisine.user_id}`)) ?? retourFocus())?.focus();
    setRetire(null);
  }, [g, retire, retourFocus]);

  const lancer = () => {
    if (!aConfirmer || retirer.isPending) return;
    const m = aConfirmer;
    const index = g.membres.findIndex((x) => x.user_id === m.user_id);
    setErreur(null);
    annoncer("");
    retirer.mutate(
      { id: g.id, userId: m.user_id },
      {
        onSuccess: () => {
          setAConfirmer(null);
          annoncer(`${m.nom} a été retiré·e du groupe « ${g.nom} ».`);
          setRetire({ userId: m.user_id, index });
        },
        onError: (x) => {
          setAConfirmer(null);
          setErreur(`Pas retiré·e. ${raison(x, "La personne n'a pas pu être retirée du groupe. Réessaie.")}`);
        },
      },
    );
  };

  return (
    <div className="flex flex-col gap-2">
      <h4 id={idListe} className="m-0 text-sm font-bold text-loam-700">
        Membres ({g.membres.length})
      </h4>
      {g.membres.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Personne dans ce groupe pour l'instant.</p>
      ) : (
        <ul aria-labelledby={idListe} className="m-0 flex list-none flex-wrap gap-2 p-0">
          {g.membres.map((m) => (
            <li key={m.user_id} className="inline-flex min-w-0 max-w-full items-center gap-1 rounded-full bg-loam-100 pl-3">
              <span className="min-w-0 truncate text-sm text-loam-900">{m.nom}</span>
              <button
                id={`retirer-${g.id}-${m.user_id}`}
                type="button"
                onClick={() => {
                  setErreur(null);
                  setAConfirmer(m);
                }}
                className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-full text-loam-600 hover:bg-loam-900/10 ${focus}`}
              >
                <span aria-hidden="true">✕</span>
                <span className="sr-only">Retirer {m.nom} du groupe</span>
              </button>
            </li>
          ))}
        </ul>
      )}
      {aConfirmer && (
        <div className="flex flex-wrap items-center gap-3 rounded-2xl border border-loam-900/15 bg-loam-50 px-4 py-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full font-bold text-loam-900 focus:outline-none">
            Retirer {aConfirmer.nom} du groupe « {g.nom} » ? Cette personne perdra ce que le groupe lui donne.
          </p>
          <button type="button" onClick={lancer} aria-disabled={retirer.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
            {retirer.isPending ? "Retrait…" : "Retirer du groupe"}
          </button>
          <button
            type="button"
            onClick={() => {
              const id = aConfirmer.user_id;
              setAConfirmer(null);
              requestAnimationFrame(() => document.getElementById(`retirer-${g.id}-${id}`)?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-brand-800 focus:outline-none">
          {erreur.texte}
        </p>
      )}
    </div>
  );
}

function AjouterMembres({ g, personnes, annoncer }: { g: Groupe; personnes: PersonneCourte[]; annoncer: (t: string) => void }) {
  const ajouter = useAjouterMembres();
  const [ouvert, setOuvert] = useState(false);
  const [recherche, setRecherche] = useState("");
  const [choisis, setChoisis] = useState<number[]>([]);
  const [erreur, setErreur, alerte] = useRefus();
  const declencheur = useRef<HTMLButtonElement>(null);
  const champRecherche = useRef<HTMLInputElement>(null);
  const idT = `groupe-${g.id}-ajouter`;

  useEffect(() => {
    if (ouvert) champRecherche.current?.focus();
  }, [ouvert]);

  const candidats = personnes.filter((p) => !g.membres.some((m) => m.user_id === p.user_id));
  const q = sansAccents(recherche.trim());
  const visibles = q ? candidats.filter((p) => sansAccents(`${p.nom} ${p.email}`).includes(q)) : candidats;

  const fermer = () => {
    setOuvert(false);
    setChoisis([]);
    setRecherche("");
    setErreur(null);
    // Le bouton n'existe plus quand tout le hub est dans le groupe : le titre du groupe.
    requestAnimationFrame(() => (declencheur.current ?? document.getElementById(`groupe-${g.id}-titre`))?.focus());
  };

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (choisis.length === 0) {
      setErreur("Coche au moins une personne.");
      return;
    }
    setErreur(null);
    annoncer("");
    ajouter.mutate(
      { id: g.id, user_ids: choisis },
      {
        onSuccess: (r) => {
          annoncer(`${r.added.length === 1 ? "1 personne ajoutée" : `${r.added.length} personnes ajoutées`} au groupe « ${g.nom} ».`);
          fermer();
        },
        onError: () => setErreur("Personne n'a été ajouté·e : réessaie."),
      },
    );
  };

  if (candidats.length === 0) return <p className="m-0 text-sm text-loam-600">Toutes les personnes du hub sont dans ce groupe.</p>;

  if (!ouvert) {
    return (
      <div>
        <button
          ref={declencheur}
          type="button"
          onClick={() => setOuvert(true)}
          aria-label={`Ajouter des personnes au groupe ${g.nom}`}
          className={`${bouton} border border-loam-200 text-brand-700 hover:bg-loam-900/5`}
        >
          + Ajouter des personnes
        </button>
      </div>
    );
  }

  return (
    <form
      onSubmit={envoyer}
      noValidate
      aria-labelledby={idT}
      className="flex flex-col gap-3 rounded-2xl border border-loam-200 p-3"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.stopPropagation();
          fermer();
        }
      }}
    >
      <h4 id={idT} className="m-0 text-sm font-bold text-loam-800">
        Ajouter au groupe « {g.nom} »
      </h4>
      <div className="flex flex-col gap-1 sm:w-80">
        <label htmlFor={`${idT}-recherche`} className={etiquette}>
          Chercher une personne
        </label>
        <input ref={champRecherche} id={`${idT}-recherche`} type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)} className={champ} />
      </div>
      <fieldset className="m-0 min-w-0 border-0 p-0">
        <legend className="sr-only">Personnes du hub hors du groupe</legend>
        <ul className="m-0 flex max-h-64 list-none flex-col gap-0.5 overflow-y-auto rounded-xl border border-loam-200 p-1">
          {visibles.map((p) => (
            <li key={p.user_id}>
              <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg px-3 hover:bg-loam-900/5 focus-within:outline-2 focus-within:outline-brand-600">
                <input
                  type="checkbox"
                  checked={choisis.includes(p.user_id)}
                  onChange={(e) => {
                    setChoisis((c) => (e.target.checked ? [...c, p.user_id] : c.filter((x) => x !== p.user_id)));
                    setErreur(null);
                  }}
                  className="h-4 w-4 flex-none focus:outline-none"
                />
                <span className="flex min-w-0 flex-col">
                  <span className="break-words text-loam-900">{p.nom}</span>
                  <span className="break-all text-xs text-loam-600">{p.email}</span>
                </span>
              </label>
            </li>
          ))}
          {visibles.length === 0 && <li className="px-3 py-2 text-loam-600">Personne ne correspond.</li>}
        </ul>
      </fieldset>
      <div className="flex flex-wrap items-center gap-3">
        <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {ajouter.isPending ? "Ajout…" : choisis.length > 1 ? `Ajouter ${choisis.length} personnes` : "Ajouter au groupe"}
        </button>
        <button type="button" onClick={fermer} className={lienDiscret}>
          Annuler
        </button>
      </div>
      {erreur && (
        <p key={erreur.n} ref={alerte} role="alert" tabIndex={-1} className="m-0 font-bold text-brand-800 focus:outline-none">
          {erreur.texte}
        </p>
      )}
    </form>
  );
}
