# v2 : le calendrier Semisto Experience de l'Academy
# (`GET /api/v1/my/academy/experience`), lu dans `Academio::ExperienceCalendar`,
# comme l'écran v1 `Academio::ExperienceSlotsController#index`. Chaque volet
# (dates, formateur·rices, convention, répartition, messages) a son écran React.
class AcademyExperienceResource
  include Alba::Resource

  ROOT = "/app/academy/experience".freeze

  root_key :academy_experience

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:subtabs) { |_| AcademyActivitiesResource.subtabs }
  attribute(:panes) { |_| self.class.panes }
  attribute(:year, &:year)
  attribute(:years, &:years)
  attribute(:types) { |c| c.types.map { |t| { id: t.id, name: t.name } } }
  attribute(:locations) { |c| self.class.locations(c) }
  attribute(:links) { |_| { types: Academio::ReactLinks.types } }
  attribute(:second_saturdays, &:second_saturdays?)

  # Le modèle d'une date à ouvrir : le prochain deuxième samedi libre, le lieu
  # d'office, les heures et le type de la dernière date ouverte.
  attribute :template do |c|
    m = c.template
    { date: m.date&.iso8601, start: m.start_time, finish: m.end_time, type_id: m.training_type_id, venue_id: m.training_location_id }
  end

  attribute :dates do |c|
    c.dates.map do |slot|
      state = slot.state
      {
        id: slot.id, date: slot.date.iso8601, start: slot.start_time, finish: slot.end_time,
        state: state.to_s, state_label: I18n.t("academio.experience.states.#{state}"),
        theme: slot.theme.presence, location: slot.training_location&.name,
        proposals: slot.assigned? ? 0 : c.proposals[slot.id].to_i,
        session: slot.assigned? && slot.project ? { name: slot.project.name } : nil,
        limit_date: state.in?(%i[open deadline_passed]) ? slot.proposals_deadline.iso8601 : nil,
        url: "#{ROOT}/#{slot.id}"
      }
    end
  end

  # Les volets de Semisto Experience, comme `academio/experience_slots/_subnav`.
  def self.panes
    [
      [ :dates, ROOT ],
      [ :trainers, "#{ROOT}/trainers" ],
      [ :agreement, "#{ROOT}/convention" ],
      [ :shares, "#{ROOT}/share-rules" ],
      [ :conversations, "#{ROOT}/messages" ]
    ].map { |key, url| { key: key.to_s, label: I18n.t("academio.experience.subnav.#{key}"), url: url } }
  end

  def self.locations(calendar) = calendar.locations.map { |l| { id: l.id, name: l.name } }
end
