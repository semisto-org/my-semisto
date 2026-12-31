import { useState, type ReactNode } from "react";
import { AgendaEvent } from "../ui/AgendaEvent";
import { ContextualHelp } from "../ui/ContextualHelp";
import { ConfirmationOnline } from "../ui/InlineConfirmation";
import { Failure } from "../ui/Failure";
import { Empty } from "../ui/Empty";
import { Icon, ICON_NAMES } from "../ui/Icon";
import { ConfirmationModal } from "../ui/ConfirmationModal";
import { RatioHours } from "../ui/HoursRatio";
import { SideDrawer } from "../ui/Drawer";
import { Avatar, AvatarStack } from "../ui/Avatar";
import { OrganisationLogo } from "../ui/OrganisationLogo";
import { Button, IconButton, PageHeaderActions } from "../ui/Button";
import { Card, HighlightCard, StatTile } from "../ui/Card";
import { FilterChips, SearchInput, SegmentedControl, Switch, TextField } from "../ui/Fields";
import { Chip, CountBadge, Dot } from "../ui/Chip";
import { Breadcrumb, DataTable, SectionTabs, Tabs, TextLink } from "../ui/Navigation";
import { PoleChip, POLES, type Pole } from "../ui/PoleChip";
import { EmptyState, Skeleton, ToastProvider, ToastVisible, useToast } from "../ui/Feedback";
import { UpdateCard } from "../app/UpdateNotice";
import { SearchSelect } from "../ui/SearchSelect";
import { useHubAdmin } from "./hub/SettingsLayout";
import { useLiveTokens, type LiveTokens } from "./designSystem/liveTokens";

// La page « Design system » (DESIGN.md) : les jetons tels que le navigateur les
// applique en ce moment (lus dans app.css, jamais recopiés) et les vraies pièces
// de `frontend/src/ui`, importées telles quelles. Changer un jeton ou une pièce
// le change ici ET dans tout l'écran qui s'en sert : c'est la page où l'on
// demande une retouche. Chaque pièce dit son fichier. Réservée aux admins du hub.

const SECTIONS = [
  ["couleurs", "Couleurs"],
  ["poles", "Pôles"],
  ["typographie", "Typographie"],
  ["espacements", "Espacements et largeurs"],
  ["rayons", "Rayons"],
  ["ombres", "Ombres"],
  ["icones", "Icônes"],
  ["boutons", "Boutons"],
  ["pastilles", "Pastilles"],
  ["avatars", "Avatars"],
  ["cartes", "Cartes et tuiles"],
  ["formulaires", "Formulaires"],
  ["navigation", "Listes et navigation"],
  ["retours", "Retours et états"],
  ["agenda", "Agenda"],
  ["tiroir", "Tiroir et confirmation"],
] as const;
type IdSection = (typeof SECTIONS)[number][0];

function Section({ id, title: title, description, children }: { id: IdSection; title: string; description?: string; children: ReactNode }) {
  const number = String(SECTIONS.findIndex(([s]) => s === id) + 1).padStart(2, "0");
  return (
    <section id={id} aria-labelledby={`${id}-titre`} className="scroll-mt-6 rounded-carte bg-white px-6 py-[22px] shadow-carte-douce">
      <h2 id={`${id}-titre`} className="m-0 mb-1 flex items-baseline gap-2.5 text-h2 font-black text-encre">
        <span className="text-xs font-black tracking-[.08em] text-texte-discret">{number}</span>
        {title}
      </h2>
      {description && <p className="m-0 mb-4 text-bouton text-texte-discret">{description}</p>}
      <div className="flex flex-wrap items-start gap-6">{children}</div>
    </section>
  );
}

// Le fichier de chaque pièce, d'après le premier mot de son nom : c'est lui
// qu'on retouche pour changer la pièce partout.
const FILES: Record<string, string> = {
  Button: "Button.tsx",
  IconButton: "Button.tsx",
  PageHeaderActions: "Button.tsx",
  TextLink: "Navigation.tsx",
  Breadcrumb: "Navigation.tsx",
  Tabs: "Navigation.tsx",
  SectionTabs: "Navigation.tsx",
  DataTable: "Navigation.tsx",
  Chip: "Chip.tsx",
  CountBadge: "Chip.tsx",
  Dot: "Chip.tsx",
  PoleChip: "PoleChip.tsx",
  Avatar: "Avatar.tsx",
  AvatarStack: "Avatar.tsx",
  OrganisationLogo: "OrganisationLogo.tsx",
  Card: "Card.tsx",
  StatTile: "Card.tsx",
  HighlightCard: "Card.tsx",
  TextField: "Fields.tsx",
  SearchInput: "Fields.tsx",
  Switch: "Fields.tsx",
  SegmentedControl: "Fields.tsx",
  FilterChips: "Fields.tsx",
  SearchSelect: "SearchSelect.tsx",
  Toast: "Feedback.tsx",
  EmptyState: "Feedback.tsx",
  Skeleton: "Feedback.tsx",
  Empty: "Empty.tsx",
  Echec: "Failure.tsx",
  AideContextuelle: "ContextualHelp.tsx",
  ConfirmationEnLigne: "InlineConfirmation.tsx",
  RatioHeures: "HoursRatio.tsx",
  AgendaEvent: "AgendaEvent.tsx",
  Tiroir: "Drawer.tsx",
  ModaleConfirmation: "ConfirmationModal.tsx",
  Icon: "Icon.tsx",
};

