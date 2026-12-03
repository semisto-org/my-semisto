import { useEffect, useRef, useState, type FormEvent } from "react";
import { useCreerPole, useModifierPole, usePoserRegle, useReglagesPoles, useRetirerRegle, type Pole, type Regle } from "../../api/hubReglages";
import { bouton, CadreReglages, carte, champ, etiquette, lienDiscret, raison, useAdminDuHub } from "./CadreReglages";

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
          <p role="status" className="m-0 font-bold text-loam-800 empty:sr-only">
            {annonce}
          </p>
          <section aria-labelledby="poles-liste" className="flex flex-col gap-3">
            <h2 id="poles-liste" tabIndex={-1} className="m-0 text-lg font-bold text-loam-900 focus:outline-none">
              Pôles du hub <span className="font-normal text-loam-600">({d.poles.length})</span>
            </h2>
            <p className="m-0 text-sm text-loam-600">
              Un projet peut être rattaché à un pôle. La contribution au pot commun est la part du bénéfice net de chaque activité du pôle qui va au pot commun de
              Semisto ; le reste va au pot du pôle. Une règle vaut pour les activités dont la première séance tombe à partir de sa date.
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

function Alerte({ texte }: { texte: string | null }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (texte) ref.current?.focus();
  }, [texte]);
  if (!texte) return null;
  return (
    <p ref={ref} role="alert" tabIndex={-1} className="m-0 basis-full font-bold text-brand-800 focus:outline-none">
      {texte}
    </p>
  );
}

