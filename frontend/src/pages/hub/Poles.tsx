import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useCreerPole, useModifierPole, usePoserRegle, useReglagesPoles, useRetirerRegle, type Pole, type Regle } from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, lienDiscret, raison, useAdminDuHub, useRefus } from "./CadreReglages";

// Les Pôles des Réglages du hub, d'après l'écran v1 `/hub_settings/poles` : on
// renomme un pôle, on l'active ou le désactive, on en ajoute un en bas de la
// liste, et on pose les règles datées de sa contribution au pot commun. Une
// règle ne se corrige pas : on en pose une nouvelle à une nouvelle date ; on ne
// retire que celle qu'aucun bilan clôturé n'a servie. Admins du hub.

const jourLong = (iso: string) => {
  const [y, m, d] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};

export function Poles() {
  const admin = useAdminDuHub();
  const requete = useReglagesPoles(admin === true);
  const [annonce, setAnnonce] = useState("");

  return (
    <CadreReglages titre="Pôles" ecran="poles" admin={admin} requete={requete}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {annonce}
          </p>
          <section aria-labelledby="poles-liste" className="flex flex-col gap-3">
            <h2 id="poles-liste" tabIndex={-1} className="m-0 text-lg font-bold text-encre focus:outline-none">
              Pôles du hub <span className="font-normal text-texte-discret">({d.poles.length})</span>
            </h2>
            <p className="m-0 text-sm text-texte-discret">
              Un projet peut être rattaché à un pôle. La contribution au pot commun est la part du bénéfice net de chaque activité du pôle qui va au pot commun de
              Semisto ; le reste va au pot du pôle. Une règle vaut pour les activités dont la première séance tombe à partir de sa date. Pour changer de taux, pose une nouvelle règle à une nouvelle date.
            </p>
            <ul className="m-0 flex list-none flex-col gap-4 p-0">
              {d.poles.map((p) => (
                <CartePole key={p.id} pole={p} annoncer={setAnnonce} />
              ))}
            </ul>
          </section>
          <AjouterPole annoncer={setAnnonce} />
        </>
      )}
    </CadreReglages>
  );
}