function RecordItem({ name: name, note, wide = false, children }: { name: string; note?: string; wide?: boolean; children: ReactNode }) {
  const file = FILES[name.split(/[\s,]/)[0] ?? ""];
  return (
    <div className={`flex flex-col items-start gap-2 ${wide ? "" : "max-w-[300px]"}`} data-piece={name}>
      {children}
      <code className="rounded-md bg-survol-liste px-1.5 py-0.5 text-sur-titre font-semibold text-prune">{name}</code>
      {file && <small className="text-pastille text-texte-discret">ui/{file}</small>}
      {note && <small className="text-pastille text-texte-discret">{note}</small>}
    </div>
  );
}

const PENCIL = (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round">
    <path d="M12 20h9" />
    <path d="M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4z" />
  </svg>
);
const AGENDA = (
  <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round">
    <rect x="3" y="4" width="18" height="17" rx="2" />
    <path d="M16 2v4M8 2v4M3 10h18" />
  </svg>
);

// La valeur d'un jeton, lue en direct. Vide : le jeton n'existe plus dans app.css.
function Value({ v }: { v: string }) {
  return v ? <code className="text-sur-titre text-texte-discret">{v}</code> : <small className="text-pastille font-bold text-alerte">non défini</small>;
}

type Token = [name: string, role: string];

// Un nuancier : la pastille du jeton, son nom, sa valeur lue en direct, son rôle.
function Palette({ title: title, tokens, live }: { title: string; tokens: Token[]; live: LiveTokens }) {
  return (
    <div className="flex flex-col gap-2">
      <h3 className="m-0 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret">{title}</h3>
      <ul className="m-0 grid list-none grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3 p-0">
        {tokens.map(([j, role]) => (
          <li key={j} className="flex flex-col gap-1" data-token={`color-${j}`}>
            <span className="block h-12 rounded-champ ring-1 ring-encre/12" style={{ background: `var(--color-${j})` }} />
            <code className="text-sur-titre font-semibold text-encre">{j}</code>
            <Value v={live.value("color", j)} />
            <small className="text-pastille leading-snug text-texte-discret">{role}</small>
          </li>
        ))}
      </ul>
    </div>
  );
}

const PRIMARY: Token[] = [
  ["encre", "Titres, texte fort, bouton principal, carte sombre, toast."],
  ["prune", "La marque : segment actif, icônes, liens, focus sur fond clair."],
  ["bourgeon", "L'accent unique : pastille flèche, focus sur encre. Jamais en fond."],
];
const SECONDARY: Token[] = [
  ["vert-action", "Gestes de création et de connexion, interrupteur actif."],
  ["vert-action-fort", "Survol du vert action."],
  ["alerte", "Le seul rouge fort : compteurs, danger, erreur."],
  ["point-miel", "Le point « quelque chose approche », la barre d'aujourd'hui."],
];
const NEUTRAL: Token[] = [
  ["encre-douce", "Pastilles neutres, légendes sur tuile, survol de l'encre."],
  ["texte-discret", "Métadonnées, descriptions, en-têtes de tableau."],
  ["texte-sur-encre", "Sur-titres et légendes sur fond encre."],
  ["canevas", "Le fond de page."],
  ["halo-lilas", "Halo du fond, en haut à droite."],
  ["halo-peche", "Halo du fond, en haut à gauche."],
  ["surface", "Cartes, champs, boutons secondaires."],
  ["fond-vide", "État vide, en-tête et pied de tableau."],
  ["survol-liste", "Ligne active d'un menu."],
  ["filet-champ", "Contour des champs."],
  ["piste-switch", "Piste d'un interrupteur inactif."],
  ["encre-editoriale", "Titres serif des contenus éditoriaux."],
];
const TILES: Token[] = [
  ["tuile-lavande", "Tuile 1, pastille neutre."],
  ["tuile-ble", "Tuile 2, attention."],
  ["tuile-rose", "Tuile 3, erreur."],
  ["tuile-pousse", "Tuile 4, succès."],
  ["terre", "Congés et saisons."],
  ["ton-succes", "Texte sur la tuile pousse."],
  ["ton-attention", "Texte sur la tuile blé."],
  ["ton-erreur", "Texte sur la tuile rose."],
];
const DATA: Token[] = [
  ["data-revenues", "Recettes dans un graphique."],
  ["data-expenses", "Dépenses dans un graphique."],
  ["data-planned", "Le prévu dans un graphique."],
];
const AVATARS: Token[] = Array.from({ length: 7 }, (_, i) => [`avatar-${i + 1}`, "Couleur de personne, sous des initiales blanches."] as Token);

const DESCRIBED = new Set([...PRIMARY, ...SECONDARY, ...NEUTRAL, ...TILES, ...DATA, ...AVATARS].map(([n]) => n));

