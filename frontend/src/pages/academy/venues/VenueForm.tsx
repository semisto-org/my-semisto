import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { locateAddress, useDeleteVenue, useSaveVenue, useVenue, useVenueTypes, type Point, type Venue, type VenueSheet, type PhotoWrite, type VenueType, type VenueWrite } from "../../../api/academyVenues";
import { ApiError } from "../../../api/client";
import { Button, classesButton, ButtonContent } from "../../../ui/Button";
import { CLASSES_FIELD as CLASSES_FIELD_CLASS, SegmentedControl, TextField } from "../../../ui/Fields";
import { Icon, type IconName } from "../../../ui/Icon";
import { ConfirmationModal } from "../../../ui/ConfirmationModal";
import { Breadcrumb } from "../../../ui/Navigation";
import { useToast } from "../../../ui/Feedback";
import { DocumentEditor } from "../../messaging/RichEditor";
import { card as cardClass, focus, useLens } from "../AcademyLayout";
import { useCriteria } from "./criteria";
import { NEEDS } from "./fit";
import { MAX_CAPTION, MAX_PHOTOS, PHOTO_TYPES, photoProblem, uploadPhoto } from "./photos";
import { PointMap } from "./PointMap";
import { Reserved } from "./Reserved";

// One form for everything about a venue, to add one or to correct it. Only
// the name is required: what is not known stays « Je ne sais pas ».

export function VenueForm() {
  const { id } = useParams();
  const allowed = useLens();
  const venue = useVenue(id ? Number(id) : null, allowed === true);
  const types = useVenueTypes(allowed === true && !id);
  const messages = { allowed, loading: "Chargement du lieu…", failure: "Impossible de charger le lieu." };
  return (
    <div className="flex min-w-0 max-w-page flex-col gap-4 md:gap-[22px]">
      {id ? (
        <Reserved<VenueSheet> {...messages} request={venue}>
          {(d) => <Form key={d.venue.id} venue={d.venue} types={d.types} attached={d.attached_sessions} />}
        </Reserved>
      ) : (
        <Reserved<VenueType[]> {...messages} request={types}>
          {(t) => <Form venue={null} types={t} attached={0} />}
        </Reserved>
      )}
    </div>
  );
}

const QUESTIONS = { room: "Salle au chaud", forest_garden: "Jardin-forêt à visiter", accommodation: "Dormir sur place", kitchen: "Cuisine équipée", transport: "Bus ou train à proximité" };
const HINTS = {
  room: "45 m², chauffée, projecteur et wifi",
  forest_garden: "Jeune jardin-forêt et verger",
  accommodation: "Gîte de 25 lits, camping d'avril à octobre",
  kitchen: "Cuisine professionnelle, à louer en plus",
  transport: "Bus depuis la gare, puis 10 min à pied",
};

const card = `${cardClass} px-[18px] py-[18px] md:px-6 md:py-[22px]`;
const title = "m-0 mb-3.5 text-[19px] font-black";
const label = "mb-1.5 block text-libelle font-black text-encre";
const area = `${CLASSES_FIELD_CLASS} !h-auto min-h-11 resize-y py-2.5 leading-snug`;

