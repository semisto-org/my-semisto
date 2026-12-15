import { useState, type ReactNode } from "react";
import { AgendaEvent } from "../ui/AgendaEvent";
import { ModaleConfirmation } from "../ui/ModaleConfirmation";
import { Tiroir } from "../ui/Tiroir";
import { Avatar, AvatarStack } from "../ui/Avatar";
import { Button, IconButton, PageHeaderActions } from "../ui/Button";
import { Card, HighlightCard, StatTile } from "../ui/Card";
import { FilterChips, SearchInput, SegmentedControl, Switch, TextField } from "../ui/Champs";
import { Chip, CountBadge, Dot } from "../ui/Chip";
import { Breadcrumb, DataTable, Tabs, TextLink } from "../ui/Navigation";
import { PoleChip, POLES, type Pole } from "../ui/PoleChip";
import { EmptyState, Skeleton, ToastProvider, ToastVisible, useToast } from "../ui/Retours";
import { SearchSelect } from "../ui/SearchSelect";

// Le guide de style vivant (DESIGN.md) : les vraies pièces de `frontend/src/ui`,
// rangées comme l'écran StyleGuide des maquettes v2. Un écran se construit
// uniquement avec elles ; une pièce manque, on l'ajoute d'abord ici.

function Section({ numero, titre, description, children }: { numero: string; titre: string; description?: string; children: ReactNode }) {
  return (
    <section className="rounded-carte bg-white px-6 py-[22px] shadow-carte-douce">
      <h2 className="m-0 mb-1 flex items-baseline gap-2.5 text-h2 font-black text-encre">
        <span className="text-xs font-black tracking-[.08em] text-texte-discret">{numero}</span>
        {titre}
      </h2>
      {description && <p className="m-0 mb-4 text-bouton text-texte-discret">{description}</p>}
      <div className="flex flex-wrap items-start gap-6">{children}</div>
    </section>
  );
}

function Piece({ nom, note, large = false, children }: { nom: string; note?: string; large?: boolean; children: ReactNode }) {
  return (
    <div className={`flex flex-col items-start gap-2 ${large ? "" : "max-w-[300px]"}`}>
      {children}
      <code className="rounded-md bg-survol-liste px-1.5 py-0.5 text-sur-titre font-semibold text-prune">{nom}</code>
      {note && <small className="text-pastille text-texte-discret">{note}</small>}
    </div>
  );
}

