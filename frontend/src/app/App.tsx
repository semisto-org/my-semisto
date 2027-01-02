import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { createBrowserRouter, Navigate, RouterProvider } from "react-router";
import { ApiError } from "../api/client";
import { UpdateNotice } from "./UpdateNotice";
import { HomePage } from "../pages/HomePage";
import { Contacts } from "../pages/contacts/Contacts";
import { RecordView as ContactRecord } from "../pages/contacts/Record";
import { EditContact, NewContact } from "../pages/contacts/Form";
import { Duplicates as DuplicateContacts } from "../pages/contacts/Duplicates";
import { Merge as MergeContacts } from "../pages/contacts/Merge";
import { Requests as ContactRequests } from "../pages/contacts/Requests";
import { FollowUps as ContactFollowUps } from "../pages/contacts/FollowUps";
import { ToComplete as ContactsToComplete } from "../pages/contacts/ToComplete";
import { NetworkList, NetworkLists } from "../pages/contacts/NetworkList";
import { Dashboard as ContactDashboard } from "../pages/contacts/Dashboard";
import { HomePage as AdministrationHomePage } from "../pages/administration/HomePage";
import { CashRegister as AdministrationCashRegister } from "../pages/administration/CashRegister";
import { Categories as AdministrationCategory } from "../pages/administration/Categories";
import { Coda as AdministrationCoda } from "../pages/administration/Coda";
import { Journal as AdministrationJournal } from "../pages/administration/Journal";
import { Structures as AdministrationStructure } from "../pages/administration/Structures";
import { Expenses as AdministrationExpenses } from "../pages/administration/Expenses";
import { Schedule as AdministrationSchedule } from "../pages/administration/Schedule";
import { Mileage as AdministrationMileage } from "../pages/administration/Mileage";
import { Members as AdministrationMembers } from "../pages/administration/Members";
import { Promote as AdministrationPromote } from "../pages/administration/Promote";
import { RateScale as AdministrationRateScale } from "../pages/administration/RateScale";
import { Suppliers as AdministrationSuppliers } from "../pages/administration/Suppliers";
import { Peppol as AdministrationPeppol } from "../pages/administration/Peppol";
import { Revenues as AdministrationRevenues } from "../pages/administration/Revenues";
import { FiscalYears as AdministrationFiscalYears } from "../pages/administration/FiscalYears";
import { Transactions as AdministrationTransactions } from "../pages/administration/Transactions";
import { Reconciliation as AdministrationReconciliation } from "../pages/administration/Reconciliation";
import { Subsidies as AdministrationSubsidies } from "../pages/administration/Subsidies";
import { Vat as AdministrationVat } from "../pages/administration/Vat";
import { VatListing as AdministrationListingVat } from "../pages/administration/VatListing";
import { Budget as AdministrationBudget } from "../pages/administration/Budget";
import { Volunteers as AdministrationVolunteers } from "../pages/administration/Volunteers";
import { Products as AdministrationProducts } from "../pages/administration/Products";
import { Sales as AdministrationSales } from "../pages/administration/Sales";
import { Invoices as AdministrationInvoices } from "../pages/administration/Invoices";
import { InvoiceTemplates as AdministrationInvoiceTemplates } from "../pages/administration/InvoiceTemplates";
import { Assemblies as AdministrationAssemblies } from "../pages/administration/Assemblies";
import { Governance as AdministrationGovernance } from "../pages/administration/Governance";
import { Activities as AcademyActivities } from "../pages/academy/Activities";
import { DocumentsAcademy } from "../pages/academy/lens/DocumentsAcademy";
import { AcademyTasks } from "../pages/academy/lens/AcademyTasks";
import { New as AcademyNew } from "../pages/academy/newSession/NewSession";
import { RecordView as AcademyRecordContact } from "../pages/academy/contacts/Record";
import { New as AcademyNewContact } from "../pages/academy/contacts/NewContact";
import { Edit as AcademyEditContact } from "../pages/academy/contacts/Edit";
import { TypePage as AcademyTypeRecord } from "../pages/academy/TypePage";
import { NewType as AcademyTypeNew } from "../pages/academy/NewType";
import { Types as AcademyTypes } from "../pages/academy/Types";
import { TypeWorkflow as AcademyTypeWorkflow } from "../pages/academy/TypeWorkflow";
import { TypeCosts as AcademyTypeCosts } from "../pages/academy/TypeCosts";
import { TypeSessions as AcademyTypeSessions } from "../pages/academy/TypeSessions";
import { Trainers as AcademyTrainers } from "../pages/academy/directory/Trainers";
import { Compare as AcademyVenueCompare } from "../pages/academy/venues/Compare";
import { SettingsVenueRedirect, VenueSpace } from "../pages/academy/venues/VenueSpace";
import { Venue as AcademyVenue } from "../pages/academy/venues/Venue";
import { VenueForm as AcademyVenueForm } from "../pages/academy/venues/VenueForm";
import { Venues as AcademyVenues } from "../pages/academy/venues/Venues";
import { Participants as AcademyParticipants } from "../pages/academy/directory/Participants";
import { Network as AcademyNetwork } from "../pages/academy/directory/Network";
import { DayOf as AcademyDayOf } from "../pages/academy/DayOf";
import { Price as AcademyPrice } from "../pages/academy/Prices";
import { Settings as AcademySettings } from "../pages/academy/Settings";
import { Preview as AcademyPreview } from "../pages/academy/Preview";
import { ClassSession as AcademyClassSession } from "../pages/academy/ClassSession";
import { Workflow as AcademyWorkflow } from "../pages/academy/Workflow";
import { Attendances as AcademyAttendances } from "../pages/academy/Attendances";
import { SessionAnswers } from "../pages/academy/SessionAnswers";
import { SessionFeedback } from "../pages/academy/SessionFeedback";
import { Emails as AcademyEmails } from "../pages/academy/Emails";
import { SessionDocuments as AcademySessionDocuments } from "../pages/academy/SessionDocuments";
import { WriteEmail as AcademyEmailWrite } from "../pages/academy/EmailEditor";
import { EmailMessage as AcademyEmailMessage } from "../pages/academy/EmailMessage";
import { Budget as AcademyBudget } from "../pages/academy/Budget";
import { Program as AcademyProgram } from "../pages/academy/Program";
import { Finances as AcademySummary } from "../pages/academy/Finances";
import { SessionTasks as AcademySessionTasks } from "../pages/academy/SessionTasks";
import { Finances as AcademyFinances } from "../pages/academy/reporting/Finances";
import { Channels as AcademyChannels } from "../pages/academy/reporting/Channels";
import { Fill as AcademyFill } from "../pages/academy/reporting/Fill";
import { Session as AcademySession } from "../pages/academy/Session";
import { Registration as AcademyRegistration } from "../pages/academy/Registration";
import { PromoCodes as AcademyPromoCodes } from "../pages/academy/notebook/PromoCodes";
import { GiftVouchers as AcademyGiftVouchers } from "../pages/academy/notebook/GiftVouchers";
import { Ideas as AcademyIdeas } from "../pages/academy/notebook/Ideas";
import { IdeaPage as AcademyIdea } from "../pages/academy/notebook/IdeaPage";
import { CreateSession as AcademyIdeaSession } from "../pages/academy/notebook/CreateSession";
import { Interest as AcademyIdeaInterest } from "../pages/academy/notebook/Interest";
import { Sorting as AcademyIdeasSorting } from "../pages/academy/notebook/Sorting";
import { PromoCodePage as AcademyPromoCodeRecord } from "../pages/academy/notebook/PromoCodePage";
import { Experience as AcademyExperience } from "../pages/academy/Experience";
import { ExperienceDate as AcademyExperienceDate } from "../pages/academy/ExperienceDate";
import { ExperienceAgreement as AcademyExperienceAgreement } from "../pages/academy/ExperienceAgreement";
import { ExperienceTrainers as AcademyExperienceTrainers } from "../pages/academy/ExperienceTrainers";
import { ExperienceRevenueSplit as AcademyExperienceBreakdown } from "../pages/academy/ExperienceRevenueSplit";
import { SchoolHolidays } from "../pages/SchoolHolidays";
import { MyHours } from "../pages/MyHours";
import { EditTimesheet } from "../pages/EditTimesheet";
import { HubActivity } from "../pages/HubActivity";
import { Essentials } from "../pages/Essentials";
import { PersonActivity, MyActivity } from "../pages/MyActivity";
import { PersonTasks } from "../pages/PersonTasks";
import { Bookmarks } from "../pages/Bookmarks";
import { All, AllScreen } from "../pages/All";
import { UpcomingReport, OverdueReport, NotAssignedReport } from "../pages/reports/Reports";
import { PersonActivityReport, PersonTaskReport } from "../pages/reports/ReportsByPerson";
import { TimesheetReport } from "../pages/reports/TimesheetReport";
import { FinanceReport } from "../pages/reports/FinanceReport";
import { ApiTokens as AccountToken, Password as AccountPassword } from "../pages/account/AccountSecurity";
import { Notifications as AccountNotification, Preferences as AccountPreference, Profile as AccountProfile } from "../pages/account/Account";
import { People as HubSettingsPeople } from "../pages/hub/People";
import { Categories as HubSettingsCategories } from "../pages/hub/Categories";
import { HubChoice } from "../pages/hub/HubChoice";
import { FinancialCategories as HubSettingsFinancialCategories } from "../pages/hub/FinancialCategories";
import { Groups as HubSettingsGroups } from "../pages/hub/Groups";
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
import { Templates as HubSettingsTemplates } from "../pages/hub/Templates";
import { ProjectTemplate as HubSettingsTemplate } from "../pages/hub/ProjectTemplate";
import { ListTemplates as HubSettingsListTemplates } from "../pages/hub/ListTemplates";
import { SemosOutlets as HubSettingsSemosOutlets } from "../pages/hub/SemosOutlets";
import { Marketplace as HubSettingsMarketplace } from "../pages/hub/Marketplace";
import { Notebooks as HubSettingsNotebooks } from "../pages/hub/Notebooks";
import { NotebookTeam as HubSettingsNotebookTeam } from "../pages/hub/NotebookTeam";
import { NotebookRequests as HubSettingsNotebookRequests } from "../pages/hub/NotebookRequests";
import { Tools as HubSettingsTools } from "../pages/hub/Tools";
import { Poles as HubSettingsPoles } from "../pages/hub/Poles";
import { HubProjects as HubSettingsProjects } from "../pages/hub/HubProjects";
import { MeetingTypes as HubSettingsMeetingTypes } from "../pages/hub/MeetingTypes";
import { ExperienceMessages as AcademyExperienceMessages } from "../pages/academy/ExperienceMessages";
import { ExperienceThread as AcademyExperienceThread } from "../pages/academy/ExperienceThread";
import { Agenda } from "../pages/Agenda";
import { Meeting } from "../pages/meetings/Meeting";
import { MeetingVoices } from "../pages/meetings/MeetingVoices";
import { EventEdit, EventNew } from "../pages/events/Events";
import { RegistrationForm } from "../pages/events/RegistrationForm";
import { EventRegistrationsPage } from "../pages/events/Registrations";
import { Meetings } from "../pages/meetings/Meetings";
import { MeetingType } from "../pages/meetings/MeetingType";
import { Decisions } from "../pages/Decisions";
import { Error } from "../pages/Error";
import { NotFound } from "../pages/NotFound";
import { Marketplace } from "../pages/Marketplace";
import { MarketplaceListing } from "../pages/marketplace/MarketplaceListing";
import { MarketplaceListingForm } from "../pages/marketplace/MarketplaceListingForm";
import { MarketplaceOrder } from "../pages/marketplace/MarketplaceOrder";
import { MarketplaceOrders } from "../pages/marketplace/MarketplaceOrders";
import { Review } from "../pages/marketplace/Review";
import { Mail } from "../pages/mail/Mail";
import { Messaging } from "../pages/messaging/Messaging";
import { FreeDraft } from "../pages/FreeDraft";
import { MyTasks } from "../pages/MyTasks";
import { DesignSystem } from "../pages/DesignSystem";
import { SharedDraft } from "../pages/SharedDraft";
import { MyDrafts } from "../pages/MyDrafts";
import { NotificationHistory } from "../pages/NotificationHistory";
import { ProjectPeople } from "../pages/project/ProjectPeople";
import { ProjectTrashPage, ProjectArchivedItemsPage } from "../pages/project/ProjectItems";
import { ProjectSettings } from "../pages/project/ProjectSettings";
import { ToolSettings } from "../pages/project/ToolSettings";
import { Tasks as ProjectTasks } from "../pages/project/Tasks";
import { TaskSection } from "../pages/project/TasksCards";
import { ListTemplatesView } from "../pages/project/ListTemplatesPage";
import { ProjectHome } from "../pages/project/ProjectHome";
import { Reporting as ProjectReporting } from "../pages/project/Reporting";
import { Documents } from "../pages/project/Documents";
import { Document as ProjectDocument } from "../pages/project/Document";
import { EditDocument, NewDocument } from "../pages/project/DocumentEditor";
import { EditFolder, NewFolder } from "../pages/project/FolderEditor";
import { SendFiles } from "../pages/project/SendFiles";
import { FileItem as ProjectFile } from "../pages/project/File";
import { CloudLink } from "../pages/project/CloudLink";
import { ProjectInboxPage, ProjectForwardPage } from "../pages/project/Transfers";
import { NewCloudLink } from "../pages/project/CloudLinkEditor";
import { Messages as ProjectMessages } from "../pages/project/Messages";
import { MessageCategories } from "../pages/project/MessageCategories";
import { Message as ProjectMessage } from "../pages/project/Message";
import { EditMessage, NewMessage } from "../pages/project/MessageEditor";
import { TodoDetail } from "../pages/project/TodoDetail";
import { TodolistPage } from "../pages/project/TodolistPage";
import { CardTable } from "../pages/project/CardTable";
import { WriteCard } from "../pages/project/CardEditor";
import { CardColumn } from "../pages/project/CardColumn";
import { Card as ProjectCard } from "../pages/project/Card";
import { NewRetrospective, Retrospectives } from "../pages/project/Retrospectives";
import { Retrospective } from "../pages/project/Retrospective";
import { Search } from "../pages/Search";
import { MySemos } from "../pages/semos/MySemos";
import { NotebooksPage } from "../pages/member/Notebooks";
import { NotebookReader } from "../pages/member/NotebookReader";
import { NotebookWorkshop } from "../pages/member/NotebookWorkshop";
import { ProposeNotebook } from "../pages/member/ProposeNotebook";
import { RequestedTopics } from "../pages/member/RequestedTopics";
import { MissionCommitment } from "../pages/member/MissionCommitment";
import { HeroOfTheMonth } from "../pages/member/HeroOfTheMonth";
import { WelcomeQuest } from "../pages/member/WelcomeQuest";
import { MissionForm } from "../pages/member/MissionForm";
import { ManageMission } from "../pages/member/ManageMission";
import { MemberMission } from "../pages/member/MemberMission";
import { Missions } from "../pages/member/Missions";
import { HeroJourney } from "../pages/member/HeroJourney";
import { Positioning } from "../pages/member/Positioning";
import { ProposeMission } from "../pages/member/ProposeMission";
import { MyMembership } from "../pages/member/MyMembership";
import { MemberAssembly } from "../pages/member/MemberAssembly";
import { MyHerbarium } from "../pages/member/MyHerbarium";
import { MemberActivities } from "../pages/member/MemberActivities";
import { MemberActivity } from "../pages/member/MemberActivity";
import { TrainerSpace } from "../pages/member/TrainerSpace";
import { TrainerActivity } from "../pages/member/TrainerActivity";
import { Experience } from "../pages/member/Experience";
import { ExperienceSession } from "../pages/member/ExperienceSession";
import { ExperienceConversation } from "../pages/member/ExperienceConversation";
import { ExperienceAttendancePage } from "../pages/member/ExperienceAttendance";
import { ExperienceExpensesPage } from "../pages/member/ExperienceExpenses";
import { Directory } from "../pages/member/Directory";
import { Nursery } from "../pages/member/Nursery";
import { MemberRecord } from "../pages/member/MemberRecord";
import { MyCard } from "../pages/member/MyCard";
import { MyProfile } from "../pages/member/MyProfile";
import { InBrief as FinancesInBrief } from "../pages/finances/InBrief";
import { NewPlannedExpense } from "../pages/finances/NewPlannedExpense";
import { Records as FinancesRecords } from "../pages/finances/Records";
import { Poles as FinancesPoles } from "../pages/finances/Poles";
import { RevenuesExpenses } from "../pages/finances/RevenuesExpenses";
import { Semos as FinancesSemos } from "../pages/finances/Semos";
import { Decide as FinancesDecide } from "../pages/finances/Decide";
import { BudgetCosts as FinancesCostsBudget } from "../pages/finances/BudgetCosts";
import { Kilometers as FinancesKilometers } from "../pages/finances/Kilometers";
import { Method as FinancesMethod } from "../pages/finances/Method";
import { Treasury as FinancesTreasury } from "../pages/finances/Treasury";
import { SendSemos } from "../pages/semos/SendSemos";
import { SemosCharter } from "../pages/semos/SemosCharter";
import { SemosGuide, SemosGuideChapter } from "../pages/semos/SemosGuide";
import { SemosOutlet } from "../pages/semos/SemosOutlet";
import { MonthlyNews } from "../pages/member/MonthlyNews";
import { PeopleMerge } from "../pages/network/PeopleMerge";
import { NovaNetwork } from "../pages/network/NovaNetwork";
import { TakenIdentity } from "../pages/network/Impersonations";
import { HubRecord, NewHubPage, HubNetwork } from "../pages/network/Network";
import { Poll } from "../pages/tools/Poll";
import { Polls } from "../pages/tools/Polls";
import { Tools } from "../pages/tools/Tools";
import { Chatbots } from "../pages/chats/Chatbots";
import { EditPoll, NewPoll } from "../pages/tools/PollForm";
import { Welcome } from "../pages/welcome/Welcome";
import { Shell } from "./Shell";
import { PlaybookHome, PlaybookChapterPage, PlaybookHistory, PlaybookPage } from "../pages/playbook/Playbook";
import { PlaybookChapterEdit, PlaybookChapterNew, PlaybookTrash, PlaybookPageEdit, PlaybookPageNew } from "../pages/playbook/PlaybookEditor";
import { Library } from "../pages/library/Library";
import { CollectiveMessages } from "../pages/messages/CollectiveMessages";
import { CollectiveMessage } from "../pages/messages/CollectiveMessage";
import { EditCollectiveMessage, NewCollectiveMessage } from "../pages/messages/CollectiveMessageEditor";
import { DocumentViewer, FileViewer, LinkViewer } from "../pages/library/Viewer";
import { LibraryTrash } from "../pages/library/Trash";
import { MeetingProjection } from "../pages/meetings/view/Projection";