function Form({ venue, types, attached }: { venue: Venue | null; types: VenueType[]; attached: number }) {
  const uid = useId();
  const navigate = useNavigate();
  const toast = useToast();
  const c = useCriteria();
  const save = useSaveVenue(venue?.id ?? null);
  const back = c.to(venue ? `/${venue.id}` : "");

  const [text, setText] = useState({
    name: venue?.name ?? "",
    location_type: venue?.kind ?? "",
    website_url: venue?.website_url ?? "",
    booking_contact: venue?.booking_contact ?? "",
    pricing: venue?.pricing ?? "",
    country: venue?.country ?? "",
    capacity: venue?.capacity?.toString() ?? "",
    room_details: venue?.room_details ?? "",
    forest_garden_details: venue?.forest_garden_details ?? "",
    accommodation_details: venue?.accommodation_details ?? "",
    kitchen_details: venue?.kitchen_details ?? "",
    public_transport_details: venue?.public_transport_details ?? "",
  });
  const [facts, setFacts] = useState({
    has_room: venue?.has_room ?? null,
    has_forest_garden: venue?.has_forest_garden ?? null,
    has_accommodation: venue?.has_accommodation ?? null,
    has_kitchen: venue?.has_kitchen ?? null,
    has_public_transport: venue?.has_public_transport ?? null,
  });
  const [compatible, setCompatible] = useState(venue?.compatible_type_ids ?? []);
  const notes = useRef<string | null>(null);
  const place = usePlace(venue);
  const photos = usePhotos(venue);
  const [errors, setErrors] = useState<{ name?: string; capacity?: string }>({});
  const [refused, setRefused] = useState<string[]>([]);
  const summary = useRef<HTMLDivElement>(null);

  const field = (key: keyof typeof text) => ({ value: text[key], onChange: (e: { target: { value: string } }) => setText((t) => ({ ...t, [key]: e.target.value })) });

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending || photos.sending) return;
    const { capacity, ...words } = text;
    const seats = capacity.trim();
    const found = {
      name: words.name.trim() ? undefined : "Donne un nom au lieu.",
      capacity: /^\d*$/.test(seats) ? undefined : "Un nombre entier de places.",
    };
    setErrors(found);
    setRefused([]);
    const faulty = found.name ? "name" : found.capacity ? "capacity" : null;
    if (faulty) return document.getElementById(`${uid}-${faulty}`)?.focus();

    const body: VenueWrite = {
      ...facts,
      ...(Object.fromEntries(Object.entries(words).map(([key, value]) => [key, value.trim()])) as typeof words),
      capacity: seats ? Number(seats) : null,
      address: place.address.trim(),
      compatible_training_type_ids: compatible,
      photos: photos.toSave(),
      ...place.toSave(),
      ...(notes.current === null ? {} : { description: notes.current }),
    };
    save.mutate(body, {
      onSuccess: (id) => {
        toast(venue ? "Lieu enregistré." : `${body.name} est ajouté aux lieux.`, undefined, "venue");
        void navigate(c.to(`/${id}`));
      },
      onError: (error) => {
        const details = error instanceof ApiError ? (error.details as { error?: { messages?: string[] } } | undefined)?.error?.messages : undefined;
        const photo = error instanceof ApiError && ["too_large", "not_an_image", "too_many_photos"].includes(error.code ?? "");
        setRefused(details?.length ? details : [photo ? photoProblem(error) : "L'enregistrement n'a pas abouti. Ce que tu as saisi est gardé, réessaie."]);
        requestAnimationFrame(() => summary.current?.focus());
      },
    });
  };

  const buttons = (header: boolean) => (
    <>
      <Link to={back} className={`${classesButton("secondary", header)} max-md:!h-11`}>
        Annuler
      </Link>
      <button type="submit" form={`${uid}-form`} aria-disabled={save.isPending || photos.sending || undefined} className={`${classesButton("primary", header)} max-md:!h-11 aria-disabled:opacity-60`}>
        <ButtonContent variant="primary" enTete={header}>{photos.sending ? "Envoi des photos…" : save.isPending ? "Enregistrement…" : "Enregistrer"}</ButtonContent>
      </button>
    </>
  );

  const identity = (
    <section aria-labelledby={`${uid}-identity`} className={card}>
      <h2 id={`${uid}-identity`} className={title}>
        Le lieu
      </h2>
      <div className="grid gap-4 md:grid-cols-2">
        <TextField id={`${uid}-name`} label="Nom" required aria-required="true" autoComplete="off" erreur={errors.name} {...field("name")} />
        <TextField label="Type de lieu" placeholder="Ferme, tiers-lieu, jardin-forêt…" autoComplete="off" {...field("location_type")} />
        <TextField label="Pour réserver" placeholder="Un nom, un e-mail ou un numéro" autoComplete="off" {...field("booking_contact")} />
        <TextField label="Site web" type="url" inputMode="url" placeholder="https://…" {...field("website_url")} />
      </div>
      {types.length > 0 && (
        <div role="group" aria-labelledby={`${uid}-types`} className="mt-5">
          <p id={`${uid}-types`} className={`${label} mt-0`}>
            Convient pour
          </p>
          <div className="flex flex-wrap gap-2">
            {types.map((t) => {
              const on = compatible.includes(t.id);
              return (
                <button
                  key={t.id}
                  type="button"
                  aria-pressed={on}
                  onClick={() => setCompatible(on ? compatible.filter((x) => x !== t.id) : [...compatible, t.id])}
                  className={`min-h-11 rounded-full border px-4 text-left text-sm font-bold md:min-h-9 ${on ? "border-encre bg-encre text-white" : "border-encre/20 bg-white text-encre hover:bg-canevas"} ${focus} focus-visible:outline-offset-2`}
                >
                  {t.name}
                </button>
              );
            })}
          </div>
        </div>
      )}
    </section>
  );

  return (
    <>
      <header>
        <Breadcrumb items={[{ libelle: "Lieux", to: c.to() }, ...(venue ? [{ libelle: venue.name, to: back }, { libelle: "Modifier" }] : [{ libelle: "Nouveau lieu" }])]} />
        <div className="mt-1 flex flex-wrap items-end justify-between gap-3.5">
          <h1 className="m-0 min-w-0 text-[28px] font-black leading-[1.08] tracking-[-.02em] [overflow-wrap:anywhere] md:text-[44px]">{venue ? `Modifier ${venue.name}` : "Nouveau lieu"}</h1>
          <div data-page-actions="" className="flex gap-2 max-md:hidden">
            {buttons(true)}
          </div>
        </div>
      </header>
      <form id={`${uid}-form`} onSubmit={submit} noValidate aria-label={venue ? "Modifier le lieu" : "Nouveau lieu"} className="flex flex-col gap-4 md:gap-[22px]">
        {refused.length > 0 && (
          <div ref={summary} role="alert" tabIndex={-1} className={`rounded-carte bg-tuile-rose px-5 py-4 text-sm text-ton-erreur ${focus}`}>
            <p className="m-0 font-bold">Le lieu n'est pas enregistré.</p>
            {refused.map((m) => (
              <p key={m} className="m-0 mt-1">
                {m}
              </p>
            ))}
          </div>
        )}
        {!venue && identity}
        <Photos photos={photos} />
        <div className="flex flex-wrap items-start gap-4 md:gap-[22px]">
          <section aria-labelledby={`${uid}-facts`} className={`${card} min-w-0 flex-[1.3_1_440px] max-md:basis-full`}>
            <h2 id={`${uid}-facts`} className={title}>
              Pour aider à choisir
            </h2>
            <TextField id={`${uid}-capacity`} label="Places assises en salle" inputMode="numeric" autoComplete="off" erreur={errors.capacity} className="mb-3 max-w-[220px]" {...field("capacity")} />
            {NEEDS.map((n) => {
              const answer = facts[n.fact];
              return (
                <div key={n.key} className="border-t border-encre/8 py-2.5">
                  <div className="flex items-center justify-between gap-x-4 gap-y-2 max-md:flex-col max-md:items-start">
                    <strong className="text-[15px]">{QUESTIONS[n.key]}</strong>
                    <SegmentedControl
                      label={QUESTIONS[n.key]}
                      choix={[
                        { valeur: "yes", libelle: "Oui" },
                        { valeur: "no", libelle: "Non" },
                        { valeur: "unknown", libelle: "Je ne sais pas" },
                      ]}
                      valeur={answer === null ? "unknown" : answer ? "yes" : "no"}
                      onChange={(v) => setFacts({ ...facts, [n.fact]: v === "unknown" ? null : v === "yes" })}
                    />
                  </div>
                  {answer && (
                    <textarea rows={1} aria-label={`${QUESTIONS[n.key]} : précisions`} placeholder={HINTS[n.key]} className={`${area} mt-2`} {...field(n.details as keyof typeof text)} />
                  )}
                </div>
              );
            })}
          </section>
          <section aria-labelledby={`${uid}-place`} className={`${card} min-w-0 flex-[1_1_340px] max-md:basis-full`}>
            <h2 id={`${uid}-place`} className={title}>
              Adresse
            </h2>
            <TextField label="Rue et commune" value={place.address} onChange={(e) => place.setAddress(e.target.value)} placeholder="Rue des Tilleuls 1, 5530 Yvoir" autoComplete="off" />
            {place.point && <PointMap point={place.point} label={place.address} onMove={place.move} className="mt-3 h-[210px] rounded-menu" />}
            <p role="status" className="m-0 mt-2.5 text-[13px] text-texte-discret">
              {place.message}
            </p>
            <TextField label="Pays" autoComplete="country-name" className="mt-4 max-w-[220px]" {...field("country")} />
          </section>
        </div>
        {venue && identity}
        <section aria-labelledby={`${uid}-cost`} className={card}>
          <h2 id={`${uid}-cost`} className="m-0 text-[19px] font-black">
            Coût
          </h2>
          <p id={`${uid}-cost-hint`} className="m-0 mb-3 mt-0.5 text-sm text-texte-discret">
            Un tarif par ligne, le montant après les deux-points.
          </p>
          <textarea rows={4} aria-labelledby={`${uid}-cost`} aria-describedby={`${uid}-cost-hint`} placeholder={"Petite salle, un jour : 140 €\nCuisine : 110 €"} className={area} {...field("pricing")} />
        </section>
        <section aria-labelledby={`${uid}-day`} className={card}>
          <h2 id={`${uid}-day`} className="m-0 text-[19px] font-black">
            Le jour J
          </h2>
          <p id={`${uid}-day-hint`} className="m-0 mb-3 mt-0.5 text-sm text-texte-discret">
            Notes de l'équipe, visibles seulement par les organisateur·rices : la clé, le chauffage, où se garer.
          </p>
          <DocumentEditor
            id={`${uid}-notes`}
            label="Le jour J"
            labelledBy={`${uid}-day`}
            describedBy={`${uid}-day-hint`}
            initial={venue?.day_notes_html ?? ""}
            onChange={(html) => {
              notes.current = html.replace(/<(?!img)[^>]*>|&nbsp;|\s/g, "") ? html : "";
            }}
          />
        </section>
        <div className="flex flex-wrap items-center justify-between gap-3">
          {venue ? <Remove venue={venue} attached={attached} /> : <span />}
          <div className="flex gap-2">{buttons(false)}</div>
        </div>
      </form>
    </>
  );
}

