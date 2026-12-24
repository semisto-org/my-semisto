import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router";
import { ApiError } from "../../api/client";
import { envoyerFichier, tailleLisible } from "../../api/envoiDirect";
import type { GenreAnnonce } from "../../api/myMarketplace";
import { useMarketplaceListingForm, useSaveListing, type ListingForm, type LocationKind } from "../../api/myMarketplaceListing";
import { useAlertText, useAnnouncer } from "../../lib/announce";
import { Breadcrumb } from "../../ui/Navigation";
import { EditeurDocument } from "../messagerie/EditeurRiche";

// Publish a listing, or correct one (one's own, or any of the hub's for an
// admin, who is not asked for the author's pledge), after the v1 form
// (app/views/my_semisto/marketplace/_form.html.erb): for which hub (when there
// are several), the kind, the title, the description, the photos, the price (in
// Semos, as a donation to Semisto, or both), the quantity, the place, and the
// forest garden pledge. The rules are the model's: the server answers with the
// field at fault, and the form says it there. Photos leave as soon as they are
// picked (direct upload); the listing only keeps them once it is saved.

const button =
  "inline-flex min-h-11 items-center justify-center rounded-full px-5 text-sm font-bold no-underline focus-visible:outline-2 focus-visible:outline-prune";
const card = "rounded-2xl border border-encre/10 bg-white p-5 shadow-sm";
const link = "inline-flex min-h-11 items-center font-bold text-prune underline-offset-2 hover:underline focus-visible:outline-2 focus-visible:outline-prune";
const input =
  "min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret focus-visible:outline-2 focus-visible:outline-prune aria-[invalid=true]:border-alerte";
const label = "text-sm font-bold text-encre";
const hint = "m-0 mt-0.5 text-xs text-texte-discret";
const fieldError = "m-0 mt-1 text-sm font-semibold text-ton-erreur";
const chip =
  "inline-flex min-h-11 cursor-pointer items-center rounded-full border border-encre/20 px-4 text-sm font-semibold text-encre-douce has-[:checked]:border-prune has-[:checked]:bg-tuile-lavande has-[:checked]:text-encre has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-prune";

// The fields the server can name, as the form calls them.
type Field =
  | "hub_id"
  | "kind"
  | "title"
  | "description"
  | "photos"
  | "base"
  | "price_semos"
  | "donation_euros"
  | "unit"
  | "stock"
  | "location_kind"
  | "location"
  | "forest_garden_pledge";
const ORDER: Field[] = ["hub_id", "kind", "title", "description", "photos", "base", "price_semos", "donation_euros", "unit", "stock", "location_kind", "location", "forest_garden_pledge"];

type Upload = { key: number; name: string; state: "sending" | "sent" | "failed"; signedId: string | null; progress: number };

