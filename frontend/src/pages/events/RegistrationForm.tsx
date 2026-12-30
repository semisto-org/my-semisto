import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { useFormEditor, useSaveForm, type FormEditor, type FieldRefusal } from "../../api/registrationForm";
import { useAnnouncer } from "../../lib/announce";
import { Failure, initialFailure } from "../../ui/Failure";
import { useFocusAfterRender } from "../member/notebooksShared";
import { messageOf } from "../member/SharedProfile";
import { DocumentEditor } from "../messaging/RichEditor";
import { useFocusToArrival } from "../project/arrivalAnnouncement";

// L'éditeur du formulaire d'inscription publique d'un événement
// (/events/:eventId/registration-form), d'après la v1
// `schedule_entries/registration_forms/edit` et `_field_block`, inspiré de
// Tally : on écrit le formulaire tel qu'il sera lu. Le titre, le descriptif,
// les champs de base (fixes, seul le téléphone se règle), puis des blocs qu'on
// ajoute, réordonne, rend obligatoires ; le texte du bouton d'envoi, la page
// de remerciement, les infos pratiques de l'e-mail de confirmation, et
// l'ouverture au public.

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const targetClass = `inline-flex min-h-11 min-w-11 items-center justify-center gap-1.5 rounded-xl px-3 text-sm font-semibold no-underline aria-disabled:opacity-50 ${focus}`;
const lightClass = `${targetClass} text-prune ring-1 ring-inset ring-encre/15 hover:bg-survol-liste`;
const fullClass = `${targetClass} bg-encre px-5 text-white hover:bg-encre-douce`;
const cardClass = "rounded-3xl bg-white px-4 py-6 shadow-sm ring-1 ring-encre/10 sm:px-8";
const fieldClass = `mt-1 min-h-11 w-full rounded-xl border bg-white px-3 py-2 text-base text-encre ${focus}`;
const labelClass = "block text-sm font-medium text-encre-douce";

type Block = { cle: string; id?: string; kind: string; label: string; help: string; required: boolean; options: string };

let counter = 0;
const newKey = () => `b${++counter}`;

export function RegistrationForm() {
  const { eventId = "" } = useParams();
  const [params] = useSearchParams();
  const hubId = Number(params.get("hub")) || null;
  const query = useFormEditor(eventId, hubId);
  const d = query.data;
  const failure = initialFailure(query);
  const h1 = useRef<HTMLHeadingElement>(null);
  useFocusToArrival(d ? "formulaire" : failure ? "formulaire-echec" : null, h1);
  const notFound = query.error instanceof ApiError && (query.error.status === 404 || query.error.status === 403);
  // L'éditeur se monte une fois, sur la première lecture : il garde ensuite ses propres valeurs.
  const [first, setFirst] = useState<FormEditor | null>(null);
  useEffect(() => {
    if (d && !first) setFirst(d);
  }, [d, first]);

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
            className={`${targetClass} text-prune underline`}
            data-testid="form-builder-preview"
          >
            Voir le formulaire public
          </a>
        )}
      </div>
      {failure ? (
        notFound ? (
          <p className="m-0 text-encre-douce">Cet événement est introuvable, ou tu n'y as pas accès.</p>
        ) : (
          <Failure quoi="le formulaire d'inscription" query={query} testId="form-builder-echec" />
        )
      ) : !first ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : (
        <Editor d={first} eventId={eventId} hubId={hubId} />
      )}
    </div>
  );
}

const toBlock = (f: FormEditor["fields"][number]): Block => ({
  cle: newKey(),
  id: f.id,
  kind: f.kind,
  label: f.label,
  help: f.help,
  required: f.required,
  options: f.options.join("\n"),
});