function CartePole({ pole, annoncer }: { pole: Pole; annoncer: (t: string) => void }) {
  const modifier = useModifierPole();
  const [nom, setNom] = useState(pole.libelle);
  const [erreur, setErreur] = useState<string | null>(null);
  const idT = `pole-${pole.id}-titre`;
  useEffect(() => setNom(pole.libelle), [pole.libelle]);

  const renommer = (e: FormEvent) => {
    e.preventDefault();
    if (modifier.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur("Nom du pôle : à remplir.");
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
          <h3 id={idT} className="m-0 break-words text-lg font-bold text-loam-900">
            {pole.libelle}
          </h3>
          <span className={`text-sm font-bold ${pole.actif ? "text-feuille-700" : "text-loam-600"}`}>{pole.actif ? "Activé" : "Désactivé"}</span>
        </div>
        <button
          type="button"
          onClick={basculer}
          aria-disabled={modifier.isPending || undefined}
          aria-label={`${pole.actif ? "Désactiver" : "Activer"} le pôle ${pole.libelle}`}
          className={`${bouton} border border-loam-200 text-loam-800 hover:bg-loam-900/5`}
        >
          {pole.actif ? "Désactiver" : "Activer"}
        </button>
      </div>
      <form onSubmit={renommer} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={`pole-${pole.id}-nom`} className={etiquette}>
            Nom
          </label>
          <input id={`pole-${pole.id}-nom`} value={nom} onChange={(e) => setNom(e.target.value)} aria-required="true" className={champ} />
        </div>
        <button type="submit" aria-disabled={modifier.isPending || undefined} aria-label={`Renommer le pôle ${pole.libelle}`} className={`${bouton} border border-loam-200 text-brand-700 hover:bg-loam-900/5`}>
          Renommer
        </button>
        <Alerte texte={erreur} />
      </form>
      <Regles pole={pole} annoncer={annoncer} />
    </li>
  );
}

function Regles({ pole, annoncer }: { pole: Pole; annoncer: (t: string) => void }) {
  const poser = usePoserRegle();
  const [taux, setTaux] = useState("");
  const [date, setDate] = useState("");
  const [erreur, setErreur] = useState<{ champ: "taux" | "date" | null; message: string } | null>(null);
  const champTaux = useRef<HTMLInputElement>(null);
  const champDate = useRef<HTMLInputElement>(null);
  const id = `pole-${pole.id}-regle`;

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (poser.isPending) return;
    const t = taux.trim();
    if (!/^\d{1,3}$/.test(t) || Number(t) > 100) {
      setErreur({ champ: "taux", message: "Part au pot commun : un nombre entier de 0 à 100." });
      champTaux.current?.focus();
      return;
    }
    if (!date) {
      setErreur({ champ: "date", message: "À partir du : à remplir." });
      champDate.current?.focus();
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
        onError: (x) => setErreur({ champ: null, message: `Règle pas posée : ${raison(x, "réessaie.")}` }),
      },
    );
  };

  return (
    <div className="flex flex-col gap-3 border-t border-loam-900/10 pt-4">
      <h4 id={`${id}-titre`} className="m-0 text-sm font-bold text-loam-700">
        Contribution au pot commun
      </h4>
      {pole.regles.length === 0 ? (
        <p className="m-0 text-sm text-loam-600">Pas de règle : ce pôle ne verse rien au pot commun.</p>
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
            ref={champTaux}
            id={`${id}-taux`}
            inputMode="numeric"
            value={taux}
            onChange={(e) => {
              setTaux(e.target.value);
              if (erreur?.champ === "taux") setErreur(null);
            }}
            aria-invalid={erreur?.champ === "taux" || undefined}
            aria-describedby={erreur?.champ === "taux" ? `${id}-erreur` : undefined}
            className={champ}
          />
        </div>
        <div className="flex w-44 flex-col gap-1">
          <label htmlFor={`${id}-date`} className={etiquette}>
            À partir du
          </label>
          <input
            ref={champDate}
            id={`${id}-date`}
            type="date"
            value={date}
            onChange={(e) => {
              setDate(e.target.value);
              if (erreur?.champ === "date") setErreur(null);
            }}
            aria-invalid={erreur?.champ === "date" || undefined}
            aria-describedby={erreur?.champ === "date" ? `${id}-erreur` : undefined}
            className={champ}
          />
        </div>
        <button type="submit" aria-disabled={poser.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {poser.isPending ? "Envoi…" : "Poser la règle"}
        </button>
        {erreur?.champ && (
          <p id={`${id}-erreur`} className="m-0 basis-full text-sm font-bold text-brand-700">
            {erreur.message}
          </p>
        )}
        <Alerte texte={erreur && !erreur.champ ? erreur.message : null} />
      </form>
    </div>
  );
}

function LigneRegle({ pole, regle, annoncer }: { pole: Pole; regle: Regle; annoncer: (t: string) => void }) {
  const retirer = useRetirerRegle();
  const [confirmer, setConfirmer] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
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
      () => {
        setConfirmer(false);
        setErreur("Cette règle a servi à clôturer un bilan : elle ne se retire plus. Pose une nouvelle règle à une nouvelle date.");
      },
    );
  };

  return (
    <li className="flex flex-col gap-2 rounded-xl bg-loam-50 px-3 py-2">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="min-w-0 flex-1 basis-56 text-sm text-loam-900">{texte}</span>
        {regle.retirable ? (
          !confirmer && (
            <button
              ref={declencheur}
              type="button"
              onClick={() => setConfirmer(true)}
              aria-label={`Retirer la règle : ${texte}`}
              className={`${bouton} px-3 text-loam-700 hover:bg-loam-900/5`}
            >
              Retirer
            </button>
          )
        ) : (
          <span className="text-sm text-loam-600">A servi à un bilan clôturé</span>
        )}
      </div>
      {confirmer && (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-loam-900 focus:outline-none">
            Retirer cette règle ? Les activités qu'elle gouvernait n'auront plus de contribution.
          </p>
          <button type="button" onClick={lancer} aria-disabled={retirer.isPending || undefined} className={`${bouton} bg-brand-600 text-white`}>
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
      <Alerte texte={erreur} />
    </li>
  );
}

function AjouterPole({ annoncer }: { annoncer: (t: string) => void }) {
  const creer = useCreerPole();
  const [nom, setNom] = useState("");
  const [erreur, setErreur] = useState<{ champ: boolean; message: string } | null>(null);
  const saisie = useRef<HTMLInputElement>(null);

  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (creer.isPending) return;
    const n = nom.trim();
    if (!n) {
      setErreur({ champ: true, message: "Nom du pôle : à remplir." });
      saisie.current?.focus();
      return;
    }
    setErreur(null);
    annoncer("");
    creer.mutate(n, {
      onSuccess: () => {
        setNom("");
        annoncer(`Pôle « ${n} » ajouté en bas de la liste.`);
      },
      onError: (x) => setErreur({ champ: false, message: `Pas ajouté : ${raison(x, "réessaie.")}` }),
    });
  };

  return (
    <section aria-labelledby="pole-ajouter" className={`${carte} p-4 sm:p-5`}>
      <h2 id="pole-ajouter" className="m-0 mb-3 text-lg font-bold text-loam-900">
        Nouveau pôle
      </h2>
      <form onSubmit={envoyer} noValidate aria-labelledby="pole-ajouter" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="pole-ajouter-nom" className={etiquette}>
            Nom du pôle
          </label>
          <input
            ref={saisie}
            id="pole-ajouter-nom"
            value={nom}
            aria-required="true"
            aria-invalid={erreur?.champ || undefined}
            aria-describedby={erreur?.champ ? "pole-ajouter-erreur" : undefined}
            onChange={(e) => {
              setNom(e.target.value);
              if (erreur?.champ) setErreur(null);
            }}
            className={champ}
          />
          {erreur?.champ && (
            <p id="pole-ajouter-erreur" className="m-0 text-sm font-bold text-brand-700">
              {erreur.message}
            </p>
          )}
        </div>
        <button type="submit" aria-disabled={creer.isPending || undefined} className={`${bouton} bg-brand-600 text-white aria-disabled:opacity-60`}>
          {creer.isPending ? "Ajout…" : "Ajouter le pôle"}
        </button>
        <Alerte texte={erreur && !erreur.champ ? erreur.message : null} />
      </form>
    </section>
  );
}
