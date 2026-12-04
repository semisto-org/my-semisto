import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useFormulaireIdee, useProposerIdee, type FormulaireIdee } from "../../api/memberMissions";
import { useAlertText } from "../../lib/announce";
import { Echec, echecInitial, type RequeteRelancable } from "../../ui/Echec";
import type { EditeurHandle } from "../messagerie/EditeurRiche";
import { texteDe } from "../messagerie/riche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { champ, Corps, etiquette } from "../projet/ecriture";

// « Proposer une mission », d'après l'écran My Semisto
// (app/views/my_semisto/mission_proposals/new.html.erb) : un titre, l'idée, le
// chantier, la durée, et le hub quand on en a plusieurs. L'idée part en
// « Proposée » : les membres peuvent la soutenir, l'équipe du hub la valide.

export const carteMembre = "min-w-0 rounded-2xl border border-loam-900/10 bg-white p-5 sm:p-6";
export const lienRetour =
  "inline-flex min-h-11 items-center gap-1.5 text-sm font-medium text-loam-600 hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-brand-600";
export const titreH1 = "m-0 text-[clamp(2rem,6vw,2.9rem)] font-black leading-tight text-brand-600 focus:outline-none";
export const boutonPlein =
  "inline-flex min-h-11 items-center rounded-full bg-brand-600 px-5 text-sm font-semibold text-white hover:bg-brand-700 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-600 aria-disabled:opacity-60";
export const alerteMembre = "m-0 rounded-xl bg-danger-50 px-4 py-3 text-sm font-semibold text-danger-700 focus:outline-none";
const erreurDeChamp = "m-0 text-sm font-bold text-red-700";

// Les refus qui ne sont pas d'un champ : l'écran les dit à la place du formulaire.
export function Refus({ requete, quoi, testId, prise }: { requete: RequeteRelancable & { error: unknown }; quoi: string; testId: string; prise?: string }) {
  const refus = requete.error instanceof ApiError ? requete.error : null;
  if (refus?.code === "no_member") return <p className={`${carteMembre} m-0 text-loam-700`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>;
  if (refus?.code === "not_a_member")
    return (
      <p className={`${carteMembre} m-0 text-loam-700`} data-testid={`${testId}-reserve`}>
        Les Food Forest Heroes sont réservés aux membres de l'association.
      </p>
    );
  if (refus?.code === "impersonation_refused")
    return (
      <p className={`${carteMembre} m-0 text-loam-700`} data-testid={`${testId}-prise`}>
        {prise ?? "Tu regardes My Semisto à la place d'un membre : fais ce geste en ton nom propre."}
      </p>
    );
  return <Echec quoi={quoi} requete={requete} testId={`${testId}-echec`} />;
}

export function ProposerMission() {
  const requete = useFormulaireIdee();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(d ? "proposer" : echec ? "echec" : null, h1);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="proposal">
      <p className="m-0">
        <Link to="/member/missions" className={lienRetour}>
          <span aria-hidden="true">‹</span> Toutes les missions
        </Link>
      </p>
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          Proposer une mission
        </h1>
        {d && <p className="m-0 text-loam-700">{d.intro}</p>}
      </header>
      {d ? (
        <Formulaire d={d} />
      ) : echec ? (
        <Refus requete={requete} quoi="le formulaire" testId="proposal" prise="Tu regardes My Semisto à la place d'un membre : propose une mission en ton nom propre." />
      ) : (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      )}
    </div>
  );
}

type Champ = "title" | "category" | "duration_kind" | "description";

