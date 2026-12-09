import { useEffect, useId, useRef, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ApiError } from "../../api/client";
import { useEnregistrerPositionnement, usePositionnement, type Choix, type Positionnement as Donnees } from "../../api/memberMissions";
import { useAlertText } from "../../lib/announce";
import { echecInitial } from "../../ui/Echec";
import { useFocusALArrivee } from "../projet/annonceDArrivee";
import { champ, etiquette } from "../projet/ecriture";
import { alerteMembre, boutonPlein, carteMembre, lienRetour, Refus, titreH1 } from "./ProposerMission";

// « Mon positionnement », d'après l'écran My Semisto
// (app/views/my_semisto/hero_profile/show.html.erb) : le questionnaire du
// Welcome Day, relu tel quel, et les alertes des missions de ses chantiers.
// Ses phrases viennent de l'API (les clés i18n de la v1).

const choixCarte =
  "flex min-h-11 cursor-pointer items-start gap-2 rounded-xl border border-loam-900/15 px-3 py-2 text-sm text-loam-800 hover:border-brand-600 has-[:checked]:border-brand-600 has-[:checked]:bg-brand-50 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-brand-600";
const legende = "p-0 text-sm font-bold text-loam-900";
const erreurDeChamp = "m-0 text-sm font-bold text-red-700";

export function Positionnement() {
  const requete = usePositionnement();
  const h1 = useRef<HTMLHeadingElement>(null);
  const d = requete.data;
  const echec = echecInitial(requete);
  useFocusALArrivee(d ? "positionnement" : echec ? "echec" : null, h1);

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-4 pb-10" data-testid="positioning">
      <p className="m-0">
        <Link to="/member/missions" className={lienRetour}>
          <span aria-hidden="true">‹</span> Toutes les missions
        </Link>
      </p>
      <header className="flex flex-col gap-1">
        <h1 ref={h1} tabIndex={-1} className={titreH1}>
          Mon positionnement
        </h1>
        {d && <p className="m-0 text-loam-700">{d.textes.intro}</p>}
      </header>
      {d ? (
        <Questionnaire d={d} />
      ) : echec ? (
        <Refus requete={requete} quoi="ton positionnement" testId="positioning" />
      ) : (
        <p role="status" className="m-0 text-loam-600">
          Chargement…
        </p>
      )}
    </div>
  );
}