export function MarketplaceListingForm() {
  const param = useParams().id;
  const id = param ? Number(param) : null;
  const form = useMarketplaceListingForm(id);
  const title = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    title.current?.focus();
  }, []);
  const heading = id ? "Modifier l'annonce" : "Publier une annonce";
  const edited = form.data?.listing;
  const notFound = form.error instanceof ApiError && form.error.status === 404;
  const notMember = form.error instanceof ApiError && form.error.code === "not_a_member";

  return (
    <div className="flex max-w-2xl flex-col gap-5 pb-10">
      <Breadcrumb
        items={
          id
            ? [{ libelle: "Marketplace", to: "/marketplace" }, { libelle: "Annonce", to: `/marketplace/${id}` }, { libelle: heading }]
            : [{ libelle: "Marketplace", to: "/marketplace" }, { libelle: heading }]
        }
      />
      <header className="flex flex-col gap-1">
        <h1 ref={title} tabIndex={-1} className="m-0 text-[clamp(2rem,6vw,2.6rem)] font-black leading-tight text-encre focus:outline-none">
          {heading}
        </h1>
        {edited && !edited.mine ? (
          <p className="m-0 text-encre-douce [overflow-wrap:anywhere]" data-testid="marketplace-form-admin">
            Proposée par <strong className="text-encre">{edited.author_name}</strong>. Tu la modifies en tant qu'admin.
          </p>
        ) : (
          <p className="m-0 text-encre-douce">Ton annonce est en ligne dès que tu la publies. La modération la relit ensuite.</p>
        )}
      </header>
      {form.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement du formulaire…
        </p>
      ) : notMember ? (
        <p className={`${card} m-0 text-encre-douce`}>La marketplace est réservée aux membres de l'association.</p>
      ) : notFound ? (
        <p className={`${card} m-0 text-encre-douce`} data-testid="marketplace-form-not-found">
          Cette annonce n'est pas la tienne, ou elle n'existe plus.
        </p>
      ) : form.isError || !form.data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le formulaire.</p>
          <button type="button" onClick={() => void form.refetch()} className={`${button} bg-encre text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <ListingFormBody id={id} d={form.data} />
      )}
    </div>
  );
}

function ListingFormBody({ id, d }: { id: number | null; d: ListingForm }) {
  const v = d.listing;
  const save = useSaveListing(id);
  const navigate = useNavigate();
  const [hubId, setHubId] = useState<number | null>(v?.hub_id ?? d.default_hub_id);
  // Comme la v1 (`/marketplace/new?kind=`) : un type de l'adresse choisit le type de départ.
  const [params] = useSearchParams();
  const kindDeLAdresse = d.kinds.find((k) => k.value === params.get("kind"))?.value;
  const [kind, setKind] = useState<GenreAnnonce>(v?.kind ?? kindDeLAdresse ?? "product");
  const [titleText, setTitleText] = useState(v?.title ?? "");
  const description = useRef(v?.description_html ?? "");
  const [priceSemos, setPriceSemos] = useState(v?.price_semos ?? "");
  const [donation, setDonation] = useState(v?.donation_euros ?? "");
  const [unit, setUnit] = useState(v?.unit ?? "");
  const [unlimited, setUnlimited] = useState(v?.unlimited ?? false);
  const [stock, setStock] = useState(v?.stock != null ? String(v.stock) : "1");
  const [locationKind, setLocationKind] = useState<LocationKind>(v?.location_kind ?? "pickup");
  const [place, setPlace] = useState(v?.location ?? "");
  // Like v1: the pledge is ticked again whenever the title or the kind changes.
  const [pledge, setPledge] = useState(false);
  const [removed, setRemoved] = useState<number[]>([]);
  const [uploads, setUploads] = useState<Upload[]>([]);
  const nextKey = useRef(1);
  const fileInput = useRef<HTMLInputElement>(null);

  // Each error line is a role=alert keyed on its field's own count (`keys`), so
  // a refusal repeated while the focus already sits on its field is read again,
  // and a photo refusal does not say again the errors still showing elsewhere.
  // `n` moves the focus; `focus` is false for a failed upload, said without
  // pulling the person away from what they type.
  const [errors, setErrors] = useState<{ fields: Partial<Record<Field, string>>; n: number; focus: boolean; keys: Partial<Record<Field, number>> }>({
    fields: {},
    n: 0,
    focus: false,
    keys: {},
  });
  const bump = (keys: Partial<Record<Field, number>>, fields: Field[]) => ({ ...keys, ...Object.fromEntries(fields.map((f) => [f, (keys[f] ?? 0) + 1])) });
  const [alert, setAlert, alertKey] = useAlertText();
  const [announcement, announce] = useAnnouncer();
  const refs = useRef<Partial<Record<Field | "alert", HTMLElement | null>>>({});
  const bind = (f: Field | "alert") => (el: HTMLElement | null) => {
    refs.current[f] = el;
  };

  // Focus moves once React has committed the refusal: to the first field at
  // fault in the form's order, or to the alert when no field is named.
  useEffect(() => {
    if (!errors.n || !errors.focus) return;
    const first = ORDER.find((f) => errors.fields[f]);
    (first ? refs.current[first] : refs.current.alert)?.focus();
  }, [errors.n]); // eslint-disable-line react-hooks/exhaustive-deps

  const refuse = (fields: Partial<Record<Field, string>>, message: string | null) => {
    setErrors((e) => ({ fields, n: e.n + 1, focus: true, keys: bump(e.keys, Object.keys(fields) as Field[]) }));
    setAlert(message);
  };
  // A photo problem: the other fields keep what the server said about them.
  const refusePhotos = (text: string, focus = true) =>
    setErrors((e) => ({ fields: { ...e.fields, photos: text }, n: e.n + 1, focus, keys: bump(e.keys, ["photos"]) }));

  const kept = (v?.photos ?? []).filter((p) => !removed.includes(p.id));
  const live = uploads.filter((u) => u.state !== "failed");
  const room = d.max_photos - kept.length - live.length;
  const sending = uploads.some((u) => u.state === "sending");
  const photoHint = `Jusqu'à ${d.max_photos} photos (JPEG, PNG, WebP ou HEIC, ${tailleLisible(d.max_photo_bytes)} au plus chacune).`;

  const pick = (files: File[]) => {
    const problems: string[] = [];
    let left = room;
    for (const file of files) {
      if (!d.photo_types.includes(file.type)) {
        problems.push(`${file.name} n'est pas une photo (JPEG, PNG, WebP ou HEIC).`);
        continue;
      }
      if (file.size > d.max_photo_bytes) {
        problems.push(`${file.name} dépasse ${tailleLisible(d.max_photo_bytes)}.`);
        continue;
      }
      if (left <= 0) {
        problems.push(`${d.max_photos} photos au plus : ${file.name} n'est pas ajoutée.`);
        continue;
      }
      left -= 1;
      const key = nextKey.current++;
      setUploads((u) => [...u, { key, name: file.name, state: "sending", signedId: null, progress: 0 }]);
      envoyerFichier(file, {
        hubId: null,
        usage: "marketplace_photo",
        progres: (fraction) => setUploads((u) => u.map((x) => (x.key === key ? { ...x, progress: fraction } : x))),
      })
        .then((signedId) => {
          setUploads((u) => u.map((x) => (x.key === key ? { ...x, state: "sent", signedId, progress: 1 } : x)));
          announce(`${file.name} est prête.`);
        })
        .catch(() => {
          setUploads((u) => u.map((x) => (x.key === key ? { ...x, state: "failed" } : x)));
          refusePhotos(`${file.name} n'a pas pu être envoyée. Réessaie.`, false);
        });
    }
    if (problems.length) refusePhotos(problems.join(" "));
    else if (errors.fields.photos) setErrors((e) => ({ ...e, fields: { ...e.fields, photos: undefined } }));
    if (fileInput.current) fileInput.current.value = "";
  };

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    if (sending) return refusePhotos("Attends la fin de l'envoi des photos.");
    setAlert(null);
    announce("");
    save.mutate(
      {
        ...(id ? {} : { hub_id: hubId }),
        kind,
        title: titleText,
        description: description.current,
        price_semos: priceSemos,
        donation_euros: donation,
        unit: kind === "rental" ? "" : unit,
        unlimited,
        stock: unlimited ? "" : stock,
        location_kind: locationKind,
        location: locationKind === "online" ? "" : place,
        forest_garden_pledge: pledge,
        photos: uploads.filter((u) => u.state === "sent" && u.signedId).map((u) => u.signedId!),
        remove_photo_ids: removed,
      },
      {
        onSuccess: (r) => void navigate(`/marketplace/${r.id}`, { state: { message: r.message } }),
        onError: (x) => {
          const body = x instanceof ApiError ? (x.details.error as { message?: string; fields?: Record<string, string[]> } | undefined) : undefined;
          if (x instanceof ApiError && x.code === "screen_only") return refuse({}, "La publication se fait depuis l'écran de My Semisto.");
          if (x instanceof ApiError && x.code === "invalid_signed_id")
            return refuse({ photos: "Une photo n'a pas été reconnue. Retire-la et envoie-la à nouveau." }, null);
          if (!(x instanceof ApiError) || x.status === 0 || x.status >= 500)
            return refuse({}, "L'annonce n'a pas pu être enregistrée. Vérifie ta connexion et réessaie.");
          const fields: Partial<Record<Field, string>> = {};
          for (const [name, messages] of Object.entries(body?.fields ?? {})) {
            if ((ORDER as string[]).includes(name)) fields[name as Field] = messages.join(" ");
          }
          // A refusal that names no field of the form is said in the alert.
          refuse(fields, Object.keys(fields).length ? null : (body?.message ?? "L'annonce a été refusée."));
        },
      },
    );
  };

  const err = (f: Field) => errors.fields[f] ?? null;
  const describe = (f: Field, ...hints: (string | false | undefined)[]) =>
    [...hints.filter(Boolean), err(f) ? `marketplace-error-${f}` : null].filter(Boolean).join(" ") || undefined;
  const errorLine = (f: Field) =>
    err(f) && (
      <p key={errors.keys[f]} id={`marketplace-error-${f}`} role="alert" className={fieldError}>
        {err(f)}
      </p>
    );

  return (
    <form noValidate onSubmit={submit} className={`${card} flex flex-col gap-6`} data-testid="marketplace-form">
      {alert && (
        <p key={alertKey} ref={bind("alert")} tabIndex={-1} role="alert" className="m-0 rounded-xl bg-tuile-rose px-4 py-3 text-sm font-semibold text-ton-erreur focus:outline-none">
          {alert}
        </p>
      )}

      {!id && d.hubs.length > 1 && (
        <div>
          <label htmlFor="marketplace-hub" className={label}>
            Pour
          </label>
          <select
            ref={bind("hub_id")}
            id="marketplace-hub"
            value={hubId ?? ""}
            onChange={(e) => setHubId(Number(e.target.value))}
            aria-invalid={!!err("hub_id") || undefined}
            aria-describedby={describe("hub_id")}
            className={`${input} mt-2`}
          >
            {d.hubs.map((h) => (
              <option key={h.id} value={h.id}>
                {h.name}
              </option>
            ))}
          </select>
          {errorLine("hub_id")}
        </div>
      )}

      <Fieldset legend="Type" describedBy={describe("kind")}>
        <div className="mt-2 flex flex-wrap gap-2">
          {d.kinds.map((k, i) => (
            <label key={k.value} className={chip}>
              <input
                ref={i === 0 ? bind("kind") : undefined}
                type="radio"
                name="kind"
                value={k.value}
                checked={kind === k.value}
                onChange={() => setKind(k.value)}
                className="sr-only"
              />
              {k.label}
            </label>
          ))}
        </div>
        {errorLine("kind")}
      </Fieldset>

      <div>
        <label htmlFor="marketplace-title" className={label}>
          Titre
        </label>
        <input
          ref={bind("title")}
          id="marketplace-title"
          type="text"
          maxLength={120}
          value={titleText}
          onChange={(e) => setTitleText(e.target.value)}
          placeholder="Ex. Confiture de cornouilles"
          aria-invalid={!!err("title") || undefined}
          aria-describedby={describe("title")}
          className={`${input} mt-2`}
        />
        {errorLine("title")}
      </div>

      <div>
        <span id="marketplace-description-label" className={label}>
          Description
        </span>
        <p id="marketplace-description-hint" className={hint}>
          Ce que c'est, comment c'est fait, ce qu'il faut savoir avant de le prendre.
        </p>
        <div className="mt-2">
          <EditeurDocument
            id="marketplace-description"
            label="Description"
            labelledBy="marketplace-description-label"
            describedBy={describe("description", "marketplace-description-hint")}
            invalid={!!err("description")}
            initial={v?.description_html ?? ""}
            onChange={(html) => {
              description.current = html;
            }}
          />
        </div>
        {errorLine("description")}
      </div>

      <Fieldset legend="Photos" describedBy={describe("photos", "marketplace-photos-hint")}>
        <p id="marketplace-photos-hint" className={hint}>
          {photoHint}
        </p>
        {(v?.photos.length ?? 0) > 0 && (
          <ul className="m-0 mt-3 flex list-none flex-wrap gap-3 p-0" data-testid="marketplace-existing-photos">
            {v!.photos.map((p, i) => (
              <li key={p.id} className="w-24">
                <img src={p.url} alt={`Photo ${i + 1} de l'annonce`} className={`h-24 w-24 rounded-lg border border-encre/10 object-cover ${removed.includes(p.id) ? "opacity-40" : ""}`} />
                <label className="flex min-h-11 items-center gap-2 text-xs text-encre-douce">
                  <input
                    type="checkbox"
                    aria-label={`Retirer la photo ${i + 1}`}
                    checked={removed.includes(p.id)}
                    onChange={(e) => setRemoved((r) => (e.target.checked ? [...r, p.id] : r.filter((x) => x !== p.id)))}
                    className="h-5 w-5 accent-prune"
                  />
                  <span aria-hidden="true">Retirer</span>
                </label>
              </li>
            ))}
          </ul>
        )}
        {uploads.length > 0 && (
          <ul className="m-0 mt-3 flex list-none flex-col gap-2 p-0" data-testid="marketplace-new-photos">
            {uploads.map((u) => (
              <li key={u.key} className="flex flex-wrap items-center gap-2 text-sm text-encre">
                <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">{u.name}</span>
                <span className="text-xs text-texte-discret">
                  {u.state === "sending" ? `Envoi… ${Math.round(u.progress * 100)} %` : u.state === "sent" ? "Prête" : "Échec"}
                </span>
                {u.state !== "sending" && (
                  <button
                    type="button"
                    aria-label={`Retirer ${u.name}`}
                    onClick={() => {
                      setUploads((all) => all.filter((x) => x.key !== u.key));
                      announce(`${u.name} est retirée.`);
                      fileInput.current?.focus();
                    }}
                    className="inline-flex min-h-11 items-center rounded-full px-3 text-xs font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
                  >
                    Retirer
                  </button>
                )}
              </li>
            ))}
          </ul>
        )}
        <label className="mt-3 block">
          <span className="sr-only">Ajouter des photos</span>
          <input
            ref={(el) => {
              fileInput.current = el;
              refs.current.photos = el;
            }}
            type="file"
            multiple
            accept={d.photo_types.join(",")}
            onChange={(e) => pick(Array.from(e.target.files ?? []))}
            aria-invalid={!!err("photos") || undefined}
            aria-describedby={describe("photos", "marketplace-photos-hint")}
            className="block min-h-11 w-full text-sm text-encre-douce file:mr-3 file:min-h-11 file:rounded-full file:border-0 file:bg-tuile-lavande file:px-4 file:text-sm file:font-bold file:text-prune"
            data-testid="marketplace-photos"
          />
        </label>
        {errorLine("photos")}
      </Fieldset>

      <Fieldset legend="Le prix" describedBy={describe("base", "marketplace-price-hint")}>
        <p id="marketplace-price-hint" className={hint}>
          En Semos, en don à Semisto, ou les deux au choix de la personne. Au moins l'un des deux.
        </p>
        {err("base") && (
          <p key={errors.keys.base} id="marketplace-error-base" ref={bind("base")} tabIndex={-1} role="alert" className={`${fieldError} focus:outline-none`}>
            {err("base")}
          </p>
        )}
        <div className="mt-3 grid gap-4 sm:grid-cols-2">
          <TextField id="marketplace-price-semos" text="En Semos" value={priceSemos} set={setPriceSemos} placeholder="Ex. 0,5" decimal error={err("price_semos")} bindRef={bind("price_semos")} describedBy={describe("price_semos")} errorLine={errorLine("price_semos")} />
          <TextField id="marketplace-donation" text="Ou en don à Semisto (€)" value={donation} set={setDonation} placeholder="Ex. 20" decimal error={err("donation_euros")} bindRef={bind("donation_euros")} describedBy={describe("donation_euros")} errorLine={errorLine("donation_euros")} />
        </div>
        {kind !== "rental" && (
          <div className="mt-4">
            <TextField
              id="marketplace-unit"
              text="Par"
              value={unit}
              set={setUnit}
              placeholder="Ex. le pot, le figuier, la séance"
              maxLength={40}
              error={err("unit")}
              bindRef={bind("unit")}
              describedBy={describe("unit", "marketplace-unit-hint")}
              errorLine={errorLine("unit")}
              hintText="Facultatif. Une location se compte toujours par journée."
            />
          </div>
        )}
      </Fieldset>

      <Fieldset legend="La quantité">
        <label className="mt-2 flex min-h-11 items-center gap-3 text-sm text-encre">
          <input type="checkbox" checked={unlimited} onChange={(e) => setUnlimited(e.target.checked)} className="h-5 w-5 flex-none accent-prune" />
          Quantité illimitée (un service, une formation…)
        </label>
        {!unlimited && (
          <div className="mt-2 max-w-48">
            <label htmlFor="marketplace-stock" className={label}>
              En stock
            </label>
            <input
              ref={bind("stock")}
              id="marketplace-stock"
              type="number"
              min={0}
              inputMode="numeric"
              value={stock}
              onChange={(e) => setStock(e.target.value)}
              aria-invalid={!!err("stock") || undefined}
              aria-describedby={describe("stock")}
              className={`${input} mt-2 tabular-nums`}
            />
            {errorLine("stock")}
          </div>
        )}
      </Fieldset>

      <Fieldset legend="Où" describedBy={describe("location_kind")}>
        <div className="mt-2 flex flex-wrap gap-2">
          {(
            [
              ["pickup", "Sur place"],
              ["online", "En visio"],
            ] as [LocationKind, string][]
          ).map(([value, text], i) => (
            <label key={value} className={chip}>
              <input
                ref={i === 0 ? bind("location_kind") : undefined}
                type="radio"
                name="location_kind"
                value={value}
                checked={locationKind === value}
                onChange={() => setLocationKind(value)}
                className="sr-only"
              />
              {text}
            </label>
          ))}
        </div>
        {errorLine("location_kind")}
        {locationKind !== "online" && (
          <div className="mt-3">
            <TextField id="marketplace-location" text="Commune" value={place} set={setPlace} placeholder="Ex. Yvoir" maxLength={80} error={err("location")} bindRef={bind("location")} describedBy={describe("location")} errorLine={errorLine("location")} />
          </div>
        )}
      </Fieldset>

      {(!v || v.mine) && (
        <div>
          <label className="flex min-h-11 items-start gap-3 text-sm font-semibold text-encre">
            <input
              ref={bind("forest_garden_pledge")}
              type="checkbox"
              checked={pledge}
              onChange={(e) => setPledge(e.target.checked)}
              aria-invalid={!!err("forest_garden_pledge") || undefined}
              aria-describedby={describe("forest_garden_pledge", "marketplace-pledge-hint")}
              className="mt-0.5 h-5 w-5 flex-none accent-prune"
            />
            <span>Mon annonce est en lien avec le jardin-forêt</span>
          </label>
          <p id="marketplace-pledge-hint" className={`${hint} pl-8`}>
            Oui : plants, graines, greffons, outils, récoltes et ce qu'on en fait, formations, design. Non : cours de djembé, psychanalyse,
            enceinte de douche. En cas de doute, la modération tranche.
          </p>
          {errorLine("forest_garden_pledge")}
        </div>
      )}

      <p role="status" className="sr-only" data-testid="marketplace-form-announce">
        {announcement}
      </p>
      <p role="status" className="sr-only" data-testid="marketplace-form-pending">
        {save.isPending ? "Enregistrement en cours…" : ""}
      </p>

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="submit"
          aria-disabled={save.isPending || sending || undefined}
          className={`${button} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          {save.isPending ? "Enregistrement…" : id ? "Enregistrer" : "Publier"}
        </button>
        <Link to={id ? `/marketplace/${id}` : "/marketplace"} className={link}>
          Annuler
        </Link>
      </div>
    </form>
  );
}

function Fieldset({ legend, describedBy, children }: { legend: string; describedBy?: string; children: ReactNode }) {
  return (
    <fieldset className="m-0 min-w-0 border-0 p-0" aria-describedby={describedBy}>
      <legend className={label}>{legend}</legend>
      {children}
    </fieldset>
  );
}

function TextField({
  id,
  text,
  value,
  set,
  placeholder,
  maxLength,
  decimal,
  error,
  bindRef,
  describedBy,
  errorLine,
  hintText,
}: {
  id: string;
  text: string;
  value: string;
  set: (v: string) => void;
  placeholder?: string;
  maxLength?: number;
  decimal?: boolean;
  error: string | null;
  bindRef: (el: HTMLElement | null) => void;
  describedBy?: string;
  errorLine: ReactNode;
  hintText?: string;
}) {
  return (
    <div className="min-w-0">
      <label htmlFor={id} className={label}>
        {text}
      </label>
      {hintText && (
        <p id={`${id}-hint`} className={hint}>
          {hintText}
        </p>
      )}
      <input
        ref={bindRef}
        id={id}
        type="text"
        inputMode={decimal ? "decimal" : undefined}
        autoComplete="off"
        maxLength={maxLength}
        value={value}
        onChange={(e) => set(e.target.value)}
        placeholder={placeholder}
        aria-invalid={!!error || undefined}
        aria-describedby={describedBy}
        className={`${input} mt-2`}
      />
      {errorLine}
    </div>
  );
}