function Colors({ live }: { live: LiveTokens }) {
  const other = live.names("color").filter((n) => !DESCRIBED.has(n) && !n.startsWith("pole-"));
  return (
    <div className="flex w-full flex-col gap-6">
      <Palette title="Primaires" tokens={PRIMARY} live={live} />
      <Palette title="Secondaires" tokens={SECONDARY} live={live} />
      <Palette title="Neutres" tokens={NEUTRAL} live={live} />
      <Palette title="Tuiles et tons" tokens={TILES} live={live} />
      <Palette title="Données" tokens={DATA} live={live} />
      <Palette title="Avatars" tokens={AVATARS} live={live} />
      {other.length > 0 && (
        <details className="rounded-champ bg-fond-vide px-4 py-3">
          <summary className="cursor-pointer text-courant font-bold text-encre">
            Autres couleurs définies dans app.css ({other.length}) : anciens jetons et couleurs d'un seul écran
          </summary>
          <p className="mb-3 mt-2 text-secondaire text-texte-discret">Un nouveau code ne les écrit plus ; la table « Anciens jetons » de DESIGN.md dit par quoi les remplacer.</p>
          <ul className="m-0 grid list-none grid-cols-[repeat(auto-fill,minmax(150px,1fr))] gap-3 p-0">
            {other.map((j) => (
              <li key={j} className="flex items-center gap-2">
                <span className="block h-6 w-6 shrink-0 rounded-icone ring-1 ring-encre/12" style={{ background: `var(--color-${j})` }} />
                <span className="flex min-w-0 flex-col">
                  <code className="truncate text-sur-titre font-semibold text-encre">{j}</code>
                  <Value v={live.value("color", j)} />
                </span>
              </li>
            ))}
          </ul>
        </details>
      )}
    </div>
  );
}

function Poles({ live }: { live: LiveTokens }) {
  return (
    <ul className="m-0 flex w-full list-none flex-col gap-3 p-0">
      {(Object.keys(POLES) as Pole[]).map((p) => (
        <li key={p} className="grid grid-cols-1 items-center gap-3 md:grid-cols-[150px_150px_160px_1fr]" data-pole={p}>
          <PoleChip pole={p} />
          <span className="rounded-ligne px-2.5 py-1 text-secondaire font-bold" style={{ background: `var(--color-pole-${p}-teinte)`, color: `var(--color-pole-${p}-texte)`, boxShadow: `inset 3px 0 0 var(--color-pole-${p}-fort)` }}>
            Atelier greffe
          </span>
          <span aria-hidden="true" className="block h-2 w-40 rounded-full" style={{ background: `var(--color-pole-${p}-fort)` }} />
          <span className="flex flex-wrap gap-x-4 gap-y-1">
            {(["fort", "teinte", "texte"] as const).map((t) => (
              <span key={t} className="inline-flex items-center gap-1.5">
                <span className="block h-3.5 w-3.5 rounded-full ring-1 ring-encre/12" style={{ background: `var(--color-pole-${p}-${t})` }} />
                <code className="text-sur-titre text-encre-douce">pole-{p}-{t}</code>
                <Value v={live.value("color", `pole-${p}-${t}`)} />
              </span>
            ))}
          </span>
        </li>
      ))}
    </ul>
  );
}

const TYPO = [
  { token: "h1", weight: "900", classe: "text-h1 font-black leading-[1.08] tracking-[-.02em]", text: "Mes projets" },
  { token: "h1-mobile", weight: "900", classe: "text-h1-mobile font-black leading-[1.1]", text: "Mes projets, sur téléphone" },
  { token: "h2", weight: "900", classe: "text-h2 font-black", text: "Cette semaine" },
  { token: "h3-carte", weight: "900", classe: "text-h3-carte font-black", text: "Participants" },
  { token: "corps", weight: "400", classe: "text-corps", text: "On plante samedi à Beauvechain, viens avec tes bottes." },
  { token: "courant", weight: "400", classe: "text-courant", text: "Champs, tableaux, onglets, fil d'Ariane." },
  { token: "secondaire", weight: "400", classe: "text-secondaire text-texte-discret", text: "Ajouté par Camille · il y a 2 h" },
  { token: "bouton", weight: "700", classe: "text-bouton font-bold", text: "Proposer un carnet" },
  { token: "libelle", weight: "900", classe: "text-libelle font-black", text: "Titre de l'événement" },
  { token: "pastille", weight: "700", classe: "text-pastille font-bold", text: "À retravailler" },
  { token: "sur-titre", weight: "900", classe: "text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret", text: "Nouveau · paru le 24 novembre" },
  { token: "compteur", weight: "900", classe: "text-compteur font-black", text: "12" },
  { token: "chiffre", weight: "900", classe: "text-chiffre font-black tabular-nums", text: "1 284,50 €" },
  { token: "chiffre-sombre", weight: "900", classe: "text-chiffre-sombre font-black tabular-nums", text: "12 Semos" },
];