function Questionnaire({ d }: { d: Donnees }) {
  const ids = useId();
  const navigate = useNavigate();
  const enregistrer = useEnregistrerPositionnement();
  const t = d.textes;
  const [path, setPath] = useState(d.path);
  const [chantiers, setChantiers] = useState(d.chantiers);
  const [time, setTime] = useState(d.time);
  const [duration, setDuration] = useState(d.duration);
  const [textes, setTextes] = useState({ location: d.location, profession: d.profession, attracted: d.attracted, contributions: d.contributions, message: d.message });
  const [alertes, setAlertes] = useState(d.hero_alerts);
  const [erreurChantiers, setErreurChantiers] = useState<{ texte: string; n: number } | null>(null);
  const [alerte, setAlerte, nAlerte] = useAlertText();
  const refAlerte = useRef<HTMLParagraphElement>(null);
  const premierChantier = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (erreurChantiers) premierChantier.current?.focus();
  }, [erreurChantiers]);
  useEffect(() => {
    if (alerte) refAlerte.current?.focus();
  }, [alerte, nAlerte]);

  const refuserChantiers = (texte: string) => setErreurChantiers((e) => ({ texte, n: (e?.n ?? 0) + 1 }));

  const envoyer = (e: React.FormEvent) => {
    e.preventDefault();
    if (d.lecture_seule || enregistrer.isPending) return;
    setAlerte(null);
    if (chantiers.length > d.max_chantiers) return refuserChantiers(`Choisis ${d.max_chantiers} chantiers au plus.`);
    setErreurChantiers(null);
    enregistrer.mutate(
      { path, chantiers, time, duration, ...textes, hero_alerts: alertes },
      {
        onSuccess: (r) => void navigate(r.lien.replace(/^\/app/, ""), { state: { message: r.notice } }),
        onError: (err) => {
          const refus = err instanceof ApiError ? (err.details as { error?: { field?: string; message?: string } }).error : undefined;
          if (refus?.field === "chantiers") return refuserChantiers(refus.message ?? `Choisis ${d.max_chantiers} chantiers au plus.`);
          setAlerte(refus?.message ?? "Ton positionnement n'a pas pu être enregistré. Tes réponses sont gardées : réessaie.");
        },
      },
    );
  };

  const radios = (nom: string, choix: Choix[], valeur: string | null, changer: (v: string) => void) =>
    choix.map((c) => (
      <label key={c.cle} className={choixCarte}>
        <input type="radio" name={`${ids}-${nom}`} value={c.cle} checked={valeur === c.cle} onChange={() => changer(c.cle)} className="mt-1 size-4 flex-none accent-brand-600" data-testid={`positioning-${nom}-${c.cle}`} />
        <span>{c.libelle}</span>
      </label>
    ));

  const texte = (cle: keyof typeof textes, libelle: string, opts: { long?: boolean; max: number; placeholder?: string }) => (
    <div className="flex flex-col gap-1">
      <label htmlFor={`${ids}-${cle}`} className={etiquette}>
        {libelle}
      </label>
      {opts.long ? (
        <textarea
          id={`${ids}-${cle}`}
          rows={3}
          maxLength={opts.max}
          value={textes[cle]}
          placeholder={opts.placeholder}
          onChange={(e) => setTextes((x) => ({ ...x, [cle]: e.target.value }))}
          className={champ}
          data-testid={`positioning-${cle}`}
        />
      ) : (
        <input
          id={`${ids}-${cle}`}
          type="text"
          maxLength={opts.max}
          value={textes[cle]}
          placeholder={opts.placeholder}
          onChange={(e) => setTextes((x) => ({ ...x, [cle]: e.target.value }))}
          className={champ}
          data-testid={`positioning-${cle}`}
        />
      )}
    </div>
  );

  return (
    <form noValidate onSubmit={envoyer} className={`${carteMembre} flex flex-col gap-7`} data-testid="positioning-form">
      {d.lecture_seule && (
        <p className="m-0 rounded-xl bg-loam-50 px-4 py-3 text-sm text-loam-800" data-testid="positioning-prise">
          Tu regardes My Semisto à la place d'un membre : son positionnement se lit, il ne s'écrit qu'en son nom propre.
        </p>
      )}
      {alerte && (
        <p key={nAlerte} ref={refAlerte} tabIndex={-1} role="alert" className={alerteMembre}>
          {alerte}
        </p>
      )}
      <fieldset disabled={d.lecture_seule} className="m-0 flex min-w-0 flex-col gap-7 border-0 p-0">
        <fieldset className="m-0 min-w-0 border-0 p-0">
          <legend className={legende}>{t.path_label}</legend>
          <div className="mt-2 grid gap-2 sm:grid-cols-2">{radios("path", d.choix.paths, path, setPath)}</div>
        </fieldset>

        <fieldset className="m-0 min-w-0 border-0 p-0" aria-describedby={erreurChantiers ? `${ids}-chantiers-aide ${ids}-chantiers-erreur` : `${ids}-chantiers-aide`}>
          <legend className={legende}>{t.chantiers_label}</legend>
          <p id={`${ids}-chantiers-aide`} className="m-0 text-xs text-loam-600">
            {t.chantiers_hint}
          </p>
          <div className="mt-2 grid gap-2 sm:grid-cols-2">
            {d.choix.chantiers.map((c, i) => (
              <label key={c.cle} className={choixCarte}>
                <input
                  ref={i === 0 ? premierChantier : undefined}
                  type="checkbox"
                  value={c.cle}
                  checked={chantiers.includes(c.cle)}
                  onChange={(e) => setChantiers((x) => (e.target.checked ? [...x, c.cle] : x.filter((k) => k !== c.cle)))}
                  aria-invalid={erreurChantiers ? true : undefined}
                  className="mt-1 size-4 flex-none accent-brand-600"
                  data-testid={`positioning-chantier-${c.cle}`}
                />
                <span>{c.libelle}</span>
              </label>
            ))}
          </div>
          {erreurChantiers && (
            <p key={erreurChantiers.n} id={`${ids}-chantiers-erreur`} role="alert" className={`${erreurDeChamp} mt-2`}>
              {erreurChantiers.texte}
            </p>
          )}
        </fieldset>

        <div className="grid gap-7 sm:grid-cols-2">
          <fieldset className="m-0 min-w-0 border-0 p-0">
            <legend className={legende}>{t.time_label}</legend>
            <div className="mt-2 flex flex-col gap-2">{radios("time", d.choix.times, time, setTime)}</div>
          </fieldset>
          <fieldset className="m-0 min-w-0 border-0 p-0">
            <legend className={legende}>{t.duration_label}</legend>
            <div className="mt-2 flex flex-col gap-2">{radios("duration", d.choix.durations, duration, setDuration)}</div>
          </fieldset>
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          {texte("location", t.location, { max: 120, placeholder: t.location_placeholder })}
          {texte("profession", t.profession, { max: 200 })}
        </div>
        {texte("attracted", t.attracted, { long: true, max: d.text_limit })}
        {texte("contributions", t.contributions, { long: true, max: d.text_limit, placeholder: t.contributions_placeholder })}
        {texte("message", t.message, { long: true, max: d.text_limit })}

        <div className="flex flex-wrap items-center gap-3 border-t border-loam-900/10 pt-5">
          <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm text-loam-800">
            <input type="checkbox" checked={alertes} onChange={(e) => setAlertes(e.target.checked)} className="size-4 flex-none accent-brand-600" data-testid="positioning-alerts" />
            {t.alerts}
          </label>
          {!d.lecture_seule && (
            <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={`${boutonPlein} ml-auto`} data-testid="positioning-submit">
              {enregistrer.isPending ? "Enregistrement…" : t.submit}
            </button>
          )}
        </div>
      </fieldset>
    </form>
  );
}