// ── The address and its point ──────────────────────────────────────────────

const TYPING_PAUSE = 900;

function usePlace(venue: Venue | null) {
  const saved = venue?.address ?? "";
  const [address, setAddress] = useState(saved);
  // The point, the address it is the point of, and whether it is ours to send.
  const [at, setAt] = useState<{ point: Point | null; of: string | null; ours: boolean }>({ point: venue?.point ?? null, of: venue?.point ? saved : null, ours: false });
  const wanted = address.trim();
  const settled = wanted === at.of;

  useEffect(() => {
    if (!wanted || settled) return;
    const controller = new AbortController();
    const timer = window.setTimeout(() => {
      locateAddress(wanted, controller.signal).then(
        (point) => setAt({ point, of: wanted, ours: point !== null }),
        () => !controller.signal.aborted && setAt({ point: null, of: wanted, ours: false }),
      );
    }, TYPING_PAUSE);
    return () => {
      window.clearTimeout(timer);
      controller.abort();
    };
  }, [wanted, settled]);

  return {
    address,
    setAddress,
    point: wanted ? at.point : null,
    move: (point: Point) => setAt({ point, of: wanted, ours: true }),
    message: !wanted
      ? "Avec une adresse, le lieu apparaît sur la carte."
      : !settled
        ? "Recherche de l'adresse…"
        : at.point
          ? "Le point se place tout seul d'après l'adresse. Fais-le glisser si l'entrée est ailleurs."
          : "Cette adresse n'a pas été trouvée. Vérifie la rue et la commune.",
    // The server finds the point itself when none is sent.
    toSave: () => (settled && at.ours && at.point ? { latitude: at.point[0], longitude: at.point[1] } : {}),
  };
}

