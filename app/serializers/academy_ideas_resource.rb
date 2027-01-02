# The page Academy › Idées (`GET /api/v1/my/academy/ideas`): the ideas in
# progress, the reserve (the most complete first), the ideas that became
# activities, and what the notebook needs as sorting.
class AcademyIdeasResource
  include Alba::Resource

  Page = Data.define(:ideas, :found, :q, :theme, :sessions, :set_aside) do
    def at(stage) = ideas.select { |i| i.stage == stage }

    def reserve
      at("reserve").select { |i| (found.nil? || found.include?(i.id)) && (theme.nil? || i.theme == theme) }
                   .sort_by.with_index { |i, n| [ -i.answered.size, n ] }
    end
  end

  root_key :academy_ideas

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:total) { |p| p.ideas.size }
  attribute(:max_in_progress) { |_| IdeaNote::MAX_IN_PROGRESS }
  attribute(:filters) { |p| { q: p.q, theme: p.theme } }
  # The searched words, highlighted by the screen.
  attribute(:words) { |p| IdeaNote.search_words(p.q) }
  attribute :themes do |p|
    counts = p.at("reserve").map(&:theme).tally
    IdeaNote::THEMES.filter_map { |t| { key: t, label: I18n.t("idea_card.themes.#{t}"), count: counts[t] } if counts[t] }
  end
  attribute(:reserve_total) { |p| p.at("reserve").size }
  attribute(:sorting) do |p|
    { duplicates: IdeaNote.duplicate_groups(p.ideas).size, without_theme: IdeaNote.awaiting_theme(p.ideas).size, set_aside: p.set_aside }
  end

  attribute(:in_progress) { |p| p.at("in_progress").sort_by(&:id).map { |i| AcademyIdeasResource.line(i) } }
  attribute(:reserve) { |p| p.reserve.map { |i| AcademyIdeasResource.line(i) } }
  attribute :launched do |p|
    p.at("launched").map do |i|
      AcademyIdeasResource.line(i).merge(sessions: p.sessions.fetch(i.id, []).map { |s| AcademyIdeasResource.session(s) })
    end
  end

  PREVIEW = 160

  def self.line(idea)
    {
      id: idea.id, title: idea.title, url: Academio::ReactLinks.idea(idea.id), preview: idea.notes_text.to_s.squish.truncate(PREVIEW).presence,
      theme: idea.theme && I18n.t("idea_card.themes.#{idea.theme}"), type: idea.training_type&.name, owner: owner(idea),
      answered: idea.answered.size, next_question: idea.missing.first,
      interested: idea.interest_test&.answers&.size
    }
  end

  def self.owner(idea) = idea.owner && { id: idea.owner.id, name: idea.owner.full_name, first_name: idea.owner.display_name }

  def self.session(project)
    { id: project.id, name: project.name, starts_on: project.starts_on, url: Academio::ReactLinks.session_or_project(project) }
  end
end
