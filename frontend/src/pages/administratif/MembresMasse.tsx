import { useEffect, useId, useRef, useState, type ReactNode } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { messageRefus, refusDe } from "../../api/administratif";
import { accepterDemande, declinerDemande, envoyerGroupe, type DemandeEffectif, type Envoi, type ListeMembres } from "../../api/administratifMembres";
import { bouton, carte, focus } from "../academy/CadreAcademy";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { jour } from "./PiecesCommunes";

// v2 (A17) : ce que la liste des Membres porte au-dessus du tableau, comme le
// bandeau et le menu ••• de la v1 : les demandes « devenir effectif » (l'AG
// décide : accepter à une date, par défaut la prochaine AG, ou décliner) et
// les trois envois groupés (campagne de cotisation, conversion des adhésions
// offertes en deux temps). Décider et envoyer sont réservés aux admins du hub ;
// les envois sont idempotents, une relance n'écrit à personne deux fois.

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

const pluriel = (n: number, un: string, plusieurs: string) => (n === 1 ? `1 ${un}` : `${n} ${plusieurs}`);

function useRelireMembres() {
  const client = useQueryClient();
  return () =>
    Promise.all([client.invalidateQueries({ queryKey: ["administratif", "membres"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
}

// ── Les demandes « devenir effectif » ────────────────────────────────────────

export function DemandesEffectif({ liste }: { liste: ListeMembres }) {
  const relire = useRelireMembres();
  const titreId = useId();
  const titre = useRef<HTMLHeadingElement>(null);
  const alerte = useRef<HTMLParagraphElement>(null);
  const liste_ = useRef<HTMLUListElement>(null);
  const [envoi, setEnvoi] = useState<number | null>(null);
  const [declin, setDeclin] = useState<number | null>(null);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  // La demande dont la date d'effet manque (son champ porte l'erreur).
  const [sansDate, setSansDate] = useState<number | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  // Une demande décidée quitte la liste : le focus va à la demande qui prend
  // sa place (ou la précédente), sinon au titre de la section, une fois la
  // liste relue sans elle, et une seule fois par décision.
  const [decidee, setDecidee] = useState<{ n: number; rang: number; id: number } | null>(null);
  const focusPose = useRef(0);
  const [traitees, setTraitees] = useState(0);
  // « Annuler » sur un déclin rend le focus à son bouton « Décliner ».
  const [annule, setAnnule] = useState<{ n: number; id: number } | null>(null);
  const demandes = liste.demandes;

  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  useEffect(() => {
    if (!decidee || focusPose.current === decidee.n || demandes.some((d) => d.id === decidee.id)) return;
    focusPose.current = decidee.n;
    const items = liste_.current?.querySelectorAll<HTMLElement>(":scope > li") ?? [];
    const cible = items[Math.min(decidee.rang, items.length - 1)];
    (cible?.querySelector<HTMLElement>("input, button") ?? titre.current)?.focus();
  }, [decidee, demandes]);
  useEffect(() => {
    if (annule) document.getElementById(`${titreId}-decliner-${annule.id}`)?.focus();
  }, [annule, titreId]);

  if (demandes.length === 0 && traitees === 0) return null;

  const decider = async (d: DemandeEffectif, rang: number, action: () => Promise<unknown>, reussite: string, defaut: string) => {
    if (envoi !== null) return;
    setEnvoi(d.id);
    setErreur(null);
    setSansDate(null);
    try {
      await action();
      await relire();
      setDeclin(null);
      setAnnonce(reussite);
      setTraitees((n) => n + 1);
      setDecidee((x) => ({ n: (x?.n ?? 0) + 1, rang, id: d.id }));
    } catch (e) {
      setAnnonce("");
      setErreur(messageRefus(refusDe(e), defaut));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(null);
    }
  };

  return (
    <section aria-labelledby={titreId} className={`${carte} flex flex-col gap-3 border border-lichen-200 p-5`} data-testid="demandes-effectif">
      <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
        {demandes.length === 0
          ? "Demandes pour devenir membre effectif"
          : demandes.length === 1
            ? "1 demande pour devenir membre effectif"
            : `${demandes.length} demandes pour devenir membre effectif`}
      </h2>
      <p role="status" className="m-0 text-sm text-success-700 empty:hidden">
        {annonce}
      </p>
      {erreur && (
        <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      {demandes.length === 0 ? (
        <p className="m-0 text-sm text-encre-douce">Toutes les demandes sont décidées.</p>
      ) : (
        <ul ref={liste_} className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {demandes.map((d, rang) => (
            <Demande
              key={d.id}
              demande={d}
              admin={liste.admin}
              prochaineAg={liste.prochaine_ag}
              envoi={envoi === d.id}
              declin={declin === d.id}
              erreurDate={sansDate === d.id && erreur ? `${titreId}-erreur` : null}
              onDateManquante={() => {
                setAnnonce("");
                setSansDate(d.id);
                setErreur(`Choisis la date à partir de laquelle ${d.nom} devient membre effectif.`);
                setNbRefus((n) => n + 1);
              }}
              idDecliner={`${titreId}-decliner-${d.id}`}
              onAccepter={(date) =>
                void decider(
                  d,
                  rang,
                  () => accepterDemande(d.id, date),
                  `Demande acceptée : ${d.nom} devient membre effectif à partir du ${jour(date)}.`,
                  "La demande n'a pas pu être acceptée. Réessaie.",
                )
              }
              onDecliner={() => (setErreur(null), setAnnonce(""), setDeclin(d.id))}
              onAnnulerDeclin={() => {
                setDeclin(null);
                setAnnule((x) => ({ n: (x?.n ?? 0) + 1, id: d.id }));
              }}
              onConfirmerDeclin={() =>
                void decider(d, rang, () => declinerDemande(d.id), `Demande déclinée : ${d.nom} reste membre adhérent.`, "La demande n'a pas pu être déclinée. Réessaie.")
              }
            />
          ))}
        </ul>
      )}
      {liste.admin ? (
        <p className="m-0 text-xs text-texte-discret">L'acceptation passe le membre en effectif à la date choisie (par défaut la prochaine AG) et l'inscrit au journal des types.</p>
      ) : (
        <p className="m-0 text-xs text-texte-discret">Seul·e un·e admin du hub décide ces demandes.</p>
      )}
    </section>
  );
}

function Demande({
  demande: d,
  admin,
  prochaineAg,
  envoi,
  declin,
  erreurDate,
  onDateManquante,
  idDecliner,
  onAccepter,
  onDecliner,
  onAnnulerDeclin,
  onConfirmerDeclin,
}: {
  demande: DemandeEffectif;
  admin: boolean;
  prochaineAg: string | null;
  envoi: boolean;
  declin: boolean;
  erreurDate: string | null;
  onDateManquante: () => void;
  idDecliner: string;
  onAccepter: (date: string) => void;
  onDecliner: () => void;
  onAnnulerDeclin: () => void;
  onConfirmerDeclin: () => void;
}) {
  const [date, setDate] = useState(() => prochaineAg ?? aujourdhui());
  const idDate = useId();
  const confirmer = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (declin) confirmer.current?.focus();
  }, [declin]);
  return (
    <li className="flex flex-col gap-2 py-3" data-testid="demande">
      <div className="flex min-w-0 flex-wrap items-baseline gap-x-2">
        <span className="font-bold text-encre">{d.nom}</span>
        <span className="text-xs text-texte-discret">demandée le {jour(d.demandee_le)}</span>
      </div>
      {d.motivation && <p className="m-0 whitespace-pre-line break-words text-sm italic text-encre-douce">« {d.motivation} »</p>}
      {admin && !declin && (
        <form
          noValidate
          className="flex flex-wrap items-end gap-2"
          aria-label={`Décider la demande de ${d.nom}`}
          onSubmit={(e) => {
            e.preventDefault();
            if (envoi) return;
            if (date) onAccepter(date);
            else onDateManquante();
          }}
        >
          <label htmlFor={idDate} className={etiquette}>
            Effectif à partir du
            <input
              id={idDate}
              type="date"
              required
              value={date}
              onChange={(e) => setDate(e.target.value)}
              aria-invalid={erreurDate ? true : undefined}
              aria-describedby={erreurDate ?? undefined}
              className={`${champ} border-filet-champ`}
            />
          </label>
          <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
            {envoi ? "Envoi…" : "Accepter"}
          </button>
          <button id={idDecliner} type="button" onClick={onDecliner} className={secondaire}>
            Décliner
          </button>
        </form>
      )}
      {admin && declin && (
        <div role="group" aria-label={`Décliner la demande de ${d.nom}`} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
          <p className="m-0 text-sm text-encre-douce">Décliner cette demande ? La personne reste membre adhérent.</p>
          <div className="flex flex-wrap gap-2">
            <button ref={confirmer} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmerDeclin()} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
              {envoi ? "Envoi…" : "Décliner la demande"}
            </button>
            <button type="button" onClick={onAnnulerDeclin} className={secondaire}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}

// ── Les envois groupés ───────────────────────────────────────────────────────

type DefinitionEnvoi = {
  cle: Envoi;
  titre: string;
  detail: string | null;
  libelle: string;
  question: string;
  resultat: (n: number) => string;
};

function definitionsEnvois(liste: ListeMembres): DefinitionEnvoi[] {
  const e = liste.envois!;
  const annee = e.campagne.jusqu_au.slice(0, 4);
  return [
    {
      cle: "fee_campaign",
      titre: `Demande de cotisation ${annee}`,
      detail: `${pluriel(e.campagne.nombre, "membre en cours d'adhésion n'est pas en ordre", "membres en cours d'adhésion ne sont pas en ordre")} jusqu'au ${jour(e.campagne.jusqu_au)}, sans demande en cours.`,
      libelle: `Envoyer la demande de cotisation ${annee} (${e.campagne.nombre})`,
      question: `Envoyer la demande de cotisation ${annee} à ${pluriel(e.campagne.nombre, "membre", "membres")} qui ne ${e.campagne.nombre === 1 ? "est" : "sont"} pas en ordre jusqu'au ${jour(e.campagne.jusqu_au)} ? Chaque membre ne la reçoit qu'une fois : tu peux relancer sans créer de doublon.`,
      resultat: (n) =>
        n === 0 ? "Tout le monde est déjà en ordre (ou a une demande en cours) : aucun envoi." : `${pluriel(n, "demande de cotisation envoyée", "demandes de cotisation envoyées")}.`,
    },
    {
      cle: "conversion_value_emails",
      titre: "Adhésions offertes · 1. E-mail de valeur",
      detail: `${pluriel(e.valeur, "membre ne l'a pas encore reçu", "membres ne l'ont pas encore reçu")}. Ni montant, ni lien de paiement.`,
      libelle: `Envoyer l'e-mail de valeur (${e.valeur})`,
      question: `Envoyer l'e-mail de valeur à ${pluriel(e.valeur, "membre", "membres")} dont l'adhésion a été offerte ? Il ne contient ni montant ni lien de paiement. Chaque membre ne le reçoit qu'une fois.`,
      resultat: (n) => (n === 0 ? "Aucun e-mail de valeur à envoyer : tout le monde l'a déjà reçu." : `${pluriel(n, "e-mail de valeur envoyé", "e-mails de valeur envoyés")}.`),
    },
    {
      cle: "conversion_invitations",
      titre: "Adhésions offertes · 2. Invitation à cotiser",
      detail: `${pluriel(e.invitation, "membre prêt", "membres prêts")} (e-mail de valeur reçu il y a au moins 7 jours)${
        e.invitation_en_attente ? ` ; ${pluriel(e.invitation_en_attente, "autre attend", "autres attendent")} encore la fin du délai` : ""
      }.`,
      libelle: `Envoyer l'invitation à cotiser (${e.invitation})`,
      question: `Envoyer l'invitation à cotiser à ${pluriel(e.invitation, "membre", "membres")} qui ont reçu l'e-mail de valeur il y a au moins 7 jours ? Chacun reçoit un lien de paiement, sans obligation. ${
        e.invitation_en_attente === 1 ? "1 autre attend" : `${e.invitation_en_attente} autres attendent`
      } encore la fin du délai.`,
      resultat: (n) =>
        n === 0
          ? "Aucune invitation à envoyer pour l'instant (délai de 7 jours après l'e-mail de valeur, ou pas de barème)."
          : `${pluriel(n, "invitation à cotiser envoyée", "invitations à cotiser envoyées")}.`,
    },
  ];
}

export function EnvoisGroupes({ liste }: { liste: ListeMembres }) {
  const relire = useRelireMembres();
  const titreId = useId();
  const [ouvert, setOuvert] = useState(false);
  const [confirme, setConfirme] = useState<Envoi | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [annonce, setAnnonce] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const alerte = useRef<HTMLParagraphElement>(null);
  const boutons = useRef<Partial<Record<Envoi, HTMLButtonElement | null>>>({});
  // Après un envoi ou « Annuler », le focus revient au bouton de l'envoi.
  const [retour, setRetour] = useState<{ n: number; cle: Envoi } | null>(null);
  useEffect(() => {
    if (retour) boutons.current[retour.cle]?.focus();
  }, [retour]);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);

  if (!liste.envois) return null;
  const envois = definitionsEnvois(liste);
  const revenir = (cle: Envoi) => setRetour((x) => ({ n: (x?.n ?? 0) + 1, cle }));

  const envoyer = async (d: DefinitionEnvoi) => {
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const n = await envoyerGroupe(d.cle);
      await relire();
      setConfirme(null);
      setAnnonce(d.resultat(n));
      revenir(d.cle);
    } catch (e) {
      setAnnonce("");
      setErreur(messageRefus(refusDe(e), "L'envoi n'a pas abouti. Réessaie."));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(false);
    }
  };

  return (
    <section aria-labelledby={titreId} className={`${carte} flex flex-col gap-3 p-4`} data-testid="envois-groupes">
      <h2 id={titreId} className="m-0 text-base font-black text-encre">
        <button
          type="button"
          aria-expanded={ouvert}
          onClick={() => setOuvert((o) => !o)}
          className={`flex min-h-11 w-full items-center justify-between gap-2 rounded-xl text-left ${focus}`}
        >
          Envois groupés
          <span aria-hidden="true">{ouvert ? "▴" : "▾"}</span>
        </button>
      </h2>
      <p role="status" className="m-0 text-sm text-success-700 empty:hidden">
        {annonce}
      </p>
      {erreur && (
        <p ref={alerte} role="alert" tabIndex={-1} className="m-0 text-sm font-bold text-ton-erreur focus:outline-none">
          {erreur}
        </p>
      )}
      {ouvert && (
        <ul className="m-0 flex list-none flex-col divide-y divide-encre/7 p-0">
          {envois.map((d) => (
            <li key={d.cle} className="flex flex-col gap-2 py-3">
              <h3 className="m-0 text-sm font-black text-encre">{d.titre}</h3>
              {d.detail && <p className="m-0 text-sm text-encre-douce">{d.detail}</p>}
              {confirme === d.cle ? (
                <Confirmer
                  titre={d.titre}
                  envoi={envoi}
                  onConfirmer={() => void envoyer(d)}
                  onAnnuler={() => {
                    setConfirme(null);
                    revenir(d.cle);
                  }}
                >
                  {d.question}
                </Confirmer>
              ) : (
                <div>
                  <button
                    ref={(b) => {
                      boutons.current[d.cle] = b;
                    }}
                    type="button"
                    onClick={() => (setErreur(null), setAnnonce(""), setConfirme(d.cle))}
                    className={secondaire}
                  >
                    {d.libelle}
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

function Confirmer({ titre, envoi, onConfirmer, onAnnuler, children }: { titre: string; envoi: boolean; onConfirmer: () => void; onAnnuler: () => void; children: ReactNode }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={titre} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{children}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmer()} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
          {envoi ? "Envoi…" : "Envoyer"}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}