// ── The photos ─────────────────────────────────────────────────────────────

type Item = { key: string; id?: number; image?: string; file?: File; src: string; caption: string; problem?: string; progress?: number };

function usePhotos(venue: Venue | null) {
  const [items, setItems] = useState<Item[]>(() => (venue?.photos ?? []).map((p) => ({ key: `kept-${p.id}`, id: p.id, src: p.thumb_url, caption: p.caption })));
  const [removed, setRemoved] = useState<{ item: Item; at: number } | null>(null);
  const [full, setFull] = useState(false);
  const count = useRef(0);
  const urls = useRef<string[]>([]);
  // One photo at a time: a phone on 4G sends several badly.
  const queue = useRef<Promise<unknown>>(Promise.resolve());
  const leaving = useRef(new AbortController());

  useEffect(() => {
    const controller = new AbortController();
    leaving.current = controller;
    const made = urls.current;
    return () => {
      controller.abort();
      made.forEach((url) => URL.revokeObjectURL(url));
    };
  }, []);

  const change = (key: string, changes: Partial<Item>) => setItems((all) => all.map((p) => (p.key === key ? { ...p, ...changes } : p)));
  const send = (key: string, file: File) => {
    const { signal } = leaving.current;
    queue.current = queue.current.then(async () => {
      if (signal.aborted) return;
      try {
        change(key, { image: await uploadPhoto(file, (progress) => change(key, { progress }), signal), progress: undefined });
      } catch (error) {
        if (!signal.aborted) change(key, { problem: photoProblem(error), progress: undefined });
      }
    });
  };

  return {
    items,
    removed,
    full,
    sending: items.some((p) => !p.id && !p.image && !p.problem),
    add: (files: File[]) => {
      const pictures = files.filter((f) => f.type.startsWith("image/"));
      const room = MAX_PHOTOS - items.length;
      setFull(pictures.length > room);
      setRemoved(null);
      const added = pictures.slice(0, room).map((file) => {
        const src = URL.createObjectURL(file);
        urls.current.push(src);
        return { key: `new-${count.current++}`, file, src, caption: "", progress: 0 };
      });
      setItems([...items, ...added]);
      added.forEach((p) => send(p.key, p.file));
    },
    retry: (p: Item) => {
      if (!p.file) return;
      change(p.key, { problem: undefined, progress: 0 });
      send(p.key, p.file);
    },
    caption: (key: string, caption: string) => change(key, { caption }),
    forward: (at: number) => {
      const next = [...items];
      next.splice(at - 1, 0, ...next.splice(at, 1));
      setItems(next);
    },
    remove: (at: number) => {
      const item = items[at];
      if (!item) return;
      setRemoved({ item, at });
      setFull(false);
      setItems(items.filter((p) => p !== item));
    },
    undo: () => {
      if (removed) setItems([...items.slice(0, removed.at), removed.item, ...items.slice(removed.at)]);
      setRemoved(null);
    },
    toSave: () =>
      items.flatMap<PhotoWrite>((p) => (p.id ? [{ id: p.id, caption: p.caption.trim() }] : p.image ? [{ image: p.image, caption: p.caption.trim() }] : [])),
  };
}

