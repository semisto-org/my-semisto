import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { createBrowserRouter, Navigate, RouterProvider } from "react-router";
import { ApiError } from "../api/client";
import { UpdateNotice } from "./UpdateNotice";
import { Accueil } from "../pages/Accueil";
import { Contacts } from "../pages/contacts/Contacts";
import { Fiche as FicheContact } from "../pages/contacts/Fiche";
import { ModifierContact, NouveauContact } from "../pages/contacts/Formulaire";
import { Doublons as ContactsDoublons } from "../pages/contacts/Doublons";
import { Fusion as ContactsFusion } from "../pages/contacts/Fusion";
import { Requests as ContactRequests } from "../pages/contacts/Requests";
import { FollowUps as ContactFollowUps } from "../pages/contacts/FollowUps";
import { ToComplete as ContactsToComplete } from "../pages/contacts/ToComplete";
import { NetworkList, NetworkLists } from "../pages/contacts/NetworkList";
import { Dashboard as ContactDashboard } from "../pages/contacts/Dashboard";
import { Accueil as AdministratifAccueil } from "../pages/administratif/Accueil";
import { Caisse as AdministratifCaisse } from "../pages/administratif/Caisse";
import { Categories as AdministratifCategories } from "../pages/administratif/Categories";
import { Coda as AdministratifCoda } from "../pages/administratif/Coda";
import { Journal as AdministratifJournal } from "../pages/administratif/Journal";
import { Structures as AdministratifStructures } from "../pages/administratif/Structures";
import { Depenses as AdministratifDepenses } from "../pages/administratif/Depenses";
import { Echeancier as AdministratifEcheancier } from "../pages/administratif/Echeancier";
import { FraisKm as AdministratifFraisKm } from "../pages/administratif/FraisKm";
import { Membres as AdministratifMembres } from "../pages/administratif/Membres";
import { Promouvoir as AdministratifPromouvoir } from "../pages/administratif/Promouvoir";
import { Bareme as AdministratifBareme } from "../pages/administratif/Bareme";
import { Fournisseurs as AdministratifFournisseurs } from "../pages/administratif/Fournisseurs";
import { Peppol as AdministratifPeppol } from "../pages/administratif/Peppol";
import { Recettes as AdministratifRecettes } from "../pages/administratif/Recettes";
import { Exercices as AdministratifExercices } from "../pages/administratif/Exercices";
import { Mouvements as AdministratifMouvements } from "../pages/administratif/Mouvements";
import { Rapprochement as AdministratifRapprochement } from "../pages/administratif/Rapprochement";
import { Subsides as AdministratifSubsides } from "../pages/administratif/Subsides";
import { Tva as AdministratifTva } from "../pages/administratif/Tva";
import { TvaListing as AdministratifTvaListing } from "../pages/administratif/TvaListing";
import { Budget as AdministratifBudget } from "../pages/administratif/Budget";
import { Volontaires as AdministratifVolontaires } from "../pages/administratif/Volontaires";
import { Produits as AdministratifProduits } from "../pages/administratif/Produits";
import { Ventes as AdministratifVentes } from "../pages/administratif/Ventes";
import { Factures as AdministratifFactures } from "../pages/administratif/Factures";
import { ModelesFactures as AdministratifModelesFactures } from "../pages/administratif/ModelesFactures";
import { Assemblees as AdministratifAssemblees } from "../pages/administratif/Assemblees";
import { Gouvernance as AdministratifGouvernance } from "../pages/administratif/Gouvernance";
import { Activites as AcademyActivites } from "../pages/academy/Activites";
import { DocumentsAcademy } from "../pages/academy/lentille/DocumentsAcademy";
import { TachesAcademy } from "../pages/academy/lentille/TachesAcademy";
import { Nouvelle as AcademyNouvelle } from "../pages/academy/nouvelle/Nouvelle";
import { Fiche as AcademyFicheContact } from "../pages/academy/contacts/Fiche";
import { Nouveau as AcademyNouveauContact } from "../pages/academy/contacts/Nouveau";
import { Modifier as AcademyModifierContact } from "../pages/academy/contacts/Modifier";
import { TypeFiche as AcademyTypeFiche } from "../pages/academy/TypeFiche";
import { TypeNouveau as AcademyTypeNouveau } from "../pages/academy/TypeNouveau";
import { Types as AcademyTypes } from "../pages/academy/Types";
import { TypeWorkflow as AcademyTypeWorkflow } from "../pages/academy/TypeWorkflow";
import { TypeCouts as AcademyTypeCouts } from "../pages/academy/TypeCouts";
import { TypeSessions as AcademyTypeSessions } from "../pages/academy/TypeSessions";
import { Formateurs as AcademyFormateurs } from "../pages/academy/annuaire/Formateurs";
import { Compare as AcademyVenueCompare } from "../pages/academy/venues/Compare";
import { SettingsVenueRedirect, VenueSpace } from "../pages/academy/venues/VenueSpace";
import { Venue as AcademyVenue } from "../pages/academy/venues/Venue";
import { VenueForm as AcademyVenueForm } from "../pages/academy/venues/VenueForm";
import { Venues as AcademyVenues } from "../pages/academy/venues/Venues";
import { Participants as AcademyParticipants } from "../pages/academy/annuaire/Participants";
import { Reseau as AcademyReseau } from "../pages/academy/annuaire/Reseau";
import { JourJ as AcademyJourJ } from "../pages/academy/JourJ";
import { Prix as AcademyPrix } from "../pages/academy/Prix";
import { Reglages as AcademyReglages } from "../pages/academy/Reglages";
import { Apercu as AcademyApercu } from "../pages/academy/Apercu";
import { Seance as AcademySeance } from "../pages/academy/Seance";
import { Workflow as AcademyWorkflow } from "../pages/academy/Workflow";
import { Presences as AcademyPresences } from "../pages/academy/Presences";
import { SessionReponses } from "../pages/academy/SessionReponses";
import { SessionRetours } from "../pages/academy/SessionRetours";
import { Emails as AcademyEmails } from "../pages/academy/Emails";
import { SessionDocuments as AcademySessionDocuments } from "../pages/academy/SessionDocuments";
import { EmailEcrire as AcademyEmailEcrire } from "../pages/academy/EmailEcrire";
import { EmailMessage as AcademyEmailMessage } from "../pages/academy/EmailMessage";
import { Budget as AcademyBudget } from "../pages/academy/Budget";
import { Program as AcademyProgram } from "../pages/academy/Program";
import { Finances as AcademyBilan } from "../pages/academy/Finances";
import { SessionTaches as AcademySessionTaches } from "../pages/academy/SessionTaches";
import { Finances as AcademyFinances } from "../pages/academy/reporting/Finances";
import { Channels as AcademyChannels } from "../pages/academy/reporting/Channels";
import { Remplissage as AcademyRemplissage } from "../pages/academy/reporting/Remplissage";
import { Session as AcademySession } from "../pages/academy/Session";
import { Registration as AcademyRegistration } from "../pages/academy/Registration";
import { CodesPromo as AcademyCodesPromo } from "../pages/academy/carnet/CodesPromo";
import { BonsCadeaux as AcademyBonsCadeaux } from "../pages/academy/carnet/BonsCadeaux";
import { Idees as AcademyIdees } from "../pages/academy/carnet/Idees";
import { IdeeFiche as AcademyIdeeFiche } from "../pages/academy/carnet/IdeeFiche";
import { CodePromoFiche as AcademyCodePromoFiche } from "../pages/academy/carnet/CodePromoFiche";
import { Experience as AcademyExperience } from "../pages/academy/Experience";
import { ExperienceDate as AcademyExperienceDate } from "../pages/academy/ExperienceDate";
import { ExperienceConvention as AcademyExperienceConvention } from "../pages/academy/ExperienceConvention";
import { ExperienceFormateurs as AcademyExperienceFormateurs } from "../pages/academy/ExperienceFormateurs";
import { ExperienceRepartition as AcademyExperienceRepartition } from "../pages/academy/ExperienceRepartition";
import { CongesScolaires } from "../pages/CongesScolaires";
import { MesHeures } from "../pages/MesHeures";
import { ModifierTimesheet } from "../pages/ModifierTimesheet";
import { ActiviteDuHub } from "../pages/ActiviteDuHub";
import { Essentiel } from "../pages/Essentiel";
import { ActiviteDeLaPersonne, MonActivite } from "../pages/MonActivite";
import { TachesDeLaPersonne } from "../pages/TachesDeLaPersonne";
import { Signets } from "../pages/Signets";
import { Tout, ToutEcran } from "../pages/Tout";
import { Rapports, RapportAVenir, RapportEnRetard, RapportNonAssignes } from "../pages/rapports/Rapports";
import { RapportActivitePersonne, RapportTachesPersonne } from "../pages/rapports/RapportsParPersonne";
import { RapportDebit } from "../pages/rapports/RapportDebit";
import { RapportTimesheets } from "../pages/rapports/RapportTimesheets";
import { RapportFrise } from "../pages/rapports/RapportFrise";
import { RapportFinances } from "../pages/rapports/RapportFinances";
import { RapportCollines } from "../pages/rapports/RapportCollines";
import { JetonsApi as CompteJetons, MotDePasse as CompteMotDePasse } from "../pages/compte/CompteSecurite";
import { Notifications as CompteNotifications, Preferences as ComptePreferences, Profil as CompteProfil } from "../pages/compte/Compte";
import { Personnes as HubReglagesPersonnes } from "../pages/hub/Personnes";
import { Categories as HubReglagesCategories } from "../pages/hub/Categories";
import { ChoixDuHub } from "../pages/hub/ChoixDuHub";
import { CategoriesFinancieres as HubReglagesCategoriesFinancieres } from "../pages/hub/CategoriesFinancieres";
import { Groupes as HubReglagesGroupes } from "../pages/hub/Groupes";
import { FinancesSettings, GoogleCalendarSettings, LanguageSettings, TaxSettings, WelcomeScreenSettings } from "../pages/hub/SimpleSettings";
import { Mailboxes as HubMailboxes } from "../pages/hub/Mailboxes";
import { Terranova as HubTerranova } from "../pages/hub/Terranova";
import { NovaSettings } from "../pages/hub/NovaSettings";
import { NovaUsage } from "../pages/hub/NovaUsage";
import { Adminland } from "../pages/hub/Adminland";
import { ApiTokens } from "../pages/hub/ApiTokens";
import { SettingsHome } from "../pages/hub/SettingsHome";
import { ReassignWork } from "../pages/hub/ReassignWork";
import { Emails as HubEmails, Exports as HubExports, Trash as HubTrash } from "../pages/hub/HubData";
import { Modeles as HubReglagesModeles } from "../pages/hub/Modeles";
import { ModeleDeProjet as HubReglagesModele } from "../pages/hub/ModeleDeProjet";
import { ModelesListes as HubReglagesModelesListes } from "../pages/hub/ModelesListes";
import { SemosOutlets as HubSettingsSemosOutlets } from "../pages/hub/SemosOutlets";
import { Marketplace as HubSettingsMarketplace } from "../pages/hub/Marketplace";
import { Notebooks as HubSettingsNotebooks } from "../pages/hub/Notebooks";
import { NotebookTeam as HubSettingsNotebookTeam } from "../pages/hub/NotebookTeam";
import { NotebookRequests as HubSettingsNotebookRequests } from "../pages/hub/NotebookRequests";
import { Outils as HubReglagesOutils } from "../pages/hub/Outils";
import { Poles as HubReglagesPoles } from "../pages/hub/Poles";
import { ProjetsHub as HubReglagesProjets } from "../pages/hub/ProjetsHub";
import { TypesReunion as HubReglagesTypesReunion } from "../pages/hub/TypesReunion";
import { ExperienceMessages as AcademyExperienceMessages } from "../pages/academy/ExperienceMessages";
import { ExperienceFil as AcademyExperienceFil } from "../pages/academy/ExperienceFil";
import { Agenda } from "../pages/Agenda";
import { Meeting } from "../pages/meetings/Meeting";
import { MeetingVoices } from "../pages/meetings/MeetingVoices";
import { EventEdit, EventNew } from "../pages/events/Events";
import { FormulaireInscription } from "../pages/events/FormulaireInscription";
import { InscriptionsEvenement } from "../pages/events/Inscriptions";
import { Meetings } from "../pages/meetings/Meetings";
import { MeetingType } from "../pages/meetings/MeetingType";
import { Decisions } from "../pages/Decisions";
import { Erreur } from "../pages/Erreur";
import { Introuvable } from "../pages/Introuvable";
import { Marketplace } from "../pages/Marketplace";
import { MarketplaceListing } from "../pages/marketplace/MarketplaceListing";
import { MarketplaceListingForm } from "../pages/marketplace/MarketplaceListingForm";
import { MarketplaceOrder } from "../pages/marketplace/MarketplaceOrder";
import { MarketplaceOrders } from "../pages/marketplace/MarketplaceOrders";
import { Relecture } from "../pages/marketplace/Relecture";
import { Mail } from "../pages/mail/Mail";
import { Messagerie } from "../pages/messagerie/Messagerie";
import { BrouillonLibre } from "../pages/BrouillonLibre";
import { MesTaches } from "../pages/MesTaches";
import { DesignSystem } from "../pages/DesignSystem";
import { BrouillonPartage } from "../pages/BrouillonPartage";
import { MesBrouillons } from "../pages/MesBrouillons";
import { HistoriqueNotifications } from "../pages/HistoriqueNotifications";
import { NouveauProjet } from "../pages/NouveauProjet";
import { DossierDeProjets } from "../pages/DossierDeProjets";
import { Projets } from "../pages/Projets";
import { PersonnesDuProjet } from "../pages/projet/PersonnesDuProjet";
import { CorbeilleDuProjetPage, ElementsArchivesDuProjetPage } from "../pages/projet/ElementsDuProjet";
import { ProjetsArchives } from "../pages/projet/ProjetsArchives";
import { ReglagesDuProjet } from "../pages/projet/ReglagesDuProjet";
import { ReglagesOutil } from "../pages/projet/ReglagesOutil";
import { Taches as TachesDuProjet } from "../pages/projet/Taches";
import { SectionTaches } from "../pages/projet/TachesCartes";
import { ModelesDeListe } from "../pages/projet/ModelesDeListe";
import { AccueilDuProjet } from "../pages/projet/AccueilDuProjet";
import { Reporting as ReportingDuProjet } from "../pages/projet/Reporting";
import { Documents } from "../pages/projet/Documents";
import { Document as DocumentDuProjet } from "../pages/projet/Document";
import { ModifierDocument, NouveauDocument } from "../pages/projet/DocumentEcrire";
import { ModifierDossier, NouveauDossier } from "../pages/projet/DossierEcrire";
import { EnvoyerFichiers } from "../pages/projet/EnvoyerFichiers";
import { Fichier as FichierDuProjet } from "../pages/projet/Fichier";
import { LienCloud } from "../pages/projet/LienCloud";
import { BoiteDuProjetPage, TransfertDuProjetPage } from "../pages/projet/Transferts";
import { NouveauLienCloud } from "../pages/projet/LienCloudEcrire";
import { Messages as MessagesDuProjet } from "../pages/projet/Messages";
import { CategoriesDeMessages } from "../pages/projet/CategoriesDeMessages";
import { Message as MessageDuProjet } from "../pages/projet/Message";
import { ModifierMessage, NouveauMessage } from "../pages/projet/MessageEcrire";
import { TodoDetail } from "../pages/projet/TodoDetail";
import { TodolistPage } from "../pages/projet/TodolistPage";
import { TableauDeCartes } from "../pages/projet/TableauDeCartes";
import { CarteEcrire } from "../pages/projet/CarteEcrire";
import { ColonneDeCartes } from "../pages/projet/ColonneDeCartes";
import { Carte as CarteDuProjet } from "../pages/projet/Carte";
import { NewRetrospective, Retrospectives } from "../pages/projet/Retrospectives";
import { Retrospective } from "../pages/projet/Retrospective";
import { Recherche } from "../pages/Recherche";
import { MesSemos } from "../pages/semos/MesSemos";
import { Carnets } from "../pages/membre/Carnets";
import { CarnetLiseuse } from "../pages/membre/CarnetLiseuse";
import { AtelierCarnets } from "../pages/membre/AtelierCarnets";
import { ProposerCarnet } from "../pages/membre/ProposerCarnet";
import { SujetsDemandes } from "../pages/membre/SujetsDemandes";
import { EngagementMission } from "../pages/membre/EngagementMission";
import { HeroDuMois } from "../pages/membre/HeroDuMois";
import { QueteBienvenue } from "../pages/membre/QueteBienvenue";
import { FormulaireMission } from "../pages/membre/FormulaireMission";
import { GererMission } from "../pages/membre/GererMission";
import { MissionMembre } from "../pages/membre/MissionMembre";
import { Missions } from "../pages/membre/Missions";
import { ParcoursHero } from "../pages/membre/ParcoursHero";
import { Positionnement } from "../pages/membre/Positionnement";
import { ProposerMission } from "../pages/membre/ProposerMission";
import { MonAdhesion } from "../pages/membre/MonAdhesion";
import { AssembleeMembre } from "../pages/membre/AssembleeMembre";
import { MonHerbier } from "../pages/membre/MonHerbier";
import { MemberActivities } from "../pages/membre/MemberActivities";
import { MemberActivity } from "../pages/membre/MemberActivity";
import { EspaceFormateur } from "../pages/membre/EspaceFormateur";
import { ActiviteFormateur } from "../pages/membre/ActiviteFormateur";
import { Experience } from "../pages/membre/Experience";
import { ExperienceSession } from "../pages/membre/ExperienceSession";
import { ExperienceConversation } from "../pages/membre/ExperienceConversation";
import { ExperiencePresences } from "../pages/membre/ExperiencePresences";
import { ExperienceFrais } from "../pages/membre/ExperienceFrais";
import { Annuaire } from "../pages/membre/Annuaire";
import { Nursery } from "../pages/membre/Nursery";
import { FicheMembre } from "../pages/membre/FicheMembre";
import { MaCarte } from "../pages/membre/MaCarte";
import { MonProfil } from "../pages/membre/MonProfil";
import { EnBref as FinancesEnBref } from "../pages/finances/EnBref";
import { NouvelleDepensePrevue } from "../pages/finances/NouvelleDepensePrevue";
import { Pieces as FinancesPieces } from "../pages/finances/Pieces";
import { Poles as FinancesPoles } from "../pages/finances/Poles";
import { RecettesDepenses } from "../pages/finances/RecettesDepenses";
import { Semos as FinancesSemos } from "../pages/finances/Semos";
import { Decider as FinancesDecider } from "../pages/finances/Decider";
import { CoutsBudget as FinancesCoutsBudget } from "../pages/finances/CoutsBudget";
import { Kilometres as FinancesKilometres } from "../pages/finances/Kilometres";
import { Methode as FinancesMethode } from "../pages/finances/Methode";
import { Tresorerie as FinancesTresorerie } from "../pages/finances/Tresorerie";
import { SendSemos } from "../pages/semos/SendSemos";
import { SemosCharter } from "../pages/semos/SemosCharter";
import { SemosGuide, SemosGuideChapter } from "../pages/semos/SemosGuide";
import { SemosOutlet } from "../pages/semos/SemosOutlet";
import { NouvelleDuMois } from "../pages/membre/NouvelleDuMois";
import { FusionPersonnes } from "../pages/network/FusionPersonnes";
import { NovaReseau } from "../pages/network/NovaReseau";
import { PrisesIdentite } from "../pages/network/PrisesIdentite";
import { FicheHub, NouveauHubPage, ReseauHubs } from "../pages/network/Reseau";
import { Sondage } from "../pages/outils/Sondage";
import { Sondages } from "../pages/outils/Sondages";
import { Outils } from "../pages/outils/Outils";
import { Chatbots } from "../pages/chats/Chatbots";
import { ModifierSondage, NouveauSondage } from "../pages/outils/FormulaireSondage";
import { Bienvenue } from "../pages/bienvenue/Bienvenue";
import { Shell } from "./Shell";
import { PlaybookAccueil, PlaybookChapitre, PlaybookHistorique, PlaybookPage } from "../pages/playbook/Playbook";
import { PlaybookChapitreModifier, PlaybookChapitreNouveau, PlaybookCorbeille, PlaybookPageModifier, PlaybookPageNouvelle } from "../pages/playbook/PlaybookEcrire";
import { Bibliotheque } from "../pages/bibliotheque/Bibliotheque";
import { MessagesDuCollectif } from "../pages/messages/MessagesDuCollectif";
import { MessageDuCollectif } from "../pages/messages/MessageDuCollectif";
import { ModifierMessageDuCollectif, NouveauMessageDuCollectif } from "../pages/messages/EcrireMessageDuCollectif";
import { VisionneuseDocument, VisionneuseFichier, VisionneuseLien } from "../pages/bibliotheque/Visionneuse";
import { CorbeilleBibliotheque } from "../pages/bibliotheque/Corbeille";
import { ProjectionReunion } from "../pages/meetings/vue/Projection";