function Typography({ live }: { live: LiveTokens }) {
  return (
    <>
      <dl className="m-0 grid w-full grid-cols-1 items-baseline gap-x-6 gap-y-3 md:grid-cols-[200px_1fr]">
        {TYPO.map((t) => (
          <div key={t.token} className="contents" data-token={`text-${t.token}`}>
            <dt className="flex flex-col">
              <code className="text-sur-titre font-semibold text-prune">text-{t.token}</code>
              <span className="text-sur-titre text-texte-discret">
                {live.value("text", t.token) || "non défini"} · {t.weight}
              </span>
            </dt>
            <dd className={`m-0 text-encre ${t.classe}`}>{t.text}</dd>
          </div>
        ))}
        <dt className="flex flex-col">
          <code className="text-sur-titre font-semibold text-prune">text-editorial</code>
          <span className="text-sur-titre text-texte-discret">{live.value("text", "editorial")} · EB Garamond</span>
        </dt>
        <dd className="m-0 font-editorial text-editorial font-medium text-encre-editoriale">Greffer ses fruitiers</dd>
      </dl>
      <p className="m-0 text-secondaire text-texte-discret">
        Police de l'application : <code>{live.value("font", "sans").split(",")[0]}</code>. Majuscule en début de phrase seulement. Jamais de tiret cadratin. On écrit « forêt comestible », jamais « forêt » seul.
      </p>
    </>
  );
}

const SPACINGS: Token[] = [
  ["page-x", "Marge entre le rail et la page."],
  ["page-haut", "Marge en haut de la page."],
  ["sections", "Écart entre deux sections."],
  ["carte-x", "Marge intérieure d'une carte, de côté."],
  ["carte-y", "Marge intérieure d'une carte, en haut et en bas."],
  ["reserve-bas", "Place gardée en bas pour My Bar."],
];
const WIDTHS: Token[] = [
  ["page", "Largeur maximale d'une page."],
  ["tiroir", "Largeur du tiroir sur grand écran."],
];

function Measure({ name: name, role, value: value, bar: bar }: { name: string; role: string; value: string; bar: string }) {
  return (
    <li className="grid grid-cols-[150px_1fr] items-center gap-3 md:grid-cols-[150px_90px_1fr_280px]" data-token={name}>
      <code className="text-sur-titre font-semibold text-encre">{name}</code>
      <Value v={value} />
      <span aria-hidden="true" className="hidden h-3 rounded-full bg-tuile-lavande md:block" style={{ width: bar, maxWidth: "100%" }} />
      <small className="col-span-2 text-pastille text-texte-discret md:col-span-1">{role}</small>
    </li>
  );
}

function Spacings({ live }: { live: LiveTokens }) {
  return (
    <ul className="m-0 flex w-full list-none flex-col gap-2.5 p-0">
      {SPACINGS.map(([n, role]) => (
        <Measure key={n} name={`spacing-${n}`} role={role} value={live.value("spacing", n)} bar={`var(--spacing-${n})`} />
      ))}
      {WIDTHS.map(([n, role]) => (
        <Measure key={n} name={`container-${n}`} role={role} value={live.value("container", n)} bar={`calc(var(--container-${n}) / 4)`} />
      ))}
    </ul>
  );
}

const RAYS: Token[] = [
  ["icone", "Bouton icône, bouton de création."],
  ["ligne", "Barre de squelette, puce d'événement."],
  ["champ", "Champs et tableaux."],
  ["menu", "Menus et toast."],
  ["vide", "État vide."],
  ["carte", "Cartes, tuiles, carte sombre."],
  ["pilule", "Boutons, pastilles, filtres, avatars."],
];

function Rays({ live }: { live: LiveTokens }) {
  return (
    <ul className="m-0 grid w-full list-none grid-cols-[repeat(auto-fill,minmax(140px,1fr))] gap-4 p-0">
      {RAYS.map(([n, role]) => (
        <li key={n} className="flex flex-col gap-1" data-token={`radius-${n}`}>
          <span aria-hidden="true" className="block h-16 w-full bg-tuile-lavande" style={{ borderRadius: `var(--radius-${n})` }} />
          <code className="text-sur-titre font-semibold text-encre">rounded-{n}</code>
          <Value v={live.value("radius", n)} />
          <small className="text-pastille text-texte-discret">{role}</small>
        </li>
      ))}
    </ul>
  );
}

const SHADOWS: Token[] = [
  ["carte-douce", "La seule ombre des surfaces posées."],
  ["menu", "Menus déroulants."],
  ["infobulle", "Infobulles."],
  ["toast", "Toast, au-dessus de tout."],
  ["rail", "Le rail flottant."],
  ["my-bar", "La pilule My Bar."],
  ["my-bar-panel", "Les panneaux de My Bar."],
  ["tiroir", "Le tiroir."],
];

function Shadows({ live }: { live: LiveTokens }) {
  return (
    <ul className="m-0 grid w-full list-none grid-cols-[repeat(auto-fill,minmax(200px,1fr))] gap-6 bg-canevas p-5 [border-radius:var(--radius-champ)]">
      {SHADOWS.map(([n, role]) => (
        <li key={n} className="flex flex-col gap-1.5" data-token={`shadow-${n}`}>
          <span aria-hidden="true" className="block h-16 w-full rounded-menu bg-white" style={{ boxShadow: `var(--shadow-${n})` }} />
          <code className="mt-2 text-sur-titre font-semibold text-encre">shadow-{n}</code>
          <small className="text-pastille text-texte-discret">{role}</small>
          <code className="break-all text-[10px] leading-snug text-texte-discret">{live.value("shadow", n) || "non défini"}</code>
        </li>
      ))}
    </ul>
  );
}