function Photos({ photos }: { photos: ReturnType<typeof usePhotos> }) {
  const input = useRef<HTMLInputElement>(null);
  const addButton = useRef<HTMLButtonElement>(null);
  const [over, setOver] = useState(false);
  return (
    <section
      aria-label="Photos"
      className={`${card} ${over ? "outline-2 outline-offset-2 outline-prune" : ""}`}
      onDragOver={(e) => {
        if (!e.dataTransfer.types.includes("Files")) return;
        e.preventDefault();
        setOver(true);
      }}
      onDragLeave={(e) => !e.currentTarget.contains(e.relatedTarget as Node | null) && setOver(false)}
      onDrop={(e) => {
        e.preventDefault();
        setOver(false);
        photos.add([...e.dataTransfer.files]);
      }}
    >
      <h2 className="m-0 text-[19px] font-black">Photos</h2>
      <p className="m-0 mb-4 mt-1 text-sm text-texte-discret">Montre la salle, l'entrée et le terrain. La première photo sert de couverture.</p>
      <input
        ref={input}
        type="file"
        multiple
        accept={PHOTO_TYPES}
        className="sr-only"
        tabIndex={-1}
        aria-label="Choisir des photos"
        onChange={(e) => {
          const files = [...(e.target.files ?? [])];
          e.target.value = "";
          photos.add(files);
        }}
      />
      <ul className="m-0 grid list-none grid-cols-1 gap-x-4 gap-y-[18px] p-0 min-[480px]:grid-cols-[repeat(auto-fill,minmax(230px,1fr))]">
        {photos.items.map((p, i) => (
          <li key={p.key} data-testid="venue-photo">
            <div className="relative">
              <img src={p.src} alt={p.caption || `Photo ${i + 1}`} className={`block h-[200px] w-full rounded-menu object-cover md:h-40 ${p.image || p.id ? "" : "opacity-60"}`} />
              {i === 0 && <span className="absolute left-2 top-2 rounded-full bg-encre px-2.5 py-1 text-xs font-bold text-white">Couverture</span>}
              <div className="absolute bottom-2 right-2 flex gap-1.5">
                {i > 0 && <Round icon="chevronLeft" name={`Avancer la photo ${i + 1}`} onClick={() => photos.forward(i)} />}
                <Round
                  icon="trash"
                  name={`Retirer la photo ${i + 1}`}
                  onClick={() => {
                    photos.remove(i);
                    addButton.current?.focus({ preventScroll: true });
                  }}
                />
              </div>
              {p.progress !== undefined && !p.problem && (
                <span className="absolute bottom-2 left-2 rounded-full bg-white px-2.5 py-1 text-xs font-bold text-encre">Envoi… {Math.round(p.progress * 100)} %</span>
              )}
            </div>
            {p.problem && (
              <p role="alert" className="m-0 mt-2 text-[13px] font-bold text-alerte">
                {p.problem}{" "}
                <button type="button" onClick={() => photos.retry(p)} className={`min-h-8 underline ${focus}`}>
                  Renvoyer
                </button>
              </p>
            )}
            <label className="mt-2 block">
              <span className={label}>Légende</span>
              <textarea rows={2} maxLength={MAX_CAPTION} value={p.caption} onChange={(e) => photos.caption(p.key, e.target.value)} placeholder="Que voit-on ici ?" className={area} />
            </label>
          </li>
        ))}
        <li>
          <button
            ref={addButton}
            type="button"
            onClick={() => input.current?.click()}
            className={`flex min-h-40 w-full flex-col items-center justify-center gap-1.5 rounded-menu border-[1.5px] border-dashed border-filet-champ bg-fond-vide p-4 text-encre hover:bg-canevas ${focus}`}
          >
            <Icon name="camera" size={24} />
            <strong className="text-[15px]">Ajouter des photos</strong>
            <span className="text-[13px] text-texte-discret max-md:hidden">Glisse-les ici ou choisis-les</span>
          </button>
        </li>
      </ul>
      <p role="status" className={`m-0 text-sm ${photos.removed || photos.full ? "mt-4" : ""}`}>
        {photos.full ? (
          `${MAX_PHOTOS} photos au plus : les suivantes n'ont pas été ajoutées.`
        ) : photos.removed ? (
          <>
            Photo retirée.{" "}
            <button type="button" onClick={photos.undo} className={`min-h-8 font-bold text-prune underline ${focus}`}>
              Annuler
            </button>
          </>
        ) : null}
      </p>
    </section>
  );
}