const CRAYON = (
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

// Un nuancier : la pastille du jeton, son nom, sa valeur lue dans app.css.
function Nuancier({ titre, jetons }: { titre: string; jetons: string[] }) {
  return (
    <div className="flex flex-col gap-2">
      <h3 className="m-0 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret">{titre}</h3>
      <ul className="m-0 flex list-none flex-wrap gap-3 p-0">
        {jetons.map((j) => (
          <li key={j} className="flex w-[92px] flex-col gap-1">
            <span className="block h-10 rounded-champ ring-1 ring-encre/12" style={{ background: `var(--color-${j})` }} />
            <code className="text-sur-titre font-semibold text-encre-douce">{j}</code>
          </li>
        ))}
      </ul>
    </div>
  );
}

const TYPO = [
  { jeton: "h1 · 44 / 900", classe: "text-h1 font-black leading-[1.08] tracking-[-.02em]", texte: "Mes projets" },
  { jeton: "h2 · 19 / 900", classe: "text-h2 font-black", texte: "Cette semaine" },
  { jeton: "h3-carte · 17 / 900", classe: "text-h3-carte font-black", texte: "Participants" },
  { jeton: "corps · 15 / 400", classe: "text-corps", texte: "On plante samedi à Beauvechain, viens avec tes bottes." },
  { jeton: "secondaire · 13 / 400", classe: "text-secondaire text-texte-discret", texte: "Ajouté par Camille · il y a 2 h" },
  { jeton: "sur-titre · 11 / 900", classe: "text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret", texte: "Nouveau · paru le 24 novembre" },
  { jeton: "chiffre · 30 / 900", classe: "text-chiffre font-black tabular-nums", texte: "1 284,50 €" },
];

const PROJETS = [
  { valeur: "", libelle: "Tous les projets" },
  { valeur: "beauvechain", libelle: "Chantier participatif Beauvechain" },
  { valeur: "ecole", libelle: "Beauvechain, école communale" },
  { valeur: "concevoir", libelle: "Concevoir sa forêt comestible" },
];

const HEURES = [
  { id: "1", date: "Mar. 1 déc.", projet: "Coordination Academy", heures: "1 h 30" },
  { id: "2", date: "Lun. 30 nov.", projet: "Semos", heures: "2 h" },
];

function Contenu() {
  const toast = useToast();
  const [tiroir, setTiroir] = useState(false);
  const [modale, setModale] = useState(false);
  const [projet, setProjet] = useState("beauvechain");
  const [vue, setVue] = useState<"jour" | "semaine" | "mois">("semaine");
  const [filtre, setFiltre] = useState<"tous" | "design">("tous");
  const [dates, setDates] = useState(true);

  return (
    <div className="flex max-w-page flex-col gap-sections pb-reserve-bas pt-page-haut">
      <header>
        <h1 className="m-0 text-h1-mobile font-black leading-[1.1] text-encre md:text-h1 md:leading-[1.08] md:tracking-[-.02em]">Guide de style</h1>
        <p className="m-0 mt-2 text-corps text-texte-discret">Les pièces de My Semisto. Une feature se construit avec elles, sans en inventer de nouvelles.</p>
      </header>

      <Section numero="01" titre="Couleurs" description="Une couleur sert toujours le même rôle. Aucune autre valeur dans le code : uniquement ces jetons.">
<div className="flex w-full flex-col gap-5">
  <Nuancier titre="Chrome" jetons={["encre", "encre-douce", "prune", "texte-discret", "canevas", "surface", "bourgeon", "vert-action", "alerte"]} />
  <Nuancier titre="Tuiles" jetons={["tuile-lavande", "tuile-ble", "tuile-rose", "tuile-pousse", "terre"]} />
  <Nuancier titre="Données" jetons={["data-recettes", "data-depenses", "data-prevu"]} />
  <div className="flex flex-col gap-2">
    <h3 className="m-0 text-sur-titre font-black uppercase tracking-[.12em] text-texte-discret">Pôles : puce, événement, barre</h3>
    <ul className="m-0 flex list-none flex-col gap-2 p-0">
      {(Object.keys(POLES) as Pole[]).map((p) => (
        <li key={p} className="flex items-center gap-4">
          <span className="w-[120px]"><PoleChip pole={p} /></span>
          <span className="rounded-ligne px-2.5 py-1 text-secondaire font-bold" style={{ background: `var(--color-pole-${p}-teinte)`, color: `var(--color-pole-${p}-texte)`, boxShadow: `inset 0 0 0 1px var(--color-pole-${p}-fort)` }}>Atelier greffe</span>
          <span aria-hidden="true" className="block h-2 w-40 rounded-full" style={{ background: `var(--color-pole-${p}-fort)` }} />
        </li>
      ))}
    </ul>
  </div>
</div>
      </Section>

      <Section numero="02" titre="Typographie" description="Lato partout ; le serif est réservé aux contenus éditoriaux.">
<dl className="m-0 grid w-full grid-cols-1 items-baseline gap-x-6 gap-y-2 md:grid-cols-[180px_1fr]">
  {TYPO.map((t) => (
    <div key={t.jeton} className="contents">
      <dt><code className="text-sur-titre font-semibold text-prune">{t.jeton}</code></dt>
      <dd className={`m-0 text-encre ${t.classe}`}>{t.texte}</dd>
    </div>
  ))}
  <dt><code className="text-sur-titre font-semibold text-prune">editorial · EB Garamond</code></dt>
  <dd className="m-0 font-editorial text-editorial font-medium text-encre-editoriale">Greffer ses fruitiers</dd>
</dl>
<p className="m-0 text-secondaire text-texte-discret">Majuscule en début de phrase seulement. Jamais de tiret cadratin. On écrit « forêt comestible », jamais « forêt » seul.</p>
      </Section>

      <Section numero="03" titre="Boutons" description="Un seul bouton principal par zone. Tous les boutons d'une ligne font 38 px ; dans l'en-tête de page, 29 px.">
        <Piece nom='Button variant="primary"' note="Encre et pastille flèche bourgeon.">
          <Button variant="primary">Proposer un carnet</Button>
        </Piece>
        <Piece nom='Button variant="secondary"' note="Contour fin, icône facultative.">
          <Button icone={AGENDA}>Ajouter à mon agenda</Button>
        </Piece>
        <Piece nom="IconButton" note="Toujours un nom, affiché en infobulle.">
          <IconButton label="Modifier">{CRAYON}</IconButton>
        </Piece>
        <Piece nom="TextLink" note="Prune souligné, dans le texte.">
          <TextLink to="/styleguide">+ Demander un sujet</TextLink>
        </Piece>
        <Piece nom='Button variant="danger"' note="Clore ou supprimer ; confirmation si irréversible.">
          <Button variant="danger">Terminer la réunion</Button>
        </Piece>
        <Piece large nom="PageHeaderActions" note="En-tête de page : tout à 29 px.">
          <PageHeaderActions>
            <Button icone={AGENDA}>Ajouter à mon agenda</Button>
            <IconButton label="Messages" compteur={{ nombre: 4, libelle: "non lus" }}>{CRAYON}</IconButton>
            <Button variant="create">Nouvelle tâche</Button>
          </PageHeaderActions>
        </Piece>
      </Section>

      <Section numero="04" titre="Pastilles, badges et compteurs" description="Les pastilles disent un état ou une catégorie, jamais une action.">
        <Piece nom="Chip"><Chip>Sujet proposé</Chip></Piece>
        <Piece nom='Chip tone="success"'><Chip tone="success">Ouvert</Chip></Piece>
        <Piece nom='Chip tone="warning"'><Chip tone="warning">À retravailler</Chip></Piece>
        <Piece nom='Chip tone="danger"'><Chip tone="danger">En retard</Chip></Piece>
        <Piece nom="CountBadge" note="Rouge, sur une icône de navigation."><CountBadge count={4} label="messages non lus" /></Piece>
        <Piece nom="Dot" note="Quelque chose approche, sans chiffre."><Dot label="Une échéance approche" /></Piece>
      </Section>

      <Section numero="05" titre="Avatars" description="Initiales sur la couleur de la personne. Jamais d'avatar carré.">
        <Piece nom="Avatar size=22"><Avatar name="Margot Lenoir" size={22} annoncer /></Piece>
        <Piece nom="Avatar size=26"><Avatar name="Youssef Benali" size={26} /></Piece>
        <Piece nom="Avatar size=36"><Avatar name="Camille Delvaux" size={36} /></Piece>
        <Piece nom="Avatar present" note="Présent·e, en ligne."><Avatar name="Camille Delvaux" size={30} present /></Piece>
        <Piece nom="AvatarStack max=3" note="Trois visages puis +N.">
          <AvatarStack names={["Margot Lenoir", "Youssef Benali", "Camille Delvaux", "Léa Martin", "Noé Petit"]} />
        </Piece>
      </Section>

      <Section numero="06" titre="Cartes et tuiles" description="La carte blanche porte une section. Les tuiles pastel un chiffre clé. La carte sombre, un seul point fort par écran.">
        <Piece nom="Card" note="Rayon 22, ombre douce, sans bordure.">
          <div className="w-[260px]">
            <Card titre="Participants" compteur="3 oui" niveau={3}>
              <p className="m-0 text-secondaire text-texte-discret">Contenu de la section.</p>
            </Card>
          </div>
        </Piece>
        {([1, 2, 3, 4] as const).map((r) => (
          <Piece key={r} nom={`StatTile rang=${r}`}>
            <div className="w-[170px]"><StatTile rang={r} valeur="12 h 30" legende="ce mois-ci" /></div>
          </Piece>
        ))}
        <Piece nom="HighlightCard" note="Une seule par écran.">
          <div className="w-[240px]"><HighlightCard surtitre="Portefeuille" valeur="12 Semos" legende="+3 ce mois-ci" /></div>
        </Piece>
      </Section>

      <Section numero="07" titre="Formulaires" description="Libellé au-dessus, toujours visible. Toute liste de données se choisit en cherchant.">
        <Piece nom="TextField"><TextField label="Titre" defaultValue="Visite chantier" className="w-[240px]" /></Piece>
        <Piece nom="TextField erreur"><TextField label="Date" defaultValue="31/02" erreur="Cette date n'existe pas." className="w-[240px]" /></Piece>
        <Piece nom="SearchSelect" note="Jamais un select natif sur des données.">
          <SearchSelect etiquette="Projet" etiquetteVisible="text-libelle font-black text-encre" options={PROJETS} valeur={projet} onChoisir={setProjet} className="w-[260px]" />
        </Piece>
        <Piece nom="SearchInput"><SearchInput label="Chercher un carnet" placeholder="Chercher un carnet…" className="w-[240px]" /></Piece>
        <Piece nom="Switch"><Switch label="Dates réelles" checked={dates} onChange={setDates} /></Piece>
        <Piece nom="SegmentedControl" note="Un choix exclusif de vue.">
          <SegmentedControl label="Vue" valeur={vue} onChange={setVue} choix={[{ valeur: "jour", libelle: "Jour" }, { valeur: "semaine", libelle: "Semaine" }, { valeur: "mois", libelle: "Mois" }]} />
        </Piece>
        <Piece nom="FilterChips" note="Filtres d'une liste.">
          <FilterChips label="Pôle" valeur={filtre} onChange={setFiltre} choix={[{ valeur: "tous", libelle: "Tous · 10" }, { valeur: "design", libelle: "Design" }]} />
        </Piece>
      </Section>

      <Section numero="08" titre="Listes, tableaux et navigation">
        <Piece large nom="DataTable" note="Administratif : façon Airtable.">
          <div className="w-[min(520px,80vw)]">
            <DataTable
              legende="Heures de la semaine"
              colonnes={[
                { titre: "Date", cellule: (l: (typeof HEURES)[number]) => l.date },
                { titre: "Projet", cellule: (l) => l.projet },
                { titre: "Heures", cellule: (l) => l.heures, nombre: true },
              ]}
              lignes={HEURES}
              cle={(l) => l.id}
              total={["Total", "", "3 h 30"]}
            />
          </div>
        </Piece>
        <div className="flex flex-col gap-5">
          <Piece nom="Breadcrumb"><Breadcrumb items={[{ libelle: "Carnets Semisto", to: "/styleguide" }, { libelle: "Greffer ses fruitiers" }]} /></Piece>
          <Piece large nom="Tabs">
            <Tabs label="Mon profil" items={[{ libelle: "Profil et annuaire", to: "/styleguide", end: true }, { libelle: "Adhésion", to: "/styleguide/adhesion" }, { libelle: "Notifications", to: "/styleguide/notifications" }]} />
          </Piece>
        </div>
      </Section>

      <Section numero="09" titre="Retours et états" description="Chaque geste a une réponse visible. Chaque liste a un état vide qui invite à agir.">
        <Piece nom="Toast" note="5 s ; avec Annuler, il reste jusqu'à sa fermeture.">
          <div className="sur-encre flex flex-col items-start gap-2">
            <ToastVisible toast={{ id: 0, message: "Événement déplacé à 10:30", annuler: () => toast("Déplacement annulé") }} onFin={() => toast("Message fermé")} />
          </div>
          <Button onClick={() => toast("Événement déplacé à 10:30", () => toast("Déplacement annulé"))}>Montrer un toast</Button>
        </Piece>
        <Piece nom="EmptyState" note="Ton « Viens, on te montre ».">
          <div className="w-[300px]">
            <EmptyState titre="Pas encore de carnet" phrase="Et si tu écrivais le premier ?" action={{ libelle: "Proposer un carnet", onClick: () => toast("Brouillon de carnet ouvert") }} />
          </div>
        </Piece>
        <Piece nom="Skeleton" note="Pendant un chargement, jamais une page blanche.">
          <div className="w-[300px]"><Skeleton label="Chargement des carnets" /></div>
        </Piece>
      </Section>

      <Section numero="10" titre="Agenda" description="La couleur dit le pôle, les avatars disent qui vient. La hauteur suit la durée.">
        <Piece nom="AgendaEvent" note="Teinte pastel + barre d'accent gauche ; avatars dès 68 px ; compact : titre et heure.">
          <div className="flex flex-wrap items-start gap-3">
            <span className="block h-24 w-40">
              <AgendaEvent titre="Visite de chantier" heure="14:00 à 16:00" lieu="Les 4 Sources" pole="design" taille="grand" personnes={["Léa Martin", "Louis Berger", "Nina Petit"]} total={5} label="Visite de chantier, 14:00 à 16:00" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent titre="Équipe Academy" heure="9:00 à 10:00" lieu="visio" pole="academy" label="Équipe Academy, 9:00 à 10:00" />
            </span>
            <span className="block h-7 w-40">
              <AgendaEvent titre="Point rapide" heure="11:00" pole="heroes" taille="compact" label="Point rapide, 11:00" />
            </span>
          </div>
        </Piece>
        <Piece nom="AgendaEvent, états" note="ongoing : anneau vert et cercle qui pulse ; réunion en cours : le cercle seul, fixe si le mouvement est réduit ; past : teinte atténuée, jamais le texte ; cancelled : titre barré sur fond uni ; archived : atténué et « Projet archivé ».">
          <div className="flex flex-wrap items-start gap-3">
            <span className="block h-14 w-40">
              <AgendaEvent titre="Atelier greffe" heure="10:00 à 12:00" pole="nursery" ongoing label="Atelier greffe, en cours" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent titre="Réunion d'équipe" heure="8:00 à 9:00" pole="asso" past label="Réunion d'équipe, passée" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent titre="Chantier participatif" heure="13:00 à 17:00" pole="design" cancelled label="Annulé : Chantier participatif" />
            </span>
            <span className="block h-14 w-40">
              <AgendaEvent titre="Taille fruitière" heure="9:00 à 12:00" pole="academy" archived label="Taille fruitière, projet archivé" />
            </span>
          </div>
        </Piece>
      </Section>

      <Section numero="11" titre="Tiroir et confirmation" description="Le détail s'ouvre de côté sans quitter l'écran ; ce qui ne se défait pas se confirme dans une modale.">
        <Piece nom="Tiroir" note="Panneau latéral, plein écran au téléphone ; Échap le ferme et rend le focus.">
          <Button onClick={() => setTiroir(true)}>Ouvrir un tiroir</Button>
          {tiroir && (
            <Tiroir titreId="guide-tiroir" onFermer={() => setTiroir(false)}>
              <div className="flex flex-col gap-4 p-6">
                <h2 id="guide-tiroir" className="m-0 text-h2 font-black text-encre">
                  Visite de chantier
                </h2>
                <p className="m-0 text-courant text-encre">mardi 15 décembre, 14:00 à 16:30</p>
                <Button onClick={() => setTiroir(false)}>Fermer</Button>
              </div>
            </Tiroir>
          )}
        </Piece>
        <Piece nom="ModaleConfirmation" note="Le focus va à « Annuler » ; Échap ferme la modale seulement.">
          <Button variant="danger" onClick={() => setModale(true)}>
            Supprimer
          </Button>
          {modale && (
            <ModaleConfirmation
              titre="Supprimer cet événement ?"
              libelle="Supprimer"
              danger
              onConfirmer={() => {
                setModale(false);
                toast("Événement supprimé");
              }}
              onAnnuler={() => setModale(false)}
            >
              <p className="m-0 text-courant text-encre">« Visite de chantier » sera supprimé.</p>
            </ModaleConfirmation>
          )}
        </Piece>
      </Section>
    </div>
  );
}

export function StyleGuide() {
  return (
    <ToastProvider>
      <Contenu />
    </ToastProvider>
  );
}
