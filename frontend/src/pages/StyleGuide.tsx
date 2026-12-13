import { useState, type ReactNode } from "react";
import { Avatar, AvatarStack } from "../ui/Avatar";
import { Button, IconButton, PageHeaderActions } from "../ui/Button";
import { Card, HighlightCard, StatTile } from "../ui/Card";
import { FilterChips, SearchInput, SegmentedControl, Switch, TextField } from "../ui/Champs";
import { Chip, CountBadge, Dot } from "../ui/Chip";
import { Breadcrumb, DataTable, Tabs } from "../ui/Navigation";
import { PoleChip, POLES, type Pole } from "../ui/PoleChip";
import { EmptyState, Skeleton, ToastProvider, useToast } from "../ui/Retours";
import { SearchSelect } from "../ui/SearchSelect";

// Le guide de style vivant (DESIGN.md) : les vraies pièces de `frontend/src/ui`,
// rangées comme l'écran StyleGuide des maquettes v2. Un écran se construit
// uniquement avec elles ; une pièce manque, on l'ajoute d'abord ici.

function Section({ numero, titre, description, children }: { numero: string; titre: string; description?: string; children: ReactNode }) {
  return (
    <section className="rounded-carte bg-white px-6 py-[22px] shadow-carte-douce">
      <h2 className="m-0 mb-1 flex items-baseline gap-2.5 text-[19px] font-black text-encre">
        <span className="text-xs font-black tracking-[.08em] text-texte-discret">{numero}</span>
        {titre}
      </h2>
      {description && <p className="m-0 mb-4 text-[13.5px] text-texte-discret">{description}</p>}
      <div className="flex flex-wrap items-start gap-6">{children}</div>
    </section>
  );
}

function Piece({ nom, note, large = false, children }: { nom: string; note?: string; large?: boolean; children: ReactNode }) {
  return (
    <div className={`flex flex-col items-start gap-2 ${large ? "" : "max-w-[300px]"}`}>
      {children}
      <code className="rounded-md bg-tuile-lavande px-1.5 py-0.5 text-[11.5px] font-bold text-encre-douce">{nom}</code>
      {note && <small className="text-[12px] text-texte-discret">{note}</small>}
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
  const [projet, setProjet] = useState("beauvechain");
  const [vue, setVue] = useState<"jour" | "semaine" | "mois">("semaine");
  const [filtre, setFiltre] = useState<"tous" | "design">("tous");
  const [dates, setDates] = useState(true);

  return (
    <div className="mx-auto flex max-w-[1180px] flex-col gap-[26px] px-4 pb-28 pt-8 md:px-0">
      <header>
        <h1 className="m-0 text-[clamp(2rem,6vw,44px)] font-black leading-[1.08] tracking-[-.02em] text-encre">Style guide</h1>
        <p className="m-0 mt-2 text-[15px] text-texte-discret">Les pièces de My Semisto. Une feature se construit avec elles, sans en inventer de nouvelles.</p>
      </header>

      <Section numero="01" titre="Couleurs" description="Une couleur sert toujours le même rôle. Aucune autre valeur dans le code : uniquement ces jetons.">
        {(Object.keys(POLES) as Pole[]).map((p) => (
          <Piece key={p} nom={`PoleChip pole="${p}"`}>
            <PoleChip pole={p} />
          </Piece>
        ))}
      </Section>

      <Section numero="02" titre="Typographie" description="Lato partout ; le serif est réservé aux contenus éditoriaux.">
        <div className="flex flex-col gap-2">
          <span className="text-[44px] font-black leading-[1.08] tracking-[-.02em] text-encre">Mes projets</span>
          <span className="text-[19px] font-black text-encre">Cette semaine</span>
          <span className="text-[17px] font-black text-encre">Participants</span>
          <span className="text-[15px] text-encre">On plante samedi à Beauvechain, viens avec tes bottes.</span>
          <span className="text-[13px] text-texte-discret">Ajouté par Camille · il y a 2 h</span>
          <span className="text-[11px] font-black uppercase tracking-[.12em] text-texte-discret">Nouveau · paru le 24 novembre</span>
          <span className="text-[30px] font-black tabular-nums text-encre">1 284,50 €</span>
        </div>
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
        <Piece nom='Button variant="danger"' note="Clore ou supprimer ; confirmation si irréversible.">
          <Button variant="danger">Terminer la réunion</Button>
        </Piece>
        <Piece large nom="PageHeaderActions" note="En-tête de page : tout à 29 px.">
          <PageHeaderActions>
            <Button enTete icone={AGENDA}>Ajouter à mon agenda</Button>
            <IconButton label="Modifier">{CRAYON}</IconButton>
            <Button variant="create" enTete>Nouvelle tâche</Button>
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
        <Piece nom="Avatar size=22"><Avatar name="Margot Lenoir" size={22} /></Piece>
        <Piece nom="Avatar size=26"><Avatar name="Youssef Benali" size={26} /></Piece>
        <Piece nom="Avatar size=36"><Avatar name="Camille Delvaux" size={36} /></Piece>
        <Piece nom="Avatar present" note="Présent·e, en ligne."><Avatar name="Camille Delvaux" size={30} present /></Piece>
        <Piece nom="AvatarStack max=3" note="Trois visages puis +N.">
          <AvatarStack names={["Margot Lenoir", "Youssef Benali", "Camille Delvaux", "Léa Martin", "Noé Petit"]} />
        </Piece>
      </Section>

      <Section numero="06" titre="Cartes et tuiles" description="La carte blanche porte une section. Les tuiles pastel un chiffre clé. La carte sombre, un seul point fort par écran.">
        <Piece nom="Card" note="Rayon 22, ombre douce, sans bordure.">
          <div className="w-[260px] rounded-carte bg-canevas p-3">
            <Card titre="Participants" compteur="3 oui">
              <p className="m-0 text-[13px] text-texte-discret">Contenu de la section.</p>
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
          <SearchSelect etiquette="Projet" etiquetteVisible="text-[12.5px] font-black text-encre" options={PROJETS} valeur={projet} onChoisir={setProjet} className="w-[260px]" />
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
