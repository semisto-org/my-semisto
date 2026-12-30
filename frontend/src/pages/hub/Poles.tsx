import { useEffect, useRef, useState, type FormEvent } from "react";
import { ApiError } from "../../api/client";
import { useCreatePole, useEditPole, useSetRule, usePoleSettings, useRemoveRule, type Pole, type Rule } from "../../api/hubSettingsScreens";
import { buttonClass, SettingsFrame, cardClass, field as fieldClass, label as labelClass, subtleLink as subtleLinkClass, reason, useHubAdmin, useRefusal } from "./SettingsLayout";

// Les Pôles des Réglages du hub, d'après l'écran v1 `/hub_settings/poles` : on
// renomme un pôle, on l'active ou le désactive, on en ajoute un en bas de la
// liste, et on pose les règles datées de sa contribution au pot commun. Une
// règle ne se corrige pas : on en pose une nouvelle à une nouvelle date ; on ne
// retire que celle qu'aucun bilan clôturé n'a servie. Admins du hub.

const longDay = (iso: string) => {
  const [y, m, d] = iso.split("-").map(Number);
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1));
};

export function Poles() {
  const admin = useHubAdmin();
  const query = usePoleSettings(admin === true);
  const [announcement, setAnnouncement] = useState("");

  return (
    <SettingsFrame titre="Pôles" screen="poles" admin={admin} query={query}>
      {(d) => (
        <>
          <p role="status" className="m-0 font-bold text-encre empty:sr-only">
            {announcement}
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
                <PoleCard key={p.id} pole={p} announce={setAnnouncement} />
              ))}
            </ul>
          </section>
          <AddPole announce={setAnnouncement} />
        </>
      )}
    </SettingsFrame>
  );
}

function PoleCard({ pole, announce }: { pole: Pole; announce: (t: string) => void }) {
  const edit = useEditPole();
  const [name, setName] = useState(pole.libelle);
  const idT = `pole-${pole.id}-titre`;
  const nameId = `pole-${pole.id}-nom`;
  const { set: setError, mark, message } = useRefusal(`${nameId}-erreur`);
  useEffect(() => setName(pole.libelle), [pole.libelle]);

  const rename = (e: FormEvent) => {
    e.preventDefault();
    if (edit.isPending) return;
    const n = name.trim();
    if (!n) {
      setError("Nom du pôle : à remplir.", nameId);
      return;
    }
    if (n === pole.libelle) return;
    setError(null);
    announce("");
    edit.mutate(
      { id: pole.id, label: n },
      { onSuccess: () => announce(`Pôle renommé en « ${n} ».`), onError: (x) => setError(`Pas renommé : ${reason(x, "réessaie.")}`) },
    );
  };

  const toggle = () => {
    if (edit.isPending) return;
    setError(null);
    announce("");
    edit.mutate(
      { id: pole.id, enabled: !pole.actif },
      {
        onSuccess: () => announce(pole.actif ? `Pôle « ${pole.libelle} » désactivé.` : `Pôle « ${pole.libelle} » activé.`),
        onError: () => setError("L'état du pôle n'a pas changé : réessaie."),
      },
    );
  };

  return (
    <li className={`${cardClass} flex flex-col gap-4 p-4 sm:p-5`} aria-labelledby={idT}>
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
          onClick={toggle}
          aria-disabled={edit.isPending || undefined}
          aria-label={`${pole.actif ? "Désactiver" : "Activer"} le pôle ${pole.libelle}`}
          className={`${buttonClass} border border-encre/10 text-encre hover:bg-survol-liste`}
        >
          {pole.actif ? "Désactiver" : "Activer"}
        </button>
      </div>
      <form onSubmit={rename} noValidate className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
          <label htmlFor={nameId} className={labelClass}>
            Nom
          </label>
          <input id={nameId} value={name} onChange={(e) => setName(e.target.value)} aria-required="true" {...mark(nameId)} className={fieldClass} />
        </div>
        <button type="submit" aria-disabled={edit.isPending || undefined} aria-label={`Renommer le pôle ${pole.libelle}`} className={`${buttonClass} border border-encre/10 text-prune hover:bg-survol-liste`}>
          Renommer
        </button>
        {message}
      </form>
      <Rules pole={pole} announce={announce} />
    </li>
  );
}

function Rules({ pole, announce }: { pole: Pole; announce: (t: string) => void }) {
  const set = useSetRule();
  const [rate, setRate] = useState("");
  const [date, setDate] = useState("");
  const id = `pole-${pole.id}-regle`;
  const { set: setError, faulty, mark, message } = useRefusal(`${id}-erreur`);

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (set.isPending) return;
    const t = rate.trim();
    if (!/^\d{1,3}$/.test(t) || Number(t) > 100) {
      setError("Part au pot commun : un nombre entier de 0 à 100.", `${id}-taux`);
      return;
    }
    if (!date) {
      setError("À partir du : à remplir.", `${id}-date`);
      return;
    }
    setError(null);
    announce("");
    set.mutate(
      { poleId: pole.id, rate_percent: Number(t), effective_from: date },
      {
        onSuccess: () => {
          setRate("");
          setDate("");
          announce(`Règle posée pour ${pole.libelle} : ${t} % au pot commun à partir du ${longDay(date)}.`);
        },
        onError: (x) => setError(`Règle pas posée : ${reason(x, "réessaie.")}`),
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
            <RuleRow key={r.id} pole={pole} regle={r} announce={announce} />
          ))}
        </ul>
      )}
      <form onSubmit={send} noValidate aria-label={`Nouvelle règle pour ${pole.libelle}`} className="flex flex-wrap items-end gap-3">
        <div className="flex w-40 flex-col gap-1">
          <label htmlFor={`${id}-taux`} className={labelClass}>
            Part au pot commun (%)
          </label>
          <input
            id={`${id}-taux`}
            inputMode="numeric"
            value={rate}
            onChange={(e) => {
              setRate(e.target.value);
              if (faulty(`${id}-taux`)) setError(null);
            }}
            {...mark(`${id}-taux`)}
            className={fieldClass}
          />
        </div>
        <div className="flex w-44 flex-col gap-1">
          <label htmlFor={`${id}-date`} className={labelClass}>
            À partir du
          </label>
          <input
            id={`${id}-date`}
            type="date"
            value={date}
            onChange={(e) => {
              setDate(e.target.value);
              if (faulty(`${id}-date`)) setError(null);
            }}
            {...mark(`${id}-date`)}
            className={fieldClass}
          />
        </div>
        <button type="submit" aria-disabled={set.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {set.isPending ? "Envoi…" : "Poser la règle"}
        </button>
        {message}
      </form>
    </div>
  );
}

