# Sorting the notebook (`GET /api/v1/my/academy/ideas/sorting`): the same idea
# written several times, the ideas of the reserve without a theme, and what was
# set aside. Nothing is decided here: each gesture is the person's.
class AcademyIdeasSortingResource
  include Alba::Resource

  # The list is wrapped: Alba would read a bare array as a collection of resources.
  Page = Data.define(:ideas)

  root_key :academy_ideas_sorting

  attribute(:tabs) { |_| AcademyActivitiesResource.tabs }
  attribute(:themes) { |_| IdeaNote::THEMES.map { |t| { key: t, label: I18n.t("idea_card.themes.#{t}") } } }
  attribute(:duplicates) do |p|
    IdeaNote.duplicate_groups(p.ideas.reject { |i| i.stage == "set_aside" }).map { |group| { ideas: group.map { |i| AcademyIdeasSortingResource.line(i) } } }
  end
  attribute(:without_theme) { |p| IdeaNote.awaiting_theme(p.ideas).map { |i| AcademyIdeasSortingResource.line(i) } }
  attribute(:set_aside) { |p| p.ideas.select { |i| i.stage == "set_aside" }.map { |i| AcademyIdeasSortingResource.line(i) } }

  def self.line(idea)
    AcademyIdeasResource.line(idea).slice(:id, :title, :url, :preview, :answered).merge(stage: idea.stage, tags: idea.tags, created_at: idea.created_at)
  end
end