export const routes = [
  // L'écran projeté d'une réunion : sans coquille, rien que la slide.
  { path: "/meetings/:id/projection", element: <ProjectionReunion />, errorElement: <Erreur /> },
  {
    path: "/",
    element: <Shell />,
    errorElement: <Erreur />,
    children: [
      { index: true, element: <Accueil /> },
      { path: "my/tasks", element: <MesTaches /> },
      { path: "design-system/*", element: <DesignSystem /> },
      { path: "styleguide/*", element: <Navigate to="/design-system" replace /> },
      { path: "notes", element: <Navigate to="/" replace /> },
      { path: "agenda", element: <Agenda /> },
      { path: "decisions", element: <Decisions /> },
      { path: "meetings", element: <Meetings /> },
      { path: "meetings/types/:id", element: <MeetingType /> },
      { path: "meetings/:id", element: <Meeting /> },
      { path: "meetings/:id/voices", element: <MeetingVoices /> },
      { path: "events/new", element: <EventNew /> },
      { path: "events/:eventId/edit", element: <EventEdit /> },
      { path: "events/:eventId/registration-form", element: <FormulaireInscription /> },
      { path: "events/:id", element: <Meeting /> },
      { path: "events/:eventId/registrations", element: <InscriptionsEvenement /> },
      { path: "hubs", element: <ChoixDuHub /> },
      // Hub info lives on `/` (no per-hub page). Old links land on Accueil.
      { path: "hubs/:id", element: <Navigate to="/" replace /> },
      { path: "projects", element: <Projets /> },
      { path: "projects/new", element: <NouveauProjet /> },
      { path: "projects/archives", element: <ProjetsArchives /> },
      { path: "projects/folders/:id", element: <DossierDeProjets /> },
      { path: "projects/:id", element: <AccueilDuProjet /> },
      { path: "projects/:id/people", element: <PersonnesDuProjet /> },
      { path: "projects/:id/trash", element: <CorbeilleDuProjetPage /> },
      { path: "projects/:id/archived-items", element: <ElementsArchivesDuProjetPage /> },
      { path: "projects/:id/settings", element: <ReglagesDuProjet /> },
      { path: "projects/:id/settings/tools/:outilId", element: <ReglagesOutil /> },
      { path: "projects/:id/tasks", element: <TachesDuProjet /> },
      { path: "projects/:id/tasks/hill-chart", element: <Navigate to=".." relative="path" replace /> },
      { path: "projects/:id/tasks/hill-chart/snapshots/:instantaneId", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projects/:id/tasks/templates", element: <ModelesDeListe /> },
      { path: "projects/:id/messages", element: <MessagesDuProjet /> },
      { path: "projects/:id/messages/new", element: <NouveauMessage /> },
      { path: "projects/:id/messages/categories", element: <CategoriesDeMessages /> },
      { path: "projects/:id/messages/:messageId", element: <MessageDuProjet /> },
      { path: "projects/:id/messages/:messageId/edit", element: <ModifierMessage /> },
      { path: "projects/:id/todos/:todoId", element: <TodoDetail /> },
      { path: "projects/:id/todolists/:todolistId", element: <TodolistPage /> },
      // « Tâches » du collectif, hors projet : les mêmes écrans, sans projet dans la route.
      // Une carte par liste ; la liste et ses tâches s'ouvrent en modale par-dessus (TachesCartes.tsx).
      { path: "tasks", element: <SectionTaches /> },
      { path: "tasks/todolists/:todolistId", element: <SectionTaches /> },
      { path: "tasks/todos/:todoId", element: <SectionTaches /> },
      // « Discussions » du collectif, hors projet.
      { path: "messages", element: <MessagesDuCollectif /> },
      { path: "messages/new", element: <NouveauMessageDuCollectif /> },
      { path: "messages/categories", element: <CategoriesDeMessages /> },
      { path: "messages/:messageId", element: <MessageDuCollectif /> },
      { path: "messages/:messageId/edit", element: <ModifierMessageDuCollectif /> },
      { path: "projects/:id/card-tables/:tableId", element: <TableauDeCartes /> },
      { path: "projects/:id/card-tables/:tableId/cards/new", element: <CarteEcrire /> },
      { path: "projects/:id/columns/:colonneId", element: <ColonneDeCartes /> },
      { path: "projects/:id/cards/:carteId", element: <CarteDuProjet /> },
      { path: "projects/:id/retrospectives", element: <Retrospectives /> },
      { path: "projects/:id/retrospectives/new", element: <NewRetrospective /> },
      { path: "projects/:id/retrospectives/:retroId", element: <Retrospective /> },
      { path: "projects/:id/documents/:dossierId?", element: <Documents /> },
      { path: "projects/:id/documents/new", element: <NouveauDocument /> },
      { path: "projects/:id/documents/document/:documentId", element: <DocumentDuProjet /> },
      { path: "projects/:id/documents/document/:documentId/edit", element: <ModifierDocument /> },
      { path: "projects/:id/documents/file/:uploadId", element: <FichierDuProjet /> },
      { path: "projects/:id/documents/files/new", element: <EnvoyerFichiers /> },
      { path: "projects/:id/documents/link/:linkId", element: <LienCloud /> },
      { path: "projects/:id/inboxes/:inboxId", element: <BoiteDuProjetPage /> },
      { path: "projects/:id/forwards/:forwardId", element: <TransfertDuProjetPage /> },
      { path: "projects/:id/documents/links/new", element: <NouveauLienCloud /> },
      { path: "projects/:id/documents/folders/new", element: <NouveauDossier /> },
      { path: "projects/:id/documents/folder/:folderId/edit", element: <ModifierDossier /> },
      // Old project « Activité » bookmarks land on the project home.
      { path: "projects/:id/activity", element: <Navigate to=".." relative="path" replace /> },
      { path: "projects/:id/activity/feed", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projects/:id/reporting", element: <ReportingDuProjet /> },
      // Un ancien outil Participants posé sur un projet qui n'est pas une session Academy : sa liste et la fiche d'une inscription.
      { path: "projects/:id/participants/:listeId", element: <AcademySession outil /> },
      { path: "projects/:id/participants/:listeId/registrations/:registrationId", element: <AcademyRegistration outil /> },
      // No dedicated page: deep links open the « Pour toi » side panel on home.
      { path: "notifications", element: <Navigate to="/" replace state={{ ouvrirPourToi: true }} /> },
      { path: "notifications/history", element: <HistoriqueNotifications /> },
      { path: "my/timesheets", element: <MesHeures /> },
      { path: "timesheets/:id/edit", element: <ModifierTimesheet /> },
      { path: "activity", element: <Essentiel /> },
      { path: "activity/feed", element: <ActiviteDuHub /> },
      { path: "my/activity", element: <MonActivite /> },
      { path: "people/:id/activity", element: <ActiviteDeLaPersonne /> },
      { path: "people/:id/tasks", element: <TachesDeLaPersonne /> },
      { path: "bookmarks", element: <Signets /> },
      { path: "everything", element: <Tout /> },
      { path: "reports", element: <Rapports /> },
      { path: "reports/upcoming", element: <RapportAVenir /> },
      { path: "reports/overdue", element: <RapportEnRetard /> },
      { path: "reports/unassigned", element: <RapportNonAssignes /> },
      { path: "reports/tasks", element: <RapportTachesPersonne /> },
      { path: "reports/activity", element: <RapportActivitePersonne /> },
      { path: "reports/throughput", element: <RapportDebit /> },
      { path: "reports/timesheets", element: <RapportTimesheets /> },
      { path: "reports/timeline", element: <RapportFrise /> },
      { path: "reports/finances", element: <RapportFinances /> },
      { path: "reports/hill-charts", element: <RapportCollines /> },
      { path: "everything/:screen", element: <ToutEcran /> },
      { path: "boosts", element: <Navigate to="/" replace /> },
      { path: "boosts/*", element: <Navigate to="/" replace /> },
      { path: "drafts", element: <MesBrouillons /> },
      { path: "drafts/new", element: <BrouillonLibre /> },
      { path: "drafts/:id", element: <BrouillonLibre /> },
      { path: "drafts/shared/:jeton", element: <BrouillonPartage /> },
      { path: "account", element: <CompteProfil /> },
      { path: "account/password", element: <CompteMotDePasse /> },
      { path: "account/language", element: <Navigate to="/account/preferences" replace /> },
      { path: "account/preferences", element: <ComptePreferences /> },
      { path: "account/notifications", element: <CompteNotifications /> },
      { path: "account/api_tokens", element: <CompteJetons /> },
      { path: "member", element: <Navigate to="/" replace /> },
      { path: "member/missions", element: <Missions /> },
      { path: "member/missions/journey", element: <ParcoursHero /> },
      { path: "member/missions/new", element: <FormulaireMission /> },
      { path: "member/missions/propose", element: <ProposerMission /> },
      { path: "member/missions/positioning", element: <Positionnement /> },
      { path: "member/missions/hero-month", element: <HeroDuMois /> },
      { path: "member/missions/welcome", element: <QueteBienvenue /> },
      { path: "member/missions/:id", element: <MissionMembre /> },
      { path: "member/missions/:id/edit", element: <FormulaireMission /> },
      { path: "member/missions/:id/manage", element: <GererMission /> },
      { path: "member/missions/:id/engagement", element: <EngagementMission /> },
      { path: "member/notebooks", element: <Carnets /> },
      { path: "member/notebooks/propose", element: <ProposerCarnet /> },
      { path: "member/notebooks/requests", element: <SujetsDemandes /> },
      { path: "member/notebooks/workshop", element: <AtelierCarnets /> },
      { path: "member/notebooks/:id", element: <CarnetLiseuse /> },
      { path: "member/herbarium", element: <MonHerbier /> },
      { path: "member/activities", element: <MemberActivities /> },
      { path: "member/activities/:id", element: <MemberActivity /> },
      { path: "member/trainer", element: <EspaceFormateur /> },
      { path: "member/trainer/:id", element: <ActiviteFormateur /> },
      { path: "member/experience", element: <Experience /> },
      { path: "member/experience/:id", element: <ExperienceSession /> },
      { path: "member/experience/:id/messages/:relayId", element: <ExperienceConversation /> },
      { path: "member/experience/:id/attendance", element: <ExperiencePresences /> },
      { path: "member/experience/:id/expenses", element: <ExperienceFrais /> },
      { path: "member/directory", element: <Annuaire />, children: [{ path: ":id", element: <FicheMembre /> }] },
      { path: "member/nursery", element: <Nursery /> },
      { path: "member/profile", element: <MonProfil /> },
      { path: "member/membership", element: <MonAdhesion /> },
      { path: "member/assemblies/:id", element: <AssembleeMembre /> },
      { path: "member/card", element: <MaCarte /> },
      { path: "semos", element: <MesSemos /> },
      { path: "semos/send", element: <SendSemos /> },
      { path: "semos/charter", element: <SemosCharter /> },
      { path: "semos/guide", element: <SemosGuide /> },
      { path: "semos/guide/:chapter", element: <SemosGuideChapter /> },
      { path: "news/:id", element: <NouvelleDuMois /> },
      { path: "search", element: <Recherche /> },
      { path: "network/hubs", element: <ReseauHubs /> },
      { path: "network/hubs/new", element: <NouveauHubPage /> },
      { path: "network/hubs/:id", element: <FicheHub key="fiche" /> },
      { path: "library", element: <Bibliotheque /> },
      { path: "library/folders/:dossierId", element: <Bibliotheque /> },
      { path: "library/trash", element: <CorbeilleBibliotheque /> },
      { path: "library/documents/:id", element: <VisionneuseDocument /> },
      { path: "library/files/:id", element: <VisionneuseFichier /> },
      { path: "library/links/:id", element: <VisionneuseLien /> },
      { path: "playbook", element: <PlaybookAccueil /> },
      { path: "playbook/chapters/:id", element: <PlaybookChapitre /> },
      { path: "playbook/pages/:id", element: <PlaybookPage /> },
      { path: "playbook/pages/:id/history", element: <PlaybookHistorique /> },
      { path: "network/nova", element: <NovaReseau /> },
      { path: "playbook/trash", element: <PlaybookCorbeille /> },
      { path: "playbook/chapters/new", element: <PlaybookChapitreNouveau /> },
      { path: "playbook/chapters/:id/edit", element: <PlaybookChapitreModifier /> },
      { path: "playbook/chapters/:id/pages/new", element: <PlaybookPageNouvelle /> },
      { path: "playbook/pages/:id/edit", element: <PlaybookPageModifier /> },
      { path: "marketplace", element: <Marketplace /> },
      { path: "marketplace/new", element: <MarketplaceListingForm key="new" /> },
      { path: "marketplace/orders", element: <MarketplaceOrders /> },
      { path: "marketplace/review", element: <Relecture /> },
      { path: "marketplace/orders/:id", element: <MarketplaceOrder /> },
      { path: "marketplace/semisto/:id", element: <SemosOutlet /> },
      { path: "marketplace/:id", element: <MarketplaceListing /> },
      { path: "marketplace/:id/edit", element: <MarketplaceListingForm key="edit" /> },
      { path: "tools", element: <Outils /> },
      { path: "tools/polls", element: <Sondages /> },
      { path: "network/impersonations", element: <PrisesIdentite /> },
      { path: "network/people-merges", element: <FusionPersonnes /> },
      { path: "hub/settings/people-merges", element: <FusionPersonnes portee="hub" /> },
      { path: "chats/:id/chatbots", element: <Chatbots /> },
      { path: "tools/polls/new", element: <NouveauSondage /> },
      { path: "tools/polls/:id", element: <Sondage /> },
      { path: "tools/polls/:id/edit", element: <ModifierSondage /> },
      { path: "contacts", element: <Contacts /> },
      { path: "contacts/new", element: <NouveauContact /> },
      { path: "contacts/requests", element: <ContactRequests /> },
      { path: "contacts/follow-ups", element: <ContactFollowUps /> },
      { path: "contacts/to-complete", element: <ContactsToComplete /> },
      { path: "contacts/lists", element: <NetworkLists /> },
      { path: "contacts/dashboard", element: <ContactDashboard /> },
      { path: "contacts/lists/:id", element: <NetworkList /> },
      { path: "contacts/:id", element: <FicheContact /> },
      { path: "contacts/:id/edit", element: <ModifierContact /> },
      { path: "contacts/duplicates", element: <ContactsDoublons /> },
      { path: "contacts/merge", element: <ContactsFusion /> },
      { path: "academy", element: <AcademyActivites /> },
      { path: "academy/sessions/new", element: <AcademyNouvelle /> },
      { path: "academy/types", element: <AcademyTypes /> },
      { path: "academy/types/new", element: <AcademyTypeNouveau /> },
      { path: "academy/types/:id", element: <AcademyTypeFiche /> },
      { path: "academy/types/:id/workflow", element: <AcademyTypeWorkflow /> },
      { path: "academy/types/:id/costs", element: <AcademyTypeCouts /> },
      { path: "academy/types/:id/sessions", element: <AcademyTypeSessions /> },
      { path: "academy/directory", element: <AcademyParticipants /> },
      { path: "academy/directory/participants", element: <Navigate to="/academy/directory" replace /> },
      { path: "academy/directory/trainers", element: <AcademyFormateurs /> },
      {
        path: "academy/directory/venues",
        element: <VenueSpace />,
        children: [
          { index: true, element: <AcademyVenues /> },
          { path: "compare", element: <AcademyVenueCompare /> },
          { path: "new", element: <AcademyVenueForm key="new" /> },
          { path: ":id", element: <AcademyVenue /> },
          { path: ":id/edit", element: <AcademyVenueForm key="edit" /> },
        ],
      },
      { path: "academy/directory/network", element: <AcademyReseau /> },
      { path: "academy/contacts/new", element: <AcademyNouveauContact /> },
      { path: "academy/contacts/:id", element: <AcademyFicheContact /> },
      { path: "academy/contacts/:id/edit", element: <AcademyModifierContact /> },
      { path: "academy/sessions/:id/attendance", element: <AcademyPresences /> },
      { path: "academy/sessions/:id/answers", element: <SessionReponses /> },
      { path: "academy/sessions/:id/feedback", element: <SessionRetours /> },
      { path: "academy/sessions/:id/emails", element: <AcademyEmails /> },
      { path: "academy/sessions/:id/documents", element: <AcademySessionDocuments /> },
      { path: "academy/sessions/:id/messages/new", element: <AcademyEmailEcrire /> },
      { path: "academy/sessions/:id/messages/:messageId", element: <AcademyEmailMessage /> },
      { path: "academy/sessions/:id/budget", element: <AcademyBudget /> },
      { path: "academy/sessions/:id/program", element: <AcademyProgram /> },
      { path: "academy/sessions/:id/finances", element: <AcademyBilan /> },
      { path: "academy/sessions/:id/tasks", element: <AcademySessionTaches /> },
      { path: "academy/sessions/:id/day-of", element: <AcademyJourJ /> },
      { path: "academy/sessions/:id/settings", element: <AcademyReglages /> },
      { path: "academy/sessions/:id/pricing", element: <AcademyPrix /> },
      { path: "academy/sessions/:id/overview", element: <AcademyApercu /> },
      { path: "academy/sessions/:id/classes/new", element: <AcademySeance /> },
      { path: "academy/sessions/:id/classes/:seanceId", element: <AcademySeance /> },
      { path: "academy/sessions/:id/workflow", element: <AcademyWorkflow /> },
      { path: "academy/reporting", element: <Navigate to="/academy/reporting/finances" replace /> },
      { path: "academy/reporting/finances", element: <AcademyFinances /> },
      { path: "academy/reporting/occupancy", element: <AcademyRemplissage /> },
      { path: "academy/reporting/channels", element: <AcademyChannels /> },
      { path: "academy/sessions/:id/registrations/:registrationId", element: <AcademyRegistration /> },
      { path: "academy/sessions/:id", element: <AcademySession /> },
      { path: "academy/tasks", element: <TachesAcademy /> },
      { path: "academy/documents/:dossierId?", element: <DocumentsAcademy /> },
      // The venues have one screen, in the directory (2026-12-30).
      { path: "academy/settings/venues", element: <SettingsVenueRedirect /> },
      { path: "academy/settings/venues/:id", element: <SettingsVenueRedirect /> },
      { path: "academy/ideas", element: <AcademyIdees /> },
      { path: "academy/ideas/new", element: <AcademyIdeeFiche /> },
      { path: "academy/ideas/:id", element: <AcademyIdeeFiche /> },
      { path: "academy/settings/promo-codes", element: <AcademyCodesPromo /> },
      { path: "academy/gift-vouchers", element: <AcademyBonsCadeaux /> },
      { path: "academy/settings/promo-codes/new", element: <AcademyCodePromoFiche /> },
      { path: "academy/settings/promo-codes/:id", element: <AcademyCodePromoFiche /> },
      { path: "academy/experience", element: <AcademyExperience /> },
      { path: "academy/experience/trainers", element: <AcademyExperienceFormateurs /> },
      { path: "academy/experience/convention", element: <AcademyExperienceConvention /> },
      { path: "academy/experience/share-rules", element: <AcademyExperienceRepartition /> },
      { path: "academy/experience/messages", element: <AcademyExperienceMessages /> },
      { path: "academy/experience/messages/:id", element: <AcademyExperienceFil /> },
      { path: "academy/experience/:id", element: <AcademyExperienceDate /> },
      { path: "finances", element: <FinancesEnBref /> },
      { path: "finances/treasury", element: <FinancesTresorerie /> },
      { path: "finances/planned-expenses/new", element: <NouvelleDepensePrevue /> },
      { path: "finances/ledger", element: <RecettesDepenses /> },
      { path: "finances/records", element: <FinancesPieces /> },
      { path: "finances/poles", element: <FinancesPoles /> },
      { path: "finances/semos", element: <FinancesSemos /> },
      { path: "finances/decide", element: <FinancesDecider /> },
      { path: "finances/costs-and-budget", element: <FinancesCoutsBudget /> },
      { path: "finances/mileage", element: <FinancesKilometres /> },
      { path: "finances/method", element: <FinancesMethode /> },
      { path: "administration", element: <AdministratifAccueil /> },
      { path: "administration/expenses", element: <AdministratifDepenses /> },
      { path: "administration/mileage", element: <AdministratifFraisKm /> },
      { path: "administration/suppliers", element: <AdministratifFournisseurs /> },
      { path: "administration/revenues", element: <AdministratifRecettes /> },
      { path: "administration/fiscal-years", element: <AdministratifExercices /> },
      { path: "administration/transactions", element: <AdministratifMouvements /> },
      { path: "administration/reconciliation", element: <AdministratifRapprochement /> },
      { path: "administration/vat", element: <AdministratifTva /> },
      { path: "administration/vat/listing", element: <AdministratifTvaListing /> },
      { path: "administration/budget", element: <AdministratifBudget /> },
      { path: "administration/deadlines", element: <AdministratifEcheancier /> },
      { path: "administration/products", element: <AdministratifProduits /> },
      { path: "administration/sales", element: <AdministratifVentes /> },
      { path: "administration/invoices", element: <AdministratifFactures /> },
      { path: "administration/invoice-templates", element: <AdministratifModelesFactures /> },
      { path: "administration/cash", element: <AdministratifCaisse /> },
      { path: "administration/volunteers", element: <AdministratifVolontaires /> },
      { path: "administration/peppol", element: <AdministratifPeppol /> },
      { path: "administration/structures", element: <AdministratifStructures /> },
      { path: "administration/categories", element: <AdministratifCategories /> },
      { path: "administration/coda", element: <AdministratifCoda /> },
      { path: "administration/journal", element: <AdministratifJournal /> },
      { path: "administration/subsidies", element: <AdministratifSubsides /> },
      { path: "administration/members", element: <AdministratifMembres /> },
      { path: "administration/assemblies", element: <AdministratifAssemblees /> },
      { path: "administration/governance", element: <AdministratifGouvernance /> },
      { path: "administration/members/promote", element: <AdministratifPromouvoir /> },
      { path: "administration/members/fee-scale", element: <AdministratifBareme /> },
      { path: "welcome/:step?", element: <Bienvenue /> },
      { path: "school-holidays", element: <CongesScolaires /> },
      { path: "hub/settings/people", element: <HubReglagesPersonnes /> },
      { path: "hub/settings/groups", element: <HubReglagesGroupes /> },
      { path: "hub/settings", element: <SettingsHome /> },
      { path: "hub/settings/language", element: <LanguageSettings /> },
      { path: "hub/settings/finances", element: <FinancesSettings /> },
      { path: "hub/settings/taxes", element: <TaxSettings /> },
      { path: "hub/settings/welcome-screen", element: <WelcomeScreenSettings /> },
      { path: "hub/settings/google-calendar", element: <GoogleCalendarSettings /> },
      { path: "hub/settings/mailboxes", element: <HubMailboxes /> },
      { path: "hub/settings/terranova", element: <HubTerranova /> },
      { path: "hub/settings/nova", element: <NovaSettings /> },
      { path: "hub/settings/nova-usage", element: <NovaUsage /> },
      { path: "hub/settings/adminland", element: <Adminland /> },
      { path: "hub/settings/api-tokens", element: <ApiTokens /> },
      { path: "hub/settings/reassign", element: <ReassignWork /> },
      { path: "hub/settings/exports", element: <HubExports /> },
      { path: "hub/settings/trash", element: <HubTrash /> },
      { path: "hub/settings/emails", element: <HubEmails /> },
      { path: "hub/settings/poles", element: <HubReglagesPoles /> },
      { path: "hub/settings/tools", element: <HubReglagesOutils /> },
      { path: "hub/settings/message-categories", element: <HubReglagesCategories /> },
      { path: "hub/settings/finance-categories", element: <HubReglagesCategoriesFinancieres /> },
      { path: "hub/settings/meeting-types", element: <HubReglagesTypesReunion /> },
      { path: "hub/settings/projects", element: <HubReglagesProjets /> },
      { path: "hub/settings/templates", element: <HubReglagesModeles /> },
      { path: "hub/settings/templates/:id", element: <HubReglagesModele /> },
      { path: "hub/settings/list-templates", element: <HubReglagesModelesListes /> },
      { path: "hub/settings/semos-outlets", element: <HubSettingsSemosOutlets /> },
      { path: "hub/settings/marketplace", element: <HubSettingsMarketplace /> },
      { path: "hub/settings/notebooks", element: <HubSettingsNotebooks /> },
      { path: "hub/settings/notebook-team", element: <HubSettingsNotebookTeam /> },
      { path: "hub/settings/notebook-requests", element: <HubSettingsNotebookRequests /> },
      { path: "mail/*", element: <Mail /> },
      { path: "messaging/threads", element: <Messagerie vue="fils" /> },
      { path: "messaging/saved", element: <Messagerie vue="gardes" /> },
      { path: "messaging/maps/:mapId/client/thread/:root", element: <Messagerie mapSide="client" /> },
      { path: "messaging/maps/:mapId/client", element: <Messagerie mapSide="client" /> },
      { path: "messaging/maps/:mapId/thread/:root", element: <Messagerie /> },
      { path: "messaging/maps/:mapId", element: <Messagerie /> },
      { path: "messaging/:place/:id/thread/:root", element: <Messagerie /> },
      { path: "messaging/:place?/:id?", element: <Messagerie /> },
      { path: "*", element: <Introuvable /> },
    ],
  },
];

export function makeQueryClient() {
  return new QueryClient({
    defaultOptions: {
      queries: {
        // Une erreur d'accès ne se règle pas en réessayant.
        retry: (count, error) => !(error instanceof ApiError && error.status < 500) && count < 2,
      },
    },
  });
}

const router = createBrowserRouter(routes, { basename: "/app" });
const queryClient = makeQueryClient();

export function App() {
  return (
    <QueryClientProvider client={queryClient}>
      <RouterProvider router={router} />
      <UpdateNotice />
    </QueryClientProvider>
  );
}