function RuleRow({ pole, regle: rule, announce }: { pole: Pole; regle: Rule; announce: (t: string) => void }) {
  const remove = useRemoveRule();
  const [confirm, setConfirm] = useState(false);
  const { set: setError, message } = useRefusal(`regle-${rule.id}-erreur`);
  const question = useRef<HTMLParagraphElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const text = `${rule.taux} % au pot commun, ${rule.taux_pole} % au pot ${pole.libelle}, à partir du ${longDay(rule.a_partir_du)}`;
  useEffect(() => {
    if (confirm) question.current?.focus();
  }, [confirm]);

  const launch = () => {
    if (remove.isPending) return;
    setError(null);
    announce("");
    // Une promesse : la ligne disparaît avec la liste relue.
    remove.mutateAsync({ poleId: pole.id, id: rule.id }).then(
      () => {
        announce(`Règle retirée pour ${pole.libelle}.`);
        document.getElementById(`pole-${pole.id}-regle-titre`)?.focus();
      },
      (x) => {
        setConfirm(false);
        setError(
          x instanceof ApiError && (x.details as { error?: { code?: string } }).error?.code === "rule_in_use"
            ? "Cette règle a servi à clôturer un bilan : elle ne se retire plus. Pose une nouvelle règle à une nouvelle date."
            : `Règle pas retirée : ${reason(x, "réessaie.")}`,
        );
      },
    );
  };

  return (
    <li className="flex flex-col gap-2 rounded-xl bg-fond-vide px-3 py-2">
      <div className="flex flex-wrap items-center gap-x-3 gap-y-1">
        <span className="min-w-0 flex-1 basis-56 text-sm text-encre">{text}</span>
        {rule.retirable ? (
          !confirm && (
            <button
              ref={trigger}
              type="button"
              onClick={() => setConfirm(true)}
              aria-label={`Retirer la règle : ${text}`}
              className={`${buttonClass} px-3 text-encre-douce hover:bg-survol-liste`}
            >
              Retirer
            </button>
          )
        ) : (
          <span className="text-sm text-texte-discret">A servi à un bilan clôturé</span>
        )}
      </div>
      {confirm && (
        <div className="flex flex-wrap items-center gap-3">
          <p ref={question} tabIndex={-1} className="m-0 basis-full text-sm font-bold text-encre focus:outline-none">
            Retirer cette règle ? Les activités qu'elle gouvernait n'auront plus de contribution.
          </p>
          <button type="button" onClick={launch} aria-disabled={remove.isPending || undefined} className={`${buttonClass} bg-encre text-white`}>
            {remove.isPending ? "Retrait…" : "Retirer la règle"}
          </button>
          <button
            type="button"
            onClick={() => {
              setConfirm(false);
              requestAnimationFrame(() => trigger.current?.focus());
            }}
            className={subtleLinkClass}
          >
            Annuler
          </button>
        </div>
      )}
      {message}
    </li>
  );
}

function AddPole({ announce }: { announce: (t: string) => void }) {
  const create = useCreatePole();
  const [name, setName] = useState("");
  const { set: setError, faulty, mark, message } = useRefusal("pole-ajouter-erreur");

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const n = name.trim();
    if (!n) {
      setError("Nom du pôle : à remplir.", "pole-ajouter-nom");
      return;
    }
    setError(null);
    announce("");
    create.mutate(n, {
      onSuccess: () => {
        setName("");
        announce(`Pôle « ${n} » ajouté en bas de la liste.`);
      },
      onError: (x) => setError(`Pas ajouté : ${reason(x, "réessaie.")}`),
    });
  };

  return (
    <section aria-labelledby="pole-ajouter" className={`${cardClass} p-4 sm:p-5`}>
      <h2 id="pole-ajouter" className="m-0 mb-3 text-lg font-bold text-encre">
        Nouveau pôle
      </h2>
      <form onSubmit={send} noValidate aria-labelledby="pole-ajouter" className="flex flex-wrap items-end gap-3">
        <div className="flex min-w-0 flex-1 basis-60 flex-col gap-1">
          <label htmlFor="pole-ajouter-nom" className={labelClass}>
            Nom du pôle
          </label>
          <input
            id="pole-ajouter-nom"
            value={name}
            aria-required="true"
            {...mark("pole-ajouter-nom")}
            onChange={(e) => {
              setName(e.target.value);
              if (faulty("pole-ajouter-nom")) setError(null);
            }}
            className={fieldClass}
          />
        </div>
        <button type="submit" aria-disabled={create.isPending || undefined} className={`${buttonClass} bg-encre text-white aria-disabled:opacity-60`}>
          {create.isPending ? "Ajout…" : "Ajouter le pôle"}
        </button>
        {message}
      </form>
    </section>
  );
}