function Editor({ d, eventId, hubId }: { d: FormEditor; eventId: string; hubId: number | null }) {
  const id = useId();
  const save = useSaveForm(eventId, hubId);
  const [announcement, announce] = useAnnouncer();
  const { lier: link, focus: focusOn } = useFocusAfterRender<string>();
  const [title, setTitle] = useState(d.title);
  const [phone, setPhone] = useState(d.phone_requirement);
  const [blocks, setBlocks] = useState<Block[]>(() => d.fields.map(toBlock));
  const [button, setButton] = useState(d.submit_label);
  const [titleThanks, setTitleThanks] = useState(d.thank_you_title);
  const [open, setOpen] = useState(d.enabled);
  const description = useRef(d.description_html);
  const messageThanks = useRef(d.thank_you_message_html);
  const infos = useRef(d.practical_info_html);
  const [refusal, setRefusal] = useState<FieldRefusal[]>([]);
  const [phoneRefusal, setPhoneRefusal] = useState<string | null>(null);
  const [alert, setAlert] = useState<{ texte: string; n: number } | null>(null);
  const alertRef = useRef<HTMLParagraphElement>(null);
  useEffect(() => {
    if (alert) alertRef.current?.focus();
  }, [alert]);

  const choice = (kind: string) => d.kinds.find((k) => k.value === kind)?.choice ?? false;
  const labelType = (kind: string) => d.kinds.find((k) => k.value === kind)?.label ?? kind;
  const full_ = blocks.length >= d.max_fields;

  const change = (key: string, patch: Partial<Block>) => {
    setBlocks((bs) => bs.map((b) => (b.cle === key ? { ...b, ...patch } : b)));
    setRefusal((r) => r.filter((x) => blocks[x.index]?.cle !== key || !(("label" in patch && x.attribute === "label") || ("options" in patch && x.attribute === "options"))));
  };
  const add = (kind: string) => {
    if (full_) return;
    const key = newKey();
    setBlocks((bs) => [...bs, { cle: key, kind, label: "", help: "", required: false, options: "" }]);
    setRefusal([]);
    focusOn(`label-${key}`);
  };
  const move = (key: string, direction: -1 | 1, action: "monter" | "descendre") => {
    const i = blocks.findIndex((b) => b.cle === key);
    const j = i + direction;
    if (i < 0 || j < 0 || j >= blocks.length) return;
    const next = [...blocks];
    [next[i], next[j]] = [next[j]!, next[i]!];
    setBlocks(next);
    setRefusal([]);
    focusOn(`${action}-${key}`);
    announce(`Champ déplacé en position ${j + 1} sur ${blocks.length}.`);
  };
  const remove = (key: string) => {
    const i = blocks.findIndex((b) => b.cle === key);
    const remainder = blocks.filter((b) => b.cle !== key);
    setBlocks(remainder);
    setRefusal([]);
    const neighbour = remainder[i] ?? remainder[i - 1];
    focusOn(neighbour ? `label-${neighbour.cle}` : "palette");
    announce("Champ retiré.");
  };

  // Les mêmes refus que le serveur, dits avant l'envoi.
  const check = (): FieldRefusal[] =>
    blocks.flatMap((b, index) => {
      const r: FieldRefusal[] = [];
      if (!b.label.trim()) r.push({ index, attribute: "label", message: "Écris la question de ce champ." });
      if (choice(b.kind) && !b.options.split("\n").some((o) => o.trim())) r.push({ index, attribute: "options", message: "Ajoute au moins une option, une par ligne." });
      return r;
    });

  // Le refus se dit toujours, même quand le champ fautif a déjà le focus
  // (Entrée dans une question vide) : sans ça, rien ne bougerait et rien ne parlerait.
  const report = (r: FieldRefusal[]) => {
    setRefusal(r);
    setPhoneRefusal(null);
    const first = r[0];
    if (!first) return;
    announce(`${r.length === 1 ? "1 champ" : `${r.length} champs`} à corriger : ${first.message}`);
    const block = blocks[first.index];
    if (block) focusOn(`${first.attribute}-${block.cle}`);
  };

  const reportPhone = (message: string) => {
    setRefusal([]);
    setPhoneRefusal(message);
    announce(`1 champ à corriger : ${message}`);
    focusOn("telephone");
  };

  const submit = (ev: FormEvent) => {
    ev.preventDefault();
    if (save.isPending) return;
    setAlert(null);
    const local = check();
    if (local.length) return report(local);
    save.mutate(
      {
        title: title,
        description: description.current,
        phone_requirement: phone,
        fields: blocks.map((b) => ({
          id: b.id,
          kind: b.kind,
          label: b.label,
          help: b.help,
          required: b.required,
          options: choice(b.kind) ? b.options.split("\n").map((o) => o.trim()).filter(Boolean) : [],
        })),
        submit_label: button,
        thank_you_title: titleThanks,
        thank_you_message: messageThanks.current,
        practical_info: infos.current,
        enabled: open,
      },
      {
        onSuccess: (r) => {
          setRefusal([]);
          setPhoneRefusal(null);
          // Les nouveaux blocs reçoivent leur id : un second enregistrement les garde.
          setBlocks((bs) => bs.map((b, i) => ({ ...b, id: r.registration_form.fields[i]?.id ?? b.id })));
          announce(r.notice);
        },
        onError: (e) => {
          const serverRefusal = e instanceof ApiError ? (e.details as { error?: { fields?: FieldRefusal[]; form_fields?: { attribute: string; message: string }[] } }).error : undefined;
          const fields = serverRefusal?.fields;
          const refusePhone = serverRefusal?.form_fields?.find((f) => f.attribute === "phone_requirement");
          if (fields && fields.length) report(fields);
          else if (refusePhone) reportPhone(refusePhone.message);
          else setAlert((a) => ({ texte: messageOf(e, "Le formulaire n'a pas pu être enregistré. Réessaie dans un instant."), n: (a?.n ?? 0) + 1 }));
        },
      },
    );
  };

  const refusalOf = (index: number, attribute: FieldRefusal["attribute"]) => refusal.find((r) => r.index === index && r.attribute === attribute);

  return (
    <form onSubmit={submit} noValidate className="flex flex-col gap-6" data-testid="form-builder">
      <p role="status" className={announcement ? "m-0 rounded-xl bg-tuile-lavande px-3 py-2 text-sm font-semibold text-prune" : "sr-only"} data-testid="form-builder-notice">
        {announcement}
      </p>
      {d.event.cancelled && <p className="m-0 rounded-xl bg-fond-vide px-3 py-2 text-sm text-encre-douce">Événement annulé : le formulaire reste fermé au public.</p>}

      <section className={cardClass} aria-label="Le formulaire">
        <p className="m-0 text-xs font-semibold uppercase tracking-[0.13em] text-ton-succes">Inscription</p>
        <label htmlFor={`${id}-titre`} className="sr-only">
          Titre du formulaire
        </label>
        <textarea
          id={`${id}-titre`}
          rows={2}
          value={title}
          maxLength={200}
          placeholder={d.placeholders.title}
          onChange={(e) => setTitle(e.target.value)}
          className={`mt-2 w-full resize-none rounded-lg border-0 bg-transparent p-1 font-sans text-[clamp(1.5rem,6vw,2.25rem)] font-semibold leading-tight text-encre placeholder:text-texte-discret ${focus}`}
          data-testid="form-builder-title"
        />
        <div className="mt-4">
          <span id={`${id}-desc-label`} className={labelClass}>
            Descriptif
          </span>
          <div className="mt-1">
            <DocumentEditor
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
              <BaseField key={n} nom={`${n} *`} />
            ))}
          </div>
          <BaseField nom="Adresse e-mail *" />
          <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-dashed border-encre/10 bg-fond-vide/50 px-4 py-3">
            <label htmlFor={`${id}-tel`} className="text-lg font-semibold text-encre-douce">
              Téléphone
            </label>
            <select
              id={`${id}-tel`}
              ref={link("telephone")}
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              aria-invalid={phoneRefusal ? true : undefined}
              aria-describedby={phoneRefusal ? `${id}-tel-refus` : undefined}
              className={`${fieldClass} mt-0 w-auto border-filet-champ`}
              data-testid="form-builder-phone"
            >
              {d.phone_requirements.map((p) => (
                <option key={p.value} value={p.value}>
                  {p.label}
                </option>
              ))}
            </select>
            {phoneRefusal && (
              <p id={`${id}-tel-refus`} className="m-0 w-full text-sm font-semibold text-alerte">
                {phoneRefusal}
              </p>
            )}
          </div>
        </div>

        <ol className="m-0 mt-3 flex list-none flex-col gap-3 p-0" aria-label="Champs personnalisés" data-testid="form-builder-fields">
          {blocks.map((b, i) => {
            const labelRefusal = refusalOf(i, "label");
            const optionRefusal = refusalOf(i, "options");
            const name = b.label.trim() || `champ ${i + 1}`;
            return (
              <li key={b.cle} className="min-w-0 rounded-2xl border border-encre/10 px-4 pb-4 pt-3 focus-within:border-prune" data-testid="form-builder-field">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <label className="flex items-center gap-2 text-xs text-texte-discret">
                    <span>Type de champ</span>
                    <select
                      value={b.kind}
                      onChange={(e) => change(b.cle, { kind: e.target.value })}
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
                      ref={link(`monter-${b.cle}`)}
                      type="button"
                      aria-label={`Monter « ${name} »`}
                      aria-disabled={i === 0 || undefined}
                      onClick={() => move(b.cle, -1, "monter")}
                      className={`${targetClass} text-texte-discret hover:bg-survol-liste`}
                    >
                      <span aria-hidden="true">↑</span>
                    </button>
                    <button
                      ref={link(`descendre-${b.cle}`)}
                      type="button"
                      aria-label={`Descendre « ${name} »`}
                      aria-disabled={i === blocks.length - 1 || undefined}
                      onClick={() => move(b.cle, 1, "descendre")}
                      className={`${targetClass} text-texte-discret hover:bg-survol-liste`}
                    >
                      <span aria-hidden="true">↓</span>
                    </button>
                    <button
                      type="button"
                      aria-label={`Retirer « ${name} »`}
                      onClick={() => remove(b.cle)}
                      className={`${targetClass} text-texte-discret hover:bg-tuile-rose hover:text-alerte`}
                      data-testid="form-builder-remove"
                    >
                      <span aria-hidden="true">✕</span>
                    </button>
                  </div>
                </div>
                <label htmlFor={`${id}-${b.cle}-label`} className="sr-only">
                  Question ({labelType(b.kind)})
                </label>
                <input
                  ref={link(`label-${b.cle}`)}
                  id={`${id}-${b.cle}-label`}
                  value={b.label}
                  maxLength={200}
                  placeholder="Ta question"
                  onChange={(e) => change(b.cle, { label: e.target.value })}
                  aria-invalid={labelRefusal ? true : undefined}
                  aria-describedby={labelRefusal ? `${id}-${b.cle}-label-erreur` : undefined}
                  className={`mt-2 min-h-11 w-full rounded-lg border bg-transparent px-2 text-lg font-semibold text-encre placeholder:text-texte-discret ${labelRefusal ? "border-alerte" : "border-transparent"} ${focus}`}
                  data-testid="form-builder-label"
                />
                {labelRefusal && (
                  <p id={`${id}-${b.cle}-label-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
                    {labelRefusal.message}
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
                  onChange={(e) => change(b.cle, { help: e.target.value })}
                  className={`mt-1 min-h-11 w-full rounded-lg border border-transparent bg-transparent px-2 text-sm text-texte-discret placeholder:text-texte-discret ${focus}`}
                />
                {choice(b.kind) && (
                  <div className="mt-2">
                    <label htmlFor={`${id}-${b.cle}-options`} className={labelClass}>
                      Options, une par ligne
                    </label>
                    <textarea
                      ref={link(`options-${b.cle}`)}
                      id={`${id}-${b.cle}-options`}
                      rows={3}
                      value={b.options}
                      onChange={(e) => change(b.cle, { options: e.target.value })}
                      aria-invalid={optionRefusal ? true : undefined}
                      aria-describedby={optionRefusal ? `${id}-${b.cle}-options-erreur` : undefined}
                      className={`${fieldClass} text-sm ${optionRefusal ? "border-alerte" : "border-filet-champ"}`}
                      data-testid="form-builder-options"
                    />
                    {optionRefusal && (
                      <p id={`${id}-${b.cle}-options-erreur`} className="m-0 mt-1 text-sm font-semibold text-alerte">
                        {optionRefusal.message}
                      </p>
                    )}
                  </div>
                )}
                <label className="mt-2 inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm text-encre-douce">
                  <input type="checkbox" checked={b.required} onChange={(e) => change(b.cle, { required: e.target.checked })} className="h-5 w-5" data-testid="form-builder-required" />
                  Obligatoire
                </label>
              </li>
            );
          })}
        </ol>

        <div className="mt-5 rounded-2xl bg-fond-vide px-4 py-4" data-testid="form-builder-palette">
          <h2 ref={link("palette")} tabIndex={-1} className="m-0 text-sm font-semibold text-encre-douce focus:outline-none" id={`${id}-palette`}>
            Ajouter un champ
          </h2>
          {full_ && <p className="m-0 mt-1 text-sm text-texte-discret">{`Le formulaire compte déjà ${d.max_fields} champs, le maximum.`}</p>}
          <div className="mt-2 flex flex-wrap gap-2" role="group" aria-labelledby={`${id}-palette`}>
            {d.kinds.map((k) => (
              <button
                key={k.value}
                type="button"
                aria-disabled={full_ || undefined}
                onClick={() => add(k.value)}
                className={`${targetClass} rounded-full bg-white font-normal text-encre ring-1 ring-inset ring-encre/10 hover:text-encre`}
                data-testid={`form-builder-add-${k.value}`}
              >
                <span aria-hidden="true">+</span> {k.label}
              </button>
            ))}
          </div>
        </div>

        <div className="mt-6">
          <label htmlFor={`${id}-bouton`} className={labelClass}>
            Texte du bouton d'envoi
          </label>
          <input id={`${id}-bouton`} value={button} maxLength={200} placeholder={d.placeholders.submit_label} onChange={(e) => setButton(e.target.value)} className={`${fieldClass} max-w-xs border-filet-champ`} />
        </div>
      </section>

      <section className={cardClass} aria-labelledby={`${id}-merci`} data-testid="form-builder-thanks">
        <h2 id={`${id}-merci`} className="m-0 text-lg font-semibold text-encre">
          Page de remerciement
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">Ce que la personne voit juste après s'être inscrite. Sans texte, un message chaleureux par défaut.</p>
        <div className="mt-4">
          <label htmlFor={`${id}-merci-titre`} className={labelClass}>
            Titre
          </label>
          <input id={`${id}-merci-titre`} value={titleThanks} maxLength={200} placeholder={d.placeholders.thank_you_title} onChange={(e) => setTitleThanks(e.target.value)} className={`${fieldClass} border-filet-champ`} />
        </div>
        <div className="mt-4">
          <span id={`${id}-merci-msg-label`} className={labelClass}>
            Message
          </span>
          <div className="mt-1">
            <DocumentEditor
              id={`${id}-merci-msg`}
              label="Message"
              labelledBy={`${id}-merci-msg-label`}
              placeholder={d.placeholders.thank_you_message}
              initial={d.thank_you_message_html}
              onChange={(h) => {
                messageThanks.current = h;
              }}
            />
          </div>
        </div>
      </section>

      <section className={cardClass} aria-labelledby={`${id}-email`} data-testid="form-builder-email">
        <h2 id={`${id}-email`} className="m-0 text-lg font-semibold text-encre">
          E-mail de confirmation
        </h2>
        <p className="m-0 mt-1 text-sm text-texte-discret">Envoyé à chaque inscription, avec la date, le lieu, l'itinéraire et un lien pour se désinscrire.</p>
        <div className="mt-4">
          <span id={`${id}-infos-label`} className={labelClass}>
            Infos pratiques
          </span>
          <div className="mt-1">
            <DocumentEditor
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

      {alert && (
        <p key={alert.n} ref={alertRef} tabIndex={-1} role="alert" className="m-0 text-sm font-semibold text-alerte focus:outline-none" data-testid="form-builder-error">
          {alert.texte}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-3 border-t border-encre/10 pt-5">
        <label className="inline-flex min-h-11 cursor-pointer items-center gap-2 text-sm font-medium text-encre-douce">
          <input type="checkbox" checked={open} onChange={(e) => setOpen(e.target.checked)} className="h-5 w-5" data-testid="form-builder-enabled" />
          Inscriptions ouvertes au public
        </label>
        <div className="ml-auto flex flex-wrap items-center gap-2">
          <a href={d.event.url} className={lightClass}>
            Annuler
          </a>
          <button type="submit" aria-disabled={save.isPending || undefined} className={fullClass} data-testid="form-builder-save">
            {save.isPending ? "Enregistrement…" : "Enregistrer"}
          </button>
        </div>
      </div>
    </form>
  );
}

function BaseField({ nom: name }: { nom: string }) {
  return (
    <div className="rounded-2xl border border-dashed border-encre/10 bg-fond-vide/50 px-4 py-3">
      <span className="text-lg font-semibold text-encre-douce">{name}</span>
      <span className="mt-0.5 block text-xs text-texte-discret">Champ de base, toujours demandé</span>
    </div>
  );
}