function Round({ icon, name, onClick }: { icon: IconName; name: string; onClick: () => void }) {
  return (
    <button type="button" aria-label={name} onClick={onClick} className={`flex size-11 items-center justify-center rounded-full bg-white text-encre shadow-menu hover:bg-canevas md:size-9 ${focus} focus-visible:outline-offset-2`}>
      <Icon name={icon} size={16} />
    </button>
  );
}

// ── Deleting ───────────────────────────────────────────────────────────────

function Remove({ venue, attached }: { venue: Venue; attached: number }) {
  const [asking, setAsking] = useState(false);
  const [failed, setFailed] = useState(false);
  const button = useRef<HTMLButtonElement>(null);
  const remove = useDeleteVenue(venue.id);
  const navigate = useNavigate();
  const toast = useToast();
  const c = useCriteria();
  return (
    <>
      <Button ref={button} variant="danger" className="max-md:!h-11" onClick={() => setAsking(true)}>
        Supprimer ce lieu
      </Button>
      {asking && (
        <ConfirmationModal
          titre={`Supprimer « ${venue.name} » ?`}
          libelle="Supprimer"
          danger
          envoi={remove.isPending}
          onCancel={() => {
            setAsking(false);
            setFailed(false);
            button.current?.focus();
          }}
          onConfirm={() => {
            if (remove.isPending) return;
            setFailed(false);
            remove.mutate(undefined, {
              onSuccess: () => {
                toast(`${venue.name} est supprimé.`, undefined, "venue");
                void navigate(c.to("", ["venue", "compare"]));
              },
              onError: () => setFailed(true),
            });
          }}
        >
          <p className="m-0">
            {attached === 0
              ? "Aucune activité ne s'y tient."
              : attached === 1
                ? "1 activité s'y tient et perdra son lieu."
                : `${attached} activités s'y tiennent et perdront leur lieu.`}{" "}
            Ses photos et ses notes partent avec lui, sans retour possible.
          </p>
          {failed && (
            <p role="alert" className="mb-0 mt-3 font-bold text-alerte">
              La suppression n'a pas abouti. Réessaie.
            </p>
          )}
        </ConfirmationModal>
      )}
    </>
  );
}
