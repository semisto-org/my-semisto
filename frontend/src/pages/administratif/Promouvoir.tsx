import { useEffect, useId, useMemo, useRef, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link } from "react-router";
import { messageRefus, refusDe } from "../../api/administratif";
import { promouvoirContacts, usePromotion } from "../../api/administratifMembres";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { champ, etiquette } from "./FormulaireDepense";
import { jour } from "./PiecesCommunes";

// v2 (A17) : promouvoir des contacts du hub en membres adhérents (v1
// `members/from_contacts`), un par un ou en masse. Chacun reçoit une adhésion
// d'adhérent avec une cotisation offerte (0 €) jusqu'à la date que dit l'API, et
// l'e-mail de bienvenue si on le laisse coché. Réservé aux admins du hub : les
// adresses des contacts ne s'affichent qu'à eux. La liste se cherche (nom ou
// e-mail) ; « Tout sélectionner » prend les contacts affichés.

const normaliser = (t: string) =>
  t
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase();

const contacts = (n: number) => (n === 0 ? "aucun contact" : n === 1 ? "1 contact" : `${n} contacts`);

export function Promouvoir() {
  const lentille = useLentilleAdministratif();
  const requete = usePromotion(lentille === true);
  return (
    <CadreAdministratif
      titre="Promouvoir des contacts"
      ecran="members"
      lentille={lentille}
      requete={requete}
      sousTitre={(p) => (p.contacts ? `Contacts du hub avec un e-mail, pas encore membres · ${contacts(p.contacts.length)}` : "Contacts du hub")}
    >
      {(p) => (
        <div className="flex min-w-0 flex-col gap-4">
          <Link to="/administratif/membres" className={`inline-flex min-h-11 items-center self-start font-bold text-[var(--color-pole-heroes)] underline ${focus}`}>
            Retour aux membres
          </Link>
          {p.contacts === null ? (
            <div className={`${carte} p-6`} data-testid="reserve">
              <h2 className="m-0 text-xl font-black text-encre">Réservé aux admins du hub</h2>
              <p className="mb-0 mt-2 text-encre-douce">Promouvoir des contacts ouvre des adhésions et peut leur écrire : demande-le à un·e admin du hub.</p>
            </div>
          ) : (
            <Selection contacts={p.contacts} jusquAu={p.offerte_jusqu_au} />
          )}
        </div>
      )}
    </CadreAdministratif>
  );
}

