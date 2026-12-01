# « Mes tâches » — la CRÉATION RAPIDE. Michael, 2026-10-27 : « Le popup "Mes
# tâches" est très pratique. Mais ce serait encore plus pratique de pouvoir y
# créer une tâche rapidement : qu'on lie à un projet, ou qu'on envoie vers une
# réunion prochaine, ou qu'on veut juste comme reminder. »
#
# Un titre, et TROIS DESTINATIONS. Aucune n'invente sa naissance : chacune passe
# par la porte que l'écran de son outil emprunte déjà.
#
#   • "project"  — une vraie to-do, dans les « Tâches libres » du projet
#                  (`loose_todolist!`, ISC-598) : on note d'abord, on range
#                  ensuite. Née par `TodoComposer.add!`, assignée à soi — sinon
#                  elle n'apparaîtrait pas là où on vient de l'écrire.
#   • "meeting"  — un point pour une réunion à venir. Qui ORGANISE l'ajoute à
#                  l'ordre du jour (`AgendaItem`, garde D2) ; qui y PARTICIPE le
#                  propose aux organisateurs (`AgendaProposal`, ISC-1574) — les
#                  deux gardes restent au modèle, rien n'est troué ici.
#   • "reminder" — un rappel à soi (`PersonalReminder`), sans projet.
#
# La date ne vaut que pour la to-do et le rappel : un point d'ordre du jour a
# déjà la sienne, celle de la réunion.
class QuickTask
  include ActiveModel::Model
  include ActiveModel::Attributes

  DESTINATIONS = %w[project meeting reminder].freeze
  # L'horizon des réunions proposées : au-delà, on n'« envoie » plus vers une
  # réunion prochaine, on prépare une réunion lointaine — depuis sa fiche.
  MEETING_HORIZON = 60.days
  MEETING_LIMIT = 12

  attribute :title, :string
  attribute :destination, :string, default: "project"
  attribute :due_on, :date
  attribute :project_id, :integer
  attribute :schedule_entry_id, :integer

  attr_reader :user, :hub, :result

  # Les refus vont sur `:base`, phrasés en entier : l'écran les lit tels quels,
  # sans préfixe d'attribut (« Title doit être rempli »).
  validate :titre_present
  validate :cible_choisie

  def initialize(user:, hub:, **attrs)
    @user = user
    @hub = hub
    super(**attrs)
  end

  # Les projets où une to-do peut naître : ceux que je peux écrire et qui
  # portent un outil To-dos allumé. Pas les projets design (la règle de la
  # refonte, confirmée le 2026-10-27 — #1681), pas les modèles, pas les archives.
  # Les miens, et ceux ouverts à tout le hub : un admin, qui « accède » à tout,
  # n'a pas à faire défiler deux cents projets pour poser une ligne.
  def projects
    @projects ||= Project.task_targets_for(user, hub).to_a
  end

  # Les réunions à venir où j'ai un rôle (participant, organisateur désigné ou
  # auteur de l'événement) ET où un point peut être posé. Sans ce rôle, un admin
  # — organisateur de repli de tout événement sans organisateur (#1010) —
  # verrait le calendrier du hub entier.
  def meetings
    @meetings ||= begin
      visibles = Recording.visible_to(user, hub).active.where(recordable_type: "ScheduleEntry")
      miennes = ScheduleEntryParticipant.where(user_id: user.id).pluck(:schedule_entry_id) +
                ScheduleEntryOrganizer.where(user_id: user.id).pluck(:schedule_entry_id) +
                visibles.where(creator_id: user.id).pluck(:recordable_id)
      ScheduleEntry.not_cancelled.where(meeting_mode: true).where.not(recurrence_role: "series")
                   .where(starts_at: Time.current..MEETING_HORIZON.from_now)
                   .where(id: visibles.select(:recordable_id)).where(id: miennes.uniq)
                   .preload(recording: :bucket).order(:starts_at, :id).limit(MEETING_LIMIT * 2)
                   .select { |e| organizes?(e) || e.proposable_by?(user) }
                   .first(MEETING_LIMIT)
    end
  end

  def organizes?(entry) = entry.agenda_editable_by?(user)

  # La naissance. Rend vrai et pose `result` (la chose créée), ou faux avec les
  # erreurs du formulaire. Les refus des modèles (garde de projet, d'ODJ, de
  # proposition) deviennent une erreur lisible, jamais un 500.
  def save
    return false unless valid?

    @result = case destination
    when "project" then creer_la_tache
    when "meeting" then poser_le_point
    else creer_le_rappel
    end
    true
  rescue ActiveRecord::RecordInvalid => e
    errors.add(:base, e.record.errors.full_messages.to_sentence)
    false
  rescue Project::ReadOnlyAccess, AgendaItem::NotOrganizer, AgendaProposal::NotProposer,
         AgendaProposal::Closed, AgendaProposal::EventCancelled, ScheduleEntry::NotAMeeting
    errors.add(:base, I18n.t("my_tasks.quick.refused"))
    false
  end

  def project = projects.find { |p| p.id == project_id }
  def meeting = meetings.find { |e| e.id == schedule_entry_id }

  private

  def titre_present
    errors.add(:base, I18n.t("my_tasks.quick.title_missing")) if title.to_s.strip.empty?
  end

  def cible_choisie
    case destination
    when "project" then errors.add(:base, I18n.t("my_tasks.quick.project_missing")) unless project
    when "meeting" then errors.add(:base, I18n.t("my_tasks.quick.meeting_missing")) unless meeting
    when "reminder" then nil
    else errors.add(:base, I18n.t("my_tasks.quick.destination_missing"))
    end
  end

  def creer_la_tache
    todoset = project.tools.enabled.find_by(kind: "todoset").root_recording
    liste = todoset.loose_todolist!(creator: user)
    TodoComposer.add!(liste, creator: user, attrs: { title: title, due_on: due_on, assignee_ids: [ user.id ] })
  end

  def poser_le_point
    entry = meeting
    if organizes?(entry)
      entry.agenda_items.create!(
        kind: "point", title: title.to_s.squish.first(AgendaProposal::TITLE_MAX),
        owner_id: entry.designatable_ids([ user.id ]).first,
        position: (entry.agenda_items.maximum(:position) || -1) + 1
      )
    else
      entry.agenda_proposals.create!(title: title.to_s.squish.first(AgendaProposal::TITLE_MAX), author: user)
    end
  end

  def creer_le_rappel
    PersonalReminder.create!(user: user, hub: hub, title: title, due_on: due_on)
  end
end
