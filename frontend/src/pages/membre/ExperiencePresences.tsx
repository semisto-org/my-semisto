import { useId, useRef, useState, type FormEvent } from "react";
import { useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEnregistrerPresences, usePresencesExperience, type PresencesExperience } from "../../api/memberExperience";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { Breadcrumb } from "../../ui/Navigation";
import { Introuvable } from "../Introuvable";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import "../../styles/herbier.css";

// Les présences d'une session, d'après l'écran My Semisto
// (my_semisto/experience/attendance) : une colonne par séance, une ligne par
// inscrit (son nom seulement). Une séance se coche à partir de son jour.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const carte = "rounded-2xl border border-encre/10 bg-white";
const serif = "font-[family-name:var(--font-display)] font-medium text-encre";
const bouton = `inline-flex min-h-11 items-center rounded-full bg-encre px-4 text-sm font-semibold text-white hover:bg-encre-douce ${focus}`;

export function ExperiencePresences() {
  const { id } = useParams();
  const requete = usePresencesExperience(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const p = requete.data;
  const refus = requete.error instanceof ApiError ? requete.error : null;
  useFocusALArrivee(p ? `presences-${id}` : refus?.status === 403 ? "reserve" : requete.isError ? "erreur" : null, titre);

  if (refus?.status === 404 && refus.code !== "no_member" && !p) return <Introuvable />;

  const sessionTo = p ? p.back.href.replace(/^\/app/, "") : `/member/experience/${id ?? ""}`;
  const retour = (
    <Breadcrumb
      items={[
        { libelle: "Accueil", to: "/" },
        { libelle: "Semisto Experience", to: "/member/experience" },
        { libelle: p?.back.label ?? "Session", to: sessionTo },
        { libelle: "Présences" },
      ]}
    />
  );

  if (!p)
    return (
      <div className="hb-page mx-auto flex max-w-4xl flex-col gap-4 pb-10">
        {retour}
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          Présences
        </h1>
        {refus?.status === 404 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`}>Ton compte n'a pas de fiche membre : l'Espace Membre n'a rien à te montrer.</p>
        ) : refus?.status === 403 ? (
          <p className={`m-0 p-5 text-encre-douce ${carte}`} data-testid="experience-reserve">
            Semisto Experience est réservé aux membres de l'association.
          </p>
        ) : echecInitial(requete) ? (
          <Echec quoi="les présences" requete={requete} testId="experience-presences-echec" />
        ) : (
          <p role="status" className="m-0 text-texte-discret">
            Chargement des présences…
          </p>
        )}
      </div>
    );

  return (
    <div className="hb-page mx-auto flex max-w-4xl flex-col gap-5 pb-10" data-testid="experience-presences">
      {retour}
      <header>
        <h1 ref={titre} tabIndex={-1} className={`m-0 text-3xl focus:outline-none ${serif}`}>
          {p.title}
        </h1>
        <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{p.subtitle}</p>
      </header>
      <section className={`${carte} p-6`} aria-label={p.title}>
        {p.empty ? <p className="m-0 text-sm text-texte-discret">{p.empty}</p> : <Grille p={p} />}
      </section>
    </div>
  );
}

const case_ = (entree: number, inscrit: number) => `${entree}-${inscrit}`;
const cochees = (p: PresencesExperience) => new Set(p.participants.flatMap((i) => i.present.map((e) => case_(e, i.id))));

function Grille({ p }: { p: PresencesExperience }) {
  const { id } = useParams();
  const uid = useId();
  const enregistrerBouton = useRef<HTMLButtonElement>(null);
  const [cases, setCases] = useState(() => cochees(p));
  const [erreur, setErreur, erreurN] = useAlertText();
  const [annonce, annoncer] = useAnnouncer();
  const enregistrer = useEnregistrerPresences(id);
  const ouverte = p.entries.some((e) => e.open);

  const basculer = (cle: string) =>
    setCases((avant) => {
      const apres = new Set(avant);
      if (apres.has(cle)) apres.delete(cle);
      else apres.add(cle);
      return apres;
    });

  const envoyer = async (ev: FormEvent) => {
    ev.preventDefault();
    if (enregistrer.isPending) return;
    setErreur(null);
    try {
      const r = await enregistrer.mutateAsync([...cases]);
      // Les cases reprennent ce que le serveur a gardé (une séance à venir ne bouge pas).
      setCases(cochees(r.experience_attendance));
      annoncer(r.notice);
    } catch (err) {
      // Un refus nommé (la prise d'identité, par exemple) se dit avec la phrase du serveur.
      const e = err instanceof ApiError ? (err.details.error as { message?: unknown } | undefined) : undefined;
      setErreur(typeof e?.message === "string" ? e.message : "Les présences ne sont pas enregistrées : réessaie dans un instant.");
      enregistrerBouton.current?.focus();
    }
  };

  return (
    <form onSubmit={envoyer} noValidate>
      {p.not_yet && (
        <p className="m-0 mb-4 text-sm text-texte-discret" data-testid="presences-pas-encore">
          {p.not_yet}
        </p>
      )}
      <div tabIndex={0} role="region" aria-label="Tableau des présences, défilable" className={`overflow-x-auto rounded-lg ${focus}`}>
        <table className="w-full text-sm">
          <caption className="sr-only">{p.title}</caption>
          <thead>
            <tr className="text-left text-xs uppercase tracking-[0.1em] text-texte-discret">
              <th scope="col" className="py-2 pr-4 font-semibold">
                {p.people_label}
              </th>
              {p.entries.map((e) => (
                <th key={e.id} scope="col" className="whitespace-nowrap px-2 py-2 text-center font-semibold">
                  {e.long_label ? (
                    <abbr title={e.long_label} className="no-underline">
                      {e.label}
                    </abbr>
                  ) : (
                    e.label
                  )}
                </th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-encre/7">
            {p.participants.map((i) => (
              <tr key={i.id} data-testid="presences-ligne">
                <th scope="row" className="py-1 pr-4 text-left font-normal text-encre [overflow-wrap:anywhere]">
                  {i.name}
                </th>
                {p.entries.map((e) => {
                  const cle = case_(e.id, i.id);
                  return (
                    <td key={e.id} className="px-2 py-1 text-center">
                      <label className="inline-flex min-h-11 min-w-11 cursor-pointer items-center justify-center">
                        <input
                          type="checkbox"
                          checked={cases.has(cle)}
                          disabled={!e.open}
                          onChange={() => basculer(cle)}
                          aria-label={`${i.name}, ${e.long_label ?? e.label}`}
                          className={`h-5 w-5 accent-[#2D6A4F] disabled:cursor-not-allowed ${focus}`}
                        />
                      </label>
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {ouverte && (
        <>
          {p.count && <p className="m-0 mt-4 text-sm text-texte-discret">{p.count}</p>}
          {erreur && (
            <p key={erreurN} id={`${uid}-erreur`} role="alert" className="m-0 mt-3 text-sm font-semibold text-alerte">
              {erreur}
            </p>
          )}
          <button
            ref={enregistrerBouton}
            type="submit"
            aria-disabled={enregistrer.isPending || undefined}
            aria-describedby={erreur ? `${uid}-erreur` : undefined}
            className={`mt-4 ${bouton}`}
          >
            {p.save_label}
          </button>
        </>
      )}
      <p role="status" className="sr-only" data-testid="experience-presences-annonce">
        {annonce}
      </p>
    </form>
  );
}