function CartePole({ pole, annoncer }: { pole: Pole; annoncer: (t: string) => void }) {
  const modifier = useModifierPole();
  const [nom, setNom] = useState(pole.libelle);
  const idT = `pole-${pole.id}-titre`;
  const idNom = `pole-${pole.id}-nom`;
  const { poser: setErreur, marque, message } = useRefus(`${idNom}-erreur`);
  useEffect(() => setNom(pole.libelle), [pole.libelle]);

  const renommer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom du pôle : à remplir.", idNom);
      return;
    }
    if (n === pole.libelle) return;
    setErreur(null);
    annoncer("");
    modifier.mutate(
      { id: pole.id, label: n },
      { onSuccess: () => annoncer(`Pôle renommé en « ${n} ».`), onError: (x) => setErreur(`Pas renommé : ${raison(x, "réessaie.")}`) },
    );
  };

  const basculer = () => {
    if (modifier.isPending) return;
    setErreur(null);
    annoncer("");
    modifier.mutate(
      { id: pole.id, enabled: !pole.actif },
      {
        onSuccess: () => annoncer(pole.actif ? `Pôle « ${pole.libelle} » désactivé.` : `Pôle « ${pole.libelle} » activé.`),
        onError: () => setErreur("L'état du pôle n'a pas changé : réessaie."),
      },
    );
  };

  return (
    <li className={`${carte} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 flex-col">
          <h3 id={idT} className="m-0 break-words text-lg font-bold text-encre">
            {pole.libelle}
          </h3>
          {pole.cle && <span className="text-sm text-texte-discret">Clé : {pole.cle}</span>}
          <span className={`text-sm font-bold ${pole.actif ? "text-ton-succes" : "text-texte-discret"}`}>{pole.actif ? "Activé" : "Désactivé"}</span>
        </div>
        <button
          type="button"
          onClick={basculer}
          aria-disabled={modifier.isPending || undefined}
          aria-label={`${pole.actif ? "Désactiver" : "Activer"} le pôle ${pole.libelle}`}
          className={`${bouton} border border-encre/10 text-encre hover:bg-survol-liste`}
        >
          {pole.actif ? "Désactiver" : "Activer"}
        </button>
      </div>
      <form onSubmit={renommer} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={idNom} className={etiquette}>
            Nom
          </label>
          <input id={idNom} value={nom} onChange={(e) => setNom(e.target.value)} aria-required="true" {...marque(idNom)} className={champ} />
        </div>
        <button type="submit" aria-disabled={modifier.isPending || undefined} aria-label={`Renommer le pôle ${pole.libelle}`} className={`${bouton} border border-encre/10 text-prune hover:bg-survol-liste`}>
          Renommer
        </button>
        {message}
      </form>
      <Regles pole={pole} annoncer={annoncer} />
    </li>
  );
}

function Regles({ pole, annoncer }: { pole: Pole; annoncer: (t: string) => void }) {
  const poser = usePoserRegle();
  const [taux, setTaux] = useState("");
  const [date, setDate] = useState("");
  const id = `pole-${pole.id}-regle`;
  const { poser: setErreur, fautif, marque, message } = useRefus(`${id}-erreur`);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (poser.isPending) return;
    const t = taux.trim();
    if (!/^\d{1,3}$/.test(t) || Number(t) > 100) {
      setErreur("Part au pot commun : un nombre entier de 0 à 100.", `${id}-taux`);
      return;
    }
    if (!date) {
      setErreur("À partir du : à remplir.", `${id}-date`);
      return;
    }
    setErreur(null);
    annoncer("");
    poser.mutate(
      { poleId: pole.id, rate_percent: Number(t), effective_from: date },
      {
        onSuccess: () => {
          setTaux("");
          setDate("");
          annoncer(`Règle posée pour ${pole.libelle} : ${t} % au pot commun à partir du ${jourLong(date)}.`);
        },
        onError: (x) => setErreur(`Règle pas posée : ${raison(x, "réessaie.")}`),
      },
    );
  };

  return (
    <div className="flex flex-col gap-3 border-t border-encre/10 pt-4">
      <h4 id={`${id}-titre`} tabIndex={-1} className="m-0 text-sm font-bold text-encre-douce focus:outline-none">
        Contribution au pot commun
      </h4>
      {pole.regles.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Pas de règle : ce pôle ne verse rien au pot commun.</p>
      ) : (
        <ul aria-labelledby={`${id}-titre`} className="m-0 flex list-none flex-col gap-2 p-0">
          {pole.regles.map((r) => (
            <LigneRegle key={r.id} pole={pole} regle={r} annoncer={annoncer} />
          ))}
        </ul>
      )}
      <form onSubmit={envoyer} noValidate aria-label={`Nouvelle règle pour ${pole.libelle}`} className="flex flex-wrap items-end gap-3">
        <div className="flex w-40 flex-col gap-1">
          <label htmlFor={`${id}-taux`} className={etiquette}>
            Part au pot commun (%)
          </label>
          <input
            id={`${id}-taux`}
            inputMode="numeric"
            value={taux}
            onChange={(e) => {
              setTaux(e.target.value);
              if (fautif(`${id}-taux`)) setErreur(null);
            }}
            {...marque(`${id}-taux`)}
            className={champ}
          />
        </div>
        <div className="flex w-44 flex-col gap-1">
          <label htmlFor={`${id}-date`} className={etiquette}>
            À partir du
          </label>
          <input
            id={`${id}-date`}
            type="date"
            value={date}
            onChange={(e) => {
              setDate(e.target.value);
              if (fautif(`${id}-date`)) setErreur(null);
            }}
            {...marque(`${id}-date`)}
            className={champ}
          />
        </div>
        <button type="submit" aria-disabled={poser.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {poser.isPending ? "Envoi…" : "Poser la règle"}
        </button>
        {message}
      </form>
    </div>
  );
}

function LigneRegle({ pole, regle, annoncer }: { pole: Pole; regle: Regle; annoncer: (t: string) => void }) {
  const retirer = useRetirerRegle();
  const [confirmer, setConfirmer] = useState(false);
  const { poser: setErreur, message } = useRefus(`regle-${regle.id}-erreur`);
  const question = useRef<HTMLParagraphElement>(null);
  const declencheur = useRef<HTMLButtonElement>(null);
  const texte = `${regle.taux} % au pot commun, ${regle.taux_pole} % au pot ${pole.libelle}, à partir du ${jourLong(regle.a_partir_du)}`;
  useEffect(() => {
    if (confirmer) question.current?.focus();
  }, [confirmer]);

  const lancer = () => {
    if (retirer.isPending) return;
    setErreur(null);
    annoncer("");
    // Une promesse : la ligne disparaît avec la liste relue.
    retirer.mutateAsync({ poleId: pole.id, id: regle.id }).then(
      () => {
        annoncer(`Règle retirée pour ${pole.libelle}.`);
        document.getElementById(`pole-${pole.id}-regle-titre`)?.focus();
      },
      (x) => {
        setConfirmer(false);
        setErreur(
          x instanceof ApiError && (x.details as { error?: { code?: string } }).error?.code === "rule_in_use"
            ? "Cette règle a servi à clôturer un bilan : elle ne se retire plus. Pose une nouvelle règle à une nouvelle date."
            : `Règle pas retirée : ${raison(x, "réessaie.")}`,
        );
      },
    );
  };

  return (
    <li className="flex flex-col gap-2 rounded-xl bg-fond-vide px-3 py-2">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="min-w-0 flex-1 basis-56 text-sm text-encre">{texte}</span>
        {regle.retirable ? (
          !confirmer && (
            <button
              ref={declencheur}
              type="button"
              onClick={() => setConfirmer(true)}
              aria-label={`Retirer la règle : ${texte}`}
              className={`${bouton} px-3 text-encre-douce hover:bg-survol-liste`}
            >
              Retirer
            </button>
          )
        ) : (
          <span className="text-sm text-texte-discret">A servi à un bilan clôturé</span>
        )}
      </div>
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Retirer cette règle ? Les activités qu'elle gouvernait n'auront plus de contribution.
          </p>
          <button type="button" onClick={lancer} aria-disabled={retirer.isPending || undefined} className={`${bouton} bg-encre text-white`}>
            {retirer.isPending ? "Retrait…" : "Retirer la règle"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirmer(false);
              requestAnimationFrame(() => declencheur.current?.focus());
            }}
            className={lienDiscret}
          >
            Annuler
          </button>
        </div>
      )}
      {message}
    </li>
  );
}

function AjouterPole({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerPole();
  const [nom, setNom] = useState("");
  const { poser: setErreur, fautif, marque, message } = useRefus("pole-ajouter-erreur");

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom du pôle : à remplir.", "pole-ajouter-nom");
      return;
    }
    setErreur(null);
    annoncer("");
    creer.mutate(n, {
      onSuccess: () => {
        setNom("");
        annoncer(`Pôle « ${n} » ajouté en bas de la liste.`);
      },
      onError: (x) => setErreur(`Pas ajouté : ${raison(x, "réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby="pole-ajouter" className={`${carte} p-4 sm:p-5`}>
      <h2 id="pole-ajouter" className="m-0 mb-3 text-lg font-bold text-encre">
        Nouveau pôle
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="pole-ajouter" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="pole-ajouter-nom" className={etiquette}>
            Nom du pôle
          </label>
          <input
            id="pole-ajouter-nom"
            value={nom}
            aria-required="true"
            {...marque("pole-ajouter-nom")}
            onChange={(e) => {
              setNom(e.target.value);
              if (fautif("pole-ajouter-nom")) setErreur(null);
            }}
            className={champ}
          />
        </div>
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "Ajout…" : "Ajouter le pôle"}
        </button>
        {message}
      </form>
    </section>
  );
}
