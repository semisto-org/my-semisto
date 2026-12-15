import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useEditeurFormulaire, useEnregistrerFormulaire, type EditeurFormulaire, type RefusChamp } from "../../api/registrationForm";
import { useAnnouncer } from "../../lib/announce";
import { Echec, echecInitial } from "../../ui/Echec";
import { useFocusApresRendu } from "../membre/carnetsCommun";
import { messageDe } from "../membre/ProfilCommun";
import { EditeurDocument } from "../messagerie/EditeurRiche";
import { useFocusALArrivee } from "../projet/annonceDArrivee";

// L'éditeur du formulaire d'inscription publique d'un événement
// (/events/:eventId/registration-form), d'après la v1
// `schedule_entries/registration_forms/edit` et `_field_block`, inspiré de
// Tally : on écrit le formulaire tel qu'il sera lu. Le titre, le descriptif,
// les champs de base (fixes, seul le téléphone se règle), puis des blocs qu'on
// ajoute, réordonne, rend obligatoires ; le texte du bouton d'envoi, la page
// de remerciement, les infos pratiques de l'e-mail de confirmation, et
// l'ouverture au public.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const cible = `inline-flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold no-underline aria-disabled:opacity-50 ${focus}`;
const clair = `${cible} text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const plein = `${cible} bg-encre px-5 text-white hover:bg-encre-douce`;
const carte = "rounded-3xl bg-white px-4 py-6 shadow-sm ring-1 ring-encre/10 sm:px-8";
const champ = `mt-1 min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${focus}`;
const etiquette = "block text-sm font-medium text-encre-douce";

type Bloc = { cle: string; id?: string; kind: string; label: string; help: string; required: boolean; options: string };

let compteur = 0;
const nouvelleCle = () => `b${++compteur}`;

export function FormulaireInscription() {
  const { eventId = "" } = useParams();
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const requete = useEditeurFormulaire(eventId, hubId);
  const d = requete.data;
  const echec = echecInitial(requete);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusALArrivee(d ? "formulaire" : echec ? "formulaire-echec" : null, h1);
  const introuvable = requete.error instanceof ApiError && (requete.error.status === 404 || requete.error.status === 403);
  // L'éditeur se monte une fois, sur la première lecture : il garde ensuite ses propres valeurs.
  const [premier, setPremier] = useState<EditeurFormulaire | null>(null);
  useEffect(() => {
    if (d && !premier) setPremier(d);
  }, [d, premier]);

  return (
    <div className="mx-auto flex w-full min-w-0 max-w-2xl flex-col gap-5 pb-10" data-testid="form-builder-page">
      {d && (
        <a href={d.event.url} className={`inline-flex min-h-11 items-center gap-1.5 self-start text-sm font-medium text-texte-discret hover:text-encre ${focus}`}>
          <span aria-hidden="true">‹</span>
          <span className="[overflow-wrap:anywhere]">{d.event.title}</span>
        </a>
      )}
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h1 ref={h1} tabIndex={-1} className="m-0 font-display text-[clamp(1.75rem,5vw,2.25rem)] font-extrabold leading-tight text-encre outline-none">
          Formulaire d'inscription
          {d && <span className="sr-only">, {d.event.title}</span>}
        </h1>
        {d?.preview_url && (
          <a
            href={d.preview_url}
            target="_blank"
            rel="noopener"
            aria-label="Voir le formulaire public (nouvel onglet)"
            className={`${cible} text-prune underline`}
            data-testid="form-builder-preview"
          >
            Voir le formulaire public
          </a>
        )}
      </div>
      {echec ? (
        introuvable ? (
          <p className="m-0 text-encre-douce">Cet événement est introuvable, ou tu n'y as pas accès.</p>
        ) : (
          <Echec quoi="le formulaire d'inscription" requete={requete} testId="form-builder-echec" />
        )
      ) : !premier ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : (
        <Editeur d={premier} eventId={eventId} hubId={hubId} />
      )}
    </div>
  );
}

const versBloc = (f: EditeurFormulaire["fields"][number]): Bloc => ({
  cle: nouvelleCle(),
  id: f.id,
  kind: f.kind,
  label: f.label,
  help: f.help,
  required: f.required,
  options: f.options.join("\n"),
});

function Editeur({ d, eventId, hubId }: { d: EditeurFormulaire; eventId: string; hubId: number | null }) {
  const id = useId();
  const enregistrer = useEnregistrerFormulaire(eventId, hubId);
  const [annonce, annoncer] = useAnnouncer();
  const { lier, focaliser } = useFocusApresRendu<string>();
  const [titre, setTitre] = useState(d.title);
  const [telephone, setTelephone] = useState(d.phone_requirement);
  const [blocs, setBlocs] = useState<Bloc[]>(() => d.fields.map(versBloc));
  const [bouton, setBouton] = useState(d.submit_label);
  const [merciTitre, setMerciTitre] = useState(d.thank_you_title);
  const [ouvert, setOuvert] = useState(d.enabled);
  const description = useRef(d.description_html);
  const merciMessage = useRef(d.thank_you_message_html);
  const infos = useRef(d.practical_info_html);
  const [refus, setRefus] = useState<RefusChamp[]>([]);
  const [refusTelephone, setRefusTelephone] = useState<string | null>(null);
  const [alerte, setAlerte] = useState<{ texte: string; n: number } | null>(null);
  const alerteRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (alerte) alerteRef.current?.focus();
  }, [alerte]);

  const choix = (kind: string) => d.kinds.find((k) => k.value === kind)?.choice ?? false;
  const libelleType = (kind: string) => d.kinds.find((k) => k.value === kind)?.label ?? kind;
  const plein_ = blocs.length >= d.max_fields;

  const changer = (cle: string, patch: Partial<Bloc>) => {
    setBlocs((bs) => bs.map((b) => (b.cle === cle ? { ...b, ...patch } : b)));
    setRefus((r) => r.filter((x) => blocs[x.index]?.cle !== cle || !(("label" in patch && x.attribute === "label") || ("options" in patch && x.attribute === "options"))));
  };
  const ajouter = (kind: string) => {
    if (plein_) return;
    const cle = nouvelleCle();
    setBlocs((bs) => [...bs, { cle, kind, label: "", help: "", required: false, options: "" }]);
    setRefus([]);
    focaliser(`label-${cle}`);
  };
  const deplacer = (cle: string, sens: -1 | 1, geste: "monter" | "descendre") => {
    const i = blocs.findIndex((b) => b.cle === cle);
    const j = i + sens;
    if (i < 0 || j < 0 || j >= blocs.length) return;
    const suivant = [...blocs];
    [suivant[i], suivant[j]] = [suivant[j]!, suivant[i]!];
    setBlocs(suivant);
    setRefus([]);
    focaliser(`${geste}-${cle}`);
    annoncer(`Champ déplacé en position ${j + 1} sur ${blocs.length}.`);
  };
  const retirer = (cle: string) => {
    const i = blocs.findIndex((b) => b.cle === cle);
    const reste = blocs.filter((b) => b.cle !== cle);
    setBlocs(reste);
    setRefus([]);
    const voisin = reste[i] ?? reste[i - 1];
    focaliser(voisin ? `label-${voisin.cle}` : "palette");
    annoncer("Champ retiré.");
  };

  // Les mêmes refus que le serveur, dits avant l'envoi.
  const verifier = (): RefusChamp[] =>
    blocs.flatMap((b, index) => {
      const r: RefusChamp[] = [];
      if (!b.label.trim()) r.push({ index, attribute: "label", message: "Écris la question de ce champ." });
      if (choix(b.kind) && !b.options.split("\n").some((o) => o.trim())) r.push({ index, attribute: "options", message: "Ajoute au moins une option, une par ligne." });
      return r;
    });

  // Le refus se dit toujours, même quand le champ fautif a déjà le focus
  // (Entrée dans une question vide) : sans ça, rien ne bougerait et rien ne parlerait.
  const signaler = (r: RefusChamp[]) => {
    setRefus(r);
    setRefusTelephone(null);
    const premier = r[0];
    if (!premier) return;
    annoncer(`${r.length === 1 ? "1 champ" : `${r.length} champs`} à corriger : ${premier.message}`);
    const bloc = blocs[premier.index];
    if (bloc) focaliser(`${premier.attribute}-${bloc.cle}`);
  };

  const signalerTelephone = (message: string) => {
    setRefus([]);
    setRefusTelephone(message);
    annoncer(`1 champ à corriger : ${message}`);
    focaliser("telephone");
  };

  const soumettre = (ev: FormEvent) => {
    ev.preventDefault();
    if (enregistrer.isPending) return;
    setAlerte(null);
    const locaux = verifier();
    if (locaux.length) return signaler(locaux);
    enregistrer.mutate(
      {
        title: titre,
        description: description.current,
        phone_requirement: telephone,
        fields: blocs.map((b) => ({
          id: b.id,
          kind: b.kind,
          label: b.label,
          help: b.help,
          required: b.required,
          options: choix(b.kind) ? b.options.split("\n").map((o) => o.trim()).filter(Boolean) : [],
        })),
        submit_label: bouton,
        thank_you_title: merciTitre,
        thank_you_message: merciMessage.current,
        practical_info: infos.current,
        enabled: ouvert,
      },
      {
        onSuccess: (r) => {
          setRefus([]);
          setRefusTelephone(null);
          // Les nouveaux blocs reçoivent leur id : un second enregistrement les garde.
          setBlocs((bs) => bs.map((b, i) => ({ ...b, id: r.registration_form.fields[i]?.id ?? b.id })));
          annoncer(r.notice);
        },
        onError: (e) => {
          const refusServeur = e instanceof ApiError ? (e.details as { error?: { fields?: RefusChamp[]; form_fields?: { attribute: string; message: string }[] } }).error : undefined;
          const champs = refusServeur?.fields;
          const telephoneRefuse = refusServeur?.form_fields?.find((f) => f.attribute === "phone_requirement");
          if (champs && champs.length) signaler(champs);
          else if (telephoneRefuse) signalerTelephone(telephoneRefuse.message);
          else setAlerte((a) => ({ texte: messageDe(e, "Le formulaire n'a pas pu être enregistré. Réessaie dans un instant."), n: (a?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const refusDe = (index: number, attribute: RefusChamp["attribute"]) => refus.find((r) => r.index === index && r.attribute === attribute);

  return (
    <form onSubmit={soumettre} noValidate className="flex flex-col gap-6" data-testid="form-builder">
      <p role="status" className={annonce ? "m-0 rounded-xl bg-tuile-lavande px-3 py-2 text-sm font-semibold text-prune" : "sr-only"} data-testid="form-builder-notice">
        {annonce}
      </p>
      {d.event.cancelled && <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce">Événement annulé : le formulaire reste fermé au public.</p>}

      <section className={carte} aria-label="Le formulaire">
        <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-ton-succes">Inscription</p>
        <label htmlFor={`${id}-titre`} className="sr-only">
          Titre du formulaire
        </label>
        <textarea
          id={`${id}-titre`}
          rows={2}
          value={titre}
          maxLength={200}
          placeholder={d.placeholders.title}
          onChange={(e) => setTitre(e.target.value)}
          className={`mt-2 w-full resize-none rounded-lg border-0 bg-transparent p-1 font-sans text-[clamp(1.5rem,6vw,2.25rem)] font-semibold leading-tight text-encre placeholder:text-texte-discret ${focus}`}
          data-testid="form-builder-title"
        />
        <div className="mt-4">
          <span id={`${id}-desc-label`} className={etiquette}>
            Descriptif
          </span>
          <div className="mt-1">
            <EditeurDocument
              id={`${id}-desc`}
              label="Descriptif"
              labelledBy={`${id}-desc-label`}
              placeholder={d.placeholders.description}
              initial={d.description_html}
              onChange={(h) => {
                description.current = h;
              }}
            />
          </div>
        </div>

        <div className="mt-8 flex flex-col gap-3" data-testid="form-builder-base-fields">
          <div className="grid gap-3 sm:grid-cols-2">
            {["Prénom", "Nom"].map((n) => (
              <ChampDeBase key={n} nom={`${n} *`} />
            ))}
          </div>
          <ChampDeBase nom="Adresse e-mail *" />
          <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-dashed border-encre/10 bg-fond-vide/50 px-4 py-3">
            <label htmlFor={`${id}-tel`} className="text-lg font-semibold text-encre-douce">
              Téléphone
            </label>
            <select
              id={`${id}-tel`}
              ref={lier("telephone")}
              value={telephone}
              onChange={(e) => setTelephone(e.target.value)}
              aria-invalid={refusTelephone ? true : undefined}
              aria-describedby={refusTelephone ? `${id}-tel-refus` : undefined}
              className={`${champ} mt-0 w-auto border-filet-champ`}
              data-testid="form-builder-phone"
            >
              {d.phone_requirements.map((p) => (
                <option key={p.value} value={p.value}>
                  {p.label}
                </option>
              ))}
            </select>
            {refusTelephone && (
              <p id={`${id}-tel-refus`} className="m-0 w-full text-sm font-semibold text-alerte">
                {refusTelephone}
              </p>
            )}
          </div>
        </div>

        <ol className="m-0 mt-3 flex list-none flex-col gap-3 p-0" aria-label="Champs personnalisés" data-testid="form-builder-fields">
          {blocs.map((b, i) => {
            const refusLabel = refusDe(i, "label");
            const refusOptions = refusDe(i, "options");
            const nom = b.label.trim() || `champ ${i + 1}`;
            return (
              <li key={b.cle} className="min-w-0 rounded-2xl border border-encre/10 px-4 pb-4 pt-3 focus-within:border-prune" data-testid="form-builder-field">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <label className="flex items-center gap-2 text-xs text-texte-discret">
                    <span>Type de champ</span>
                    <select
                      value={b.kind}
                      onChange={(e) => changer(b.cle, { kind: e.target.value })}
                      className={`min-h-11 rounded-lg border border-filet-champ bg-white px-2 text-sm text-encre ${focus}`}
                      data-testid="form-builder-kind"
                    >
                      {d.kinds.map((k) => (
                        <option key={k.value} value={k.value}>
                          {k.label}
                        </option>
                      ))}
                    </select>
                  </label>
                  <div className="flex items-center gap-1">
                    <button
                      ref={lier(`monter-${b.cle}`)}
                      type="button"
                      aria-label={`Monter « ${nom} »`}
                      aria-disabled={i === 0 || undefined}
                      onClick={() => deplacer(b.cle, -1, "monter")}
                      className={`${cible} text-texte-discret hover:bg-survol-liste`}
                    >
                      <span aria-hidden="true">↑</span>
                    </button>
                    <button
                      ref={lier(`descendre-${b.cle}`)}
                      type="button"
                      aria-label={`Descendre « ${nom} »`}
                      aria-disabled={i === blocs.length - 1 || undefined}
                      onClick={() => deplacer(b.cle, 1, "descendre")}
                      className={`${cible} text-texte-discret hover:bg-survol-liste`}
                    >
                      <span aria-hidden="true">↓</span>
                    </button>
                    <button
                      type="button"
                      aria-label={`Retirer « ${nom} »`}
                      onClick={() => retirer(b.cle)}
                      className={`${cible} text-texte-discret hover:bg-tuile-rose hover:text-alerte`}
                      data-testid="form-builder-remove"
                    >
                      <span aria-hidden="true">✕</span>
                    </button>
                  </div>
                </div>
                <label htmlFor={`${id}-${b.cle}-label`} className="sr-only">
                  Question ({libelleType(b.kind)})
                </label>
                <input
                  ref={lier(`label-${b.cle}`)}
                  id={`${id}-${b.cle}-label`}
                  value={b.label}
                  maxLength={200}
                  placeholder="Ta question"
                  onChange={(e) => changer(b.cle, { label: e.target.value })}
                  aria-invalid={refusLabel ? true : undefined}
                  aria-describedby={refusLabel ? `${id}-${b.cle}-label-erreur` : undefined}
                  className={`mt-2 min-h-11 w-full rounded-lg border bg-transparent px-2 text-lg font-semibold text-encre placeholder:text-texte-discret ${refusLabel ? "border-alerte" : "border-transparent"} ${focus}`}
                  data-testid="form-builder-label"
                />
                {refusLabel && (
                  <p id={`${id}-${b.cle}-label-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
                    {refusLabel.message}
                  </p>
                )}
                <label htmlFor={`${id}-${b.cle}-help`} className="sr-only">
                  Texte d'aide
                </label>
                <input
                  id={`${id}-${b.cle}-help`}
                  value={b.help}
                  maxLength={500}
                  placeholder="Texte d'aide (facultatif)"
                  onChange={(e) => changer(b.cle, { help: e.target.value })}
                  className={`mt-1 min-h-11 w-full rounded-lg border border-transparent bg-transparent px-2 text-sm text-texte-discret placeholder:text-texte-discret ${focus}`}
                />
                {choix(b.kind) && (
                  <div className="mt-2">
                    <label htmlFor={`${id}-${b.cle}-options`} className={etiquette}>
                      Options, une par ligne
                    </label>
                    <textarea
                      ref={lier(`options-${b.cle}`)}
                      id={`${id}-${b.cle}-options`}
                      rows={3}
                      value={b.options}
                      onChange={(e) => changer(b.cle, { options: e.target.value })}
                      aria-invalid={refusOptions ? true : undefined}
                      aria-describedby={refusOptions ? `${id}-${b.cle}-options-erreur` : undefined}
                      className={`${champ} text-sm ${refusOptions ? "border-alerte" : "border-filet-champ"}`}
                      data-testid="form-builder-options"
                    />
                    {refusOptions && (
                      <p id={`${id}-${b.cle}-options-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
                        {refusOptions.message}
                      </p>
                    )}
                  </div>
                )}
                <label className="mt-2 inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm text-encre-douce">
                  <input type="checkbox" checked={b.required} onChange={(e) => changer(b.cle, { required: e.target.checked })} className="h-5 w-5" data-testid="form-builder-required" />
                  Obligatoire
                </label>
              </li>
            );
          })}
        </ol>

        <div className="mt-5 rounded-2xl bg-fond-vide px-4 py-4" data-testid="form-builder-palette">
          <h2 ref={lier("palette")} tabIndex={-1} className="m-0 text-sm font-semibold text-encre-douce focus:outline-none" id={`${id}-palette`}>
            Ajouter un champ
          </h2>
          {plein_ && <p className="m-0 mt-1 text-sm text-texte-discret">{`Le formulaire compte déjà ${d.max_fields} champs, le maximum.`}</p>}
          <div className="mt-2 flex flex-wrap gap-2" role="group" aria-labelledby={`${id}-palette`}>
            {d.kinds.map((k) => (
              <button
                key={k.value}
                type="button"
                aria-disabled={plein_ || undefined}
                onClick={() => ajouter(k.value)}
                className={`${cible} rounded-full bg-white font-normal text-encre ring-1 ring-inset ring-encre/10 hover:text-encre`}
                data-testid={`form-builder-add-${k.value}`}
              >
                <span aria-hidden="true">+</span> {k.label}
              </button>
            ))}
          </div>
        </div>

        <div className="mt-6">
          <label htmlFor={`${id}-bouton`} className={etiquette}>
            Texte du bouton d'envoi
          </label>
          <input id={`${id}-bouton`} value={bouton} maxLength={200} placeholder={d.placeholders.submit_label} onChange={(e) => setBouton(e.target.value)} className={`${champ} max-w-xs border-filet-champ`} />
        </div>
      </section>

      <section className={carte} aria-labelledby={`${id}-merci`} data-testid="form-builder-thanks">
        <h2 id={`${id}-merci`} className="m-0 text-lg font-semibold text-encre">
          Page de remerciement
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">Ce que la personne voit juste après s'être inscrite. Sans texte, un message chaleureux par défaut.</p>
        <div className="mt-4">
          <label htmlFor={`${id}-merci-titre`} className={etiquette}>
            Titre
          </label>
          <input id={`${id}-merci-titre`} value={merciTitre} maxLength={200} placeholder={d.placeholders.thank_you_title} onChange={(e) => setMerciTitre(e.target.value)} className={`${champ} border-filet-champ`} />
        </div>
        <div className="mt-4">
          <span id={`${id}-merci-msg-label`} className={etiquette}>
            Message
          </span>
          <div className="mt-1">
            <EditeurDocument
              id={`${id}-merci-msg`}
              label="Message"
              labelledBy={`${id}-merci-msg-label`}
              placeholder={d.placeholders.thank_you_message}
              initial={d.thank_you_message_html}
              onChange={(h) => {
                merciMessage.current = h;
              }}
            />
          </div>
        </div>
      </section>

      <section className={carte} aria-labelledby={`${id}-email`} data-testid="form-builder-email">
        <h2 id={`${id}-email`} className="m-0 text-lg font-semibold text-encre">
          E-mail de confirmation
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">Envoyé à chaque inscription, avec la date, le lieu, l'itinéraire et un lien pour se désinscrire.</p>
        <div className="mt-4">
          <span id={`${id}-infos-label`} className={etiquette}>
            Infos pratiques
          </span>
          <div className="mt-1">
            <EditeurDocument
              id={`${id}-infos`}
              label="Infos pratiques"
              labelledBy={`${id}-infos-label`}
              placeholder={d.placeholders.practical_info}
              initial={d.practical_info_html}
              onChange={(h) => {
                infos.current = h;
              }}
            />
          </div>
        </div>
      </section>

      {alerte && (
        <p key={alerte.n} ref={alerteRef} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none" data-testid="form-builder-error">
          {alerte.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-5">
        <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm font-medium text-encre-douce">
          <input type="checkbox" checked={ouvert} onChange={(e) => setOuvert(e.target.checked)} className="h-5 w-5" data-testid="form-builder-enabled" />
          Inscriptions ouvertes au public
        </label>
        <div className="ml-auto flex flex-wrap items-center gap-2">
          <a href={d.event.url} className={clair}>
            Annuler
          </a>
          <button type="submit" aria-disabled={enregistrer.isPending || undefined} className={plein} data-testid="form-builder-save">
            {enregistrer.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
        </div>
      </div>
    </form>
  );
}

function ChampDeBase({ nom }: { nom: string }) {
  return (
    <div className="rounded-2xl border border-dashed border-encre/10 bg-fond-vide/50 px-4 py-3">
      <span className="text-lg font-semibold text-encre-douce">{nom}</span>
      <span className="mt-0.5 block text-xs text-texte-discret">Champ de base, toujours demandé</span>
    </div>
  );
}