const PROJECTS = [
  { value: "", label: "Tous les projets" },
  { value: "beauvechain", label: "Chantier participatif Beauvechain" },
  { value: "ecole", label: "Beauvechain, école communale" },
  { value: "concevoir", label: "Concevoir sa forêt comestible" },
];

const HOURS = [
  { id: "1", date: "Mar. 1 déc.", project: "Coordination Academy", hours: "1 h 30" },
  { id: "2", date: "Lun. 30 nov.", project: "Semos", hours: "2 h" },
];

const RATIO = {
  share: 62,
  total_hours: 42,
  within_package_hours: 20,
  beyond_package_hours: 6,
  volunteer_hours: 16,
  billable_hours: 26,
  value_cents: 208000,
  valued_hours: 26,
};

const QUERY_IN_FAILURE = { refetch: () => Promise.resolve(), isFetching: false, errorUpdateCount: 1 };

function TableOfContents() {
  return (
    <nav aria-label="Sommaire du design system" className="flex flex-wrap gap-x-1 gap-y-1">
      {SECTIONS.map(([id, title]) => (
        <a key={id} href={`#${id}`} className="rounded-full px-2.5 py-1 text-secondaire font-bold text-prune no-underline hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune">
          {title}
        </a>
      ))}
    </nav>
  );
}

