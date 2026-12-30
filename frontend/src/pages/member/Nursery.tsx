import { useDeferredValue, useMemo, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useNursery, type Nursery as NurseryData, type NurseryPlant, type NurserySection, type PlantStatus } from "../../api/nursery";
import { localDay } from "../../lib/dates";
import { Button } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { SearchInput, SegmentedControl } from "../../ui/Fields";
import { Failure, initialFailure } from "../../ui/Failure";
import { TextLink } from "../../ui/Navigation";
import { PageHeader } from "../../ui/PageHeader";
import { EmptyState, Skeleton, ToastProvider } from "../../ui/Feedback";
import { SearchSelect } from "../../ui/SearchSelect";
import { useFocusToArrival } from "../project/arrivalAnnouncement";
import { NurseryContact, NurseryRequestForm } from "./NurseryRequest";

// « Pépinière » (Michael, 2026-12-24): the plants the nursery offers, how to
// reach it, and a request sent by e-mail. A plant is ticked in the list and
// joins the request; nothing is reserved or paid here.

const BREADCRUMB = [{ libelle: "Pépinière" }];
const COLUMN = "flex max-w-page flex-col gap-sections pb-10";

const longDate = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(localDay(iso));

const fold = (text: string) =>
  text
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .replace(/[’‘]/g, "'")
    .toLowerCase();

// The line that travels in the request, and what identifies a plant in it.
const plantLabel = (p: NurseryPlant) => [p.name, p.variety].filter(Boolean).join(", ") + (p.status === "growing" ? " (en production)" : "");

const count = (sections: NurserySection[]) => sections.reduce((n, s) => n + s.plants.length, 0);

export function Nursery() {
  const nursery = useNursery();
  const title = useRef<HTMLHeadingElement>(null);
  const refusal = nursery.error instanceof ApiError ? nursery.error : null;
  const failed = initialFailure(nursery);
  useFocusToArrival(nursery.data ? "nursery" : failed ? "refusal" : null, title);

  if (nursery.data?.list)
    return (
      <ToastProvider>
        <PlantListPage data={nursery.data} list={nursery.data.list} title={title} />
      </ToastProvider>
    );

  return (
    <div className={COLUMN} data-testid="nursery">
      <PageHeader title="Pépinière" titleRef={title} breadcrumb={BREADCRUMB} />
      <Card>
        {nursery.data ? (
          <EmptyState titre="Pas encore de liste" phrase="La pépinière prépare sa liste de plants. Reviens bientôt." />
        ) : refusal?.status === 404 ? (
          <p className="m-0">Ton compte n'a pas de fiche membre : cette page n'a rien à te montrer.</p>
        ) : refusal?.code === "not_in_good_standing" ? (
          <p className="m-0" data-testid="nursery-members-only">
            La pépinière est ouverte aux membres de l'association en ordre de cotisation. <TextLink to="/member/membership">Voir mon adhésion</TextLink>
          </p>
        ) : failed ? (
          <Failure quoi="la pépinière" query={nursery} />
        ) : (
          <Skeleton lignes={6} label="Chargement de la pépinière" />
        )}
      </Card>
    </div>
  );
}

