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
import { Lieux as AcademyReglagesLieux } from "../pages/academy/lentille/Lieux";
import { LieuFiche as AcademyLieuFiche } from "../pages/academy/lentille/LieuFiche";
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
import { Lieux as AcademyLieux } from "../pages/academy/annuaire/Lieux";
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
      { path: "taches", element: <MesTaches /> },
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
      { path: "projets", element: <Projets /> },
      { path: "projets/nouveau", element: <NouveauProjet /> },
      { path: "projets/archives", element: <ProjetsArchives /> },
      { path: "projets/dossiers/:id", element: <DossierDeProjets /> },
      { path: "projets/:id", element: <AccueilDuProjet /> },
      { path: "projets/:id/personnes", element: <PersonnesDuProjet /> },
      { path: "projets/:id/corbeille", element: <CorbeilleDuProjetPage /> },
      { path: "projets/:id/elements-archives", element: <ElementsArchivesDuProjetPage /> },
      { path: "projets/:id/reglages", element: <ReglagesDuProjet /> },
      { path: "projets/:id/reglages/outils/:outilId", element: <ReglagesOutil /> },
      { path: "projets/:id/taches", element: <TachesDuProjet /> },
      { path: "projets/:id/taches/hill-chart", element: <Navigate to=".." relative="path" replace /> },
      { path: "projets/:id/taches/hill-chart/instantanes/:instantaneId", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projets/:id/taches/modeles", element: <ModelesDeListe /> },
      { path: "projets/:id/messages", element: <MessagesDuProjet /> },
      { path: "projets/:id/messages/nouveau", element: <NouveauMessage /> },
      { path: "projets/:id/messages/categories", element: <CategoriesDeMessages /> },
      { path: "projets/:id/messages/:messageId", element: <MessageDuProjet /> },
      { path: "projets/:id/messages/:messageId/modifier", element: <ModifierMessage /> },
      { path: "projets/:id/todos/:todoId", element: <TodoDetail /> },
      { path: "projets/:id/todolists/:todolistId", element: <TodolistPage /> },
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
      { path: "projets/:id/tableaux/:tableId", element: <TableauDeCartes /> },
      { path: "projets/:id/tableaux/:tableId/cartes/nouvelle", element: <CarteEcrire /> },
      { path: "projets/:id/colonnes/:colonneId", element: <ColonneDeCartes /> },
      { path: "projets/:id/cartes/:carteId", element: <CarteDuProjet /> },
      { path: "projets/:id/retrospectives", element: <Retrospectives /> },
      { path: "projets/:id/retrospectives/new", element: <NewRetrospective /> },
      { path: "projets/:id/retrospectives/:retroId", element: <Retrospective /> },
      { path: "projets/:id/documents/:dossierId?", element: <Documents /> },
      { path: "projets/:id/documents/nouveau", element: <NouveauDocument /> },
      { path: "projets/:id/documents/document/:documentId", element: <DocumentDuProjet /> },
      { path: "projets/:id/documents/document/:documentId/modifier", element: <ModifierDocument /> },
      { path: "projets/:id/documents/fichier/:uploadId", element: <FichierDuProjet /> },
      { path: "projets/:id/documents/fichiers/nouveau", element: <EnvoyerFichiers /> },
      { path: "projets/:id/documents/lien/:linkId", element: <LienCloud /> },
      { path: "projets/:id/inboxes/:inboxId", element: <BoiteDuProjetPage /> },
      { path: "projets/:id/forwards/:forwardId", element: <TransfertDuProjetPage /> },
      { path: "projets/:id/documents/liens/nouveau", element: <NouveauLienCloud /> },
      { path: "projets/:id/documents/dossiers/nouveau", element: <NouveauDossier /> },
      { path: "projets/:id/documents/dossier/:folderId/modifier", element: <ModifierDossier /> },
      // Old project « Activité » bookmarks land on the project home.
      { path: "projets/:id/activite", element: <Navigate to=".." relative="path" replace /> },
      { path: "projets/:id/activite/fil", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projets/:id/reporting", element: <ReportingDuProjet /> },
      // Un ancien outil Participants posé sur un projet qui n'est pas une session Academy : sa liste et la fiche d'une inscription.
      { path: "projets/:id/participants/:listeId", element: <AcademySession outil /> },
      { path: "projets/:id/participants/:listeId/inscriptions/:registrationId", element: <AcademyRegistration outil /> },
      // No dedicated page: deep links open the « Pour toi » side panel on home.
      { path: "notifications", element: <Navigate to="/" replace state={{ ouvrirPourToi: true }} /> },
      { path: "notifications/historique", element: <HistoriqueNotifications /> },
      { path: "my/timesheets", element: <MesHeures /> },
      { path: "timesheets/:id/edit", element: <ModifierTimesheet /> },
      { path: "activity", element: <Essentiel /> },
      { path: "activity/fil", element: <ActiviteDuHub /> },
      { path: "my/activity", element: <MonActivite /> },
      { path: "people/:id/activity", element: <ActiviteDeLaPersonne /> },
      { path: "people/:id/tasks", element: <TachesDeLaPersonne /> },
      { path: "bookmarks", element: <Signets /> },
      { path: "everything", element: <Tout /> },
      { path: "rapports", element: <Rapports /> },
      { path: "rapports/a-venir", element: <RapportAVenir /> },
      { path: "rapports/retards", element: <RapportEnRetard /> },
      { path: "rapports/non-assignes", element: <RapportNonAssignes /> },
      { path: "rapports/taches", element: <RapportTachesPersonne /> },
      { path: "rapports/activite", element: <RapportActivitePersonne /> },
      { path: "rapports/debit", element: <RapportDebit /> },
      { path: "rapports/timesheets", element: <RapportTimesheets /> },
      { path: "rapports/frise", element: <RapportFrise /> },
      { path: "rapports/finances", element: <RapportFinances /> },
      { path: "rapports/collines", element: <RapportCollines /> },
      { path: "everything/:screen", element: <ToutEcran /> },
      { path: "boosts", element: <Navigate to="/" replace /> },
      { path: "boosts/*", element: <Navigate to="/" replace /> },
      { path: "brouillons", element: <MesBrouillons /> },
      { path: "brouillons/nouveau", element: <BrouillonLibre /> },
      { path: "brouillons/:id", element: <BrouillonLibre /> },
      { path: "brouillons/partage/:jeton", element: <BrouillonPartage /> },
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
      { path: "member/experience/:id/presences", element: <ExperiencePresences /> },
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
      { path: "recherche", element: <Recherche /> },
      { path: "network/hubs", element: <ReseauHubs /> },
      { path: "network/hubs/new", element: <NouveauHubPage /> },
      { path: "network/hubs/:id", element: <FicheHub key="fiche" /> },
      { path: "bibliotheque", element: <Bibliotheque /> },
      { path: "bibliotheque/dossiers/:dossierId", element: <Bibliotheque /> },
      { path: "bibliotheque/corbeille", element: <CorbeilleBibliotheque /> },
      { path: "bibliotheque/documents/:id", element: <VisionneuseDocument /> },
      { path: "bibliotheque/fichiers/:id", element: <VisionneuseFichier /> },
      { path: "bibliotheque/liens/:id", element: <VisionneuseLien /> },
      { path: "playbook", element: <PlaybookAccueil /> },
      { path: "playbook/chapitres/:id", element: <PlaybookChapitre /> },
      { path: "playbook/pages/:id", element: <PlaybookPage /> },
      { path: "playbook/pages/:id/historique", element: <PlaybookHistorique /> },
      { path: "network/nova", element: <NovaReseau /> },
      { path: "playbook/corbeille", element: <PlaybookCorbeille /> },
      { path: "playbook/chapitres/nouveau", element: <PlaybookChapitreNouveau /> },
      { path: "playbook/chapitres/:id/modifier", element: <PlaybookChapitreModifier /> },
      { path: "playbook/chapitres/:id/pages/nouvelle", element: <PlaybookPageNouvelle /> },
      { path: "playbook/pages/:id/modifier", element: <PlaybookPageModifier /> },
      { path: "marketplace", element: <Marketplace /> },
      { path: "marketplace/new", element: <MarketplaceListingForm key="new" /> },
      { path: "marketplace/orders", element: <MarketplaceOrders /> },
      { path: "marketplace/review", element: <Relecture /> },
      { path: "marketplace/orders/:id", element: <MarketplaceOrder /> },
      { path: "marketplace/semisto/:id", element: <SemosOutlet /> },
      { path: "marketplace/:id", element: <MarketplaceListing /> },
      { path: "marketplace/:id/edit", element: <MarketplaceListingForm key="edit" /> },
      { path: "outils", element: <Outils /> },
      { path: "outils/sondages", element: <Sondages /> },
      { path: "network/impersonations", element: <PrisesIdentite /> },
      { path: "network/people-merges", element: <FusionPersonnes /> },
      { path: "hub/settings/people-merges", element: <FusionPersonnes portee="hub" /> },
      { path: "chats/:id/chatbots", element: <Chatbots /> },
      { path: "outils/sondages/nouveau", element: <NouveauSondage /> },
      { path: "outils/sondages/:id", element: <Sondage /> },
      { path: "outils/sondages/:id/modifier", element: <ModifierSondage /> },
      { path: "contacts", element: <Contacts /> },
      { path: "contacts/nouveau", element: <NouveauContact /> },
      { path: "contacts/requests", element: <ContactRequests /> },
      { path: "contacts/follow-ups", element: <ContactFollowUps /> },
      { path: "contacts/to-complete", element: <ContactsToComplete /> },
      { path: "contacts/lists", element: <NetworkLists /> },
      { path: "contacts/dashboard", element: <ContactDashboard /> },
      { path: "contacts/lists/:id", element: <NetworkList /> },
      { path: "contacts/:id", element: <FicheContact /> },
      { path: "contacts/:id/modifier", element: <ModifierContact /> },
      { path: "contacts/doublons", element: <ContactsDoublons /> },
      { path: "contacts/fusion", element: <ContactsFusion /> },
      { path: "academy", element: <AcademyActivites /> },
      { path: "academy/nouvelle", element: <AcademyNouvelle /> },
      { path: "academy/types", element: <AcademyTypes /> },
      { path: "academy/types/new", element: <AcademyTypeNouveau /> },
      { path: "academy/types/:id", element: <AcademyTypeFiche /> },
      { path: "academy/types/:id/workflow", element: <AcademyTypeWorkflow /> },
      { path: "academy/types/:id/couts", element: <AcademyTypeCouts /> },
      { path: "academy/types/:id/sessions", element: <AcademyTypeSessions /> },
      { path: "academy/annuaire", element: <AcademyParticipants /> },
      { path: "academy/annuaire/participants", element: <Navigate to="/academy/annuaire" replace /> },
      { path: "academy/annuaire/formateurs", element: <AcademyFormateurs /> },
      { path: "academy/annuaire/lieux", element: <AcademyLieux /> },
      { path: "academy/annuaire/reseau", element: <AcademyReseau /> },
      { path: "academy/contacts/new", element: <AcademyNouveauContact /> },
      { path: "academy/contacts/:id", element: <AcademyFicheContact /> },
      { path: "academy/contacts/:id/edit", element: <AcademyModifierContact /> },
      { path: "academy/sessions/:id/presences", element: <AcademyPresences /> },
      { path: "academy/sessions/:id/reponses", element: <SessionReponses /> },
      { path: "academy/sessions/:id/retours", element: <SessionRetours /> },
      { path: "academy/sessions/:id/emails", element: <AcademyEmails /> },
      { path: "academy/sessions/:id/documents", element: <AcademySessionDocuments /> },
      { path: "academy/sessions/:id/messages/new", element: <AcademyEmailEcrire /> },
      { path: "academy/sessions/:id/messages/:messageId", element: <AcademyEmailMessage /> },
      { path: "academy/sessions/:id/budget", element: <AcademyBudget /> },
      { path: "academy/sessions/:id/program", element: <AcademyProgram /> },
      { path: "academy/sessions/:id/finances", element: <AcademyBilan /> },
      { path: "academy/sessions/:id/taches", element: <AcademySessionTaches /> },
      { path: "academy/sessions/:id/jour-j", element: <AcademyJourJ /> },
      { path: "academy/sessions/:id/reglages", element: <AcademyReglages /> },
      { path: "academy/sessions/:id/prix", element: <AcademyPrix /> },
      { path: "academy/sessions/:id/apercu", element: <AcademyApercu /> },
      { path: "academy/sessions/:id/seances/new", element: <AcademySeance /> },
      { path: "academy/sessions/:id/seances/:seanceId", element: <AcademySeance /> },
      { path: "academy/sessions/:id/workflow", element: <AcademyWorkflow /> },
      { path: "academy/reporting", element: <Navigate to="/academy/reporting/finances" replace /> },
      { path: "academy/reporting/finances", element: <AcademyFinances /> },
      { path: "academy/reporting/remplissage", element: <AcademyRemplissage /> },
      { path: "academy/reporting/channels", element: <AcademyChannels /> },
      { path: "academy/sessions/:id/registrations/:registrationId", element: <AcademyRegistration /> },
      { path: "academy/sessions/:id", element: <AcademySession /> },
      { path: "academy/taches", element: <TachesAcademy /> },
      { path: "academy/documents/:dossierId?", element: <DocumentsAcademy /> },
      { path: "academy/reglages/lieux", element: <AcademyReglagesLieux /> },
      { path: "academy/reglages/lieux/:id", element: <AcademyLieuFiche /> },
      { path: "academy/idees", element: <AcademyIdees /> },
      { path: "academy/idees/nouvelle", element: <AcademyIdeeFiche /> },
      { path: "academy/idees/:id", element: <AcademyIdeeFiche /> },
      { path: "academy/reglages/codes-promo", element: <AcademyCodesPromo /> },
      { path: "academy/gift-vouchers", element: <AcademyBonsCadeaux /> },
      { path: "academy/reglages/codes-promo/nouveau", element: <AcademyCodePromoFiche /> },
      { path: "academy/reglages/codes-promo/:id", element: <AcademyCodePromoFiche /> },
      { path: "academy/experience", element: <AcademyExperience /> },
      { path: "academy/experience/formateurs", element: <AcademyExperienceFormateurs /> },
      { path: "academy/experience/convention", element: <AcademyExperienceConvention /> },
      { path: "academy/experience/repartition", element: <AcademyExperienceRepartition /> },
      { path: "academy/experience/messages", element: <AcademyExperienceMessages /> },
      { path: "academy/experience/messages/:id", element: <AcademyExperienceFil /> },
      { path: "academy/experience/:id", element: <AcademyExperienceDate /> },
      { path: "finances", element: <FinancesEnBref /> },
      { path: "finances/treasury", element: <FinancesTresorerie /> },
      { path: "finances/planned-expenses/new", element: <NouvelleDepensePrevue /> },
      { path: "finances/ledger", element: <RecettesDepenses /> },
      { path: "finances/pieces", element: <FinancesPieces /> },
      { path: "finances/poles", element: <FinancesPoles /> },
      { path: "finances/semos", element: <FinancesSemos /> },
      { path: "finances/decide", element: <FinancesDecider /> },
      { path: "finances/costs-and-budget", element: <FinancesCoutsBudget /> },
      { path: "finances/mileage", element: <FinancesKilometres /> },
      { path: "finances/method", element: <FinancesMethode /> },
      { path: "administratif", element: <AdministratifAccueil /> },
      { path: "administratif/depenses", element: <AdministratifDepenses /> },
      { path: "administratif/frais-km", element: <AdministratifFraisKm /> },
      { path: "administratif/fournisseurs", element: <AdministratifFournisseurs /> },
      { path: "administratif/recettes", element: <AdministratifRecettes /> },
      { path: "administratif/exercices", element: <AdministratifExercices /> },
      { path: "administratif/mouvements", element: <AdministratifMouvements /> },
      { path: "administratif/rapprochement", element: <AdministratifRapprochement /> },
      { path: "administratif/tva", element: <AdministratifTva /> },
      { path: "administratif/tva/listing", element: <AdministratifTvaListing /> },
      { path: "administratif/budget", element: <AdministratifBudget /> },
      { path: "administratif/echeancier", element: <AdministratifEcheancier /> },
      { path: "administratif/produits", element: <AdministratifProduits /> },
      { path: "administratif/ventes", element: <AdministratifVentes /> },
      { path: "administratif/factures", element: <AdministratifFactures /> },
      { path: "administratif/modeles-factures", element: <AdministratifModelesFactures /> },
      { path: "administratif/caisse", element: <AdministratifCaisse /> },
      { path: "administratif/volontaires", element: <AdministratifVolontaires /> },
      { path: "administratif/peppol", element: <AdministratifPeppol /> },
      { path: "administratif/structures", element: <AdministratifStructures /> },
      { path: "administratif/categories", element: <AdministratifCategories /> },
      { path: "administratif/coda", element: <AdministratifCoda /> },
      { path: "administratif/journal", element: <AdministratifJournal /> },
      { path: "administratif/subsides", element: <AdministratifSubsides /> },
      { path: "administratif/membres", element: <AdministratifMembres /> },
      { path: "administratif/assemblees", element: <AdministratifAssemblees /> },
      { path: "administratif/gouvernance", element: <AdministratifGouvernance /> },
      { path: "administratif/membres/promouvoir", element: <AdministratifPromouvoir /> },
      { path: "administratif/membres/bareme", element: <AdministratifBareme /> },
      { path: "bienvenue/:etape?", element: <Bienvenue /> },
      { path: "conges-scolaires", element: <CongesScolaires /> },
      { path: "hub/reglages", element: <Navigate to="/hub/reglages/personnes" replace /> },
      { path: "hub/reglages/personnes", element: <HubReglagesPersonnes /> },
      { path: "hub/reglages/groupes", element: <HubReglagesGroupes /> },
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
      { path: "hub/reglages/exports", element: <HubExports /> },
      { path: "hub/reglages/trash", element: <HubTrash /> },
      { path: "hub/reglages/emails", element: <HubEmails /> },
      { path: "hub/reglages/poles", element: <HubReglagesPoles /> },
      { path: "hub/reglages/outils", element: <HubReglagesOutils /> },
      { path: "hub/reglages/categories-messages", element: <HubReglagesCategories /> },
      { path: "hub/reglages/categories-financieres", element: <HubReglagesCategoriesFinancieres /> },
      { path: "hub/reglages/types-reunion", element: <HubReglagesTypesReunion /> },
      { path: "hub/reglages/projets", element: <HubReglagesProjets /> },
      { path: "hub/reglages/modeles", element: <HubReglagesModeles /> },
      { path: "hub/reglages/modeles/:id", element: <HubReglagesModele /> },
      { path: "hub/reglages/modeles-listes", element: <HubReglagesModelesListes /> },
      { path: "hub/reglages/semos-outlets", element: <HubSettingsSemosOutlets /> },
      { path: "hub/reglages/marketplace", element: <HubSettingsMarketplace /> },
      { path: "hub/reglages/notebooks", element: <HubSettingsNotebooks /> },
      { path: "hub/reglages/notebook-team", element: <HubSettingsNotebookTeam /> },
      { path: "hub/reglages/notebook-requests", element: <HubSettingsNotebookRequests /> },
      { path: "mail/*", element: <Mail /> },
      { path: "messagerie/fils", element: <Messagerie vue="fils" /> },
      { path: "messagerie/gardes", element: <Messagerie vue="gardes" /> },
      { path: "messagerie/maps/:mapId/client/thread/:root", element: <Messagerie mapSide="client" /> },
      { path: "messagerie/maps/:mapId/client", element: <Messagerie mapSide="client" /> },
      { path: "messagerie/maps/:mapId/thread/:root", element: <Messagerie /> },
      { path: "messagerie/maps/:mapId", element: <Messagerie /> },
      { path: "messagerie/:lieu/:id/fil/:racine", element: <Messagerie /> },
      { path: "messagerie/:lieu?/:id?", element: <Messagerie /> },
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