function Formulaire({ d }: { d: FormulaireIdee }) {
  const ids = useId();
  const navigate = useNavigate();
  const proposer = useProposerIdee();
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const champChantier = useRef<HTMLSelectElement>(null);
  const champDuree = useRef<HTMLSelectElement>(null);
  const [titre, setTitre] = useState("");
  const [hub, setHub] = useState(d.hubs[0]?.id ?? 0);
  const [chantier, setChantier] = useState("");
  const [duree, setDuree] = useState(d.durees[0]?.cle ?? "one_off");
  const [erreur, setErreur] = useState<{ champ: Champ; texte: string; n: number } | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const refAlerte = useRef<HTMLParagraphElement>(null);

  // Un refus de champ : le champ prend le focus une fois l'erreur rendue.
  useEffect(() => {
    if (!erreur) return;
    const cible = { title: champTitre, category: champChantier, duration_kind: champDuree, description: null }[erreur.champ];
    if (cible) cible.current?.focus();
    else editeur.current?.focus();
  }, [erreur]);
  useEffect(() => {
    if (alerte) refAlerte.current?.focus();
  }, [alerte, nAlerte]);

  const refuser = (champ: Champ, texte: string) => setErreur((e) => ({ champ, texte, n: (e?.n ?? 0) + 1 }));
  const erreurDe = (c: Champ) => (erreur?.champ === c ? erreur.texte : undefined);
  const decrit = (c: Champ) => (erreur?.champ === c ? `${ids}-${c}-erreur` : undefined);

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (proposer.isPending) return;
    setAlerte(null);
    if (!titre.trim()) return refuser("title", "Donne un titre à ton idée.");
    setErreur(null);
    const html = editeur.current?.html() ?? "";
    proposer.mutate(
      { title: titre.trim(), description: texteDe(html) ? html : "", category: chantier || null, duration_kind: duree, ...(d.hubs.length > 1 ? { hub_id: hub } : {}) },
      {
        onSuccess: (r) => void navigate(r.lien.replace(/^\/app/, ""), { state: { message: r.notice } }),
        onError: (err) => {
          const refus = err instanceof ApiError ? (err.details as { error?: { field?: string; message?: string } }).error : undefined;
          const champ = refus?.field as Champ | undefined;
          if (champ && ["title", "category", "duration_kind", "description"].includes(champ)) return refuser(champ, refus?.message ?? "Ce champ est refusé.");
          setAlerte(refus?.message ?? "Ton idée n'a pas pu être envoyée. Ton texte est gardé : réessaie.");
        },
      },
    );
  };

  const erreurChamp = (c: Champ) =>
    erreurDe(c) && (
      <p key={erreur?.n} id={`${ids}-${c}-erreur`} role="alert" className={erreurDeChamp}>
        {erreurDe(c)}
      </p>
    );

  return (
    <form noValidate onSubmit={envoyer} className={`${carteMembre} flex flex-col gap-6`} data-testid="proposal-form">
      {alerte && (
        <p key={nAlerte} ref={refAlerte} tabIndex={-1} role="alert" className={alerteMembre}>
          {alerte}
        </p>
      )}
      {d.hubs.length > 1 && (
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-hub`} className={etiquette}>
            Hub
          </label>
          <select id={`${ids}-hub`} value={hub} onChange={(e) => setHub(Number(e.target.value))} className={champ}>
            {d.hubs.map((h) => (
              <option key={h.id} value={h.id}>
                {h.nom}
              </option>
            ))}
          </select>
        </div>
      )}
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-titre`} className={etiquette}>
          Titre
        </label>
        <input
          ref={champTitre}
          id={`${ids}-titre`}
          type="text"
          maxLength={120}
          value={titre}
          onChange={(e) => setTitre(e.target.value)}
          placeholder="Ex. Animer un atelier de greffe au printemps"
          aria-invalid={erreurDe("title") ? true : undefined}
          aria-describedby={decrit("title")}
          className={champ}
          data-testid="proposal-title"
        />
        {erreurChamp("title")}
      </div>
      <div className="flex flex-col gap-1">
        <Corps ids={ids} editeur={editeur} initial="" libelle="Ton idée" erreur={erreurDe("description")} cle={erreur?.n ?? 0} />
        <p className="m-0 text-xs text-loam-600">Ce qu'il y aurait à faire, pourquoi c'est utile, avec qui.</p>
      </div>
      <div className="grid gap-4 sm:grid-cols-2">
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-chantier`} className={etiquette}>
            Chantier
          </label>
          <select
            ref={champChantier}
            id={`${ids}-chantier`}
            value={chantier}
            onChange={(e) => setChantier(e.target.value)}
            aria-invalid={erreurDe("category") ? true : undefined}
            aria-describedby={decrit("category")}
            className={champ}
          >
            <option value="">Choisir un chantier</option>
            {d.chantiers.map((c) => (
              <option key={c.cle} value={c.cle}>
                {c.libelle}
              </option>
            ))}
          </select>
          {erreurChamp("category")}
        </div>
        <div className="flex flex-col gap-1">
          <label htmlFor={`${ids}-duree`} className={etiquette}>
            Durée
          </label>
          <select
            ref={champDuree}
            id={`${ids}-duree`}
            value={duree}
            onChange={(e) => setDuree(e.target.value)}
            aria-invalid={erreurDe("duration_kind") ? true : undefined}
            aria-describedby={decrit("duration_kind")}
            className={champ}
          >
            {d.durees.map((c) => (
              <option key={c.cle} value={c.cle}>
                {c.libelle}
              </option>
            ))}
          </select>
          {erreurChamp("duration_kind")}
        </div>
      </div>
      <div className="flex flex-wrap items-center justify-end gap-3">
        <Link to="/member/missions" className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600">
          Annuler
        </Link>
        <button type="submit" aria-disabled={proposer.isPending || undefined} className={boutonPlein} data-testid="proposal-submit">
          {proposer.isPending ? "Envoi…" : "Proposer"}
        </button>
      </div>
    </form>
  );
}