function Content() {
  const toast = useToast();
  const live = useLiveTokens();
  const [drawer, setDrawer] = useState(false);
  const [modal, setModal] = useState(false);
  const [confirmation, setConfirmation] = useState(false);
  const [project, setProject] = useState("beauvechain");
  const [view, setView] = useState<"jour" | "semaine" | "mois">("semaine");
  const [filter, setFilter] = useState<"tous" | "design">("tous");
  const [dates, setDates] = useState(true);

  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut" data-testid="design-system">
      <header className="flex flex-col gap-3">
        <h1 className="m-0 text-h1-mobile font-black leading-[1.1] text-encre md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">Design system</h1>
        <p className="m-0 max-w-3xl text-corps text-texte-discret">
          Les jetons et les pièces de My Semisto, en direct. Rien n'est recopié : les valeurs sont lues dans la feuille de style de l'app et chaque pièce est celle qu'utilisent les écrans. Une retouche faite ici se voit partout. Pour demander un changement, nomme le jeton ou la pièce (et son fichier).
        </p>
        <TableOfContents />
      </header>

      <Section id="couleurs" title="Couleurs" description="Une couleur sert toujours le même rôle. Aucune autre valeur dans le code : uniquement ces jetons.">
        <Colors live={live} />
      </Section>

      <Section id="poles" title="Pôles" description="Chaque pôle a un trio, le même partout : une puce = teinte + texte ; un événement = teinte + barre forte ; une barre ou un point = fort.">
        <Poles live={live} />
      </Section>

      <Section id="typographie" title="Typographie" description="Lato partout, en 400, 700 et 900 ; le serif est réservé aux contenus éditoriaux.">
        <Typography live={live} />
      </Section>

      <Section id="espacements" title="Espacements et largeurs" description="Les marges de page et de carte, la place de My Bar, les largeurs maximales.">
        <Spacings live={live} />
      </Section>

      <Section id="rayons" title="Rayons" description="Plus la surface est grande, plus le rayon l'est. Jamais d'avatar carré.">
        <Rays live={live} />
      </Section>

      <Section id="ombres" title="Ombres" description="Presque plat : aucune carte n'a de bordure, c'est l'ombre douce qui la détache du canevas.">
        <Shadows live={live} />
      </Section>

      <Section id="icones" title="Icônes" description="Icônes au trait, 24 px, trait 1,75. Toujours un nom quand l'icône est seule.">
        <ul className="m-0 grid w-full list-none grid-cols-[repeat(auto-fill,minmax(110px,1fr))] gap-3 p-0">
          {ICON_NAMES.map((n) => (
            <li key={n} className="flex flex-col items-center gap-1.5 rounded-champ bg-fond-vide px-2 py-3 text-prune">
              <Icon name={n} size={22} />
              <code className="text-sur-titre text-encre-douce">{n}</code>
            </li>
          ))}
        </ul>
        <small className="text-pastille text-texte-discret">{`<Icon name="…" />`} · ui/Icon.tsx</small>
      </Section>

      <Section id="boutons" title="Boutons" description="Un seul bouton principal par zone. Tous les boutons d'une ligne font 38 px ; dans l'en-tête de page, 29 px.">
        <RecordItem name='Button variant="primary"' note="Encre et pastille flèche bourgeon.">
          <Button variant="primary">Proposer un carnet</Button>
        </RecordItem>
        <RecordItem name='Button variant="secondary"' note="Contour fin, icône facultative.">
          <Button icon={AGENDA}>Ajouter à mon agenda</Button>
        </RecordItem>
        <RecordItem name="IconButton" note="Toujours un nom, affiché en infobulle.">
          <IconButton label="Modifier">{PENCIL}</IconButton>
        </RecordItem>
        <RecordItem name="TextLink" note="Prune souligné, dans le texte.">
          <TextLink to="/design-system">+ Demander un sujet</TextLink>
        </RecordItem>
        <RecordItem name='Button variant="danger"' note="Clore ou supprimer ; confirmation si irréversible.">
          <Button variant="danger">Terminer la réunion</Button>
        </RecordItem>
        <RecordItem wide name="PageHeaderActions" note="En-tête de page : tout à 29 px.">
          <PageHeaderActions>
            <Button icon={AGENDA}>Ajouter à mon agenda</Button>
            <IconButton label="Messages" counter={{ number: 4, label: "non lus" }}>{PENCIL}</IconButton>
            <Button variant="create">Nouvelle tâche</Button>
          </PageHeaderActions>
        </RecordItem>
      </Section>

      <Section id="pastilles" title="Pastilles, badges et compteurs" description="Les pastilles disent un état ou une catégorie, jamais une action.">
        <RecordItem name="Chip"><Chip>Sujet proposé</Chip></RecordItem>
        <RecordItem name='Chip tone="success"'><Chip tone="success">Ouvert</Chip></RecordItem>
        <RecordItem name='Chip tone="warning"'><Chip tone="warning">À retravailler</Chip></RecordItem>
        <RecordItem name='Chip tone="danger"'><Chip tone="danger">En retard</Chip></RecordItem>
        <RecordItem name="CountBadge" note="Rouge, sur une icône de navigation."><CountBadge count={4} label="messages non lus" /></RecordItem>
        <RecordItem name="Dot" note="Quelque chose approche, sans chiffre."><Dot label="Une échéance approche" /></RecordItem>
        <RecordItem name="Dot surFonce" note="Sur le rail ou My Bar.">
          <span className="inline-flex rounded-full bg-encre p-2.5"><Dot label="Une échéance approche" onDark /></span>
        </RecordItem>
        <RecordItem name="PoleChip"><PoleChip pole="academy" /></RecordItem>
      </Section>

      <Section id="avatars" title="Avatars" description="Initiales sur la couleur de la personne. Jamais d'avatar carré : le carré arrondi est réservé aux organisations.">
        <RecordItem name="Avatar size=22"><Avatar name="Margot Lenoir" size={22} announce /></RecordItem>
        <RecordItem name="Avatar size=26"><Avatar name="Youssef Benali" size={26} /></RecordItem>
        <RecordItem name="Avatar size=36"><Avatar name="Camille Delvaux" size={36} /></RecordItem>
        <RecordItem name="Avatar present" note="Présent·e, en ligne."><Avatar name="Camille Delvaux" size={30} present /></RecordItem>
        <RecordItem name="AvatarStack max=3" note="Trois visages puis +N.">
          <AvatarStack names={["Margot Lenoir", "Youssef Benali", "Camille Delvaux", "Léa Martin", "Noé Petit"]} />
        </RecordItem>
        <RecordItem name="OrganisationLogo" note="Une organisation : son logo entier, sur une tuile blanche."><OrganisationLogo name="My Semisto" src="/icon.svg" size={56} /></RecordItem>
        <RecordItem name="OrganisationLogo sans logo" note="Ses initiales sur lavande."><OrganisationLogo name="Verger Exemple" src={null} size={56} /></RecordItem>
      </Section>

      <Section id="cartes" title="Cartes et tuiles" description="La carte blanche porte une section. Les tuiles pastel un chiffre clé. La carte sombre, un seul point fort par écran.">
        <RecordItem name="Card" note="Rayon 22, ombre douce, sans bordure.">
          <div className="w-[260px]">
            <Card title="Participants" counter="3 oui" level={3}>
              <p className="m-0 text-secondaire text-texte-discret">Contenu de la section.</p>
            </Card>
          </div>
        </RecordItem>
        {([1, 2, 3, 4] as const).map((r) => (
          <RecordItem key={r} name={`StatTile rang=${r}`}>
            <div className="w-[170px]"><StatTile rank={r} value="12 h 30" caption="ce mois-ci" /></div>
          </RecordItem>
        ))}
        <RecordItem name="HighlightCard" note="Une seule par écran.">
          <div className="w-[240px]"><HighlightCard eyebrow="Portefeuille" value="12 Semos" caption="+3 ce mois-ci" /></div>
        </RecordItem>
      </Section>

      <Section id="formulaires" title="Formulaires" description="Libellé au-dessus, toujours visible. Toute liste de données se choisit en cherchant.">
        <RecordItem name="TextField"><TextField label="Titre" defaultValue="Visite chantier" className="w-[240px]" /></RecordItem>
        <RecordItem name="TextField erreur"><TextField label="Date" defaultValue="31/02" error="Cette date n'existe pas." className="w-[240px]" /></RecordItem>
        <RecordItem name="SearchSelect" note="Jamais un select natif sur des données.">
          <SearchSelect label="Projet" visibleLabel="text-libelle font-black text-encre" options={PROJECTS} value={project} onChoose={setProject} className="w-[260px]" />
        </RecordItem>
        <RecordItem name="SearchInput"><SearchInput label="Chercher un carnet" placeholder="Chercher un carnet…" className="w-[240px]" /></RecordItem>
        <RecordItem name="Switch"><Switch label="Dates réelles" checked={dates} onChange={setDates} /></RecordItem>
        <RecordItem name="SegmentedControl" note="Un choix exclusif de vue.">
          <SegmentedControl label="Vue" value={view} onChange={setView} choice={[{ value: "jour", label: "Jour" }, { value: "semaine", label: "Semaine" }, { value: "mois", label: "Mois" }]} />
        </RecordItem>
        <RecordItem name="FilterChips" note="Filtres d'une liste.">
          <FilterChips label="Pôle" value={filter} onChange={setFilter} choice={[{ value: "tous", label: "Tous · 10" }, { value: "design", label: "Design" }]} />
        </RecordItem>
      </Section>

      <Section id="navigation" title="Listes et navigation" description="Les tableaux, le fil d'Ariane et les onglets.">
        <RecordItem wide name="DataTable" note="Administratif : façon Airtable.">
          <div className="w-[min(520px,80vw)]">
            <DataTable
              caption="Heures de la semaine"
              columns={[
                { title: "Date", cellule: (l: (typeof HOURS)[number]) => l.date },
                { title: "Projet", cellule: (l) => l.project },
                { title: "Heures", cellule: (l) => l.hours, number: true },
              ]}
              rows={HOURS}
              itemKey={(l) => l.id}
              total={["Total", "", "3 h 30"]}
            />
          </div>
        </RecordItem>
        <div className="flex flex-col gap-5">
          <RecordItem name="Breadcrumb"><Breadcrumb items={[{ label: "Carnets Semisto", to: "/design-system" }, { label: "Greffer ses fruitiers" }]} /></RecordItem>
          <RecordItem wide name="Tabs">
            <Tabs label="Mon profil" items={[{ label: "Profil et annuaire", to: "/design-system", end: true }, { label: "Adhésion", to: "/design-system/adhesion" }, { label: "Notifications", to: "/design-system/notifications" }]} />
          </RecordItem>
          <RecordItem wide name="SectionTabs" note="Onglets d'une lentille (md), puis la rangée de pages (sm).">
            <div className="flex w-[min(520px,80vw)] flex-col">
              <SectionTabs label="Rubriques" items={[{ key: "a", label: "Aujourd'hui", url: "/app/design-system", current: true }, { key: "b", label: "Sessions", url: "/app/design-system/sessions" }, { key: "c", label: "Contacts", url: "/app/design-system/contacts" }]} />
              <SectionTabs label="Pages" size="sm" items={[{ key: "a", label: "À venir", url: "/app/design-system", current: true }, { key: "b", label: "Passées", url: "/app/design-system/passees" }]} />
            </div>
          </RecordItem>
          <RecordItem name="Empty" note="Une cellule vide : un tiret à l'œil, des mots au lecteur d'écran.">
            <span className="text-courant">Téléphone : <Empty /></span>
          </RecordItem>
        </div>
      </Section>

      <Section id="retours" title="Retours et états" description="Chaque geste a une réponse visible. Chaque liste a un état vide qui invite à agir.">
        <RecordItem name="Toast" note="5 s ; 8 s avec Annuler. En pause sous la souris.">
          <div className="sur-encre flex flex-col items-start gap-2">
            <ToastVisible stays toast={{ id: 0, message: "Événement déplacé à 10:30", cancel: () => toast("Déplacement annulé") }} onEnd={() => toast("Message fermé")} />
          </div>
          <Button onClick={() => toast("Événement déplacé à 10:30", () => toast("Déplacement annulé"))}>Montrer un toast</Button>
        </RecordItem>
        <RecordItem name="UpdateNotice" note="En haut de l'écran quand une nouvelle version est en ligne. Reste jusqu'au choix.">
          <UpdateCard onReload={() => toast("La page se rechargerait")} onLater={() => toast("La notice reviendrait à la prochaine version")} />
        </RecordItem>
        <RecordItem name="EmptyState" note="Ton « Viens, on te montre ».">
          <div className="w-[300px]">
            <EmptyState title="Pas encore de carnet" sentence="Et si tu écrivais le premier ?" action={{ label: "Proposer un carnet", onClick: () => toast("Brouillon de carnet ouvert") }} />
          </div>
        </RecordItem>
        <RecordItem name="Skeleton" note="Pendant un chargement, jamais une page blanche.">
          <div className="w-[300px]"><Skeleton label="Chargement des carnets" /></div>
        </RecordItem>
        <RecordItem name="Echec" note="L'échec d'un premier chargement, et son « Réessayer ».">
          <Failure what="les carnets" query={QUERY_IN_FAILURE} />
        </RecordItem>
        <RecordItem name="AideContextuelle" note="Un « ? » qui ouvre une courte explication.">
          <ContextualHelp label="Aide sur les Semos">Les Semos se gagnent en donnant du temps au collectif.</ContextualHelp>
        </RecordItem>
        <RecordItem name="ConfirmationEnLigne" note="Confirmer dans la page, sous le bouton, sans modale.">
          {confirmation ? (
            <ConfirmationOnline
              text="Retirer cette personne du projet ?"
              label="Retirer"
              danger
              onConfirm={() => {
                setConfirmation(false);
                toast("Personne retirée");
              }}
              onCancel={() => setConfirmation(false)}
            />
          ) : (
            <Button variant="danger" onClick={() => setConfirmation(true)}>Retirer du projet</Button>
          )}
        </RecordItem>
        <RecordItem wide name="RatioHeures" note="Le bloc « Facturé vs bénévole » de Mes heures et du profil.">
          <div className="w-[min(520px,80vw)]">
            <RatioHours r={RATIO} title="Facturé vs bénévole" intro="Sur les 30 derniers jours." level={3} />
          </div>
        </RecordItem>
      </Section>

      <Section id="agenda" title="Agenda" description="La couleur dit le pôle, les avatars disent qui vient. La hauteur suit la durée.">
        <RecordItem name="AgendaEvent" note="Teinte pastel + barre d'accent gauche ; avatars dès 68 px ; compact : titre et heure.">
          <div className="flex flex-wrap items-start gap-3">
            <span className="block h-24 w-40">
              <AgendaEvent heading="Visite de chantier" hour="14:00 à 16:00" location="Les 4 Sources" pole="design" size="grand" people={["Léa Martin", "Louis Berger", "Nina Petit"]} total={5} label="Visite de chantier, 14:00 à 16:00" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent heading="Équipe Academy" hour="9:00 à 10:00" location="visio" pole="academy" label="Équipe Academy, 9:00 à 10:00" />
            </span>
            <span className="block h-7 w-40">
              <AgendaEvent heading="Point rapide" hour="11:00" pole="heroes" size="compact" label="Point rapide, 11:00" />
            </span>
          </div>
        </RecordItem>
        <RecordItem name="AgendaEvent, états" note="ongoing : anneau vert et cercle qui pulse ; réunion en cours : le cercle seul, fixe si le mouvement est réduit ; past : teinte atténuée, jamais le texte ; cancelled : titre barré sur fond uni ; archived : atténué et « Projet archivé ».">
          <div className="flex flex-wrap items-start gap-3">
            <span className="block h-14 w-40">
              <AgendaEvent heading="Atelier greffe" hour="10:00 à 12:00" pole="nursery" ongoing label="Atelier greffe, en cours" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent heading="Réunion d'équipe" hour="8:00 à 9:00" pole="asso" past label="Réunion d'équipe, passée" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent heading="Chantier participatif" hour="13:00 à 17:00" pole="design" cancelled label="Annulé : Chantier participatif" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent heading="Taille fruitière" hour="9:00 à 12:00" pole="academy" archived label="Taille fruitière, projet archivé" />
            </span>
          </div>
        </RecordItem>
      </Section>

      <Section id="tiroir" title="Tiroir et confirmation" description="Le détail s'ouvre de côté sans quitter l'écran ; ce qui ne se défait pas se confirme dans une modale.">
        <RecordItem name="Tiroir" note="Panneau latéral, plein écran au téléphone ; Échap le ferme et rend le focus.">
          <Button onClick={() => setDrawer(true)}>Ouvrir un tiroir</Button>
          {drawer && (
            <SideDrawer titleId="guide-tiroir" onClose={() => setDrawer(false)}>
              <div className="flex flex-col gap-4 p-6">
                <h2 id="guide-tiroir" className="m-0 text-h2 font-black text-encre">
                  Visite de chantier
                </h2>
                <p className="m-0 text-courant text-encre">mardi 15 décembre, 14:00 à 16:30</p>
                <Button onClick={() => setDrawer(false)}>Fermer</Button>
              </div>
            </SideDrawer>
          )}
        </RecordItem>
        <RecordItem name="ModaleConfirmation" note="Le focus va à « Annuler » ; Échap ferme la modale seulement.">
          <Button variant="danger" onClick={() => setModal(true)}>
            Supprimer
          </Button>
          {modal && (
            <ConfirmationModal
              title="Supprimer cet événement ?"
              label="Supprimer"
              danger
              onConfirm={() => {
                setModal(false);
                toast("Événement supprimé");
              }}
              onCancel={() => setModal(false)}
            >
              <p className="m-0 text-courant text-encre">« Visite de chantier » sera supprimé.</p>
            </ConfirmationModal>
          )}
        </RecordItem>
      </Section>
    </div>
  );
}

// Réservée aux admins du hub : c'est un outil de travail sur l'app, pas un écran du collectif.
export function DesignSystem() {
  const admin = useHubAdmin();
  if (admin === null) {
    return (
      <div className="max-w-page pt-page-haut">
        <Skeleton label="Chargement du design system" />
      </div>
    );
  }
  if (!admin) {
    return (
      <div className="flex max-w-page flex-col gap-3 pt-page-haut" data-testid="design-system-refuse">
        <h1 className="m-0 text-h1-mobile font-black text-encre md:text-h1">Design system</h1>
        <p className="m-0 text-corps text-texte-discret">Cette page est réservée aux admins du hub.</p>
      </div>
    );
  }
  return (
    <ToastProvider>
      <Content />
    </ToastProvider>
  );
}