function PlantListPage({ data, list, title }: { data: NurseryData; list: NonNullable<NurseryData["list"]>; title: React.RefObject<HTMLHeadingElement | null> }) {
  const [status, setStatus] = useState<PlantStatus>("available");
  const [category, setCategory] = useState("");
  const [text, setText] = useState("");
  const query = useDeferredValue(text.trim());
  // The request: plant label to the number wanted, in the order they were ticked.
  const [chosen, setChosen] = useState<ReadonlyMap<string, number>>(new Map());
  const form = useRef<HTMLElement>(null);

  const byStatus = useMemo(() => {
    const words = fold(query).split(/\s+/).filter(Boolean);
    const matching = (wanted: PlantStatus) =>
      list.sections
        .filter((s) => !category || s.name === category)
        .map((s) => ({
          ...s,
          plants: s.plants.filter((p) => {
            if (p.status !== wanted) return false;
            const haystack = fold([p.name, p.variety, p.latin, p.note, s.name].join(" "));
            return words.every((w) => haystack.includes(w));
          }),
        }))
        .filter((s) => s.plants.length > 0);
    return { available: matching("available"), growing: matching("growing") };
  }, [list, category, query]);
  const sections = byStatus[status];
  const totals = { available: count(byStatus.available), growing: count(byStatus.growing) };
  const other: PlantStatus = status === "available" ? "growing" : "available";

  const toggle = (label: string) =>
    setChosen((current) => {
      const next = new Map(current);
      if (!next.delete(label)) next.set(label, 1);
      return next;
    });
  const setQuantity = (label: string, quantity: number) => setChosen((current) => new Map(current).set(label, quantity));
  const goToForm = () => {
    form.current?.scrollIntoView({ block: "start" });
    form.current?.focus({ preventScroll: true });
  };
  const resetFilters = () => {
    setText("");
    setCategory("");
  };

  return (
    <div className={COLUMN} data-testid="nursery">
      <PageHeader
        title="Pépinière"
        titleRef={title}
        breadcrumb={BREADCRUMB}
        lead="Coche les plants qui t'intéressent et envoie ta demande : la pépinière te confirme ce qui est disponible, le prix et le retrait."
        meta={`${list.name} · liste du ${longDate(list.published_on)}, les quantités ont pu changer depuis`}
      />
      <div className="grid items-start gap-sections lg:grid-cols-[minmax(0,1fr)_340px]">
        <div className="flex min-w-0 flex-col gap-4">
          <div className="flex flex-wrap items-center gap-3" data-testid="nursery-filters">
            <SegmentedControl
              label="Disponibilité"
              choix={[
                { valeur: "available", libelle: `Disponibles · ${totals.available}`, ariaLabel: `Disponibles, ${totals.available}` },
                { valeur: "growing", libelle: `En production · ${totals.growing}`, ariaLabel: `En production, ${totals.growing}` },
              ]}
              valeur={status}
              onChange={setStatus}
            />
            <SearchInput label="Chercher un plant" placeholder="Chercher un plant" value={text} onChange={(e) => setText(e.target.value)} className="w-full sm:w-auto sm:min-w-44 sm:flex-1" />
            <SearchSelect
              etiquette="Catégorie"
              options={[{ valeur: "", libelle: "Toutes les catégories" }, ...list.sections.map((s) => ({ valeur: s.name, libelle: s.name }))]}
              valeur={category}
              onChoose={setCategory}
              className="w-full sm:w-[230px]"
            />
          </div>
          <p role="status" className="sr-only">
            {totals[status] <= 1 ? `${totals[status]} plant` : `${totals[status]} plants`}
          </p>
          {sections.map((s) => (
            <PlantSection key={s.name} section={s} chosen={chosen} toggle={toggle} />
          ))}
          {sections.length === 0 && (
            <Card>
              <EmptyState
                titre="Aucun plant ici"
                phrase={totals[other] > 0 ? `Il y en a ${totals[other]} ${other === "growing" ? "en production" : "parmi les disponibles"}.` : "Essaie un autre mot, ou écris à la pépinière : elle a peut-être ce que tu cherches."}
                action={totals[other] > 0 ? { libelle: other === "growing" ? "Voir en production" : "Voir les disponibles", onClick: () => setStatus(other) } : { libelle: "Tout afficher", onClick: resetFilters }}
              />
            </Card>
          )}
          {/* On a phone the request sits below the whole list: this bar, which stops where the list stops, is the way to it. */}
          <div className="sticky bottom-[calc(5rem+env(safe-area-inset-bottom))] z-[5] flex items-center justify-between gap-3 rounded-full bg-white py-2 pl-5 pr-2 shadow-toast lg:hidden" data-testid="nursery-bar">
            <span className="text-courant font-bold text-encre">{chosen.size === 0 ? "Une question ?" : chosen.size === 1 ? "1 plant choisi" : `${chosen.size} plants choisis`}</span>
            <Button variant="primary" onClick={goToForm}>
              {chosen.size === 0 ? "Écrire" : "Ma demande"}
            </Button>
          </div>
        </div>
        <aside aria-label="Contacter la pépinière" className="flex min-w-0 flex-col gap-4 lg:sticky lg:top-8 lg:max-h-[calc(100vh-7rem)] lg:-mx-4 lg:overflow-y-auto lg:px-4 lg:pb-5">
          {data.contact && <NurseryContact contact={data.contact} />}
          <NurseryRequestForm ref={form} chosen={chosen} remove={toggle} setQuantity={setQuantity} clear={() => setChosen(new Map())} replyTo={data.reply_to} />
        </aside>
      </div>
    </div>
  );
}

function PlantSection({ section, chosen, toggle }: { section: NurserySection; chosen: ReadonlyMap<string, number>; toggle: (label: string) => void }) {
  return (
    <Card titre={section.name} compteur={section.plants.length} data-testid="nursery-section">
      {section.price_note && <p className="-mt-2 mb-2 text-secondaire text-texte-discret">{section.price_note}</p>}
      <ul className="m-0 list-none divide-y divide-encre/7 p-0">
        {section.plants.map((p, i) => (
          <PlantRow key={`${plantLabel(p)}-${i}`} plant={p} checked={chosen.has(plantLabel(p))} toggle={() => toggle(plantLabel(p))} />
        ))}
      </ul>
    </Card>
  );
}

function PlantRow({ plant, checked, toggle }: { plant: NurseryPlant; checked: boolean; toggle: () => void }) {
  return (
    <li>
      <label className="-mx-2 flex min-h-11 cursor-pointer items-center gap-3 rounded-champ px-2 py-2 hover:bg-survol-liste">
        <input type="checkbox" checked={checked} onChange={toggle} className="h-5 w-5 flex-none accent-prune focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune" />
        <span className="min-w-0 flex-1 [overflow-wrap:anywhere]">
          <span className="block text-courant text-encre">
            <span className="font-bold">{plant.name}</span>
            {plant.variety && <span> · {plant.variety}</span>}
          </span>
          {(plant.latin || plant.note) && (
            <span className="block text-secondaire text-texte-discret">
              {plant.latin && <i>{plant.latin}</i>}
              {plant.latin && plant.note && " · "}
              {plant.note}
            </span>
          )}
        </span>
        {plant.quantity !== undefined && <span className="flex-none text-secondaire tabular-nums text-encre-douce">{plant.quantity} en stock</span>}
      </label>
    </li>
  );
}