function Selection({ contacts: tous, jusquAu }: { contacts: { id: number; nom: string; email: string }[]; jusquAu: string }) {
  const client = useQueryClient();
  const idRecherche = useId();
  const idErreur = useId();
  const [recherche, setRecherche] = useState("");
  const [choisis, setChoisis] = useState<Set<number>>(new Set());
  const [bienvenue, setBienvenue] = useState(true);
  const [envoi, setEnvoi] = useState(false);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const [nbFaits, setNbFaits] = useState(0);
  const alerte = useRef<HTMLParagraphElement>(null);
  const titre = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  useEffect(() => {
    if (nbFaits) titre.current?.focus();
  }, [nbFaits]);

  // Un contact promu quitte la liste : il ne reste choisi que ce qui est là.
  const ids = useMemo(() => new Set(tous.map((c) => c.id)), [tous]);
  const selection = [...choisis].filter((id) => ids.has(id));
  const q = normaliser(recherche.trim());
  const visibles = q ? tous.filter((c) => normaliser(`${c.nom} ${c.email}`).includes(q)) : tous;
  const tousVisiblesChoisis = visibles.length > 0 && visibles.every((c) => choisis.has(c.id));

  const basculer = (id: number) =>
    setChoisis((s) => {
      const n = new Set(s);
      if (n.has(id)) n.delete(id);
      else n.add(id);
      return n;
    });
  const basculerVisibles = () =>
    setChoisis((s) => {
      const n = new Set(s);
      for (const c of visibles) {
        if (tousVisiblesChoisis) n.delete(c.id);
        else n.add(c.id);
      }
      return n;
    });

  const promouvoir = async () => {
    if (envoi) return;
    if (selection.length === 0) {
      setAnnonce("");
      setErreur("Choisis au moins un contact à promouvoir.");
      setNbRefus((n) => n + 1);
      return;
    }
    setEnvoi(true);
    setErreur(null);
    // Vidée avant l'envoi : une seconde promotion du même nombre se réannonce.
    setAnnonce("");
    try {
      const n = await promouvoirContacts(selection, bienvenue);
      await Promise.all([
        client.invalidateQueries({ queryKey: ["administratif", "promotion"] }),
        client.invalidateQueries({ queryKey: ["administratif", "membres"] }),
        client.invalidateQueries({ queryKey: ["administratif", "accueil"] }),
      ]);
      setChoisis(new Set());
      setAnnonce(n === 1 ? "1 contact promu en membre adhérent." : `${n} contacts promus en membres adhérents.`);
      setNbFaits((x) => x + 1);
    } catch (e) {
      setAnnonce("");
      setErreur(messageRefus(refusDe(e), "La promotion n'a pas abouti. Réessaie."));
      setNbRefus((x) => x + 1);
    } finally {
      setEnvoi(false);
    }
  };

  return (
    <section aria-labelledby={`${idRecherche}-titre`} className={`${carte} flex min-w-0 flex-col gap-4 p-5`}>
      <h2 id={`${idRecherche}-titre`} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        Contacts à promouvoir
      </h2>
      <p role="status" className="m-0 text-sm text-success-700 empty:hidden">
        {annonce}
        {annonce && " "}
        {annonce && (
          <Link to="/administratif/membres" className={`inline-flex min-h-11 items-center font-bold text-[var(--color-pole-heroes)] underline ${focus}`}>
            Voir les membres
          </Link>
        )}
      </p>
      {erreur && (
        <p id={idErreur} ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      {tous.length === 0 ? (
        <div data-testid="aucun-contact">
          <h3 className="m-0 text-lg font-black text-encre">Aucun contact à promouvoir</h3>
          <p className="mb-0 mt-1 text-encre-douce">Tous les contacts du hub qui ont un e-mail sont déjà membres.</p>
        </div>
      ) : (
        <form
          noValidate
          className="flex min-w-0 flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault();
            void promouvoir();
          }}
        >
          <label htmlFor={idRecherche} className={etiquette}>
            Chercher un contact (nom ou e-mail)
            <input id={idRecherche} type="search" value={recherche} onChange={(e) => setRecherche(e.target.value)} className={`${champ} border-filet-champ`} />
          </label>
          <fieldset className="m-0 flex min-w-0 flex-col gap-1 border-0 p-0" aria-describedby={erreur ? idErreur : undefined}>
            <legend className="sr-only">Contacts</legend>
            <label className={`flex min-h-11 items-center gap-3 rounded-xl px-2 text-sm font-bold text-encre hover:bg-loam-900/5 ${focus}`}>
              <input type="checkbox" checked={tousVisiblesChoisis} onChange={basculerVisibles} disabled={visibles.length === 0} className="h-5 w-5 flex-none" />
              {q ? `Tout sélectionner parmi les contacts affichés (${visibles.length})` : `Tout sélectionner (${visibles.length})`}
            </label>
            {visibles.length === 0 ? (
              <p className="m-0 px-2 text-sm text-encre-douce">Aucun contact ne correspond à cette recherche.</p>
            ) : (
              <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0" data-testid="contacts">
                {visibles.map((c) => (
                  <li key={c.id}>
                    <label className="flex min-h-11 min-w-0 items-center gap-3 px-2 py-1.5 hover:bg-loam-900/5">
                      <input type="checkbox" checked={choisis.has(c.id)} onChange={() => basculer(c.id)} className="h-5 w-5 flex-none" />
                      <span className="flex min-w-0 flex-col">
                        <span className="break-words font-bold text-encre">{c.nom}</span>
                        <span className="break-all text-sm text-texte-discret">{c.email}</span>
                      </span>
                    </label>
                  </li>
                ))}
              </ul>
            )}
          </fieldset>
          <label className="flex min-h-11 items-center gap-3 px-2 text-sm text-encre">
            <input type="checkbox" checked={bienvenue} onChange={(e) => setBienvenue(e.target.checked)} className="h-5 w-5 flex-none" />
            Envoyer l'e-mail de bienvenue
          </label>
          <div className="flex flex-wrap items-center gap-3">
            <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {envoi ? "Promotion…" : "Promouvoir en membres adhérents"}
            </button>
            <span className="text-sm tabular-nums text-encre-douce" aria-live="polite" data-testid="compte">
              {selection.length === 0 ? "Aucun contact sélectionné" : selection.length === 1 ? "1 contact sélectionné" : `${selection.length} contacts sélectionnés`}
            </span>
          </div>
          <p className="m-0 text-xs text-texte-discret">
            Chaque contact promu devient membre adhérent, avec une cotisation offerte (0 €) valable jusqu'au {jour(jusquAu)}.
          </p>
        </form>
      )}
    </section>
  );
}