export const routes = [
  // L'écran projeté d'une réunion : sans coquille, rien que la slide.
  { path: "/meetings/:id/projection", element: <MeetingProjection />, errorElement: <Error /> },
  {
    path: "/",
    element: <Shell />,
    errorElement: <Error />,
    children: [
      { index: true, element: <HomePage /> },
      { path: "my/tasks", element: <MyTasks /> },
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
      { path: "events/:eventId/registration-form", element: <RegistrationForm /> },
      { path: "events/:id", element: <Meeting /> },
      { path: "events/:eventId/registrations", element: <EventRegistrationsPage /> },
      { path: "hubs", element: <HubChoice /> },
      // Hub info lives on `/` (no per-hub page). Old links land on Accueil.
      { path: "hubs/:id", element: <Navigate to="/" replace /> },
      // « Projets » left the menu (Michael, 2027-01-02): its work lives in « Tâches ». The list, its folders
      // and « Nouveau projet » lead there; the page of one project still opens by its own address.
      { path: "projects", element: <Navigate to="/tasks" replace /> },
      { path: "projects/new", element: <Navigate to="/tasks" replace /> },
      { path: "projects/archives", element: <Navigate to="/tasks" replace /> },
      { path: "projects/folders/:id", element: <Navigate to="/tasks" replace /> },
      { path: "projects/:id", element: <ProjectHome /> },
      { path: "projects/:id/people", element: <ProjectPeople /> },
      { path: "projects/:id/trash", element: <ProjectTrashPage /> },
      { path: "projects/:id/archived-items", element: <ProjectArchivedItemsPage /> },
      { path: "projects/:id/settings", element: <ProjectSettings /> },
      { path: "projects/:id/settings/tools/:toolId", element: <ToolSettings /> },
      { path: "projects/:id/tasks", element: <ProjectTasks /> },
      { path: "projects/:id/tasks/hill-chart", element: <Navigate to=".." relative="path" replace /> },
      { path: "projects/:id/tasks/hill-chart/snapshots/:snapshotId", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projects/:id/tasks/templates", element: <ListTemplatesView /> },
      { path: "projects/:id/messages", element: <ProjectMessages /> },
      { path: "projects/:id/messages/new", element: <NewMessage /> },
      { path: "projects/:id/messages/categories", element: <MessageCategories /> },
      { path: "projects/:id/messages/:messageId", element: <ProjectMessage /> },
      { path: "projects/:id/messages/:messageId/edit", element: <EditMessage /> },
      { path: "projects/:id/todos/:todoId", element: <TodoDetail /> },
      { path: "projects/:id/todolists/:todolistId", element: <TodolistPage /> },
      // « Tâches » du collectif, hors projet : les mêmes écrans, sans projet dans la route.
      // Une carte par liste ; la liste et ses tâches s'ouvrent en modale par-dessus (TasksCards.tsx).
      { path: "tasks", element: <TaskSection /> },
      { path: "tasks/upcoming", element: <UpcomingReport /> },
      { path: "tasks/overdue", element: <OverdueReport /> },
      { path: "tasks/unassigned", element: <NotAssignedReport /> },
      { path: "tasks/people", element: <PersonTaskReport /> },
      { path: "tasks/todolists/:todolistId", element: <TaskSection /> },
      { path: "tasks/todos/:todoId", element: <TaskSection /> },
      // « Discussions » du collectif, hors projet.
      { path: "messages", element: <CollectiveMessages /> },
      { path: "messages/new", element: <NewCollectiveMessage /> },
      { path: "messages/categories", element: <MessageCategories /> },
      { path: "messages/:messageId", element: <CollectiveMessage /> },
      { path: "messages/:messageId/edit", element: <EditCollectiveMessage /> },
      { path: "projects/:id/card-tables/:tableId", element: <CardTable /> },
      { path: "projects/:id/card-tables/:tableId/cards/new", element: <WriteCard /> },
      { path: "projects/:id/columns/:columnId", element: <CardColumn /> },
      { path: "projects/:id/cards/:cardId", element: <ProjectCard /> },
      { path: "projects/:id/retrospectives", element: <Retrospectives /> },
      { path: "projects/:id/retrospectives/new", element: <NewRetrospective /> },
      { path: "projects/:id/retrospectives/:retroId", element: <Retrospective /> },
      { path: "projects/:id/documents/:folderId?", element: <Documents /> },
      { path: "projects/:id/documents/new", element: <NewDocument /> },
      { path: "projects/:id/documents/document/:documentId", element: <ProjectDocument /> },
      { path: "projects/:id/documents/document/:documentId/edit", element: <EditDocument /> },
      { path: "projects/:id/documents/file/:uploadId", element: <ProjectFile /> },
      { path: "projects/:id/documents/files/new", element: <SendFiles /> },
      { path: "projects/:id/documents/link/:linkId", element: <CloudLink /> },
      { path: "projects/:id/inboxes/:inboxId", element: <ProjectInboxPage /> },
      { path: "projects/:id/forwards/:forwardId", element: <ProjectForwardPage /> },
      { path: "projects/:id/documents/links/new", element: <NewCloudLink /> },
      { path: "projects/:id/documents/folders/new", element: <NewFolder /> },
      { path: "projects/:id/documents/folder/:folderId/edit", element: <EditFolder /> },
      // Old project « Activité » bookmarks land on the project home.
      { path: "projects/:id/activity", element: <Navigate to=".." relative="path" replace /> },
      { path: "projects/:id/activity/feed", element: <Navigate to="../.." relative="path" replace /> },
      { path: "projects/:id/reporting", element: <ProjectReporting /> },
      // Un ancien outil Participants posé sur un projet qui n'est pas une session Academy : sa liste et la fiche d'une inscription.
      { path: "projects/:id/participants/:listId", element: <AcademySession tool /> },
      { path: "projects/:id/participants/:listId/registrations/:registrationId", element: <AcademyRegistration tool /> },
      // No dedicated page: deep links open the « Pour toi » side panel on home.
      { path: "notifications", element: <Navigate to="/" replace state={{ ouvrirPourToi: true }} /> },
      { path: "notifications/history", element: <NotificationHistory /> },
      { path: "my/timesheets", element: <MyHours /> },
      { path: "timesheets/:id/edit", element: <EditTimesheet /> },
      { path: "activity", element: <Essentials /> },
      { path: "activity/feed", element: <HubActivity /> },
      { path: "my/activity", element: <MyActivity /> },
      { path: "people/:id/activity", element: <PersonActivity /> },
      { path: "people/:id/tasks", element: <PersonTasks /> },
      { path: "bookmarks", element: <Bookmarks /> },
      { path: "everything", element: <All /> },
      { path: "everything/:screen", element: <AllScreen /> },
      { path: "boosts", element: <Navigate to="/" replace /> },
      { path: "boosts/*", element: <Navigate to="/" replace /> },
      { path: "drafts", element: <MyDrafts /> },
      { path: "drafts/new", element: <FreeDraft /> },
      { path: "drafts/:id", element: <FreeDraft /> },
      { path: "drafts/shared/:token", element: <SharedDraft /> },
      { path: "account", element: <AccountProfile /> },
      { path: "account/password", element: <AccountPassword /> },
      { path: "account/language", element: <Navigate to="/account/preferences" replace /> },
      { path: "account/preferences", element: <AccountPreference /> },
      { path: "account/notifications", element: <AccountNotification /> },
      { path: "account/api_tokens", element: <AccountToken /> },
      { path: "member", element: <Navigate to="/" replace /> },
      { path: "member/missions", element: <Missions /> },
      { path: "member/missions/journey", element: <HeroJourney /> },
      { path: "member/missions/new", element: <MissionForm /> },
      { path: "member/missions/propose", element: <ProposeMission /> },
      { path: "member/missions/positioning", element: <Positioning /> },
      { path: "member/missions/hero-month", element: <HeroOfTheMonth /> },
      { path: "member/missions/welcome", element: <WelcomeQuest /> },
      { path: "member/missions/:id", element: <MemberMission /> },
      { path: "member/missions/:id/edit", element: <MissionForm /> },
      { path: "member/missions/:id/manage", element: <ManageMission /> },
      { path: "member/missions/:id/engagement", element: <MissionCommitment /> },
      { path: "member/notebooks", element: <NotebooksPage /> },
      { path: "member/notebooks/propose", element: <ProposeNotebook /> },
      { path: "member/notebooks/requests", element: <RequestedTopics /> },
      { path: "member/notebooks/workshop", element: <NotebookWorkshop /> },
      { path: "member/notebooks/:id", element: <NotebookReader /> },
      { path: "member/herbarium", element: <MyHerbarium /> },
      { path: "member/activities", element: <MemberActivities /> },
      { path: "member/activities/:id", element: <MemberActivity /> },
      { path: "member/trainer", element: <TrainerSpace /> },
      { path: "member/trainer/:id", element: <TrainerActivity /> },
      { path: "member/experience", element: <Experience /> },
      { path: "member/experience/:id", element: <ExperienceSession /> },
      { path: "member/experience/:id/messages/:relayId", element: <ExperienceConversation /> },
      { path: "member/experience/:id/attendance", element: <ExperienceAttendancePage /> },
      { path: "member/experience/:id/expenses", element: <ExperienceExpensesPage /> },
      { path: "member/directory", element: <Directory />, children: [{ path: ":id", element: <MemberRecord /> }] },
      { path: "member/nursery", element: <Nursery /> },
      { path: "member/profile", element: <MyProfile /> },
      { path: "member/membership", element: <MyMembership /> },
      { path: "member/assemblies/:id", element: <MemberAssembly /> },
      { path: "member/card", element: <MyCard /> },
      { path: "semos", element: <MySemos /> },
      { path: "semos/send", element: <SendSemos /> },
      { path: "semos/charter", element: <SemosCharter /> },
      { path: "semos/guide", element: <SemosGuide /> },
      { path: "semos/guide/:chapter", element: <SemosGuideChapter /> },
      { path: "news/:id", element: <MonthlyNews /> },
      { path: "search", element: <Search /> },
      { path: "network/hubs", element: <HubNetwork /> },
      { path: "network/hubs/new", element: <NewHubPage /> },
      { path: "network/hubs/:id", element: <HubRecord key="fiche" /> },
      { path: "library", element: <Library /> },
      { path: "library/folders/:folderId", element: <Library /> },
      { path: "library/trash", element: <LibraryTrash /> },
      { path: "library/documents/:id", element: <DocumentViewer /> },
      { path: "library/files/:id", element: <FileViewer /> },
      { path: "library/links/:id", element: <LinkViewer /> },
      { path: "playbook", element: <PlaybookHome /> },
      { path: "playbook/chapters/:id", element: <PlaybookChapterPage /> },
      { path: "playbook/pages/:id", element: <PlaybookPage /> },
      { path: "playbook/pages/:id/history", element: <PlaybookHistory /> },
      { path: "network/nova", element: <NovaNetwork /> },
      { path: "playbook/trash", element: <PlaybookTrash /> },
      { path: "playbook/chapters/new", element: <PlaybookChapterNew /> },
      { path: "playbook/chapters/:id/edit", element: <PlaybookChapterEdit /> },
      { path: "playbook/chapters/:id/pages/new", element: <PlaybookPageNew /> },
      { path: "playbook/pages/:id/edit", element: <PlaybookPageEdit /> },
      { path: "marketplace", element: <Marketplace /> },
      { path: "marketplace/new", element: <MarketplaceListingForm key="new" /> },
      { path: "marketplace/orders", element: <MarketplaceOrders /> },
      { path: "marketplace/review", element: <Review /> },
      { path: "marketplace/orders/:id", element: <MarketplaceOrder /> },
      { path: "marketplace/semisto/:id", element: <SemosOutlet /> },
      { path: "marketplace/:id", element: <MarketplaceListing /> },
      { path: "marketplace/:id/edit", element: <MarketplaceListingForm key="edit" /> },
      { path: "tools", element: <Tools /> },
      { path: "tools/polls", element: <Polls /> },
      { path: "network/impersonations", element: <TakenIdentity /> },
      { path: "network/people-merges", element: <PeopleMerge /> },
      { path: "hub/settings/people-merges", element: <PeopleMerge scope="hub" /> },
      { path: "chats/:id/chatbots", element: <Chatbots /> },
      { path: "tools/polls/new", element: <NewPoll /> },
      { path: "tools/polls/:id", element: <Poll /> },
      { path: "tools/polls/:id/edit", element: <EditPoll /> },
      { path: "contacts", element: <Contacts /> },
      { path: "contacts/new", element: <NewContact /> },
      { path: "contacts/requests", element: <ContactRequests /> },
      { path: "contacts/follow-ups", element: <ContactFollowUps /> },
      { path: "contacts/to-complete", element: <ContactsToComplete /> },
      { path: "contacts/lists", element: <NetworkLists /> },
      { path: "contacts/dashboard", element: <ContactDashboard /> },
      { path: "contacts/lists/:id", element: <NetworkList /> },
      { path: "contacts/:id", element: <ContactRecord /> },
      { path: "contacts/:id/edit", element: <EditContact /> },
      { path: "contacts/duplicates", element: <DuplicateContacts /> },
      { path: "contacts/merge", element: <MergeContacts /> },
      { path: "academy", element: <AcademyActivities /> },
      { path: "academy/sessions/new", element: <AcademyNew /> },
      { path: "academy/types", element: <AcademyTypes /> },
      { path: "academy/types/new", element: <AcademyTypeNew /> },
      { path: "academy/types/:id", element: <AcademyTypeRecord /> },
      { path: "academy/types/:id/workflow", element: <AcademyTypeWorkflow /> },
      { path: "academy/types/:id/costs", element: <AcademyTypeCosts /> },
      { path: "academy/types/:id/sessions", element: <AcademyTypeSessions /> },
      { path: "academy/directory", element: <AcademyParticipants /> },
      { path: "academy/directory/participants", element: <Navigate to="/academy/directory" replace /> },
      { path: "academy/directory/trainers", element: <AcademyTrainers /> },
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
      { path: "academy/directory/network", element: <AcademyNetwork /> },
      { path: "academy/contacts/new", element: <AcademyNewContact /> },
      { path: "academy/contacts/:id", element: <AcademyRecordContact /> },
      { path: "academy/contacts/:id/edit", element: <AcademyEditContact /> },
      { path: "academy/sessions/:id/attendance", element: <AcademyAttendances /> },
      { path: "academy/sessions/:id/answers", element: <SessionAnswers /> },
      { path: "academy/sessions/:id/feedback", element: <SessionFeedback /> },
      { path: "academy/sessions/:id/emails", element: <AcademyEmails /> },
      { path: "academy/sessions/:id/documents", element: <AcademySessionDocuments /> },
      { path: "academy/sessions/:id/messages/new", element: <AcademyEmailWrite /> },
      { path: "academy/sessions/:id/messages/:messageId", element: <AcademyEmailMessage /> },
      { path: "academy/sessions/:id/budget", element: <AcademyBudget /> },
      { path: "academy/sessions/:id/program", element: <AcademyProgram /> },
      { path: "academy/sessions/:id/finances", element: <AcademySummary /> },
      { path: "academy/sessions/:id/tasks", element: <AcademySessionTasks /> },
      { path: "academy/sessions/:id/day-of", element: <AcademyDayOf /> },
      { path: "academy/sessions/:id/settings", element: <AcademySettings /> },
      { path: "academy/sessions/:id/pricing", element: <AcademyPrice /> },
      { path: "academy/sessions/:id/overview", element: <AcademyPreview /> },
      { path: "academy/sessions/:id/classes/new", element: <AcademyClassSession /> },
      { path: "academy/sessions/:id/classes/:classSessionId", element: <AcademyClassSession /> },
      { path: "academy/sessions/:id/workflow", element: <AcademyWorkflow /> },
      { path: "academy/reporting", element: <Navigate to="/academy/reporting/finances" replace /> },
      { path: "academy/reporting/finances", element: <AcademyFinances /> },
      { path: "academy/reporting/occupancy", element: <AcademyFill /> },
      { path: "academy/reporting/channels", element: <AcademyChannels /> },
      { path: "academy/sessions/:id/registrations/:registrationId", element: <AcademyRegistration /> },
      { path: "academy/sessions/:id", element: <AcademySession /> },
      { path: "academy/tasks", element: <AcademyTasks /> },
      { path: "academy/documents/:folderId?", element: <DocumentsAcademy /> },
      // The venues have one screen, in the directory (2026-12-30).
      { path: "academy/settings/venues", element: <SettingsVenueRedirect /> },
      { path: "academy/settings/venues/:id", element: <SettingsVenueRedirect /> },
      { path: "academy/ideas", element: <AcademyIdeas /> },
      { path: "academy/ideas/new", element: <AcademyIdeas /> },
      { path: "academy/ideas/sorting", element: <AcademyIdeasSorting /> },
      { path: "academy/ideas/:id", element: <AcademyIdea /> },
      { path: "academy/ideas/:id/interest", element: <AcademyIdeaInterest /> },
      { path: "academy/ideas/:id/create", element: <AcademyIdeaSession /> },
      { path: "academy/settings/promo-codes", element: <AcademyPromoCodes /> },
      { path: "academy/gift-vouchers", element: <AcademyGiftVouchers /> },
      { path: "academy/settings/promo-codes/new", element: <AcademyPromoCodeRecord /> },
      { path: "academy/settings/promo-codes/:id", element: <AcademyPromoCodeRecord /> },
      { path: "academy/experience", element: <AcademyExperience /> },
      { path: "academy/experience/trainers", element: <AcademyExperienceTrainers /> },
      { path: "academy/experience/convention", element: <AcademyExperienceAgreement /> },
      { path: "academy/experience/share-rules", element: <AcademyExperienceBreakdown /> },
      { path: "academy/experience/messages", element: <AcademyExperienceMessages /> },
      { path: "academy/experience/messages/:id", element: <AcademyExperienceThread /> },
      { path: "academy/experience/:id", element: <AcademyExperienceDate /> },
      { path: "finances", element: <FinancesInBrief /> },
      { path: "finances/treasury", element: <FinancesTreasury /> },
      { path: "finances/planned-expenses/new", element: <NewPlannedExpense /> },
      { path: "finances/ledger", element: <RevenuesExpenses /> },
      { path: "finances/records", element: <FinancesRecords /> },
      { path: "finances/poles", element: <FinancesPoles /> },
      { path: "finances/semos", element: <FinancesSemos /> },
      { path: "finances/decide", element: <FinancesDecide /> },
      { path: "finances/costs-and-budget", element: <FinancesCostsBudget /> },
      { path: "finances/mileage", element: <FinancesKilometers /> },
      { path: "finances/projects", element: <FinanceReport /> },
      { path: "finances/timesheets", element: <TimesheetReport /> },
      { path: "finances/activity", element: <PersonActivityReport /> },
      { path: "finances/method", element: <FinancesMethod /> },
      { path: "administration", element: <AdministrationHomePage /> },
      { path: "administration/expenses", element: <AdministrationExpenses /> },
      { path: "administration/mileage", element: <AdministrationMileage /> },
      { path: "administration/suppliers", element: <AdministrationSuppliers /> },
      { path: "administration/revenues", element: <AdministrationRevenues /> },
      { path: "administration/fiscal-years", element: <AdministrationFiscalYears /> },
      { path: "administration/transactions", element: <AdministrationTransactions /> },
      { path: "administration/reconciliation", element: <AdministrationReconciliation /> },
      { path: "administration/vat", element: <AdministrationVat /> },
      { path: "administration/vat/listing", element: <AdministrationListingVat /> },
      { path: "administration/budget", element: <AdministrationBudget /> },
      { path: "administration/deadlines", element: <AdministrationSchedule /> },
      { path: "administration/products", element: <AdministrationProducts /> },
      { path: "administration/sales", element: <AdministrationSales /> },
      { path: "administration/invoices", element: <AdministrationInvoices /> },
      { path: "administration/invoice-templates", element: <AdministrationInvoiceTemplates /> },
      { path: "administration/cash", element: <AdministrationCashRegister /> },
      { path: "administration/volunteers", element: <AdministrationVolunteers /> },
      { path: "administration/peppol", element: <AdministrationPeppol /> },
      { path: "administration/structures", element: <AdministrationStructure /> },
      { path: "administration/categories", element: <AdministrationCategory /> },
      { path: "administration/coda", element: <AdministrationCoda /> },
      { path: "administration/journal", element: <AdministrationJournal /> },
      { path: "administration/subsidies", element: <AdministrationSubsidies /> },
      { path: "administration/members", element: <AdministrationMembers /> },
      { path: "administration/assemblies", element: <AdministrationAssemblies /> },
      { path: "administration/governance", element: <AdministrationGovernance /> },
      { path: "administration/members/promote", element: <AdministrationPromote /> },
      { path: "administration/members/fee-scale", element: <AdministrationRateScale /> },
      { path: "welcome/:step?", element: <Welcome /> },
      { path: "school-holidays", element: <SchoolHolidays /> },
      { path: "hub/settings/people", element: <HubSettingsPeople /> },
      { path: "hub/settings/groups", element: <HubSettingsGroups /> },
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
      { path: "hub/settings/poles", element: <HubSettingsPoles /> },
      { path: "hub/settings/tools", element: <HubSettingsTools /> },
      { path: "hub/settings/message-categories", element: <HubSettingsCategories /> },
      { path: "hub/settings/finance-categories", element: <HubSettingsFinancialCategories /> },
      { path: "hub/settings/meeting-types", element: <HubSettingsMeetingTypes /> },
      { path: "hub/settings/projects", element: <HubSettingsProjects /> },
      { path: "hub/settings/templates", element: <HubSettingsTemplates /> },
      { path: "hub/settings/templates/:id", element: <HubSettingsTemplate /> },
      { path: "hub/settings/list-templates", element: <HubSettingsListTemplates /> },
      { path: "hub/settings/semos-outlets", element: <HubSettingsSemosOutlets /> },
      { path: "hub/settings/marketplace", element: <HubSettingsMarketplace /> },
      { path: "hub/settings/notebooks", element: <HubSettingsNotebooks /> },
      { path: "hub/settings/notebook-team", element: <HubSettingsNotebookTeam /> },
      { path: "hub/settings/notebook-requests", element: <HubSettingsNotebookRequests /> },
      { path: "mail/*", element: <Mail /> },
      { path: "messaging/threads", element: <Messaging view="fils" /> },
      { path: "messaging/saved", element: <Messaging view="gardes" /> },
      { path: "messaging/maps/:mapId/client/thread/:root", element: <Messaging mapSide="client" /> },
      { path: "messaging/maps/:mapId/client", element: <Messaging mapSide="client" /> },
      { path: "messaging/maps/:mapId/thread/:root", element: <Messaging /> },
      { path: "messaging/maps/:mapId", element: <Messaging /> },
      { path: "messaging/:place/:id/thread/:root", element: <Messaging /> },
      { path: "messaging/:place?/:id?", element: <Messaging /> },
      { path: "*", element: <NotFound /> },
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
